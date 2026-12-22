#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 구절 찾기 판 위 줄 — 낱말 칩(PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md` 4·5·7절).
///
/// macOS `ImageRenderer`는 `ScrollView` 안을 그리지 않는다 — 줄 내용(`BibleSearchChipRow`)만 따로 그려 본다.
/// 팔레트: 배경 검정 · 고르지 않은 칩 초록 · 고른 칩 파랑 · 글자 노랑(구분선은 노랑 0.2라 어두운 노랑).
@MainActor
@Suite("구절 찾기 판 — 낱말 칩")
struct BibleSearchChipRowTests {

    private static let spec = ThemeSpec(
        id: "bible-chip-probe", displayName: "bible-chip-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#FFFF00", accent: "#0000FF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#C00000", functionKey: "#00C000", keyText: "#FFFF00", accent: "#0000FF"))
    private static let scale: CGFloat = 2

    private func theme() -> ResolvedTheme {
        ResolvedTheme(spec: Self.spec, appearance: .light, systemColorScheme: .light)
    }

    // MARK: 재료

    private static func verses(_ count: Int, book: Int) -> [BibleVerseMatch] {
        (0..<count).map { BibleVerseMatch(book: book + $0 % 3, chapter: 1 + $0 / 30, verse: 1 + $0 % 30) }
    }

    /// '포도주 사람 예수' — 처음 찾은 말 '사람 예수' 5개, 낱말 셋
    private static func wineChoices(firstWord: String = "사람 예수", tail: String = "포도주 사람 예수") throws -> BibleSearchWordChoices {
        let answers: [String: [BibleVerseMatch]] = ["포도주": verses(181, book: 2), "사람": verses(1_000, book: 5), "예수": verses(1_000, book: 40)]
        let first = BibleSearchResult(matchedQuery: firstWord, typedText: firstWord, matches: verses(5, book: 16))
        return try #require(BibleSearchWordChoices.make(tail: tail, isTruncated: false, first: first) { word in
            answers[word].map { BibleSearchResult(matchedQuery: word, typedText: word, matches: $0) }
        })
    }

    private static let filters = BibleBookFilter.filters(for: verses(5, book: 16))

    // MARK: 그리기

    private struct Rendered: Equatable {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        func rgb(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let offset = (y * width + x) * 4
            return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
        }

        /// 조건에 맞는 픽셀이 있는 세로줄들을 이어진 덩어리로 묶는다
        func columns(_ matches: ((r: Int, g: Int, b: Int)) -> Bool) -> [ClosedRange<Int>] {
            var groups: [ClosedRange<Int>] = []
            for x in 0..<width where (0..<height).contains(where: { matches(rgb(x, $0)) }) {
                if let last = groups.last, last.upperBound == x - 1 {
                    groups[groups.count - 1] = last.lowerBound...x
                } else {
                    groups.append(x...x)
                }
            }
            return groups
        }
    }

    private func render(_ view: some View) throws -> Rendered {
        let renderer = ImageRenderer(content: view.fixedSize().background(Color.black))
        renderer.scale = Self.scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    private func row(_ chips: BibleSearchWordChoices?, filters: [BibleBookFilter] = filters, book: Int? = nil) -> BibleSearchChipRow {
        BibleSearchChipRow(wordChips: chips, filters: filters, selectedBook: book, theme: theme(), onSelectWord: { _ in }, onSelectBook: { _ in })
    }

    private static func isSelected(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.b > 150 && c.r < 60 && c.g < 60 }
    private static func isSeparator(_ c: (r: Int, g: Int, b: Int)) -> Bool { (30...80).contains(c.r) && (30...80).contains(c.g) && c.b < 20 }
    private static func isChip(_ c: (r: Int, g: Int, b: Int)) -> Bool { isSelected(c) || (c.g > 150 && c.r < 60 && c.b < 60) }

    /// 낱말 칩 전의 책 줄을 그대로 옮긴 것 — `BibleSearchPanelView.bookFilterBar`의 `HStack`(커밋 17eeaab)
    private struct LegacyBookRow: View {
        let filters: [BibleBookFilter]
        let selectedBook: Int?
        let theme: ResolvedTheme

        var body: some View {
            HStack(spacing: 6) {
                ForEach(filters) { filter in
                    let selected = selectedBook == filter.book
                    Button {} label: {
                        Text(BibleSearchPanelView.chipLabel(filter))
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(selected ? theme.keyboardBackground : theme.keyText)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(selected ? theme.accent : theme.functionKey, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 시험

    @Test("낱말 칩이 없으면 낱말 칩 전의 책 줄과 같은 그림이다", arguments: [nil, 17] as [Int?])
    func noChipsSamePicture(book: Int?) throws {
        let filters = BibleBookFilter.filters(for: Self.verses(300, book: 16))
        let new = try render(row(nil, filters: filters, book: book))
        let old = try render(LegacyBookRow(filters: filters, selectedBook: book, theme: theme()))
        #expect(new.width == old.width && new.height == old.height)
        #expect(new == old)
        #expect(new.columns(Self.isSeparator).isEmpty, "구분선이 없다")
    }

    @Test("낱말 칩이 구분선 앞, 책 칩이 뒤 — 처음 칩과 '전체'가 골라져 있다")
    func order() throws {
        let image = try render(row(try Self.wineChoices()))
        let separator = try #require(image.columns(Self.isSeparator).first)
        let selected = image.columns(Self.isSelected)
        #expect(selected.count == 2)
        #expect(selected[0].upperBound < separator.lowerBound, "처음 칩이 구분선 앞")
        #expect(selected[1].lowerBound > separator.upperBound, "'전체'가 구분선 뒤")
        let chips = image.columns(Self.isChip)
        #expect(chips.filter { $0.upperBound < separator.lowerBound }.count == 4, "낱말 칩 넷")
        #expect(CGFloat(image.height) / Self.scale <= 34, "줄 높이 34 안")
    }

    @Test("낱말을 고르면 강조가 그 칩으로 옮겨 간다")
    func selectingMovesHighlight() throws {
        let choices = try Self.wineChoices()
        let first = try render(row(choices)).columns(Self.isSelected)
        let second = try render(row(try #require(choices.selecting(1)))).columns(Self.isSelected)
        #expect(second[0].lowerBound > first[0].upperBound)
    }

    @Test("처음 찾은 말이 길면 칩은 160pt에서 이름 끝을 줄이고 수는 남긴다")
    func longFirstWordKeepsCount() throws {
        let long = String(repeating: "가나다라 ", count: 9) + "예수"
        func firstChip(_ count: Int) throws -> (Rendered, ClosedRange<Int>) {
            let first = BibleSearchResult(matchedQuery: long, typedText: long, matches: Self.verses(count, book: 16))
            let answers = ["가나다라": Self.verses(7, book: 1)]
            let choices = try #require(BibleSearchWordChoices.make(tail: long, isTruncated: false, first: first) { word in
                answers[word].map { BibleSearchResult(matchedQuery: word, typedText: word, matches: $0) }
            })
            let image = try render(row(choices))
            return (image, try #require(image.columns(Self.isSelected).first))
        }
        let (five, fiveBox) = try firstChip(5)
        let (many, manyBox) = try firstChip(1_000)
        #expect(CGFloat(fiveBox.count) / Self.scale <= BibleSearchChipRow.wordChipMaxWidth + 0.5)
        #expect(CGFloat(manyBox.count) / Self.scale <= BibleSearchChipRow.wordChipMaxWidth + 0.5)
        #expect(CGFloat(fiveBox.count) / Self.scale >= BibleSearchChipRow.wordChipMaxWidth - 4, "넘쳐서 상한까지 찼다")
        // 수가 남았으면 칩 오른쪽 끝(수 자리)의 그림이 '(5)'와 ' 999+'로 다르다 — 수가 잘렸다면 둘 다 '…'로 같다
        func tail(_ image: Rendered, _ box: ClosedRange<Int>) -> [Int] {
            let start = box.upperBound - Int(24 * Self.scale)
            return (start..<box.upperBound - Int(10 * Self.scale)).flatMap { x in (0..<image.height).map { image.rgb(x, $0).b } }
        }
        #expect(tail(five, fiveBox) != tail(many, manyBox))
        // 짧은 낱말 칩은 줄지 않는다
        let wine = try render(row(try Self.wineChoices()))
        let chips = wine.columns(Self.isChip)
        #expect(CGFloat(chips[1].count) / Self.scale < 120, "'포도주(181)'")
    }

    @Test("칩 글자 — 정확한 수는 괄호, 상한이면 괄호를 벗긴다(책 칩과 같은 규칙)")
    func chipText() throws {
        let chips = try Self.wineChoices().chips
        #expect(chips.map { BibleSearchChipRow.wordChipParts($0).name + BibleSearchChipRow.wordChipParts($0).count }
                == ["사람 예수(5)", "포도주(181)", "사람 999+", "예수 999+"])
    }

    @Test("VoiceOver 값 — 줄이 읽는 수 표기(`BibleCountText`)로 '찾을 말' 값을 만든다")
    func spokenValue() throws {
        let choices = try Self.wineChoices()
        let spoken: (BibleSearchWordChoices) -> String = { $0.spokenValue { BibleCountText.spokenCount($0) } }
        #expect(BibleSearchText.wordChoiceLabel == "찾을 말")
        #expect(spoken(choices) == "사람 예수, 5건, 4개 중 1번째")
        #expect(spoken(try #require(choices.selecting(1))) == "포도주, 181건, 4개 중 2번째, 친 글은 그대로 둬요")
        #expect(spoken(try #require(choices.selecting(2))) == "사람, 999건 이상, 4개 중 3번째, 친 글은 그대로 둬요")
        #expect(spoken(try #require(choices.selecting(3))) == "예수, 999건 이상, 4개 중 4번째")
    }

    @Test("목록 id — 낱말이나 책을 바꾸면 바뀐다, 낱말 칩이 없으면 책만 본다")
    func listIdentity() {
        #expect(BibleSearchPanelView.listID(word: nil, book: nil) == "-1")
        #expect(BibleSearchPanelView.listID(word: nil, book: 17) == "17")
        let ids = [BibleSearchPanelView.listID(word: 0, book: nil), BibleSearchPanelView.listID(word: 1, book: nil),
                   BibleSearchPanelView.listID(word: 0, book: 17), BibleSearchPanelView.listID(word: 1, book: 17)]
        #expect(Set(ids).count == 4)
    }

    // MARK: 낱말 바꾸기 — 화면 밖 투명한 창에 판을 올려 눌러 본다

    /// 판을 쥔 대역 — 조립 지점처럼 낱말을 고르면 칩 값과 줄을 바꿔 끼운다
    private struct Harness: View {
        @State var chips: BibleSearchWordChoices?
        @State var rows: [BibleSearchRow]
        let rowsFor: (BibleSearchWordChip) -> [BibleSearchRow]
        let theme: ResolvedTheme

        var body: some View {
            BibleSearchPanelView(
                query: chips?.selected.word ?? "", rows: rows, wordChips: chips, theme: theme, onRowTap: { _ in },
                onSelectWord: { index in
                    guard let next = chips?.selecting(index) else { return }
                    chips = next
                    rows = rowsFor(next.selected)
                },
                onClose: {})
            .frame(width: 640, height: 216)
        }
    }

    private static func rows(_ chip: BibleSearchWordChip) -> [BibleSearchRow] {
        chip.matches.map { BibleSearchRow(match: $0, text: "\(chip.word) 본문") }
    }

    /// 판 위 줄(위 40pt)의 칩 덩어리 — 픽셀 x 구간과 고른 칩인지
    private static func topChips(_ host: NSView) throws -> [(x: ClosedRange<Int>, selected: Bool)] {
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        var chips: [(x: ClosedRange<Int>, selected: Bool)] = []
        for x in 0..<rep.pixelsWide {
            var kind: Bool?
            for y in 0..<Int(40 * scale) {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                if c.blueComponent > 0.8, c.redComponent < 0.2, c.greenComponent < 0.2 { kind = true; break }
                if c.greenComponent > 0.8, c.redComponent < 0.2, c.blueComponent < 0.2 { kind = false }
            }
            guard let kind else { continue }
            if let last = chips.last, last.x.upperBound == x - 1, last.selected == kind {
                chips[chips.count - 1].x = last.x.lowerBound...x
            } else {
                chips.append((x...x, kind))
            }
        }
        return chips
    }

    @Test("낱말을 고르면 책 고르기는 '전체'로 돌아간다 — 고른 책이 다음 낱말에 남지 않는다")
    func selectingWordResetsBook() throws {
        // 넓은 판에 짧은 칩 — 줄이 스크롤되지 않아 칩 자리가 그대로다(고른 칩을 가운데로 미는 스크롤은 여기서 보지 않는다)
        let first = BibleSearchResult(matchedQuery: "사람 예수", typedText: "사람 예수", matches: Self.verses(5, book: 16).map {
            BibleVerseMatch(book: 16, chapter: $0.chapter, verse: $0.verse) } + [BibleVerseMatch(book: 1, chapter: 1, verse: 1)])
        // '사람'에도 고른 책(느헤미야, 16)의 절이 있다 — 그래야 책이 저절로 '전체'로 물러나지 않고 되돌리기만 '전체'로 만든다
        let answers = ["사람": Self.verses(7, book: 5) + [BibleVerseMatch(book: 16, chapter: 9, verse: 9)], "예수": Self.verses(3, book: 40)]
        let choices = try #require(BibleSearchWordChoices.make(tail: "사람 예수", isTruncated: false, first: first) { word in
            answers[word].map { BibleSearchResult(matchedQuery: word, typedText: word, matches: $0) }
        })
        #expect(choices.chips.count == 3)
        let host = NSHostingView(rootView: Harness(chips: choices, rows: Self.rows(choices.selected), rowsFor: Self.rows, theme: theme()))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 216)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.layoutSubtreeIfNeeded()
        }
        func click(_ chip: ClosedRange<Int>) throws {
            let point = host.convert(CGPoint(x: CGFloat(chip.lowerBound + chip.upperBound) / 2 / Self.scale, y: 21), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
                settle()
            }
        }
        settle()

        // 처음: 처음 찾은 말과 '전체'가 골라져 있다 — 칩 셋 뒤 넷째가 '전체', 다섯째가 다음 책
        let start = try Self.topChips(host)
        // [사람 예수(6)] [사람(7)] [예수(3)] | [전체(6)] [느헤미야(5)] [창세기(1)]
        #expect(start.map(\.selected) == [true, false, false, true, false, false], "\(start.map(\.x))")
        try click(start[4].x)
        let picked = try Self.topChips(host)
        #expect(picked.map(\.selected) == [true, false, false, false, true, false], "책을 골랐다")

        try click(start[1].x)   // 앞쪽 낱말 '사람' — 책 칩은 그 낱말의 결과로 다시 만든다
        let after = try Self.topChips(host)
        #expect(after.map(\.selected).prefix(4) == [false, true, false, true], "낱말이 바뀌고 책은 '전체'")
    }
}
#endif
