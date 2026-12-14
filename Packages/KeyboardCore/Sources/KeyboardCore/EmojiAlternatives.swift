// v1.5.0 이모지 칩 「+n」과 고르는 패널 — PDR `docs/v1.5.0/design-reviews/emoji-chip-alternatives.md`(사장님 결정 2026-11-26).
//
// 채움글 겹치는 후보(U7, `SnippetCandidateGate`)를 그대로 따른다 — 칩 누름 단계는 KeyboardUI `ChipPressState`가 쥐고,
// 무장·칸 탭 판정은 여기 순수 함수다(익스텐션 타깃은 `swift test`가 닿지 않는다). VC·칩 뷰는 배선만 한다.
// 묶음은 새 데이터가 아니라 칩을 뽑은 그 묶음(`EmojiCandidateResolver.candidates(for:)`)이다. 기록·저장 없음(보안 규칙).

/// 칩 상태가 낸 이번 이모지 칩 — 뽑은 이모지와 다른 후보 수(n = 묶음 − 1, 「+n」)
public struct EmojiChipPick: Equatable, Sendable {
    public let emoji: String
    public let alternativeCount: Int

    public init(emoji: String, alternativeCount: Int) {
        self.emoji = emoji
        self.alternativeCount = alternativeCount
    }
}

/// 열린 고르는 패널 — 조립 지점이 **열 때 한 번** 만든다(`EmojiAlternativesGate.panel`). 닫으면 버린다.
public struct EmojiAlternativesPanel: Equatable, Sendable {
    /// 치던 단어(「자동차」) — 칸 탭은 꼬리 끝 단어가 이것일 때만 받는다
    public let sourceWord: String
    /// 칸 — 보이던 이모지 먼저, 나머지는 묶음 순서 그대로(다시 섞지 않는다)
    public let emojis: [String]
    /// 누른 칩이 혼합 칩(`[🚗 자동차]`)이었나 — 고르면 누른 칩 모양대로 넣는다(결정 3)
    public let insertsWord: Bool

    public init(sourceWord: String, emojis: [String], insertsWord: Bool) {
        self.sourceWord = sourceWord
        self.emojis = emojis
        self.insertsWord = insertsWord
    }

    /// 고른 칸을 칩 탭과 같은 값으로 — 조립 지점이 칩 탭과 같은 `replaceCurrentWord(sourceWord, with:)`로 넣는다
    public func candidate(for emoji: String) -> WordSuggestionCandidate {
        insertsWord ? .emojiWithWord(emoji, word: sourceWord) : .emojiOnly(emoji, word: sourceWord)
    }
}

public enum EmojiAlternativesGate {

    /// 다른 후보 수 — 보이는 이모지가 묶음에 있을 때 묶음 − 1. 없으면(엇갈린 값) 0 — 그 값으로 패널을 열지 않는다
    public static func alternativeCount(shown: String, bundle: [String]) -> Int {
        bundle.contains(shown) ? bundle.count - 1 : 0
    }

    /// 450ms에 무장해도 되나(어느 이모지 칩이든, 결정 2) — **누른 칩**이 이모지 칩이고 다른 후보가 있고(n ≥ 1),
    /// **지금 줄에 그대로 떠 있고**(0.28초 퇴장 중 칩은 히트 테스트를 받는다), 꼬리 끝 단어가 그 칩의 단어일 때만.
    /// 열기도 이 식을 **다시** 본다 — VoiceOver 동작은 450ms 무장을 거치지 않는다
    public static func canArm(
        pressed: WordSuggestionCandidate, current: [WordSuggestionCandidate], currentWord: String
    ) -> Bool {
        guard pressed.emoji != nil, pressed.alternativeCount > 0, current.contains(pressed) else { return false }
        return !currentWord.isEmpty && pressed.sourceWord == currentWord
    }

    /// 열 패널 — 묶음이 둘 이상이고 보이던 이모지가 그 안에 있을 때만(아니면 nil, 열지 않는다)
    public static func panel(pressed: WordSuggestionCandidate, bundle: [String]) -> EmojiAlternativesPanel? {
        guard let shown = pressed.emoji, alternativeCount(shown: shown, bundle: bundle) > 0 else { return nil }
        return EmojiAlternativesPanel(
            sourceWord: pressed.sourceWord,
            emojis: [shown] + bundle.filter { $0 != shown },
            insertsWord: !pressed.isEmojiOnly
        )
    }

    /// 패널을 연 채로 둘까 — 그 단어의 이모지 칩이 **지금 줄에 떠 있는** 동안만. 칩이 사라졌으면(설정에서 끔·호스트가 문서를 바꿈·
    /// 다른 단어) 즉시 닫는다 — 눌러도 거절되는 목록을 남기지 않는다(채움글 후보 패널 AC-41과 같은 뜻). 패널이 열린 동안은
    /// 사용자가 칠 수 없어 문서를 바꾸는 것은 호스트뿐이고, 같은 단어면 엿보기 sync가 같은 칩을 다시 싣는다(D16)
    public static func keepsPanelOpen(_ panel: EmojiAlternativesPanel, current: [WordSuggestionCandidate]) -> Bool {
        current.contains { $0.emoji != nil && $0.sourceWord == panel.sourceWord }
    }

    /// 칸 탭을 받을까 — 패널이 열려 있고 그 칸이 패널의 것이며 꼬리 끝 단어가 그대로일 때만.
    /// 더블탭의 둘째 탭은 첫 탭이 패널을 닫아(nil) 여기서 걸린다. 최종 방어는 `replaceCurrentWord`의 꼬리 정합이다
    public static func acceptsCellTap(_ emoji: String, panel: EmojiAlternativesPanel?, currentWord: String) -> Bool {
        guard let panel, panel.emojis.contains(emoji) else { return false }
        return !currentWord.isEmpty && panel.sourceWord == currentWord
    }
}

/// 이모지 고르기 문구·VoiceOver 표 — 한 곳(`SnippetCandidateText` 선례). 시험이 고정한다
public enum EmojiAlternativesText {

    /// 칩 사용자 지정 동작(로터 「동작」) — 즉시 패널을 연다. 길게 누르기는 VoiceOver에서 쓰기 어렵다
    public static let actionName = "다른 이모지 고르기"

    /// 칩 VoiceOver 힌트 — 다른 후보가 없으면 nil
    public static func hint(alternativeCount: Int) -> String? {
        alternativeCount > 0 ? "다른 이모지 \(alternativeCount)개" : nil
    }

    /// 이모지만 있는 칩 뒤에 붙는 「+n」(결정 1) — 다른 후보가 없으면 빈 글자(자리 0). VoiceOver는 힌트로 읽는다
    public static func badge(alternativeCount: Int) -> String {
        alternativeCount > 0 ? "+\(alternativeCount)" : ""
    }

    /// 패널 머리줄 — 「'자동차' 이모지 5개」(채움글 후보 패널 머리줄과 같은 꼴)
    public static func panelHeader(word: String, count: Int) -> String {
        "'\(word)' 이모지 \(count)개"
    }
}
