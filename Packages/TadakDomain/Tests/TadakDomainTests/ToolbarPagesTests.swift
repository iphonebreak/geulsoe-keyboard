import Testing
import Foundation
@testable import TadakDomain

/// 툴바 2페이지 (v1.5.0, PDR `docs/design-reviews/toolbar-pages.md`).
///
/// 저장: `toolOrder`(모든 도구의 한 줄 순서)는 그대로, `secondPageTools`(2페이지에 있는 도구 집합)를 더한다.
/// 키보드는 `toolPages`(보이는 도구가 있는 페이지만), 설정 앱 편집은 `toolsShownInOrderEditor(onSecondPage:)`·
/// `withEditedToolPages(first:second:)`·`withDefaultToolOrder()`를 부른다 — 시험이 그 함수를 직접 부른다.
@Suite("툴바 2페이지")
struct ToolbarPagesTests {

    private func pages(
        _ settings: KeyboardSettings,
        fullAccess: Bool = true,
        badge: Bool = false,
        oneHandedAvailable: Bool = true
    ) -> [[ToolbarTool]] {
        settings.toolPages(hasFullAccess: fullAccess, isSecureTextEntry: false,
                           hasBibleBadge: badge, keypadPositionAvailable: oneHandedAvailable)
    }

    private func decode(_ json: String) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
    }

    // MARK: 저장

    @Test("새 설치는 한 손 키보드만 2페이지에 있다")
    func defaultSecondPage() {
        #expect(KeyboardSettings.default.secondPageTools == [.oneHanded])
        #expect(KeyboardSettings.defaultSecondPageTools == [.oneHanded])
    }

    @Test("★ 키가 없는 옛 저장분 — 한 손 키보드는 2페이지, 1페이지는 옛 순서 그대로")
    func legacyGetsOneHandedOnSecondPage() throws {
        let saved = try decode("""
        {"toolOrder":["dismiss","emoji","bibleSearch","cursorLeft","cursorRight","clipboard"],
         "toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true,"bibleSearchEnabled":true}
        """)
        #expect(saved.secondPageTools == [.oneHanded])
        #expect(saved.toolsShownInOrderEditor(onSecondPage: false)
                == [.dismiss, .emoji, .bibleSearch, .cursorLeft, .cursorRight, .clipboard])
        #expect(saved.toolsShownInOrderEditor(onSecondPage: true) == [.oneHanded])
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

    // MARK: 키보드 — 보이는 도구가 있는 페이지만

    @Test("기본값 — 1페이지 다섯(구절 찾기 배지 없음) + 2페이지 한 손 키보드")
    func defaultPages() {
        #expect(pages(.default) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss], [.oneHanded]])
        // 구절 찾기 배지가 있으면 1페이지 제자리에
        var bible = KeyboardSettings.default
        bible.bibleSearchEnabled = true
        #expect(pages(bible, badge: true)
                == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss], [.oneHanded]])
    }

    @Test("★ 2페이지가 비면 넘김 없이 한 페이지 — 한 손 키보드를 못 쓰는 화면·끈 경우")
    func emptySecondPageIsDropped() {
        #expect(pages(.default, oneHandedAvailable: false) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss]])
        var off = KeyboardSettings.default
        off.disabledTools = [.oneHanded]
        #expect(pages(off).count == 1)
    }

    @Test("★ 1페이지가 비면 2페이지 도구가 한 페이지로 보인다")
    func emptyFirstPageIsDropped() {
        var settings = KeyboardSettings.default
        settings.secondPageTools = ToolbarTool.allCases
        #expect(pages(settings) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .oneHanded, .dismiss]])
    }

    @Test("보이는 도구가 없으면 빈 배열")
    func noVisibleTools() {
        var settings = KeyboardSettings.default
        settings.disabledTools = ToolbarTool.allCases
        #expect(pages(settings).isEmpty)
    }

    @Test("필터는 visibleTools와 같다 — 페이지는 나누기만 한다")
    func sameFilterAsVisibleTools() {
        var settings = KeyboardSettings.default
        settings.secondPageTools = [.clipboard, .bibleSearch, .oneHanded]
        settings.bibleSearchEnabled = true
        for fullAccess in [true, false] {
            for badge in [true, false] {
                for available in [true, false] {
                    let flat = settings.visibleTools(hasFullAccess: fullAccess, isSecureTextEntry: false,
                                                     hasBibleBadge: badge, keypadPositionAvailable: available)
                    let paged = pages(settings, fullAccess: fullAccess, badge: badge, oneHandedAvailable: available)
                    #expect(Set(paged.flatMap { $0 }) == Set(flat))
                    #expect(paged.flatMap { $0 }.count == flat.count)
                    #expect(paged.allSatisfy { !$0.isEmpty })
                    // 페이지 안 순서는 저장 순서
                    for page in paged { #expect(page == flat.filter(page.contains)) }
                }
            }
        }
        // 전체 접근이 없으면 클립보드가 빠져도 2페이지는 구절 찾기 배지·한 손 키보드로 남는다
        #expect(pages(settings, fullAccess: false, badge: true)
                == [[.cursorLeft, .cursorRight, .emoji, .dismiss], [.bibleSearch, .oneHanded]])
    }

    // MARK: 설정 앱 편집

    @Test("편집 스트립 — 페이지마다 보이는 도구(꺼진 구절 찾기는 숨김)")
    func editorLists() {
        let settings = KeyboardSettings.default
        #expect(settings.toolsShownInOrderEditor(onSecondPage: false)
                == [.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss])
        #expect(settings.toolsShownInOrderEditor(onSecondPage: true) == [.oneHanded])
        // 꺼진 도구는 편집 스트립에 남는다(거기서 다시 켠다)
        var off = settings
        off.disabledTools = [.emoji, .oneHanded]
        #expect(off.toolsShownInOrderEditor(onSecondPage: false).contains(.emoji))
        #expect(off.toolsShownInOrderEditor(onSecondPage: true) == [.oneHanded])
    }

    @Test("★ 1페이지 도구를 2페이지로 옮긴다")
    func moveToSecondPage() {
        let settings = KeyboardSettings.default
        let edited = settings.withEditedToolPages(
            first: [.cursorLeft, .cursorRight, .clipboard, .dismiss],
            second: [.emoji, .oneHanded]
        )
        #expect(edited.toolsShownInOrderEditor(onSecondPage: false) == [.cursorLeft, .cursorRight, .clipboard, .dismiss])
        #expect(edited.toolsShownInOrderEditor(onSecondPage: true) == [.emoji, .oneHanded])
        #expect(pages(edited) == [[.cursorLeft, .cursorRight, .clipboard, .dismiss], [.emoji, .oneHanded]])
        // 원본은 그대로다(새 값을 돌려준다)
        #expect(settings == .default)
    }

    @Test("★ 2페이지를 비우면 키보드 넘김이 사라진다")
    func moveAllToFirstPage() {
        let edited = KeyboardSettings.default.withEditedToolPages(
            first: [.oneHanded, .cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss],
            second: []
        )
        #expect(edited.secondPageTools.isEmpty)
        #expect(pages(edited) == [[.oneHanded, .cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss]])
    }

    @Test("★ 꺼져 숨은 구절 찾기는 자리 번호와 페이지를 지킨다")
    func hiddenBibleSearchKeepsPlaceAndPage() {
        // 1페이지에 숨어 있던 경우
        let onFirst = KeyboardSettings.default.withEditedToolPages(
            first: [.cursorLeft, .cursorRight, .clipboard, .emoji],
            second: [.dismiss, .oneHanded]
        )
        #expect(onFirst.toolOrder == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss, .oneHanded])
        #expect(!onFirst.secondPageTools.contains(.bibleSearch))
        var shown = onFirst
        shown.bibleSearchEnabled = true
        #expect(shown.toolsShownInOrderEditor(onSecondPage: false)
                == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch])

        // 2페이지에 숨어 있던 경우 — 편집 뒤에도 2페이지
        var onSecond = KeyboardSettings.default
        onSecond.secondPageTools = [.bibleSearch, .oneHanded]
        let edited = onSecond.withEditedToolPages(
            first: [.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss],
            second: [.oneHanded]
        )
        #expect(edited.secondPageTools.contains(.bibleSearch))
        #expect(edited.secondPageTools.contains(.oneHanded))
    }

    @Test("2페이지 목록은 저장 순서로 정규화된다 — 같은 배치면 같은 값(불필요한 저장 없음)")
    func secondPageNormalized() {
        let a = KeyboardSettings.default.withEditedToolPages(
            first: [.cursorLeft, .cursorRight, .dismiss], second: [.oneHanded, .emoji, .clipboard])
        #expect(a.secondPageTools == [.oneHanded, .emoji, .clipboard])
        let same = a.withEditedToolPages(
            first: [.cursorLeft, .cursorRight, .dismiss], second: [.oneHanded, .emoji, .clipboard])
        #expect(same == a)
    }

    @Test("기본 순서로 되돌리기 — 두 페이지 모두, 켜고 끄기는 그대로")
    func resetToDefault() {
        var settings = KeyboardSettings.default.withEditedToolPages(
            first: [.dismiss, .oneHanded], second: [.emoji, .clipboard, .cursorRight, .cursorLeft])
        settings.disabledTools = [.emoji]
        let reset = settings.withDefaultToolOrder()
        #expect(reset.toolOrder == ToolbarTool.allCases)
        #expect(reset.secondPageTools == [.oneHanded])
        #expect(reset.disabledTools == [.emoji])
    }
}
