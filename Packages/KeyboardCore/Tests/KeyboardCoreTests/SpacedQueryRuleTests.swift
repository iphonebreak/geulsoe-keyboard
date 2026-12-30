import Testing
@testable import KeyboardCore

/// 붙인 말 문턱 — 세 글자(두 낱말, 뒤 낱말 한 글자)는 뒤 글자가 **조사 한 글자나 '님'**일 때만 붙인다(1.6.1).
///
/// '오늘 날'을 칠 때 '날'은 아직 다 치지 않은 낱말('날씨')의 첫 글자일 때가 많다 — 붙이면 '오늘날' 209절이
/// 구절 찾기 아이콘에 떴다(`docs/v1.6.0/release/verify-side-effects-screen.md` 1-1절·5절).
@Suite("붙인 말 문턱")
struct SpacedQueryRuleTests {

    @Test("★ 뒤 글자가 조사나 '님'이면 세 글자도 붙인다", arguments: ["사랑 을", "이름 이", "하나 님", "말씀 에", "주님 께", "이름 으", "사랑 으"])
    func joinsParticleEnding(query: String) {
        #expect(SpacedQueryRule.allowsJoining(query))
    }

    @Test("★ 뒤 글자가 조사가 아니면 세 글자는 붙이지 않는다 — 다 치지 않은 낱말의 첫 글자",
          arguments: ["오늘 날", "기도 나", "삼가 고", "바다 보", "아파 하"])
    func refusesUnfinishedWordEnding(query: String) {
        #expect(!SpacedQueryRule.allowsJoining(query))
    }

    @Test("★ '으'는 붙인다 — '이름 으로'를 치는 도중 '이름 으'에서 수가 사라졌다 붙는 일을 없앤다(진행자 결정 2026-12-30)")
    func joinsEu() {
        #expect(SpacedQueryRule.joinableSingleLetterEndings.contains("으"))
        for ending in ["대", "하", "함", "라"] {   // 다른 낱말의 첫 글자일 때가 많아 넣지 않는다
            #expect(!SpacedQueryRule.joinableSingleLetterEndings.contains(Character(ending)), "\(ending)")
        }
    }

    @Test("한 글자 + 두 글자는 그대로 붙이지 않는다", arguments: ["주 기도", "주 위에"])
    func oneThenTwoStillRefused(query: String) {
        #expect(!SpacedQueryRule.allowsJoining(query))
    }

    @Test("4글자부터는 뒤 글자를 보지 않는다 — 그대로", arguments: ["주 이름 으", "말씀 대로", "오늘 날씨", "사랑 하는"])
    func fourLettersUnchanged(query: String) {
        #expect(SpacedQueryRule.allowsJoining(query))
    }

    @Test("목록은 한 글자짜리만 담는다")
    func endingsAreSingleLetters() {
        #expect(!SpacedQueryRule.joinableSingleLetterEndings.isEmpty)
        #expect(SpacedQueryRule.joinableSingleLetterEndings.allSatisfy { String($0).count == 1 })
    }
}
