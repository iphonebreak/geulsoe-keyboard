#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 펼친 듀오의 배경 모양 — v1.6.0, PDR `docs/v1.6.0/design-reviews/duo-unfolded.md`.
///
/// 표(어느 화면·테마·모드가 어느 모양인지)와, 그 모양대로 그려지는지(모서리 바깥이 투명한지, 펼치지 않으면 네모 그대로인지)를 본다.
/// **한계**: macOS SwiftUI 렌더다 — 시스템 판 위의 모습과 UIKit 입력 뷰의 칠은 시뮬레이터·실기 몫이다.
@MainActor
@Suite("펼친 듀오 배경 모양")
struct KeyboardBackdropTests {

    nonisolated private static let modes: [Appearance] = [.system, .light, .dark]
    nonisolated private static let themeIDs = ShippedThemes.ids
    nonisolated private static let scale: CGFloat = 2
    /// 펼친 듀오의 키보드 뷰 폭·아래 안전 여백(실측)
    nonisolated private static let unfoldedWidth: CGFloat = 801
    nonisolated private static let unfoldedInset: CGFloat = 18
    nonisolated private static let boardHeight = CGFloat(KeypadPlacementRule.unfoldedPhoneBaseHeight)
    private static let totalHeight = KeyboardRootView.toolbarHeight + boardHeight + KeyboardMetrics.bottomPadding

    private static func theme(_ id: String) throws -> ThemeSpec { try ShippedThemes.theme(id) }

    // MARK: 표

    @Test("★ 펼친 화면 — 기본 테마에 모드 '시스템'만 칠하지 않고, 나머지는 둥글게", arguments: themeIDs, modes)
    func unfoldedStyle(themeID: String, mode: Appearance) {
        let expected: KeyboardBackdrop = themeID == "system" && mode == .system ? .clear : .rounded
        #expect(KeyboardBackdrop.style(isUnfoldedPhone: true, themeID: themeID, appearance: mode, keysOnly: false) == expected)
    }

    @Test("★ 펼치지 않은 화면 — 언제나 지금 그대로 네모", arguments: themeIDs, modes)
    func otherScreensStaySquare(themeID: String, mode: Appearance) {
        #expect(KeyboardBackdrop.style(isUnfoldedPhone: false, themeID: themeID, appearance: mode, keysOnly: false) == .square)
    }

    @Test("★ '키만 테마 색'을 켜면 — 어느 화면, 테마, 모드에서도 칠하지 않는다", arguments: themeIDs, modes)
    func keysOnlyIsAlwaysClear(themeID: String, mode: Appearance) {
        for unfolded in [false, true] {
            #expect(KeyboardBackdrop.style(isUnfoldedPhone: unfolded, themeID: themeID, appearance: mode, keysOnly: true) == .clear)
        }
    }

    @Test("모서리 반지름 — 둥글게만 16pt(24pt는 '123' 키가 잘린다)")
    func cornerRadius() {
        #expect(KeyboardBackdrop.rounded.cornerRadius == 16)
        #expect(KeyboardBackdrop.square.cornerRadius == 0)
        #expect(KeyboardBackdrop.clear.cornerRadius == 0)
    }

    @Test("★ 입력 뷰의 색 — 칠하지 않을 때도 완전히 투명하지 않다(투명하면 누름이 사라진다), 불투명이라고 알리는 것은 네모뿐")
    func inputViewColor() throws {
        let theme = Color(red: 0.2, green: 0.4, blue: 0.6)
        #expect(KeyboardBackdrop.square.inputViewColor(theme: theme) == theme)
        #expect(KeyboardBackdrop.rounded.inputViewColor(theme: theme) == theme)
        let clear = try #require(NSColor(KeyboardBackdrop.clear.inputViewColor(theme: theme)).usingColorSpace(.sRGB))
        // 0.001은 누름이 오기 시작하는 딱 그 경계다(듀오 시뮬레이터 실측) — 그 값이나 그 아래로 줄이면 안 된다
        let touchThreshold = 0.001
        #expect(clear.alphaComponent > touchThreshold * 2, "경계에서 여유가 있어야 한다")
        #expect(abs(clear.alphaComponent - 0.005) < 0.0001)
        #expect([clear.redComponent, clear.greenComponent, clear.blueComponent].allSatisfy { $0 > 0.99 })
        #expect(KeyboardBackdrop.square.isOpaque && !KeyboardBackdrop.rounded.isOpaque && !KeyboardBackdrop.clear.isOpaque)
    }

    @Test("★ 작게 잡힌 입력 뷰 — 칠하지 않는 배경이면 안 보이는 색을 그대로 깔고, 테마 색은 깔지 않는다. 크게 잡히거나 높이를 아직 모르면 무엇도 안 깐다")
    func undersizedInputView() {
        let wanted: CGFloat = 375
        for height in [0, 187.5, 365, 374, 374.4] as [CGFloat] {
            #expect(KeyboardBackdrop.clear.fillsUndersizedInputView(height: height, preferredHeight: wanted), "\(height)")
            #expect(!KeyboardBackdrop.square.fillsUndersizedInputView(height: height, preferredHeight: wanted), "\(height)")
            #expect(!KeyboardBackdrop.rounded.fillsUndersizedInputView(height: height, preferredHeight: wanted), "\(height)")
        }
        for backdrop in [KeyboardBackdrop.clear, .square, .rounded] {
            for height in [375, 375.6, 603, 852] as [CGFloat] {
                #expect(!backdrop.fillsUndersizedInputView(height: height, preferredHeight: wanted), "\(backdrop) \(height)")
            }
            #expect(!backdrop.fillsUndersizedInputView(height: 852, preferredHeight: 0), "우리 높이를 아직 모른다")
        }
    }

    @Test("상태 — 펼치지 않음이 기본이고, 모양은 펼침·테마·모드에서 바로 나온다")
    func stateDerivesBackdrop() throws {
        let state = KeyboardViewState(layout: Scene.dubeolsik.layout, themeSpec: try Self.theme("system"))
        #expect(state.backdrop == .square)
        state.isUnfoldedPhone = true
        #expect(state.backdrop == .clear)
        state.appearance = .dark
        #expect(state.backdrop == .rounded)
        state.appearance = .system
        state.themeSpec = try Self.theme("midnight")
        #expect(state.backdrop == .rounded)
        state.themeColorsKeysOnly = true
        #expect(state.backdrop == .clear)
        state.isUnfoldedPhone = false
        #expect(state.backdrop == .clear)
        let fromStart = KeyboardViewState(layout: Scene.dubeolsik.layout, themeSpec: try Self.theme("midnight"), themeColorsKeysOnly: true)
        #expect(fromStart.backdrop == .clear)
    }

    // MARK: 그림

    /// 모서리에 걸릴 수 있는 모습들 — 자판 폭·모서리 키·판·툴바 그림자가 서로 다르다
    enum Scene: CaseIterable {
        case dubeolsik, twoPagesFirst, twoPagesSecond, words, qwerty, symbols, cheonjiin, keypadNumber, keypadSymbols, numberPad
        case emoji, clipboard, clipboardNoAccess, bible, oneHandLeft, oneHandRight

        var layout: LayoutDefinition {
            let mode: InputMode = switch self {
            case .qwerty: .english
            case .symbols: .symbols
            case .keypadNumber: .keypadPad(page: 0)
            case .keypadSymbols: .keypadPad(page: 1)
            case .numberPad: .numberPad(.decimal)
            default: .hangul
            }
            return .layout(for: mode, hangulLayout: self == .cheonjiin ? .cheonjiin : .dubeolsik, numberRow: false,
                           inputModeSwitchKey: false, longPressSymbols: true)
        }
    }

    private func state(_ scene: Scene, theme: ThemeSpec, mode: Appearance, unfolded: Bool) -> KeyboardViewState {
        let first: [ToolbarTool] = [.cursorLeft, .cursorRight, .clipboard, .emoji]
        let hasTwoPages = scene == .twoPagesFirst || scene == .twoPagesSecond
        // 도구가 없는 페이지는 뺀다 — 조립 지점이 넘기는 값과 같다(빈 둘째 페이지가 남으면 화면 끝 그림자가 그려진다)
        let pages = ToolbarSlots.packed(hasTwoPages ? [first, [.oneHanded]] : [first]).pages.filter { $0.contains { $0 != nil } }
        let state = KeyboardViewState(layout: scene.layout, themeSpec: theme, appearance: mode, keyboardHeight: Self.boardHeight,
                                      showsKeyPreview: false, toolPages: pages)
        state.isUnfoldedPhone = unfolded
        switch scene {
        case .twoPagesSecond: state.toolPage = 1
        case .words: state.wordSuggestions = ["안녕", "안녕하세요", "안녕히"].map { .word($0) }
        case .emoji: state.showsEmojiPanel = true
        case .clipboard, .clipboardNoAccess:
            state.showsClipboardPanel = true
            state.clipboardPanelKind = scene == .clipboard ? .history : .fullAccessRequired
            state.clipboardEntries = ["첫째 기록", "둘째 기록"]
        case .bible: state.showsBibleSearchPanel = true
        case .oneHandLeft, .oneHandRight:
            state.keypadPlacement = KeypadPlacement(position: scene == .oneHandLeft ? .left : .right, kind: .wideScreen, keypadWidth: 393)
        default: break
        }
        return state
    }

    private func host(_ state: KeyboardViewState, dark: Bool = false, width: CGFloat = Self.unfoldedWidth,
                      safeAreaRegions: SafeAreaRegions = [], height: CGFloat = Self.totalHeight,
                      pinnedPreview: String? = nil) -> NSHostingView<some View> {
        let root = KeyboardRootView(
            state: state, onEvent: { _ in }, onWordTap: { _ in }, onToolTap: { _ in }, onEmojiTap: { _ in }, onClipboardEntryTap: { _ in },
            onDismissSuggestions: {}, onBibleBadgeTap: {}, onBibleRowTap: { _ in }, fillsContainer: true, transparentAbove: true)
        let host = NSHostingView(rootView: root.environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.keyPreviewPinnedKeyIDForTesting, pinnedPreview))
        host.safeAreaRegions = safeAreaRegions
        host.additionalSafeAreaInsets = NSEdgeInsets(top: 0, left: 0, bottom: Self.unfoldedInset, right: 0)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        return host
    }

    private struct Picture: Equatable {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        /// (빨강, 초록, 파랑, 불투명도) — 색은 불투명도가 곱해진 값
        func rgba(_ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(pixels[(y * width + x) * 4 + $0]) } }

        /// 네 모서리에서 반지름 원의 **완전히 바깥**에 `alpha`보다 진하게 칠해진 첫 픽셀(경계에 걸친 픽셀은 보지 않는다). 없으면 nil
        func firstPaintedCorner(radius: CGFloat, scale: CGFloat, above alpha: UInt8 = 0) -> CGPoint? {
            let r = Double(radius * scale)
            for dy in 0..<Int(r) { for dx in 0..<Int(r) {
                let x = r - Double(dx + 1), y = r - Double(dy + 1)
                guard (x * x + y * y).squareRoot() > r + 0.5 else { continue }
                for (px, py) in [(dx, dy), (width - 1 - dx, dy), (dx, height - 1 - dy), (width - 1 - dx, height - 1 - dy)]
                where pixels[(py * width + px) * 4 + 3] > alpha { return CGPoint(x: px, y: py) }
            } }
            return nil
        }

        /// 다른 첫 픽셀 — `allowed`가 참인 자리는 달라도 된다. `tolerance`는 색을 섞을 때의 반올림 차이
        func firstDifference(from other: Picture, tolerance: Int = 0, allowed: (Int, Int) -> Bool) -> CGPoint? {
            guard width == other.width, height == other.height else { return .zero }
            for i in stride(from: 0, to: pixels.count, by: 4)
            where abs(Int(pixels[i]) - Int(other.pixels[i])) > tolerance || abs(Int(pixels[i + 1]) - Int(other.pixels[i + 1])) > tolerance
                || abs(Int(pixels[i + 2]) - Int(other.pixels[i + 2])) > tolerance || abs(Int(pixels[i + 3]) - Int(other.pixels[i + 3])) > tolerance {
                let x = i / 4 % width, y = i / 4 / width
                if !allowed(x, y) { return CGPoint(x: x, y: y) }
            }
            return nil
        }

        /// 불투명한 색 위에 얹은 그림 — 투명한 픽셀은 그 색이 되고, 반투명한 픽셀(상자 그림자)은 섞인다
        func filled(with color: [Int]) -> Picture {
            var filled = pixels
            for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] < 255 {
                let rest = 255 - Int(pixels[i + 3])
                for c in 0..<4 { filled[i + c] = UInt8(min(255, Int(pixels[i + c]) + (color[c] * rest + 127) / 255)) }
            }
            return Picture(pixels: filled, width: width, height: height)
        }
    }

    private func picture(_ host: NSView) throws -> Picture {
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * Self.scale), pixelsHigh: Int(size.height * Self.scale), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = try #require(rep.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Picture(pixels: pixels, width: image.width, height: image.height)
    }

    /// 배경만 있는 자리(pt) — 맨 윗줄 가운데(툴바 아이콘 위)와 왼쪽 끝 가운데(키 왼쪽 여백 3pt 안)
    private static let emptySpots = [CGPoint(x: unfoldedWidth / 2, y: 1), CGPoint(x: 1, y: totalHeight / 2)]

    private func spot(_ picture: Picture, _ point: CGPoint) -> [Int] { picture.rgba(Int(point.x * Self.scale), Int(point.y * Self.scale)) }

    @Test("★ 펼친 화면 — 모서리 바깥은 투명하고, 배경은 모양대로 칠해지거나 비어 있다(네 테마 × 세 모드 × 밝고 어두운 화면)",
          arguments: themeIDs, modes)
    func unfoldedPicture(themeID: String, mode: Appearance) throws {
        let theme = try Self.theme(themeID)
        for dark in [false, true] {
            let isClear = themeID == "system" && mode == .system
            let image = try picture(host(state(.dubeolsik, theme: theme, mode: mode, unfolded: true), dark: dark))
            // 칠하지 않을 때는 깎을 배경이 없다 — 모서리에 걸친 키가 그대로 보인다
            if !isClear { #expect(image.firstPaintedCorner(radius: 16, scale: Self.scale) == nil, "어두운 화면 \(dark)") }
            let square = try picture(host(state(.dubeolsik, theme: theme, mode: mode, unfolded: false), dark: dark))
            for point in Self.emptySpots {
                #expect(spot(image, point) == (isClear ? [0, 0, 0, 0] : spot(square, point)), "\(point) 어두운 화면 \(dark)")
            }
        }
    }

    @Test("★ 펼치지 않은 화면 — 네모 끝까지 테마 배경색이고, 아래 안전 여백까지 번진다(네 테마 × 세 모드 × 밝고 어두운 화면)",
          arguments: themeIDs, modes)
    func otherScreensPicture(themeID: String, mode: Appearance) throws {
        let theme = try Self.theme(themeID)
        for dark in [false, true] {
            // 안전 여백만큼 큰 상자 — 내용은 여백 위에 놓이고 배경은 여백 아래 끝까지 간다
            let image = try picture(host(state(.dubeolsik, theme: theme, mode: mode, unfolded: false), dark: dark, width: 402,
                                         safeAreaRegions: .all, height: Self.totalHeight + Self.unfoldedInset))
            let background = image.rgba(image.width / 2, 1)
            let expected = NSColor(ResolvedTheme(spec: theme, appearance: mode, systemColorScheme: dark ? .dark : .light).keyboardBackground)
            #expect(background == [expected.redComponent, expected.greenComponent, expected.blueComponent, 1].map { Int(($0 * 255).rounded()) })
            for y in [0, image.height - 1] { for x in [0, image.width - 1] {
                #expect(image.rgba(x, y) == background, "\(x),\(y) 어두운 화면 \(dark)")
            } }
        }
    }

    @Test("★ 둥근 배경 — 키와 판이 모서리 밖으로 나오지 않고, 안쪽 그림은 툴바 그림자 말고는 네모일 때와 같다", arguments: Scene.allCases)
    func roundedChangesOnlyCorners(scene: Scene) throws {
        let theme = try Self.theme("midnight")
        let rounded = try picture(host(state(scene, theme: theme, mode: .system, unfolded: true)))
        let shadowed = scene == .twoPagesFirst || scene == .twoPagesSecond
        // 그림자는 끝이 서서히 사라지는 반달이라 깎지 않는다(시안) — 깎인 위 모서리의 좁은 틈에 11%까지 옅게 남는다
        #expect(rounded.firstPaintedCorner(radius: 16, scale: Self.scale, above: shadowed ? 30 : 0) == nil)
        // 네모일 때 좁은 자판(천지인·키패드)의 양옆은 SwiftUI가 아니라 입력 뷰가 칠한다 — 비교할 그림에도 같은 색을 깐다
        let background = rounded.rgba(rounded.width / 2, 1)
        let square = try picture(host(state(scene, theme: theme, mode: .system, unfolded: false))).filled(with: background)
        let corner = Int(16 * Self.scale)
        let shadowWidth = Int(22 * Self.scale), toolbarBottom = Int(KeyboardRootView.toolbarHeight * Self.scale)
        // 모서리 안에서는 배경만 깎인다 — 키는 그대로 남는다. 그림자는 툴바의 그쪽 끝에서만 모양이 달라진다
        let changed = rounded.firstDifference(from: square) { x, y in
            if shadowed, y < toolbarBottom, scene == .twoPagesFirst ? x >= rounded.width - shadowWidth : x < shadowWidth { return true }
            let inCorner = (x < corner || x >= rounded.width - corner) && (y < corner || y >= rounded.height - corner)
            return inCorner && square.rgba(x, y) == background
        }
        #expect(changed == nil, "\(String(describing: changed))")
    }

    /// 맨 윗줄 양 끝 키 — 확대 미리보기 상자가 배경 모서리에 가장 가까이 간다. 천지인·숫자 패드는 상자가 좁은 자판 밖으로도 나간다
    @Test("★ 둥근 배경 — 확대 미리보기는 어디서도 잘리지 않는다", arguments: [Scene.dubeolsik, .qwerty, .cheonjiin, .numberPad])
    func previewIsNotClipped(scene: Scene) throws {
        let theme = try Self.theme("midnight")
        func previewed(_ key: String, unfolded: Bool) throws -> Picture {
            let state = state(scene, theme: theme, mode: .system, unfolded: unfolded)
            state.showsKeyPreview = true
            return try picture(host(state, pinnedPreview: key))
        }
        let row = try #require(scene.layout.rows.first)
        for key in [try #require(row.first), try #require(row.last)] where key.symbol == nil {
            let rounded = try previewed(key.id, unfolded: true)
            let background = rounded.rgba(rounded.width / 2, 1)
            let square = try previewed(key.id, unfolded: false).filled(with: background)
            let plain = try picture(host(state(scene, theme: theme, mode: .system, unfolded: false))).filled(with: background)
            #expect(square.firstDifference(from: plain) { _, _ in false } != nil, "미리보기가 안 떴다 — \(key.id)")
            // 배경이 깎인 모서리에서는 반투명한 그림자의 바탕색이 달라진다 — 거기서는 무엇이든 남아 있는지만 본다
            let corner = Int(16 * Self.scale)
            let changed = rounded.firstDifference(from: square, tolerance: 2) { x, y in
                guard y < corner || y >= rounded.height - corner, x < corner || x >= rounded.width - corner else { return false }
                return square.rgba(x, y) == plain.rgba(x, y) || rounded.rgba(x, y)[3] > 0
            }
            #expect(changed == nil, "\(key.id) \(String(describing: changed))")
        }
    }

    @Test("★ 네모가 아닌 배경 — 툴바 페이지 그림자가 위아래 끝에서 사라지고 가운데는 남는다(안 칠함, 둥근 배경, '키만 테마 색')",
          arguments: [Scene.twoPagesFirst, .twoPagesSecond])
    func shadowWithoutSquare(scene: Scene) throws {
        for (themeID, unfolded, keysOnly) in [("system", true, false), ("midnight", true, false), ("midnight", false, true)] {
            let state = state(scene, theme: try Self.theme(themeID), mode: .system, unfolded: unfolded)
            state.themeColorsKeysOnly = keysOnly
            let image = try picture(host(state))
            // 첫 페이지는 오른쪽, 둘째 페이지는 왼쪽 끝. 툴바 높이의 맨 위·가운데·맨 아래 픽셀
            let x = scene == .twoPagesFirst ? image.width - 1 : 0
            let bottom = Int(KeyboardRootView.toolbarHeight * Self.scale) - 1
            let unshadowed = image.rgba(image.width - 1 - x, bottom)
            // 그라데이션은 256단계 가운데 1만큼 흩뿌려진다
            #expect(image.rgba(x, 0)[3] <= 1, "\(themeID)")
            #expect(zip(image.rgba(x, bottom), unshadowed).allSatisfy { abs($0 - $1) <= 1 }, "\(themeID)")
            #expect(zip(image.rgba(x, bottom / 2), unshadowed).contains { abs($0 - $1) > 30 }, "\(themeID) \(image.rgba(x, bottom / 2))")
        }
    }

    @Test("★ 펼치지 않은 화면 — 툴바 페이지 그림자는 각진 그대로다(끝 줄의 위·가운데·아래가 같은 색)", arguments: [Scene.twoPagesFirst, .twoPagesSecond])
    func shadowStaysSquare(scene: Scene) throws {
        for themeID in Self.themeIDs {
            let image = try picture(host(state(scene, theme: try Self.theme(themeID), mode: .system, unfolded: false)))
            let x = scene == .twoPagesFirst ? image.width - 1 : 0
            let bottom = Int(KeyboardRootView.toolbarHeight * Self.scale) - 1
            let middle = image.rgba(x, bottom / 2)
            #expect(middle != image.rgba(image.width - 1 - x, bottom / 2), "그림자가 안 보이면 이 시험은 아무것도 못 본다 — \(themeID)")
            // 그러데이션이라 같은 자리 색도 1씩 흔들린다(모서리를 깎으면 40 넘게 달라진다)
            for y in [0, bottom] {
                #expect(zip(image.rgba(x, y), middle).allSatisfy { abs($0 - $1) <= 2 }, "\(themeID) \(y)")
            }
        }
    }

    @Test("★ '키만 테마 색' — 일반 화면에서도 배경 자리가 비고 키는 테마 색이다(네 테마 × 세 모드 × 밝고 어두운 화면)", arguments: themeIDs, modes)
    func keysOnlyPicture(themeID: String, mode: Appearance) throws {
        let spec = try Self.theme(themeID)
        for dark in [false, true] {
            let state = state(.dubeolsik, theme: spec, mode: mode, unfolded: false)
            state.themeColorsKeysOnly = true
            let image = try picture(host(state, dark: dark, width: 402, safeAreaRegions: .all))
            for point in [CGPoint(x: 201, y: 1), CGPoint(x: 1, y: Self.totalHeight / 2)] { #expect(spot(image, point) == [0, 0, 0, 0], "\(point)") }
            // 첫 줄 첫 키의 왼쪽 안 — 글자가 없는 자리
            let theme = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: dark ? .dark : .light, paintsBackground: false)
            let key = NSColor(theme.characterKeySurface)
            let pixel = spot(image, CGPoint(x: 6, y: KeyboardRootView.toolbarHeight + 20))
            // 그림의 색은 불투명도가 곱해진 값이다
            for (value, component) in zip(pixel, [key.redComponent, key.greenComponent, key.blueComponent]) {
                #expect(abs(Double(value) - component * key.alphaComponent * 255) <= 1, "어두운 화면 \(dark) \(pixel)")
            }
            // 반투명 키 밑에는 키 그림자가 옅게 비쳐 불투명도가 조금 더해진다
            let alpha = key.alphaComponent * 255
            #expect(alpha > 254 ? pixel[3] == 255 : Double(pixel[3]) >= alpha - 1 && Double(pixel[3]) < alpha + 26, "어두운 화면 \(dark) \(pixel)")
        }
    }

    @Test("★ 떠 있는 채로 펼치고 접고, 테마·모드·'키만 테마 색'을 바꾸면 — 처음부터 그 값으로 띄운 그림과 같다",
          arguments: [Scene.dubeolsik, .twoPagesFirst, .twoPagesSecond])
    func changesWhileShown(scene: Scene) throws {
        let system = try Self.theme("system"), midnight = try Self.theme("midnight")
        let live = state(scene, theme: system, mode: .system, unfolded: false)
        let view = host(live)
        _ = try picture(view)
        let steps: [(theme: ThemeSpec, mode: Appearance, unfolded: Bool, keysOnly: Bool)] = [
            (system, .system, true, false), (system, .dark, true, false), (midnight, .dark, true, false), (midnight, .dark, true, true),
            (midnight, .dark, false, true), (midnight, .dark, false, false), (midnight, .system, false, true), (system, .system, false, true),
            (system, .system, false, false),
        ]
        for step in steps {
            live.themeSpec = step.theme
            live.appearance = step.mode
            live.isUnfoldedPhone = step.unfolded
            live.themeColorsKeysOnly = step.keysOnly
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            let fresh = state(scene, theme: step.theme, mode: step.mode, unfolded: step.unfolded)
            fresh.themeColorsKeysOnly = step.keysOnly
            #expect(try picture(view) == picture(host(fresh)), "\(step.theme.id) \(step.mode) 펼침 \(step.unfolded) 키만 \(step.keysOnly)")
        }
    }

    @Test("과대 구간(시스템이 입력 뷰를 크게 잡는 동안) — 어느 모양이든 자판 위쪽은 칠하지 않는다", arguments: [false, true])
    func nothingAboveContent(unfolded: Bool) throws {
        let image = try picture(host(state(.dubeolsik, theme: try Self.theme("midnight"), mode: .system, unfolded: unfolded), height: 600))
        let contentTop = Int((600 - Self.totalHeight) * Self.scale)
        #expect(image.rgba(image.width / 2, contentTop - 4)[3] == 0)
        #expect(image.rgba(image.width / 2, contentTop + 2)[3] == 255)
    }
}
#endif
