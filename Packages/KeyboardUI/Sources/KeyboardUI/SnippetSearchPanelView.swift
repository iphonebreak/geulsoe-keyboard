import SwiftUI
import KeyboardCore
import TadakDomain

/// 채움글 찾기 판 — 자판 자리를 대신한다(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 4절).
///
/// ```
/// '사랑' | [전체(357)] [단축어, 제목(42)] [내용(315)] | ['사랑'으로 찾기(62)]   ← 가로 스크롤
/// ─────────────────────────────────────────
/// ┌ 나 같은 죄인 살리신      [찬송가 405] ┐
/// └ 걸린 낱말이 든 본문 줄                ┘
/// [               돌아가기               ]
/// ```
///
/// 판의 뜻(종류·고른 칩·줄)은 모두 `SnippetSearchPanel` 값이 쥔다 — 뷰에 `@State`가 없다.
/// 줄 글은 `LazyVStack`이 그 줄을 그릴 때 만든다(목록은 번호만 든다, 9-1절).
struct SnippetSearchPanelView: View {

    let panel: SnippetSearchPanel
    let theme: ResolvedTheme
    let onRowTap: (SnippetSearchItemID) -> Void
    let onSelect: (SnippetSearchScope) -> Void
    let onNarrow: () -> Void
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
                SnippetSearchFilterChips(panel: panel, theme: theme, onSelect: onSelect, onNarrow: onNarrow)
                    .padding(.horizontal, 2)
                    .optsOutOfScrollToTop()
            }
            // 위아래로 쓸어 고른 칩이나, 다시 찾은 뒤의 첫 칩이 화면 밖에 있지 않게
            .onChange(of: panel.listID) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(panel.selected, anchor: .center) }
            }
        }
        .frame(height: 34)
        .padding(.top, 4)
    }

    private func list(panelWidth: CGFloat) -> some View {
        let composer = SnippetSearchRowComposer(panel: panel, panelWidth: Double(panelWidth))
        let minHeight = KeyboardMetrics.listRowMinHeight(panelWidth: panelWidth)
        return ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(panel.rows, id: \.self) { id in
                    if let text = composer.row(id) {
                        SnippetSearchRowView(text: text, theme: theme, minHeight: minHeight) { onRowTap(id) }
                    }
                }
            }
            .padding(.top, 2)
            .optsOutOfScrollToTop()
        }
        // 칩을 바꾸거나 다시 찾으면 맨 위부터 — 새 ScrollView 인스턴스(구절 판과 같은 수법)
        .id(panel.listID)
    }
}

/// 고르기 줄의 내용 — 찾은 말, 고르기 칩, 다시 찾기 칩. 스크롤 밖에서 그려 시험하려고 뗐다
struct SnippetSearchFilterChips: View {

    let panel: SnippetSearchPanel
    let theme: ResolvedTheme
    let onSelect: (SnippetSearchScope) -> Void
    let onNarrow: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            filters
            if let narrower = panel.narrower {
                separator
                let word = narrower.query.text
                chip(SnippetSearchText.narrowChip(word: word, count: narrower.count), isSelected: false, action: onNarrow)
                    .accessibilityLabel(SnippetSearchText.narrowSpoken(word: word, count: narrower.count))
            }
        }
    }

    /// VoiceOver에서는 **조절 가능한 요소 하나**다(구절 판의 책 고르기 줄 선례) — 칩을 하나씩 지나야 목록에 닿지 않게.
    /// 다시 찾기 칩은 고르기가 아니라 다른 일이라 이 묶음 밖에 둔다
    private var filters: some View {
        HStack(spacing: 6) {
            if let query = panel.query {
                SnippetSearchQueryLabel(query: query, theme: theme)
                separator
            }
            ForEach(panel.filters) { filter in
                chip(filter.chipLabel, isSelected: filter.scope == panel.selected) { onSelect(filter.scope) }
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

    private var separator: some View {
        Rectangle()
            .fill(theme.backdropText.opacity(0.2))
            .frame(width: 1, height: 16)
    }

    private func chip(_ label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? theme.keyboardBackground : theme.keyText)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? theme.accent : theme.functionKey, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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

/// 제 폭만큼, 그러나 `maxWidth`까지만. 가로 스크롤 안에서는 제안 폭이 없어 `.frame(maxWidth:)`가 글을 줄이지 못하고 넘치게 둔다
private struct WidthCap: Layout {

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
