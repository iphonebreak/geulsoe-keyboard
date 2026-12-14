import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// v1.5.0 이모지 도구 배지 — PDR `docs/v1.5.0/design-reviews/emoji-tool-badge.md`

private struct BadgeEmojiIndex: EmojiAnnotationIndex {
    static let cldr: [String: EmojiAnnotation] = [
        "자동차": EmojiAnnotation(emojis: ["🚕", "🚗", "🚘", "🛻", "🛞"], nameMatch: "🚗"),
        "가지": EmojiAnnotation(emojis: ["🍆"], nameMatch: "🍆")
    ]

    func annotation(for word: String) -> EmojiAnnotation? { Self.cldr[word] }
}

private let badgeResolver = EmojiCandidateResolver(
    index: BadgeEmojiIndex(), curation: EmojiCuration(overrides: ["가지": ""]))

@Suite("이모지 도구 배지 — 표기")
struct EmojiToolBadgeLabelTests {

    @Test("99 이하는 그 수 그대로, 99를 넘으면 99+", arguments: [
        (1, "1"), (20, "20"), (99, "99"), (100, "99+"), (115, "99+")
    ])
    func label(count: Int, expected: String) {
        #expect(EmojiToolBadge.label(count: count) == expected)
    }

    @Test("낭독은 무엇, 얼마나, 누르면 무엇 — 도구 이름에서 시작한다")
    func accessibilityLabel() {
        #expect(EmojiToolBadge.accessibilityLabel(count: 20) == "\(ToolbarTool.emoji.displayName), 추천 20개, 추천 탭 열기")
        #expect(EmojiToolBadge.accessibilityLabel(count: 99) == "이모지, 추천 99개, 추천 탭 열기")
        #expect(EmojiToolBadge.accessibilityLabel(count: 100) == "이모지, 추천 99개 이상, 추천 탭 열기",
                "99+를 그대로 읽으면 '구십구 더하기'로 들린다")
    }

    @Test("화면 문구에 금지 문자가 없다(가운뎃점·대시·말줄임표·낫표)")
    func noForbiddenCharacters() {
        let forbidden: Set<Character> = ["·", "・", "—", "–", "…", "「", "」", "『", "』"]
        for count in [1, 99, 100] {
            let texts = [EmojiToolBadge.label(count: count), EmojiToolBadge.accessibilityLabel(count: count)]
            for text in texts {
                #expect(!text.contains { forbidden.contains($0) }, "\(text)")
            }
        }
    }
}

@Suite("이모지 도구 배지 — 추천 목록")
struct EmojiToolBadgeRecommendationTests {

    @Test("게이트가 열리고 묶음이 있으면 묶음 그대로 — 배지 개수와 추천 탭이 같은 값을 쓴다")
    func bundleAsIs() {
        let emojis = EmojiToolBadge.recommendations(for: "자동차", isAllowed: true, resolver: badgeResolver)
        #expect(emojis == badgeResolver.candidates(for: "자동차"))
        #expect(emojis.count == 5)
    }

    @Test("게이트가 닫히면 빈 목록 — 묶음을 보지 않는다")
    func closedGate() {
        #expect(EmojiToolBadge.recommendations(for: "자동차", isAllowed: false, resolver: badgeResolver).isEmpty)
    }

    @Test("단어가 없거나, 묶음이 없거나, 막힌 단어면 빈 목록(평소 이모지 도구 버튼)", arguments: ["", "하늘", "가지", "car"])
    func noBundle(word: String) {
        #expect(EmojiToolBadge.recommendations(for: word, isAllowed: true, resolver: badgeResolver).isEmpty)
    }

    @Test("배지 개수 — 빈 목록이면 nil(배지 없음)")
    func badgeCount() {
        #expect(EmojiToolBadge.badgeCount(for: []) == nil)
        #expect(EmojiToolBadge.badgeCount(for: ["🚕", "🚗"]) == 2)
    }

    @Test("게이트가 닫히면 묶음 사전을 만들지도 않는다 — 기능을 끈 사용자는 리소스를 열지 않는다")
    func closedGateDoesNotTouchResolver() {
        var evaluated = false
        _ = EmojiToolBadge.recommendations(
            for: "자동차", isAllowed: false, resolver: { evaluated = true; return badgeResolver }())
        #expect(!evaluated)
        _ = EmojiToolBadge.recommendations(
            for: "자동차", isAllowed: true, resolver: { evaluated = true; return badgeResolver }())
        #expect(evaluated)
    }
}

@Suite("이모지 도구 배지 — 커서 이동과 판")
struct EmojiToolBadgeStateTests {

    @Test("문맥을 모를 때(커서 도구 이동 직후)는 앞 값을 그대로 둔다 — 다시 계산하지 않는다", arguments: [nil, 5] as [Int?])
    func holdsWhileContextUnknown(previous: Int?) {
        var recomputed = false
        let next = EmojiToolBadge.nextBadgeCount(previous: previous, isContextKnown: false) { recomputed = true; return 9 }
        #expect(next == previous)
        #expect(!recomputed)
    }

    @Test("문맥을 알면 다시 계산한 값 — 사라지는 것(nil)도 그대로 따른다", arguments: [nil, 5] as [Int?])
    func recomputesWhenContextKnown(previous: Int?) {
        #expect(EmojiToolBadge.nextBadgeCount(previous: previous, isContextKnown: true) { 9 } == 9)
        #expect(EmojiToolBadge.nextBadgeCount(previous: previous, isContextKnown: true) { nil } == nil)
    }

    @Test("추천 탭 목록은 판이 열려 있고 게이트가 열린 동안만 둔다", arguments: [false, true], [false, true])
    func keepsRecommendations(isPanelOpen: Bool, isAllowed: Bool) {
        #expect(EmojiToolBadge.keepsRecommendations(isPanelOpen: isPanelOpen, isAllowed: isAllowed)
                == (isPanelOpen && isAllowed))
    }

    @Test("판이 열려 있으면 배지를 누르면 닫힌다 — 낭독도 닫기로 말한다")
    func accessibilityLabelWhenPanelOpen() {
        #expect(EmojiToolBadge.accessibilityLabel(count: 20, isPanelOpen: true) == "이모지, 추천 20개, 이모지 자판 닫기")
        #expect(EmojiToolBadge.accessibilityLabel(count: 100, isPanelOpen: true) == "이모지, 추천 99개 이상, 이모지 자판 닫기")
        #expect(EmojiToolBadge.accessibilityLabel(count: 20, isPanelOpen: false) == EmojiToolBadge.accessibilityLabel(count: 20))
    }
}
