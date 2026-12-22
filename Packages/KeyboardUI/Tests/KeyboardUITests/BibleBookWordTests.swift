#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 구절 판의 고른 책과 낱말 칩(접기 고치기, 2026-12-22) — 낱말이 **실제로 바뀔 때만** 고른 책을 지운다.
/// 화면 밖 창에서 눌러 보는 두 시험은 검증자가 쓴 것을 옮겼다(`verify-word-chip-fold-tests/BibleBookWordTests.swift`).
/// 누르는 방식은 `BibleSearchChipRowTests.foldAndChoose`와 같다.
@MainActor
@Suite("구절 판 — 고른 책과 낱말")
struct BibleBookWordTests {

    private static let spec = ThemeSpec(
        id: "bible-book-word-probe", displayName: "bible-book-word-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#FFFF00", accent: "#0000FF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#C00000", functionKey: "#00C000", keyText: "#FFFF00", accent: "#0000FF"))

    private static func verses(_ count: Int, book: Int) -> [BibleVerseMatch] {
        (0..<count).map { BibleVerseMatch(book: book + $0 % 3, chapter: 1 + $0 / 30, verse: 1 + $0 % 30) }
    }

    private static func rows(_ chip: BibleSearchWordChip) -> [BibleSearchRow] {
        chip.matches.map { BibleSearchRow(match: $0, text: "\(chip.word) 본문") }
    }

    private static func choices() throws -> BibleSearchWordChoices {
        let first = BibleSearchResult(matchedQuery: "사람 예수", typedText: "사람 예수", matches: verses(5, book: 16).map {
            BibleVerseMatch(book: 16, chapter: $0.chapter, verse: $0.verse) } + [BibleVerseMatch(book: 1, chapter: 1, verse: 1)])
        let answers = ["사람": verses(7, book: 5) + [BibleVerseMatch(book: 16, chapter: 9, verse: 9)], "예수": verses(3, book: 40)]
        return try #require(BibleSearchWordChoices.make(tail: "사람 예수", isTruncated: false, first: first) { word in
            answers[word].map { BibleSearchResult(matchedQuery: word, typedText: word, matches: $0) }
        })
    }

    /// 조립 지점 흉내 — 칩은 밖에서 늦게 끼울 수 있다
    @MainActor
    final class Model: ObservableObject {
        @Published var chips: BibleSearchWordChoices?
        @Published var rows: [BibleSearchRow]
        init(chips: BibleSearchWordChoices?, rows: [BibleSearchRow]) {
            self.chips = chips
            self.rows = rows
        }
    }

    private struct Harness: View {
        @ObservedObject var model: Model
        let theme: ResolvedTheme
        var body: some View {
            BibleSearchPanelView(
                query: model.chips?.selected.word ?? "", rows: model.rows, wordChips: model.chips, theme: theme, onRowTap: { _ in },
                onWordAction: { action in
                    let now = ProcessInfo.processInfo.systemUptime
                    guard let current = model.chips, SearchWordFold.accepts(action.input, fold: current.fold, at: now),
                          let next = current.applying(action, at: now) else { return }
                    model.chips = next
                    if next.selectedIndex != current.selectedIndex { model.rows = BibleBookWordTests.rows(next.selected) }
                },
                onClose: {})
            .frame(width: 640, height: 216)
            .transaction { $0.disablesAnimations = true }
        }
    }

    @MainActor
    private struct Screen {
        let host: NSHostingView<Harness>
        let window: NSWindow
        func settle(_ seconds: TimeInterval) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.layoutSubtreeIfNeeded()
        }
        /// 누르고 뗀다 — 다음 확인 전 0.55초(움직임 0.2초와 거르는 0.4초가 지나게)
        func click(_ chip: ClosedRange<Int>, wait: TimeInterval = 0.55) throws {
            let point = host.convert(CGPoint(x: CGFloat(chip.lowerBound + chip.upperBound) / 2 / pictureScale(), y: 21), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
                settle(0.01)
            }
            settle(wait)
        }
        /// 창 그림의 실제 배율(픽셀 / pt) — 붙은 화면을 따른다(배율 1 화면만 있으면 1, 레티나면 2). 고정값 2로 나누면
        /// 배율 1 화면에서 클릭이 칩의 절반 자리에 떨어졌다(2026-12-22, `docs/v1.6.0/release/verify-key-after-panel-tap.md`)
        func pictureScale() -> CGFloat {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds), host.bounds.width > 0 else { return 1 }
            return CGFloat(rep.pixelsWide) / host.bounds.width
        }
        func topChips() throws -> [(x: ClosedRange<Int>, selected: Bool)] {
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / host.bounds.width
            var chips: [(x: ClosedRange<Int>, selected: Bool)] = []
            for x in 0..<rep.pixelsWide {
                var kind: Bool?
                for y in 0..<min(rep.pixelsHigh, Int(40 * scale)) {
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
    }

    private func open(_ model: Model) -> Screen {
        let theme = ResolvedTheme(spec: Self.spec, appearance: .light, systemColorScheme: .light)
        let host = NSHostingView(rootView: Harness(model: model, theme: theme))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 216)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        let screen = Screen(host: host, window: window)
        screen.settle(0.1)
        return screen
    }

    @Test("처음 낱말에서 책을 고르고 다른 낱말로 갔다가 처음 낱말로 돌아오면 책은 '전체'다 — 예전에 고른 책이 되살아나지 않는다")
    func bookDoesNotReviveOnReturn() throws {
        let choices = try Self.choices()
        let model = Model(chips: choices, rows: Self.rows(choices.selected))
        let screen = open(model)
        defer { screen.window.close() }

        let start = try screen.topChips()
        #expect(start.map(\.selected) == [true, true, false, false], "\(start.map(\.x))")
        try screen.click(start[2].x)   // 책을 고른다(처음 낱말)
        #expect(try screen.topChips().map(\.selected) == [true, false, true, false])

        try screen.click(start[0].x)   // 펼침
        try screen.click(try screen.topChips()[1].x)   // '사람'
        #expect(model.chips?.selectedIndex == 1)
        #expect(try screen.topChips().map(\.selected).prefix(2) == [true, true], "낱말이 바뀌어 책은 '전체'")

        try screen.click(try screen.topChips()[0].x)   // 다시 펼침
        try screen.click(try screen.topChips()[0].x)   // 처음 칩 '사람 예수'로 돌아온다
        #expect(model.chips?.selectedIndex == 0)
        let back = try screen.topChips().map(\.selected)
        #expect(back.prefix(2) == [true, true], "처음 낱말로 돌아와도 책은 '전체'여야 한다 — \(back)")
    }


    /// 조립 지점의 VoiceOver 쓸기(`.adjust`) — 거르지 않고 그대로 적용한다
    private static func swipe(_ model: Model, to index: Int, screen: Screen) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let current = model.chips, SearchWordFold.accepts(.adjust, fold: current.fold, at: now),
              let next = current.applying(.adjust(index), at: now) else { return }
        model.chips = next
        if next.selectedIndex != current.selectedIndex { model.rows = Self.rows(next.selected) }
        screen.settle(0.2)
    }

    @Test("VoiceOver 위아래 쓸기로 다른 낱말에 갔다 돌아와도 책은 '전체'다 — 쓸기도 낱말이 실제로 바뀐 것이다")
    func bookClearsOnVoiceOverRoundTrip() throws {
        let choices = try Self.choices()
        let model = Model(chips: choices, rows: Self.rows(choices.selected))
        let screen = open(model)
        defer { screen.window.close() }

        let start = try screen.topChips()
        try screen.click(start[2].x)   // 책을 고른다(처음 낱말)
        #expect(try screen.topChips().map(\.selected) == [true, false, true, false])

        Self.swipe(model, to: 1, screen: screen)   // '사람' — 접힌 채
        #expect(model.chips?.selectedIndex == 1 && model.chips?.fold.isExpanded == false)
        #expect(try screen.topChips().map(\.selected).prefix(2) == [true, true], "낱말이 바뀌어 책은 '전체'")
        Self.swipe(model, to: 0, screen: screen)   // 처음 낱말로 돌아온다
        let back = try screen.topChips().map(\.selected)
        #expect(back.prefix(2) == [true, true], "되살아나지 않는다 — \(back)")
    }

    @Test("0.4초에 걸러진 누름은 책을 지우지 않는다 — 펼친 직후 다른 낱말을 눌러도 버려지고, 접으면 고른 책이 그대로다")
    func filteredPressKeepsBook() throws {
        let choices = try Self.choices()
        let model = Model(chips: choices, rows: Self.rows(choices.selected))
        let screen = open(model)
        defer { screen.window.close() }

        let start = try screen.topChips()
        try screen.click(start[2].x)   // 책을 고른다
        let booked = try screen.topChips().map(\.selected)
        #expect(booked == [true, false, true, false])

        try screen.click(start[0].x, wait: 0.05)   // 펼친다
        let opened = try screen.topChips()
        try screen.click(opened[1].x)   // 0.4초 안에 '사람' — 버린다
        #expect(model.chips?.selectedIndex == 0 && model.chips?.fold.isExpanded == true, "버려졌다")
        try screen.click(opened[0].x)   // 고른 칩을 다시 눌러 접기만
        #expect(model.chips?.fold.isExpanded == false)
        #expect(try screen.topChips().map(\.selected) == booked, "고른 책이 그대로")
    }

    // MARK: 판정 — `BibleBookPick`

    @Test("고른 책 판정 — 번호가 있다가 다른 번호로 가면 지우고, 칩이 끼거나 빠지는 것·같은 번호는 지우지 않는다")
    func pickFollowsWord() {
        let pick = BibleBookPick(book: 16, word: 0)
        #expect(pick.following(from: 0, to: 1) == BibleBookPick(book: nil, word: 1), "낱말이 바뀜")
        #expect(pick.following(from: 0, to: 0) == pick, "같은 낱말(걸러진 누름·접기만)")
        #expect(pick.following(from: 0, to: nil) == BibleBookPick(book: 16, word: nil), "칩이 빠짐 — 바뀐 것이 아니다")
        let early = BibleBookPick(book: 16, word: nil)
        #expect(early.following(from: nil, to: 0) == BibleBookPick(book: 16, word: 0), "칩이 늦게 끼어듦 — 바뀐 것이 아니다")
        // 0 → 1 → 0으로 돌아와도 되살아나지 않는다
        #expect(pick.following(from: 0, to: 1).following(from: 1, to: 0).book == nil)
    }

    @Test("고른 책 보이기 — 번호가 바뀐 그 그림(지우기 전)에는 옛 책으로 거르지 않는다, 칩이 끼기 전에 고른 책은 그대로 보인다")
    func pickShownOnlyForItsWord() {
        let pick = BibleBookPick(book: 16, word: 0)
        #expect(pick.shown(word: 0) == 16)
        #expect(pick.shown(word: 1) == nil, "새 목록이 옛 책으로 한 순간 걸러지지 않는다")
        #expect(BibleBookPick(book: 16, word: nil).shown(word: 0) == 16, "늦게 온 칩 — '전체'로 깜빡이지 않는다")
        #expect(BibleBookPick().shown(word: 0) == nil)
    }

    @Test("책을 고른 뒤 낱말 칩이 늦게 끼어도 고른 책은 그대로다(채움글 판 '종류'와 같게, 접기 전과 같게)")
    func bookSurvivesLateChips() throws {
        let choices = try Self.choices()
        let model = Model(chips: nil, rows: Self.rows(choices.selected))
        let screen = open(model)
        defer { screen.window.close() }

        let start = try screen.topChips()
        #expect(start.map(\.selected) == [true, false, false], "칩 오기 전: 전체 느헤미야 창세기 \(start.map(\.x))")
        try screen.click(start[1].x)
        #expect(try screen.topChips().map(\.selected) == [false, true, false])

        model.chips = choices   // 세기가 끝나 칩이 끼어든다
        screen.settle(0.2)
        let after = try screen.topChips().map(\.selected)
        #expect(after == [true, false, true, false], "접힌 칩 | 전체 느헤미야(고름) 창세기 — \(after)")
    }
}
#endif
