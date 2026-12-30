#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 배경을 칠하지 않을 때의 색 — v1.6.0, PDR `docs/v1.6.0/design-reviews/keys-only-theme-color.md`.
///
/// 규칙은 둘이다: 바탕 없이 판 위에 놓인 것은 판이 밝으면 검정·어두우면 흰색(`backdropText`), 키와 자기 바탕이 있는 것은 테마 색.
/// **한계**: macOS SwiftUI 렌더다 — iOS 판 위의 실제 모습은 실기 몫이다.
@MainActor
@Suite("배경을 칠하지 않을 때의 색")
struct KeysOnlyThemeTests {

    nonisolated private static let modes: [Appearance] = [.system, .light, .dark]
    private static let size = CGSize(width: 393, height: 246)

    // MARK: 색 규칙

    @Test("★ 배경을 칠하면 — 배경 위 글자색은 키 글자색이고 나머지 색도 팔레트 그대로다(네 테마 × 세 모드 × 밝고 어두운 화면)",
          arguments: ShippedThemes.ids, modes)
    func paintedUsesPalette(themeID: String, mode: Appearance) throws {
        let spec = try ShippedThemes.theme(themeID)
        for scheme in [ColorScheme.light, .dark] {
            let theme = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: scheme)
            let palette = mode == .dark || (mode == .system && scheme == .dark) ? spec.dark : spec.light
            #expect(theme.paintsBackground)
            #expect(theme.backdropText == theme.keyText)
            #expect([theme.characterKeySurface, theme.functionKeySurface] == [theme.characterKey, theme.functionKey])
            for (role, opacity) in [(BackdropTextRole.notice, 0.6), (.moreCount, 0.55), (.panelHeader, 0.7), (.close, 0.6), (.unselectedCategory, 0.45)] {
                #expect(theme.backdropText(role) == theme.keyText.opacity(opacity), "\(role)")
            }
            #expect([theme.keyboardBackground, theme.characterKey, theme.functionKey, theme.keyText, theme.accent]
                == [palette.keyboardBackground, palette.characterKey, palette.functionKey, palette.keyText, palette.accent].map { Color(hex: $0) })
        }
    }

    @Test("★ 배경을 안 칠하면 — 배경 위 글자색은 모드가 아니라 화면 밝기를 따르고, 키는 판 위에서 쓰는 색이다", arguments: ShippedThemes.ids, modes)
    func unpaintedFollowsPanel(themeID: String, mode: Appearance) throws {
        let spec = try ShippedThemes.theme(themeID)
        for scheme in [ColorScheme.light, .dark] {
            let theme = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: scheme, paintsBackground: false)
            let palette = mode == .dark || (mode == .system && scheme == .dark) ? spec.dark : spec.light
            #expect(!theme.paintsBackground)
            #expect(theme.backdropText == (scheme == .dark ? .white : .black))
            #expect([theme.characterKey, theme.functionKey]
                == [palette.onSystemPanel.characterKey, palette.onSystemPanel.functionKey].map { Color(hex: $0) })
            // 키 표면은 화면 밝기로 고른다 — 다크로 고정해도 밝은 판이면 반투명 흰색이 아니다(흰 글자가 안 읽힌다)
            let surfaces = palette.keySurfaces(onDarkPanel: scheme == .dark)
            #expect([theme.characterKeySurface, theme.functionKeySurface] == [surfaces.character, surfaces.function].map { Color(hex: $0) })
            if scheme == .light { #expect([theme.characterKeySurface, theme.functionKeySurface] == [theme.characterKey, theme.functionKey]) }
            // 고른 칩의 글자가 배경색을 쓴다 — 배경을 안 칠해도 비우거나 바꾸지 않는다
            #expect([theme.keyboardBackground, theme.keyText, theme.accent]
                == [palette.keyboardBackground, palette.keyText, palette.accent].map { Color(hex: $0) })
        }
    }

    @Test("칠하는 모양은 네모와 둥근 것 둘이다")
    func paintedStyles() {
        #expect(KeyboardBackdrop.square.isPainted && KeyboardBackdrop.rounded.isPainted && !KeyboardBackdrop.clear.isPainted)
    }

    /// 판의 색(`ThemeSystemPanelTests`와 같은 아홉) — 어두운 판은 뒤 화면에 따라 `#6F6F6F`(SE2, iOS 17)까지 밝아진다
    nonisolated private static let panels: [(dark: Bool, hex: String)] =
        [ThemeSpec.systemPanelLight, "#D2D4D9", "#CBCDD2", "#C4C6CB"].map { (false, $0) }
        + [ThemeSpec.systemPanelDark, "#373737", "#454545", "#555555", "#6F6F6F"].map { (true, $0) }

    @Test("★ 배경 위 흐린 글자가 잰 판 모두에서 보인다 — 글자는 4.5, 아이콘은 3, 가장 밝은 어두운 판의 흐린 글자만 3.8")
    func backdropTextReads() throws {
        let spec = try ShippedThemes.theme("midnight")
        for panel in Self.panels { for mode in Self.modes {
            let theme = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: panel.dark ? .dark : .light, paintsBackground: false)
            let faint = panel.hex == "#6F6F6F" ? 3.8 : 4.5
            let looks: [(color: Color, minimum: Double)] = [(theme.backdropText, 4.5)]
                + [theme.backdropText(.notice), theme.backdropText(.moreCount), theme.backdropText(.panelHeader)].map { ($0, faint) }
                + [theme.backdropText.opacity(0.85), theme.backdropText(.close), theme.backdropText(.unselectedCategory)].map { ($0, 3) }
            for (index, look) in looks.enumerated() {
                #expect(Self.contrast(look.color, on: Color(hex: panel.hex)) >= look.minimum, "\(panel.hex) \(index)")
            }
        } }
        // 올리기 전의 진하기면 가장 밝은 어두운 판에서 걸린다
        for (opacity, minimum) in [(0.6, 3.8), (0.7, 3.8), (0.6, 3), (0.45, 3)] {
            #expect(Self.contrast(.white.opacity(opacity), on: Color(hex: "#6F6F6F")) < minimum)
        }
    }

    @Test("★ 흐린 글자의 진하기는 판이 어두울 때만 올라간다 — 밝은 판에서는 '+22'만 0.6", arguments: modes)
    func backdropTextOpacities(mode: Appearance) throws {
        let expected: [(BackdropTextRole, light: Double, dark: Double)] = [
            (.notice, 0.6, 0.8), (.moreCount, 0.6, 0.8), (.panelHeader, 0.7, 0.8), (.close, 0.6, 0.65), (.unselectedCategory, 0.45, 0.65),
        ]
        #expect(expected.count == BackdropTextRole.allCases.count)
        for id in ShippedThemes.ids {
            let spec = try ShippedThemes.theme(id)
            for (role, light, dark) in expected {
                let onLight = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: .light, paintsBackground: false)
                let onDark = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: .dark, paintsBackground: false)
                #expect(onLight.backdropText(role) == Color.black.opacity(light), "\(role)")
                #expect(onDark.backdropText(role) == Color.white.opacity(dark), "\(role)")
            }
        }
    }

    private static func contrast(_ text: Color, on panel: Color) -> Double {
        func channels(_ color: Color) -> [Double] {
            let color = NSColor(color).usingColorSpace(.sRGB) ?? .magenta
            return [color.redComponent, color.greenComponent, color.blueComponent].map { Double($0) }
        }
        func luminance(_ rgb: [Double]) -> Double {
            zip([0.2126, 0.7152, 0.0722], rgb).reduce(0) { $0 + $1.0 * ($1.1 <= 0.03928 ? $1.1 / 12.92 : pow(($1.1 + 0.055) / 1.055, 2.4)) }
        }
        let back = channels(panel)
        let opacity = Double((NSColor(text).usingColorSpace(.sRGB) ?? .magenta).alphaComponent)
        let mixed = zip(channels(text), back).map { $0 * opacity + $1 * (1 - opacity) }
        let (a, b) = (luminance(mixed), luminance(back))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    // MARK: 키 표면 색이 가는 자리

    /// 어두운 판의 키 표면 색만 바꿔 볼 테마 — 칩과 줄이 쓰는 색은 `#606060`, `#303030`
    private static func surfaceProbe(_ surface: String?) -> ThemeSpec {
        let palette = ThemeSpec.Palette(
            keyboardBackground: "#000000", characterKey: "#606060", functionKey: "#303030", keyText: "#FFFFFF", accent: "#0000FF",
            characterKeyOnDarkPanel: surface, functionKeyOnDarkPanel: surface)
        return ThemeSpec(id: "probe", displayName: "probe", light: palette, dark: palette)
    }

    @Test("★ 키 표면의 색은 툴바와 판에 새지 않는다 — 칩, 배지, 줄, 단추가 그대로다", arguments: KeyboardScreen.allCases)
    func surfaceColorStaysOnKeys(screen: KeyboardScreen) throws {
        let red = try unpainted(screen, Self.surfaceProbe("#FF0000"), dark: true), green = try unpainted(screen, Self.surfaceProbe("#00FF00"), dark: true)
        let toolbarBytes = Int(KeyboardRootView.toolbarHeight) * 2 * red.width * 4
        #expect(red.pixels.prefix(toolbarBytes) == green.pixels.prefix(toolbarBytes), "툴바")
        // 자판이 보이는 화면만 달라진다 — 판이 자판을 가린 화면은 통째로 같다
        let state = try screen.state(theme: Self.surfaceProbe(nil))
        let showsPanel = state.showsEmojiPanel || state.emojiAlternatives != nil || state.showsClipboardPanel || state.showsBibleSearchPanel
            || state.snippetSearchPanel != nil || state.showsSnippetCandidatesPanel
        #expect((red == green) == showsPanel)
    }

    @Test("★ 자판의 모든 키와 지구본 키가 키 표면의 색을 쓴다 — 밝은 화면이거나 배경을 칠하면 쓰지 않는다", arguments: [KeyboardScreen.tools, .cheonjiin, .numberPad])
    func everyKeyUsesSurface(screen: KeyboardScreen) throws {
        func opaqueKeys(_ picture: ScreenPicture) -> Int {
            picture.count { picture.rgba($0, $1) == [0x60, 0x60, 0x60, 255] || picture.rgba($0, $1) == [0x30, 0x30, 0x30, 255] }
        }
        #expect(opaqueKeys(try unpainted(screen, Self.surfaceProbe("#FF0000"), dark: true)) == 0)
        #expect(opaqueKeys(try unpainted(screen, Self.surfaceProbe("#FF0000"), dark: false)) > 10_000)
        let painted = try screen.state(theme: Self.surfaceProbe("#FF0000"))
        #expect(opaqueKeys(try ScreenPicture.draw(KeyboardScreen.root(painted), size: Self.size, dark: true)) > 10_000)
    }

    /// 여섯 색이 모두 다른 테마 — 키가 어느 색을 썼는지 그림에서 바로 갈린다
    private static let pressedProbe: ThemeSpec = {
        let palette = ThemeSpec.Palette(
            keyboardBackground: "#000000", characterKey: "#C80000", functionKey: "#00C800", keyText: "#FFFFFF", accent: "#0000FF",
            characterKeyOnSystemPanel: "#C8C800", functionKeyOnSystemPanel: "#00C8C8",
            characterKeyOnDarkPanel: "#FFFFFF66", functionKeyOnDarkPanel: "#FF00FF66")
        return ThemeSpec(id: "pressed", displayName: "pressed", light: palette, dark: palette)
    }()

    @Test("★ 누르는 중인 키 — 가만히 있을 때와 같은 색이 60%로 옅어질 뿐이다(칠함, 밝은 판, 어두운 판)", arguments: [false, true], [false, true])
    func pressedKeyKeepsSurface(keysOnly: Bool, dark: Bool) throws {
        let theme = ResolvedTheme(spec: Self.pressedProbe, appearance: .system, systemColorScheme: dark ? .dark : .light, paintsBackground: !keysOnly)
        /// 색의 빨강, 초록, 파랑에 불투명도를 곱한 값 — 밑에 깔린 검정 그림자는 이 셋을 바꾸지 않는다
        func channels(_ color: Color) -> [Int] {
            let color = NSColor(color).usingColorSpace(.sRGB) ?? .black
            return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * color.alphaComponent * 255).rounded()) }
        }
        func draw(pressed: String?) throws -> ScreenPicture {
            let state = try KeyboardScreen.tools.state(theme: Self.pressedProbe)
            state.themeColorsKeysOnly = keysOnly
            state.showsKeyPreview = false
            return try ScreenPicture.draw(
                KeyboardScreen.root(state).environment(\.keyPreviewPinnedKeyIDForTesting, pressed), size: Self.size, dark: dark)
        }
        func count(_ color: Color, in picture: ScreenPicture) -> Int {
            let wanted = channels(color)
            return picture.count { x, y in zip(picture.rgba(x, y), wanted).allSatisfy { abs($0 - $1) <= 1 } }
        }
        let keys = try KeyboardScreen.tools.state(theme: Self.pressedProbe).layout.rows.joined()
        let resting = try draw(pressed: nil)
        for isFunctionKey in [false, true] {
            let key = try #require(keys.first { $0.isFunctionKey == isFunctionKey && $0.event != .spacer })
            let surface = isFunctionKey ? theme.functionKeySurface : theme.characterKeySurface
            let pressed = try draw(pressed: key.id)
            // 키 하나의 바탕이 통째로(글자와 모서리만 빼고) 옮겨 간다
            let faded = count(surface.opacity(0.6), in: pressed) - count(surface.opacity(0.6), in: resting)
            let left = count(surface, in: resting) - count(surface, in: pressed)
            #expect(faded > 4_000, "\(key.id)")
            #expect(abs(faded - left) < 400, "\(key.id) \(faded) \(left)")
        }
    }

    @Test("★ 누르는 동안의 진하기 — 안 칠하고, 화면이 어둡고, 기능 키가 검정인 퓨어 다크에서만 35%다", arguments: ShippedThemes.ids, modes)
    func pressedOpacity(themeID: String, mode: Appearance) throws {
        let spec = try ShippedThemes.theme(themeID)
        for scheme in [ColorScheme.light, .dark] { for paints in [true, false] {
            let theme = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: scheme, paintsBackground: paints)
            let isBlackOnDarkPanel = themeID == "pure-dark" && scheme == .dark && !paints
            #expect(theme.functionKeyPressedOpacity == (isBlackOnDarkPanel ? 0.35 : 0.6), "\(scheme) 칠함 \(paints)")
        } }
        // 테마 이름이 아니라 색으로 정한다 — 검정에 가까워도 검정이 아니면, 문자 키만 검정이면 그대로다
        for (character, function, expected) in [("#4C4C50", "#000000", 0.35), ("#4C4C50", "#010101", 0.6), ("#000000", "#303030", 0.6)] {
            let palette = ThemeSpec.Palette(keyboardBackground: "#000000", characterKey: character, functionKey: function, keyText: "#FFFFFF", accent: "#0000FF")
            let probe = ThemeSpec(id: "probe", displayName: "probe", light: palette, dark: palette)
            #expect(ResolvedTheme(spec: probe, appearance: mode, systemColorScheme: .dark, paintsBackground: false).functionKeyPressedOpacity == expected)
            // 배경을 칠하면 검은 기능 키를 가진 테마라도 그대로다 — 지금 싣는 테마에는 없는 조합이다
            #expect(ResolvedTheme(spec: probe, appearance: mode, systemColorScheme: .dark).functionKeyPressedOpacity == 0.6)
        }
    }

    @Test("★ 퓨어 다크의 검은 기능 키를 누르면 35%로 그려지고, 문자 키는 60% 그대로다")
    func pressedBlackKey() throws {
        func draw(pressed: String?) throws -> ScreenPicture {
            let state = try KeyboardScreen.tools.state(theme: try ShippedThemes.theme("pure-dark"))
            state.themeColorsKeysOnly = true
            return try ScreenPicture.draw(
                KeyboardScreen.root(state).environment(\.keyPreviewPinnedKeyIDForTesting, pressed), size: Self.size, dark: true)
        }
        /// 바탕색이 `value`(불투명도를 곱한 무채색)이고 불투명도가 `alpha`인 자리 — 반투명한 바탕 밑에는 키 그림자가 비쳐 불투명도가 조금 더 높다
        func count(_ value: Int, alpha: ClosedRange<Int>, in picture: ScreenPicture) -> Int {
            picture.count { x, y in
                let pixel = picture.rgba(x, y)
                return pixel.prefix(3).allSatisfy { abs($0 - value) <= 1 } && alpha.contains(pixel[3])
            }
        }
        let keys = try KeyboardScreen.tools.state(theme: try ShippedThemes.theme("pure-dark")).layout.rows.joined()
        let function = try draw(pressed: try #require(keys.first { $0.isFunctionKey }).id)
        // 35%와 밑에 비치는 키 그림자 = 37%(95). 60%였다면 64%(163)
        #expect(count(0, alpha: 90...100, in: function) > 4_000)
        #expect(count(0, alpha: 150...190, in: function) < 200)
        let character = try draw(pressed: try #require(keys.first { !$0.isFunctionKey && $0.event != .spacer }).id)
        #expect(count(31, alpha: 31...45, in: character) > 4_000, "흰색 20%의 60%")
        #expect(count(0, alpha: 90...100, in: character) < 200)
    }

    /// 앱은 KeyboardUI를 쓰지 않아 모형 키보드가 규칙을 베껴 쓴다. 앱 타깃은 패키지 시험이 못 돌리므로 소스로 본다
    @Test("설정 앱의 모형 키보드도 누르는 동안의 진하기를 같은 조건으로 고른다")
    func mockKeyboardMirrorsPressedOpacity() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../App/Settings/MockKeyboardView.swift").standardizedFileURL
        let source = try String(contentsOf: url, encoding: .utf8)
        // `unpainted` = 배경을 칠하지 않음(`KeyboardBackdropRule.shape`, 1.6.1) — 키보드의 `!paintsBackground`와 같은 조건
        #expect(source.contains(##"functionKeyPressedOpacity = unpainted && isDarkPanel && functionKeySurface == Color(themeHex: "#000000") ? 0.35 : 0.6"##))
        #expect(source.contains("let unpainted = !shape.isPainted"))
        // ★ 칠하나·모서리는 키보드와 같은 함수 하나(TadakDomain `KeyboardBackdropRule`, 1.6.1) — 그림 쪽에 규칙을 따로 두지 않는다
        let card = try String(contentsOf: url.deletingLastPathComponent().appendingPathComponent("ThemePreviewCard.swift"), encoding: .utf8)
        for text in [source, card] {
            #expect(text.contains("KeyboardBackdropRule.shape(isUnfoldedPhone:"))
            #expect(!text.contains("\"system\""))   // 기본 테마 id를 그림 쪽에서 견주지 않는다
        }
        #expect(source.contains("base.opacity(key.isFunctionKey ? palette.functionKeyPressedOpacity : 0.6)"))
    }

    @Test("★ 확대 미리보기는 불투명하다 — 키와 글자 위에 뜨므로 비치면 안 읽힌다")
    func previewIsOpaque() throws {
        func bubble(_ surface: String) throws -> ScreenPicture {
            let theme = ResolvedTheme(spec: Self.surfaceProbe(surface), appearance: .system, systemColorScheme: .dark, paintsBackground: false)
            return try ScreenPicture.draw(
                KeyPreviewBubble(label: "ㄱ", keySize: CGSize(width: 35, height: 46), theme: theme).frame(width: 35, height: 46).padding(.top, 54), size: CGSize(width: 100, height: 100), dark: true)
        }
        let picture = try bubble("#FF0000")
        #expect(try bubble("#00FF00") == picture)
        #expect(picture.count { picture.rgba($0, $1) == [0x60, 0x60, 0x60, 255] } > 1_000)
    }

    // MARK: 판 위에 테마 색이 남은 자리

    /// 키 글자색·강조색만 바꿔 볼 테마
    private static func probe(keyText: String, accent: String = "#0000FF") -> ThemeSpec {
        let palette = ThemeSpec.Palette(
            keyboardBackground: "#000000", characterKey: "#606060", functionKey: "#303030", keyText: keyText, accent: accent)
        return ThemeSpec(id: "probe", displayName: "probe", light: palette, dark: palette)
    }

    private func unpainted(_ screen: KeyboardScreen, _ spec: ThemeSpec, dark: Bool) throws -> ScreenPicture {
        let state = try screen.state(theme: spec)
        state.themeColorsKeysOnly = true
        try #require(!state.backdrop.isPainted)
        // 지구본 자리의 네모는 키 안쪽에만 — 둥근 모서리 밖으로 나가면 그 자리가 걸린다
        return try ScreenPicture.draw(KeyboardScreen.root(state) { AnyView($0.padding(8)) }, size: Self.size, dark: dark)
    }

    /// 키 글자색을 쓴 자리(자홍과 초록이 다르게 나온 픽셀) 가운데 **자기 바탕이 없는** 첫 자리 — 글자를 투명하게 했을 때 아무것도 안 남는 곳
    private func bareKeyText(_ draw: (ThemeSpec) throws -> ScreenPicture) throws -> (used: Int, bare: CGPoint?) {
        let magenta = try draw(Self.probe(keyText: "#FF00FF")), green = try draw(Self.probe(keyText: "#00FF00"))
        let without = try draw(Self.probe(keyText: "#00000000"))
        var used = 0
        var bare: CGPoint?
        for i in stride(from: 0, to: magenta.pixels.count, by: 4)
        where magenta.pixels[i] != green.pixels[i] || magenta.pixels[i + 1] != green.pixels[i + 1] {
            used += 1
            if bare == nil, without.pixels[i + 3] < 255 { bare = CGPoint(x: i / 4 % magenta.width, y: i / 4 / magenta.width) }
        }
        return (used, bare)
    }

    @Test("★ 판 위에 키 글자색이 바로 놓인 자리가 없다 — 키 글자색을 쓴 곳에는 모두 자기 바탕이 있다", arguments: KeyboardScreen.allCases, [false, true])
    func noKeyTextOnPanel(screen: KeyboardScreen, dark: Bool) throws {
        let result = try bareKeyText { try unpainted(screen, $0, dark: dark) }
        #expect(result.used > 0, "키 글자색을 하나도 안 썼다면 이 시험은 아무것도 못 본다")
        #expect(result.bare == nil, "바탕 없이 키 글자색이 놓인 자리(픽셀) \(String(describing: result.bare))")
    }

    @Test("★ 지구본 키의 그림은 배경을 안 칠해도 키 글자색이다 — 자기 바탕인 키 위에 놓인다", arguments: [false, true])
    func globeKeepsKeyText(dark: Bool) throws {
        func keyTextPixels(_ globe: @escaping (Color) -> AnyView) throws -> Int {
            let state = try KeyboardScreen.numberPad.state(theme: Self.probe(keyText: "#FF00FF"))
            state.themeColorsKeysOnly = true
            let picture = try ScreenPicture.draw(KeyboardScreen.root(state, globe: globe), size: Self.size, dark: dark)
            return picture.count { picture.rgba($0, $1) == [255, 0, 255, 255] }
        }
        // 받은 색으로 칠한 네모가 숫자 글자보다 얼마나 더 나오나
        let digits = try keyTextPixels { _ in AnyView(Color.clear) }
        #expect(try keyTextPixels { AnyView($0.padding(8)) } > digits + 2_000)
    }

    @Test("★ 길게 눌렀을 때의 점선도 — 채움글 칩의 점선은 칩 바깥이라 판 위에 놓인다")
    func noKeyTextInArmedOutline() throws {
        let snippet = SnippetSuggestion(trigger: "새해인사", title: "새해 인사", body: "본문", alternativeCount: 2)
        let emoji = WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "차", alternativeCount: 22)
        let size = CGSize(width: 300, height: 60)
        func resolved(_ spec: ThemeSpec) -> ResolvedTheme {
            ResolvedTheme(spec: spec, appearance: .system, systemColorScheme: .light, paintsBackground: false)
        }
        let chip = try bareKeyText { try ScreenPicture.draw(SnippetChipFace(suggestion: snippet, theme: resolved($0), isArmed: true), size: size) }
        #expect(chip.used > 0)
        #expect(chip.bare == nil, "\(String(describing: chip.bare))")
        for candidate in emoji {
            let face = try bareKeyText {
                try ScreenPicture.draw(EmojiWordChipFace(candidate: candidate, theme: resolved($0), padding: 6, isArmed: true), size: size)
            }
            #expect(face.used == 0, "이모지 칩에는 바탕이 없다 — 키 글자색이 하나도 없어야 한다")
        }
    }

    /// 빈 최근 사용 안내는 사용자가 그 탭을 눌러야 나와 그려 볼 수 없다 — 소스로 본다
    @Test("이모지 판 — 판의 단추 말고는 키 글자색을 쓰지 않는다")
    func emojiPanelSource() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/KeyboardUI/EmojiGridView.swift").standardizedFileURL
        let source = try String(contentsOf: url, encoding: .utf8)
        let panel = try #require(source.components(separatedBy: "struct PanelBarButton").first)
        #expect(panel.contains("Text(emptyRecentMessage)"))
        #expect(!panel.contains("theme.keyText"))
        #expect(panel.components(separatedBy: "theme.backdropText").count >= 3)
    }

    @Test("★ 이모지 분류 밑줄 — 배경을 안 칠하면 강조색을 쓰지 않고, 칠하면 강조색이다")
    func underline() throws {
        for dark in [false, true] {
            let blue = try unpainted(.emojiPanel, Self.probe(keyText: "#FFFFFF", accent: "#0000FF"), dark: dark)
            let red = try unpainted(.emojiPanel, Self.probe(keyText: "#FFFFFF", accent: "#FF0000"), dark: dark)
            #expect(blue == red, "어두운 화면 \(dark)")
        }
        func painted(_ accent: String) throws -> ScreenPicture {
            let state = try KeyboardScreen.emojiPanel.state(theme: Self.probe(keyText: "#FFFFFF", accent: accent))
            return try ScreenPicture.draw(KeyboardScreen.root(state), size: Self.size)
        }
        let picture = try painted("#0000FF")
        #expect(picture.count { picture.rgba($0, $1) == [0, 0, 255, 255] } > 20, "밑줄이 그려지지 않으면 위 비교가 뜻이 없다")
        #expect(try painted("#FF0000") != picture)
    }

    @Test("이모지 칩의 '+22' — 칠하면 진하기 0.55 그대로, 안 칠하면 밝은 판 0.6, 어두운 판 0.8")
    func emojiBadgeOpacity() throws {
        let candidate = try #require(WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "차", alternativeCount: 22).last)
        for (paints, scheme, opacity) in [(true, ColorScheme.light, 0.55), (true, .dark, 0.55), (false, .light, 0.6), (false, .dark, 0.8)] {
            let theme = ResolvedTheme(spec: Self.probe(keyText: "#000000"), appearance: .system, systemColorScheme: scheme, paintsBackground: paints)
            let picture = try ScreenPicture.draw(
                EmojiWordChipFace.title(candidate, theme: theme).font(.system(size: 17)).fixedSize().frame(width: 100, height: 40), size: CGSize(width: 100, height: 40))
            // 이모지는 왼쪽, 숫자는 오른쪽 절반
            let alpha = (0..<picture.height).flatMap { y in (picture.width * 6 / 10..<picture.width).map { picture.rgba($0, y)[3] } }.max()
            #expect(abs(try #require(alpha) - Int((opacity * 255).rounded())) <= 1, "배경을 칠함 \(paints) \(scheme)")
        }
    }
}
#endif
