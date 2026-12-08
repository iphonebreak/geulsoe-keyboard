import Testing
@testable import TadakDomain

/// 설정 앱 툴바 도구 편집 — 6칸 고정 줄의 칸 폭·놓을 칸 계산(v1.5.0, PDR `toolbar-pages.md` 「네이버식 고정 칸」).
///
/// 앱 화면(`ToolbarOrderPreview`)이 부르는 바로 그 함수를 부른다. 칸 폭 식과 판정 식이 갈라지면(손가락은 2번 칸 위인데
/// 놓으면 3번 칸) 여기서 걸린다. 미리보기는 한 번에 한 페이지만 보이므로 놓을 페이지는 **지금 보이는 페이지**로 정해진다.
@Suite("툴바 도구 편집 — 끌기 칸 계산")
struct ToolbarPageEditorLayoutTests {

    private typealias Layout = ToolbarPageEditorLayout
    private typealias Position = ToolbarSlotPosition
    private let stripWidth = 343.0
    private let stripHeight = 56.0

    /// 기본 칸 배치 — 1페이지 [◀ ▶ 클립 이모지 내리기 _](구절 찾기 꺼짐), 2페이지 [한 손 _ _ _ _ _]
    private let saved = ToolbarSlots(pages: [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss], [.oneHanded]])

    private func centers(width: Double = 343) -> [Double] {
        let cell = Layout.cellWidth(stripWidth: width)
        return (0..<ToolbarSlots.slotsPerPage).map { Layout.cellCenterX(index: $0, cellWidth: cell, stripWidth: width) }
    }

    // MARK: 칸 폭·가운데

    @Test("칸 폭 = (줄 폭 − 안쪽 여백·간격) ÷ 6, 84pt 상한")
    func cellWidth() {
        #expect(Layout.cellWidth(stripWidth: 343) == (343.0 - 16 - 30) / 6)
        #expect(Layout.cellWidth(stripWidth: 1000) == 84)
    }

    @Test("여섯 칸은 줄 가운데로 모인다 — 첫 칸과 끝 칸 가운데의 중간이 줄 가운데, 상한이 없으면 안쪽 여백까지 꽉 찬다", arguments: [343.0, 1000.0])
    func cellsCentered(width: Double) {
        let xs = centers(width: width)
        #expect(abs((xs[0] + xs[5]) / 2 - width / 2) < 0.0001)
        if Layout.cellWidth(stripWidth: width) < Layout.cellMaxWidth {
            #expect(abs(xs[0] - Layout.cellWidth(stripWidth: width) / 2 - Layout.stripInset) < 0.0001)
        }
    }

    // MARK: 놓을 칸

    @Test("★ 칸 가운데 위면 그 칸 — 판정과 그림이 같은 폭을 쓴다")
    func nearestSlotAtCenters() {
        for (index, x) in centers().enumerated() {
            #expect(Layout.nearestSlot(x: x, stripWidth: stripWidth) == index)
        }
    }

    @Test("칸 경계에서는 가까운 쪽, 줄 끝 밖이면 끝 칸")
    func nearestSlotBounds() {
        let xs = centers()
        #expect(Layout.nearestSlot(x: xs[1] + (xs[2] - xs[1]) * 0.4, stripWidth: stripWidth) == 1)
        #expect(Layout.nearestSlot(x: xs[1] + (xs[2] - xs[1]) * 0.6, stripWidth: stripWidth) == 2)
        #expect(Layout.nearestSlot(x: -50, stripWidth: stripWidth) == 0)
        #expect(Layout.nearestSlot(x: stripWidth + 50, stripWidth: stripWidth) == 5)
    }

    // MARK: 줄 위인가

    @Test("줄 위아래 여유 안에서만 놓을 수 있다 — 목록 위에서 놓으면 넣지 않는다")
    func acceptsDrop() {
        #expect(Layout.acceptsDrop(y: 28, stripHeight: stripHeight))
        #expect(Layout.acceptsDrop(y: -Layout.dropSlack, stripHeight: stripHeight))
        #expect(Layout.acceptsDrop(y: stripHeight + Layout.dropSlack, stripHeight: stripHeight))
        #expect(!Layout.acceptsDrop(y: -Layout.dropSlack - 1, stripHeight: stripHeight))
        #expect(!Layout.acceptsDrop(y: stripHeight + Layout.dropSlack + 1, stripHeight: stripHeight))
    }

    // MARK: 놓으면 일어날 일

    private func drop(
        _ source: ToolbarEditorDragSource, _ tool: ToolbarTool, slot: Int, y: Double = 28, page: Int = 0,
        in slots: ToolbarSlots? = nil
    ) -> ToolbarEditorDrop {
        Layout.drop(source: source, tool: tool, x: centers()[slot], y: y, page: page,
                    in: slots ?? saved, stripWidth: stripWidth, stripHeight: stripHeight)
    }

    @Test("줄 위에서 놓으면 지금 페이지의 가장 가까운 칸 — 툴바 아이콘이든 목록 도구든 같다")
    func dropOnStrip() {
        #expect(drop(.toolbar, .emoji, slot: 5) == .slot(Position(page: 0, index: 5)))
        #expect(drop(.palette, .bibleSearch, slot: 2, page: 1) == .slot(Position(page: 1, index: 2)))
        #expect(drop(.palette, .bibleSearch, slot: 0, y: -20) == .slot(Position(page: 0, index: 0)))
    }

    @Test("★ 차 있고 뒤에 빈칸이 없으면 놓을 수 없다 — 꽉 찬 페이지에서 오른쪽으로 옮기기, 빈칸 없는 페이지에 넣기")
    func dropWithoutRoom() {
        let full = ToolbarSlots(pages: [[.cursorLeft, .cursorRight, .clipboard, .emoji, .bibleSearch, .dismiss], [.oneHanded]])
        #expect(drop(.toolbar, .cursorRight, slot: 3, in: full) == .noRoom)
        #expect(drop(.palette, .oneHanded, slot: 0, in: full) == .noRoom)
        // 왼쪽으로 옮기기는 집은 칸이 밀림을 받아 된다
        #expect(drop(.toolbar, .dismiss, slot: 1, in: full) == .slot(Position(page: 0, index: 1)))
        // 제자리(집어서 빈칸이 된 자기 칸)에는 늘 놓인다
        #expect(drop(.toolbar, .emoji, slot: 3, in: full) == .slot(Position(page: 0, index: 3)))
    }

    @Test("★ 툴바 아이콘을 줄 밖(아래 목록 쪽)으로 끌어내면 빠진다 — 목록 도구를 줄 밖에 놓으면 아무 일 없다")
    func dropOffStrip() {
        #expect(drop(.toolbar, .emoji, slot: 3, y: 200) == .remove)
        #expect(drop(.palette, .emoji, slot: 3, y: 200) == ToolbarEditorDrop.none)
    }

    @Test("★ 구절 찾기도 끌어내면 빠진다 — 다른 도구와 같다(2026-12-08, 예전에는 제자리 + 토스트)")
    func bibleRemovedLikeOthers() {
        #expect(drop(.toolbar, .bibleSearch, slot: 0, y: 200) == .remove)
        #expect(drop(.palette, .bibleSearch, slot: 0, y: 200) == ToolbarEditorDrop.none)
    }

    @Test("배치에 놓기를 적용 — 칸이면 놓거나 밀고, 빼기면 비우고, 아무 일 없음·빈칸 없음이면 그대로")
    func applying() {
        #expect(saved.applying(.slot(Position(page: 0, index: 5)), to: .cursorLeft).pages[0]
                == [nil, .cursorRight, .clipboard, .emoji, .dismiss, .cursorLeft])
        #expect(saved.applying(.slot(Position(page: 0, index: 1)), to: .oneHanded).pages[0]
                == [.cursorLeft, .oneHanded, .cursorRight, .clipboard, .emoji, .dismiss])
        #expect(saved.applying(.remove, to: .emoji).pages[0] == [.cursorLeft, .cursorRight, .clipboard, nil, .dismiss, nil])
        #expect(saved.applying(.none, to: .emoji) == saved)
        #expect(saved.applying(.noRoom, to: .emoji) == saved)
    }

    // MARK: 끝에 대고 있으면 페이지 넘김

    private func edgeFlip(_ x: Double, y: Double = 28, page: Int) -> Int? {
        Layout.edgeFlipPage(x: x, y: y, stripWidth: stripWidth, stripHeight: stripHeight, page: page, pageCount: 2)
    }

    @Test("끄는 도구를 줄 오른쪽 끝에 대면 다음 페이지, 왼쪽 끝이면 앞 페이지 — 그쪽에 페이지가 있을 때만")
    func edgeFlipPages() {
        #expect(edgeFlip(stripWidth - 5, page: 0) == 1)
        #expect(edgeFlip(5, page: 1) == 0)
        #expect(edgeFlip(5, page: 0) == nil)
        #expect(edgeFlip(stripWidth - 5, page: 1) == nil)
        #expect(edgeFlip(stripWidth / 2, page: 0) == nil)
    }

    @Test("★ 끝 칸 위에 놓으려고 대고 있는 것으로는 넘기지 않는다 — 좁은 줄에서도 끝 칸 가운데는 넘김 띠 밖", arguments: [300.0, 343.0])
    func edgeCellIsNotFlipZone(width: Double) {
        let xs = centers(width: width)
        #expect(xs[0] > Layout.edgeFlipZone)
        #expect(xs[5] < width - Layout.edgeFlipZone)
    }

    @Test("줄 밖(목록 위)에서는 끝에 대도 넘기지 않는다")
    func edgeFlipOffStrip() {
        #expect(edgeFlip(stripWidth - 5, y: 200, page: 0) == nil)
    }

    // MARK: 누른 자리

    @Test("목록에서 누른 자리가 몇 번째 도구인가 — 4열 격자, 목록 위·빈 칸·바깥은 nil")
    func paletteIndex() {
        func index(_ x: Double, _ y: Double, count: Int = 6) -> Int? {
            Layout.paletteIndex(x: x, y: y, top: 88, rowHeight: 78, columns: 4, width: 340, count: count)
        }
        #expect(index(10, 90) == 0)
        #expect(index(339, 90) == 3)
        #expect(index(86, 170) == 5)      // 둘째 줄 둘째 칸
        #expect(index(200, 170) == nil)   // 둘째 줄 셋째 칸 — 도구가 6개뿐
        #expect(index(10, 87) == nil)     // 목록 위(페이지 점)
        #expect(index(-1, 90) == nil)
        #expect(index(340, 90) == nil)
        #expect(index(10, 90, count: 0) == nil)
    }

    @Test("누른 x가 몇 번째 칸 위인가 — 칸 폭 안만, 사이 틈과 바깥은 nil")
    func cellIndexAtX() {
        let cell = Layout.cellWidth(stripWidth: stripWidth)
        let xs = centers()
        for (index, x) in xs.enumerated() {
            #expect(Layout.cellIndex(atX: x, stripWidth: stripWidth) == index)
        }
        #expect(Layout.cellIndex(atX: xs[0] + cell / 2 + Layout.cellSpacing / 2, stripWidth: stripWidth) == nil)
        #expect(Layout.cellIndex(atX: 1, stripWidth: stripWidth) == nil)
    }
}
