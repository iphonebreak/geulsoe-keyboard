import Foundation
import HangulEngine
import TadakDomain
import Testing
@testable import KeyboardCore

// 채움글 찾기 판의 낱말마다 고르는 칩(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩').
// 구절 찾기 칩(`BibleSearchWordChoicesTests`)과 같게 움직이고, 낱말 나누기·거르기만 채움글 찾기 규칙을 따른다.
// 본문은 시험용으로 지어낸 글이다.

enum SnippetWordFixture {

    static func entry(_ body: String, title: String = "제목") -> SnippetEntry {
        SnippetEntry(triggers: [], title: title, body: body)
    }

    /// '나 같은 죄인' — 셋 다 걸리는 글 하나, 낱말마다 하나씩 더
    static let sinner = SnippetSearcherTests.catalog(order: [.userSnippets], user: [
        entry("나 같은 죄인 살리신"),
        entry("나 홀로 걷네"),
        entry("같은 마음으로"),
        entry("죄인 오라 하시네"),
    ], packs: [:])

    static func catalog(_ bodies: String...) -> SnippetSearchCatalog {
        SnippetSearcherTests.catalog(order: [.userSnippets], user: bodies.map { entry($0) }, packs: [:])
    }

    static func first(_ tail: String, in catalog: SnippetSearchCatalog, truncated: Bool = false) throws -> SnippetSearchResult {
        try #require(SnippetSearcher.search(tail: tail, isTruncated: truncated, in: catalog))
    }

    static func choices(_ tail: String, in catalog: SnippetSearchCatalog, truncated: Bool = false) throws -> SnippetSearchWordChoices? {
        SnippetSearchWordChoices.make(tail: tail, isTruncated: truncated, first: try first(tail, in: catalog, truncated: truncated), catalog: catalog)
    }

    /// 칩마다 「이름|종류|수」
    static func summary(_ choices: SnippetSearchWordChoices?) -> [String] {
        (choices?.chips ?? []).map { "\($0.word)|\($0.kind)|\($0.count)" }
    }
}

@Suite("채움글 찾기 — 낱말 칩 만들기")
struct SnippetSearchWordChoicesTests {

    private typealias F = SnippetWordFixture

    @Test("'나 같은 죄인' — 처음 칩, 꼬리 순서의 낱말, 마지막만 마지막 낱말 종류. 처음 칩이 골라진 채")
    func sinnerChips() throws {
        let choices = try F.choices("나 같은 죄인", in: F.sinner)
        #expect(F.summary(choices) == ["나 같은 죄인|first|1", "나|earlierWord|2", "같은|earlierWord|2", "죄인|lastWord|2"])
        #expect(choices?.selectedIndex == 0)
        #expect(choices?.selected.kind == .first)
    }

    @Test("한 낱말이면 칩이 없다 — 판은 지금과 같다")
    func singleWordHasNoChips() throws {
        #expect(try F.choices("죄인", in: F.sinner) == nil)
        #expect(try F.choices("죄인.", in: F.sinner) == nil)
    }

    @Test("처음 찾은 말이 곧 마지막 낱말이면 마지막 낱말 칩이 없다 — 앞쪽 낱말만")
    func firstIsLastWord() throws {
        // '나 죄인' — 두 낱말 말은 안 걸리고 '죄인'만
        let choices = try F.choices("나 죄인", in: F.catalog("죄인 오라", "나 홀로"))
        #expect(F.summary(choices) == ["죄인|first|1", "나|earlierWord|1"])
    }

    @Test("★ 마지막 낱말 목록이 처음 목록과 같아도 마지막 낱말 칩을 둔다 — 지우는 글이 다르다(진행자 결정)")
    func lastWordKeptEvenWhenSameList() throws {
        let catalog = F.catalog("나 같은 죄인")
        let choices = try F.choices("나 같은 죄인", in: catalog)
        #expect(F.summary(choices) == ["나 같은 죄인|first|1", "나|earlierWord|1", "같은|earlierWord|1", "죄인|lastWord|1"])
        #expect(choices?.chips.last?.hits.query.deletion == "죄인")
        #expect(choices?.chips.first?.hits.query.deletion == "나 같은 죄인")
    }

    @Test("마지막 낱말 칩은 처음 찾기가 이미 센 마지막 낱말 결과 그대로다 — 지울 글에 붙은 문장부호까지")
    func lastWordReusesFirstSearch() throws {
        let first = try F.first("나 같은 죄인.", in: F.sinner)
        let choices = try #require(SnippetSearchWordChoices.make(tail: "나 같은 죄인.", isTruncated: false, first: first, catalog: F.sinner))
        #expect(choices.chips.last?.hits == first.lastWord)
        #expect(choices.chips.last?.hits.query.deletion == "죄인.")
    }

    @Test("문장부호로 이은 낱말도 낱말마다 — '사랑,은혜'")
    func commaJoinedWords() throws {
        let choices = try F.choices("사랑,은혜", in: F.catalog("사랑,은혜 함께", "사랑 노래", "은혜 노래"))
        #expect(F.summary(choices) == ["사랑,은혜|first|1", "사랑|earlierWord|2", "은혜|lastWord|2"])
    }

    @Test("숫자 낱말은 번호 일치가 그대로 걸린다 — '405 찬송'에서 405장")
    func numberWord() throws {
        let catalog = SnippetSearcherTests.catalog(user: [F.entry("찬송 하라")])
        let choices = try #require(try F.choices("405 찬송", in: catalog))
        #expect(F.summary(choices) == ["찬송|first|1", "405|earlierWord|1"])
        let numbered = try #require(choices.chips.last?.hits.titles.first)
        #expect(catalog.item(numbered)?.number == 405)
    }

    @Test("한 글자 낱말도 칩이 된다, 0개인 낱말은 칩이 없다")
    func oneLetterAndZero() throws {
        let catalog = F.catalog("주 사랑 노래", "주 오시네")
        #expect(F.summary(try F.choices("주 사랑", in: catalog)) == ["주 사랑|first|1", "주|earlierWord|2", "사랑|lastWord|1"])
        #expect(F.summary(try F.choices("컴퓨터 같은 죄인", in: F.sinner))
                == ["같은 죄인|first|1", "같은|earlierWord|2", "죄인|lastWord|2"], "'컴퓨터'는 0개라 칩 없음")
    }

    @Test("같은 낱말은 칩 하나 — 영어 대소문자도 찾기처럼 가리지 않고, 마지막 자리면 마지막 낱말 종류")
    func duplicatesFolded() throws {
        #expect(F.summary(try F.choices("Love love", in: F.catalog("love love song"))) == ["Love love|first|1", "love|lastWord|1"])
        #expect(F.summary(try F.choices("죄인 같은 죄인", in: F.sinner)) == ["같은 죄인|first|1", "같은|earlierWord|2", "죄인|lastWord|2"])
    }

    @Test("앞이 잘린 첫 낱말·앞 줄 낱말·다섯 넘는 낱말은 칩이 없다")
    func windowRules() throws {
        let catalog = F.catalog("랑 노래", "나 같은 죄인 살리신", "사랑 노래")
        #expect(F.summary(try F.choices("랑 나 같은 죄인", in: catalog, truncated: true))
                == ["나 같은 죄인|first|1", "나|earlierWord|1", "같은|earlierWord|1", "죄인|lastWord|1"])
        #expect(F.summary(try F.choices("사랑\n나 같은 죄인", in: catalog)).allSatisfy { !$0.hasPrefix("사랑") })
        let many = F.catalog("가 나 다 라 마 바")
        #expect(F.summary(try F.choices("가 나 다 라 마 바", in: many)).map { $0.split(separator: "|")[0] }
                == ["나 다 라 마 바", "나", "다", "라", "마", "바"])
    }

    @Test("꼬리가 처음 찾은 말로 끝나지 않으면 칩이 없다 — 판이 곧 닫힌다")
    func tailMismatch() throws {
        let first = try F.first("나 같은 죄인", in: F.sinner)
        #expect(SnippetSearchWordChoices.make(tail: "나 같은 죄", isTruncated: false, first: first, catalog: F.sinner) == nil)
    }

    @Test("칩 고르기 — 이미 고른 칩·없는 번호면 nil")
    func selecting() throws {
        let choices = try #require(try F.choices("나 같은 죄인", in: F.sinner))
        #expect(choices.selecting(0) == nil)
        #expect(choices.selecting(9) == nil)
        #expect(choices.selecting(2)?.selected.word == "같은")
        #expect(choices.selecting(2)?.selecting(0)?.selected.kind == .first)
    }

    @Test("VoiceOver 값 — 구절 찾기와 같은 모양, 앞쪽 낱말이면 '친 글은 그대로 둬요'")
    func spokenValue() throws {
        let choices = try #require(try F.choices("나 같은 죄인", in: F.sinner))
        #expect(choices.spokenValue == "나 같은 죄인, 1개, 4개 중 1번째")
        #expect(choices.selecting(1)?.spokenValue == "나, 2개, 4개 중 2번째, \(BibleSearchText.keepsTypedTextNote)")
        #expect(choices.selecting(3)?.spokenValue == "죄인, 2개, 4개 중 4번째")
    }
}

@Suite("낱말 칩 — 두 도구가 같이 쓰는 것")
struct SearchWordSharedTests {

    @Test("앞쪽 낱말로 넣을 글 — 꼬리가 글자로 끝나면 앞에 띄어쓰기 하나, 비었거나 띄어쓰기·줄바꿈으로 끝나면 없음")
    func earlierWordText() {
        #expect(SearchWordInsertion.earlierWordText("본문", tail: "나 같은 죄인") == " 본문")
        #expect(SearchWordInsertion.earlierWordText("본문", tail: "죄인.") == " 본문")
        #expect(SearchWordInsertion.earlierWordText("본문", tail: "") == "본문")
        #expect(SearchWordInsertion.earlierWordText("본문", tail: "죄인 ") == "본문")
        #expect(SearchWordInsertion.earlierWordText("본문", tail: "죄인\n") == "본문")
    }

    @Test("칩 종류는 한 벌 — 구절 찾기 칩도 같은 타입을 쓴다")
    func sharedKind() {
        let kind: SearchWordChipKind = BibleSearchWordChip(kind: .earlierWord, word: "사람", matches: []).kind
        #expect(kind == .earlierWord)
    }
}

@Suite("채움글 찾기 — 낱말 칩과 판")
struct SnippetSearchWordPanelTests {

    private typealias F = SnippetWordFixture

    private func panel(_ tail: String = "나 같은 죄인", in catalog: SnippetSearchCatalog = F.sinner) throws -> SnippetSearchPanel {
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: tail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
        return panel
    }
    private struct Unexpected: Error {}

    private func withChips(_ tail: String = "나 같은 죄인", in catalog: SnippetSearchCatalog = F.sinner) throws -> SnippetSearchPanel {
        let opened = try panel(tail, in: catalog)
        let first = try #require(opened.firstResult)
        let choices = try #require(SnippetSearchWordChoices.make(tail: tail, isTruncated: false, first: first, catalog: catalog))
        return opened.withWordChoices(choices)
    }

    private func id(_ item: Int) -> SnippetSearchItemID { SnippetSearchItemID(section: 0, item: item) }

    @Test("판은 칩 없이 열리고, 칩을 끼워도 목록·고른 종류·스크롤 자리가 그대로다")
    func installKeepsList() throws {
        let opened = try panel()
        #expect(opened.wordChoices == nil)
        let narrowedScope = opened.selecting(.bodies)
        let first = try #require(opened.firstResult)
        let installed = narrowedScope.withWordChoices(try #require(SnippetSearchWordChoices.make(
            tail: "나 같은 죄인", isTruncated: false, first: first, catalog: F.sinner)))
        #expect(installed.wordChoices?.chips.count == 4)
        #expect(installed.selected == .bodies)
        #expect(installed.rows == narrowedScope.rows)
        #expect(installed.listID == narrowedScope.listID)
        #expect(installed.filters == narrowedScope.filters)
    }

    @Test("낱말 고르기 — 그 낱말의 목록, 종류는 '전체', 스크롤 자리 바뀜. 처음 칩으로 돌아올 수 있다")
    func choosingWord() throws {
        let start = try withChips().selecting(.bodies)
        let chosen = try #require(start.choosingWord(1))
        #expect(chosen.wordChoices?.selectedIndex == 1)
        #expect(chosen.selected == .all)
        #expect(chosen.rows == [id(0), id(1)])
        #expect(chosen.filters.map(\.chipLabel) == ["전체(2)", "내용(2)"])
        #expect(chosen.listID != start.listID)
        #expect(chosen.searchedQuery?.text == "나")
        let other = try #require(chosen.choosingWord(2))
        #expect(other.listID != chosen.listID, "앞쪽 낱말 둘은 지울 글이 같아도(빈 글) 자리가 다르다")
        let last = try #require(other.choosingWord(3))
        #expect(last.rows == [id(0), id(3)])
        let back = try #require(last.choosingWord(0))
        #expect(back.rows == [id(0)])
        #expect(back.searchedQuery?.text == "나 같은 죄인")
        #expect(back.choosingWord(0) == nil, "이미 고른 칩")
        #expect(try panel("죄인").choosingWord(1) == nil, "칩이 없는 판")
    }

    @Test("종류 고르기는 고른 낱말을 그대로 둔다")
    func scopeKeepsWord() throws {
        let chosen = try #require(try withChips().choosingWord(2))
        let bodies = chosen.selecting(.bodies)
        #expect(bodies.wordChoices?.selectedIndex == 2)
        #expect(bodies.rows == [id(0), id(2)])
    }

    @Test("형광펜은 고른 낱말 — 줄 글이 새 낱말에 칠한다")
    func highlightFollowsWord() throws {
        let chosen = try #require(try withChips().choosingWord(1))
        let row = try #require(SnippetSearchRowComposer(panel: chosen, panelWidth: 375).row(id(1)))
        let marked = row.detail.highlights.map { String(row.detail.text[$0]) }
        #expect(marked == ["나"])
    }

    @Test("판을 열어 둘지는 처음 찾은 말의 지울 글로 본다 — 낱말을 골라도 같다")
    func keepsOpenUsesFirst() throws {
        let chosen = try #require(try withChips().choosingWord(3))
        #expect(SnippetSearchGate.keepsOpen(chosen, tail: "나 같은 죄인", allowsInsertion: true, isSecureTextEntry: false))
        #expect(!SnippetSearchGate.keepsOpen(chosen, tail: "죄인", allowsInsertion: true, isSecureTextEntry: false))
    }

    // MARK: 줄 누름

    private func tap(
        _ row: SnippetSearchItemID, _ panel: SnippetSearchPanel?, tail: String = "나 같은 죄인", selected: Bool = false, held: Bool = false
    ) -> SnippetSearchInsertion {
        SnippetSearchGate.rowTap(row, panel: panel, tail: tail, hasSelectedText: selected, isHeldAfterInsertion: held)
    }

    @Test("처음 칩 줄 — 처음 찾은 말 전부를 지우고 넣는다(지금 그대로)")
    func firstChipReplaces() throws {
        let panel = try withChips()
        guard case .replace(let suggestion) = tap(id(0), panel) else { throw Unexpected() }
        #expect(suggestion.trigger == "나 같은 죄인")
        #expect(suggestion.body == "나 같은 죄인 살리신")
    }

    @Test("마지막 낱말 줄 — 그 낱말만 지우고 넣는다('나 같은 '은 남는다)")
    func lastWordReplaces() throws {
        let panel = try #require(try withChips("나 같은 죄인.").choosingWord(3))
        guard case .replace(let suggestion) = tap(id(3), panel, tail: "나 같은 죄인.") else { throw Unexpected() }
        #expect(suggestion.trigger == "죄인.")
        #expect(suggestion.prefix == nil)
    }

    @Test("앞쪽 낱말 줄 — 지우지 않고 앞에 띄어쓰기 하나를 더해 넣는다")
    func earlierWordInserts() throws {
        let panel = try #require(try withChips().choosingWord(1))
        #expect(tap(id(1), panel) == .insert(" 나 홀로 걷네"))
        #expect(tap(id(1), panel, tail: "") == .insert("나 홀로 걷네"))
    }

    @Test("앞쪽 낱말 줄 — 선택 영역·방금 넣은 뒤 보류면 넣지 않는다")
    func earlierWordGate() throws {
        let panel = try #require(try withChips().choosingWord(2))
        #expect(tap(id(2), panel, selected: true) == .none)
        #expect(tap(id(2), panel, held: true) == .none)
    }

    @Test("닫힌 판·지금 목록에 없는 줄은 아무 일도 없다 — 세 종류 모두")
    func ignoredTaps() throws {
        let panel = try withChips()
        for index in 0..<4 {
            let chosen = index == 0 ? panel : try #require(panel.choosingWord(index))
            #expect(tap(chosen.rows[0], nil) == .none)
        }
        let earlier = try #require(panel.choosingWord(1))
        #expect(tap(id(2), earlier) == .none, "'같은' 줄은 '나' 목록에 없다")
    }
}

/// 넣기 — 컨트롤러까지 이어서 본다(시험 전용 호스트 문서 `CursorDocument`)
@MainActor
@Suite("채움글 찾기 — 낱말 칩으로 넣기")
struct SnippetSearchWordInsertionTests {

    private typealias F = SnippetWordFixture
    private let document = CursorDocument()
    private let controller: InputController

    init() {
        controller = InputController(output: document, hangulSource: DubeolsikSource())
    }

    private func panel(choosing index: Int) throws -> SnippetSearchPanel {
        document.hostInsert("앞 나 같은 죄인")
        controller.syncWithDocument(documentTail: document.documentContextBeforeInput)
        guard case .open(let opened) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: F.sinner, tail: controller.textTail,
            tailIsTruncated: controller.textTailIsTruncated, hasSelectedText: false, isHeldAfterInsertion: false),
              let first = opened.firstResult else { throw Unexpected() }
        let choices = try #require(SnippetSearchWordChoices.make(
            tail: controller.textTail, isTruncated: controller.textTailIsTruncated, first: first, catalog: F.sinner))
        let installed = opened.withWordChoices(choices)
        return index == 0 ? installed : try #require(installed.choosingWord(index))
    }
    private struct Unexpected: Error {}

    private func insert(_ panel: SnippetSearchPanel, row: Int) -> Bool {
        controller.insertSearched(SnippetSearchGate.rowTap(
            SnippetSearchItemID(section: 0, item: row), panel: panel, tail: controller.textTail,
            hasSelectedText: controller.hasSelectedText, isHeldAfterInsertion: controller.holdsSnippetsAfterInsertion))
    }

    @Test("앞쪽 낱말 — 친 글은 그대로, 띄어쓰기 하나 뒤에 본문")
    func earlierWordKeepsTypedText() throws {
        #expect(insert(try panel(choosing: 2), row: 2))
        #expect(document.text == "앞 나 같은 죄인 같은 마음으로")
        #expect(!document.operations.contains { if case .delete = $0 { true } else { false } })
    }

    @Test("마지막 낱말 — 그 낱말만 바뀐다")
    func lastWordReplacesOnlyWord() throws {
        #expect(insert(try panel(choosing: 3), row: 3))
        #expect(document.text == "앞 나 같은 죄인 오라 하시네")
        #expect(document.overDeletes == 0)
    }

    @Test("처음 칩 — 찾은 말 전부가 바뀐다(지금과 같다)")
    func firstReplacesAll() throws {
        #expect(insert(try panel(choosing: 0), row: 0))
        #expect(document.text == "앞 나 같은 죄인 살리신")
        #expect(document.overDeletes == 0)
    }
}

@MainActor
@Suite("채움글 찾기 — 낱말 수 세기")
struct SnippetSearchWordCounterTests {

    private typealias F = SnippetWordFixture

    private func opened(_ tail: String = "나 같은 죄인") throws -> SnippetSearchPanel {
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: F.sinner, tail: tail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
        return panel
    }
    private struct Unexpected: Error {}

    @Test("받는 판정 — 세대가 같고, 지금 판이 같은 처음 결과로 열려 있을 때만")
    func acceptsRule() throws {
        let panel = try opened()
        let first = try #require(panel.firstResult)
        let other = try #require(try opened("죄인").firstResult)
        #expect(SnippetSearchWordCounter.accepts(countedGeneration: 2, currentGeneration: 2, countedFirst: first, currentPanel: panel))
        #expect(!SnippetSearchWordCounter.accepts(countedGeneration: 2, currentGeneration: 3, countedFirst: first, currentPanel: panel))
        #expect(!SnippetSearchWordCounter.accepts(countedGeneration: 2, currentGeneration: 2, countedFirst: first, currentPanel: nil))
        #expect(!SnippetSearchWordCounter.accepts(countedGeneration: 2, currentGeneration: 2, countedFirst: other, currentPanel: panel))
    }

    @Test("판을 열고 세면 한 번에 칩이 온다")
    func delivers() async throws {
        let counter = SnippetSearchWordCounter()
        let panel = try opened()
        var delivered: [SnippetSearchWordChoices] = []
        counter.start(tail: "나 같은 죄인", isTruncated: false, first: try #require(panel.firstResult), catalog: F.sinner,
                      currentPanel: { panel }, deliver: { delivered.append($0) })
        await counter.waitUntilIdle()
        #expect(delivered.count == 1)
        #expect(delivered.first?.chips.count == 4)
    }

    @Test("판을 닫으면(세대가 오르면) 늦은 결과를 버린다")
    func cancelDrops() async throws {
        let counter = SnippetSearchWordCounter()
        let panel = try opened()
        var delivered = 0
        counter.start(tail: "나 같은 죄인", isTruncated: false, first: try #require(panel.firstResult), catalog: F.sinner,
                      currentPanel: { panel }, deliver: { _ in delivered += 1 })
        counter.cancel()
        await counter.waitUntilIdle()
        #expect(delivered == 0)
    }

    @Test("결과가 왔을 때 판이 닫혔거나 다른 처음 결과면 버린다")
    func staleDrops() async throws {
        let counter = SnippetSearchWordCounter()
        let panel = try opened()
        let other = try opened("같은 죄인")
        var delivered = 0
        counter.start(tail: "나 같은 죄인", isTruncated: false, first: try #require(panel.firstResult), catalog: F.sinner,
                      currentPanel: { nil }, deliver: { _ in delivered += 1 })
        await counter.waitUntilIdle()
        counter.start(tail: "나 같은 죄인", isTruncated: false, first: try #require(panel.firstResult), catalog: F.sinner,
                      currentPanel: { other }, deliver: { _ in delivered += 1 })
        await counter.waitUntilIdle()
        #expect(delivered == 0)
    }

    @Test("한 낱말이면 칩이 없어 아무것도 오지 않는다")
    func singleWordDeliversNothing() async throws {
        let counter = SnippetSearchWordCounter()
        let panel = try opened("죄인")
        var delivered = 0
        counter.start(tail: "죄인", isTruncated: false, first: try #require(panel.firstResult), catalog: F.sinner,
                      currentPanel: { panel }, deliver: { _ in delivered += 1 })
        await counter.waitUntilIdle()
        #expect(delivered == 0)
    }
}

@Suite("채움글 찾기 낱말 칩 — 접기")
struct SnippetSearchWordFoldTests {

    private typealias F = SnippetWordFixture

    private func panel(_ tail: String = "나 같은 죄인") throws -> SnippetSearchPanel {
        guard case .open(let opened) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: F.sinner, tail: tail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unopened() }
        let first = try #require(opened.firstResult)
        let choices = try #require(SnippetSearchWordChoices.make(tail: tail, isTruncated: false, first: first, catalog: F.sinner))
        return opened.withWordChoices(choices)
    }
    private struct Unopened: Error {}

    @Test("새로 만든 칩은 접혀 있다")
    func madeFolded() throws {
        #expect(try F.choices("나 같은 죄인", in: F.sinner)?.fold == SearchWordFold())
        #expect(try panel().wordChoices?.fold.isExpanded == false)
    }

    @Test("펼치기·접기만이면 목록·종류 고르기·목록 id가 그대로다(다시 찾지 않는다)")
    func toggleKeepsList() throws {
        let start = try panel()
        let scoped = start.selecting(start.filters.last?.scope ?? .all)
        let opened = try #require(scoped.applyingWordAction(.toggle, at: 1))
        #expect(opened.wordChoices?.fold.isExpanded == true)
        #expect(opened.rows == scoped.rows)
        #expect(opened.selected == scoped.selected)
        #expect(opened.listID == scoped.listID)
        let same = try #require(opened.applyingWordAction(.choose(0), at: 2))
        #expect(same.wordChoices?.fold.isExpanded == false)
        #expect(same.selected == scoped.selected, "고른 칩 다시 — 종류 고르기도 그대로")
        #expect(same.rows == scoped.rows)
    }

    @Test("다른 칩 고름 → 그 낱말의 목록, 종류는 '전체', 접힘")
    func chooseOther() throws {
        let opened = try #require(try panel().applyingWordAction(.toggle, at: 1))
        let chosen = try #require(opened.applyingWordAction(.choose(2), at: 2))
        #expect(chosen.wordChoices?.selected.word == "같은")
        #expect(chosen.wordChoices?.fold.isExpanded == false)
        #expect(chosen.selected == chosen.filters.first?.scope)
        let direct = try #require(try panel().choosingWord(2))
        #expect(chosen.rows == direct.rows)
    }

    @Test("VoiceOver 쓸기 — 낱말은 바뀌고 접힘은 그대로. 칩이 없는 판·없는 번호는 아무 일 없음")
    func adjust() throws {
        let next = try #require(try panel().applyingWordAction(.adjust(1), at: 1))
        #expect(next.wordChoices?.selected.word == "나")
        #expect(next.wordChoices?.fold == SearchWordFold())
        guard case .open(let single) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: F.sinner, tail: "죄인", tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unopened() }
        #expect(single.applyingWordAction(.toggle, at: 1) == nil)
        #expect(try panel().applyingWordAction(.choose(9), at: 1) == nil)
    }
}
