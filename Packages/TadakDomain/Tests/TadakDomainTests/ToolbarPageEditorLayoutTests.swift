import Testing
@testable import TadakDomain

/// 설정 앱 툴바 순서 편집 — 두 줄(1페이지·2페이지) 배치와 끌기 자리 계산(v1.5.0, PDR `toolbar-pages.md` 「설정 앱 편집」).
///
/// 앱 화면(`ToolbarOrderPreview`)이 부르는 바로 그 함수를 부른다. 칸 폭 식과 판정 식이 갈라지면(손가락은 2번 칸 위인데
/// 놓으면 3번 자리) 여기서 걸린다.
@Suite("툴바 순서 편집 — 끌기 자리 계산")
struct ToolbarPageEditorLayoutTests {

    private typealias Layout = ToolbarPageEditorLayout
    private let stripWidth = 343.0
    /// 두 줄 가운데의 중간(화면이 내는 값과 같은 뜻의 임의 높이)
    private let boundaryY = 100.0
    private var firstRowY: Double { boundaryY - 40 }
    private var secondRowY: Double { boundaryY + 40 }

    private let defaultPages = ToolbarPageArrangement(
        first: [.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss], second: [.oneHanded])

    // MARK: 배치

    @Test("도구를 빼서 다른 줄의 자리에 넣는다 — 범위 밖 번호는 끝으로")
    func moving() {
        let moved = defaultPages.moving(.emoji, to: ToolbarPageSlot(onSecondPage: true, index: 0))
        #expect(moved.first == [.cursorLeft, .cursorRight, .clipboard, .dismiss])
        #expect(moved.second == [.emoji, .oneHanded])
        let toEnd = defaultPages.moving(.cursorLeft, to: ToolbarPageSlot(onSecondPage: true, index: 99))
        #expect(toEnd.second == [.oneHanded, .cursorLeft])
        let sameRow = defaultPages.moving(.dismiss, to: ToolbarPageSlot(onSecondPage: false, index: 0))
        #expect(sameRow.first == [.dismiss, .cursorLeft, .cursorRight, .clipboard, .emoji])
    }

    @Test("칸 수는 두 줄 중 긴 쪽, 빈 배치도 1")
    func cellCount() {
        #expect(defaultPages.cellCount == 5)
        #expect(ToolbarPageArrangement(first: [], second: []).cellCount == 1)
        #expect(defaultPages.slot(of: .oneHanded) == ToolbarPageSlot(onSecondPage: true, index: 0))
        #expect(defaultPages.slot(of: .bibleSearch) == nil)
    }

    // MARK: 칸 폭·가운데

    @Test("칸 폭 = (줄 폭 − 안쪽 여백·간격) ÷ 칸 수, 84pt 상한, 0칸은 1칸으로")
    func cellWidth() {
        #expect(Layout.cellWidth(stripWidth: stripWidth, count: 6) == (343 - 16 - 30) / 6.0)
        #expect(Layout.cellWidth(stripWidth: stripWidth, count: 2) == Layout.cellMaxWidth)
        #expect(Layout.cellWidth(stripWidth: stripWidth, count: 0) == Layout.cellWidth(stripWidth: stripWidth, count: 1))
    }

    @Test("칸은 줄 가운데로 모인다 — 첫 칸과 끝 칸 가운데의 중간이 줄 가운데", arguments: [1, 2, 5, 7])
    func cellsCentered(count: Int) {
        let width = Layout.cellWidth(stripWidth: stripWidth, count: count)
        let first = Layout.cellCenterX(index: 0, count: count, cellWidth: width, stripWidth: stripWidth)
        let last = Layout.cellCenterX(index: count - 1, count: count, cellWidth: width, stripWidth: stripWidth)
        #expect(abs((first + last) / 2 - stripWidth / 2) < 0.001)
    }

    // MARK: 놓을 자리

    /// `arrangement`에서 `tool`을 `slot`에 둔다고 볼 때 그 칸의 가운데 x — 화면이 칸을 그리는 식 그대로
    private func centerX(of slot: ToolbarPageSlot, moving tool: ToolbarTool, in saved: ToolbarPageArrangement) -> Double {
        let virtual = saved.moving(tool, to: slot)
        let width = Layout.cellWidth(stripWidth: stripWidth, count: virtual.cellCount)
        return Layout.cellCenterX(index: slot.index, count: virtual.tools(onSecondPage: slot.onSecondPage).count,
                                  cellWidth: width, stripWidth: stripWidth)
    }

    private func target(x: Double, y: Double, current: ToolbarPageSlot?, tool: ToolbarTool = .clipboard,
                        saved: ToolbarPageArrangement? = nil) -> ToolbarPageSlot {
        Layout.targetSlot(x: x, y: y, current: current, tool: tool, in: saved ?? defaultPages,
                          stripWidth: stripWidth, pageBoundaryY: boundaryY)
    }

    @Test("★ 칸 가운데 위에서 놓으면 그 칸 — 판정과 그림이 같은 폭을 쓴다")
    func dropOnCellCenter() {
        for index in 0..<5 {
            let slot = ToolbarPageSlot(onSecondPage: false, index: index)
            let x = centerX(of: slot, moving: .clipboard, in: defaultPages)
            #expect(target(x: x, y: firstRowY, current: nil) == slot)
        }
        for index in 0..<2 {
            let slot = ToolbarPageSlot(onSecondPage: true, index: index)
            let x = centerX(of: slot, moving: .clipboard, in: defaultPages)
            #expect(target(x: x, y: secondRowY, current: ToolbarPageSlot(onSecondPage: true, index: index)) == slot)
        }
    }

    @Test("같은 줄 안 — 0.6칸 넘게 가야 한 칸 옮긴다(0.5 지점 손 떨림에 왕복하지 않음)")
    func slotHysteresis() {
        let current = ToolbarPageSlot(onSecondPage: false, index: 1)
        let here = centerX(of: current, moving: .clipboard, in: defaultPages)
        let step = Layout.cellWidth(stripWidth: stripWidth, count: 5) + Layout.cellSpacing
        #expect(target(x: here + step * 0.55, y: firstRowY, current: current).index == 1)
        #expect(target(x: here + step * 0.65, y: firstRowY, current: current).index == 2)
        #expect(target(x: here - step * 0.55, y: firstRowY, current: current).index == 1)
        #expect(target(x: here - step * 0.65, y: firstRowY, current: current).index == 0)
    }

    @Test("★ 짧은 줄 안에서도 칸 폭은 긴 줄 칸 수로 잰다 — 그림과 판정이 같은 폭(짧은 줄 칸 수로 재면 자리가 어긋난다)")
    func shortRowUsesLongRowCellWidth() {
        // 2페이지 2칸, 1페이지 5칸 → 칸 폭은 5칸 기준(약 60.6pt). 2칸 기준(84pt)으로 재면 경계가 밀린다
        let saved = ToolbarPageArrangement(first: [.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss],
                                           second: [.oneHanded, .bibleSearch])
        let step = Layout.cellWidth(stripWidth: stripWidth, count: 5) + Layout.cellSpacing
        let slot0 = ToolbarPageSlot(onSecondPage: true, index: 0)
        let slot1 = ToolbarPageSlot(onSecondPage: true, index: 1)
        let c0 = centerX(of: slot0, moving: .oneHanded, in: saved)
        let c1 = centerX(of: slot1, moving: .oneHanded, in: saved)
        #expect(target(x: c0 + step * 0.62, y: secondRowY, current: slot0, tool: .oneHanded, saved: saved) == slot1)
        #expect(target(x: c1 - step * 0.62, y: secondRowY, current: slot1, tool: .oneHanded, saved: saved) == slot0)
        #expect(target(x: c0 + step * 0.58, y: secondRowY, current: slot0, tool: .oneHanded, saved: saved) == slot0)
    }

    @Test("한 번에 여러 칸을 건너뛰고, 줄 끝 밖이면 끝 칸")
    func jumpsAndClamps() {
        let current = ToolbarPageSlot(onSecondPage: false, index: 0)
        #expect(target(x: stripWidth + 200, y: firstRowY, current: current).index == 4)
        #expect(target(x: -200, y: firstRowY, current: ToolbarPageSlot(onSecondPage: false, index: 4)).index == 0)
    }

    @Test("★ 줄 경계 — 8pt 이력 안에서는 대상 줄이 왕복하지 않는다")
    func pageHysteresis() {
        let onFirst = ToolbarPageSlot(onSecondPage: false, index: 2)
        let onSecond = ToolbarPageSlot(onSecondPage: true, index: 0)
        let x = stripWidth / 2
        #expect(target(x: x, y: boundaryY + 7, current: onFirst).onSecondPage == false)
        #expect(target(x: x, y: boundaryY + 9, current: onFirst).onSecondPage == true)
        #expect(target(x: x, y: boundaryY - 7, current: onSecond).onSecondPage == true)
        #expect(target(x: x, y: boundaryY - 9, current: onSecond).onSecondPage == false)
    }

    @Test("빈 줄로 옮기면 그 줄의 0번 자리")
    func dropIntoEmptyRow() {
        let saved = ToolbarPageArrangement(first: [.cursorLeft, .cursorRight, .dismiss], second: [])
        let slot = target(x: stripWidth - 10, y: secondRowY, current: ToolbarPageSlot(onSecondPage: false, index: 0),
                          tool: .cursorLeft, saved: saved)
        #expect(slot == ToolbarPageSlot(onSecondPage: true, index: 0))
    }

    @Test("줄이 바뀌는 순간에는 이력 없이 가장 가까운 칸 — 새 줄 칸 수로 잰다")
    func roundsWhenSwitchingRow() {
        // 2페이지(한 손 키보드 1칸) + 끌어 온 도구 = 2칸. 오른쪽 칸 가운데면 1번
        let slot1 = ToolbarPageSlot(onSecondPage: true, index: 1)
        let x1 = centerX(of: slot1, moving: .clipboard, in: defaultPages)
        #expect(target(x: x1, y: secondRowY, current: ToolbarPageSlot(onSecondPage: false, index: 2)) == slot1)
        let slot0 = ToolbarPageSlot(onSecondPage: true, index: 0)
        let x0 = centerX(of: slot0, moving: .clipboard, in: defaultPages)
        #expect(target(x: x0, y: secondRowY, current: ToolbarPageSlot(onSecondPage: false, index: 2)) == slot0)
    }

    @Test("시작 자리를 모르면(끌기 첫 순간) 1페이지에서 시작한다")
    func noCurrentStartsOnFirstRow() {
        #expect(target(x: stripWidth / 2, y: boundaryY + 7, current: nil).onSecondPage == false)
        #expect(target(x: stripWidth / 2, y: boundaryY + 9, current: nil).onSecondPage == true)
    }
}
