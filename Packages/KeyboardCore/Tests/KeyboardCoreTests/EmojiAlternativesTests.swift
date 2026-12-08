import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// v1.5.0 이모지 칩 「+n」과 고르는 패널 — PDR `docs/v1.5.0/design-reviews/emoji-chip-alternatives.md`

private struct FixedEmojiIndex: EmojiAnnotationIndex {
    static let cldr: [String: EmojiAnnotation] = [
        "자동차": EmojiAnnotation(emojis: ["🚕", "🚗", "🚘", "🛻", "🛞"], nameMatch: "🚗"),
        "가지": EmojiAnnotation(emojis: ["🍆"], nameMatch: "🍆"),
        "사과": EmojiAnnotation(emojis: ["🍎"], nameMatch: "🍎")
    ]

    func annotation(for word: String) -> EmojiAnnotation? { Self.cldr[word] }
}

/// 결정적 난수원 — 「같은 씨앗이면 같은 뽑기」만 쓴다
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private let resolver = EmojiCandidateResolver(index: FixedEmojiIndex(), curation: EmojiCuration(overrides: ["가지": ""]))

@Suite("이모지 칩 다른 후보 수")
struct EmojiAlternativeCountTests {

    @Test("묶음 5개면 다른 후보 4개, 1개면 0개")
    func countIsBundleMinusShown() {
        #expect(EmojiAlternativesGate.alternativeCount(shown: "🚗", bundle: ["🚕", "🚗", "🚘", "🛻", "🛞"]) == 4)
        #expect(EmojiAlternativesGate.alternativeCount(shown: "🍎", bundle: ["🍎"]) == 0)
    }

    @Test("보이는 이모지가 묶음에 없으면 0 — 엇갈린 값으로 패널을 열지 않는다")
    func shownOutsideBundleIsZero() {
        #expect(EmojiAlternativesGate.alternativeCount(shown: "🍎", bundle: ["🚕", "🚗"]) == 0)
        #expect(EmojiAlternativesGate.alternativeCount(shown: "🚗", bundle: []) == 0)
    }

    @Test("칩 상태가 뽑은 이모지와 다른 후보 수를 함께 낸다")
    func chipStateReportsCount() {
        var state = EmojiChipState()
        var generator = SeededGenerator(seed: 3)
        let pick = state.pick(for: "자동차", resolver: resolver, isUserEdit: true, using: &generator)
        #expect(pick?.alternativeCount == 4)
        #expect(pick.map { FixedEmojiIndex.cldr["자동차"]!.emojis.contains($0.emoji) } == true)
        // sync(엿보기)도 같은 수 — 같은 단어면 같은 칩이다(D16)
        let peek = state.pick(for: "자동차", resolver: resolver, isUserEdit: false, using: &generator)
        #expect(peek == pick)
    }

    @Test("묶음 1개 단어는 0, 막힌 단어는 칩 자체가 없다")
    func singleAndBlocked() {
        var state = EmojiChipState()
        var generator = SeededGenerator(seed: 5)
        #expect(state.pick(for: "사과", resolver: resolver, isUserEdit: true, using: &generator)
                == EmojiChipPick(emoji: "🍎", alternativeCount: 0))
        #expect(state.pick(for: "가지", resolver: resolver, isUserEdit: true, using: &generator) == nil)
    }

    @Test("기존 emoji(for:) 결과는 pick의 이모지와 같다")
    func emojiWrapperMatchesPick() {
        var first = EmojiChipState()
        var second = EmojiChipState()
        var g1 = SeededGenerator(seed: 9)
        var g2 = SeededGenerator(seed: 9)
        #expect(first.emoji(for: "자동차", resolver: resolver, isUserEdit: true, using: &g1)
                == second.pick(for: "자동차", resolver: resolver, isUserEdit: true, using: &g2)?.emoji)
    }

    @Test("후보 줄의 두 이모지 칩이 같은 다른 후보 수를 싣고, 단어 칩은 0이다")
    func rowCarriesCount() {
        let row = WordSuggestionCandidate.row(words: ["자동차는"], emoji: "🚗", sourceWord: "자동차", alternativeCount: 4)
        #expect(row.map(\.alternativeCount) == [0, 4, 4])
        // 이모지 없는 줄은 예전과 같다
        #expect(WordSuggestionCandidate.row(words: ["가"], emoji: nil, sourceWord: "가", alternativeCount: 4)
                .map(\.alternativeCount) == [0])
        // 인자를 빼면 0 — 1.4.0 호출과 같다
        #expect(WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "자동차").map(\.alternativeCount) == [0, 0])
    }
}

@Suite("이모지 칩 길게 누르기 판정")
struct EmojiAlternativesArmTests {

    private let row = WordSuggestionCandidate.row(words: ["자동차는"], emoji: "🚗", sourceWord: "자동차", alternativeCount: 4)
    private var mixed: WordSuggestionCandidate { row[1] }
    private var emojiOnly: WordSuggestionCandidate { row[2] }

    @Test("이모지 칩 둘 다 무장한다 — 다른 후보가 있고, 지금 떠 있고, 치던 단어가 그대로일 때")
    func armsBothEmojiChips() {
        #expect(EmojiAlternativesGate.canArm(pressed: mixed, current: row, currentWord: "자동차"))
        #expect(EmojiAlternativesGate.canArm(pressed: emojiOnly, current: row, currentWord: "자동차"))
    }

    @Test("단어 칩은 무장하지 않는다")
    func wordChipNeverArms() {
        #expect(!EmojiAlternativesGate.canArm(pressed: row[0], current: row, currentWord: "자동차"))
    }

    @Test("다른 후보가 없으면 무장하지 않는다(짧은 탭만)")
    func noAlternativesNoArm() {
        let single = WordSuggestionCandidate.row(words: [], emoji: "🍎", sourceWord: "사과", alternativeCount: 0)
        #expect(!EmojiAlternativesGate.canArm(pressed: single[1], current: single, currentWord: "사과"))
    }

    @Test("퇴장 중인 칩(지금 줄에 없음)은 무장하지 않는다")
    func leavingChipNeverArms() {
        let other = WordSuggestionCandidate.row(words: [], emoji: "🚕", sourceWord: "자동차", alternativeCount: 4)
        #expect(!EmojiAlternativesGate.canArm(pressed: emojiOnly, current: other, currentWord: "자동차"))
        #expect(!EmojiAlternativesGate.canArm(pressed: emojiOnly, current: [], currentWord: "자동차"))
    }

    @Test("치던 단어가 바뀌었으면 무장하지 않는다")
    func changedWordNeverArms() {
        #expect(!EmojiAlternativesGate.canArm(pressed: emojiOnly, current: row, currentWord: "자동"))
        #expect(!EmojiAlternativesGate.canArm(pressed: emojiOnly, current: row, currentWord: ""))
    }
}

@Suite("이모지 고르는 패널")
struct EmojiAlternativesPanelTests {

    private let bundle = ["🚕", "🚗", "🚘", "🛻", "🛞"]
    private let row = WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "자동차", alternativeCount: 4)

    @Test("보이는 이모지 먼저, 나머지는 묶음 순서 그대로")
    func panelOrder() {
        let panel = EmojiAlternativesGate.panel(pressed: row[1], bundle: bundle)
        #expect(panel?.emojis == ["🚗", "🚕", "🚘", "🛻", "🛞"])
        #expect(panel?.sourceWord == "자동차")
    }

    @Test("누른 칩 모양대로 넣는다 — 혼합 칩이면 이모지와 단어, 이모지 칩이면 이모지만")
    func insertionFollowsPressedChip() {
        let fromMixed = EmojiAlternativesGate.panel(pressed: row[0], bundle: bundle)
        let fromEmoji = EmojiAlternativesGate.panel(pressed: row[1], bundle: bundle)
        #expect(fromMixed?.insertsWord == true)
        #expect(fromEmoji?.insertsWord == false)
        #expect(fromMixed?.candidate(for: "🏎️").insertionText == "🏎️ 자동차")
        #expect(fromEmoji?.candidate(for: "🏎️").insertionText == "🏎️")
        #expect(fromEmoji?.candidate(for: "🏎️").sourceWord == "자동차")
    }

    @Test("묶음이 하나뿐이거나 보이는 이모지가 없으면 패널이 없다")
    func noPanelForSingle() {
        #expect(EmojiAlternativesGate.panel(pressed: row[1], bundle: ["🚗"]) == nil)
        #expect(EmojiAlternativesGate.panel(pressed: row[1], bundle: ["🚕", "🚘"]) == nil)
        #expect(EmojiAlternativesGate.panel(pressed: WordSuggestionCandidate.word("자동차는"), bundle: bundle) == nil)
    }

    @Test("칸 탭은 패널이 열려 있고, 그 칸이 패널의 것이고, 치던 단어가 그대로일 때만 받는다")
    func acceptsCellTap() throws {
        let panel = try #require(EmojiAlternativesGate.panel(pressed: row[1], bundle: bundle))
        #expect(EmojiAlternativesGate.acceptsCellTap("🚘", panel: panel, currentWord: "자동차"))
        #expect(!EmojiAlternativesGate.acceptsCellTap("🚘", panel: nil, currentWord: "자동차"))   // 닫힌 뒤 늦게 온 탭
        #expect(!EmojiAlternativesGate.acceptsCellTap("🍎", panel: panel, currentWord: "자동차"))
        #expect(!EmojiAlternativesGate.acceptsCellTap("🚘", panel: panel, currentWord: "자동"))   // 호스트가 문서를 바꿈
    }

    @Test("패널은 그 단어의 이모지 칩이 줄에 떠 있는 동안만 연 채로 둔다")
    func keepsPanelOpen() throws {
        let panel = try #require(EmojiAlternativesGate.panel(pressed: row[1], bundle: bundle))
        #expect(EmojiAlternativesGate.keepsPanelOpen(panel, current: row))
        // 엿보기 sync로 같은 칩이 다시 실려도 유지 — 다른 후보 수가 같으면 같은 줄이다
        #expect(EmojiAlternativesGate.keepsPanelOpen(
            panel, current: WordSuggestionCandidate.row(words: ["자동차는"], emoji: "🚗", sourceWord: "자동차", alternativeCount: 4)))
        // 칩이 사라졌거나(설정 끔·호스트가 문서를 바꿈) 다른 단어의 칩이면 닫는다
        #expect(!EmojiAlternativesGate.keepsPanelOpen(panel, current: []))
        #expect(!EmojiAlternativesGate.keepsPanelOpen(panel, current: [WordSuggestionCandidate.word("자동차는")]))
        #expect(!EmojiAlternativesGate.keepsPanelOpen(
            panel, current: WordSuggestionCandidate.row(words: [], emoji: "🍎", sourceWord: "사과", alternativeCount: 0)))
    }

    @Test("「얼굴」처럼 큰 묶음도 순서를 지키고 중복이 없다")
    func largeBundle() {
        let faces = (0..<115).map { String(UnicodeScalar(0x1F600 + $0)!) }
        let pressed = WordSuggestionCandidate.row(words: [], emoji: faces[40], sourceWord: "얼굴", alternativeCount: 114)[1]
        let panel = EmojiAlternativesGate.panel(pressed: pressed, bundle: faces)
        #expect(panel?.emojis.count == 115)
        #expect(panel?.emojis.first == faces[40])
        #expect(Set(panel?.emojis ?? []).count == 115)
    }
}

@Suite("이모지 고르기 문구")
struct EmojiAlternativesTextTests {

    @Test("「+n」은 다른 후보가 있을 때만")
    func badge() {
        #expect(EmojiAlternativesText.badge(alternativeCount: 4) == "+4")
        #expect(EmojiAlternativesText.badge(alternativeCount: 0) == "")
    }

    @Test("VoiceOver 힌트와 동작 이름")
    func accessibility() {
        #expect(EmojiAlternativesText.hint(alternativeCount: 4) == "다른 이모지 4개")
        #expect(EmojiAlternativesText.hint(alternativeCount: 0) == nil)
        #expect(EmojiAlternativesText.actionName == "다른 이모지 고르기")
    }

    @Test("패널 머리줄은 치던 단어와 이모지 수")
    func header() {
        #expect(EmojiAlternativesText.panelHeader(word: "자동차", count: 5) == "'자동차' 이모지 5개")
    }

    @Test("화면 문구에 금지 문자가 없다")
    func noForbiddenCharacters() {
        let forbidden: Set<Character> = ["「", "」", "『", "』", "·", "—", "–", "…", "•", "※", "×"]
        let texts = [EmojiAlternativesText.actionName, EmojiAlternativesText.hint(alternativeCount: 3) ?? "",
                     EmojiAlternativesText.panelHeader(word: "자동차", count: 5), EmojiAlternativesText.badge(alternativeCount: 2)]
        #expect(texts.allSatisfy { !$0.contains(where: forbidden.contains) })
    }
}

@Suite("이모지 고르는 패널에서 넣기")
@MainActor
struct EmojiAlternativesInsertionTests {

    @Test("칸 탭은 칩 탭과 같은 경로 — 치던 단어를 바꾸고 학습하지 않는다")
    func insertsLikeChip() throws {
        let output = RecordingOutput()
        let controller = InputController(output: output)
        var learned: [String] = []
        controller.onWordCommitted = { learned.append($0) }
        for key in "wkehdck" { controller.handle(.character(String(key))) }   // 두벌식 「자동차」
        #expect(controller.currentWord == "자동차")
        let row = WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "자동차", alternativeCount: 4)
        let panel = try #require(EmojiAlternativesGate.panel(pressed: row[0], bundle: ["🚕", "🚗", "🚘"]))
        #expect(EmojiAlternativesGate.acceptsCellTap("🚘", panel: panel, currentWord: controller.currentWord))
        let chosen = panel.candidate(for: "🚘")
        #expect(controller.replaceCurrentWord(chosen.sourceWord, with: chosen.insertionText))
        #expect(output.text == "🚘 자동차")
        // 넣은 뒤 치던 단어가 다시 「자동차」라도 둘째 칸 탭은 들어가지 않는다(직전 변경이 이모지 칩 삽입 — 더블탭 방어)
        #expect(controller.currentWord == "자동차")
        #expect(!controller.replaceCurrentWord("자동차", with: "🚕 자동차"))
        controller.handle(.space)
        #expect(learned.isEmpty)
    }
}
