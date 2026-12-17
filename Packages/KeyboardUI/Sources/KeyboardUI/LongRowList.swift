import SwiftUI

/// 줄이 몇 천이어도 **화면 근처의 줄만 살아 있는** 세로 목록 — 채움글 찾기 판과 구절 찾기 판이 함께 쓴다(v1.6.0).
///
/// **왜 `LazyVStack`이 아닌가:** 지나간 줄이 쓴 메모리를 놓지 않는다. SE2(iOS 17.0.3)에서 2,694줄을 내리면 줄마다 약 30KB씩 쌓여
/// 76MiB에서 iOS가 키보드를 끝냈다(`docs/v1.6.0/release/verify-se2-snippet-search.md` '실패 1'). 맥(27)의 것은 줄 뷰는 놓는데도
/// 메모리는 같은 만큼 는다 — 줄 뷰 수만 보고 괜찮다고 되돌리지 않는다.
///
/// **어떻게:** 줄 높이가 모두 같다(글이 늘 한 줄이고 글꼴 크기가 고정). 높이를 한 줄로 재고, 전체 높이만큼 자리를 잡은 뒤
/// 화면 위아래로 조금 넓힌 구간(`LongRowWindow`)의 줄만 제자리에 놓는다. 구간을 벗어난 줄은 `ForEach`에서 빠져 없어진다.
///
/// - 줄은 빈 뷰(nil, `EmptyView`)면 안 된다 — 첫 줄이 비면 자가 사라져 다음 줄이 자 노릇을 하고 모두 한 자리씩 어긋난다
/// - 목록이 바뀌면 호출부가 `.id`를 바꾼다 — 새로 만들어져 맨 위부터 시작한다
/// - 배경을 칠하지 않는다. 배경이 투명한 판(키만 테마 색, 펼친 듀오)에서도 쓴다
struct LongRowList<Item, ID: Hashable, Row: View>: View {

    let items: [Item]
    let id: KeyPath<Item, ID>
    @ViewBuilder let row: (Item) -> Row

    /// 지금 그려 둔 줄 번호. 그리기에만 쓰는 값이라 뷰가 쥔다. nil이면 아직 자리를 못 쟀다
    @State private var live: Range<Int>?

    var body: some View {
        GeometryReader { viewport in
            list(viewportHeight: viewport.size.height)
        }
    }

    private func list(viewportHeight: CGFloat) -> some View {
        let count = items.count
        let drawn = (live ?? LongRowWindow.beforeMeasuring(viewportHeight: viewportHeight)).clamped(to: 0..<count)
        return ScrollView {
            LongRowLayout(count: count, first: drawn.lowerBound) {
                if let ruler = items.first { LongRowSlot(item: ruler, row: row).hidden().accessibilityHidden(true) }
                ForEach(items[drawn], id: id) { LongRowSlot(item: $0, row: row) }
            }
            .onGeometryChange(for: Range<Int>.self) { content in
                let frame = content.frame(in: .scrollView)
                return LongRowWindow.range(count: count, contentHeight: frame.height, scrolled: -frame.minY, viewportHeight: viewportHeight)
            } action: { live = $0 }
            .optsOutOfScrollToTop()
        }
    }
}

/// 줄 하나. 스크롤로 구간만 바뀌면 두 값이 그대로라 SwiftUI가 이미 있는 줄을 다시 만들지 않는다
private struct LongRowSlot<Item, Row: View>: View {

    let item: Item
    let row: (Item) -> Row

    var body: some View { row(item) }
}

/// 그려 둘 줄을 정하는 식 — 보이는 자리의 위아래로 화면 한 장(작은 화면은 `minimumMargin`)씩 더 그려 둔다.
enum LongRowWindow {

    /// 줄 사이 틈
    static let spacing: CGFloat = 4
    /// 첫 줄 위 틈
    static let topPadding: CGFloat = 2

    /// 아주 빠르게 튕겨도 한 프레임(1/60초)에 이만큼은 못 간다 — 초당 14,400pt
    static let minimumMargin: CGFloat = 240
    /// 구간의 양 끝을 이 줄 수의 배수로 맞춘다 — 목록을 다시 짜는 일이 두 줄에 한 번이면 된다
    static let step = 2
    /// 첫 그림에서만 쓰는 어림 — 실제 줄(36pt 이상)보다 낮아 모자라지 않는다
    private static let shortestPitch: CGFloat = 36

    /// - Parameters:
    ///   - contentHeight: 목록 전체 높이 — 줄 높이가 모두 같아 여기서 한 줄의 높이가 나온다
    ///   - scrolled: 내용의 위 끝에서 화면 위 끝까지. 맨 위에서 더 당기면 음수다
    static func range(count: Int, contentHeight: CGFloat, scrolled: CGFloat, viewportHeight: CGFloat) -> Range<Int> {
        let pitch = (contentHeight - topPadding + spacing) / CGFloat(max(1, count))
        guard count > 0, pitch > 0, scrolled.isFinite else { return 0..<0 }
        let margin = max(minimumMargin, viewportHeight)
        // 위아래 끝에서 더 당긴 동안에도 끝의 줄들을 그대로 둔다
        let top = min(max(0, scrolled), max(0, contentHeight - viewportHeight)) - topPadding
        let first = Int(max(0, top - margin) / pitch) / step * step
        let last = (Int((top + viewportHeight + margin) / pitch) / step + 1) * step
        return first..<min(count, last)
    }

    static func beforeMeasuring(viewportHeight: CGFloat) -> Range<Int> {
        0..<Int(max(1, viewportHeight) / shortestPitch) + 1
    }
}

/// 첫 뷰는 **자**다(`hidden` — 그리지도 누르지도 읽지도 않는다): 그 높이로 전체 높이와 줄 자리를 정한다. 나머지는 `first`번째부터 이어지는 줄
private struct LongRowLayout: Layout {

    let count: Int
    let first: Int

    private func rowHeight(_ subviews: Subviews, width: CGFloat?) -> CGFloat {
        subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.first?.sizeThatFits(.unspecified).width ?? 0
        guard count > 0 else { return CGSize(width: width, height: LongRowWindow.topPadding) }
        let rows = rowHeight(subviews, width: width) * CGFloat(count) + LongRowWindow.spacing * CGFloat(count - 1)
        return CGSize(width: width, height: LongRowWindow.topPadding + rows)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let height = rowHeight(subviews, width: bounds.width)
        let size = ProposedViewSize(width: bounds.width, height: height)
        subviews.first?.place(at: bounds.origin, proposal: size)
        for (offset, subview) in subviews.dropFirst().enumerated() {
            let y = bounds.minY + LongRowWindow.topPadding + CGFloat(first + offset) * (height + LongRowWindow.spacing)
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: size)
        }
    }
}
