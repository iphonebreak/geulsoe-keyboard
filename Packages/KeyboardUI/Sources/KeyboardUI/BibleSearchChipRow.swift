import SwiftUI
import KeyboardCore
import TadakDomain

/// 구절 찾기 판 위 줄의 내용 — `[지금 고른 말(수) ⌄] | [전체(5)] [책들]`(v1.6.0, PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md`
/// 4절 · 11절 낱말 칩 접기).
///
/// 스크롤 밖에서 그려 시험하려고 판에서 뗐다(`SnippetSearchFilterChips` 선례 — macOS `ImageRenderer`는 `ScrollView` 안을 그리지 않는다).
/// 낱말 칩이 없으면(`wordChips == nil`) 책 칩만 — 낱말 칩 전의 줄과 같은 그림이다(`BibleSearchChipRowTests`가 그림으로 견준다).
/// 낱말 칩은 늘 **접힌 칩 하나**로 놓인다 — 펼치면 판이 이 줄 대신 펼친 칸(`SearchWordExpandedChips`)을 그린다.
///
/// VoiceOver에서는 묶음마다 **조절 가능한 요소 하나**다 — 낱말 묶음('찾을 말')이 앞, 책 칩 묶음('책 고르기')이 뒤.
struct BibleSearchChipRow: View {

    let wordChips: BibleSearchWordChoices?
    let filters: [BibleBookFilter]
    /// 지금 보이는 책(nil = 전체)
    let selectedBook: Int?
    let theme: ResolvedTheme
    let onWordAction: (SearchWordAction) -> Void
    /// 책 고르기 — 손가락 누름(`.tap`)은 판이 접힘 직후 0.4초를 거르고, VoiceOver 동작(`.adjust`)은 거르지 않는다
    let onSelectBook: (Int?, SearchPanelInput) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let wordChips {
                SearchWordFoldedChip(items: Self.items(wordChips), theme: theme, onAction: onWordAction)
                    .id(SearchWordFoldedChip.scrollID)
                separator
            }
            bookGroup
        }
    }

    // MARK: - 낱말 칩

    /// 두 판이 같이 쓰는 낱말 칩 그림의 글자 — 수는 책 칩과 같은 규칙
    static func items(_ choices: BibleSearchWordChoices) -> SearchWordChipItems {
        SearchWordChipItems(
            chips: choices.chips.map { chip in
                let parts = wordChipParts(chip)
                return SearchWordChipItems.Chip(name: parts.name, count: parts.count)
            },
            selectedIndex: choices.selectedIndex,
            isExpanded: choices.fold.isExpanded,
            spokenValue: choices.spokenValue { BibleCountText.spokenCount($0) })
    }

    /// 칩 글자 둘 — 이름과 수. 수는 책 칩과 같은 규칙(`BibleSearchPanelView.chipLabel` — 상한이면 괄호를 벗긴다)
    static func wordChipParts(_ chip: BibleSearchWordChip) -> (name: String, count: String) {
        BibleCountText.isCapped(chip.count)
            ? (chip.word, " \(BibleCountText.label(chip.count))")
            : (chip.word, "(\(chip.count))")
    }

    private var separator: some View {
        SearchChipSeparator(theme: theme)
    }

    // MARK: - 책 칩 (낱말 칩 전 그대로)

    /// VoiceOver 조절 가능한 요소 — 근거는 `BibleSearchPanelView.bookFilterBar` 주석
    private var bookGroup: some View {
        HStack(spacing: 6) {
            ForEach(filters) { filter in
                bookButton(filter).id(filter.id)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BibleSearchText.bookFilterLabel)
        .accessibilityValue(BibleBookFilter.spokenValue(of: selectedBook, in: filters) { BibleCountText.spokenCount($0) })
        .accessibilityHint("위아래로 쓸어서 책을 바꿔요")
        .accessibilityAdjustableAction { direction in
            let offset: Int
            switch direction {
            case .increment: offset = 1
            case .decrement: offset = -1
            @unknown default: return
            }
            guard let next = BibleBookFilter.neighbor(of: selectedBook, in: filters, offset: offset) else { return }   // 끝이면 멈춘다 — 순환하지 않는다
            onSelectBook(next.book, .adjust)
        }
        .accessibilityAction(named: Text("전체 보기")) {
            onSelectBook(nil, .adjust)
        }
    }

    private func bookButton(_ filter: BibleBookFilter) -> some View {
        let selected = selectedBook == filter.book
        return SearchChip(label: .text(BibleSearchPanelView.chipLabel(filter)), isSelected: selected, theme: theme) {
            onSelectBook(filter.book, .tap)
        }
        .accessibilityLabel("\(filter.name) \(BibleCountText.spokenCount(filter.count))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
