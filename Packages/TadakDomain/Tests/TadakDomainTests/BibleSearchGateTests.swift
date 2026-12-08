import Foundation
import Testing
@testable import TadakDomain

/// 성경 검색 **합성 게이트**의 진리표 — 계획서 4절 수용 기준.
///
/// ## ★ 복제식을 지웠다 (2026-09-21, 검증자 2절)
///
/// 예전에는 이 파일이 조립 지점의 식을 **복제해서** 돌렸다. 그래서
/// *"프로덕션을 고쳐도 테스트가 전부 통과한다"* — 단언 12개 중 프로덕션 논리를 지키는 것이
/// **0개**였다. 익스텐션 타깃이 `swift test`에 안 닿는다는 한계 때문이었다.
///
/// 이제 식이 `KeyboardSettings.allowsBibleSearch(isSecureTextEntry:)`에 있고
/// **조립 지점과 이 테스트가 같은 함수를 부른다.** 복제식은 한 줄도 없다.
///
/// ## ★ 16조합이 아니라 24조합이다
///
/// `isSecureTextEntry`는 `Bool?`이고 프로덕션은 **nil을 「secure 아님」으로** 본다.
/// 예전 테스트의 `secure: Bool`에는 nil이 없어 **그 경로가 비어 있었다**(검증자 지적).
/// nil·true·false 셋을 다 돌려 2 × 2 × 2 × 3 = **24조합**이 된다.
@Suite("성경 검색 합성 게이트")
struct BibleSearchGateTests {

    /// ★ 프로덕션 함수를 **그대로** 부른다 — 복제식이 아니다.
    private func canSearchBible(_ settings: KeyboardSettings, secure: Bool?) -> Bool {
        settings.allowsBibleSearch(isSecureTextEntry: secure)
    }

    private func settings(bible: Bool, snippets: Bool, biblePack: Bool) -> KeyboardSettings {
        KeyboardSettings(
            snippetsEnabled: snippets,
            disabledSnippetPacks: biblePack ? [] : [SnippetPack.bible],
            bibleSearchEnabled: bible
        )
    }

    /// secure의 세 값. **nil이 여기 있는 것이 핵심이다.**
    private static let secureCases: [Bool?] = [nil, false, true]

    // MARK: - ★ 24조합 전부 (nil 포함)

    @Test(
        "★ 넷이 모두 참인 조합에서만 검색이 돈다 — secure는 nil·false·true 셋 다",
        arguments: [false, true], [false, true]
    )
    func truthTable(bible: Bool, snippets: Bool) {
        for biblePack in [false, true] {
            for secure in Self.secureCases {
                // nil은 「secure 아님」이다 — 모르면 막지 않는다
                let expected = bible && snippets && biblePack && secure != true
                let actual = canSearchBible(
                    settings(bible: bible, snippets: snippets, biblePack: biblePack),
                    secure: secure
                )
                #expect(
                    actual == expected,
                    "bible=\(bible) snippets=\(snippets) pack=\(biblePack) secure=\(String(describing: secure))"
                )
            }
        }
    }

    @Test("24조합 중 참은 정확히 둘이다 — secure가 nil일 때와 false일 때")
    func exactlyTwoTrueCombinations() {
        var trueCount = 0
        var total = 0
        for bible in [false, true] {
            for snippets in [false, true] {
                for biblePack in [false, true] {
                    for secure in Self.secureCases {
                        total += 1
                        if canSearchBible(
                            settings(bible: bible, snippets: snippets, biblePack: biblePack),
                            secure: secure
                        ) { trueCount += 1 }
                    }
                }
            }
        }
        #expect(total == 24)
        #expect(trueCount == 2)
    }

    /// ★ 검증자가 짚은 빈 경로 — 프로덕션은 `!= true`라 **nil이 통과**한다.
    @Test("★ secure가 nil이면 「secure 아님」으로 본다 — 모르면 막지 않는다")
    func nilSecureIsTreatedAsNotSecure() {
        let all = settings(bible: true, snippets: true, biblePack: true)
        #expect(canSearchBible(all, secure: nil))
        #expect(canSearchBible(all, secure: false))
        #expect(!canSearchBible(all, secure: true))
    }

    // MARK: - 게이트 하나씩 꺼 본다

    @Test("게이트 하나만 꺼도 검색이 멈춘다", arguments: ["bible", "snippets", "pack", "secure"])
    func anySingleGateStopsSearch(which: String) {
        let all = settings(
            bible: which != "bible",
            snippets: which != "snippets",
            biblePack: which != "pack"
        )
        #expect(!canSearchBible(all, secure: which == "secure" ? true : nil))
    }

    // MARK: - ★ 기본값은 꺼짐 (사용자 결정 2026-09-19)

    @Test("★ 기본값이 꺼짐이다")
    func defaultIsOff() {
        #expect(KeyboardSettings.default.bibleSearchEnabled == false)
        #expect(!canSearchBible(.default, secure: nil))
    }

    /// ★ 옵트아웃 함정을 피했는지 — `ToolbarTool` 케이스로 만들었다면 구 저장분에서 **켜짐**이 된다.
    @Test("★ 구 저장분은 꺼짐으로 읽힌다 — 마이그레이션 플래그가 필요 없다")
    func legacyPayloadDecodesOff() throws {
        // 이 키가 아예 없는 저장분 (v1.0.1까지의 모든 사용자)
        let legacy = Data(#"{"snippetsEnabled":true,"disabledSnippetPacks":[]}"#.utf8)
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: legacy)

        #expect(decoded.bibleSearchEnabled == false)
        #expect(!canSearchBible(decoded, secure: nil))
    }

    /// ★ 스위치가 **채움글 > 성경 팩 상세**로 옮겨 가면서 생긴 물음 (2026-09-21).
    ///
    /// 「이 팩 사용」을 끄면 단어로 구절 찾기도 함께 꺼진다(합성 게이트). 그런데 팩을 다시 켰을 때
    /// 사용자가 켜 뒀던 단어로 구절 찾기가 **살아 있어야** 한다 — 안 그러면 팩을 잠깐 껐다 켠 것만으로
    /// 설정이 조용히 초기화된다.
    ///
    /// 설정 화면의 「이 팩 사용」 바인딩은 `disabledSnippetPacks`만 건드린다
    /// (`SnippetSettingsView.enabledBinding`). `bibleSearchEnabled`는 **독립 Bool**이라 보존된다.
    @Test("★ 성경 팩을 껐다 켜도 단어로 구절 찾기 값이 보존된다")
    func packToggleKeepsBibleSearchValue() {
        var settings = KeyboardSettings.default
        settings.bibleSearchEnabled = true
        #expect(canSearchBible(settings, secure: nil))

        // 팩 끄기 — 설정 화면이 하는 것과 같은 조작
        settings.disabledSnippetPacks.append(SnippetPack.bible)
        #expect(!canSearchBible(settings, secure: nil))   // 함께 꺼진다
        #expect(settings.bibleSearchEnabled)                // ★ 값은 남아 있다

        // 다시 켜기
        settings.disabledSnippetPacks.removeAll { $0 == SnippetPack.bible }
        #expect(canSearchBible(settings, secure: nil))    // ★ 그대로 돌아온다
    }

    @Test("저장했다 읽으면 값이 남는다")
    func roundTrips() throws {
        var settings = KeyboardSettings.default
        settings.bibleSearchEnabled = true
        let decoded = try JSONDecoder().decode(
            KeyboardSettings.self, from: JSONEncoder().encode(settings)
        )
        #expect(decoded.bibleSearchEnabled)
    }
}
/// ★ 툴바 도구 행에 구절 찾기 칸이 언제 생기고 사라지나 — **2026-12-08 개정: 기능 스위치와 떼었다**.
///
/// 사장님 원문(2026-12-08): 「구절 찾기도 툴바에서 항상 보이게 하자 / 툴바에서 누르고 기능이 꺼져 있는경우 켜달라고 내용에 보이도록 하자 /
/// 기본적으로 도구에서는 빠져있도록 하자」. 그래서 칸은 **다른 도구처럼 `disabledTools`가** 정하고, 기능 스위치(채움글 > 성경)·성경 팩·채움글은
/// 칸에 영향이 없다 — 꺼져 있으면 누를 때 꺼짐 판이 열린다(`BibleSearchToolTap`). **비밀번호 칸에서만 접힌다.**
///
/// **프로덕션 함수(`KeyboardSettings.visibleTools`)를 직접 부른다** — 식을 복제하지 않는다.
@Suite("툴바 도구 — 구절 찾기 칸")
struct BibleSearchToolSlotTests {

    /// 구절 찾기를 툴바에 둔 사용자(기능 스위치는 기본 꺼짐 그대로) — 한 손 키보드는 기본대로 꺼짐
    private var placed: KeyboardSettings {
        var s = KeyboardSettings()
        s.disabledTools = [.oneHanded]
        return s
    }

    private func tools(_ s: KeyboardSettings, fullAccess: Bool = true, secure: Bool? = false) -> [ToolbarTool] {
        s.visibleTools(hasFullAccess: fullAccess, isSecureTextEntry: secure, keypadPositionAvailable: false)
    }

    @Test("★ 새 설치는 툴바에 없다 — 기본 꺼짐(defaultDisabledTools), 1페이지는 다섯과 빈칸 하나")
    func absentByDefault() {
        let fresh = KeyboardSettings()
        #expect(KeyboardSettings.defaultDisabledTools.contains(.bibleSearch))
        #expect(fresh.disabledTools.contains(.bibleSearch))
        #expect(!tools(fresh).contains(.bibleSearch))
        #expect(fresh.toolPages(hasFullAccess: true, isSecureTextEntry: false, keypadPositionAvailable: true)
                == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        // 기능 스위치를 켜도 칸은 생기지 않는다 — 칸은 툴바 편집이 정한다
        var switchOn = fresh
        switchOn.bibleSearchEnabled = true
        #expect(!tools(switchOn).contains(.bibleSearch))
    }

    @Test("★ 툴바에 두면 기능이 꺼져 있어도 칸이 있다 — 스위치·채움글·성경 팩 무관")
    func placedShowsEvenWhenFeatureOff() {
        #expect(placed.bibleSearchEnabled == false)
        #expect(tools(placed) == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        var noSnippets = placed; noSnippets.snippetsEnabled = false
        var noPack = placed; noPack.disabledSnippetPacks = [SnippetPack.bible]
        var switchOn = placed; switchOn.bibleSearchEnabled = true
        for s in [noSnippets, noPack, switchOn] {
            #expect(tools(s).contains(.bibleSearch))
        }
    }

    @Test("★ 비밀번호 칸에서만 칸이 접힌다 — nil은 「secure 아님」")
    func secureFieldFoldsSlot() {
        var on = placed
        on.bibleSearchEnabled = true
        for s in [placed, on] {
            #expect(!tools(s, secure: true).contains(.bibleSearch))
            #expect(tools(s, secure: nil).contains(.bibleSearch))
            // 접혀 당겨진다 — 내리기가 한 칸 앞으로, 끝에 빈칸
            #expect(s.toolPages(hasFullAccess: true, isSecureTextEntry: true, keypadPositionAvailable: false)
                    == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        }
    }

    @Test("★ 툴바에서 빼면(disabledTools) 기능이 켜져 있어도 칸이 없다")
    func removedHidesEvenWhenFeatureOn() {
        var on = KeyboardSettings()
        on.bibleSearchEnabled = true
        on.disabledTools = [.bibleSearch, .oneHanded]
        #expect(!tools(on).contains(.bibleSearch))
    }

    @Test("★ 전체 접근이 꺼져도 구절 찾기 칸은 남는다 — 사라지는 것은 클립보드뿐")
    func slotSurvivesWithoutFullAccess() {
        #expect(tools(placed, fullAccess: false) == [.cursorLeft, .cursorRight, .emoji, .bibleSearch, .dismiss])
    }

    @Test("사용자가 옮긴 자리를 그대로 쓴다 — 필터는 순서를 바꾸지 않는다")
    func honoursUserOrder() {
        var moved = placed
        moved.toolOrder = [.bibleSearch, .dismiss, .emoji, .clipboard, .cursorLeft, .cursorRight]
        #expect(tools(moved) == moved.toolOrder)
    }

    @Test("끈 도구는 그대로 빠진다 — 구절 찾기도 같은 규칙")
    func disabledToolsStillApply() {
        var s = placed
        s.disabledTools = [.clipboard, .emoji, .oneHanded]
        #expect(tools(s) == [.cursorLeft, .cursorRight, .bibleSearch, .dismiss])
    }
}

/// ★ 1.4.x 저장분 이관 — 1.4.x에서 툴바에 도구가 보이던 사용자만 도구를 지킨다(2026-12-08 사장님 답).
///
/// 1.4.x 저장분 = 1.5.0 툴바 키(`secondPageTools`·`toolSlots`)가 **둘 다 없는** 저장분(한 손 키보드 이관과 같은 판정).
/// 1.4.x 칸을 정하던 합성 게이트(스위치 ∧ 채움글 ∧ 성경 팩)가 열려 있었으면 툴바에 남기고(그 판에서 `disabledTools`의 `bibleSearch`는 무시되던 값이라 지운다),
/// 닫혀 있었으면 `disabledTools`에 더한다. 한 번 저장하면 키가 생겨 다시 걸리지 않는다.
@Suite("구절 찾기 도구 — 1.4.x 저장분 이관")
struct BibleSearchToolMigrationTests {

    private func decode(_ json: String) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
    }

    private func pageOne(_ s: KeyboardSettings) -> [ToolbarTool?] {
        s.toolPages(hasFullAccess: true, isSecureTextEntry: false, keypadPositionAvailable: true).first ?? []
    }

    @Test("★ 스위치가 켜져 있던 1.4.x 사용자 — 도구가 제 자리에 남는다", arguments: [
        #""disabledTools":[],"#, #""disabledTools":["bibleSearch"],"#, ""
    ])
    func legacyOnKeepsTool(disabled: String) throws {
        let saved = try decode("""
        {\(disabled)"toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true,"bibleSearchEnabled":true}
        """)
        #expect(!saved.disabledTools.contains(.bibleSearch))
        #expect(pageOne(saved) == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
    }

    @Test("★ 스위치가 꺼져 있던 1.4.x 사용자(키 없음 포함) — 도구가 툴바에서 빠진다", arguments: [
        #""bibleSearchEnabled":false,"#, ""
    ])
    func legacyOffRemovesTool(flag: String) throws {
        let saved = try decode("""
        {\(flag)"disabledTools":["emoji"],"toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true}
        """)
        #expect(saved.disabledTools == [.emoji, .bibleSearch, .oneHanded])
        #expect(pageOne(saved) == [.cursorLeft, .cursorRight, .clipboard, .dismiss, nil, nil])
        // 설정 앱에서는 아래 목록에 그대로 있다(흐리지 않음) — 놓으면 다시 들어온다
        #expect(saved.toolbarEditorPalette().contains(.bibleSearch))
        #expect(!saved.isOnToolbarInEditor(.bibleSearch))
    }

    /// 1.4.x 칸은 합성 게이트(스위치 ∧ 채움글 ∧ 성경 팩)가 정했다 — 스위치만 켜고 채움글이나 성경 팩을 꺼 둔 사용자는
    /// 1.4.x에서 칸을 본 적이 없으니 업데이트 뒤에도 새 아이콘이 생기지 않아야 한다.
    @Test("★ 스위치는 켰지만 채움글이나 성경 팩이 꺼진 1.4.x 사용자 — 칸이 없었으니 빠진다", arguments: [
        #""snippetsEnabled":false,"#, #""disabledSnippetPacks":["bible"],"#
    ])
    func legacyGateClosedRemovesTool(gateOff: String) throws {
        let saved = try decode("""
        {\(gateOff)"disabledTools":[],"toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true,"bibleSearchEnabled":true}
        """)
        #expect(saved.disabledTools == [.bibleSearch, .oneHanded])
        #expect(!pageOne(saved).contains(.bibleSearch))
    }

    @Test("★ 저장한 뒤에는 다시 걸리지 않는다 — 꺼진 사용자가 다시 넣은 도구를 되빼지 않는다")
    func migrationDoesNotRetrigger() throws {
        let legacy = try decode(#"{"toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true}"#)
        #expect(legacy.disabledTools.contains(.bibleSearch))
        // 설정 앱에서 1페이지 빈칸에 넣고 저장
        let readded = legacy.withToolbarEditorSlots(
            try #require(legacy.toolbarEditorSlots().placing(.bibleSearch, at: ToolbarSlotPosition(page: 0, index: 5))))
        #expect(!readded.disabledTools.contains(.bibleSearch))
        let back = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(readded))
        #expect(!back.disabledTools.contains(.bibleSearch))
        #expect(pageOne(back)[5] == .bibleSearch)
        // 편집 없이 다시 저장만 해도(키가 생긴다) 스위치를 켠 뒤 빼 둔 상태가 유지된다
        var removed = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(legacy))
        removed.bibleSearchEnabled = true
        let again = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(removed))
        #expect(again.disabledTools.contains(.bibleSearch), "1.5.0 저장분이라 스위치로 되살아나지 않는다")
    }

    @Test("1.5.0 개발 빌드 저장분(툴바 키 있음)은 그대로 읽는다 — 스위치가 꺼져 있어도 꺼짐 목록에 없으면 툴바에 있다")
    func devBuildSaveUntouched() throws {
        let saved = try decode(#"{"disabledTools":["oneHanded"],"secondPageTools":["oneHanded"],"bibleSearchEnabled":false,"toolOrderMigratedV101":true}"#)
        #expect(saved.disabledTools == [.oneHanded])
        #expect(pageOne(saved).contains(.bibleSearch))
    }
}

/// ★ 설정 앱 도구 편집 — 구절 찾기가 다른 도구와 같다(2026-12-08 개정).
///
/// 예전(2026-09-22~)에는 기능이 꺼져 있으면 목록·미리보기에서 아예 빠졌고, 줄 밖으로 끌어내도 빠지지 않았다(제자리 + 토스트).
/// 이제 **아래 목록에 늘 있고, 미리보기에서 접히지 않으며, 끌어내면 빠진다.**
@Suite("설정 앱 도구 편집 — 구절 찾기")
struct BibleSearchToolEditorTests {

    @Test("★ 아래 목록에 늘 있다 — 기능 스위치와 무관")
    func paletteAlwaysHasBible() {
        var s = KeyboardSettings()
        #expect(s.toolbarEditorPalette() == ToolbarTool.allCases)
        s.bibleSearchEnabled = true
        #expect(s.toolbarEditorPalette() == ToolbarTool.allCases)
    }

    @Test("★ 툴바에 있는가는 disabledTools만 본다")
    func onToolbarFollowsDisabledTools() {
        var s = KeyboardSettings()
        #expect(!s.isOnToolbarInEditor(.bibleSearch))
        s.bibleSearchEnabled = true
        #expect(!s.isOnToolbarInEditor(.bibleSearch), "스위치는 툴바 자리와 무관")
        s.disabledTools = [.oneHanded]
        s.bibleSearchEnabled = false
        #expect(s.isOnToolbarInEditor(.bibleSearch))
    }

    @Test("★ 미리보기에서 접히지 않는다 — 기능이 꺼져 있어도 제 칸에 보인다")
    func previewNeverFolds() {
        var s = KeyboardSettings()
        s.disabledTools = [.oneHanded]
        #expect(s.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
    }

    @Test("★ 끌어내면 빠진다 — 툴바 아이콘을 줄 밖에 놓으면 빼기, 저장하면 꺼짐 목록에")
    func dragOutRemoves() throws {
        var s = KeyboardSettings()
        s.disabledTools = [.oneHanded]
        let saved = s.toolbarEditorSlots()
        let drop = ToolbarPageEditorLayout.drop(source: .toolbar, tool: .bibleSearch, x: 100, y: 200, page: 0,
                                                in: saved, stripWidth: 343, stripHeight: 56)
        #expect(drop == .remove)
        let edited = s.withToolbarEditorSlots(saved.applying(drop, to: .bibleSearch))
        #expect(edited.disabledTools == [.oneHanded, .bibleSearch])
        #expect(!edited.visibleTools(hasFullAccess: true, isSecureTextEntry: false, keypadPositionAvailable: true)
            .contains(.bibleSearch))
        #expect(edited.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, nil, .dismiss])
    }

    @Test("★ 끌어 넣으면 들어온다 — 목록 도구를 줄 위에 놓으면 그 칸, 저장하면 꺼짐 목록에서 빠지고 키보드에 보인다")
    func dragInPlaces() throws {
        let s = KeyboardSettings()   // 구절 찾기·한 손 키보드 꺼짐
        let saved = s.toolbarEditorSlots()
        let x = ToolbarPageEditorLayout.cellCenterX(index: 5, cellWidth: ToolbarPageEditorLayout.cellWidth(stripWidth: 343),
                                                    stripWidth: 343)
        let drop = ToolbarPageEditorLayout.drop(source: .palette, tool: .bibleSearch, x: x, y: 20, page: 0,
                                                in: saved, stripWidth: 343, stripHeight: 56)
        #expect(drop == .slot(ToolbarSlotPosition(page: 0, index: 5)))
        let edited = s.withToolbarEditorSlots(saved.applying(drop, to: .bibleSearch))
        #expect(edited.disabledTools == [.oneHanded])
        #expect(edited.bibleSearchEnabled == false, "기능 스위치는 건드리지 않는다")
        #expect(edited.toolPages(hasFullAccess: true, isSecureTextEntry: false, keypadPositionAvailable: true)[0]
                == [.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, .bibleSearch])
    }

    // MARK: - 이름

    @Test("★ 도구 이름이 「단어로 구절 찾기」다 — 설정 토글 제목과 같은 문자열")
    func displayNameIsRenamed() {
        #expect(ToolbarTool.bibleSearch.displayName == "단어로 구절 찾기")
        // 「구절 찾기」 단독은 주소로 찾는 단축어와 구분이 안 됐다 — 정체는 「단어로」다
        #expect(ToolbarTool.bibleSearch.displayName.hasPrefix("단어로"))
        #expect(ToolbarTool.bibleSearch.symbolName == "book")
    }
}
