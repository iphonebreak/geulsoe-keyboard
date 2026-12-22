#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 낱말 칩 접기 — 두 판이 같이 쓰는 그림(`SearchWordFoldedChip`·`SearchWordExpandedChips`, PDR `bible-search-word-chips.md` 11절).
///
/// 팔레트: 배경 검정 · 고르지 않은 칩 초록 · 고른 칩 파랑 · 글자 노랑.
/// 펼친 칸은 세 줄까지 스크롤 뷰 없이 그린다 — macOS `ImageRenderer`는 스크롤 뷰 안을 그리지 않으므로
/// 그림이 나오면 스크롤 뷰가 없다는 뜻이고, 비면 스크롤 뷰로 갔다는 뜻이다(이것으로 `ViewThatFits`의 고름을 본다).
@MainActor
@Suite("낱말 칩 접기 — 접힌 칩과 펼친 칸")
struct SearchWordFoldViewTests {

    private static let spec = ThemeSpec(
        id: "word-fold-probe", displayName: "word-fold-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#FFFF00", accent: "#0000FF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#C00000", functionKey: "#00C000", keyText: "#FFFF00", accent: "#0000FF"))
    private static let scale: CGFloat = 2
    /// SE2 판 안쪽 폭 — 화면 375에서 루트 여백 3 × 2와 판 여백 4 × 2를 뺀 값(펼친 칸이 받는 폭)
    static let se2Width: CGFloat = 375 - 6 - 8

    private static func theme() -> ResolvedTheme {
        ResolvedTheme(spec: spec, appearance: .light, systemColorScheme: .light)
    }

    // MARK: 재료 — 11-2절 표의 경우들

    private static func items(_ chips: [(String, String)], selected: Int = 0, expanded: Bool = true) -> SearchWordChipItems {
        SearchWordChipItems(chips: chips.map { SearchWordChipItems.Chip(name: $0.0, count: $0.1) },
                            selectedIndex: selected, isExpanded: expanded, spokenValue: "")
    }

    /// 시안 — '여호와는 광대하시니 극진히 찬양' + 네 낱말: 두 줄
    nonisolated static let sample = [("여호와는 광대하시니 극진히 찬양", "(2)"), ("여호와는", "(147)"), ("광대하시니", "(5)"), ("극진히", "(3)"), ("찬양", "(81)")]
    /// 다섯 글자 낱말 다섯 — 처음 칩이 한 줄을 다 쓰고 낱말은 한 줄에 셋: 세 줄
    nonisolated static let fiveByFive: [(String, String)] = {
        let words = ["가나다라마", "바사아자차", "카타파하가", "나다라마바", "사아자차카"]
        return [(words.joined(separator: " "), "(1)")] + words.map { ($0, "(12)") }
    }()
    /// 48자 문구 + 아홉 글자 안팎 낱말 다섯 — 낱말이 한 줄에 둘: 네 줄(칸은 세 줄 높이에서 막힌다)
    nonisolated static let long: [(String, String)] = {
        let words = ["가나다라마바사아자", "차카타파하가나다라", "마바사아자차카타파", "하가나다라마바사아", "자차카타파하가나다"]
        return [(words.joined(separator: " "), "(1)")] + words.map { ($0, "(12)") }
    }()

    // MARK: 그리기

    private struct Rendered {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        func rgb(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let offset = (y * width + x) * 4
            return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
        }

        /// 조건에 맞는 픽셀이 있는 가로줄들을 이어진 덩어리로 묶는다 — 칩 줄 수
        func rows(_ matches: ((r: Int, g: Int, b: Int)) -> Bool) -> [ClosedRange<Int>] {
            group((0..<height).filter { y in (0..<width).contains { matches(rgb($0, y)) } })
        }

        func columns(_ matches: ((r: Int, g: Int, b: Int)) -> Bool) -> [ClosedRange<Int>] {
            group((0..<width).filter { x in (0..<height).contains { matches(rgb(x, $0)) } })
        }

        private func group(_ indices: [Int]) -> [ClosedRange<Int>] {
            var groups: [ClosedRange<Int>] = []
            for index in indices {
                if let last = groups.last, last.upperBound == index - 1 {
                    groups[groups.count - 1] = last.lowerBound...index
                } else {
                    groups.append(index...index)
                }
            }
            return groups
        }
    }

    private static func render(_ view: some View) throws -> Rendered {
        let renderer = ImageRenderer(content: view.fixedSize().background(Color.black))
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    private static func isChip(_ c: (r: Int, g: Int, b: Int)) -> Bool {
        (c.b > 150 && c.r < 60 && c.g < 60) || (c.g > 150 && c.r < 60 && c.b < 60)
    }
    private static func isSelected(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.b > 150 && c.r < 60 && c.g < 60 }

    private static func expanded(_ chips: [(String, String)], selected: Int = 0) -> SearchWordExpandedChips {
        SearchWordExpandedChips(items: items(chips, selected: selected), theme: theme(), onAction: { _ in })
    }

    /// 판이 주는 자리(SE2 폭, 높이는 넉넉히)에서 펼친 칸이 차지하는 높이
    private static func height(of view: some View, width: CGFloat = se2Width) -> CGFloat {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 216)).height
    }

    // MARK: 시험 — 펼친 칸

    @Test("펼친 칸 — SE2 폭에서 시안은 두 줄, 다섯 글자 다섯은 세 줄, 둘 다 스크롤 뷰 없이 다 보인다",
          arguments: [(sample, 2), (fiveByFive, 3)])
    func expandedFits(chips: [(String, String)], lines: Int) throws {
        let flow = try Self.render(Self.expanded(chips).flow.frame(width: Self.se2Width))
        #expect(flow.rows(Self.isChip).count == lines)
        // 칸 전체를 그려도 칩이 나온다 = 스크롤 뷰가 아니라 배치 그대로다(스크롤 뷰 안은 macOS 렌더가 못 그린다)
        let whole = try Self.render(Self.expanded(chips).frame(width: Self.se2Width))
        #expect(whole.rows(Self.isChip).count == lines)
        #expect(abs(Self.height(of: Self.expanded(chips)) - CGFloat(flow.height) / Self.scale) < 1, "칸 높이 = 칩 줄 높이")
        #expect(Self.height(of: Self.expanded(chips)) <= SearchWordExpandedChips.maxHeight)
    }

    /// 칩 한 줄 높이(macOS에서 잰 값)로 낸 '두 줄 반' — 위 여백 3 + 두 줄과 줄 사이(28 + 6) × 2 + 셋째 줄 절반 14
    static let twoAndHalf: CGFloat = 3 + 34 * 2 + 14
    /// '한 줄 반'
    static let oneAndHalf: CGFloat = 3 + 34 + 14

    @Test("펼친 칸 — 네 줄이 되면 세 줄(104) 안에서 가장 큰 '몇 줄 반'(두 줄 반 85)에서 막히고 그 안에서 위아래로 민다")
    func expandedOverflowScrolls() throws {
        let flow = try Self.render(Self.expanded(Self.long).flow.frame(width: Self.se2Width))
        #expect(flow.rows(Self.isChip).count == 4)
        #expect(Self.height(of: Self.expanded(Self.long)) == Self.twoAndHalf)
        let whole = try Self.render(Self.expanded(Self.long).frame(width: Self.se2Width))
        #expect(whole.rows(Self.isChip).isEmpty, "스크롤 뷰로 갔다(macOS 렌더는 스크롤 뷰 안을 그리지 않는다)")
    }

    /// SE2 판(216)에서 '돌아가기' 막대·구분선·간격을 뺀 자리 — 펼친 칸과 목록이 나눠 쓰는 높이
    nonisolated static let listShare: CGFloat = 170
    /// 높이 배율 80%(설정 하한)의 같은 자리 — 판 172.8에서 '돌아가기' 막대와 간격 40, 구분선과 간격 9, 펼친 칸 위 여백 4를 뺀 값.
    /// 펼친 칸 상한은 여기서 목록 한 줄 몫(38)을 뺀 81.8이다(검증자 어림 127은 위 여백·구분선을 넣지 않은 값)
    nonisolated static let lowListShare: CGFloat = 216 * 0.8 - 40 - 9 - 4
    /// 구절 판 목록 한 줄 몫 — 첫 줄 위 틈 2 + 줄 36
    static let bibleReserve: CGFloat = LongRowWindow.topPadding + 36

    /// 판처럼: 위에 펼친 칸, 아래에 늘어나는 목록 자리(빨강). 판과 같은 `SearchPanelColumn`(구분선 자리는 0)으로 놓고,
    /// 스크롤 안까지 그리는 호스팅 뷰로 그려 목록 자리 위 끝을 잰다
    private static func listTop(_ chips: [(String, String)], share: CGFloat) throws -> CGFloat {
        let panel = SearchPanelColumn(spacing: 0, listReserve: bibleReserve) {
            Self.expanded(chips)
            Color.clear.frame(height: 0)
            Color(red: 1, green: 0, blue: 0).frame(maxHeight: .infinity)
        }
        .frame(width: Self.se2Width, height: share)
        .background(Color.black)
        let picture = try ScreenPicture.draw(panel, size: CGSize(width: Self.se2Width, height: share))
        let x = picture.width - 4
        let redTop = try #require((0..<picture.height).first { y in let c = picture.rgba(x, y); return c[0] > 200 && c[1] < 60 && c[2] < 60 })
        return CGFloat(redTop) / Self.scale
    }

    @Test("판 안에서도 펼친 칸은 제 높이를 지킨다 — 아래 늘어나는 목록과 높이를 나누지 않는다(두 줄 68, 세 줄 102, 넘치면 두 줄 반 85)",
          arguments: [(sample, CGFloat(68)), (fiveByFive, CGFloat(102)), (long, nil)] as [([(String, String)], CGFloat?)])
    func expandedKeepsHeightInPanel(chips: [(String, String)], expected: CGFloat?) throws {
        let height = expected ?? Self.twoAndHalf
        let top = try Self.listTop(chips, share: Self.listShare)
        #expect(abs(top - height) <= 1, "목록 자리 위 끝 \(top)")
    }

    @Test("높이를 낮춘 키보드(80%) — 상한이 목록 한 줄이 온전히 남는 높이(81.8)로 내려가 세 줄도 넘친다: 한 줄 반에서 막고 민다, 두 줄은 그대로",
          arguments: [(sample, CGFloat(68)), (fiveByFive, nil), (long, nil)] as [([(String, String)], CGFloat?)])
    func expandedLeavesOneRowWhenLow(chips: [(String, String)], expected: CGFloat?) throws {
        let cap = Self.lowListShare - Self.bibleReserve
        #expect(cap < SearchWordExpandedChips.maxHeight && cap < Self.twoAndHalf, "80%에서는 두 줄 반보다 낮은 상한이 걸린다")
        let top = try Self.listTop(chips, share: Self.lowListShare)
        #expect(abs(top - (expected ?? Self.oneAndHalf)) <= 1, "목록 자리 위 끝 \(top)")
        #expect(Self.lowListShare - top >= Self.bibleReserve - 0.5, "목록 한 줄이 온전히 남는다")
    }

    @Test("넘칠 때 마지막에 보이는 칩 줄은 반쯤 잘린다 — 100%는 두 줄 + 반 줄, 80%는 한 줄 + 반 줄(밀 수 있다는 표시)",
          arguments: [(listShare, 3), (lowListShare, 2)] as [(CGFloat, Int)])
    func overflowShowsHalfLine(share: CGFloat, bands: Int) throws {
        let panel = SearchPanelColumn(spacing: 0, listReserve: Self.bibleReserve) {
            Self.expanded(Self.long)
            Color.clear.frame(height: 0)
            Color(red: 1, green: 0, blue: 0).frame(maxHeight: .infinity)
        }
        .frame(width: Self.se2Width, height: share)
        .background(Color.black)
        let picture = try ScreenPicture.draw(panel, size: CGSize(width: Self.se2Width, height: share))
        let red = { (c: [Int]) in c[0] > 200 && c[1] < 60 && c[2] < 60 }
        let listTop = try #require((0..<picture.height).first { y in red(picture.rgba(picture.width - 4, y)) })
        let rows = (0..<listTop).filter { y in (0..<picture.width).contains { let c = picture.rgba($0, y); return Self.isChip((c[0], c[1], c[2])) } }
        let groups = rows.reduce(into: [ClosedRange<Int>]()) { groups, y in
            if let last = groups.last, last.upperBound == y - 1 { groups[groups.count - 1] = last.lowerBound...y } else { groups.append(y...y) }
        }
        #expect(groups.count == bands, "\(groups.map { CGFloat($0.count) / Self.scale })")
        let full = try #require(groups.first)
        let last = try #require(groups.last)
        let fullHeight = CGFloat(full.count) / Self.scale
        let lastHeight = CGFloat(last.count) / Self.scale
        #expect(abs(fullHeight - 28) <= 1, "온전한 줄 \(fullHeight)")
        #expect(abs(lastHeight - fullHeight / 2) <= 1.5, "마지막 줄은 반쯤 \(lastHeight)")
        #expect(last.upperBound == listTop - 1 || listTop - last.upperBound <= 2, "잘린 줄이 칸 아래 끝에 닿는다")
    }

    @Test("'몇 줄 반' 높이 — 상한 안의 가장 큰 값, 반 줄도 안 들어가면 상한")
    func peekHeights() {
        let peek = { (cap: CGFloat) in SearchWordChipsCap.peekHeight(cap: cap, line: 28, padding: 3, spacing: 6) }
        #expect(peek(104) == 85, "두 줄 반")
        #expect(peek(119) == 119 && peek(118.9) == 85, "세 줄 반 경계")
        #expect(peek(81.8) == 51, "한 줄 반")
        #expect(peek(17) == 17 && peek(16) == 16, "반 줄 하나 / 그것도 안 되면 상한")
    }

    @Test("판 칸 나누기 — 위 칸에는 목록 한 줄 몫을 남긴 높이를 제안하고, 나머지가 목록이다")
    func columnHeights() {
        // 넉넉한 판: 위 칸이 고른 높이(104) 그대로
        var proposed: CGFloat = 0
        let wide = SearchPanelColumn.heights(total: 179, divider: 1, spacing: 4, listReserve: 38) { proposed = $0; return min($0, 104) }
        #expect(proposed == CGFloat(179 - 1 - 8 - 38))
        #expect(wide.top == 104 && wide.list == 179 - 104 - 1 - 8)
        // 낮은 판: 상한이 목록 한 줄 몫을 남긴다
        let low = SearchPanelColumn.heights(total: 136, divider: 1, spacing: 4, listReserve: 38) { min($0, 104) }
        #expect(low.top == 136 - 1 - 8 - 38 && low.list == 38)
        // 아주 낮아도 음수가 아니다
        let tiny = SearchPanelColumn.heights(total: 20, divider: 1, spacing: 4, listReserve: 38) { $0 }
        #expect(tiny.top == 0 && tiny.list == 11)
        // 위 칸이 하한(한 줄 반 + 위 여백 55)을 고집해도 판을 넘지 않고, 목록은 음수가 아니다
        let floor = SearchPanelColumn.heights(total: 98, divider: 1, spacing: 4, listReserve: 52) { max($0, 55) }
        #expect(floor.top == 55 && floor.list == 98 - 55 - 9)
        let over = SearchPanelColumn.heights(total: 40, divider: 1, spacing: 4, listReserve: 52) { max($0, 55) }
        #expect(over.top == 31 && over.list == 0)
        let none = SearchPanelColumn.heights(total: 5, divider: 1, spacing: 4, listReserve: 52) { _ in 55 }
        #expect(none.top == 0 && none.list == 0)
    }

    @Test("채움글 판이 남기는 목록 한 줄 몫(50)은 실제 줄 높이를 덮는다 — 두 줄(제목, 본문) 줄")
    func snippetRowReserveCoversRow() throws {
        let state = try KeyboardScreen.searchResults.state(theme: Self.spec)
        let panel = try #require(state.snippetSearchPanel)
        let first = try #require(panel.rows.first)
        let text = try #require(SnippetSearchRowComposer(panel: panel, panelWidth: Double(Self.se2Width)).row(first))
        let row = SnippetSearchRowView(text: text, theme: Self.theme(), minHeight: 36, onTap: {})
        let height = NSHostingController(rootView: row).sizeThatFits(in: CGSize(width: Self.se2Width, height: 300)).height
        #expect(height <= SnippetSearchRowView.contentHeight && height > SnippetSearchRowView.contentHeight - 4, "줄 높이 \(height)")
        #expect(SnippetSearchRowView.height(minHeight: 36) == 50 && SnippetSearchRowView.height(minHeight: 60) == 60)
    }

    @Test("흐름 배치는 줄을 바꿀 때 칩 사이 간격을 셈에 넣는다 — 빼면 줄 끝 칩이 간격만큼 밖으로 나간다")
    func flowCountsSpacing() {
        // 100 + 6 + 100 = 206: 폭 205면 다음 줄, 206이면 한 줄
        #expect(SearchChipFlow.lines(widths: [100, 100], limit: 205, spacing: 6) == [[0], [1]])
        #expect(SearchChipFlow.lines(widths: [100, 100], limit: 206, spacing: 6) == [[0, 1]])
        #expect(SearchChipFlow.lines(widths: [50, 50, 50], limit: 162, spacing: 6) == [[0, 1, 2]])
        #expect(SearchChipFlow.lines(widths: [50, 50, 50], limit: 161, spacing: 6) == [[0, 1], [2]])
        // 한 줄보다 긴 칩도 제 줄 하나를 쓴다
        #expect(SearchChipFlow.lines(widths: [300, 20], limit: 200, spacing: 6) == [[0], [1]])
    }

    @Test("펼치고 접는 움직임 — 평소 0.2초, 동작 줄이기면 움직이지 않는다")
    func reduceMotionStill() throws {
        #expect(SearchWordFoldAnimation.animation(reduceMotion: true) == nil)
        #expect(SearchWordFoldAnimation.animation(reduceMotion: false) == .easeOut(duration: 0.2))
        // 그 판정을 실제로 건다 — 환경 값을 읽어 넘긴다(macOS 시험에서 동작 줄이기 환경을 켤 수 없어 소스로 본다)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/KeyboardUI/SearchWordFoldChips.swift")
        let code = try String(contentsOf: url, encoding: .utf8)
        #expect(code.contains("@Environment(\\.accessibilityReduceMotion) private var reduceMotion"))
        #expect(code.contains("content.animation(Self.animation(reduceMotion: reduceMotion), value: isExpanded)"))
    }

    // MARK: 시험 — 펼친 동안 책 줄·종류 줄을 숨긴다

    /// 판 위에서부터 첫 목록 줄(빨강) 전까지, 칩 색(파랑·초록) 띠가 몇 개인가 — 펼친 칸의 줄 수와 같아야 한다(책·종류 줄이 남으면 하나 더)
    private static func chipBandsAboveList(_ view: some View, size: CGSize) throws -> Int {
        let picture = try ScreenPicture.draw(view, size: size)
        let red = { (c: [Int]) in c[0] > 200 && c[1] < 60 && c[2] < 60 }
        let listTop = try #require((0..<picture.height).first { y in (0..<picture.width).contains { red(picture.rgba($0, y)) } })
        let chipRows = (0..<listTop).filter { y in
            (0..<picture.width).contains { let c = picture.rgba($0, y); return Self.isChip((c[0], c[1], c[2])) }
        }
        return chipRows.reduce(into: [ClosedRange<Int>]()) { groups, y in
            if let last = groups.last, last.upperBound == y - 1 { groups[groups.count - 1] = last.lowerBound...y } else { groups.append(y...y) }
        }.count
    }

    @Test("펼친 동안 구절 판의 책 줄과 채움글 판의 종류 줄은 숨는다 — 펼친 칸 아래로 밀려 그려지지 않는다")
    func expandedHidesFilterRows() throws {
        let size = CGSize(width: 375 - 6, height: 216)
        // 구절 판 — 시안 다섯 칩(두 줄)
        let words = Self.sample.dropFirst().map(\.0)
        let match = BibleVerseMatch(book: 19, chapter: 145, verse: 3)
        let first = BibleSearchResult(matchedQuery: Self.sample[0].0, typedText: Self.sample[0].0, matches: [match])
        let bible = try #require(BibleSearchWordChoices.make(tail: words.joined(separator: " "), isTruncated: false, first: first) {
            BibleSearchResult(matchedQuery: $0, typedText: $0, matches: [match, BibleVerseMatch(book: 1, chapter: 1, verse: 1)])
        })
        func biblePanel(_ chips: BibleSearchWordChoices) -> some View {
            BibleSearchPanelView(query: chips.selected.word, rows: [BibleSearchRow(match: match, text: "본문")], wordChips: chips,
                                 theme: Self.theme(), onRowTap: { _ in }, onClose: {})
                .frame(width: size.width, height: size.height).background(Color.black)
        }
        let bibleExpanded = try #require(bible.applying(.toggle, at: 0))
        let bibleLines = try Self.render(SearchWordExpandedChips(items: BibleSearchChipRow.items(bibleExpanded), theme: Self.theme(), onAction: { _ in })
            .flow.frame(width: size.width - 8)).rows(Self.isChip).count
        #expect(try Self.chipBandsAboveList(biblePanel(bible), size: size) == 1, "접힘: 접힌 칩과 책 칩이 한 줄")
        #expect(try Self.chipBandsAboveList(biblePanel(bibleExpanded), size: size) == bibleLines, "펼침: 낱말 칩 줄만(\(bibleLines))")

        // 채움글 판
        let screen = try KeyboardScreen.searchWordsExpanded.state(theme: Self.spec)
        let expanded = try #require(screen.snippetSearchPanel)
        let folded = try #require(expanded.applyingWordAction(.toggle, at: 1))
        func snippetPanel(_ panel: SnippetSearchPanel) -> some View {
            SnippetSearchPanelView(panel: panel, theme: Self.theme(), onRowTap: { _ in }, onSelect: { _, _ in }, onWordAction: { _ in }, onClose: {})
                .frame(width: size.width, height: size.height).background(Color.black)
        }
        let choices = try #require(expanded.wordChoices)
        let snippetLines = try Self.render(SearchWordExpandedChips(items: SnippetSearchFilterChips.items(choices), theme: Self.theme(), onAction: { _ in })
            .flow.frame(width: size.width - 8)).rows(Self.isChip).count
        #expect(folded.wordChoices?.fold.isExpanded == false)
        #expect(try Self.chipBandsAboveList(snippetPanel(folded), size: size) == 1, "접힘: 접힌 칩과 종류 칩이 한 줄")
        #expect(try Self.chipBandsAboveList(snippetPanel(expanded), size: size) == snippetLines, "펼침: 낱말 칩 줄만(\(snippetLines))")
    }

    // MARK: 시험 — 높이를 낮춘 키보드(80%)의 판

    /// 판 그림에서 첫 목록 줄(빨강) 띠의 높이
    private static func firstListRowHeight(_ view: some View, size: CGSize) throws -> CGFloat {
        let picture = try ScreenPicture.draw(view, size: size)
        // 줄 왼쪽 여백 안(판 여백 4 + 6) — 글자(줄 여백 10·12)가 띠를 끊지 않고, 둥근 모서리보다 안쪽이다
        let x = Int(10 * Self.scale)
        let red = (0..<picture.height).filter { y in let c = picture.rgba(x, y); return c[0] > 200 && c[1] < 60 && c[2] < 60 }
        let top = try #require(red.first)
        let band = red.prefix { $0 - top == red.firstIndex(of: $0)! - red.firstIndex(of: top)! }
        return CGFloat(band.count) / Self.scale
    }

    /// 긴 낱말 다섯 — SE2 폭에서 네 줄(넘침)
    private static let lowTail = "여호와께서이르시되 이스라엘자손들에게 예루살렘성전으로가서 감사의제사를드리고 노래하며기뻐하라"

    @Test("높이 80%(216 × 0.8)의 두 판 — 넘치게 펼쳐도 목록 첫 줄이 온전히 보인다(구절 36, 채움글 두 줄 줄)")
    func lowPanelsKeepOneRow() throws {
        let size = CGSize(width: 375 - 6, height: 216 * 0.8)
        let words = Self.lowTail.split(separator: " ").map(String.init)
        // 구절 판
        let match = BibleVerseMatch(book: 19, chapter: 145, verse: 3)
        let first = BibleSearchResult(matchedQuery: Self.lowTail, typedText: Self.lowTail, matches: [match])
        let bible = try #require(BibleSearchWordChoices.make(tail: Self.lowTail, isTruncated: false, first: first) {
            BibleSearchResult(matchedQuery: $0, typedText: $0, matches: [match])
        })
        let bibleExpanded = try #require(bible.applying(.toggle, at: 0))
        let biblePanel = BibleSearchPanelView(query: Self.lowTail, rows: [BibleSearchRow(match: match, text: "본문")], wordChips: bibleExpanded,
                                              theme: Self.theme(), onRowTap: { _ in }, onClose: {})
            .frame(width: size.width, height: size.height).background(Color.black)
        let bibleRow = try Self.firstListRowHeight(biblePanel, size: size)
        #expect(bibleRow >= 36 - 1, "구절 첫 줄 \(bibleRow) — 위아래 끝 픽셀은 섞인 색이라 1을 봐준다")

        // 채움글 판
        var entries = [SnippetEntry(triggers: [], title: "처음 글", body: Self.lowTail + " 끝")]
        for word in words { entries.append(SnippetEntry(triggers: [], title: word + " 글", body: word + " 이야기")) }
        let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: entries, packs: [:], builtInGroups: []).searchCatalog
        guard case .open(let opened) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: Self.lowTail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { Issue.record("판이 열리지 않았다"); return }
        let firstResult = try #require(opened.firstResult)
        let choices = try #require(SnippetSearchWordChoices.make(tail: Self.lowTail, isTruncated: false, first: firstResult, catalog: catalog))
        let expanded = try #require(opened.withWordChoices(choices).applyingWordAction(.toggle, at: 0))
        let lines = try Self.render(SearchWordExpandedChips(items: SnippetSearchFilterChips.items(choices), theme: Self.theme(), onAction: { _ in })
            .flow.frame(width: size.width - 8)).rows(Self.isChip).count
        #expect(lines >= 4, "넘치는 경우를 본다")
        let snippetPanel = SnippetSearchPanelView(panel: expanded, theme: Self.theme(), onRowTap: { _ in }, onSelect: { _, _ in },
                                                  onWordAction: { _ in }, onClose: {})
            .frame(width: size.width, height: size.height).background(Color.black)
        let snippetRow = try Self.firstListRowHeight(snippetPanel, size: size)
        #expect(snippetRow >= SnippetSearchRowView.contentHeight - 4, "채움글 첫 줄 \(snippetRow)")
    }

    // MARK: 시험 — 가로 화면(가장 낮은 판)

    /// SE2 가로 판 — 화면 667 × 375에서 키보드 뷰 상한 188(화면 높이 절반)에서 툴바 46과 아래 여백 4를 뺀 138.
    /// 가로에서는 높이 배율 최소(80% = 172.8)·숫자 줄 끔도 이 상한보다 높아, 아이폰에서 나올 수 있는 가장 낮은 판이 곧 이 값이다
    nonisolated static let se2LandscapeHeight: CGFloat = (375 * 0.5).rounded() - 46 - 4
    /// 키보드 코드의 자판 높이 하한(`minKeyboardAreaHeight`) — 더 낮은 판은 그려지지 않는다
    nonisolated static let codeFloorHeight: CGFloat = 120

    /// 긴 낱말 다섯을 펼친 구절 판
    private static func expandedBiblePanel(size: CGSize) throws -> some View {
        let match = BibleVerseMatch(book: 19, chapter: 145, verse: 3)
        let first = BibleSearchResult(matchedQuery: lowTail, typedText: lowTail, matches: [match])
        let bible = try #require(BibleSearchWordChoices.make(tail: lowTail, isTruncated: false, first: first) {
            BibleSearchResult(matchedQuery: $0, typedText: $0, matches: [match])
        })
        let expanded = try #require(bible.applying(.toggle, at: 0))
        return BibleSearchPanelView(query: lowTail, rows: [BibleSearchRow(match: match, text: "본문")], wordChips: expanded,
                                    theme: theme(), onRowTap: { _ in }, onClose: {})
            .frame(width: size.width, height: size.height).background(Color.black)
    }

    /// 긴 낱말 다섯을 펼친 채움글 판과 그 낱말 칩
    private static func expandedSnippetPanel(size: CGSize) throws -> (view: some View, choices: SnippetSearchWordChoices) {
        let words = lowTail.split(separator: " ").map(String.init)
        var entries = [SnippetEntry(triggers: [], title: "처음 글", body: lowTail + " 끝")]
        for word in words { entries.append(SnippetEntry(triggers: [], title: word + " 글", body: word + " 이야기")) }
        let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: entries, packs: [:], builtInGroups: []).searchCatalog
        guard case .open(let opened) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: lowTail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw PanelNotOpened() }
        let firstResult = try #require(opened.firstResult)
        let choices = try #require(SnippetSearchWordChoices.make(tail: lowTail, isTruncated: false, first: firstResult, catalog: catalog))
        let expanded = try #require(opened.withWordChoices(choices).applyingWordAction(.toggle, at: 0))
        let view = SnippetSearchPanelView(panel: expanded, theme: theme(), onRowTap: { _ in }, onSelect: { _, _ in },
                                          onWordAction: { _ in }, onClose: {})
            .frame(width: size.width, height: size.height).background(Color.black)
        return (view, choices)
    }

    private struct PanelNotOpened: Error {}

    /// 판 그림의 칩 띠(목록 첫 줄 전까지)와 '돌아가기' 막대(아래 끝에서 위로 이어진 기능 키 색 띠, 판 폭 1/4 자리)
    private static func landscapeBands(_ view: some View, size: CGSize) throws -> (chips: [CGFloat], bar: CGFloat, barReachesBottom: Bool) {
        let picture = try ScreenPicture.draw(view, size: size)
        let red = { (c: [Int]) in c[0] > 200 && c[1] < 60 && c[2] < 60 }
        let listTop = try #require((0..<picture.height).first { y in (0..<picture.width).contains { red(picture.rgba($0, y)) } })
        let chipRows = (0..<listTop).filter { y in
            (0..<picture.width).contains { let c = picture.rgba($0, y); return Self.isChip((c[0], c[1], c[2])) }
        }
        let groups = chipRows.reduce(into: [ClosedRange<Int>]()) { groups, y in
            if let last = groups.last, last.upperBound == y - 1 { groups[groups.count - 1] = last.lowerBound...y } else { groups.append(y...y) }
        }
        let x = picture.width / 4
        let green = { (y: Int) in let c = picture.rgba(x, y); return c[1] > 150 && c[0] < 60 && c[2] < 60 }
        // 아래 끝의 섞인 색 한 줄을 봐준다
        let bottom = (picture.height - 2..<picture.height).reversed().first(where: green) ?? picture.height - 1
        var top = bottom
        while top > 0, green(top - 1) { top -= 1 }
        return (groups.map { CGFloat($0.count) / scale }, CGFloat(bottom - top + 1) / scale, bottom >= picture.height - 2)
    }

    @Test("가장 낮은 판에서도 펼친 칸은 '한 줄 반' — 제안이 그보다 작아도 한 줄 반을 쓰고, 칩이 한 줄이면 온전히 보인다",
          arguments: [(long, nil), ([("가나다", "(1)")], CGFloat(34))] as [([(String, String)], CGFloat?)])
    func expandedKeepsOneAndHalf(chips: [(String, String)], expected: CGFloat?) throws {
        // 목록 한 줄 몫(38)을 빼면 위 칸 제안이 22 — 반 줄 하나(17)로 줄던 자리
        let share: CGFloat = 60
        let top = try Self.listTop(chips, share: share)
        #expect(abs(top - (expected ?? Self.oneAndHalf)) <= 1, "목록 자리 위 끝 \(top)")
        #expect(SearchWordChipsCap.minimumHeight(line: 28, padding: 3, spacing: 6) == Self.oneAndHalf)
        #expect(SearchWordChipsCap.minimumHeight(line: 0, padding: 3, spacing: 6) == 0, "자가 없으면 하한도 없다")
    }

    @Test("SE2 가로(폭 667)와 코드 하한 판 — 두 판 모두 칩 한 줄 반이 보이고 '돌아가기'가 온전하다",
          arguments: [se2LandscapeHeight, codeFloorHeight])
    func landscapePanelsKeepOneAndHalf(height: CGFloat) throws {
        // 판 폭 = 화면 667 − 루트 여백 3 × 2
        let size = CGSize(width: 667 - 6, height: height)
        #expect(Self.se2LandscapeHeight == 138)
        let snippet = try Self.expandedSnippetPanel(size: size)
        let lines = try Self.render(SearchWordExpandedChips(items: SnippetSearchFilterChips.items(snippet.choices), theme: Self.theme(), onAction: { _ in })
            .flow.frame(width: size.width - 8)).rows(Self.isChip).count
        #expect(lines >= 2, "한 줄 반에 안 들어가는 경우를 본다(\(lines)줄)")
        for (name, view) in [("구절", AnyView(try Self.expandedBiblePanel(size: size))), ("채움글", AnyView(snippet.view))] {
            let bands = try Self.landscapeBands(view, size: size)
            #expect(bands.chips.count == 2, "\(name): 칩 띠 \(bands.chips)")
            if let full = bands.chips.first, let half = bands.chips.last {
                #expect(abs(full - 28) <= 1, "\(name): 온전한 줄 \(full)")
                #expect(abs(half - 14) <= 1.5, "\(name): 반 줄 \(half)")
            }
            #expect(abs(bands.bar - 36) <= 1 && bands.barReachesBottom, "\(name): '돌아가기' 막대 \(bands.bar)")
        }
    }

    @Test("펼친 칩은 한 줄 폭까지 줄이지 않는다 — 처음 찾은 말을 다 보이고, 한 줄보다 길 때만 그 폭으로 줄인다")
    func expandedChipsKeepFullName() throws {
        let sample = try Self.render(Self.expanded(Self.sample).flow.frame(width: Self.se2Width))
        let first = try #require(sample.columns(Self.isSelected).first)
        #expect(CGFloat(first.count) / Self.scale > SearchWordFoldedChip.maxWidth, "접힌 칩 상한(140)보다 넓게 다 보인다")
        let long = try Self.render(Self.expanded(Self.long).flow.frame(width: Self.se2Width))
        let longFirst = try #require(long.columns(Self.isSelected).first)
        #expect(CGFloat(longFirst.count) / Self.scale <= Self.se2Width)
    }

    @Test("펼친 칸에서 고른 칩만 강조된다")
    func expandedHighlight() throws {
        let first = try Self.render(Self.expanded(Self.sample, selected: 0).flow.frame(width: Self.se2Width))
        let third = try Self.render(Self.expanded(Self.sample, selected: 2).flow.frame(width: Self.se2Width))
        #expect(first.rows(Self.isSelected).count == 1)
        #expect(third.rows(Self.isSelected).count == 1)
        #expect(third.rows(Self.isSelected) != first.rows(Self.isSelected), "둘째 줄의 '광대하시니'로 옮겨 갔다")
    }

    // MARK: 시험 — 접힌 칩의 화살표 색

    /// 칩 안에서 배경색(고른 칩 = 강조색)과 가장 다른 픽셀 — 글자나 화살표의 가장 진한 자리
    private static func inkiest(_ image: Rendered, x: Range<Int>, background: (r: Int, g: Int, b: Int)) -> (r: Int, g: Int, b: Int) {
        var best = background
        var bestDistance = -1
        for px in x {
            // 칩 가운데 높이만, 덮인 픽셀만 — 캡슐 모서리 밖은 투명(검정으로 읽힌다)이다
            for y in (image.height / 4)..<(image.height * 3 / 4) where image.pixels[(y * image.width + px) * 4 + 3] > 250 {
                let c = image.rgb(px, y)
                let distance = abs(c.r - background.r) + abs(c.g - background.g) + abs(c.b - background.b)
                if distance > bestDistance { (best, bestDistance) = (c, distance) }
            }
        }
        return best
    }

    private static func renderChip(_ label: SearchChip.Label, theme: ResolvedTheme, scheme: ColorScheme) throws -> Rendered {
        let renderer = ImageRenderer(content: SearchChip(label: label, isSelected: true, theme: theme, action: {})
            .fixedSize().environment(\.colorScheme, scheme))
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    @Test("접힌 칩 최대 폭은 화살표까지 140pt(설계 11-3절)")
    func foldedMaxWidth() {
        #expect(SearchWordFoldedChip.maxWidth == 140)
        #expect(SearchChip.foldSymbol == "chevron.down" && SearchChip.foldSymbolSize == 9 && SearchChip.foldSymbolGap == 5)
    }

    @Test("접힌 칩의 화살표는 칩 글자와 같은 색이다 — 실은 테마 넷 × 밝음·어두움, 그리고 키만 테마 색",
          arguments: ShippedThemes.ids, [false, true])
    func chevronMatchesText(themeID: String, dark: Bool) throws {
        let spec = try ShippedThemes.theme(themeID)
        for paints in [true, false] {
            let scheme: ColorScheme = dark ? .dark : .light
            let theme = ResolvedTheme(spec: spec, appearance: dark ? .dark : .light, systemColorScheme: scheme, paintsBackground: paints)
            let where_ = "\(themeID) \(dark ? "어두움" : "밝음") \(paints ? "칠함" : "키만")"
            // 같은 글의 화살표 없는 칩과 견준다 — 왼쪽부터 같은 그림이고, 늘어난 오른쪽 몫이 화살표 자리다
            let folded = try Self.renderChip(.folded(name: "포도주", count: "(181)", maxWidth: SearchWordFoldedChip.maxWidth), theme: theme, scheme: scheme)
            let plain = try Self.renderChip(.named(name: "포도주", count: "(181)", maxWidth: SearchWordFoldedChip.maxWidth), theme: theme, scheme: scheme)
            let extra = CGFloat(folded.width - plain.width) / Self.scale
            #expect(extra >= SearchChip.foldSymbolGap + 5 && extra <= SearchChip.foldSymbolGap + SearchChip.foldSymbolSize + 2, "\(where_): 화살표 몫 \(extra)")
            let background = folded.rgb(Int(4 * Self.scale), folded.height / 2)   // 칩 왼쪽 여백(글자 없음)
            let pad = Int(SearchChip.horizontalPadding * Self.scale)
            let chevron = Self.inkiest(folded, x: (plain.width - pad)..<(folded.width - pad), background: background)
            let text = Self.inkiest(folded, x: pad..<(plain.width - pad), background: background)
            let gap = abs(chevron.r - text.r) + abs(chevron.g - text.g) + abs(chevron.b - text.b)
            #expect(gap < 40, "\(where_): 화살표 \(chevron) 글자 \(text)")
            let ink = abs(chevron.r - background.r) + abs(chevron.g - background.g) + abs(chevron.b - background.b)
            #expect(ink > 120, "\(where_): 화살표가 그려졌다")
        }
    }

    // MARK: 시험 — VoiceOver

    /// macOS 호스팅 뷰는 접근성 나무를 내지 않는다 — 두 그림이 같은 묶음 수식어 하나를 끝에 거는지 소스로 지킨다
    @Test("VoiceOver — 접힌 칩도 펼친 칸도 같은 '찾을 말' 요소 하나다(칩이 하나씩 초점을 받지 않는다)")
    func voiceOverSingleElement() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/KeyboardUI/SearchWordFoldChips.swift")
        let code = try String(contentsOf: url, encoding: .utf8)
        #expect(code.components(separatedBy: ".searchWordAccessibility(items, onAction: onAction)").count - 1 == 2, "접힌 칩과 펼친 칸")
        let modifier = try #require(code.range(of: "func searchWordAccessibility("))
        let body = code[modifier.upperBound...].prefix(1_200)
        #expect(body.contains("accessibilityElement(children: .ignore)"))
        #expect(body.contains("accessibilityLabel(BibleSearchText.wordChoiceLabel)"))
        #expect(body.contains("accessibilityAction { onAction(.toggle) }"), "두 번 탭 = 펼치기·접기")
        #expect(body.contains("onAction(.adjust(next))"), "위아래 쓸기 = 이웃 낱말, 펼치지 않는다")
    }
}
#endif
