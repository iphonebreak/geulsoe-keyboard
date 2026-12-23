import HangulEngine
import Testing
import TadakDomain
@testable import KeyboardCore

/// 질의마다 정해 둔 답을 주는 대역 — 정확 답과 띄어쓰기 무시 답을 따로 둔다.
///
/// ★ 답은 본문의 성질(긴 창이 걸리면 그 꼬리 쪽 짧은 창도 걸린다 — `BibleVerseSearching` 끝 주석)을 지켜 적는다.
/// 캐스케이드가 그 성질에 기대 가지친다(2026-12-23). 붙인 말은 똑같은 말과 같은 답을 준다.
private final class AnswerSearcher: BibleVerseSearching, @unchecked Sendable {

    private let exact: [String: [BibleVerseMatch]]
    private let loose: [String: [BibleVerseMatch]]

    init(_ exact: [String: [BibleVerseMatch]], loose: [String: [BibleVerseMatch]] = [:]) {
        self.exact = exact
        self.loose = loose
    }

    func search(_ query: String, limit: Int) -> [BibleVerseMatch] { Array((exact[query] ?? []).prefix(limit)) }
    /// 붙인 말은 똑같은 말과 같은 답 — 똑같은 말 ⊂ 붙인 말(프로토콜 끝 주석의 본문 성질)
    func searchJoiningTypedSpaces(_ query: String, limit: Int) -> [BibleVerseMatch] { search(query, limit: limit) }
    func searchIgnoringSpaces(_ query: String, limit: Int) -> [BibleVerseMatch] { Array((loose[query] ?? []).prefix(limit)) }
}

/// 주소 n개 — 책은 앞에서부터 돌려 쓴다
private func verses(_ count: Int, book: Int = 43) -> [BibleVerseMatch] {
    (0..<count).map { BibleVerseMatch(book: book, chapter: $0 / 50 + 1, verse: $0 % 50 + 1) }
}

/// '포도주 사람 예수' — 셋이 이어진 구절은 0개, '사람 예수' 5개(사장님 예시)
private let wineSearcher = AnswerSearcher([
    "사람 예수": verses(5),
    "포도주": verses(181, book: 2),
    "사람": verses(1_000, book: 3),
    "예수": verses(1_000, book: 4),
])

/// 꼬리 → 처음 결과 → 칩. 처음 결과는 도구 아이콘 수를 낸 것과 같은 캐스케이드다
private func choices(
    _ tail: String, truncated: Bool = false, searcher: AnswerSearcher = wineSearcher
) -> (first: BibleSearchResult?, choices: BibleSearchWordChoices?) {
    let cascade = BibleSearchCascade(searcher: searcher)
    guard let first = cascade.search(tail: tail) else { return (nil, nil) }
    return (first, BibleSearchWordChoices.make(tail: tail, isTruncated: truncated, first: first) { cascade.search(tail: $0) })
}

private func summary(_ choices: BibleSearchWordChoices?) -> [String] {
    (choices?.chips ?? []).map { chip in
        let kind = switch chip.kind {
        case .first: "처음"
        case .lastWord: "마지막"
        case .earlierWord: "앞쪽"
        }
        return "\(kind) \(chip.word) \(chip.count)"
    }
}

@Suite("구절 찾기 낱말 칩 — 만들기")
struct BibleSearchWordChoicesTests {

    @Test("'포도주 사람 예수' — 처음 찾은 말이 앞, 낱말은 꼬리 순서, 처음 칩이 골라져 있다")
    func wineExample() throws {
        let (first, made) = choices("포도주 사람 예수")
        #expect(first?.typedText == "사람 예수")
        #expect(summary(made) == ["처음 사람 예수 5", "앞쪽 포도주 181", "앞쪽 사람 1000", "마지막 예수 1000"])
        let value = try #require(made)
        #expect(value.selectedIndex == 0)
        #expect(value.selected.kind == .first)
    }

    @Test("낱말 하나면 칩이 없다 — 판은 지금과 같다")
    func singleWordHasNoChips() {
        #expect(choices("예수").choices == nil)
        #expect(choices("앞말 예수").choices == nil)   // '앞말' 0개 — 걸러져 남는 낱말 칩 없음
    }

    @Test("두 글자 미만·0개 낱말은 걸러지고, 모두 걸러지면 nil")
    func shortAndEmptyWordsAreDropped() {
        let searcher = AnswerSearcher(["사람": verses(3), "이": verses(900), "예수": verses(7), "가 사람": verses(2)])
        #expect(summary(choices("이 없는말 사람 예수", searcher: searcher).choices) == ["처음 예수 7", "앞쪽 사람 3"])
        // '가 사람'으로 찾았는데 '가'는 한 글자, 남는 낱말 '사람'은 마지막 낱말 = 처음 찾은 말이 아니다
        #expect(summary(choices("가 사람", searcher: searcher).choices) == ["처음 가 사람 2", "마지막 사람 3"])
        #expect(choices("이 없는말 예수", searcher: searcher).choices == nil)
    }

    @Test("같은 낱말이 두 번이면 칩 하나 — 마지막 자리면 마지막 낱말 칩")
    func duplicateKeepsLastPosition() {
        let searcher = AnswerSearcher([
            "사람 예수 사람": verses(2), "예수 사람": verses(2), "사람": verses(10), "예수": verses(20),
        ])
        #expect(summary(choices("사람 예수 사람", searcher: searcher).choices)
                == ["처음 사람 예수 사람 2", "앞쪽 예수 20", "마지막 사람 10"])
        let twice = AnswerSearcher([
            "사람 사람 예수": verses(2), "사람 예수": verses(2), "사람": verses(10), "예수": verses(20),
        ])
        #expect(summary(choices("사람 사람 예수", searcher: twice).choices)
                == ["처음 사람 사람 예수 2", "앞쪽 사람 10", "마지막 예수 20"])
    }

    @Test("처음 찾은 말이 마지막 낱말이면 마지막 낱말 칩을 따로 만들지 않는다")
    func firstEqualsLastWord() {
        let searcher = AnswerSearcher(["포도주": verses(181), "예수": verses(1_000)])
        #expect(summary(choices("포도주 사람 예수", searcher: searcher).choices) == ["처음 예수 1000", "앞쪽 포도주 181"])
    }

    @Test("48자에서 앞이 잘린 첫 낱말은 칩이 되지 않는다 — 잘리지 않았으면 된다")
    func truncatedFirstWordIsDropped() {
        let searcher = AnswerSearcher(["하는 예수": verses(1), "랑하는": verses(4), "하는": verses(9), "예수": verses(5)])
        #expect(summary(choices("랑하는 하는 예수", truncated: true, searcher: searcher).choices)
                == ["처음 하는 예수 1", "앞쪽 하는 9", "마지막 예수 5"])
        #expect(summary(choices("랑하는 하는 예수", truncated: false, searcher: searcher).choices)
                == ["처음 하는 예수 1", "앞쪽 랑하는 4", "앞쪽 하는 9", "마지막 예수 5"])
    }

    @Test("앞 줄의 낱말은 칩이 되지 않는다")
    func earlierLineWordsAreDropped() {
        let searcher = AnswerSearcher(["포도주": verses(181), "사람 예수": verses(5), "사람": verses(10), "예수": verses(20)])
        #expect(summary(choices("포도주\n사람 예수", searcher: searcher).choices)
                == ["처음 사람 예수 5", "앞쪽 사람 10", "마지막 예수 20"])
    }

    @Test("마지막 다섯 낱말만 — 처음 찾기가 보는 낱말과 같다")
    func onlyLastFiveWords() {
        let searcher = AnswerSearcher(["하나둘": verses(1), "셋넷": verses(2), "여섯": verses(6), "일곱": verses(7)])
        let made = choices("하나둘 셋넷 다섯 여섯 일곱", searcher: searcher).choices
        #expect(summary(made) == ["처음 일곱 7", "앞쪽 하나둘 1", "앞쪽 셋넷 2", "앞쪽 여섯 6"])
        let six = choices("하나둘 셋넷 다섯다 여섯 일곱일 일곱", searcher: AnswerSearcher(["하나둘": verses(1), "일곱": verses(7)]))
        #expect(summary(six.choices) == [])   // '하나둘'은 여섯째 낱말이라 세지 않는다 → 낱말 칩 0개 → nil
    }

    @Test("띄어쓰기 무시로만 걸리는 낱말 — 4글자는 수가 있고 3글자는 없다")
    func spaceInsensitiveWords() {
        let searcher = AnswerSearcher(
            ["예수": verses(20)],
            loose: ["오래참음": verses(9), "참음을": verses(4)])
        #expect(summary(choices("오래참음 참음을 예수", searcher: searcher).choices)
                == ["처음 예수 20", "앞쪽 오래참음 9"])
    }

    @Test("꼬리가 처음 찾은 말로 끝나지 않으면 만들지 않는다 — 판이 곧 닫힌다")
    func mismatchedTailMakesNothing() throws {
        let first = try #require(choices("포도주 사람 예수").first)
        let cascade = BibleSearchCascade(searcher: wineSearcher)
        #expect(BibleSearchWordChoices.make(tail: "포도주 사람 예수님", isTruncated: false, first: first) { cascade.search(tail: $0) } == nil)
    }

    @Test("고르기 — 다른 칩만, 이미 고른 칩·없는 번호는 nil")
    func selecting() throws {
        let made = try #require(choices("포도주 사람 예수").choices)
        let wine = try #require(made.selecting(1))
        #expect(wine.selected.word == "포도주")
        #expect(wine.selecting(1) == nil)
        #expect(made.selecting(0) == nil)
        #expect(made.selecting(4) == nil)
        #expect(wine.selecting(0)?.selected.kind == .first)
    }

    @Test("VoiceOver 값 — 앞쪽 낱말이면 친 글을 그대로 둔다고 덧붙인다")
    func spokenValue() throws {
        let made = try #require(choices("포도주 사람 예수").choices)
        let spoken: (Int) -> String = { $0 > 999 ? "999건 이상" : "\($0)건" }
        #expect(made.spokenValue(count: spoken) == "사람 예수, 5건, 4개 중 1번째")
        #expect(made.selecting(1)?.spokenValue(count: spoken) == "포도주, 181건, 4개 중 2번째, 친 글은 그대로 둬요")
        #expect(made.selecting(3)?.spokenValue(count: spoken) == "예수, 999건 이상, 4개 중 4번째")
    }
}

@Suite("구절 찾기 낱말 칩 — 접기")
struct BibleSearchWordFoldTests {

    @Test("새로 만든 칩은 접혀 있다 — 판을 닫았다 열면 세기가 새 값을 끼우므로 늘 접힌 채 열린다")
    func madeFolded() throws {
        let made = try #require(choices("포도주 사람 예수").choices)
        #expect(made.fold == SearchWordFold())
    }

    @Test("접힌 칩 누름 → 펼침, 다른 칩 고름 → 그 칩 + 접힘, 고른 칩 다시 → 접기만")
    func applying() throws {
        let made = try #require(choices("포도주 사람 예수").choices)
        let opened = try #require(made.applying(.toggle, at: 1))
        #expect(opened.fold.isExpanded)
        #expect(opened.selectedIndex == 0)
        let wine = try #require(opened.applying(.choose(1), at: 2))
        #expect(wine.selected.word == "포도주")
        #expect(wine.fold.isExpanded == false)
        #expect(wine.fold.changedAt == 2)
        let reopened = try #require(wine.applying(.toggle, at: 3))
        let same = try #require(reopened.applying(.choose(1), at: 4))
        #expect(same.selectedIndex == 1)
        #expect(same.selected.matches == wine.selected.matches)
        #expect(same.fold.isExpanded == false)
        #expect(made.applying(.choose(9), at: 5) == nil)
    }

    @Test("VoiceOver 쓸기는 펼친 채로 낱말만 바꾼다")
    func adjustKeepsFold() throws {
        let made = try #require(choices("포도주 사람 예수").choices)
        let opened = try #require(made.applying(.toggle, at: 1))
        let moved = try #require(opened.applying(.adjust(2), at: 7))
        #expect(moved.fold == opened.fold)
        #expect(moved.selectedIndex == 2)
    }
}

@Suite("구절 찾기 낱말 칩 — 넣는 길")
struct BibleSearchRowTapTests {

    private static let row = BibleSearchRow(match: BibleVerseMatch(book: 43, chapter: 2, verse: 10), text: "좋은 포도주를 지금까지 두었도다")
    private static let rows = [row, BibleSearchRow(match: BibleVerseMatch(book: 43, chapter: 2, verse: 3), text: "포도주가 떨어진지라")]

    private func tap(
        selected: Int, prefix: Bool = true, open: Bool = true, rows: [BibleSearchRow] = rows, tail: String = "포도주 사람 예수",
        selection: Bool = false, held: Bool = false
    ) throws -> SnippetSearchInsertion {
        let (first, made) = choices("포도주 사람 예수")
        let picked = selected == 0 ? made : try #require(made?.selecting(selected))
        return BibleSearchRowTap.insertion(
            row: Self.row, isPanelOpen: open, rows: rows, first: first, choices: picked, prefixEnabled: prefix, tail: tail,
            hasSelectedText: selection, isHeldAfterInsertion: held)
    }

    private func replaced(_ insertion: SnippetSearchInsertion) -> (trigger: String, text: String)? {
        guard case .replace(let suggestion) = insertion else { return nil }
        return (suggestion.trigger, suggestion.insertedText)
    }

    @Test("처음 찾은 말 — 그 말을 지우고 머리말과 본문을 넣는다(지금 길)")
    func firstReplacesTypedText() throws {
        let result = try #require(replaced(try tap(selected: 0)))
        #expect(result.trigger == "사람 예수")
        #expect(result.text == "[요 2:10] 좋은 포도주를 지금까지 두었도다")
    }

    @Test("마지막 낱말 — 그 낱말만 지운다")
    func lastWordReplacesWord() throws {
        let result = try #require(replaced(try tap(selected: 3)))
        #expect(result.trigger == "예수")
        #expect(result.text == "[요 2:10] 좋은 포도주를 지금까지 두었도다")
    }

    @Test("앞쪽 낱말 — 지우지 않고 띄어쓰기 하나를 더해 넣는다, 머리말을 끄면 본문만")
    func earlierWordInsertsWithSpace() throws {
        #expect(try tap(selected: 1) == .insert(" [요 2:10] 좋은 포도주를 지금까지 두었도다"))
        #expect(try tap(selected: 2) == .insert(" [요 2:10] 좋은 포도주를 지금까지 두었도다"))
        #expect(try tap(selected: 1, prefix: false) == .insert(" 좋은 포도주를 지금까지 두었도다"))
    }

    @Test("앞쪽 낱말 — 꼬리가 띄어쓰기·줄바꿈으로 끝나거나 비었으면 앞 띄어쓰기 없음")
    func earlierWordWithoutSpace() throws {
        #expect(try tap(selected: 1, tail: "포도주 사람 예수 ") == .insert("[요 2:10] 좋은 포도주를 지금까지 두었도다"))
        #expect(try tap(selected: 1, tail: "포도주 사람 예수\n") == .insert("[요 2:10] 좋은 포도주를 지금까지 두었도다"))
        #expect(try tap(selected: 1, tail: "") == .insert("[요 2:10] 좋은 포도주를 지금까지 두었도다"))
    }

    @Test("판이 닫혔거나 목록에 없는 줄이면 넣지 않는다 — 빨리 두 번 누름, 세 종류 모두")
    func closedPanelOrMissingRow() throws {
        for selected in [0, 1, 3] {
            #expect(try tap(selected: selected, open: false) == .none)
            #expect(try tap(selected: selected, rows: [Self.rows[1]]) == .none)
        }
    }

    @Test("선택 영역·방금 넣은 뒤 보류면 앞쪽 낱말은 넣지 않는다 — 지우는 길은 넣는 쪽이 거른다")
    func selectionOrHoldBlocksEarlierWord() throws {
        #expect(try tap(selected: 1, selection: true) == .none)
        #expect(try tap(selected: 1, held: true) == .none)
        #expect(replaced(try tap(selected: 0, selection: true))?.trigger == "사람 예수")
    }

    @Test("칩이 없으면(낱말 하나) 처음 찾은 말 길 그대로")
    func noChipsIsFirst() throws {
        let (first, made) = choices("예수")
        #expect(made == nil)
        let insertion = BibleSearchRowTap.insertion(
            row: Self.row, isPanelOpen: true, rows: Self.rows, first: first, choices: nil, prefixEnabled: true, tail: "예수",
            hasSelectedText: false, isHeldAfterInsertion: false)
        #expect(replaced(insertion)?.trigger == "예수")
        #expect(BibleSearchRowTap.insertion(
            row: Self.row, isPanelOpen: true, rows: Self.rows, first: nil, choices: nil, prefixEnabled: true, tail: "예수",
            hasSelectedText: false, isHeldAfterInsertion: false) == .none)
    }

    @MainActor
    @Test("앞쪽 낱말 넣기 — 문서에서 아무것도 지우지 않고 커서 자리에 띄어쓰기와 함께 들어간다")
    func earlierWordInDocument() throws {
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: DubeolsikSource())
        document.hostInsert("포도주 사람 예수")
        controller.syncWithDocument(documentTail: document.documentContextBeforeInput)
        #expect(controller.insertSearched(try tap(selected: 1)))
        #expect(document.text == "포도주 사람 예수 [요 2:10] 좋은 포도주를 지금까지 두었도다")
        #expect(document.overDeletes == 0)
    }
}

@MainActor
@Suite("구절 찾기 낱말 칩 — 늦은 결과")
struct BibleSearchWordCounterTests {

    @Test("받는 판정 — 세대·결과 판·처음 찾은 말이 모두 같을 때만")
    func acceptsRule() {
        #expect(BibleSearchWordCounter.accepts(countedGeneration: 3, currentGeneration: 3, isResultsPanelOpen: true,
                                               countedTypedText: "사람 예수", currentTypedText: "사람 예수"))
        #expect(!BibleSearchWordCounter.accepts(countedGeneration: 3, currentGeneration: 4, isResultsPanelOpen: true,
                                                countedTypedText: "사람 예수", currentTypedText: "사람 예수"))
        #expect(!BibleSearchWordCounter.accepts(countedGeneration: 3, currentGeneration: 3, isResultsPanelOpen: false,
                                                countedTypedText: "사람 예수", currentTypedText: "사람 예수"))
        #expect(!BibleSearchWordCounter.accepts(countedGeneration: 3, currentGeneration: 3, isResultsPanelOpen: true,
                                                countedTypedText: "사람 예수", currentTypedText: "예수"))
        #expect(!BibleSearchWordCounter.accepts(countedGeneration: 3, currentGeneration: 3, isResultsPanelOpen: true,
                                                countedTypedText: "사람 예수", currentTypedText: nil))
    }

    private func counter() -> BibleSearchWordCounter {
        BibleSearchWordCounter(cascade: BibleSearchCascade(searcher: wineSearcher))
    }

    private func first() throws -> BibleSearchResult {
        try #require(BibleSearchCascade(searcher: wineSearcher).search(tail: "포도주 사람 예수"))
    }

    @Test("판이 열린 채면 한 번 받는다")
    func delivers() async throws {
        let counter = counter()
        var delivered: [BibleSearchWordChoices] = []
        counter.start(tail: "포도주 사람 예수", isTruncated: false, first: try first(),
                      currentState: { (true, "사람 예수") }, deliver: { delivered.append($0) })
        await counter.waitUntilIdle()
        #expect(delivered.count == 1)
        #expect(delivered.first?.chips.count == 4)
    }

    @Test("판을 닫으면(세대가 오르면) 늦은 결과를 버린다")
    func closedPanelDropsLateResult() async throws {
        let counter = counter()
        var delivered = 0
        counter.start(tail: "포도주 사람 예수", isTruncated: false, first: try first(),
                      currentState: { (true, "사람 예수") }, deliver: { _ in delivered += 1 })
        counter.cancel()
        await counter.waitUntilIdle()
        #expect(delivered == 0)
    }

    @Test("다시 열면 앞 세기는 버리고 새 세기만 받는다")
    func reopenDropsOlder() async throws {
        let counter = counter()
        var delivered: [String] = []
        counter.start(tail: "포도주 사람 예수", isTruncated: false, first: try first(),
                      currentState: { (true, "사람 예수") }, deliver: { _ in delivered.append("앞") })
        counter.start(tail: "포도주 사람 예수", isTruncated: false, first: try first(),
                      currentState: { (true, "사람 예수") }, deliver: { _ in delivered.append("뒤") })
        await counter.waitUntilIdle()
        #expect(delivered == ["뒤"])
    }

    @Test("결과가 왔을 때 판이 닫혔거나 처음 찾은 말이 다르면 버린다")
    func staleStateDrops() async throws {
        let counter = counter()
        var delivered = 0
        counter.start(tail: "포도주 사람 예수", isTruncated: false, first: try first(),
                      currentState: { (false, "사람 예수") }, deliver: { _ in delivered += 1 })
        await counter.waitUntilIdle()
        counter.start(tail: "포도주 사람 예수", isTruncated: false, first: try first(),
                      currentState: { (true, "예수") }, deliver: { _ in delivered += 1 })
        await counter.waitUntilIdle()
        #expect(delivered == 0)
    }
}
