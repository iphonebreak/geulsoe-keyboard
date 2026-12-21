import AppKit
import HangulEngine
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 채움글 찾기 판 그림 — PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 4절.
///
/// macOS `ImageRenderer`는 `ScrollView` 안을 그리지 않는다(`SnippetChipTests` 선례) — 판은 막대·안내 줄만, 줄과 고르기 칩은 따로 그려 본다.
/// 팔레트는 색마다 쓰임이 하나다: 배경 검정 · 줄 빨강 · 이름표·막대 초록 · 글자 노랑 · 형광펜·고른 칩 파랑.
@MainActor
@Suite("채움글 찾기 — 그린 화면")
struct SnippetSearchPanelViewTests {

    private static let spec = ThemeSpec(
        id: "search-probe", displayName: "search-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#FFFF00", accent: "#0000FF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#C00000", functionKey: "#00C000", keyText: "#FFFF00", accent: "#0000FF"))
    private static let scale: CGFloat = 2
    nonisolated private static let widths: [CGFloat] = [375, 393, 1024]

    private func theme(dark: Bool = false) -> ResolvedTheme {
        ResolvedTheme(spec: Self.spec, appearance: dark ? .dark : .light, systemColorScheme: dark ? .dark : .light)
    }

    // MARK: 판 다섯 종류

    enum Kind: CaseIterable { case results, narrower, browse, notFound, featureOff, empty }

    private static let user = [
        SnippetEntry(trigger: "사랑글", title: "첫째 글", body: "본문 하나\n둘째 줄"),
        SnippetEntry(triggers: [], title: "둘째 글", body: "나 같은 사랑 이야기"),
        SnippetEntry(trigger: "감사글", title: "셋째 글", body: "그 사랑 이야기"),
    ]

    private static func panel(_ kind: Kind) throws -> SnippetSearchPanel {
        let catalog = kind == .empty ? SnippetSearchCatalog()
            : SnippetSourceComposer.compose(order: [.userSnippets], userEntries: user, packs: [:], builtInGroups: []).searchCatalog
        let tail = switch kind {
        case .results: "사랑 "
        case .narrower: "같은 사랑"
        case .notFound: "컴퓨터"
        case .browse, .featureOff, .empty: ""
        }
        let action = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: kind != .featureOff, catalog: catalog, tail: tail,
            tailIsTruncated: false, hasSelectedText: false, isHeldAfterInsertion: false)
        guard case .open(let panel) = action else { throw NotOpened() }
        return panel
    }
    private struct NotOpened: Error {}

    /// 가로 스크롤처럼 폭을 정해 주지 않는 자리
    private struct ScrollViewLikeRow<Content: View>: View {
        @ViewBuilder let content: () -> Content
        var body: some View { HStack(spacing: 0, content: content).fixedSize() }
    }

    private func view(_ panel: SnippetSearchPanel, dark: Bool = false) -> SnippetSearchPanelView {
        SnippetSearchPanelView(panel: panel, theme: theme(dark: dark), onRowTap: { _ in }, onSelect: { _ in }, onNarrow: {}, onClose: {})
    }

    // MARK: 그리기

    private struct Rendered {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        func rgb(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let offset = (y * width + x) * 4
            return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
        }

        /// 조건에 맞는 픽셀이 있는 가로·세로 구간
        func box(_ matches: ((r: Int, g: Int, b: Int)) -> Bool) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            var xs: [Int] = [], ys: [Int] = []
            for y in 0..<height { for x in 0..<width where matches(rgb(x, y)) { xs.append(x); ys.append(y) } }
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
            return (minX...maxX, minY...maxY)
        }
    }

    private static func isMark(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.b > 60 }
    private static func isBadge(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.g > 150 && c.r < 60 }

    private func render(_ view: some View) throws -> Rendered {
        let renderer = ImageRenderer(content: view.background(Color.black))
        renderer.scale = Self.scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    @Test("판 — 폭·밝기·종류마다 맨 아래에 '돌아가기' 막대, 안내 판은 가운데 글", arguments: widths, [false, true])
    func panelLayout(width: CGFloat, dark: Bool) throws {
        let height: CGFloat = 216
        for kind in Kind.allCases {
            let panel = try Self.panel(kind)
            let image = try render(view(panel, dark: dark).frame(width: width, height: height))
            #expect(image.width == Int(width * Self.scale) && image.height == Int(height * Self.scale))
            let bar = try #require(image.box(Self.isBadge), "\(kind)")
            #expect(abs(CGFloat(bar.y.upperBound + 1) / Self.scale - height) <= 0.5, "\(kind) 막대가 맨 아래")
            #expect(CGFloat(bar.y.count) / Self.scale >= 36 && CGFloat(bar.y.count) / Self.scale <= 46, "\(kind) 막대 높이")
            // 안내 글(노랑 0.6) — 막대 위쪽 가운데에 있다
            let above = Int((height - 60) * Self.scale)
            let ink = (Int(50 * Self.scale)..<above).contains { y in
                (image.width / 4..<image.width * 3 / 4).contains { x in
                    let c = image.rgb(x, y)
                    return c.r > 80 && c.g > 80 && c.b < 40
                }
            }
            #expect(ink == (panel.messageLines != nil), "\(kind) 안내 글")
        }
    }

    // MARK: 줄

    private func row(_ kind: Kind, _ index: Int, width: CGFloat, dark: Bool = false, minHeight: CGFloat = 36) throws -> Rendered {
        let panel = try Self.panel(kind)
        let text = try #require(SnippetSearchRowComposer(panel: panel, panelWidth: Double(width)).row(panel.rows[index]))
        return try render(SnippetSearchRowView(text: text, theme: theme(dark: dark), minHeight: minHeight, onTap: {}).frame(width: width - 8))
    }

    @Test("줄 — 오른쪽 이름표, 목록이면 걸린 말에 형광펜", arguments: widths, [false, true])
    func resultRow(width: CGFloat, dark: Bool) throws {
        let image = try row(.results, 1, width: width, dark: dark)
        let badge = try #require(image.box(Self.isBadge))
        #expect(badge.x.lowerBound > image.width / 2)
        #expect(image.width - badge.x.upperBound <= Int(13 * Self.scale))
        // 둘째 줄 「나 같은 사랑 이야기」의 '사랑'만 — 왼쪽 절반, 아래 절반
        let mark = try #require(image.box(Self.isMark))
        #expect(mark.x.lowerBound > Int(12 * Self.scale))
        #expect(mark.x.count < Int(40 * Self.scale), "\(mark.x)")
        #expect(mark.y.lowerBound > image.height / 3)
    }

    @Test("훑어보기 줄에는 형광펜이 없고, 단축어가 없는 글이면 이름표도 없다")
    func browseRow() throws {
        let withTrigger = try row(.browse, 0, width: 393)
        #expect(withTrigger.box(Self.isBadge) != nil)
        #expect(withTrigger.box(Self.isMark) == nil)
        #expect(try row(.browse, 1, width: 393).box(Self.isBadge) == nil)
    }

    @Test("제목이 아주 길어도 이름표가 줄 안에 남는다")
    func longTitleKeepsBadge() throws {
        let catalog = SnippetSourceComposer.compose(
            order: [.userSnippets],
            userEntries: [SnippetEntry(trigger: "가", title: String(repeating: "긴 제목 ", count: 15), body: "본문")], packs: [:], builtInGroups: []).searchCatalog
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: "긴", tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw NotOpened() }
        let text = try #require(SnippetSearchRowComposer(panel: panel, panelWidth: 375).row(panel.rows[0]))
        let image = try render(SnippetSearchRowView(text: text, theme: theme(), minHeight: 36, onTap: {}).frame(width: 367))
        let badge = try #require(image.box(Self.isBadge))
        #expect(image.width - badge.x.upperBound <= Int(13 * Self.scale))
        #expect(badge.x.count > Int(40 * Self.scale), "'내 채움글'이 잘리지 않는다")
    }

    @Test("줄 최소 높이 — 아이폰 36, 아이패드 44", arguments: [CGFloat(36), 44])
    func rowHeight(minHeight: CGFloat) throws {
        #expect(CGFloat(try row(.results, 0, width: 393, minHeight: minHeight).height) / Self.scale >= minHeight)
    }

    // MARK: 고르기 줄

    private func filterBar(_ panel: SnippetSearchPanel) throws -> Rendered {
        try render(SnippetSearchFilterChips(panel: panel, theme: theme(), onSelect: { _ in }, onNarrow: {}).fixedSize())
    }

    @Test("고른 칩만 강조 색 — 고르면 강조가 오른쪽으로 옮겨 간다")
    func selectedChip() throws {
        let panel = try Self.panel(.results)
        let first = try #require(try filterBar(panel).box(Self.isMark))
        let second = try #require(try filterBar(panel.selecting(.titles)).box(Self.isMark))
        #expect(second.x.lowerBound > first.x.upperBound)
    }

    @Test("다시 찾기 칩은 있을 때만 줄 맨 뒤에 붙는다 · 줄 높이는 34 안")
    func narrowChip() throws {
        let panel = try Self.panel(.narrower)
        let narrowed = try #require(panel.narrowed())
        let image = try filterBar(panel)
        #expect(CGFloat(image.height) / Self.scale <= 34)
        #expect(image.width > (try filterBar(narrowed)).width)
    }

    @Test("찾은 말이 길면 160pt에서 끝을 줄인다 — 상자 밖으로 넘쳐 그리지 않는다")
    func longQuery() throws {
        let long = SnippetSearchQueryLabel(query: String(repeating: "가나다라", count: 12), theme: theme())
        let image = try render(ScrollViewLikeRow { long }.frame(width: 300, alignment: .leading))
        let ink = try #require(image.box { $0.r > 100 })
        #expect(CGFloat(ink.x.upperBound) / Self.scale <= 165)
        func width(_ word: String) throws -> CGFloat {
            CGFloat(try render(SnippetSearchQueryLabel(query: word, theme: theme()).fixedSize(horizontal: true, vertical: true)).width) / Self.scale
        }
        #expect(try width("사랑") < 80)
        #expect(try width(String(repeating: "가나다라", count: 12)) <= 164.5)
    }

    // MARK: 자판 자리

    private func root(panel: SnippetSearchPanel?, tools: [ToolbarTool?] = [nil, nil, nil, nil, nil, nil]) throws -> Rendered {
        let state = KeyboardViewState(layout: .dubeolsik, themeSpec: Self.spec, appearance: .light, toolPages: [tools])
        state.snippetSearchPanel = panel
        return try render(KeyboardRootView(
            state: state, onEvent: { _ in }, onToolTap: { _ in }, onSnippetSearchRowTap: { _ in }, onSnippetSearchSelect: { _ in },
            onSnippetSearchNarrow: {}, onSnippetSearchClose: {}).frame(width: 393))
    }

    @Test("판 값이 있으면 자판 대신 그린다 — 전체 높이는 그대로, 없으면 자판")
    func replacesKeypad() throws {
        func isKey(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.r > 150 && c.g < 60 }
        let keypad = try root(panel: nil)
        let panel = try root(panel: Self.panel(.featureOff))
        #expect(keypad.box(isKey) != nil)
        #expect(panel.box(isKey) == nil)
        #expect(panel.height == keypad.height)
    }

    @Test("도구 줄 — 배지 없는 보통 아이콘 하나")
    func toolbarIcon() throws {
        func iconBox(_ image: Rendered) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            var found: [Int] = []
            for x in 0..<image.width where (0..<Int(KeyboardRootView.toolbarHeight * Self.scale)).contains(where: { image.rgb(x, $0).r > 100 }) { found.append(x) }
            guard let first = found.first, let last = found.last else { return nil }
            return (first...last, 0...0)
        }
        let with = try #require(iconBox(root(panel: nil, tools: [.snippetSearch, nil, nil, nil, nil, nil])))
        #expect(with.x.count < Int(30 * Self.scale))
        #expect(iconBox(try root(panel: nil)) == nil)
    }

    @Test("도구를 누르면 그 도구로 콜백이 한 번 온다 — 화면 밖 투명한 창에 마우스 누름을 보낸다", arguments: [ToolbarTool.snippetSearch, .clipboard])
    func toolbarTap(tool: ToolbarTool) throws {
        var tapped: [ToolbarTool] = []
        let state = KeyboardViewState(layout: .dubeolsik, themeSpec: Self.spec, appearance: .light, toolPages: [[nil, tool, nil, nil, nil, nil]])
        let host = NSHostingView(rootView: KeyboardRootView(state: state, onEvent: { _ in }, onToolTap: { tapped.append($0) }).frame(width: 393))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // 창이 올라와 있지 않으면 SwiftUI가 누름을 받지 않는다 — 보이지 않게(투명, 화면 밖) 올린다
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        settle()
        func click(slot: Int) throws {
            let point = NSPoint(x: 393 * (CGFloat(slot) + 0.5) / 6, y: host.frame.height - KeyboardRootView.toolbarHeight / 2)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
                settle()
            }
        }
        try click(slot: 4)
        #expect(tapped.isEmpty, "빈칸은 아무 일도 없다")
        try click(slot: 1)
        #expect(tapped == [tool])
    }

    // MARK: 도구 개수 (2026-12-21 사장님 결정)

    private static let badgeRow: [ToolbarTool?] = [.cursorLeft, .cursorRight, .clipboard, .emoji, .snippetSearch, .dismiss]

    /// 도구 줄에서 글자·아이콘 잉크(노랑)가 있는 가로 덩어리들의 가운데(pt) — 12pt 넘게 비면 다른 덩어리다
    private func toolInkCenters(count: Int?, width: CGFloat) throws -> [CGFloat] {
        let state = KeyboardViewState(layout: .dubeolsik, themeSpec: Self.spec, appearance: .light, toolPages: [Self.badgeRow])
        state.snippetSearchCount = count
        let image = try render(KeyboardRootView(state: state, onEvent: { _ in }, onToolTap: { _ in }).frame(width: width))
        let rows = 0..<Int(KeyboardRootView.toolbarHeight * Self.scale)
        let inked = (0..<image.width).filter { x in rows.contains { image.rgb(x, $0).r > 100 && image.rgb(x, $0).g > 100 } }
        var groups: [ClosedRange<Int>] = []
        for x in inked {
            if let last = groups.last, x - last.upperBound <= Int(12 * Self.scale) {
                groups[groups.count - 1] = last.lowerBound...x
            } else {
                groups.append(x...x)
            }
        }
        return groups.map { CGFloat($0.lowerBound + $0.upperBound) / 2 / Self.scale }
    }

    /// 이웃이 옮겨지는 폭은 맥 그림으로 잰 값이다(2026-12-21). 같은 방법으로 잰 구절 찾기 배지는 한 자리 7pt, 세 자리 7pt, 999+ 13pt였고
    /// 채움글 찾기 배지는 한 자리가 가장 커서 8pt다(배지가 칸보다 좁아 이웃 아이콘 칸이 넓어진다). 아이폰 실측(구절 찾기 약 4pt)은 실기에서 다시 잰다
    @Test("개수가 있으면 도구 자리에 캡슐 배지, 없으면 보통 아이콘 — 이웃 아이콘은 8pt 넘게 옮겨지지 않는다", arguments: [CGFloat(375), 393])
    func toolCountBadge(width: CGFloat) throws {
        let plain = try toolInkCenters(count: nil, width: width)
        #expect(plain.count == 6)
        // 캡슐 바탕은 기능 키 색(초록) — 자판의 기능 키도 초록이라 도구 줄 높이 안에서만 본다
        let toolbarRows = 0..<Int(KeyboardRootView.toolbarHeight * Self.scale)
        func hasCapsule(_ image: Rendered) -> Bool {
            toolbarRows.contains { y in (0..<image.width).contains { x in
                let c = image.rgb(x, y)
                return c.r < 60 && c.g > 200 && c.b < 60
            } }
        }
        for count in [1, 12, 99, 357] {
            let state = KeyboardViewState(layout: .dubeolsik, themeSpec: Self.spec, appearance: .light, toolPages: [Self.badgeRow])
            state.snippetSearchCount = count
            let image = try render(KeyboardRootView(state: state, onEvent: { _ in }, onToolTap: { _ in }).frame(width: width))
            #expect(hasCapsule(image), "개수가 있으면 도구 줄에 캡슐이 있다")
            let centers = try toolInkCenters(count: count, width: width)
            #expect(centers.count == 6)
            let shifts = zip(plain, centers).enumerated().filter { $0.offset != 4 }.map { abs($0.element.0 - $0.element.1) }
            #expect(shifts.allSatisfy { $0 <= 8 }, "\(count): \(shifts)")
        }
        let noBadge = try root(panel: nil, tools: Self.badgeRow)
        #expect(!hasCapsule(noBadge), "개수가 없으면 캡슐이 없다")
    }

    @Test("개수 배지를 눌러도 도구 탭 그대로 — 채움글 찾기로 콜백이 한 번 온다")
    func toolCountBadgeTap() throws {
        var tapped: [ToolbarTool] = []
        let state = KeyboardViewState(layout: .dubeolsik, themeSpec: Self.spec, appearance: .light, toolPages: [[nil, .snippetSearch, nil, nil, nil, nil]])
        state.snippetSearchCount = 357
        let host = NSHostingView(rootView: KeyboardRootView(state: state, onEvent: { _ in }, onToolTap: { tapped.append($0) }).frame(width: 393))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        settle()
        // 배지가 제 폭을 먼저 가져가 둘째 칸이 조금 넓어진다 — 그래도 칸 가운데는 캡슐 안이다
        let point = NSPoint(x: 393 * 1.5 / 6, y: host.frame.height - KeyboardRootView.toolbarHeight / 2)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
            settle()
        }
        #expect(tapped == [.snippetSearch])
    }
}
