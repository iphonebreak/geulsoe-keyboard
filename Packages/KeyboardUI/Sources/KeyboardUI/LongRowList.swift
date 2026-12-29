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
/// **구간은 이번 배치에서 바로 정한다:** 목록 위에 겹친 `GeometryReader`가 이번 배치의 스크롤 자리를 받아 그 자리에서 줄을 고른다.
/// 예전에는 자리를 `onGeometryChange`로 받아 상태에 담고 다음 갱신에서 그렸다. 스크롤 막대를 끌면 한 장 사이에 수천 pt를 뛰는데,
/// 그 다음 갱신이 장을 넘기면 옛 구간의 줄만 있어 목록이 통째로 빈 장이 찍혔다(SE2 iOS 17.0.3, 다섯 번 중 세 번, 길게는 0.3초 —
/// `docs/v1.6.0/release/verify-se2-v160-final.md` '새로 찾은 것' 1). 맥은 그 갱신까지 한 배치 안에서 끝내 그림으로는 안 보인다.
///
/// - 줄은 빈 뷰(nil, `EmptyView`)면 안 된다 — 첫 줄이 비면 자가 사라져 다음 줄이 자 노릇을 하고 모두 한 자리씩 어긋난다
/// - 목록이 바뀌면 호출부가 `.id`를 바꾼다 — 새로 만들어져 맨 위부터 시작한다
/// - 배경을 칠하지 않는다. 배경이 투명한 판(키만 테마 색, 펼친 듀오)에서도 쓴다
struct LongRowList<Item, ID: Hashable, Row: View>: View {

    let items: [Item]
    let id: KeyPath<Item, ID>
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        GeometryReader { viewport in
            list(viewportHeight: viewport.size.height)
        }
    }

    /// 아래 판은 자 하나로 전체 높이만 잡는다. 줄은 그 위에 겹친 판이 같은 식으로 놓는다 — 두 판의 크기와 줄 자리가 같다
    private func list(viewportHeight: CGFloat) -> some View {
        let count = items.count
        return ScrollView {
            LongRowLayout(count: count, first: 0) { ruler }
                .overlay {
                    GeometryReader { content in
                        let frame = content.frame(in: .scrollView)
                        let drawn = LongRowWindow.range(count: count, contentHeight: content.size.height, scrolled: -frame.minY, viewportHeight: viewportHeight)
                        LongRowLayout(count: count, first: drawn.lowerBound) {
                            ruler
                            ForEach(items[drawn], id: id) { LongRowSlot(item: $0, row: row) }
                        }
                    }
                }
                .optsOutOfScrollToTop()
        }
    }

    /// 자 — 그리지도 누르지도 읽지도 않는다
    @ViewBuilder private var ruler: some View {
        if let first = items.first { LongRowSlot(item: first, row: row).hidden().accessibilityHidden(true) }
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

    /// 아주 빠르게 튕겨도 한 프레임(1/60초)에 이만큼은 못 간다 — 초당 14,400pt. VoiceOver의 '다음 줄'도 화면 밖에 그려 둔 이 줄에 기댄다
    static let minimumMargin: CGFloat = 240
    /// 구간의 양 끝을 이 줄 수의 배수로 맞춘다 — 목록을 다시 짜는 일이 두 줄에 한 번이면 된다
    static let step = 2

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
