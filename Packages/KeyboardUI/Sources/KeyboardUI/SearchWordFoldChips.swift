import SwiftUI
import KeyboardCore
import TadakDomain

/// 낱말 칩 접기 — 구절 찾기 판과 채움글 찾기 판이 **같이 쓰는** 그림(v1.6.0, 2026-12-22, PDR `bible-search-word-chips.md` 11절 ·
/// `snippet-search-tool.md` '낱말 칩 접기').
///
/// ```
/// 접힘:  [여호와는 광대하시니 극진히 찬양(2) ⌄] | [전체(2)] [역대상(1)] …      ← 판 위 줄(가로 스크롤) 맨 앞
/// 펼침:  [여호와는 광대하시니 극진히 찬양(2)] [여호와는(147)]                    ← 줄을 대신하는 칸, 여러 줄
///        [광대하시니(5)] [극진히(3)] [찬양(81)]
/// ```
///
/// 펼쳤나는 낱말 칩 값(`SearchWordFold`) 안에 있다 — 판을 닫았다 열면 늘 접혀 있다. 누름은 일(`SearchWordAction`)로만 올려 보내고
/// 판정(0.4초 거르기 포함)은 조립 지점이 한다. VoiceOver에서는 접힘·펼침 모두 **조절 가능한 요소 하나** '찾을 말'이다.
struct SearchWordChipItems: Equatable {

    struct Chip: Equatable {
        let name: String
        /// 이름 뒤에 붙는 수 — `(12)`나 ` 999+`(판마다 규칙이 다르다)
        let count: String
    }

    let chips: [Chip]
    let selectedIndex: Int
    let isExpanded: Bool
    /// VoiceOver 값 — '포도주, 181건, 4개 중 2번째'
    let spokenValue: String

    var selected: Chip { chips[selectedIndex] }
}

/// 접힌 칩 — 지금 고른 말과 수, 그리고 아래 화살표. 늘 고른 칩 모양이다
struct SearchWordFoldedChip: View {

    /// 화살표까지 넣은 최대 폭 — 넘으면 이름 끝을 줄이고 수와 화살표는 남긴다(11-3절: SE2에서 뒤 칩 둘째까지 보이는 값)
    static let maxWidth: CGFloat = 140
    /// 가로 줄의 스크롤 자리
    static let scrollID = "word-folded"

    let items: SearchWordChipItems
    let theme: ResolvedTheme
    let onAction: (SearchWordAction) -> Void

    var body: some View {
        SearchChip(label: .folded(name: items.selected.name, count: items.selected.count, maxWidth: Self.maxWidth),
                   isSelected: true, theme: theme) { onAction(.toggle) }
            .searchWordAccessibility(items, onAction: onAction)
    }
}

/// 펼친 칸 — 낱말 칩을 줄을 바꿔 모두 놓는다. 칩은 한 줄 폭까지 줄이지 않는다(한 줄보다 길 때만 이름 끝을 줄인다).
/// 다 들어가면(세 줄까지, 낮은 판은 그보다 적게) 스크롤 뷰 없이 제 높이 — 목록·누름을 방해하지 않는다.
/// 넘치면 **칩 줄 하나가 반쯤 잘려 보이는 높이**에서 막고 그 칸 안에서 위아래로 민다 — 잘린 줄이 밀 수 있다는 표시다
/// (SE2 실기 2026-12-22: 나타날 때 깜빡이게 한 스크롤 막대는 한 번도 보이지 않았고, 넷째 줄은 완전히 가려졌다).
/// 상한은 세 줄(104)과, 판의 `SearchPanelColumn`이 주는 '목록 한 줄이 온전히 남는 높이' 가운데 작은 쪽이다
struct SearchWordExpandedChips: View {

    /// 칸의 최대 높이 — 칩 세 줄(칩 28 × 3 + 줄 사이 6 × 2) + 위아래 여백 3 × 2 = 102, 그리고 글꼴 반올림 여유 2.
    /// 세 줄이 이 안에 들어야 스크롤 뷰 없이 그린다(설계 11-2절 '약 101')
    static let maxHeight: CGFloat = 104
    static let spacing: CGFloat = 6
    /// 칩 묶음 위아래 여백
    static let padding: CGFloat = 3

    let items: SearchWordChipItems
    let theme: ResolvedTheme
    let onAction: (SearchWordAction) -> Void

    var body: some View {
        // `.frame(maxHeight:)`로 막으면 판이 넉넉한 높이를 주는 동안 칸이 최대 높이까지 늘어 두 줄 아래가 빈다 — 높이 상한만 거는 배치로 막는다
        SearchWordChipsCap(maxHeight: Self.maxHeight, padding: Self.padding, spacing: Self.spacing) {
            ViewThatFits(in: .vertical) {
                flow
                ScrollView(.vertical) {
                    flow
                        .optsOutOfScrollToTop()
                }
            }
            // 자 — 칩 한 줄의 높이를 잰다(그리지도 누르지도 읽지도 않는다)
            SearchChip(label: .named(name: "가", count: "(1)", maxWidth: .infinity), isSelected: false, theme: theme) {}
                .hidden()
        }
        .searchWordAccessibility(items, onAction: onAction)
    }

    /// 칩들 — 가로 스크롤 밖의 배치 하나라 그림 시험이 된다(macOS 렌더는 스크롤 안을 그리지 않는다)
    var flow: some View {
        SearchChipFlow(spacing: Self.spacing) {
            ForEach(items.chips.indices, id: \.self) { index in
                let chip = items.chips[index]
                SearchChip(label: .named(name: chip.name, count: chip.count, maxWidth: .infinity),
                           isSelected: index == items.selectedIndex, theme: theme) { onAction(.choose(index)) }
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, Self.padding)
    }
}

/// 펼친 칸의 높이 — 다 들어가면 제 높이, 넘치면 상한 안의 가장 큰 '몇 줄 반'. 첫 뷰는 내용(`ViewThatFits`), 둘째 뷰는 칩 한 줄 높이를 재는 자.
/// 안쪽에 고른 높이를 제안해 `ViewThatFits`가 고르게 한다(다 들어가면 배치, 아니면 그 높이의 스크롤 뷰)
struct SearchWordChipsCap: Layout {

    let maxHeight: CGFloat
    let padding: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        return content.sizeThatFits(ProposedViewSize(width: proposal.width, height: height(proposal: proposal, subviews: subviews)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let content = subviews.first else { return }
        let proposed = ProposedViewSize(width: bounds.width, height: height(proposal: ProposedViewSize(bounds.size), subviews: subviews))
        content.place(at: bounds.origin, proposal: proposed)
        for ruler in subviews.dropFirst() { ruler.place(at: bounds.origin, proposal: .unspecified) }
    }

    /// 안쪽에 제안할 높이 — 판이 낮아 제안이 '한 줄 반'보다 작아도 한 줄 반까지는 쓴다(가로 화면에서 반 줄로 줄던 것, 2026-12-22 진행자 결정)
    private func height(proposal: ProposedViewSize, subviews: Subviews) -> CGFloat {
        let line = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified).height : 0
        let floor = min(Self.minimumHeight(line: line, padding: padding, spacing: spacing), maxHeight)
        let cap = max(min(proposal.height ?? maxHeight, maxHeight), floor)
        let natural = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)).height
        guard natural > cap, line > 0 else { return cap }
        return Self.peekHeight(cap: cap, line: line, padding: padding, spacing: spacing)
    }

    /// 펼친 칸의 최소 상한 — 위 여백 + 한 줄과 줄 사이 + 다음 줄의 절반('한 줄 반'). 목록 한 줄 몫과 부딪히면 이것이 먼저다
    static func minimumHeight(line: CGFloat, padding: CGFloat, spacing: CGFloat) -> CGFloat {
        guard line > 0 else { return 0 }
        return padding + line + spacing + line / 2
    }

    /// 넘칠 때의 높이 — 상한 안에 들어가는 가장 큰 'k줄 반'(위 여백 + k줄과 줄 사이 + 다음 줄의 절반). 반 줄도 안 들어가면 상한
    static func peekHeight(cap: CGFloat, line: CGFloat, padding: CGFloat, spacing: CGFloat) -> CGFloat {
        let pitch = line + spacing
        guard pitch > 0 else { return cap }
        let lines = ((cap - padding - line / 2) / pitch).rounded(.down)
        guard lines >= 0 else { return cap }
        return padding + lines * pitch + line / 2
    }
}

/// 칩을 왼쪽부터 놓고 자리가 모자라면 다음 줄로 — 최소 iOS 16 `Layout`. 한 줄보다 긴 칩만 줄 폭으로 줄인다
struct SearchChipFlow: Layout {

    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(width: proposal.width, subviews: subviews)
        let height = frames.map(\.maxY).max() ?? 0
        let width = proposal.width ?? (frames.map(\.maxX).max() ?? 0)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    /// 칩마다 자리 — 줄 안에서는 위아래 가운데
    private func arrange(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        let limit = width ?? .infinity
        let sizes = subviews.map { subview -> CGSize in
            let ideal = subview.sizeThatFits(.unspecified)
            guard ideal.width > limit else { return ideal }
            return subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
        }
        let lines = Self.lines(widths: sizes.map(\.width), limit: limit, spacing: spacing)
        var frames = Array(repeating: CGRect.zero, count: sizes.count)
        var y: CGFloat = 0
        for line in lines where !line.isEmpty {
            let lineHeight = line.map { sizes[$0].height }.max() ?? 0
            var lineX: CGFloat = 0
            for index in line {
                let size = sizes[index]
                frames[index] = CGRect(x: lineX, y: y + (lineHeight - size.height) / 2, width: size.width, height: size.height)
                lineX += size.width + spacing
            }
            y += lineHeight + spacing
        }
        return frames
    }

    /// 줄 나누기 — 칩 사이 간격까지 넣어 줄 폭을 넘으면 다음 줄로(간격을 빼고 세면 줄 끝 칩이 최대 간격만큼 밖으로 나간다)
    static func lines(widths: [CGFloat], limit: CGFloat, spacing: CGFloat) -> [[Int]] {
        var lines: [[Int]] = [[]]
        var x: CGFloat = 0
        for (index, width) in widths.enumerated() {
            if !(lines[lines.count - 1].isEmpty), x + spacing + width > limit {
                lines.append([])
                x = 0
            }
            x += (lines[lines.count - 1].isEmpty ? 0 : spacing) + width
            lines[lines.count - 1].append(index)
        }
        return lines
    }
}

/// 찾기 판의 위 칸(접힌 줄 또는 펼친 칸)·구분선·목록을 세로로 놓는다 — 간격은 판의 세로 묶음과 같다(접힌 그림은 `VStack`과 같은 자리).
/// 위 칸에는 **목록 한 줄이 온전히 남는 높이까지만** 제안한다: 펼친 칸은 세 줄(104)과 그 높이 가운데 작은 쪽까지 쓰고, 넘치면 칸 안에서 민다.
/// 다만 펼친 칸은 '한 줄 반'까지는 쓰고(그때는 목록이 한 줄보다 작다 — 가로 화면, 2026-12-22 진행자 결정), 위 칸이 판을 넘지는 않는다
/// (높이 배율 80%에서 세 줄로 펼치면 목록이 한 줄도 안 남던 것, 2026-12-22 검증)
struct SearchPanelColumn: Layout {

    var spacing: CGFloat = 4
    /// 목록 한 줄이 온전히 보이는 높이 — 첫 줄 위 틈 + 줄 높이
    let listReserve: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        if let height = proposal.height, height.isFinite { return CGSize(width: width, height: height) }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let (top, divider, list) = (subviews[0], subviews[1], subviews[2])
        let width = bounds.width
        let dividerHeight = divider.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        let heights = Self.heights(total: bounds.height, divider: dividerHeight, spacing: spacing, listReserve: listReserve) { limit in
            top.sizeThatFits(ProposedViewSize(width: width, height: limit)).height
        }
        var y = bounds.minY
        top.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: width, height: heights.top))
        y += heights.top + spacing
        divider.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: width, height: dividerHeight))
        y += dividerHeight + spacing
        list.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: width, height: heights.list))
    }

    /// 위 칸과 목록의 높이 — 위 칸에는 목록 한 줄 몫을 남긴 높이를 제안하고, 위 칸이 고른 높이를 뺀 나머지가 목록이다
    static func heights(total: CGFloat, divider: CGFloat, spacing: CGFloat, listReserve: CGFloat,
                        top: (CGFloat) -> CGFloat) -> (top: CGFloat, list: CGFloat) {
        let room = max(0, total - divider - spacing * 2)
        let limit = max(0, room - listReserve)
        let topHeight = min(max(0, top(limit)), room)
        return (topHeight, room - topHeight)
    }
}

extension View {

    /// 낱말 칩 묶음의 VoiceOver — 접힘·펼침 모두 조절 가능한 요소 하나 '찾을 말'(이름·값·힌트는 접기 전과 같다).
    /// 위아래 쓸기 = 이웃 낱말(펼치지 않는다, 거르지 않는다), 두 번 탭 = 펼치기·접기
    func searchWordAccessibility(_ items: SearchWordChipItems, onAction: @escaping (SearchWordAction) -> Void) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(BibleSearchText.wordChoiceLabel)
            .accessibilityValue(items.spokenValue)
            .accessibilityHint(BibleSearchText.wordChoiceHint)
            .accessibilityAction { onAction(.toggle) }
            .accessibilityAdjustableAction { direction in
                let offset: Int
                switch direction {
                case .increment: offset = 1
                case .decrement: offset = -1
                @unknown default: return
                }
                let next = items.selectedIndex + offset
                guard items.chips.indices.contains(next) else { return }   // 끝이면 멈춘다(책·종류 고르기 줄과 같다)
                onAction(.adjust(next))
            }
    }

    /// 펼치고 접을 때의 움직임 — 0.2초(가로 밀기와 같은 값). 동작 줄이기가 켜져 있으면 움직이지 않고 바로 바꾼다
    func searchWordFoldAnimation(isExpanded: Bool) -> some View {
        modifier(SearchWordFoldAnimation(isExpanded: isExpanded))
    }
}

struct SearchWordFoldAnimation: ViewModifier {

    let isExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(Self.animation(reduceMotion: reduceMotion), value: isExpanded)
    }

    /// 동작 줄이기면 nil — 움직이지 않고 바로 바꾼다
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }
}
