#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 긴 목록을 끝까지 내려도 화면 근처의 줄만 살아 있는지 — 채움글 찾기 판과 구절 찾기 판(`LongRowList`).
///
/// SE2(iOS 17.0.3)에서 `LazyVStack`이 지나간 줄을 놓지 않아 2,694줄을 내리면 키보드가 끝났다(`verify-se2-snippet-search.md` '실패 1').
/// 맥의 `LazyVStack`은 지나간 줄을 놓기는 하지만 가장 많을 때 예순 줄이 넘어(화면 스무 장 분), 아래 한도로도 옛 방식은 떨어진다.
@MainActor
@Suite("긴 목록 — 화면 근처의 줄만 살아 있다", .serialized)
struct LongRowListTests {

    /// 실기에서 키보드가 끝난 그 줄 수
    nonisolated private static let manyRows = 2_694
    /// 살아 있어도 되는 줄 — 화면 몇 장 분
    private static let liveScreens: CGFloat = 8

    enum Panel: CaseIterable { case snippets, bible }

    // MARK: 구간 식

    @Test("어느 자리에서든 보이는 줄이 구간에 모두 들고, 구간은 커지지 않는다", arguments: [CGFloat(40), 53], [CGFloat(54), 129, 320])
    func windowCoversViewport(pitch: CGFloat, viewport: CGFloat) {
        let most = Int((viewport + 2 * max(viewport, LongRowWindow.minimumMargin)) / pitch) + 2 * LongRowWindow.step + 1
        for count in [1, 2, 3, 9, Self.manyRows] {
            let height = LongRowWindow.topPadding + pitch * CGFloat(count) - LongRowWindow.spacing
            let bottom = max(0, height - viewport)
            // 위아래 끝에서 더 당긴 자리까지
            for scrolled in stride(from: -90, through: bottom + 90, by: count > 9 ? 37 : 5) {
                let live = LongRowWindow.range(count: count, contentHeight: height, scrolled: scrolled, viewportHeight: viewport)
                let visible = Self.visibleRows(count: count, pitch: pitch, top: min(max(0, scrolled), bottom), viewport: viewport)
                #expect(live.clamped(to: visible) == visible, "\(count)줄 \(scrolled)")
                #expect(live.count <= most && live.upperBound <= count)
            }
        }
        #expect(LongRowWindow.range(count: 0, contentHeight: 2, scrolled: 0, viewportHeight: viewport).isEmpty)
    }

    /// 빠르게 튕길 때와 VoiceOver의 '다음 줄'이 이 여유에 기댄다. 맥에서는 자리가 바로 와서 그림으로는 여유가 없어진 것이 안 보인다
    @Test("보이는 줄 위아래로 240pt 이상 더 그려 둔다 — 목록의 끝에서는 끝까지", arguments: [CGFloat(40), 53], [CGFloat(54), 129, 320])
    func windowKeepsMargin(pitch: CGFloat, viewport: CGFloat) {
        let count = Self.manyRows
        let height = LongRowWindow.topPadding + pitch * CGFloat(count) - LongRowWindow.spacing
        for scrolled in Array(stride(from: 0, through: height - viewport, by: 37)) + [height - viewport] {
            let live = LongRowWindow.range(count: count, contentHeight: height, scrolled: scrolled, viewportHeight: viewport)
            // 안 그린 첫 줄이 나타나기까지의 거리
            let above = scrolled - (LongRowWindow.topPadding + CGFloat(live.lowerBound) * pitch)
            let below = LongRowWindow.topPadding + CGFloat(live.upperBound) * pitch - (scrolled + viewport)
            #expect(live.lowerBound == 0 || above >= 240, "\(scrolled) 위 \(above)")
            #expect(live.upperBound == count || below >= 240, "\(scrolled) 아래 \(below)")
        }
    }

    /// 한 픽셀이라도 화면에 걸친 줄 — 구간 식과 따로, 줄마다 자리를 따져 센다
    private static func visibleRows(count: Int, pitch: CGFloat, top: CGFloat, viewport: CGFloat) -> Range<Int> {
        let near = max(0, Int(top / pitch) - 3)..<min(count, Int((top + viewport) / pitch) + 3)
        let visible = near.filter {
            let y = LongRowWindow.topPadding + CGFloat($0) * pitch - top
            return y < viewport && y + pitch - LongRowWindow.spacing > 0
        }
        return (visible.first ?? 0)..<(visible.last.map { $0 + 1 } ?? 0)
    }

    // MARK: 진짜 판

    private static let entries = (0..<manyRows).map {
        SnippetEntry(trigger: "글\($0)", title: "\($0)번째 글 🎉",
                     body: "\($0)번째 글의 사랑 말로 다 형용 못 하네 저 높고 높은 별을 넘어 이 낮고 낮은 땅 위에\n둘째 줄")
    }
    private static let verses = (0..<manyRows).map {
        BibleSearchRow(match: BibleVerseMatch(book: 1 + $0 / 900, chapter: 1 + $0 % 900 / 30, verse: 1 + $0 % 30), text: "\($0)번째로 하나님이 세상을 이처럼 사랑하사")
    }

    private struct NotOpened: Error {}

    private static func searchPanel() throws -> SnippetSearchPanel {
        let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: entries, packs: [:], builtInGroups: []).searchCatalog
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: "사랑", tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw NotOpened() }
        try #require(panel.rows.count == manyRows)
        return panel
    }

    private static func theme(_ id: String = "system", dark: Bool = false) throws -> ResolvedTheme {
        ResolvedTheme(spec: try ShippedThemes.theme(id), appearance: .system, systemColorScheme: dark ? .dark : .light)
    }

    private static func view(_ panel: Panel, onTap: @escaping (Int) -> Void = { _ in }) throws -> AnyView {
        switch panel {
        case .snippets:
            AnyView(SnippetSearchPanelView(panel: try searchPanel(), theme: try theme(), onRowTap: { onTap($0.item) }, onSelect: { _, _ in }, onWordAction: { _ in }, onClose: {}))
        case .bible:
            AnyView(BibleSearchPanelView(query: "사랑", rows: verses, theme: try theme(), onRowTap: { row in
                onTap(verses.firstIndex(of: row) ?? -1)
            }, onClose: {}))
        }
    }

    /// 화면 밖 투명한 창에 올린 목록
    @MainActor
    private struct Stage {
        let window: NSWindow
        let host: NSHostingView<AnyView>
        let list: NSScrollView

        init(_ view: AnyView, size: CGSize = CGSize(width: 375, height: 216), dark: Bool = false) throws {
            host = NSHostingView(rootView: Self.root(view, size: size, dark: dark))
            host.safeAreaRegions = []
            host.frame = NSRect(origin: .zero, size: size)
            window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.alphaValue = 0
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderFrontRegardless()
            Self.settle(host, 0.05)
            list = try #require(Self.tallestScroll(host))
        }

        private static func root(_ view: AnyView, size: CGSize, dark: Bool) -> AnyView {
            AnyView(view.frame(width: size.width, height: size.height).environment(\.colorScheme, dark ? .dark : .light))
        }

        /// 값만 바꿔 다시 그린다 — 뷰의 상태는 이어진다
        func update(_ view: AnyView) {
            host.rootView = Self.root(view, size: host.bounds.size, dark: false)
            Self.settle(host, 0.05)
        }

        static func settle(_ host: NSView, _ seconds: Double = 0.002) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.layoutSubtreeIfNeeded()
        }

        static func tallestScroll(_ view: NSView) -> NSScrollView? {
            func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
            return all(view).max { $0.frame.height < $1.frame.height }
        }

        var viewport: CGFloat { list.contentView.bounds.height }
        var contentHeight: CGFloat { list.documentView?.frame.height ?? 0 }
        var bottom: CGFloat { contentHeight - viewport }

        func scroll(to y: CGFloat, settling seconds: Double = 0.0005) {
            list.contentView.scroll(to: NSPoint(x: 0, y: y))
            list.reflectScrolledClipView(list.contentView)
            Self.settle(host, seconds)
        }

        /// 왼쪽 위에서 잰 자리를 마우스로 눌렀다 뗀다
        func click(at point: CGPoint) throws {
            let inWindow = host.convert(point, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(
                    with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
                Self.settle(host, 0.05)
            }
        }

        /// 살아 있는 줄 바탕의 위 끝(내용 안 자리)들
        func liveRowTops(rowHeight: CGFloat) -> Set<CGFloat> {
            guard let document = list.documentView, let root = document.layer else { return [] }
            let width = document.frame.width
            var tops: Set<CGFloat> = []
            func walk(_ layer: CALayer) {
                let frame = layer.convert(layer.bounds, to: root)
                if abs(frame.width - width) < 20, abs(frame.height - rowHeight) < 0.6 { tops.insert(frame.minY.rounded()) }
                layer.sublayers?.forEach(walk)
            }
            walk(root)
            return tops
        }
    }

    @Test("2,694줄을 끝까지 내렸다 올려도 살아 있는 줄은 화면 몇 장 분이고, 보여야 할 줄은 빠지지 않는다", arguments: Panel.allCases)
    func liveRowsStayBounded(panel: Panel) throws {
        let stage = try Stage(try Self.view(panel))
        defer { stage.window.close() }
        let pitch = (stage.contentHeight + 2) / CGFloat(Self.manyRows)
        #expect(pitch == pitch.rounded(), "줄 높이가 모두 같다 \(pitch)")
        let limit = Int(Self.liveScreens * stage.viewport / pitch)
        // 한 프레임에 갈 수 있는 만큼씩 이어서, 그다음 멀리 튕기기
        let down = Array(stride(from: 0, through: stage.bottom, by: 190)) + [stage.bottom]
        let flings = [0, stage.bottom, stage.bottom / 2, 300, stage.bottom - 700, 40_000, 39_000, 0]
        var most = 0
        for y in down + flings {
            stage.scroll(to: y)
            let live = stage.liveRowTops(rowHeight: pitch - 4)
            most = max(most, live.count)
            let visible = Self.visibleRows(count: Self.manyRows, pitch: pitch, top: y, viewport: stage.viewport)
            #expect(!visible.isEmpty && visible.allSatisfy { live.contains((2 + CGFloat($0) * pitch).rounded()) }, "\(y)")
        }
        #expect(most > 0 && most <= limit, "가장 많을 때 \(most)줄, 한도 \(limit)줄")
    }

    // MARK: 같은 배치

    /// SE2(iOS 17.0.3)에서 스크롤 막대를 끌면 목록이 통째로 빈 장이 찍혔다(`docs/v1.6.0/release/verify-se2-v160-final.md` '새로 찾은 것' 1).
    /// 막대 끌기는 한 장 사이에 수천 pt를 뛴다. 그릴 줄 범위를 상태에 담았다가 다음 갱신에서 그리면, 그 갱신이 늦은 장은 옛 범위의 줄만 있어 빈다.
    /// 맥은 상태 변화까지 한 번의 배치 안에서 끝내 그림으로는 이 늦음이 안 보인다 — 그래서 범위를 배치가 준 자리에서 바로 계산하는지 소스로 본다
    @Test("★ 그릴 줄 범위는 이번 배치의 자리에서 바로 정한다 — 상태에 담아 다음 갱신에서 그리지 않는다")
    func drawsFromThisLayout() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/KeyboardUI/LongRowList.swift").standardizedFileURL
        // 주석은 빼고 본다
        let code = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(!code.contains("@State"))
        #expect(!code.contains("onGeometryChange"))
        #expect(code.contains("GeometryReader { content in let frame = content.frame(in: .scrollView) let drawn = LongRowWindow.range(count: count,"
            + " contentHeight: content.size.height, scrolled: -frame.minY, viewportHeight: viewportHeight)"))
        #expect(code.contains("ForEach(items[drawn], id: id)"))
    }

    @Test("한 번에 멀리 뛰어도 한 번 배치하면 보이는 줄이 모두 있다", arguments: Panel.allCases)
    func farJumpInOneLayout(panel: Panel) throws {
        let stage = try Stage(try Self.view(panel))
        defer { stage.window.close() }
        let pitch = (stage.contentHeight + 2) / CGFloat(Self.manyRows)
        // 막대 끌기 — 한 장 사이에 여유(240pt)보다 훨씬 멀리
        for y in [stage.bottom / 2, 600, stage.bottom, 0, stage.bottom * 0.3, stage.bottom * 0.31, 9_000] {
            stage.list.contentView.scroll(to: NSPoint(x: 0, y: y))
            stage.list.reflectScrolledClipView(stage.list.contentView)
            stage.host.layout()
            let live = stage.liveRowTops(rowHeight: pitch - 4)
            let visible = Self.visibleRows(count: Self.manyRows, pitch: pitch, top: y, viewport: stage.viewport)
            #expect(!visible.isEmpty && visible.allSatisfy { live.contains((2 + CGFloat($0) * pitch).rounded()) }, "\(y)")
        }
    }

    /// 이 프로세스가 쓰는 물리 메모리(MB) — iOS가 키보드를 끝낼 때 보는 값과 같은 것
    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : .nan
    }

    /// 맥에서 잰 값: 옛 목록 +49MB, 새 목록 0MB(판정은 실기에서 한다).
    /// 프로세스 전체를 재는 값이라 다른 시험과 함께 돌면 그쪽 메모리가 섞인다 — 따로 부를 때만 돈다:
    /// `LONG_LIST_MEMORY=1 swift test --package-path Packages/KeyboardUI --filter memoryDoesNotPileUp`
    @Test("2,694줄을 끝까지 내려도 메모리가 쌓이지 않는다", .enabled(if: ProcessInfo.processInfo.environment["LONG_LIST_MEMORY"] != nil))
    func memoryDoesNotPileUp() throws {
        let stage = try Stage(try Self.view(.snippets))
        defer { stage.window.close() }
        stage.scroll(to: 2_000, settling: 0.2)
        let before = Self.footprint()
        for y in stride(from: 2_000, through: stage.bottom, by: 130) { autoreleasepool { stage.scroll(to: y) } }
        let grown = Self.footprint() - before
        #expect(grown < 10, "\(grown)MB 늘었다")
    }

    @Test("채움글 찾기 — 칩을 바꾸면 맨 위부터 시작한다")
    func newScopeStartsAtTop() throws {
        let panel = try Self.searchPanel()
        func view(_ panel: SnippetSearchPanel) throws -> AnyView {
            AnyView(SnippetSearchPanelView(panel: panel, theme: try Self.theme(), onRowTap: { _ in }, onSelect: { _, _ in }, onWordAction: { _ in }, onClose: {}))
        }
        let stage = try Stage(try view(panel))
        defer { stage.window.close() }
        stage.scroll(to: 9_000)
        let other = try #require(panel.filters.first { $0.scope != panel.selected })
        stage.update(try view(panel))
        #expect(stage.list.contentView.bounds.minY == 9_000, "같은 목록이면 자리를 지킨다")
        stage.update(try view(panel.selecting(other.scope)))
        let list = try #require(Stage.tallestScroll(stage.host))
        #expect(list.contentView.bounds.minY == 0)
    }

    /// 고른 책은 판이 쥔 상태라 칩을 진짜로 누른다
    @Test("구절 찾기 — 책을 바꾸면 맨 위부터 시작한다")
    func newBookStartsAtTop() throws {
        let stage = try Stage(try Self.view(.bible))
        defer { stage.window.close() }
        let pitch = (stage.contentHeight + 2) / CGFloat(Self.manyRows)
        stage.scroll(to: 9_000, settling: 0.05)
        // 책 줄은 높이 34pt에 위 틈 4pt. 첫 칩은 이미 고른 '전체'라 누르면 자리를 지킨다
        try stage.click(at: CGPoint(x: 30, y: 21))
        #expect(stage.list.contentView.bounds.minY == 9_000, "같은 책이면 자리를 지킨다")
        try stage.click(at: CGPoint(x: 130, y: 21))
        let list = try #require(Stage.tallestScroll(stage.host))
        let rows = ((list.documentView?.frame.height ?? 0) + 2) / pitch
        #expect([900, 894].contains(rows.rounded()), "책 하나의 줄만 남는다 \(rows)")
        #expect(list.contentView.bounds.minY == 0)
    }

    /// SwiftUI는 화면 읽기가 켜져 있다고 알려야 읽을 것을 만든다 — 맥에서 화면 읽기가 앱에 켜는 값을 잠깐 켠다
    private static func whileReadingScreen<Result>(_ body: () throws -> Result) rethrows -> Result {
        func turn(_ on: Bool) {
            _ = NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: on as NSNumber, with: "AXEnhancedUserInterface")
        }
        turn(true)
        defer { turn(false) }
        return try body()
    }

    /// `hidden()`만으로도 안 읽힌다(맥). 자를 흐리게 그리는 식으로 바꿔 하나 더 읽히게 되면 떨어진다
    @Test("자로 쓰는 숨은 줄은 화면 읽기에 나오지 않는다 — 줄마다 하나씩만")
    func rulerIsNotRead() throws {
        try Self.whileReadingScreen {
            let stage = try Stage(AnyView(LongRowList(items: Array(0..<5), id: \.self) { index in
                Text("\(index)").frame(maxWidth: .infinity, minHeight: 36)
            }))
            defer { stage.window.close() }
            // 처음 물을 때 만들기 시작한다
            _ = stage.host.accessibilityChildren()
            Stage.settle(stage.host, 0.05)
            #expect(stage.list.accessibilityChildren()?.count == 5)
        }
    }

    @Test("내린 자리에서 누르면 그 줄이 눌린다", arguments: Panel.allCases)
    func tapAfterScrolling(panel: Panel) throws {
        var tapped: [Int] = []
        let stage = try Stage(try Self.view(panel) { tapped.append($0) })
        defer { stage.window.close() }
        let pitch = (stage.contentHeight + 2) / CGFloat(Self.manyRows)
        for row in [0, 1_500, Self.manyRows - 2] {
            stage.scroll(to: min(stage.bottom, CGFloat(row) * pitch), settling: 0.05)
            let inList = NSPoint(x: 100, y: 2 + CGFloat(row) * pitch + 20)
            try stage.click(at: try #require(stage.list.documentView).convert(inList, to: stage.host))
        }
        #expect(tapped == [0, 1_500, Self.manyRows - 2])
    }

    // MARK: 줄 만들기

    private final class Counter { var made = 0 }

    @Test("구간이 움직여도 이미 있는 줄의 글은 다시 만들지 않는다")
    func rowsAreBuiltOnce() throws {
        let counter = Counter()
        let stage = try Stage(AnyView(LongRowList(items: Array(0..<300), id: \.self) { index in
            counter.made += 1
            return Text("\(index)").frame(maxWidth: .infinity, minHeight: 36)
        }))
        defer { stage.window.close() }
        for y in stride(from: 0, through: stage.bottom, by: 50) { stage.scroll(to: y) }
        // 자로 쓰는 첫 줄과, 처음 자리를 잴 때의 한두 번이 더 든다
        #expect(counter.made >= 300 && counter.made <= 310, "\(counter.made)")
    }

    @Test("내린 채 줄 수가 줄어도 남은 줄이 보인다")
    func shrinkingWhileScrolled() throws {
        func view(_ count: Int) -> AnyView {
            AnyView(LongRowList(items: Array(0..<count), id: \.self) { _ in Color.red.frame(height: 36) })
        }
        let stage = try Stage(view(2_000))
        defer { stage.window.close() }
        stage.scroll(to: 60_000)
        stage.update(view(10))
        #expect(stage.contentHeight == CGFloat(2 + 10 * 40 - 4))
        let picture = try ScreenPicture.draw(stage.host)
        let red = picture.count { x, y in x == 100 && picture.rgba(x, y)[0] > 200 && picture.rgba(x, y)[3] == 255 }
        #expect(red > picture.height * 8 / 10, "\(red)")
        stage.update(view(0))
        #expect(stage.contentHeight <= stage.viewport)
    }

    // MARK: 그림

    /// 옛 방식 — 같은 줄을 `LazyVStack`에 넣은 것. 이 그림과 한 픽셀도 다르면 안 된다
    private struct LazyReference<Item, ID: Hashable, Row: View>: View {
        let items: [Item]
        let id: KeyPath<Item, ID>
        @ViewBuilder let row: (Item) -> Row
        var body: some View {
            ScrollView { LazyVStack(spacing: 4) { ForEach(items, id: id) { row($0) } }.padding(.top, 2) }
        }
    }

    @Test("맨 위, 가운데, 맨 아래의 그림이 옛 목록과 픽셀까지 같다", arguments: ShippedThemes.ids, [CGFloat(320), 375, 393, 626])
    func sameAsLazyStack(themeID: String, width: CGFloat) throws {
        let panel = try Self.searchPanel()
        let composer = SnippetSearchRowComposer(panel: panel, panelWidth: Double(width))
        let ids = Array(panel.rows.prefix(30))
        for dark in [false, true] {
            let theme = try Self.theme(themeID, dark: dark)
            func row(_ id: SnippetSearchItemID) -> some View {
                SnippetSearchRowView(text: composer.row(id)!, theme: theme, minHeight: KeyboardMetrics.listRowMinHeight(panelWidth: width), onTap: {})
            }
            let size = CGSize(width: width - 8, height: 133)
            let new = try Stage(AnyView(LongRowList(items: ids, id: \.self, row: row)), size: size, dark: dark)
            let old = try Stage(AnyView(LazyReference(items: ids, id: \.self, row: row)), size: size, dark: dark)
            defer { [new, old].forEach { $0.window.close() } }
            #expect(new.contentHeight == old.contentHeight)
            // 조금씩 내린다 — 맥의 `LazyVStack`은 멀리 건너뛰면 지나친 줄의 높이를 어림해 제자리에서 몇 pt 어긋난다
            for y in stride(from: 0, through: new.bottom, by: 130).map({ $0 }) + [new.bottom] {
                new.scroll(to: y)
                old.scroll(to: y)
                guard [0, 650, new.bottom].contains(y) else { continue }
                [new, old].forEach { Stage.settle($0.host, 0.01) }
                let picture = try ScreenPicture.draw(new.host)
                #expect(picture == (try ScreenPicture.draw(old.host)), "\(themeID) \(width) 어두움 \(dark) \(y)")
                #expect((0..<picture.height).filter { picture.rgba(60, $0)[3] > 0 }.count > picture.height / 2, "빈 그림이 아니다")
            }
        }
    }

    @Test("목록이 제 배경을 칠하지 않는다 — 줄 사이 틈은 투명하다")
    func gapsStayClear() throws {
        let stage = try Stage(AnyView(LongRowList(items: Array(0..<100), id: \.self) { _ in Color.red.frame(height: 36) }), size: CGSize(width: 300, height: 160))
        defer { stage.window.close() }
        let picture = try ScreenPicture.draw(stage.host)
        #expect((0..<160).filter { picture.rgba(200, $0 * 2)[3] == 0 }.count == 2 + 3 * 4 + 2)
    }
}
#endif
