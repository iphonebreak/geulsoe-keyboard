import Foundation
import Testing
@testable import TadakDomain

/// ★ 새 도구 '채움글 찾기'를 옛 저장분이 어떻게 읽나 — PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 7-4절 표.
///
/// 1.4.0·1.5.0 저장분 문자열은 **그 판의 코드로 저장해 뽑은 것**이다(툴바와 무관한 키만 뺐다). 손으로 지어내지 않는다 —
/// 여기가 틀리면 업데이트한 사람의 툴바에 아이콘이 저절로 생기거나, 직접 넣은 도구가 키보드를 띄울 때마다 사라진다.
@Suite("채움글 찾기 도구 — 저장분 이관")
struct SnippetSearchToolMigrationTests {

    private static let flags = #""toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true"#
    private static let v150Order = #""toolOrder":["cursorLeft","cursorRight","clipboard","emoji","bibleSearch","oneHanded","dismiss"]"#

    /// 저장분 하나와, 업데이트 뒤 키보드에 보여야 하는 페이지(그 판에서 보이던 것 그대로)
    struct Saved: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let json: String
        let pages: [[ToolbarTool?]]
    }

    private static let defaultPages: [[ToolbarTool?]] = [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]]

    static let oldSaves: [Saved] = [
        Saved(testDescription: "1.4.0, 순서를 안 바꿈",
              json: "{\"bibleSearchEnabled\":false,\"disabledTools\":[],\"toolOrder\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"bibleSearch\",\"dismiss\"],\(flags)}",
              pages: defaultPages),
        Saved(testDescription: "1.4.0, 순서를 바꾸고 구절 찾기를 켜 둠",
              json: "{\"bibleSearchEnabled\":true,\"disabledTools\":[\"clipboard\"],\"toolOrder\":[\"dismiss\",\"emoji\",\"bibleSearch\",\"clipboard\",\"cursorLeft\",\"cursorRight\"],\(flags)}",
              pages: [[.dismiss, .emoji, .bibleSearch, .cursorLeft, .cursorRight, nil]]),
        Saved(testDescription: "1.0.0, cursor 하나 — 1.0.1 순서 전환이 걸린다",
              json: #"{"toolOrder":["dismiss","cursor","clipboard","emoji"],"disabledTools":[]}"#, pages: defaultPages),
        Saved(testDescription: "1.5.0, 첫 페이지에 빈칸",
              json: "{\"disabledTools\":[\"bibleSearch\",\"oneHanded\"],\"secondPageTools\":[],\"toolOrder\":[\"dismiss\",\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"bibleSearch\",\"oneHanded\"],\"toolSlots\":[\"dismiss\",\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"\",\"\",\"\",\"\",\"\",\"\",\"\"],\(flags)}",
              pages: [[.dismiss, .cursorLeft, .cursorRight, .clipboard, .emoji, nil]]),
        Saved(testDescription: "1.5.0, 첫 페이지가 꽉 참 — 2페이지가 새로 생기지 않는다",
              json: "{\"disabledTools\":[\"oneHanded\"],\"secondPageTools\":[],\"toolOrder\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"bibleSearch\",\"oneHanded\"],\"toolSlots\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"bibleSearch\",\"\",\"\",\"\",\"\",\"\",\"\"],\(flags)}",
              pages: [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, .bibleSearch]]),
        Saved(testDescription: "1.5.0, 2페이지도 씀",
              json: "{\"disabledTools\":[\"bibleSearch\"],\"secondPageTools\":[\"oneHanded\"],\"toolOrder\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"oneHanded\",\"bibleSearch\"],\"toolSlots\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"\",\"oneHanded\",\"\",\"\",\"\",\"\",\"\"],\(flags)}",
              pages: defaultPages + [[.oneHanded, nil, nil, nil, nil, nil]]),
        Saved(testDescription: "1.5.0, 모든 도구를 켬 — 꺼짐 목록이 빈 배열",
              json: "{\"disabledTools\":[],\"secondPageTools\":[\"oneHanded\"],\"toolOrder\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"bibleSearch\",\"oneHanded\"],\"toolSlots\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"bibleSearch\",\"\",\"\",\"oneHanded\",\"\",\"\",\"\"],\(flags)}",
              pages: [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, .bibleSearch], [nil, nil, .oneHanded, nil, nil, nil]]),
        Saved(testDescription: "1.5.0, 편집기를 연 적 없어 칸 배치가 없음",
              json: "{\"disabledTools\":[\"bibleSearch\",\"oneHanded\"],\"secondPageTools\":[\"oneHanded\"],\(v150Order),\(flags)}", pages: defaultPages),
        Saved(testDescription: "toolOrder 키가 없고 disabledTools만 있음 (1.5.0 키 있음)",
              json: "{\"disabledTools\":[\"bibleSearch\",\"oneHanded\"],\"secondPageTools\":[\"oneHanded\"],\(flags)}", pages: defaultPages),
        Saved(testDescription: "toolOrder 키가 없고 disabledTools가 빈 배열 (옛 저장분)", json: #"{"disabledTools":[]}"#, pages: defaultPages),
        Saved(testDescription: "툴바 키가 하나도 없음", json: #"{"activeHangulLayout":"cheonjiin"}"#, pages: defaultPages),
    ]

    private static func decode(_ json: String) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
    }

    private static func resaved(_ settings: KeyboardSettings) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
    }

    private static func pages(_ settings: KeyboardSettings) -> [[ToolbarTool?]] {
        settings.toolPages(isSecureTextEntry: false, keypadPositionAvailable: true)
    }

    // MARK: 새 설치·옛 저장분

    @Test("새 설치 — 꺼짐, 첫 페이지는 그대로")
    func freshInstall() {
        let fresh = KeyboardSettings()
        #expect(KeyboardSettings.defaultDisabledTools == [.bibleSearch, .snippetSearch, .oneHanded])
        #expect(fresh.disabledTools == KeyboardSettings.defaultDisabledTools)
        #expect(Self.pages(fresh) == Self.defaultPages)
    }

    @Test("★ 옛 저장분 — 새 도구는 꺼짐이고 툴바는 업데이트 전과 같다. 저장 없이 여러 번 읽어도, 저장한 뒤 다시 읽어도", arguments: oldSaves)
    func oldSavesKeepToolbar(_ saved: Saved) throws {
        let first = try Self.decode(saved.json)
        for settings in [first, try Self.decode(saved.json), try Self.resaved(first), try Self.resaved(Self.resaved(first))] {
            #expect(settings.disabledTools.filter { $0 == .snippetSearch }.count == 1)
            #expect(settings.effectiveToolSlots.position(of: .snippetSearch) == nil)
            #expect(Self.pages(settings) == saved.pages)
            #expect(settings.toolOrder.filter { $0 == .snippetSearch }.count == 1, "다음에는 아는 저장분이다")
            #expect(Set(settings.toolOrder) == Set(ToolbarTool.allCases))
        }
    }

    @Test("옛 저장분의 다른 도구 상대 순서·꺼짐은 바뀌지 않는다")
    func oldOrderIsKept() throws {
        let custom = try Self.decode(Self.oldSaves[1].json)
        #expect(custom.toolOrder == [.dismiss, .emoji, .bibleSearch, .snippetSearch, .oneHanded, .clipboard, .cursorLeft, .cursorRight])
        #expect(custom.disabledTools == [.clipboard, .oneHanded, .snippetSearch])
    }

    // MARK: 1.6.0에서 넣고 빼기

    @Test("★ 옛 저장분에서 끌어 넣음 → 몇 번을 저장하고 읽어도 켜진 채 그 칸이다", arguments: oldSaves)
    func placedToolStays(_ saved: Saved) throws {
        let before = try Self.decode(saved.json)
        let position = ToolbarSlotPosition(page: 1, index: 4)
        let placed = try #require(before.toolbarEditorSlots().placing(.snippetSearch, at: position))
        var settings = before.withToolbarEditorSlots(placed)
        for _ in 0..<3 {
            #expect(!settings.disabledTools.contains(.snippetSearch))
            #expect(settings.effectiveToolSlots == placed)
            settings = try Self.resaved(settings)
        }
    }

    @Test("★ 넣었다가 뺌 → 다시 읽어도 꺼짐, 다른 칸은 그대로", arguments: oldSaves)
    func removedToolStaysOff(_ saved: Saved) throws {
        let before = try Self.decode(saved.json)
        let placed = try #require(before.toolbarEditorSlots().placing(.snippetSearch, at: ToolbarSlotPosition(page: 1, index: 4)))
        let on = try Self.resaved(before.withToolbarEditorSlots(placed))
        let off = try Self.resaved(on.withToolbarEditorSlots(on.toolbarEditorSlots().removing(.snippetSearch)))
        #expect(off.disabledTools.contains(.snippetSearch))
        #expect(Self.pages(off) == saved.pages)
    }

    @Test("1.6.0 저장분 문자열 — 켜 둔 것도 꺼 둔 것도 적힌 대로 읽는다")
    func knownSavesAreTrusted() throws {
        let order = #""toolOrder":["cursorLeft","cursorRight","clipboard","emoji","snippetSearch","dismiss","bibleSearch","oneHanded"]"#
        let on = try Self.decode("{\"disabledTools\":[\"bibleSearch\",\"oneHanded\"],\"secondPageTools\":[],\(order),\"toolSlots\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"snippetSearch\",\"dismiss\",\"\",\"\",\"\",\"\",\"\",\"\"],\(Self.flags)}")
        #expect(on.disabledTools == [.bibleSearch, .oneHanded])
        #expect(Self.pages(on) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .snippetSearch, .dismiss]])
        let off = try Self.decode("{\"disabledTools\":[\"bibleSearch\",\"oneHanded\",\"snippetSearch\"],\"secondPageTools\":[],\(order),\(Self.flags)}")
        #expect(off.disabledTools == [.bibleSearch, .oneHanded, .snippetSearch])
    }

    // MARK: 기본 순서로 되돌리기

    @Test("되돌리기는 켜고 끄기를 바꾸지 않는다 — 켜 두었으면 구절 찾기 자리 뒤, 일곱이면 내리기가 2페이지로")
    func resetOrder() throws {
        let off = try Self.resaved(Self.decode(Self.oldSaves[3].json).withDefaultToolOrder())
        #expect(off.disabledTools.contains(.snippetSearch))
        #expect(Self.pages(off) == Self.defaultPages)

        var on = off
        on.disabledTools = [.bibleSearch, .oneHanded]
        #expect(Self.pages(try Self.resaved(on.withDefaultToolOrder())) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .snippetSearch, .dismiss]])

        var both = off
        both.disabledTools = [.oneHanded]
        #expect(Self.pages(try Self.resaved(both.withDefaultToolOrder()))
            == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .snippetSearch], [.dismiss, nil, nil, nil, nil, nil]])
    }

    // MARK: 판이 오르내릴 때

    @Test("1.5.0이 1.6.0 저장분을 읽고 다시 저장한 것 — 이름이 지워졌으므로 꺼짐, 그 칸은 빈칸")
    func savedBackByV150() throws {
        // 1.6.0에서 채움글 찾기를 다섯째 칸에 넣은 저장분을 1.5.0 코드로 읽고 다시 저장해 뽑은 문자열
        let settings = try Self.decode("{\"disabledTools\":[\"bibleSearch\",\"oneHanded\"],\"secondPageTools\":[],\"toolOrder\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"bibleSearch\",\"oneHanded\"],\"toolSlots\":[\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"\",\"dismiss\",\"\",\"\",\"\",\"\",\"\",\"\"],\(Self.flags)}")
        #expect(settings.disabledTools == [.bibleSearch, .oneHanded, .snippetSearch])
        #expect(Self.pages(settings) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, nil, .dismiss]])
    }

    @Test("더 새 판의 모르는 이름이 섞여도 그 이름만 버린다 — 채움글 찾기는 자기 값대로")
    func futureNames() throws {
        let settings = try Self.decode("{\"disabledTools\":[\"bibleSearch\",\"futureTool\",\"oneHanded\"],\"secondPageTools\":[],\"toolOrder\":[\"cursorLeft\",\"cursorRight\",\"futureTool\",\"clipboard\",\"emoji\",\"bibleSearch\",\"snippetSearch\",\"oneHanded\",\"dismiss\"],\"toolSlots\":[\"snippetSearch\",\"futureTool\",\"cursorLeft\",\"cursorRight\",\"clipboard\",\"emoji\",\"dismiss\",\"\",\"\",\"\",\"\",\"\"],\(Self.flags)}")
        #expect(settings.disabledTools == [.bibleSearch, .oneHanded])
        #expect(Self.pages(settings) == [[.snippetSearch, nil, .cursorLeft, .cursorRight, .clipboard, .emoji], [.dismiss, nil, nil, nil, nil, nil]])
    }

    @Test("모르는 저장분인데 꺼짐 목록에 이미 있으면 두 번 넣지 않는다")
    func noDuplicate() throws {
        let settings = try Self.decode(#"{"disabledTools":["snippetSearch"],"secondPageTools":[],"toolOrder":["emoji","dismiss"]}"#)
        #expect(settings.disabledTools == [.snippetSearch])
    }

    // MARK: 도구 자체

    @Test("이름·저장 이름·아이콘·기본 자리")
    func toolBasics() {
        #expect(ToolbarTool.snippetSearch.rawValue == "snippetSearch", "저장 이름은 바꾸지 않는다")
        #expect(ToolbarTool.snippetSearch.displayName == "채움글 찾기")
        #expect(ToolbarTool.snippetSearch.symbolName == "text.magnifyingglass")
        #expect(ToolbarTool.allCases == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .snippetSearch, .oneHanded, .dismiss])
    }

    @Test("끼우기 — 구절 찾기 뒤 → 이모지 뒤 → 내리기 앞 → 맨 뒤, 이미 있으면 그대로")
    func insertionAnchors() {
        func insert(_ order: [ToolbarTool]) -> [ToolbarTool] { KeyboardSettings.insertingSnippetSearch(into: order) }
        #expect(insert(ToolbarTool.allCases.filter { $0 != .snippetSearch }) == ToolbarTool.allCases)
        #expect(insert([.bibleSearch, .emoji, .dismiss]) == [.bibleSearch, .snippetSearch, .emoji, .dismiss])
        #expect(insert([.emoji, .clipboard, .dismiss]) == [.emoji, .snippetSearch, .clipboard, .dismiss])
        #expect(insert([.clipboard, .dismiss]) == [.clipboard, .snippetSearch, .dismiss])
        #expect(insert([.clipboard]) == [.clipboard, .snippetSearch])
        #expect(insert([]) == [.snippetSearch])
        #expect(insert([.snippetSearch, .bibleSearch]) == [.snippetSearch, .bibleSearch])
    }

    @Test("비밀번호 칸에서만 접힌다 — 채움글을 꺼도 칸은 있다")
    func secureFieldHidesTool() {
        var settings = KeyboardSettings()
        settings.disabledTools = [.bibleSearch, .oneHanded]
        settings.snippetsEnabled = false
        #expect(settings.visibleTools(isSecureTextEntry: false, keypadPositionAvailable: true).contains(.snippetSearch))
        #expect(settings.visibleTools(isSecureTextEntry: nil, keypadPositionAvailable: false).contains(.snippetSearch))
        #expect(settings.toolPages(isSecureTextEntry: true, keypadPositionAvailable: true)
            == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
    }
}
