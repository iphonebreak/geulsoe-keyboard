import Testing
@testable import TadakDomain

/// 키보드 배경 모양 — 키보드(KeyboardUI `KeyboardBackdrop.style`)와 설정 앱 그림(모형 키보드·테마 카드)이 함께 쓰는 판정(1.6.1).
@Suite("키보드 배경 모양")
struct KeyboardBackdropRuleTests {

    @Test("★ 펼친 화면 — 기본 테마에 모드 '시스템'이면 칠하지 않고, 그 밖은 테마 색에 둥근 모서리")
    func unfolded() {
        #expect(KeyboardBackdropRule.shape(isUnfoldedPhone: true, themeID: "system", appearance: .system, keysOnly: false) == .clear)
        #expect(KeyboardBackdropRule.shape(isUnfoldedPhone: true, themeID: "system", appearance: .light, keysOnly: false) == .rounded)
        #expect(KeyboardBackdropRule.shape(isUnfoldedPhone: true, themeID: "system", appearance: .dark, keysOnly: false) == .rounded)
        #expect(KeyboardBackdropRule.shape(isUnfoldedPhone: true, themeID: "midnight", appearance: .system, keysOnly: false) == .rounded)
    }

    @Test("★ 펼친 화면이 아니면 네모 그대로 — 일반 아이폰, 접은 듀오, 아이패드",
          arguments: ["system", "pure-light", "pure-dark", "midnight"], [Appearance.system, .light, .dark])
    func notUnfolded(themeID: String, appearance: Appearance) {
        #expect(KeyboardBackdropRule.shape(isUnfoldedPhone: false, themeID: themeID, appearance: appearance, keysOnly: false) == .square)
    }

    @Test("★ '키만 테마 색'이면 어느 화면이든 칠하지 않는다", arguments: [true, false])
    func keysOnly(unfolded: Bool) {
        for themeID in ["system", "midnight"] {
            for appearance in [Appearance.system, .light, .dark] {
                #expect(KeyboardBackdropRule.shape(isUnfoldedPhone: unfolded, themeID: themeID, appearance: appearance, keysOnly: true) == .clear)
            }
        }
    }

    @Test("모양의 값 — 칠하나, 모서리")
    func shapeValues() {
        #expect(KeyboardBackdropRule.Shape.square.isPainted && KeyboardBackdropRule.Shape.square.cornerRadius == 0)
        #expect(KeyboardBackdropRule.Shape.rounded.isPainted && KeyboardBackdropRule.Shape.rounded.cornerRadius == 16)
        #expect(!KeyboardBackdropRule.Shape.clear.isPainted && KeyboardBackdropRule.Shape.clear.cornerRadius == 0)
    }

    @Test("★ 설정 앱의 펼친 화면 판정 — 아이폰이고 **화면** 짧은 변이 600pt 이상(한 손 키보드 목록과 같은 기준 수)")
    func unfoldedPhoneInSettingsApp() {
        #expect(KeyboardBackdropRule.isUnfoldedPhone(isPhone: true, screenShortSide: 600))
        #expect(KeyboardBackdropRule.isUnfoldedPhone(isPhone: true, screenShortSide: KeypadPosition.wideScreenMinimumWidth))
        #expect(!KeyboardBackdropRule.isUnfoldedPhone(isPhone: true, screenShortSide: 599.9))   // 접은 듀오·일반 아이폰
        #expect(!KeyboardBackdropRule.isUnfoldedPhone(isPhone: false, screenShortSide: 820))    // 아이패드
        #expect(!KeyboardBackdropRule.isUnfoldedPhone(isPhone: true, screenShortSide: nil))     // 화면을 모름 — 예전 그림
    }
}
