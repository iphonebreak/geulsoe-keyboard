import Foundation
import HangulEngine
import TadakDomain
import Testing
@testable import KeyboardCore

/// 판 값과 판정 — 여는 순서, 닫히는 때, 줄 누름(PDR `snippet-search-tool.md` 4~6절)
@Suite("채움글 찾기 — 판과 판정")
struct SnippetSearchPanelTests {

    private static let user = [
        SnippetEntry(trigger: "사랑글", title: "첫째", body: "본문 하나\n둘째 줄"),
        SnippetEntry(triggers: [], title: "둘째", body: "나 같은 사랑 이야기"),
    ]
    private static let catalog = SnippetSearcherTests.catalog(user: user)

    private static func tap(
        panel: SnippetSearchPanel? = nil, secure: Bool = false, enabled: Bool = true, catalog: SnippetSearchCatalog? = catalog,
        tail: String = "사랑", truncated: Bool = false, selected: Bool = false, held: Bool = false
    ) -> SnippetSearchToolAction {
        SnippetSearchGate.toolTap(
            panel: panel, isSecureTextEntry: secure, isSnippetsEnabled: enabled, catalog: catalog, tail: tail, tailIsTruncated: truncated,
            hasSelectedText: selected, isHeldAfterInsertion: held)
    }

    private static func opened(_ action: SnippetSearchToolAction) throws -> SnippetSearchPanel {
        guard case .open(let panel) = action else { throw Unexpected() }
        return panel
    }
    private struct Unexpected: Error {}

    private static func panels() throws -> [String: SnippetSearchPanel] {
        ["results": try opened(tap()), "browse": try opened(tap(tail: "")), "notFound": try opened(tap(tail: "컴퓨터")),
         "featureOff": try opened(tap(enabled: false)), "empty": try opened(tap(catalog: SnippetSearchCatalog()))]
    }

    // MARK: 여는 판정

    @Test("여는 순서 — 꺼짐 → 넣을 글 없음 → 훑어보기 → 찾기")
    func openOrder() throws {
        func kind(_ action: SnippetSearchToolAction) throws -> SnippetSearchPanel.Content { try Self.opened(action).content }
        #expect(try kind(Self.tap(enabled: false, catalog: nil)) == .featureOff)
        #expect(try kind(Self.tap(enabled: false, catalog: SnippetSearchCatalog())) == .featureOff)
        #expect(try kind(Self.tap(catalog: SnippetSearchCatalog())) == .empty)
        #expect(try kind(Self.tap(catalog: nil, selected: true)) == .empty)
        #expect(try kind(Self.tap(selected: true)) == .browse)
        #expect(try kind(Self.tap(held: true)) == .browse)
        #expect(try kind(Self.tap(tail: "ㅋㅋ")) == .browse)
        #expect(try kind(Self.tap(tail: "어제 만난 컴퓨터")) == .notFound(query: "컴퓨터"))
        guard case .results(let result) = try kind(Self.tap()) else { throw Unexpected() }
        #expect(result.hits.query.deletion == "사랑")
    }

    @Test("열려 있으면 닫고, 비밀번호 칸이면 아무 일도 없다")
    func closesOrIgnores() throws {
        for panel in try Self.panels().values {
            guard case .closePanel = Self.tap(panel: panel) else { throw Unexpected() }
        }
        guard case .none = Self.tap(secure: true) else { throw Unexpected() }
        guard case .none = Self.tap(secure: true, enabled: false) else { throw Unexpected() }
    }

    // MARK: 고르기

    @Test("목록 — 전체·단축어, 제목·내용, 0개인 종류는 칩이 없다")
    func resultFilters() throws {
        let panel = try Self.opened(Self.tap())
        #expect(panel.filters.map(\.chipLabel) == ["전체(5)", "단축어, 제목(3)", "내용(2)"])
        #expect(panel.selected == .all)
        #expect(panel.rows.count == 5)
        #expect(panel.selecting(.titles).rows.count == 3)
        #expect(panel.selecting(.bodies).rows.count == 2)
        #expect(panel.selecting(.section(0)).selected == .all, "없는 칩은 무시한다")
        let titlesOnly = try Self.opened(Self.tap(tail: "405"))
        #expect(titlesOnly.filters.map(\.chipLabel) == ["전체(1)", "단축어, 제목(1)"])
    }

    @Test("훑어보기 — 첫 묶음을 고른 채 열고 '전체'가 없다")
    func browseFilters() throws {
        let panel = try Self.opened(Self.tap(tail: ""))
        #expect(panel.filters.map(\.chipLabel) == ["내 채움글(2)", "노래(3)"])
        #expect(panel.selected == .section(0))
        #expect(panel.rows == [SnippetSearchItemID(section: 0, item: 0), SnippetSearchItemID(section: 0, item: 1)])
        #expect(panel.selecting(.section(1)).rows.count == 3)
        #expect(panel.filterValue == "내 채움글, 2개")
        #expect(panel.neighbor(offset: -1) == nil, "끝에서 멈춘다")
        #expect(panel.neighbor(offset: 1) == .section(1))
        #expect(panel.selecting(.section(1)).neighbor(offset: 1) == nil)
    }

    @Test("이름이 같은 팩 둘도 묶음 번호로 가른다")
    func sameNamePacks() throws {
        let catalog = SnippetSearcherTests.catalog(order: [.pack("a"), .pack("b")], packs: ["a": SnippetSearcherTests.songs, "b": SnippetSearcherTests.songs])
        let panel = try Self.opened(Self.tap(catalog: catalog, tail: ""))
        #expect(panel.filters.map(\.scope) == [.section(0), .section(1)])
        #expect(panel.selecting(.section(1)).rows.first == SnippetSearchItemID(section: 1, item: 0))
    }

    @Test("여러 낱말로 찾아도 판은 낱말 칩 없이 열린다 — 칩은 연 뒤에 센다(2026-12-22, 옛 다시 찾기 칩 대신)")
    func opensWithoutWordChips() throws {
        let panel = try Self.opened(Self.tap(tail: "나 같은 사랑"))
        #expect(panel.wordChoices == nil)
        #expect(panel.firstResult?.lastWord?.query.text == "사랑")
        #expect(panel.firstResult?.lastWord?.count == 5)
        #expect(panel.rows.count == 1)
        #expect(panel.choosingWord(1) == nil)
    }

    @Test("알림 — 판을 열 때")
    func announcements() throws {
        let panels = try Self.panels()
        #expect(panels["results"]?.announcement == "사랑, 5개")
        #expect(panels["browse"]?.announcement == "내 채움글, 2개")
        #expect(panels["notFound"]?.announcement == "찾은 채움글이 없어요, 찾는 말: 컴퓨터")
        #expect(panels["featureOff"]?.announcement == "채움글이 꺼져 있어요, 글쇠 앱 툴바 탭의 채움글에서 켜 주세요")
        #expect(panels["empty"]?.messageLines == SnippetSearchText.emptyLines)
        #expect(panels["results"]?.messageLines == nil)
    }

    // MARK: 유지

    @Test("목록만 꼬리·보류·선택을 본다. 비밀번호 칸이면 모두 닫힌다")
    func keepsOpen() throws {
        for (name, panel) in try Self.panels() {
            func keeps(tail: String = "사랑", allows: Bool = true, secure: Bool = false) -> Bool {
                SnippetSearchGate.keepsOpen(panel, tail: tail, allowsInsertion: allows, isSecureTextEntry: secure)
            }
            #expect(keeps(), "\(name)")
            #expect(keeps(tail: "앞 사랑"), "\(name) — 앞 글은 상관없다")
            #expect(keeps(tail: "은혜") == (name != "results"), "\(name)")
            #expect(keeps(allows: false) == (name != "results"), "\(name)")
            #expect(!keeps(secure: true), "\(name)")
        }
    }

    // MARK: 줄 누름

    @Test("목록 줄 — 지울 글을 바꾸는 채움글. 머리말은 없다")
    func resultRowTap() throws {
        let panel = try Self.opened(Self.tap())
        let row = try #require(panel.rows.last)
        guard case .replace(let suggestion) = SnippetSearchGate.rowTap(row, panel: panel, tail: "사랑", hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
        #expect(suggestion.trigger == "사랑" && suggestion.prefix == nil)
        #expect(suggestion.body == panel.catalog.item(row)?.body)
    }

    @Test("훑어보기 줄 — 지우는 글 없이 넣는다")
    func browseRowTap() throws {
        let panel = try Self.opened(Self.tap(tail: ""))
        guard case .insert("본문 하나\n둘째 줄") = SnippetSearchGate.rowTap(panel.rows[0], panel: panel, tail: "", hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
    }

    @Test("닫힌 판·지금 목록에 없는 줄·안내 판은 아무 일도 없다")
    func ignoredRowTaps() throws {
        let panel = try Self.opened(Self.tap())
        guard case .none = SnippetSearchGate.rowTap(panel.rows[0], panel: nil, tail: "사랑", hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
        guard case .none = SnippetSearchGate.rowTap(panel.rows[0], panel: panel.selecting(.bodies), tail: "사랑", hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
        for name in ["notFound", "featureOff", "empty"] {
            guard case .none = SnippetSearchGate.rowTap(panel.rows[0], panel: try Self.panels()[name], tail: "사랑", hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
        }
    }
}

/// 넣기 — 컨트롤러까지 이어서 본다(PDR 5절). 시험 전용 호스트 문서 `CursorDocument`
@MainActor
@Suite("채움글 찾기 — 넣기")
struct SnippetSearchInsertionTests {

    private let document = CursorDocument()
    private let controller: InputController
    private let catalog = SnippetSearcherTests.catalog(user: [
        SnippetEntry(triggers: ["주소"], title: "주소", body: "서울 주소"),
        SnippetEntry(triggers: ["여러"], title: "여러 줄", body: "첫 줄 사랑\n끝 줄 hello"),
    ])

    init() {
        controller = InputController(output: document, hangulSource: DubeolsikSource())
    }

    private func host(_ text: String) {
        document.hostInsert(text)
        controller.syncWithDocument(documentTail: document.documentContextBeforeInput)
    }

    private func open(in catalog: SnippetSearchCatalog? = nil) -> SnippetSearchPanel? {
        controller.commitComposition()
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog ?? self.catalog, tail: controller.textTail,
            tailIsTruncated: controller.textTailIsTruncated, hasSelectedText: controller.hasSelectedText,
            isHeldAfterInsertion: controller.holdsSnippetsAfterInsertion) else { return nil }
        return panel
    }

    /// 조립 지점이 하는 일 그대로 — 판정대로 넣고 판을 닫는다
    private func tap(_ id: SnippetSearchItemID, _ panel: inout SnippetSearchPanel?) -> Bool {
        let insertion = SnippetSearchGate.rowTap(id, panel: panel, tail: controller.textTail, hasSelectedText: controller.hasSelectedText,
                                                 isHeldAfterInsertion: controller.holdsSnippetsAfterInsertion)
        guard insertion != .none else { return false }
        panel = nil
        return controller.insertSearched(insertion)
    }

    @Test("찾은 말부터 커서까지만 바뀌고 앞 글은 그대로다. 두 번 눌러도 한 번")
    func replacesOnce() throws {
        host("앞 글 주소")
        var panel = open()
        let row = try #require(panel?.rows.first)
        #expect(tap(row, &panel))
        #expect(!tap(row, &panel))
        #expect(document.text == "앞 글 서울 주소")
        #expect(document.overDeletes == 0)
    }

    /// 검증자 시험 `multiWordDeletionInDocument`(docs/v1.6.0/release/verify-snippet-search-trailing-space-tests)를 옮겼다 —
    /// 2026-12-22 개정 전에는 뒤 띄어쓰기가 든 꼬리로 이 길(지울 글 안의 띄어쓰기)을 지났다
    @Test("여러 낱말 — 안에 띄어쓰기가 든 지울 글을 문서에서 정확히 지운다")
    func multiWordDeletionInDocument() throws {
        let catalog = SnippetSearcherTests.catalog(user: [SnippetEntry(triggers: ["사람"], title: "나 같은   사람", body: "노래 본문")])
        host("앞 나 같은   사람")
        let panel = try #require(open(in: catalog))
        guard case .results(let result) = panel.content else { Issue.record("목록 판이 아니다"); return }
        #expect(result.hits.query.deletion == "나 같은   사람")
        #expect(controller.insertSearched(SnippetSearchGate.rowTap(try #require(panel.rows.first), panel: panel, tail: controller.textTail,
                                                                   hasSelectedText: false, isHeldAfterInsertion: false)))
        #expect(document.text == "앞 노래 본문")
        #expect(document.overDeletes == 0)
    }

    @Test("꼬리가 어긋나면 아무것도 하지 않는다")
    func rejectsMismatchedTail() throws {
        host("주소")
        var panel = open()
        let row = try #require(panel?.rows.first)
        document.hostReplaceAll(with: "다른 글")
        controller.syncWithDocument(documentTail: document.documentContextBeforeInput)
        #expect(!tap(row, &panel))
        #expect(document.text == "다른 글" && document.operations.isEmpty)
    }

    @Test("훑어보기는 아무 글도 지우지 않는다 — 방금 넣은 뒤에도 이어 넣고, 두 번 눌러도 한 번")
    func browsingNeverDeletes() throws {
        host("앞 글 주소")
        var panel = open()
        #expect(tap(try #require(panel?.rows.first), &panel))
        panel = open()
        #expect(panel?.content == .browse, "방금 넣었으면 훑어보기")
        let row = SnippetSearchItemID(section: 0, item: 0)
        #expect(tap(row, &panel))
        #expect(!tap(row, &panel))
        #expect(document.text == "앞 글 서울 주소서울 주소")
        #expect(document.operations.filter { if case .delete = $0 { true } else { false } }.count == 1, "지운 것은 찾은 목록에서 넣을 때 한 번뿐")
    }

    @Test("선택 영역이 있어도 훑어보기는 넣는다 — 지우기를 부르지 않는다(호스트가 선택을 바꾼다)")
    func browsingWithSelection() {
        document.hasSelectedText = true
        var panel = open()
        #expect(panel?.content == .browse)
        #expect(tap(SnippetSearchItemID(section: 0, item: 0), &panel))
        #expect(document.operations == [.insert("서울 주소")])
    }

    @Test("빈 본문은 넣지 않는다")
    func emptyBody() {
        #expect(!controller.insertBrowsedSnippet(""))
        #expect(document.operations.isEmpty && !controller.holdsSnippetsAfterInsertion)
    }

    @Test("여러 줄 본문 뒤 꼬리는 마지막 줄 · 넣은 뒤 보류 · 조합 확정")
    func browsedTail() {
        controller.handle(.character("r"))
        controller.handle(.character("k"))
        #expect(controller.insertBrowsedSnippet("첫 줄\n끝 줄"))
        #expect(document.text == "가첫 줄\n끝 줄")
        #expect(controller.textTail == "끝 줄")
        #expect(!controller.textTailIsTruncated)
        #expect(controller.holdsSnippetsAfterInsertion)
    }

    @Test("한 줄 본문은 앞 꼬리에 이어진다")
    func browsedSingleLine() {
        host("앞 ")
        #expect(controller.insertBrowsedSnippet("한 줄"))
        #expect(controller.textTail == "앞 한 줄")
    }

    @Test("넣은 글의 낱말은 배우지 않는다 — 한글·영어")
    func browsedDoesNotLearn() {
        var learned: [String] = []
        controller.onWordCommitted = { learned.append($0) }
        controller.onLatinWordCommitted = { learned.append($0) }
        #expect(controller.insertBrowsedSnippet("창조하시니라"))
        controller.handle(.character("d"))
        controller.handle(.character("y"))
        controller.handle(.space)
        #expect(controller.insertBrowsedSnippet("hello"))
        controller.handle(.space)
        #expect(learned.isEmpty)
    }

    @Test("훑어보기 넣기와 채움글 칩 넣기는 지우기만 빼고 같은 자취를 남긴다")
    func sameAftermathAsChip() {
        for body in ["한 줄", "첫 줄\n끝 줄", "끝. ", String(repeating: "가", count: 60)] {
            let chipDocument = CursorDocument(), browseDocument = CursorDocument()
            let chip = InputController(output: chipDocument, hangulSource: DubeolsikSource())
            let browse = InputController(output: browseDocument, hangulSource: DubeolsikSource())
            chipDocument.hostInsert("앞 주소")
            browseDocument.hostInsert("앞 ")
            chip.syncWithDocument(documentTail: "앞 주소")
            browse.syncWithDocument(documentTail: "앞 ")
            #expect(chip.insertSnippet(SnippetSuggestion(trigger: "주소", title: "주소", body: body)))
            #expect(browse.insertBrowsedSnippet(body))
            #expect(chipDocument.text == browseDocument.text)
            #expect(chip.textTail == browse.textTail)
            #expect(chip.textTailIsTruncated == browse.textTailIsTruncated)
            #expect(chip.holdsSnippetsAfterInsertion == browse.holdsSnippetsAfterInsertion)
            #expect(chip.shift == browse.shift)
        }
    }
}
