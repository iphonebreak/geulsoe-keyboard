#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 펼친 듀오(키보드 뷰 801pt)에서 자판 기준 높이를 216 → 194로 낮춘 뒤의 그림 — v1.6.0, 잰 값 `docs/v1.6.0/release/verify-duo-edge-band.md`.
///
/// 글자·힌트가 작아지거나 잘리지 않는지, 판의 아래 막대가 자판 높이 안에 남는지, 아래 안전 여백이 내용을 밀지 않는지 본다.
/// **한계**: macOS SwiftUI 렌더다 — 기기 글꼴·터치 영역은 시뮬레이터·실기 몫이다.
@MainActor
@Suite("펼친 듀오 — 자판 높이 194와 아래 안전 여백")
struct UnfoldedPhoneRenderTests {

    /// 배경 검정 · 문자 키 빨강 · 기능 키 초록 · 글자 파랑
    private static let spec = ThemeSpec(
        id: "duo-probe", displayName: "duo-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#0000FF", accent: "#0000FF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#0000FF", accent: "#0000FF"))
    nonisolated private static let scale: CGFloat = 2
    /// 펼친 듀오의 키보드 뷰 폭(실측)
    nonisolated private static let viewWidth: CGFloat = 801
    nonisolated private static let before = CGFloat(KeypadPlacementRule.phoneBaseHeight)
    nonisolated private static let unfolded = CGFloat(KeypadPlacementRule.unfoldedPhoneBaseHeight)

    private struct Rendered {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        func rgb(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let i = (y * width + x) * 4
            return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
        }

        /// 범위 안에서 조건에 맞는 픽셀이 차지하는 상자
        func box(x xs: Range<Int>, y ys: Range<Int>, _ matches: ((r: Int, g: Int, b: Int)) -> Bool) -> CGRect? {
            var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
            for y in ys { for x in xs where matches(rgb(x, y)) {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            } }
            guard minX <= maxX else { return nil }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }
    }

    private static func isInk(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.b > 100 }

    private func bitmap(_ image: CGImage) throws -> Rendered {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    private func render(_ view: some View) throws -> Rendered {
        let renderer = ImageRenderer(content: view.background(Color.black).environment(\.colorScheme, .light))
        renderer.scale = Self.scale
        return try bitmap(#require(renderer.cgImage))
    }

    // MARK: 키 글자

    enum Board: CaseIterable {
        case dubeolsik, dubeolsikNumberRow, danmoeum, cheonjiin, naratgeul, qwerty, symbols, symbolsAlternate
        case keypadNumber, keypadSymbols1, keypadSymbols2, keypadSymbols3, numberPad

        var layout: LayoutDefinition {
            func board(_ mode: InputMode, _ hangul: HangulLayout = .dubeolsik, numberRow: Bool = false) -> LayoutDefinition {
                .layout(for: mode, hangulLayout: hangul, numberRow: numberRow, inputModeSwitchKey: false, longPressSymbols: true)
            }
            return switch self {
            case .dubeolsik: board(.hangul)
            case .dubeolsikNumberRow: board(.hangul, numberRow: true)
            case .danmoeum: board(.hangul, .danmoeum)
            case .cheonjiin: board(.hangul, .cheonjiin)
            case .naratgeul: board(.hangul, .naratgeul)
            case .qwerty: board(.english)
            case .symbols: board(.symbols)
            case .symbolsAlternate: board(.symbolsAlternate)
            case .keypadNumber: board(.keypadPad(page: 0))
            case .keypadSymbols1: board(.keypadPad(page: 1))
            case .keypadSymbols2: board(.keypadPad(page: 2))
            case .keypadSymbols3: board(.keypadPad(page: 3))
            case .numberPad: board(.numberPad(.decimal))
            }
        }

        /// 조립 지점과 같은 식 — 숫자 줄은 기준 높이 비율로 한 줄을 더한다(216에서 44pt)
        func areaHeight(base: CGFloat) -> CGFloat {
            base + (self == .dubeolsikNumberRow ? (base / 216 * 44).rounded() : 0)
        }
    }

    /// 키마다 글자·힌트가 칠해진 크기(pt)와 키 안 위아래 여백
    private func inks(_ board: Board, base: CGFloat) throws -> [(size: CGSize, top: CGFloat, bottom: CGFloat)] {
        let layout = board.layout
        let height = board.areaHeight(base: base)
        let state = KeyboardViewState(layout: layout, themeSpec: Self.spec, keyboardHeight: height, showsKeyPreview: false)
        let width = min(Self.viewWidth, KeyboardMetrics.contentMaxWidth(units: layout.referenceUnits)) - KeyboardMetrics.horizontalPadding
        let theme = ResolvedTheme(spec: Self.spec, appearance: .light, systemColorScheme: .light)
        let image = try render(KeyboardLayoutView(state: state, theme: theme, inputModeSwitchButton: nil, onEvent: { _ in })
            .frame(width: width, height: height))
        let rowCount = CGFloat(layout.rows.count)
        let rowHeight = (height - KeyboardMetrics.rowSpacing * (rowCount - 1)) / rowCount
        var result: [(size: CGSize, top: CGFloat, bottom: CGFloat)] = []
        for (index, row) in layout.rows.enumerated() {
            let top = (rowHeight + KeyboardMetrics.rowSpacing) * CGFloat(index)
            let widths = KeyboardMetrics.keyWidths(row: row, in: layout, totalWidth: width)
            let used = widths.reduce(0, +) + KeyboardMetrics.keySpacing * CGFloat(row.count - 1)
            var x = (width - used) / 2
            for (key, keyWidth) in zip(row, widths) {
                defer { x += keyWidth + KeyboardMetrics.keySpacing }
                guard key.event != .spacer else { continue }
                // 글자가 키를 넘으면 행 사이 7pt로 새어 나온다 — 위아래 3pt까지 넓혀 본다
                let xs = max(0, Int(x * Self.scale))..<min(image.width, Int((x + keyWidth) * Self.scale))
                let ys = max(0, Int((top - 3) * Self.scale))..<min(image.height, Int((top + rowHeight + 3) * Self.scale))
                guard let box = image.box(x: xs, y: ys, Self.isInk) else {
                    result.append((.zero, 0, 0))
                    continue
                }
                result.append((CGSize(width: box.width / Self.scale, height: box.height / Self.scale),
                               box.minY / Self.scale - top, top + rowHeight - box.maxY / Self.scale))
            }
        }
        return result
    }

    @Test("★ 194에서 글자·힌트가 216과 같은 크기로, 키 안에 그려진다 — 모든 자판", arguments: Board.allCases)
    func labelsKeepTheirSize(board: Board) throws {
        let now = try inks(board, base: Self.unfolded)
        let old = try inks(board, base: Self.before)
        try #require(now.count == old.count && now.contains { $0.size != .zero })
        let hasHints = board.layout.rows.joined().contains { $0.alternateLabel != nil || $0.alternateHint != nil }
        for (index, (a, b)) in zip(now, old).enumerated() {
            #expect(abs(a.size.width - b.size.width) <= 1, "\(board) 키 \(index) 글자 폭 \(b.size.width) → \(a.size.width)")
            // 힌트가 있는 키는 힌트(위 귀퉁이)와 글자(가운데)를 함께 잰 상자라 키가 낮아진 만큼 줄어든다 — 안에 있는지만 본다
            if !hasHints {
                #expect(abs(a.size.height - b.size.height) <= 1, "\(board) 키 \(index) 글자 높이 \(b.size.height) → \(a.size.height)")
            }
            guard a.size != .zero else { continue }
            #expect(a.top >= 1 && a.bottom >= 1, "\(board) 키 \(index) 위 \(a.top) 아래 \(a.bottom)")
        }
    }

    @Test("배율 80%(155pt)·120%(233pt)에서도 글자가 키 밖으로 나가지 않는다", arguments: Board.allCases, [CGFloat(155), 233])
    func labelsStayInsideAtScaleLimits(board: Board, base: CGFloat) throws {
        for (index, ink) in try inks(board, base: base).enumerated() where ink.size != .zero {
            #expect(ink.top >= 0 && ink.bottom >= 0, "\(board) 키 \(index) 위 \(ink.top) 아래 \(ink.bottom)")
        }
    }

    // MARK: 판

    enum Panel: CaseIterable { case emoji, clipboard, clipboardNoAccess, bible, bibleNoWord, snippetSearch }

    private func rootView(panel: Panel?, height: CGFloat, fills: Bool = false) throws -> KeyboardRootView {
        let state = KeyboardViewState(layout: Board.dubeolsik.layout, themeSpec: Self.spec, appearance: .light, keyboardHeight: height,
                                      showsKeyPreview: false, toolPages: ToolbarSlots.packed([[.cursorLeft, .cursorRight, .clipboard, .emoji]]).pages)
        switch panel {
        case .emoji: state.showsEmojiPanel = true
        case .clipboard, .clipboardNoAccess:
            state.showsClipboardPanel = true
            state.clipboardPanelKind = panel == .clipboard ? .history : .fullAccessRequired
            state.clipboardEntries = ["첫째 기록", "둘째 기록"]
            state.clipboardHistoryEnabled = true
        case .bible, .bibleNoWord:
            state.showsBibleSearchPanel = true
            state.bibleSearchPanelContent = panel == .bible ? .results : .noWord
        case .snippetSearch:
            let catalog = SnippetSourceComposer.compose(
                order: [.userSnippets], userEntries: [SnippetEntry(trigger: "사랑글", title: "첫째 글", body: "본문")],
                packs: [:], builtInGroups: []).searchCatalog
            let action = SnippetSearchGate.toolTap(
                panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: "", tailIsTruncated: false,
                hasSelectedText: false, isHeldAfterInsertion: false)
            guard case .open(let opened) = action else { throw PanelNotOpened() }
            state.snippetSearchPanel = opened
        case nil: break
        }
        return KeyboardRootView(
            state: state, onEvent: { _ in }, onToolTap: { _ in }, onEmojiTap: { _ in }, onClipboardEntryTap: { _ in },
            onBibleBadgeTap: {}, onBibleRowTap: { _ in },
            onSnippetSearchRowTap: { _ in }, onSnippetSearchSelect: { _, _ in }, onSnippetSearchWordAction: { _ in }, onSnippetSearchClose: {},
            fillsContainer: fills, transparentAbove: fills)
    }
    private struct PanelNotOpened: Error {}

    @Test("★ 판마다 아래 막대('돌아가기')가 자판 높이 안, 맨 아래에 온전히 남는다 — 194와 80%", arguments: Panel.allCases, [unfolded, 155])
    func panelBarStaysInside(panel: Panel, height: CGFloat) throws {
        let image = try render(rootView(panel: panel, height: height).frame(width: Self.viewWidth))
        let total = KeyboardRootView.toolbarHeight + height + KeyboardMetrics.bottomPadding
        #expect(CGFloat(image.height) / Self.scale == total)
        let middle = image.width / 2 - 200..<image.width / 2 + 200
        let bar = try #require(image.box(x: middle, y: image.height / 2..<image.height) { $0.g > 150 && $0.r < 60 })
        #expect(abs(bar.maxY / Self.scale - (total - KeyboardMetrics.bottomPadding)) <= 0.5, "\(panel) 막대 아래 \(bar.maxY / Self.scale)")
        #expect(bar.height / Self.scale >= 36 && bar.height / Self.scale <= 46, "\(panel) 막대 높이 \(bar.height / Self.scale)")
    }

    @Test("이모지 판 — 194에서도 이모지 두 줄이 보인다(216에서는 두 줄 반)")
    func emojiRowsVisible() {
        let width = Self.viewWidth - 6 - 8
        let columns = EmojiGridView.columnCount(forWidth: width)
        let cell = EmojiGridView.cellWidth(forWidth: width, columns: columns)
        let category = EmojiGridView.categoryMetrics(cellWidth: cell).height + 2
        let glyph = EmojiGridView.glyphSize(forWidth: width, columns: columns)
        // 글자 줄 높이 ≈ 글리프 × 1.2, 칸 위아래 3 + 칸 사이 2
        let row = glyph * 1.2 + 6 + EmojiGridView.cellSpacing
        func rows(_ height: CGFloat) -> CGFloat { (height - category - 36 - 8) / row }
        #expect(rows(Self.unfolded) >= 2)
        #expect(rows(Self.before) < 3)
    }

    // MARK: 아래 안전 여백 (펼친 화면 18pt)

    /// 호스트를 실제로 붙여 그린다 — 조립 지점과 같은 뷰(상자 채움·위 투명)에 아래 안전 여백을 준다
    private func hosted(safeAreaRegions: SafeAreaRegions, bottomInset: CGFloat) throws -> Rendered {
        let total = KeyboardRootView.toolbarHeight + Self.unfolded + KeyboardMetrics.bottomPadding
        let host = NSHostingView(rootView: try rootView(panel: nil, height: Self.unfolded, fills: true))
        host.safeAreaRegions = safeAreaRegions
        host.additionalSafeAreaInsets = NSEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        host.frame = NSRect(x: 0, y: 0, width: Self.viewWidth, height: total)
        host.layoutSubtreeIfNeeded()
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(Self.viewWidth * Self.scale), pixelsHigh: Int(total * Self.scale), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        return try bitmap(#require(rep.cgImage))
    }

    /// 첫 줄 키 윗변(pt) — 툴바 아래 첫 키 색
    private func firstKeyTop(_ image: Rendered) throws -> CGFloat {
        let x = image.width / 2 - 20..<image.width / 2 + 20
        return try #require(image.box(x: x, y: 0..<image.height) { $0.r > 150 && $0.b < 100 }).minY / Self.scale
    }

    @Test("★ 아래 안전 여백 18pt — 호스트가 여백을 무시하면 제자리, 무시하지 않으면 9pt 위로 밀린다(실측 재현)")
    func bottomSafeAreaDoesNotPushContent() throws {
        let expected = try firstKeyTop(hosted(safeAreaRegions: .all, bottomInset: 0))
        #expect(abs(expected - KeyboardRootView.toolbarHeight) <= 1)
        #expect(abs(try firstKeyTop(hosted(safeAreaRegions: .all, bottomInset: 18)) - (expected - 9)) <= 0.5)
        #expect(abs(try firstKeyTop(hosted(safeAreaRegions: [], bottomInset: 18)) - expected) <= 0.5)
    }
}
#endif
