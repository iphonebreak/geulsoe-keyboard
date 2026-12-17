import Foundation
import Testing
import TadakDomain

/// 배경을 칠하지 않을 때 쓰는 팔레트 — v1.6.0, PDR `docs/v1.6.0/design-reviews/keys-only-theme-color.md`
@Suite("배경을 칠하지 않을 때의 팔레트")
struct ThemeOnSystemPanelTests {

    private let base = ThemeSpec.Palette(
        keyboardBackground: "#111111", characterKey: "#222222", functionKey: "#333333", keyText: "#EEEEEE", accent: "#0000FF")

    @Test("따로 정한 키 색이 없으면 지금 팔레트 그대로다")
    func withoutOverrides() {
        #expect(base.characterKeyOnSystemPanel == nil && base.functionKeyOnSystemPanel == nil)
        #expect(base.onSystemPanel == base)
    }

    @Test("★ 따로 정한 값은 그 키 자리에만 들어간다 — 배경색·글자색·강조색은 그대로")
    func overridesReplaceOnlyKeys() {
        var both = base
        both.characterKeyOnSystemPanel = "#444444"
        both.functionKeyOnSystemPanel = "#555555"
        let resolved = both.onSystemPanel
        #expect([resolved.characterKey, resolved.functionKey] == ["#444444", "#555555"])
        #expect([resolved.keyboardBackground, resolved.keyText, resolved.accent] == ["#111111", "#EEEEEE", "#0000FF"])

        var functionOnly = base
        functionOnly.functionKeyOnSystemPanel = "#555555"
        #expect([functionOnly.onSystemPanel.characterKey, functionOnly.onSystemPanel.functionKey] == ["#222222", "#555555"])
    }

    @Test("★ 어두운 판에서만 쓰는 값은 키 표면에만 간다 — 칩과 줄이 쓰는 `onSystemPanel`에는 섞이지 않는다")
    func darkPanelValuesStayOnKeySurfaces() {
        var palette = base
        palette.characterKeyOnSystemPanel = "#444444"
        palette.characterKeyOnDarkPanel = "#FFFFFF4D"
        palette.functionKeyOnDarkPanel = "#FFFFFF29"
        #expect(palette.keySurfaces(onDarkPanel: true) == (character: "#FFFFFF4D", function: "#FFFFFF29"))
        #expect(palette.keySurfaces(onDarkPanel: false) == (character: "#444444", function: "#333333"))
        #expect([palette.onSystemPanel.characterKey, palette.onSystemPanel.functionKey] == ["#444444", "#333333"])
    }

    @Test("어두운 판 값이 없으면 판 위 값, 그것도 없으면 원래 키 색 — 문자 키와 기능 키가 따로 물러난다")
    func darkPanelFallsBack() {
        #expect(base.keySurfaces(onDarkPanel: true) == (character: "#222222", function: "#333333"))
        var palette = base
        palette.functionKeyOnSystemPanel = "#555555"
        palette.characterKeyOnDarkPanel = "#FFFFFF33"
        #expect(palette.keySurfaces(onDarkPanel: true) == (character: "#FFFFFF33", function: "#555555"))
    }

    @Test("새 값이 없는 테마 JSON도 읽히고, 있으면 읽힌다")
    func decodes() throws {
        let old = ##"{"keyboardBackground":"#111111","characterKey":"#222222","functionKey":"#333333","keyText":"#EEEEEE","accent":"#0000FF"}"##
        #expect(try JSONDecoder().decode(ThemeSpec.Palette.self, from: Data(old.utf8)) == base)
        let new = old.dropLast() + ##","functionKeyOnSystemPanel":"#555555"}"##
        #expect(try JSONDecoder().decode(ThemeSpec.Palette.self, from: Data(new.utf8)).onSystemPanel.functionKey == "#555555")
        let darkPanel = old.dropLast() + ##","characterKeyOnDarkPanel":"#FFFFFF4D","functionKeyOnDarkPanel":"#FFFFFF29"}"##
        #expect(try JSONDecoder().decode(ThemeSpec.Palette.self, from: Data(darkPanel.utf8)).keySurfaces(onDarkPanel: true)
            == (character: "#FFFFFF4D", function: "#FFFFFF29"))
    }

    @Test("iOS 판의 대표 색 — 설정 앱의 그림이 배경 자리에 쓴다")
    func panelColors() {
        #expect(ThemeSpec.systemPanelLight == "#E2E3E8")
        #expect(ThemeSpec.systemPanelDark == "#222223")
    }
}
