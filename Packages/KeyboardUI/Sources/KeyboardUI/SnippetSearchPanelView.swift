import SwiftUI
import KeyboardCore
import TadakDomain

/// 채움글 찾기 판 — 자판 자리를 대신한다(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 4절).
///
/// ```
/// '사랑' | [전체(357)] [단축어, 제목(42)] [내용(315)]                       ← 가로 스크롤(한 낱말·칩을 세기 전)
/// [나 같은 죄인(12)] [나(80)] [같은(5)] [죄인(82)] | [전체(12)] …            ← 낱말 칩(2026-12-22)
/// ─────────────────────────────────────────
/// ┌ 나 같은 죄인 살리신      [찬송가 405] ┐
/// └ 걸린 낱말이 든 본문 줄                ┘
/// [               돌아가기               ]
/// ```
///
/// 판의 뜻(종류·고른 칩·줄)은 모두 `SnippetSearchPanel` 값이 쥔다 — 뷰에 `@State`가 없다.
/// 줄 글은 `LongRowList`가 그 줄을 그릴 때 만든다(목록은 번호만 든다, 9-1절).
struct SnippetSearchPanelView: View {

    let panel: SnippetSearchPanel
    let theme: ResolvedTheme
    let onRowTap: (SnippetSearchItemID) -> Void
    let onSelect: (SnippetSearchScope) -> Void
    let onSelectWord: (Int) -> Void
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geometry in
            content(panelWidth: geometry.size.width)
        }
    }

    private func content(panelWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            if let lines = panel.messageLines {
                Spacer()
                PanelMessageLines(lines: lines, theme: theme)
                Spacer()
            } else {
                filterBar
                Divider().overlay(theme.backdropText.opacity(0.15))
                list(panelWidth: panelWidth)
            }
            PanelBarButton(theme: theme, label: BibleSearchText.backToKeyboardLabel, action: onClose) {
                Text(SnippetSearchText.back)
                    .font(.system(size: 14, weight: .medium))
            }
        }
        .padding(.horizontal, 4)
    }

    private var filterBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                SnippetSearchFilterChips(panel: panel, theme: theme, onSelect: onSelect, onSelectWord: onSelectWord)
                    .padding(.horizontal, 2)
                    .optsOutOfScrollToTop()
            }
            // 위아래로 쓸어 고른 칩이 화면 밖에 있지 않게. 낱말을 바꿨으면 종류 대신 고른 낱말 칩을 보인다
            // (종류가 '전체'로 바뀌어도 '전체' 칩 쪽으로 밀지 않는다 — 낱말 칩이 앞이다, 구절 찾기 판과 같다)
            .onChange(of: panel.listID) { old, new in
                withAnimation(.easeOut(duration: 0.2)) {
                    if old.word != new.word {
                        proxy.scrollTo(SnippetSearchFilterChips.wordChipID(new.word), anchor: .center)
                    } else {
                        proxy.scrollTo(panel.selected, anchor: .center)
                    }
                }
            }
        }
        .frame(height: 34)
        .padding(.top, 4)
    }

    private func list(panelWidth: CGFloat) -> some View {
        let composer = SnippetSearchRowComposer(panel: panel, panelWidth: Double(panelWidth))
        let minHeight = KeyboardMetrics.listRowMinHeight(panelWidth: panelWidth)
        return LongRowList(items: panel.rows, id: \.self) { id in
            if let text = composer.row(id) {
                SnippetSearchRowView(text: text, theme: theme, minHeight: minHeight) { onRowTap(id) }
            }
        }
        // 칩을 바꾸거나 다시 찾으면 맨 위부터 — 목록을 새로 만든다(구절 판과 같은 수법)
        .id(panel.listID)
    }
}

/// 고르기 줄의 내용 — 낱말 칩(있을 때) 또는 찾은 말, 그리고 고르기 칩. 스크롤 밖에서 그려 시험하려고 뗐다.
///
/// 낱말 칩(2026-12-22, PDR `snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩')이 있으면 맨 앞의 굵은 찾은 말 글자 대신
/// `[처음 찾은 말] [낱말들] | [고르기 칩]`. 없으면(한 낱말·세기 전·훑어보기) 지금 그림 그대로다(`SnippetSearchChipRowTests`가 픽셀로 견준다).
/// 칩 모양은 구절 찾기 판과 한 벌(`SearchChip`).
struct SnippetSearchFilterChips: View {

    /// 낱말 칩 하나의 최대 폭 — 찾은 말 글자·구절 찾기 낱말 칩과 같은 값. 넘으면 이름 끝을 줄이고 수는 자르지 않는다
    static let wordChipMaxWidth: CGFloat = SnippetSearchQueryLabel.maxWidth

    let panel: SnippetSearchPanel
    let theme: ResolvedTheme
    let onSelect: (SnippetSearchScope) -> Void
    let onSelectWord: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let choices = panel.wordChoices {
                wordGroup(choices)
                SearchChipSeparator(theme: theme)
            }
            filters
        }
    }

    /// 낱말 칩의 스크롤 자리 — 고르기 칩 id(`SnippetSearchScope`)와 겹치지 않게 글자로 둔다(구절 찾기 판과 같은 규칙)
    static func wordChipID(_ index: Int) -> String { BibleSearchChipRow.wordChipID(index) }

    /// 칩 글자 둘 — 이름과 수. 고르기 칩과 같은 `SnippetSearchText.chip` 모양(따옴표 없음, 수는 괄호)
    static func wordChipParts(_ chip: SnippetSearchWordChip) -> (name: String, count: String) {
        let label = SnippetSearchText.chip(name: chip.word, count: chip.count)
        return (chip.word, String(label.dropFirst(chip.word.count)))
    }

    /// VoiceOver에서는 **조절 가능한 요소 하나** '찾을 말'이다 — 구절 찾기 판의 낱말 칩 묶음과 같은 이름·힌트·값 모양
    private func wordGroup(_ choices: SnippetSearchWordChoices) -> some View {
        HStack(spacing: 6) {
            ForEach(choices.chips.indices, id: \.self) { index in
                let parts = Self.wordChipParts(choices.chips[index])
                SearchChip(label: .named(name: parts.name, count: parts.count, maxWidth: Self.wordChipMaxWidth),
                           isSelected: index == choices.selectedIndex, theme: theme) { onSelectWord(index) }
                    .id(Self.wordChipID(index))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BibleSearchText.wordChoiceLabel)
        .accessibilityValue(choices.spokenValue)
        .accessibilityHint(BibleSearchText.wordChoiceHint)
        .accessibilityAdjustableAction { direction in
            let offset: Int
            switch direction {
            case .increment: offset = 1
            case .decrement: offset = -1
            @unknown default: return
            }
            let next = choices.selectedIndex + offset
            guard choices.chips.indices.contains(next) else { return }   // 끝이면 멈춘다(고르기 줄과 같다)
            onSelectWord(next)
        }
    }

    /// VoiceOver에서는 **조절 가능한 요소 하나**다(구절 판의 책 고르기 줄 선례) — 칩을 하나씩 지나야 목록에 닿지 않게
    private var filters: some View {
        HStack(spacing: 6) {
            if panel.wordChoices == nil, let query = panel.query {
                SnippetSearchQueryLabel(query: query, theme: theme)
                SearchChipSeparator(theme: theme)
            }
            ForEach(panel.filters) { filter in
                SearchChip(label: .text(filter.chipLabel), isSelected: filter.scope == panel.selected, theme: theme) { onSelect(filter.scope) }
                    .id(filter.scope)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(panel.filterLabel)
        .accessibilityValue(panel.filterValue)
        .accessibilityHint(SnippetSearchText.filterHint)
        .accessibilityAdjustableAction { direction in
            let offset: Int
            switch direction {
            case .increment: offset = 1
            case .decrement: offset = -1
            @unknown default: return
            }
            if let scope = panel.neighbor(offset: offset) { onSelect(scope) }
        }
    }
}

/// 고르기 줄 맨 앞의 찾은 말 — 길면 160pt에서 끝을 줄인다
struct SnippetSearchQueryLabel: View {

    static let maxWidth: CGFloat = 160

    let query: String
    let theme: ResolvedTheme

    var body: some View {
        WidthCap(maxWidth: Self.maxWidth) {
            Text(SnippetSearchText.quoted(query))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.backdropText)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.leading, 4)
    }
}

/// 제 폭만큼, 그러나 `maxWidth`까지만(구절 찾기 판의 낱말 칩도 쓴다). 가로 스크롤 안에서는 제안 폭이 없어 `.frame(maxWidth:)`가 글을 줄이지 못하고 넘치게 둔다
struct WidthCap: Layout {

    let maxWidth: CGFloat

    private func size(of subview: LayoutSubview, proposal: ProposedViewSize) -> CGSize {
        let width = min(subview.sizeThatFits(.unspecified).width, maxWidth, proposal.width ?? .infinity)
        return CGSize(width: width, height: subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { size(of: $0, proposal: proposal) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// 줄 하나 — 채움글 후보 판의 줄(`SnippetCandidateRow`)과 같은 치수에 형광펜을 더했다
struct SnippetSearchRowView: View {

    let text: SnippetSearchRowText
    let theme: ResolvedTheme
    let minHeight: CGFloat
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(highlighted(text.title))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(theme.keyText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let badge = text.badge { badgeLabel(badge) }
                }
                Text(highlighted(text.detail))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.keyText.opacity(0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.accessibilityLabel)
        .accessibilityValue(text.detail.text)
        .background(theme.characterKey, in: RoundedRectangle(cornerRadius: theme.keyCornerRadius))
    }

    private func badgeLabel(_ badge: String) -> some View {
        Text(badge)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(theme.keyText)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(theme.functionKey, in: RoundedRectangle(cornerRadius: 6))
    }

    /// 걸린 자리에 구절 판과 같은 형광펜(`BibleSearchPanelView.highlightColor`).
    /// 칠한 글자는 둘째 줄에서도 흐리게 하지 않는다 — 그 색의 글자 대비는 `keyText` 그대로일 때 잰 값이다
    private func highlighted(_ line: SnippetSearchLine) -> AttributedString {
        var attributed = AttributedString(line.text)
        for range in line.highlights {
            guard let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].backgroundColor = BibleSearchPanelView.highlightColor(theme)
            attributed[lower..<upper].foregroundColor = theme.keyText
        }
        return attributed
    }
}
