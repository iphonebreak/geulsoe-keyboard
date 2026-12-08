import Testing
@testable import KeyboardUI

// v1.5.0 이모지 도구 배지 — 배지로 열면 이모지 자판 맨 앞에 '추천' 탭 (PDR `docs/v1.5.0/design-reviews/emoji-tool-badge.md`)

@Suite("이모지 자판 — 추천 탭")
struct EmojiGridTabTests {

    @Test("추천이 있으면 맨 앞에 추천 탭, 그다음 최근 사용, 자주 쓰는")
    func recommendedTabLeads() {
        #expect(EmojiGridView.leadingTabIDs(hasRecommended: true)
                == [EmojiGridView.recommendedID, EmojiGridView.recentID, EmojiGridView.frequentID])
    }

    @Test("추천이 없으면 탭이 없다 — 평소 이모지 도구로 연 판은 지금과 같다")
    func noRecommendedTab() {
        #expect(EmojiGridView.leadingTabIDs(hasRecommended: false) == [EmojiGridView.recentID, EmojiGridView.frequentID])
    }

    @Test("처음 고른 탭 — 추천이 있으면 추천, 없으면 최근 사용(있을 때) 또는 자주 쓰는", arguments: [
        (true, true, EmojiGridView.recommendedID),
        (true, false, EmojiGridView.recommendedID),
        (false, true, EmojiGridView.recentID),
        (false, false, EmojiGridView.frequentID)
    ])
    func initialTab(hasRecommended: Bool, hasRecent: Bool, expected: String) {
        #expect(EmojiGridView.initialTabID(hasRecommended: hasRecommended, hasRecent: hasRecent) == expected)
    }

    @Test("고른 탭 — 사용자가 고른 탭이 우선이고, 추천이 비면 추천 탭을 고른 것은 무시한다(빈 격자를 남기지 않는다)")
    func effectiveTab() {
        let recommended = EmojiGridView.recommendedID
        #expect(EmojiGridView.effectiveTabID(selected: "smileys", hasRecommended: true, hasRecent: true) == "smileys")
        #expect(EmojiGridView.effectiveTabID(selected: recommended, hasRecommended: true, hasRecent: false) == recommended)
        #expect(EmojiGridView.effectiveTabID(selected: recommended, hasRecommended: false, hasRecent: true)
                == EmojiGridView.recentID, "판이 열린 채 게이트가 닫혀 추천이 비었다")
        #expect(EmojiGridView.effectiveTabID(selected: nil, hasRecommended: false, hasRecent: false) == EmojiGridView.frequentID)
        #expect(EmojiGridView.effectiveTabID(selected: EmojiGridView.recentID, hasRecommended: false, hasRecent: false)
                == EmojiGridView.recentID, "빈 최근 탭을 고른 사용자에게는 빈 이유를 안내한다(예전 그대로)")
    }

    @Test("앞부분 탭의 아이콘과 이름 — 최근 사용과 자주 쓰는은 예전 그대로")
    func leadingTabFaces() {
        #expect(EmojiGridView.leadingTab(EmojiGridView.recommendedID) == ("sparkles", "추천"))
        #expect(EmojiGridView.leadingTab(EmojiGridView.recentID) == ("clock", "최근 사용"))
        #expect(EmojiGridView.leadingTab(EmojiGridView.frequentID) == ("star", "자주 쓰는"))
    }

    @Test("추천 탭 아이콘은 다른 탭 아이콘과 겹치지 않는다")
    func recommendedSymbolIsDistinct() {
        let others = EmojiCatalog.categories.map(\.symbol)
            + [EmojiGridView.recentID, EmojiGridView.frequentID].map { EmojiGridView.leadingTab($0).symbol }
        #expect(!others.contains(EmojiGridView.recommendedSymbol))
    }
}
