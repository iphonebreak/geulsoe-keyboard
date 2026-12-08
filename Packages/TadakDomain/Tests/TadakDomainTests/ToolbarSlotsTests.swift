import Testing
import Foundation
@testable import TadakDomain

/// 툴바 네이버식 고정 칸 (v1.5.0, 2026-12-07 사장님 결정, PDR `docs/design-reviews/toolbar-pages.md` 「네이버식 고정 칸」).
///
/// 한 페이지 6칸 × 두 페이지. 빈칸에 놓으면 그 칸, 차 있는 칸에 놓으면 뒤로 밀기(빈칸에서 멈춤), 밀 빈칸이 없으면 놓을 수 없다.
/// 키보드에서 상황 때문에 안 보이는 도구는 칸을 접어 당긴다(사용자가 비운 칸은 그대로).
@Suite("툴바 고정 칸")
struct ToolbarSlotsTests {

    private typealias Position = ToolbarSlotPosition

    private func slots(_ first: [ToolbarTool?], _ second: [ToolbarTool?] = []) -> ToolbarSlots {
        ToolbarSlots(pages: [first, second])
    }

    private func decode(_ json: String) throws -> KeyboardSettings {
        try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
    }

    private func pages(
        _ settings: KeyboardSettings, fullAccess: Bool = true, oneHandedAvailable: Bool = true
    ) -> [[ToolbarTool?]] {
        settings.toolPages(hasFullAccess: fullAccess, isSecureTextEntry: false,
                           keypadPositionAvailable: oneHandedAvailable)
    }

    // MARK: 모양

    @Test("두 페이지 × 6칸으로 맞춘다 — 짧으면 빈칸을 채우고 길면 자른다, 중복은 첫 칸만")
    func normalizedShape() {
        let short = slots([.emoji])
        #expect(short.pages == [[.emoji, nil, nil, nil, nil, nil], [nil, nil, nil, nil, nil, nil]])
        let long = ToolbarSlots(pages: [[.cursorLeft, nil, nil, nil, nil, nil, .dismiss], [.emoji], [.clipboard]])
        #expect(long.pages[0] == [.cursorLeft, nil, nil, nil, nil, nil])
        #expect(long.pages.count == 2)
        let duplicate = slots([.emoji, .emoji], [.emoji])
        #expect(duplicate.pages[0] == [.emoji, nil, nil, nil, nil, nil])
        #expect(duplicate.pages[1].allSatisfy { $0 == nil })
        #expect(ToolbarSlots.slotsPerPage == 6)
        #expect(ToolbarSlots.pageCount == 2)
    }

    @Test("앞 칸부터 채우기 — 1페이지가 넘치면 넘친 도구가 2페이지 앞으로")
    func packed() {
        let packed = ToolbarSlots.packed([[.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .oneHanded, .dismiss],
                                          [.cursorLeft]])
        #expect(packed.pages[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .oneHanded])
        #expect(packed.pages[1] == [.dismiss, nil, nil, nil, nil, nil])
    }

    @Test("자리 찾기·순서대로 모든 도구")
    func positionAndAllTools() {
        let s = slots([nil, .emoji], [.dismiss])
        #expect(s.position(of: .emoji) == Position(page: 0, index: 1))
        #expect(s.position(of: .dismiss) == Position(page: 1, index: 0))
        #expect(s.position(of: .clipboard) == nil)
        #expect(s.allTools == [.emoji, .dismiss])
    }

    // MARK: 놓기

    @Test("★ 빈칸에 놓으면 그 칸에 — 원래 칸은 빈칸으로 남고 다른 도구는 그대로")
    func placeOnBlank() throws {
        let s = slots([.cursorLeft, .cursorRight, .emoji])
        let moved = try #require(s.placing(.cursorLeft, at: Position(page: 0, index: 5)))
        #expect(moved.pages[0] == [nil, .cursorRight, .emoji, nil, nil, .cursorLeft])
        // 목록에서 새로 넣기(배치에 없던 도구)
        let added = try #require(s.placing(.dismiss, at: Position(page: 0, index: 4)))
        #expect(added.pages[0] == [.cursorLeft, .cursorRight, .emoji, nil, .dismiss, nil])
    }

    @Test("★ 차 있는 칸에 놓으면 뒤로 밀기 — 빈칸이 나오면 거기서 멈춘다")
    func placePushesUntilBlank() throws {
        let s = slots([.cursorLeft, .cursorRight, nil, .emoji, .clipboard, nil])
        let pushed = try #require(s.placing(.dismiss, at: Position(page: 0, index: 0)))
        #expect(pushed.pages[0] == [.dismiss, .cursorLeft, .cursorRight, .emoji, .clipboard, nil])
        let pushedLater = try #require(s.placing(.dismiss, at: Position(page: 0, index: 3)))
        #expect(pushedLater.pages[0] == [.cursorLeft, .cursorRight, nil, .dismiss, .emoji, .clipboard])
    }

    @Test("★ 뒤에 빈칸이 없으면 놓을 수 없다 — 꽉 찬 페이지에서 오른쪽으로 옮기기 포함")
    func placeWithoutRoomFails() {
        let full = slots([.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        // 목록에서 꽉 찬 페이지로
        #expect(full.placing(.oneHanded, at: Position(page: 0, index: 2)) == nil)
        // 커서 오른쪽을 집으면 그 칸만 비고, 이모지 칸에 놓으면 뒤에 빈칸이 없다
        #expect(full.placing(.cursorRight, at: Position(page: 0, index: 3)) == nil)
        // 마지막 칸 앞 빈칸이 하나 있어도 놓은 칸 뒤가 아니면 못 민다
        let gapBefore = slots([nil, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        #expect(gapBefore.placing(.oneHanded, at: Position(page: 0, index: 2)) == nil)
    }

    @Test("★ 왼쪽으로 옮기면 자기가 비운 칸이 밀림을 받는다")
    func moveLeftAbsorbedByOwnSlot() throws {
        let full = slots([.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        let moved = try #require(full.placing(.dismiss, at: Position(page: 0, index: 1)))
        #expect(moved.pages[0] == [.cursorLeft, .dismiss, .cursorRight, .clipboard, .emoji, .bibleSearch])
        // 제자리에 놓기 = 그대로
        #expect(full.placing(.emoji, at: Position(page: 0, index: 3)) == full)
    }

    @Test("페이지를 넘어 옮기기 — 원래 페이지 칸은 빈칸, 새 페이지에서는 밀기 규칙 그대로")
    func moveAcrossPages() throws {
        let s = slots([.cursorLeft, .emoji], [.oneHanded])
        let moved = try #require(s.placing(.emoji, at: Position(page: 1, index: 0)))
        #expect(moved.pages[0] == [.cursorLeft, nil, nil, nil, nil, nil])
        #expect(moved.pages[1] == [.emoji, .oneHanded, nil, nil, nil, nil])
    }

    @Test("범위 밖 자리는 놓을 수 없다")
    func outOfRangeFails() {
        let s = slots([.emoji])
        #expect(s.placing(.dismiss, at: Position(page: 2, index: 0)) == nil)
        #expect(s.placing(.dismiss, at: Position(page: 0, index: 6)) == nil)
        #expect(s.placing(.dismiss, at: Position(page: -1, index: 0)) == nil)
    }

    @Test("빼기 — 그 칸만 빈칸, 없는 도구면 그대로")
    func removing() {
        let s = slots([.cursorLeft, .emoji, .dismiss])
        #expect(s.removing(.emoji).pages[0] == [.cursorLeft, nil, .dismiss, nil, nil, nil])
        #expect(s.removing(.clipboard) == s)
    }

    @Test("옆 칸과 자리 바꾸기(VoiceOver) — 빈칸이면 그 칸으로, 페이지 끝을 넘지 않는다")
    func swapping() throws {
        let s = slots([.cursorLeft, nil, .emoji])
        #expect(try #require(s.swapping(.cursorLeft, by: 1)).pages[0] == [nil, .cursorLeft, .emoji, nil, nil, nil])
        #expect(try #require(s.swapping(.emoji, by: -1)).pages[0] == [.cursorLeft, .emoji, nil, nil, nil, nil])
        #expect(s.swapping(.cursorLeft, by: -1) == nil)
        #expect(s.swapping(.dismiss, by: 1) == nil)
        let end = slots([nil, nil, nil, nil, nil, .dismiss])
        #expect(end.swapping(.dismiss, by: 1) == nil)
    }

    @Test("페이지의 첫 빈칸에 넣기 — 없으면 못 넣는다")
    func firstBlank() throws {
        let s = slots([nil, .emoji], [.cursorLeft, .cursorRight, .clipboard, .bibleSearch, .oneHanded, .dismiss])
        let placed = try #require(s.placingAtFirstBlank(.dismiss, onPage: 0))
        #expect(placed.pages[0] == [.dismiss, .emoji, nil, nil, nil, nil])
        #expect(placed.pages[1] == [.cursorLeft, .cursorRight, .clipboard, .bibleSearch, .oneHanded, nil])
        #expect(s.placingAtFirstBlank(.emoji, onPage: 1) == nil)
    }

    @Test("★ 접기 — 숨은 도구 칸을 빼고 끝에 빈칸, 사용자 빈칸은 그대로")
    func collapsing() {
        let s = slots([.cursorLeft, nil, .clipboard, .bibleSearch, .dismiss, nil], [nil, .oneHanded])
        let folded = s.collapsing { $0 == .clipboard || $0 == .oneHanded }
        #expect(folded.pages[0] == [.cursorLeft, nil, .bibleSearch, .dismiss, nil, nil])
        #expect(folded.pages[1] == [nil, nil, nil, nil, nil, nil])
    }

    @Test("되꽂기 — 원래 칸 번호에 넣고 페이지 끝 빈칸 하나를 지운다, 끝 칸이 차 있으면 못 넣는다")
    func restoring() {
        let shown = slots([.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil])
        let back = shown.restoring(.bibleSearch, at: Position(page: 0, index: 4))
        #expect(back.pages[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        // 되꽂은 배치를 다시 접으면 보이던 그대로
        #expect(back.collapsing { $0 == .bibleSearch } == shown)
        let lastTaken = slots([.cursorLeft, .cursorRight, .clipboard, .emoji, nil, .dismiss])
        #expect(lastTaken.restoring(.bibleSearch, at: Position(page: 0, index: 4)) == lastTaken)
    }

    // MARK: 저장 형식

    @Test("JSON은 문자열 12개(빈칸은 빈 문자열) — 왕복")
    func codableRoundTrip() throws {
        let s = slots([.cursorLeft, nil, .emoji], [nil, .oneHanded])
        let data = try JSONEncoder().encode(s)
        let raw = try JSONDecoder().decode([String].self, from: data)
        #expect(raw == ["cursorLeft", "", "emoji", "", "", "", "", "oneHanded", "", "", "", ""])
        #expect(try JSONDecoder().decode(ToolbarSlots.self, from: data) == s)
    }

    @Test("관대한 읽기 — 모르는 값은 빈칸, 길이가 틀리면 맞춘다")
    func lenientDecode() throws {
        let s = try JSONDecoder().decode(ToolbarSlots.self, from: Data(#"["futureTool","emoji","emoji"]"#.utf8))
        #expect(s.pages[0] == [nil, .emoji, nil, nil, nil, nil])
        #expect(s.pages[1].allSatisfy { $0 == nil })
    }

    // MARK: 설정 — 옛 저장분에서 만든 칸

    @Test("★ 새 설치 — 1페이지 여섯 도구가 앞 칸부터, 2페이지는 비어 있다(한 손 키보드 기본 꺼짐, 2026-12-08)")
    func defaultSlots() {
        let s = KeyboardSettings.default
        #expect(s.toolSlots == nil)
        #expect(s.effectiveToolSlots.pages[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        #expect(s.effectiveToolSlots.pages[1] == [nil, nil, nil, nil, nil, nil])
        // 켜면 2페이지 첫 칸
        var on = s
        on.disabledTools = []
        #expect(on.effectiveToolSlots.pages[1] == [.oneHanded, nil, nil, nil, nil, nil])
    }

    @Test("★ 키가 없는 옛 저장분 — 옛 순서 그대로 앞 칸부터, 꺼진 도구는 칸이 없다")
    func legacySlots() throws {
        let saved = try decode("""
        {"toolOrder":["dismiss","emoji","bibleSearch","cursorLeft","cursorRight","clipboard"],
         "disabledTools":["clipboard"],"toolOrderMigratedV101":true,"bibleSearchInToolOrderMigrated":true}
        """)
        #expect(saved.toolSlots == nil)
        #expect(saved.effectiveToolSlots.pages[0] == [.dismiss, .emoji, .bibleSearch, .cursorLeft, .cursorRight, nil])
        // 1.4.x 저장분이라 한 손 키보드는 꺼짐 — 2페이지는 비어 있다(2026-12-08 사장님 결정)
        #expect(saved.disabledTools == [.clipboard, .oneHanded])
        #expect(saved.effectiveToolSlots.pages[1] == [nil, nil, nil, nil, nil, nil])
    }

    @Test("저장 왕복 — 칸 배치가 그대로 돌아온다")
    func settingsRoundTrip() throws {
        var settings = KeyboardSettings.default
        settings.toolSlots = slots([nil, .emoji, nil, .dismiss], [.cursorLeft, .cursorRight, .clipboard, .bibleSearch, .oneHanded])
        let back = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(back == settings)
        #expect(back.effectiveToolSlots.pages[0] == [nil, .emoji, nil, .dismiss, nil, nil])
    }

    @Test("★ 모양이 틀린 칸 값은 이 필드만 버린다 — 옛 저장 구조로 돌아가고 다른 설정은 그대로")
    func malformedSlotsFallBack() throws {
        let saved = try decode(#"{"toolSlots":"emoji","snippetsEnabled":false}"#)
        #expect(saved.toolSlots == nil)
        #expect(saved.snippetsEnabled == false)
    }

    @Test("★ 정규화 — 꺼진 도구가 칸에 있으면 빈칸, 칸에 없는 켜진 도구는 첫 빈칸으로")
    func normalization() {
        var settings = KeyboardSettings.default
        settings.toolSlots = slots([.cursorLeft, .emoji, nil, .dismiss], [.oneHanded])
        settings.disabledTools = [.emoji]
        let s = settings.effectiveToolSlots
        // 이모지는 꺼져 칸을 비우고, 빠진 오른쪽 커서·클립보드·구절 찾기는 1페이지 첫 빈칸부터
        #expect(s.pages[0] == [.cursorLeft, .cursorRight, .clipboard, .dismiss, .bibleSearch, nil])
        #expect(s.pages[1] == [.oneHanded, nil, nil, nil, nil, nil])
    }

    // MARK: 키보드 페이지

    @Test("★ 키보드 — 6칸, 꺼진 구절 찾기 칸은 접히고 끝에 빈칸")
    func keyboardDefault() {
        // 한 손 키보드는 기본 꺼짐이라 한 페이지뿐(2026-12-08 사장님 결정)
        #expect(pages(.default) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        var bible = KeyboardSettings.default
        bible.bibleSearchEnabled = true
        // 켜 두면 단어가 없어도 제 칸에 보인다(2026-12-07 — 개수는 배지로 그릴지만 정한다)
        #expect(pages(bible)[0] == [.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss])
        // 비밀번호 칸에서는 접힌다
        #expect(bible.toolPages(hasFullAccess: true, isSecureTextEntry: true, keypadPositionAvailable: true)[0]
                == [.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil])
    }

    @Test("★ 키보드 — 사용자가 비운 칸은 그대로, 전체 접근 없는 클립보드 칸은 접힌다")
    func keyboardKeepsUserGaps() {
        var settings = KeyboardSettings.default
        // 오른쪽 커서는 꺼 두고(칸 없음), 꺼진 구절 찾기는 2페이지 끝 칸 — 둘 다 키보드에 안 보인다
        settings.toolSlots = slots([.cursorLeft, nil, .clipboard, nil, .emoji, .dismiss], [nil, nil, .oneHanded, .bibleSearch])
        settings.disabledTools = [.cursorRight]
        #expect(pages(settings) == [[.cursorLeft, nil, .clipboard, nil, .emoji, .dismiss],
                                    [nil, nil, .oneHanded, nil, nil, nil]])
        #expect(pages(settings, fullAccess: false)[0] == [.cursorLeft, nil, nil, .emoji, .dismiss, nil])
    }

    @Test("★ 키보드 — 보이는 도구가 없는 페이지는 뺀다")
    func keyboardDropsEmptyPages() {
        #expect(pages(.default, oneHandedAvailable: false) == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        var onlySecond = KeyboardSettings.default
        onlySecond.toolSlots = slots([.bibleSearch], [nil, .emoji])
        onlySecond.disabledTools = [.cursorLeft, .cursorRight, .clipboard, .oneHanded, .dismiss]
        #expect(pages(onlySecond) == [[nil, .emoji, nil, nil, nil, nil]])
        var none = KeyboardSettings.default
        none.disabledTools = ToolbarTool.allCases
        #expect(pages(none).isEmpty)
    }

    @Test("visibleTools는 키보드 칸의 도구를 순서대로 편 것")
    func visibleToolsFlattenPages() {
        var settings = KeyboardSettings.default
        settings.disabledTools = []
        settings.toolSlots = slots([.dismiss, nil, .emoji], [.clipboard, .oneHanded])
        for fullAccess in [true, false] {
            for available in [true, false] {
                let flat = settings.visibleTools(hasFullAccess: fullAccess, isSecureTextEntry: false,
                                                 keypadPositionAvailable: available)
                #expect(flat == pages(settings, fullAccess: fullAccess, oneHandedAvailable: available)
                    .flatMap { $0 }.compactMap { $0 })
            }
        }
    }
}
