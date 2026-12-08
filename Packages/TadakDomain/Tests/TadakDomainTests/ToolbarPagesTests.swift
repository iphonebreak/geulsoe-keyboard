import Testing
import Foundation
@testable import TadakDomain

/// 툴바 2페이지 (v1.5.0, PDR `docs/v1.5.0/design-reviews/toolbar-pages.md`).
///
/// 저장: `toolOrder`(모든 도구의 한 줄 순서)는 그대로, `secondPageTools`(2페이지에 있는 도구 집합)를 더한다.
/// 2026-12-07 고정 칸 뒤로 이 둘은 칸 배치(`toolSlots`)가 없을 때 칸을 만드는 옛 구조다 — 칸·편집 시험은 `ToolbarSlotsTests`·`ToolbarEditorTests`.
/// 키보드는 `toolPages`(보이는 도구가 있는 페이지만, 페이지마다 6칸)를 부른다.
@Suite("툴바 2페이지")
struct ToolbarPagesTests {

    private func pages(
        _ settings: KeyboardSettings,
        fullAccess: Bool = true,
        oneHandedAvailable: Bool = true
    ) -> [[ToolbarTool?]] {
        settings.toolPages(hasFullAccess: fullAccess, isSecureTextEntry: false,
                           keypadPositionAvailable: oneHandedAvailable)
    }

    /// 한 손 키보드를 켠 사용자 — 기본은 꺼짐이라(2026-12-08 사장님 결정) 2페이지를 보려면 켠다. 구절 찾기는 기본대로 꺼짐
    private var oneHandedOn: KeyboardSettings {
        var settings = KeyboardSettings.default
        settings.disabledTools = [.bibleSearch]
        return settings
    }

    private func decode(_ json: String) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
    }

    // MARK: 저장

    @Test("★ 새 설치는 한 손 키보드가 툴바에 없다 — 2페이지가 없어 넘김도 없다 (2026-12-08 사장님 결정)")
    func defaultHasNoOneHanded() {
        let fresh = KeyboardSettings()
        // 구절 찾기도 기본 꺼짐(2026-12-08 사장님 결정 「기본적으로 도구에서는 빠져있도록 하자」)
        #expect(fresh.disabledTools == [.bibleSearch, .oneHanded])
        #expect(KeyboardSettings.defaultDisabledTools == [.bibleSearch, .oneHanded])
        let keyboard = pages(fresh)
        #expect(keyboard.count == 1)
        #expect(!keyboard.flatMap { $0 }.contains(.oneHanded))
        #expect(fresh.effectiveToolSlots.position(of: .oneHanded) == nil)
    }

    @Test("★ 1.4.x 저장분(1.5.0 저장 키 없음)은 한 손 키보드가 꺼짐으로 읽힌다 — 1페이지는 옛 순서 그대로", arguments: [
        #""disabledTools":[],"#, #""disabledTools":["emoji"],"#, ""
    ])
    func legacyReadsOneHandedOff(disabled: String) throws {
        let saved = try decode("""
        {\(disabled)"toolOrder":["dismiss","emoji","bibleSearch","cursorLeft","cursorRight","clipboard"],
         "toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true,"bibleSearchEnabled":true}
        """)
        #expect(saved.disabledTools.contains(.oneHanded))
        #expect(!saved.isOnToolbarInEditor(.oneHanded))
        #expect(saved.effectiveToolSlots.position(of: .oneHanded) == nil)
        let keyboard = pages(saved)
        #expect(keyboard == [[.dismiss, .emoji, .bibleSearch, .cursorLeft, .cursorRight, .clipboard]]
                || keyboard == [[.dismiss, .bibleSearch, .cursorLeft, .cursorRight, .clipboard, nil]])
        #expect(!keyboard.flatMap { $0 }.contains(.oneHanded))
    }

    @Test("1.4.x 저장분의 다른 꺼짐은 그대로 두고 한 손 키보드만 뒤에 더한다")
    func legacyKeepsOtherDisabled() throws {
        let saved = try decode(#"{"disabledTools":["emoji","clipboard"],"toolOrderMigratedV101":true}"#)
        // 구절 찾기 스위치가 꺼진(키 없음) 1.4.x 저장분이라 구절 찾기도 함께 빠진다
        #expect(saved.disabledTools == [.emoji, .clipboard, .bibleSearch, .oneHanded])
    }

    @Test("1.5.0 개발 빌드 저장분(2페이지 키가 있음)은 그대로 — 2페이지 한 손 키보드가 남는다")
    func devBuildSaveKeepsOneHanded() throws {
        let saved = try decode(#"{"disabledTools":[],"secondPageTools":["oneHanded"],"toolOrderMigratedV101":true}"#)
        #expect(!saved.disabledTools.contains(.oneHanded))
        #expect(pages(saved)[1] == [.oneHanded, nil, nil, nil, nil, nil])
        // 칸 배치(toolSlots)만 저장된 경우도 1.5.0 저장분이다
        let slotted = try decode(#"{"disabledTools":[],"toolSlots":["cursorLeft","","","","","","oneHanded","","","","",""]}"#)
        #expect(!slotted.disabledTools.contains(.oneHanded))
        #expect(pages(slotted)[1] == [.oneHanded, nil, nil, nil, nil, nil])
    }

    @Test("저장 왕복 — 2페이지 도구가 그대로 돌아온다")
    func roundTrip() throws {
        var settings = KeyboardSettings.default
        settings.secondPageTools = [.emoji, .oneHanded]
        let back = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(back.secondPageTools == [.emoji, .oneHanded])
        #expect(back == settings)
    }

    @Test("★ 모양이 틀린 값(배열이 아님)은 이 필드만 기본값 — 다른 설정은 그대로 읽힌다", arguments: [
        #""oneHanded""#, "3", #"{"a":1}"#, #"["emoji",3]"#
    ])
    func malformedShapeFallsBackOnlyThisField(raw: String) throws {
        let saved = try decode(#"{"secondPageTools":"# + raw + #","snippetsEnabled":false}"#)
        #expect(saved.secondPageTools == [.oneHanded])
        #expect(saved.snippetsEnabled == false)
    }

    @Test("모르는 값은 버리고 옛 'cursor'는 둘로 펼친다 — 설정 전체가 기본값으로 떨어지지 않는다")
    func lenientDecoding() throws {
        let saved = try decode(#"{"secondPageTools":["futureTool","cursor"],"snippetsEnabled":false}"#)
        #expect(saved.secondPageTools == [.cursorLeft, .cursorRight])
        #expect(saved.snippetsEnabled == false)
        // 빈 배열은 빈 2페이지다(기본값으로 바꾸지 않는다 — 사용자가 한 손 키보드를 1페이지로 옮긴 결과)
        #expect(try decode(#"{"secondPageTools":[]}"#).secondPageTools == [])
    }

    // MARK: 키보드 — 보이는 도구가 있는 페이지만(옛 구조에서 만든 칸)

    @Test("기본값 — 1페이지 다섯과 빈칸 한 페이지뿐(구절 찾기·한 손 키보드 꺼짐), 켜면 제 자리")
    func defaultPages() {
        #expect(pages(.default) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        // 구절 찾기를 툴바에 두면(꺼짐 목록에서 빼면) 기능 스위치와 무관하게 1페이지 제 칸에(2026-12-08)
        var bible = KeyboardSettings.default
        bible.disabledTools = [.oneHanded]
        #expect(pages(bible) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss]])
        // 한 손 키보드를 켜면 옛 구조(`defaultSecondPageTools`)대로 2페이지 첫 칸
        #expect(pages(oneHandedOn) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil],
                                       [.oneHanded, nil, nil, nil, nil, nil]])
    }

    @Test("★ 2페이지가 비면 넘김 없이 한 페이지 — 한 손 키보드를 못 쓰는 화면·끈 경우")
    func emptySecondPageIsDropped() {
        #expect(pages(oneHandedOn, oneHandedAvailable: false) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        var off = oneHandedOn
        off.disabledTools = [.bibleSearch, .oneHanded]
        #expect(pages(off).count == 1)
    }

    @Test("★ 옛 구조에서 2페이지가 넘치면 남은 도구는 1페이지 첫 빈칸으로")
    func overflowingSecondPage() {
        var settings = oneHandedOn
        settings.disabledTools = []
        settings.secondPageTools = ToolbarTool.allCases
        #expect(settings.effectiveToolSlots.pages[1] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .oneHanded])
        #expect(settings.effectiveToolSlots.pages[0] == [.dismiss, nil, nil, nil, nil, nil])
    }

    @Test("보이는 도구가 없으면 빈 배열")
    func noVisibleTools() {
        var settings = KeyboardSettings.default
        settings.disabledTools = ToolbarTool.allCases
        #expect(pages(settings).isEmpty)
    }

    @Test("★ 전체 접근이 없으면 클립보드 칸이 접혀도 2페이지는 구절 찾기·한 손 키보드로 남는다")
    func fullAccessFolds() {
        var settings = oneHandedOn
        settings.secondPageTools = [.clipboard, .bibleSearch, .oneHanded]
        settings.disabledTools = []
        #expect(pages(settings, fullAccess: false)
                == [[.cursorLeft, .cursorRight, .emoji, .dismiss, nil, nil], [.bibleSearch, .oneHanded, nil, nil, nil, nil]])
        #expect(pages(settings, fullAccess: true)
                == [[.cursorLeft, .cursorRight, .emoji, .dismiss, nil, nil], [.clipboard, .bibleSearch, .oneHanded, nil, nil, nil]])
    }

    @Test("기본 순서로 되돌리기 — 옛 구조도 기본값, 켜고 끄기는 그대로")
    func resetToDefault() {
        var settings = KeyboardSettings.default
        settings.toolOrder = [.dismiss, .oneHanded, .emoji, .clipboard, .cursorRight, .cursorLeft, .bibleSearch]
        settings.secondPageTools = [.emoji, .clipboard]
        settings.disabledTools = [.emoji]
        let reset = settings.withDefaultToolOrder()
        #expect(reset.toolOrder == ToolbarTool.allCases)
        #expect(reset.secondPageTools == [.oneHanded])
        #expect(reset.disabledTools == [.emoji])
    }

    @Test("★ 되돌리기 — 한 손 키보드가 꺼져 있으면 한 페이지, 켜 두었으면 2페이지 첫 칸(1페이지 여섯은 그대로)")
    func resetPlacesOneHanded() {
        var moved = KeyboardSettings.default
        moved.toolSlots = ToolbarSlots(pages: [[.dismiss, nil, .emoji], [.cursorLeft, .cursorRight, .clipboard]])
        #expect(pages(moved.withDefaultToolOrder()) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        var on = moved
        on.disabledTools = [.bibleSearch]
        on.toolSlots = ToolbarSlots(pages: [[.oneHanded, .dismiss, nil, .emoji], [.cursorLeft, .cursorRight, .clipboard]])
        let reset = on.withDefaultToolOrder()
        #expect(reset.disabledTools == [.bibleSearch])
        #expect(pages(reset) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil],
                                 [.oneHanded, nil, nil, nil, nil, nil]])
    }
}
