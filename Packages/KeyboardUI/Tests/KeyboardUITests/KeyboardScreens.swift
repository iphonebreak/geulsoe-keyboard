#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 키보드가 보일 수 있는 화면들 — 배경 위에 글자를 직접 얹는 자리(툴바·판·안내 글)를 빠짐없이 그려 보려고 모았다.
///
/// 새 툴바 내용이나 새 판을 만들면 **여기에도 한 줄 더한다.** 그래야 '배경을 안 칠할 때 키 글자색을 쓰는 자리가 남았나'
/// 시험(`KeysOnlyThemeTests`)이 그 화면까지 본다.
enum KeyboardScreen: String, CaseIterable, Sendable {
    case tools, twoPagesFirst, twoPagesSecond, noTools, toolBadges
    case words, english, emojiChips, emojiChipsWithBadge, snippetChip, pasteChip
    case cheonjiin, numberPad
    case emojiPanel, emojiRecentEmpty, emojiAlternatives
    case clipboard, clipboardEmpty, clipboardNoAccess
    case bibleResults, bibleEmpty, bibleNoWord, bibleWordsFolded, bibleWordsExpanded
    case searchResults, searchNotFound, searchOff, snippetCandidates, searchWordsFolded, searchWordsExpanded

    private static let first: [ToolbarTool] = [.cursorLeft, .cursorRight, .clipboard, .emoji]
    private static let userEntries = [
        SnippetEntry(trigger: "사랑글", title: "첫째 글", body: "본문 하나\n둘째 줄"),
        SnippetEntry(triggers: [], title: "둘째 글", body: "나 같은 사랑 이야기"),
    ]

    @MainActor
    func state(theme: ThemeSpec, mode: Appearance = .system, height: CGFloat = 194) throws -> KeyboardViewState {
        let layout = LayoutDefinition.layout(
            for: self == .numberPad ? .numberPad(.decimal) : .hangul, hangulLayout: self == .cheonjiin ? .cheonjiin : .dubeolsik,
            numberRow: false, inputModeSwitchKey: self == .numberPad, longPressSymbols: true)
        let tools: [[ToolbarTool]] = switch self {
        case .noTools: []
        case .twoPagesFirst, .twoPagesSecond: [Self.first, [.oneHanded]]
        case .toolBadges: [[.cursorLeft, .bibleSearch, .emoji, .snippetSearch, .dismiss]]
        default: [Self.first]
        }
        // 도구가 없는 페이지는 뺀다 — 조립 지점이 넘기는 값과 같다
        let pages = ToolbarSlots.packed(tools).pages.filter { $0.contains { $0 != nil } }
        let state = KeyboardViewState(layout: layout, themeSpec: theme, appearance: mode, keyboardHeight: height, showsKeyPreview: false,
                                      needsInputModeSwitchKey: self == .numberPad, toolPages: pages)
        switch self {
        case .tools, .twoPagesFirst, .noTools, .cheonjiin, .numberPad: break
        case .twoPagesSecond: state.toolPage = 1
        case .toolBadges: (state.bibleMatchCount, state.emojiBadgeCount, state.snippetSearchCount) = (137, 20, 357)
        case .words: state.wordSuggestions = ["안녕", "안녕하세요", "안녕히"].map { .word($0) }
        case .english: state.wordSuggestions = ["hello", "help", "held"].map { .english($0, typedRun: "hel") }
        case .emojiChips, .emojiChipsWithBadge:
            let words = self == .emojiChips ? ["자동차", "자동차가"] : ["자동차"]
            state.wordSuggestions = WordSuggestionCandidate.row(words: words, emoji: "🚗", sourceWord: "자동차", alternativeCount: 22)
            state.bibleMatchCount = self == .emojiChips ? nil : 9
        case .snippetChip:
            state.snippetSuggestion = SnippetSuggestion(trigger: "새해인사", title: "새해 인사", body: "새해 복 많이 받으세요", alternativeCount: 2)
        case .pasteChip: state.pasteSuggestion = PasteSuggestion.make(from: "복사한 글")
        case .emojiPanel:
            state.showsEmojiPanel = true
            state.recentEmojis = ["😀", "🚗"]
        case .emojiRecentEmpty: state.showsEmojiPanel = true
        case .emojiAlternatives:
            state.emojiAlternatives = EmojiAlternativesPanel(sourceWord: "자동차", emojis: ["🚗", "🚕", "🚘"], insertsWord: false)
        case .clipboard, .clipboardEmpty, .clipboardNoAccess:
            state.showsClipboardPanel = true
            state.clipboardPanelKind = self == .clipboardNoAccess ? .fullAccessRequired : .history
            state.clipboardEntries = self == .clipboard ? ["첫째 기록", "둘째 기록"] : []
        case .bibleResults:
            state.showsBibleSearchPanel = true
            state.bibleSearchQuery = "사랑"
            state.bibleSearchRows = [
                BibleSearchRow(match: BibleVerseMatch(book: 43, chapter: 3, verse: 16), text: "하나님이 세상을 이처럼 사랑하사"),
                BibleSearchRow(match: BibleVerseMatch(book: 46, chapter: 13, verse: 4), text: "사랑은 오래 참고"),
            ]
        case .bibleWordsFolded, .bibleWordsExpanded:
            // 낱말 칩 접기(2026-12-22) — 접힌 칩의 화살표, 펼친 칸의 칩들
            let match = BibleVerseMatch(book: 43, chapter: 3, verse: 16)
            let first = BibleSearchResult(matchedQuery: "세상 사랑", typedText: "세상 사랑", matches: [match])
            let choices = try #require(BibleSearchWordChoices.make(tail: "세상 사랑", isTruncated: false, first: first) {
                BibleSearchResult(matchedQuery: $0, typedText: $0, matches: [match])
            })
            state.showsBibleSearchPanel = true
            state.bibleSearchQuery = "세상 사랑"
            state.bibleSearchRows = [BibleSearchRow(match: match, text: "하나님이 세상을 이처럼 사랑하사")]
            state.bibleSearchWordChips = self == .bibleWordsFolded ? choices : try #require(choices.applying(.toggle, at: 0))
        case .bibleEmpty: (state.showsBibleSearchPanel, state.bibleSearchQuery) = (true, "사랑")
        case .bibleNoWord:
            state.showsBibleSearchPanel = true
            state.bibleSearchPanelContent = .noWord
        case .searchResults: state.snippetSearchPanel = try Self.searchPanel(tail: "사랑")
        case .searchNotFound: state.snippetSearchPanel = try Self.searchPanel(tail: "컴퓨터")
        case .searchOff: state.snippetSearchPanel = try Self.searchPanel(tail: "", enabled: false)
        case .searchWordsFolded, .searchWordsExpanded:
            let panel = try Self.searchPanel(tail: "같은 사랑")
            let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: Self.userEntries, packs: [:], builtInGroups: []).searchCatalog
            let first = try #require(panel.firstResult)
            let choices = try #require(SnippetSearchWordChoices.make(tail: "같은 사랑", isTruncated: false, first: first, catalog: catalog))
            let folded = panel.withWordChoices(choices)
            state.snippetSearchPanel = self == .searchWordsFolded ? folded : try #require(folded.applyingWordAction(.toggle, at: 0))
        case .snippetCandidates:
            state.showsSnippetCandidatesPanel = true
            state.snippetCandidates = Self.userEntries.map {
                SnippetCandidate(suggestion: SnippetSuggestion(trigger: "사랑글", title: $0.title, body: $0.body), origin: .user)
            }
        }
        return state
    }

    private struct NotOpened: Error {}

    private static func searchPanel(tail: String, enabled: Bool = true) throws -> SnippetSearchPanel {
        let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: userEntries, packs: [:], builtInGroups: []).searchCatalog
        let action = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: enabled, catalog: catalog, tail: tail,
            tailIsTruncated: false, hasSelectedText: false, isHeldAfterInsertion: false)
        guard case .open(let panel) = action else { throw NotOpened() }
        return panel
    }

    /// 조립 지점처럼 콜백을 모두 이은 루트 — 빠진 콜백은 그 칩·판을 안 그린다
    @MainActor
    static func root(_ state: KeyboardViewState, globe: ((Color) -> AnyView)? = nil) -> KeyboardRootView {
        KeyboardRootView(
            state: state, inputModeSwitchButton: globe, onEvent: { _ in }, onSnippetTap: { _ in }, onWordTap: { _ in }, onPasteboardCodeTap: {}, onToolTap: { _ in },
            onCursorMove: { _ in }, onEmojiTap: { _ in }, onClipboardEntryTap: { _ in }, onClipboardEntryDelete: { _ in }, onClipboardClear: {},
            onDismissSuggestions: {}, onBibleBadgeTap: {}, onBibleRowTap: { _ in }, onSnippetArm: { _ in true }, onSnippetCandidatesOpen: { _ in },
            onSnippetCandidateTap: { _ in }, onSnippetCandidatesClose: {}, onEmojiChipArm: { _ in true }, onEmojiAlternativesOpen: { _ in },
            onEmojiAlternativeTap: { _ in }, onEmojiAlternativesClose: {}, onSnippetSearchRowTap: { _ in }, onSnippetSearchSelect: { _, _ in },
            onSnippetSearchWordAction: { _ in }, onSnippetSearchClose: {}, fillsContainer: true, transparentAbove: true)
    }
}

/// 제품이 싣는 테마 그대로 — 이 패키지는 TadakData를 링크하지 않으므로(의존성 규칙) 번들 JSON을 소스 자리에서 읽는다
enum ShippedThemes {
    static let ids = ["system", "pure-light", "pure-dark", "midnight"]

    static func all() throws -> [ThemeSpec] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TadakData/Sources/TadakData/Resources/Themes.json")
        let themes = try JSONDecoder().decode([ThemeSpec].self, from: Data(contentsOf: url))
        try #require(themes.map(\.id) == ids, "테마가 늘면 시험의 목록도 늘린다")
        return themes
    }

    static func theme(_ id: String) throws -> ThemeSpec { try #require(try all().first { $0.id == id }) }
}

/// 그린 그림 — 한 픽셀에 (빨강, 초록, 파랑, 불투명도). 색은 불투명도가 곱해진 값이다
struct ScreenPicture: Equatable {
    let pixels: [UInt8]
    let width: Int
    let height: Int

    func rgba(_ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(pixels[(y * width + x) * 4 + $0]) } }

    /// 뷰를 `size`에 놓고 그린다. 스크롤 안쪽까지 그리려고 `ImageRenderer`가 아니라 호스팅 뷰를 쓴다
    @MainActor
    static func draw(_ view: some View, size: CGSize, dark: Bool = false, scale: CGFloat = 2) throws -> ScreenPicture {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        host.safeAreaRegions = []
        host.frame = NSRect(origin: .zero, size: size)
        return try draw(host, scale: scale)
    }

    @MainActor
    static func draw(_ host: NSView, scale: CGFloat = 2) throws -> ScreenPicture {
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = try #require(rep.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ScreenPicture(pixels: pixels, width: image.width, height: image.height)
    }

    /// 조건에 맞는 픽셀 수
    func count(_ matches: (Int, Int) -> Bool) -> Int {
        (0..<height).reduce(0) { total, y in total + (0..<width).count { matches($0, y) } }
    }
}
#endif
