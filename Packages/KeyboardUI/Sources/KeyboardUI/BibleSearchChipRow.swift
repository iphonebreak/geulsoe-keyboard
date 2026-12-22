import SwiftUI
import KeyboardCore
import TadakDomain

/// 구절 찾기 판 위 줄의 내용 — `[처음 찾은 말] [낱말들] | [전체(5)] [책들]`(v1.6.0, PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md` 4절).
///
/// 스크롤 밖에서 그려 시험하려고 판에서 뗐다(`SnippetSearchFilterChips` 선례 — macOS `ImageRenderer`는 `ScrollView` 안을 그리지 않는다).
/// 낱말 칩이 없으면(`wordChips == nil`) 책 칩만 — 낱말 칩 전의 줄과 같은 그림이다(`BibleSearchChipRowTests`가 그림으로 견준다).
///
/// VoiceOver에서는 묶음마다 **조절 가능한 요소 하나**다 — 낱말 칩 묶음('찾을 말')이 앞, 책 칩 묶음('책 고르기')이 뒤.
struct BibleSearchChipRow: View {

    /// 낱말 칩 하나의 최대 폭 — 채움글 찾기 판의 찾은 말 글자와 같은 값. 넘으면 이름 끝을 줄이고 수는 자르지 않는다
    static let wordChipMaxWidth: CGFloat = SnippetSearchQueryLabel.maxWidth

    let wordChips: BibleSearchWordChoices?
    let filters: [BibleBookFilter]
    /// 지금 보이는 책(nil = 전체)
    let selectedBook: Int?
    let theme: ResolvedTheme
    let onSelectWord: (Int) -> Void
    let onSelectBook: (Int?) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let wordChips {
                wordGroup(wordChips)
                separator
            }
            bookGroup
        }
    }

    /// 낱말 칩의 스크롤 자리 — 책 칩 id(`Int`, 0~66)와 겹치지 않게 글자로 둔다
    static func wordChipID(_ index: Int) -> String { "word-\(index)" }

    // MARK: - 낱말 칩

    private func wordGroup(_ choices: BibleSearchWordChoices) -> some View {
        HStack(spacing: 6) {
            ForEach(choices.chips.indices, id: \.self) { index in
                wordChip(choices.chips[index], isSelected: index == choices.selectedIndex) { onSelectWord(index) }
                    .id(Self.wordChipID(index))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BibleSearchText.wordChoiceLabel)
        .accessibilityValue(choices.spokenValue { BibleCountText.spokenCount($0) })
        .accessibilityHint(BibleSearchText.wordChoiceHint)
        .accessibilityAdjustableAction { direction in
            let offset: Int
            switch direction {
            case .increment: offset = 1
            case .decrement: offset = -1
            @unknown default: return
            }
            let next = choices.selectedIndex + offset
            guard choices.chips.indices.contains(next) else { return }   // 끝이면 멈춘다(책 줄과 같다)
            onSelectWord(next)
        }
    }

    /// 칩 글자 둘 — 이름과 수. 수는 책 칩과 같은 규칙(`BibleSearchPanelView.chipLabel` — 상한이면 괄호를 벗긴다)
    static func wordChipParts(_ chip: BibleSearchWordChip) -> (name: String, count: String) {
        BibleCountText.isCapped(chip.count)
            ? (chip.word, " \(BibleCountText.label(chip.count))")
            : (chip.word, "(\(chip.count))")
    }

    private func wordChip(_ chip: BibleSearchWordChip, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let parts = Self.wordChipParts(chip)
        return Button(action: action) {
            WidthCap(maxWidth: Self.wordChipMaxWidth - 20) {
                HStack(spacing: 0) {
                    Text(parts.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(parts.count)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(isSelected ? theme.keyboardBackground : theme.keyText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? theme.accent : theme.functionKey, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var separator: some View {
        Rectangle()
            .fill(theme.backdropText.opacity(0.2))
            .frame(width: 1, height: 16)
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
            onSelectBook(next.book)
        }
        .accessibilityAction(named: Text("전체 보기")) {
            onSelectBook(nil)
        }
    }

    private func bookButton(_ filter: BibleBookFilter) -> some View {
        let selected = selectedBook == filter.book
        return Button {
            onSelectBook(filter.book)
        } label: {
            Text(BibleSearchPanelView.chipLabel(filter))
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(selected ? theme.keyboardBackground : theme.keyText)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    selected ? theme.accent : theme.functionKey,
                    in: Capsule()
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(filter.name) \(BibleCountText.spokenCount(filter.count))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
