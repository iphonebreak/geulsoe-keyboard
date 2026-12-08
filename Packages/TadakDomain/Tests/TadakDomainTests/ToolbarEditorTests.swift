import Foundation
import Testing
@testable import TadakDomain

/// 설정 앱 도구 편집 — 네이버식 고정 칸(v1.5.0, 2026-12-07 사장님 결정, PDR `toolbar-pages.md` 「네이버식 고정 칸」).
///
/// 위 미리보기는 칸 배치(`toolbarEditorSlots` — 꺼진 구절 찾기만 접음), 아래 목록은 모든 도구(`toolbarEditorPalette`).
/// 넣기·옮기기·빼기는 칸 배치를 고쳐 `withToolbarEditorSlots` 하나로 저장한다 — 앱 화면이 부르는 바로 그 함수다.
@Suite("설정 앱 도구 편집 — 고정 칸 넣고 빼기")
struct ToolbarEditorTests {

    private typealias Position = ToolbarSlotPosition

    /// 기본 — 1페이지 [◀ ▶ 클립 이모지 (구절 찾기) 내리기], 2페이지 비어 있음(한 손 키보드 기본 꺼짐 — 2026-12-08 사장님 결정)
    private let base = KeyboardSettings.default

    /// 한 손 키보드를 켜 2페이지 첫 칸에 둔 사용자 — 2페이지에서 옮기는 시험용
    private var twoPages: KeyboardSettings {
        var settings = base
        settings.disabledTools = []
        return settings
    }

    private func keyboardPages(_ settings: KeyboardSettings) -> [[ToolbarTool?]] {
        settings.toolPages(hasFullAccess: true, isSecureTextEntry: false,
                           keypadPositionAvailable: true)
    }

    private func edit(_ settings: KeyboardSettings, _ change: (ToolbarSlots) -> ToolbarSlots?) throws -> KeyboardSettings {
        settings.withToolbarEditorSlots(try #require(change(settings.toolbarEditorSlots())))
    }

    // MARK: 보이는 것

    @Test("미리보기 — 꺼진 구절 찾기 칸은 접히고, 꺼진 도구는 칸이 없다")
    func previewSlots() {
        #expect(base.toolbarEditorSlots().pages == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil],
                                                    [nil, nil, nil, nil, nil, nil]])
        #expect(twoPages.toolbarEditorSlots().pages[1] == [.oneHanded, nil, nil, nil, nil, nil])
        var off = base
        off.disabledTools = [.emoji]
        #expect(off.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, .dismiss, nil, nil])
    }

    @Test("구절 찾기가 켜져 있으면 미리보기 제 칸에 보인다")
    func previewShowsBibleWhenOn() {
        var on = base
        on.bibleSearchEnabled = true
        #expect(on.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
    }

    @Test("목록은 저장 순서와 무관하게 늘 같은 순서 — 구절 찾기는 켜졌을 때만")
    func palette() {
        var moved = base
        moved.toolSlots = ToolbarSlots(pages: [[.dismiss, nil, .emoji], [.cursorLeft]])
        #expect(moved.toolbarEditorPalette() == ToolbarTool.allCases.filter { $0 != .bibleSearch })
        moved.bibleSearchEnabled = true
        #expect(moved.toolbarEditorPalette() == ToolbarTool.allCases)
    }

    @Test("툴바에 있는가 — 끌 수 있는 도구는 disabledTools, 구절 찾기는 채움글 > 성경 스위치")
    func isOnToolbar() {
        var settings = base
        settings.disabledTools = [.clipboard]
        #expect(!settings.isOnToolbarInEditor(.clipboard))
        #expect(settings.isOnToolbarInEditor(.emoji))
        #expect(!settings.isOnToolbarInEditor(.bibleSearch))
        settings.bibleSearchEnabled = true
        #expect(settings.isOnToolbarInEditor(.bibleSearch))
    }

    @Test("★ 기본 — 한 손 키보드는 아래 목록에 있고 툴바에는 없다(흐리지 않음)")
    func oneHandedInPaletteByDefault() {
        #expect(base.toolbarEditorPalette().contains(.oneHanded))
        #expect(!base.isOnToolbarInEditor(.oneHanded))
        #expect(base.toolbarEditorSlots().position(of: .oneHanded) == nil)
    }

    @Test("★ 목록의 한 손 키보드를 칸에 놓으면 저장 뒤 키보드 툴바에 나온다", arguments: [
        ToolbarSlotPosition(page: 0, index: 5), ToolbarSlotPosition(page: 1, index: 0)
    ])
    func placeOneHanded(at slot: ToolbarSlotPosition) throws {
        let edited = try edit(base) { $0.placing(.oneHanded, at: slot) }
        #expect(!edited.disabledTools.contains(.oneHanded))
        #expect(edited.isOnToolbarInEditor(.oneHanded))
        #expect(edited.toolbarEditorSlots()[slot] == .oneHanded)
        // 저장 왕복 뒤에도 그 칸 — 1.5.0 키가 있어 꺼짐으로 다시 읽히지 않는다
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(edited))
        #expect(decoded.disabledTools == edited.disabledTools)
        #expect(keyboardPages(decoded)[slot.page][slot.index] == .oneHanded)
        // 한 손 키보드를 못 쓰는 화면에서는 지금 규칙대로 접힌다
        let narrow = decoded.toolPages(hasFullAccess: true, isSecureTextEntry: false, keypadPositionAvailable: false)
        #expect(!narrow.flatMap { $0 }.contains(.oneHanded))
    }

    // MARK: 빼기·넣기·옮기기

    @Test("★ 빼기 — 꺼지고(disabledTools) 그 칸은 빈칸으로 남는다, 키보드도 같은 칸")
    func remove() throws {
        let edited = try edit(base) { $0.removing(.emoji) }
        #expect(edited.disabledTools == [.oneHanded, .emoji])
        #expect(edited.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, nil, .dismiss, nil])
        #expect(keyboardPages(edited)[0] == [.cursorLeft, .cursorRight, .clipboard, nil, .dismiss, nil])
    }

    @Test("★ 빈칸에 넣기 — 켜지고 그 칸에 보인다(사용자가 비운 칸은 그대로)")
    func placeOnBlank() throws {
        var off = base
        off.disabledTools = [.emoji]
        let edited = try edit(off) { $0.placing(.emoji, at: Position(page: 0, index: 5)) }
        #expect(edited.disabledTools.isEmpty)
        #expect(edited.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, .dismiss, nil, .emoji])
        #expect(keyboardPages(edited)[0] == [.cursorLeft, .cursorRight, .clipboard, .dismiss, nil, .emoji])
    }

    @Test("★ 차 있는 칸에 넣기 — 뒤 도구가 빈칸까지 밀린다")
    func placePushes() throws {
        var off = base
        off.disabledTools = [.emoji]
        let edited = try edit(off) { $0.placing(.emoji, at: Position(page: 0, index: 1)) }
        #expect(edited.toolbarEditorSlots().pages[0] == [.cursorLeft, .emoji, .cursorRight, .clipboard, .dismiss, nil])
    }

    @Test("★ 다른 페이지로 옮기기 — 원래 칸은 빈칸, 2페이지가 비면 키보드 넘김이 사라진다")
    func moveAcrossPages() throws {
        let edited = try edit(twoPages) { $0.placing(.oneHanded, at: Position(page: 0, index: 5)) }
        #expect(edited.toolbarEditorSlots().pages == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, .oneHanded],
                                                      [nil, nil, nil, nil, nil, nil]])
        #expect(keyboardPages(edited).count == 1)
        // 1페이지가 꽉 차 꺼진 구절 찾기는 2페이지 끝 칸으로 밀려났다(접혀 보이지 않는다)
        #expect(edited.secondPageTools == [.bibleSearch])
    }

    @Test("이미 꺼져 있던 도구의 순서는 지키고 새로 뺀 것은 뒤에 붙는다")
    func disabledOrder() throws {
        var settings = base
        settings.disabledTools = [.dismiss, .clipboard]
        let edited = try edit(settings) { $0.removing(.cursorLeft) }
        #expect(edited.disabledTools == [.dismiss, .clipboard, .cursorLeft])
    }

    @Test("배치가 그대로면 값도 그대로 — 불필요한 저장·키보드 재로드가 없다")
    func unchangedKeepsValue() {
        #expect(base.withToolbarEditorSlots(base.toolbarEditorSlots()) == base)
    }

    @Test("★ 꺼져 접힌 구절 찾기는 편집해도 원래 칸을 지킨다 — 켜면 그 칸에")
    func hiddenBibleKeepsSlot() throws {
        let edited = try edit(base) { $0.placing(.dismiss, at: Position(page: 0, index: 0)) }
        #expect(edited.toolbarEditorSlots().pages[0] == [.dismiss, .cursorLeft, .cursorRight, .clipboard, .emoji, nil])
        // 원래 칸 **번호**(4번)를 지킨다 — 이웃(이모지 앞)이 아니다. 옛 한 줄 순서 때의 계약과 같다
        #expect(edited.effectiveToolSlots.position(of: .bibleSearch) == Position(page: 0, index: 4))
        var on = edited
        on.bibleSearchEnabled = true
        #expect(on.toolbarEditorSlots().pages[0] == [.dismiss, .cursorLeft, .cursorRight, .clipboard, .bibleSearch, .emoji])
        #expect(!edited.disabledTools.contains(.bibleSearch))
    }

    @Test("★ 원래 페이지 끝 칸까지 차면 꺼진 구절 찾기는 다른 페이지 끝 칸으로 — 보이는 배치는 그대로")
    func hiddenBibleBumpedKeepsDisplay() throws {
        var off = base
        off.disabledTools = [.emoji]
        // 사용자가 이모지를 1페이지 마지막 칸에 놓아 4번 칸을 비워 둔다
        let edited = try edit(off) { $0.placing(.emoji, at: Position(page: 0, index: 5)) }
        #expect(edited.toolbarEditorSlots().pages[0] == [.cursorLeft, .cursorRight, .clipboard, .dismiss, nil, .emoji])
        #expect(edited.effectiveToolSlots.position(of: .bibleSearch) == Position(page: 1, index: 5))
        #expect(keyboardPages(edited)[1] == [.oneHanded, nil, nil, nil, nil, nil])
    }

    @Test("구절 찾기는 칸에서 빠져 와도 꺼지지 않는다")
    func bibleNeverDisabled() {
        var on = base
        on.bibleSearchEnabled = true
        let edited = on.withToolbarEditorSlots(on.toolbarEditorSlots().removing(.bibleSearch))
        #expect(!edited.disabledTools.contains(.bibleSearch))
        #expect(edited.effectiveToolSlots.position(of: .bibleSearch) != nil)
    }

    @Test("켜진 구절 찾기는 다른 페이지로 옮길 수 있다")
    func moveBible() throws {
        var on = twoPages
        on.bibleSearchEnabled = true
        let edited = try edit(on) { $0.placing(.bibleSearch, at: Position(page: 1, index: 2)) }
        #expect(edited.toolbarEditorSlots().pages[1] == [.oneHanded, nil, .bibleSearch, nil, nil, nil])
        #expect(keyboardPages(edited)[1] == [.oneHanded, nil, .bibleSearch, nil, nil, nil])
    }

    @Test("모두 빼면 키보드 툴바에 도구가 없다 — 목록은 그대로 모두 보인다")
    func removeAll() {
        var slots = base.toolbarEditorSlots()
        for tool in slots.allTools { slots = slots.removing(tool) }
        let edited = base.withToolbarEditorSlots(slots)
        #expect(keyboardPages(edited).isEmpty)
        #expect(Set(edited.disabledTools) == Set(ToolbarTool.allCases.filter(\.isToggleableInSettings)))
        #expect(edited.toolbarEditorPalette().count == ToolbarTool.allCases.count - 1)
    }

    @Test("★ 옛 저장 구조도 칸 순서대로 맞춘다 — 순서(toolOrder)·2페이지(secondPageTools)")
    func legacyFieldsSynced() throws {
        let edited = try edit(base) { $0.placing(.emoji, at: Position(page: 1, index: 3)) }
        // 꺼진 구절 찾기는 원래 칸(1페이지 4번)에 되꽂혀 내리기를 한 칸 뒤로 둔다.
        // 칸에 없는 한 손 키보드(기본 꺼짐)는 순서 끝에 붙는다
        #expect(edited.toolOrder == [.cursorLeft, .cursorRight, .clipboard, .bibleSearch, .dismiss, .emoji, .oneHanded])
        #expect(edited.secondPageTools == [.emoji])
        let fromTwoPages = try edit(twoPages) { $0.placing(.emoji, at: Position(page: 1, index: 3)) }
        #expect(fromTwoPages.toolOrder == [.cursorLeft, .cursorRight, .clipboard, .bibleSearch, .dismiss, .oneHanded, .emoji])
        #expect(fromTwoPages.secondPageTools == [.oneHanded, .emoji])
    }

    @Test("기본 순서로 되돌리기 — 칸 배치를 비우고 켜진 도구를 앞 칸부터, 켜고 끄기는 그대로")
    func resetToDefault() throws {
        var settings = try edit(base) { $0.placing(.dismiss, at: Position(page: 1, index: 4)) }
        settings.disabledTools = [.emoji]
        let reset = settings.withDefaultToolOrder()
        #expect(reset.toolSlots == nil)
        #expect(reset.disabledTools == [.emoji])
        #expect(reset.toolbarEditorSlots().pages == [[.cursorLeft, .cursorRight, .clipboard, .dismiss, nil, nil],
                                                     [.oneHanded, nil, nil, nil, nil, nil]])
    }

    @Test("저장 왕복 — 넣고 뺀 결과가 그대로 돌아온다")
    func roundTrip() throws {
        let edited = try edit(base) { $0.removing(.clipboard).placing(.emoji, at: Position(page: 1, index: 4)) }
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(edited))
        #expect(decoded == edited)
        #expect(decoded.toolbarEditorSlots() == edited.toolbarEditorSlots())
        #expect(decoded.disabledTools == [.oneHanded, .clipboard])
    }
}

/// 툴바 페이지 넘김 판정 — 키보드 툴바(KeyboardUI `ToolPageSwipe`)와 설정 앱 미리보기가 같이 쓴다.
@Suite("툴바 페이지 넘김 판정(공용)")
struct ToolbarPageTurnTests {

    private let width = 343.0

    @Test("행 폭 4분의 1 넘게 밀거나, 빠르게 튕겨 예상 끝이 절반을 넘으면 한 페이지")
    func turns() {
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -width * 0.3,
                                           predicted: -width * 0.3, width: width) == 1)
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -width * 0.1,
                                           predicted: -width * 0.8, width: width) == 1)
        #expect(ToolbarPageTurn.targetPage(current: 1, pageCount: 2, translation: width * 0.4,
                                           predicted: width * 0.4, width: width) == 0)
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -width * 0.1,
                                           predicted: -width * 0.2, width: width) == 0)
    }

    @Test("두 방향이 겹치면 제자리, 끝에서는 더 못 간다, 폭을 모르면 제자리")
    func stays() {
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -width * 0.3,
                                           predicted: width * 0.6, width: width) == 0)
        #expect(ToolbarPageTurn.targetPage(current: 1, pageCount: 2, translation: -width,
                                           predicted: -width, width: width) == 1)
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -width,
                                           predicted: -width, width: 0) == 0)
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 1, translation: -width,
                                           predicted: -width, width: width) == 0)
    }

    /// 시험용 감속률 — 실제 값은 조립 지점이 `UIScrollView.DecelerationRate.normal`에서 읽어 넘긴다
    private let scrollRate = 0.998

    @Test("손을 뗄 때의 빠르기로 예상 끝 거리 — 스크롤 뷰처럼 감속하며 더 갈 거리(빠르기/1000 × 율/(1−율))")
    func predictedFromVelocity() {
        let projected = ToolbarPageTurn.predictedTranslation(translation: -40, velocity: -1000, decelerationRate: scrollRate)
        #expect(abs(projected - (-40 - 1.0 * scrollRate / (1 - scrollRate))) < 0.0001)
        #expect(ToolbarPageTurn.predictedTranslation(translation: -40, velocity: 0, decelerationRate: scrollRate) == -40)
    }

    @Test("가볍게 튕겨도 넘어간다 — 사장님 실기 2026-12-07 「길게 밀어야 넘어간다」: 40pt를 초속 500pt로 튕기면 넘김")
    func lightFlickTurns() {
        let flick = ToolbarPageTurn.predictedTranslation(translation: -40, velocity: -500, decelerationRate: scrollRate)
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -40, predicted: flick, width: width) == 1)
        let back = ToolbarPageTurn.predictedTranslation(translation: 40, velocity: 500, decelerationRate: scrollRate)
        #expect(ToolbarPageTurn.targetPage(current: 1, pageCount: 2, translation: 40, predicted: back, width: width) == 0)
    }

    @Test("천천히 떼면 민 만큼만 — 조금 밀고 멈췄다 떼면 제자리")
    func slowReleaseStays() {
        let slow = ToolbarPageTurn.predictedTranslation(translation: -40, velocity: -60, decelerationRate: scrollRate)
        #expect(ToolbarPageTurn.targetPage(current: 0, pageCount: 2, translation: -40, predicted: slow, width: width) == 0)
    }

    @Test("감속률이 0~1 밖이면 더 가지 않는다(민 거리 그대로)")
    func invalidRateIsTranslation() {
        #expect(ToolbarPageTurn.predictedTranslation(translation: -40, velocity: -1000, decelerationRate: 1) == -40)
        #expect(ToolbarPageTurn.predictedTranslation(translation: -40, velocity: -1000, decelerationRate: 0) == -40)
        #expect(ToolbarPageTurn.predictedTranslation(translation: -40, velocity: -1000, decelerationRate: .nan) == -40)
    }

    @Test("범위 자르기·끝 쪽 저항")
    func clampAndResistance() {
        #expect(ToolbarPageTurn.clamped(5, pageCount: 2) == 1)
        #expect(ToolbarPageTurn.clamped(-1, pageCount: 2) == 0)
        #expect(ToolbarPageTurn.clamped(3, pageCount: 0) == 0)
        #expect(ToolbarPageTurn.visibleOffset(translation: -100, current: 0, pageCount: 2) == -100)
        #expect(ToolbarPageTurn.visibleOffset(translation: 100, current: 0, pageCount: 2) == 30)
        #expect(ToolbarPageTurn.visibleOffset(translation: -100, current: 1, pageCount: 2) == -30)
    }
}
