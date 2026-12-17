import Testing
import Foundation
import TadakDomain
@testable import TadakData

/// 배경을 칠하지 않을 때의 테마 색 — v1.6.0, PDR `docs/v1.6.0/design-reviews/keys-only-theme-color.md`.
///
/// 배경을 안 칠하면 키가 iOS 키보드 판 위에 바로 놓인다. 판에 묻히는 키가 없는지를 **싣는 테마 전부**에 건다 —
/// 새 테마를 더했는데 판 위에서 쓰는 값(`…OnSystemPanel`, `…OnDarkPanel`)이 필요하면 여기서 떨어진다.
@Suite("배경을 칠하지 않을 때의 테마 색")
struct ThemeSystemPanelTests {

    // MARK: 기준 — 색을 다시 정하면 여기와 맨 아래 시험의 값만 바꾼다

    /// 잰 밝은 판의 색 — 양 끝은 듀오(iOS 27.1 시뮬레이터), 가운데 둘은 SE2(iOS 17). 양 끝만 보면 그 사이의 회색 키가 통과한다
    private static let lightPanels = [ThemeSpec.systemPanelLight, "#D2D4D9", "#CBCDD2", "#C4C6CB"]
    /// 어두운 판의 색 — 앞의 둘은 듀오에서, 마지막은 SE2에서 뒤 화면이 흰색일 때 쟀다. 가운데 둘은 사이를 메운 값이다
    private static let darkPanels = [ThemeSpec.systemPanelDark, "#373737", "#454545", "#555555", "#6F6F6F"]
    /// 밝은 판에서 라이트 팔레트의 키가 판과 이만큼은 달라야 한다. 1.25로 올리면 손대지 않은 시스템 테마의 기능 키(1.245)가 떨어진다
    private static let minimumOnLightPanel = 1.14
    /// 밝은 판에 다크 팔레트가 놓여도(모드를 다크로 고정) 이만큼은 달라야 한다
    private static let minimumOnLightPanelWhenFixed = 1.07
    /// 어두운 판에서는 명암이 이만큼 벌어지거나, 모자라면 색 차이가 커야 한다(회색 판 위의 남색처럼).
    /// 색 차이가 15면 판과 밝기가 같은 미드나이트의 칠할 때 기능 키(15.3)가 통과한다
    private static let minimumOnDarkPanel = 1.25
    private static let minimumColorDifference = 16.0
    private static let minimumBetweenKeys = 1.35
    /// 반투명 키는 판이 밝아질수록 둘 사이가 좁아진다
    private static let minimumBetweenKeysOnDarkPanel = 1.25
    private static let minimumText = 4.5
    /// 판이 이보다 밝아지면 흰 글자 기준을 못 채운다 — 애플 키보드가 2.8이다
    private static let minimumTextOnBrightDarkPanel = 2.75

    // MARK: 계산

    private struct Case {
        let name: String
        let palette: ThemeSpec.Palette
        let isDark: Bool
    }

    private static func cases() throws -> [Case] {
        let themes = BundledThemeRepository().availableThemes()
        try #require(themes.count >= 4, "번들 테마를 못 읽었다")
        return themes.flatMap { theme in
            [Case(name: "\(theme.id) 라이트", palette: theme.light, isDark: false), Case(name: "\(theme.id) 다크", palette: theme.dark, isDark: true)]
        }
    }

    /// 어느 판에서 묻히는 키의 이름 — `keys`는 화면에 칠하는 키 색 둘
    private static func buried(
        _ name: String, _ keys: (character: String, function: String), on panels: [String], isBuried: (PanelColor, PanelColor) -> Bool
    ) -> Set<String> {
        Set(panels.map { PanelColor($0) }.flatMap { panel in
            [("문자 키", keys.character), ("기능 키", keys.function)]
                .filter { isBuried(PanelColor($0.1, on: panel), panel) }.map { "\(name) \($0.0)" }
        })
    }

    private static func buriedOnLightPanel(_ item: Case, _ keys: (character: String, function: String)) -> Set<String> {
        let minimum = item.isDark ? minimumOnLightPanelWhenFixed : minimumOnLightPanel
        return buried(item.name, keys, on: lightPanels) { $0.contrast(with: $1) < minimum }
    }

    private static func buriedOnDarkPanel(_ item: Case, _ keys: (character: String, function: String)) -> Set<String> {
        buried(item.name, keys, on: darkPanels) {
            $0.contrast(with: $1) < minimumOnDarkPanel && $0.difference(from: $1) < minimumColorDifference
        }
    }

    @Test("색 차이 계산이 논문(Sharma 2005)의 값과 같다")
    func colorDifferenceFormula() {
        let samples: [([Double], [Double], Double)] = [
            ([50, 2.6772, -79.7751], [50, 0, -82.7485], 2.0425),
            ([50, 2.5, 0], [61, -5, 29], 22.8977),
            ([50, 2.5, 0], [56, -27, -3], 31.9030),
            ([60.2574, -34.0099, 36.2677], [60.4626, -34.1751, 39.4387], 1.2644),
            ([22.7233, 20.0904, -46.6940], [23.0331, 14.9730, -42.5619], 2.0373),
            ([2.0776, 0.0795, -1.1350], [0.9033, -0.0636, -0.5514], 0.9082),
        ]
        for (x, y, expected) in samples { #expect(abs(PanelColor.ciede2000(x, y) - expected) < 0.0001) }
    }

    @Test("★ 밝은 판에서 문자 키와 기능 키가 묻히지 않는다 — 모드를 다크로 고정했을 때도")
    func keysStandOutOnLightPanel() throws {
        for item in try Self.cases() { #expect(Self.buriedOnLightPanel(item, item.palette.keySurfaces(onDarkPanel: false)) == []) }
    }

    @Test("★ 어두운 판이 뒤 화면에 따라 밝아져도 키가 묻히지 않는다 — 명암이 벌어지거나 색이 다르다")
    func keysStandOutOnDarkPanel() throws {
        for item in try Self.cases() { #expect(Self.buriedOnDarkPanel(item, item.palette.keySurfaces(onDarkPanel: true)) == []) }
    }

    @Test("★ 어느 판에서든 문자 키와 기능 키가 서로 구별되고, 두 키 위의 글자가 읽힌다", arguments: [false, true])
    func keysDifferAndTextReads(onDarkPanel: Bool) throws {
        for item in try Self.cases() { for hex in onDarkPanel ? Self.darkPanels : Self.lightPanels {
            let panel = PanelColor(hex), keys = item.palette.keySurfaces(onDarkPanel: onDarkPanel)
            let character = PanelColor(keys.character, on: panel), function = PanelColor(keys.function, on: panel)
            #expect(character.contrast(with: function) >= (onDarkPanel ? Self.minimumBetweenKeysOnDarkPanel : Self.minimumBetweenKeys), "\(item.name) \(hex)")
            let minimum = onDarkPanel && ![ThemeSpec.systemPanelDark, "#373737"].contains(hex) ? Self.minimumTextOnBrightDarkPanel : Self.minimumText
            for key in [character, function] { #expect(PanelColor(item.palette.keyText).contrast(with: key) >= minimum, "\(item.name) \(hex)") }
        } }
    }

    @Test("★ 칩·판의 줄·단추·확대 미리보기가 쓰는 색은 불투명하다 — 반투명은 키 표면에만, 어두운 판에서만")
    func surfacesWithoutPanelAreOpaque() throws {
        for item in try Self.cases() {
            let palette = item.palette.onSystemPanel, onLight = item.palette.keySurfaces(onDarkPanel: false)
            for hex in [palette.characterKey, palette.functionKey, onLight.character, onLight.function] { #expect(hex.count == 7, "\(item.name) \(hex)") }
            #expect(onLight == (character: palette.characterKey, function: palette.functionKey))
            for hex in [palette.characterKey, palette.functionKey] {
                #expect(PanelColor(palette.keyText).contrast(with: PanelColor(hex)) >= Self.minimumText, "\(item.name)")
            }
        }
    }

    @Test("기준이 뜻을 잃지 않았다 — 칠할 때의 색과 앞 시안의 불투명한 색이면 알고 있던 자리들이 걸린다")
    func earlierColorsWouldFail() throws {
        let cases = try Self.cases()
        func painted(_ item: Case) -> (character: String, function: String) { (item.palette.characterKey, item.palette.functionKey) }
        func opaque(_ item: Case) -> (character: String, function: String) { (item.palette.onSystemPanel.characterKey, item.palette.onSystemPanel.functionKey) }
        let onLight = cases.reduce(into: Set<String>()) { $0.formUnion(Self.buriedOnLightPanel($1, painted($1))) }
        #expect(onLight.isSuperset(of: ["pure-light 라이트 기능 키", "pure-light 다크 기능 키"]))
        let onDark = cases.reduce(into: Set<String>()) { $0.formUnion(Self.buriedOnDarkPanel($1, opaque($1))) }
        #expect(onDark.isSuperset(of: ["system 다크 문자 키", "system 다크 기능 키", "pure-dark 다크 문자 키", "pure-dark 라이트 기능 키"]))
        let paintedOnDark = cases.reduce(into: Set<String>()) { $0.formUnion(Self.buriedOnDarkPanel($1, painted($1))) }
        #expect(paintedOnDark.contains("midnight 다크 기능 키"))
        let midnight = try #require(cases.first { $0.name == "midnight 다크" }).palette
        #expect(PanelColor(midnight.characterKey).contrast(with: PanelColor(midnight.functionKey)) < Self.minimumBetweenKeys)
    }

    // MARK: 값

    @Test("칠할 때의 색은 그대로이고, 판 위에서 쓰는 값은 정한 팔레트에만 있다")
    func shippedValues() {
        let repository = BundledThemeRepository()
        func overrides(_ palette: ThemeSpec.Palette) -> [String?] {
            [palette.characterKeyOnSystemPanel, palette.functionKeyOnSystemPanel, palette.characterKeyOnDarkPanel, palette.functionKeyOnDarkPanel]
        }
        let midnight = repository.theme(id: "midnight"), pureDark = repository.theme(id: "pure-dark")
        let pureLight = repository.theme(id: "pure-light"), system = repository.theme(id: "system")
        #expect([midnight.dark.characterKey, midnight.dark.functionKey] == ["#303462", "#1D2040"])
        #expect([system.dark.characterKey, system.dark.functionKey] == ["#6B6B6D", "#454547"])
        #expect(overrides(system.light) == [nil, nil, nil, nil])
        #expect(overrides(system.dark) == [nil, "#505052", "#FFFFFF4D", "#FFFFFF29"])
        #expect(overrides(pureLight.light) == [nil, "#ADB2BC", nil, nil])
        #expect(overrides(pureLight.dark) == [nil, "#ADB2BC", nil, nil])
        #expect(overrides(pureDark.light) == [nil, nil, "#FFFFFF33", "#000000"])
        #expect(overrides(pureDark.dark) == ["#4C4C50", "#000000", "#FFFFFF33", nil])
        #expect(overrides(midnight.light) == [nil, nil, nil, nil])
        #expect(overrides(midnight.dark) == ["#3D4180", "#272A51", nil, nil])
    }
}
