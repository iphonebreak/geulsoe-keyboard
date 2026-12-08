// 설정 앱 툴바 도구 편집 — 6칸 고정 배치의 끌기 자리 계산 (v1.5.0, PDR `docs/design-reviews/toolbar-pages.md` 「네이버식 고정 칸」).
//
// 앱 타깃(`App/Settings/ToolbarOrderPreview.swift`)은 `swift test`가 닿지 않는다. 칸 폭·칸 가운데·놓을 칸 판정을 여기 두어
// 화면과 시험(`ToolbarPageEditorLayoutTests`)이 같은 함수를 부른다 — `ToolbarStripLabel`과 같은 이유.
// 단위는 pt, x는 미리보기 줄 왼쪽 끝, y는 줄 위쪽 끝 기준이다. 미리보기는 한 번에 한 페이지만 보인다(2026-12-07 — 처음엔 두 줄).

/// 끌던 도구를 놓았을 때의 배치 — 끄는 동안 그리는 가상 배치와 손을 뗄 때 저장하는 배치가 **이 한 함수**에서 나온다
public extension ToolbarSlots {
    func applying(_ drop: ToolbarEditorDrop, to tool: ToolbarTool) -> ToolbarSlots {
        switch drop {
        case .slot(let position): placing(tool, at: position) ?? self
        case .remove: removing(tool)
        case .none, .blocked, .noRoom: self
        }
    }
}

/// 어디서 집었나 — 툴바 미리보기의 아이콘인가, 아래 도구 목록의 칸인가
public enum ToolbarEditorDragSource: Sendable {
    case toolbar
    case palette
}

/// 끌던 도구를 지금 놓으면 일어날 일
public enum ToolbarEditorDrop: Equatable, Sendable {
    /// 아무 일 없음 — 목록 도구를 줄 밖에 놓았다
    case none
    /// 지금 보이는 페이지의 그 칸에 넣는다(이미 툴바에 있으면 옮긴다) — 차 있으면 뒤로 밀린다(`ToolbarSlots.placing`)
    case slot(ToolbarSlotPosition)
    /// 툴바에서 뺀다 — 툴바 아이콘을 줄 밖(아래 목록 쪽)으로 끌어냈다
    case remove
    /// 빼려 했지만 여기서는 못 뺀다(구절 찾기 — 켜고 끄기는 채움글 > 성경) — 제자리로 돌아가고 이유를 알린다
    case blocked
    /// 그 칸에 놓을 수 없다 — 차 있고 그 뒤로 페이지 끝까지 빈칸이 없다(사장님 결정 2026-12-07). 제자리로 돌아가고 빈칸 없음을 알린다
    case noRoom
}

/// 칸 폭·칸 가운데·놓을 자리 — 미리보기 줄은 늘 6칸(`ToolbarSlots.slotsPerPage`) 고정이다
public enum ToolbarPageEditorLayout {
    /// 줄 바탕 안쪽 좌우 여백
    public static let stripInset = 8.0
    /// 칸 사이 간격
    public static let cellSpacing = 6.0
    /// 칸 폭 상한 — 아이패드에서 과하게 벌어지지 않게(상한에 걸리면 여섯 칸을 가운데로 모은다)
    public static let cellMaxWidth = 84.0
    /// 줄 위아래로 이만큼 벗어나도 줄 위로 본다 — 손가락이 아이콘을 가려 조금 아래에서 끌어도 넣어지게
    public static let dropSlack = 28.0

    private static var slotCount: Int { ToolbarSlots.slotsPerPage }

    /// 칸 폭 = `min(84, (줄 폭 − 안쪽 여백×2 − 간격×5) ÷ 6)`
    public static func cellWidth(stripWidth: Double) -> Double {
        let n = Double(slotCount)
        let inner = stripWidth - stripInset * 2 - cellSpacing * (n - 1)
        return max(1, min(cellMaxWidth, inner / n))
    }

    /// `index`번 칸의 가운데 x — 여섯 칸을 줄 가운데로 모은다(칸 폭이 상한에 걸리지 않으면 줄 안쪽을 꽉 채운다)
    public static func cellCenterX(index: Int, cellWidth: Double, stripWidth: Double) -> Double {
        let total = Double(slotCount) * cellWidth + Double(slotCount - 1) * cellSpacing
        return (stripWidth - total) / 2 + cellWidth / 2 + Double(index) * (cellWidth + cellSpacing)
    }

    /// 끄는 칸 가운데 x에서 **가장 가까운 칸** 번호. 칸이 고정이라 다른 도구가 비켜도 칸 자리는 그대로여서 경계 이력이 필요 없다
    public static func nearestSlot(x: Double, stripWidth: Double) -> Int {
        let width = cellWidth(stripWidth: stripWidth)
        let raw = (x - cellCenterX(index: 0, cellWidth: width, stripWidth: stripWidth)) / (width + cellSpacing)
        return min(max(Int(raw.rounded()), 0), slotCount - 1)
    }

    /// 손가락(끄는 칸 가운데) 높이 `y`가 미리보기 줄 위인가 — 줄 위아래 `dropSlack`까지.
    /// 밖에서 놓으면 목록 도구는 아무 일 없고, 툴바 아이콘은 빠진다(`drop(source:…)`)
    public static func acceptsDrop(y: Double, stripHeight: Double) -> Bool {
        y >= -dropSlack && y <= stripHeight + dropSlack
    }

    /// ★ 끌던 칸의 가운데 (x, y)에서 놓으면 일어날 일 — 꾹 눌러 끄는 편집의 판정 전부.
    ///
    /// - 줄 위(`acceptsDrop`)면 지금 보이는 페이지(`page`)의 가장 가까운 칸. 거기 놓을 수 없으면(차 있고 뒤에 빈칸 없음) `.noRoom`.
    /// - 줄 밖이면: 툴바 아이콘은 **빠진다**(구절 찾기만 못 뺀다), 목록 도구는 아무 일 없다.
    public static func drop(
        source: ToolbarEditorDragSource, tool: ToolbarTool, x: Double, y: Double, page: Int,
        in saved: ToolbarSlots, stripWidth: Double, stripHeight: Double
    ) -> ToolbarEditorDrop {
        if acceptsDrop(y: y, stripHeight: stripHeight) {
            let position = ToolbarSlotPosition(page: page, index: nearestSlot(x: x, stripWidth: stripWidth))
            return saved.placing(tool, at: position) == nil ? .noRoom : .slot(position)
        }
        switch source {
        case .palette: return .none
        case .toolbar: return tool.isToggleableInSettings ? .remove : .blocked
        }
    }

    /// 끄는 칸을 줄 왼쪽·오른쪽 끝에서 이만큼 안쪽까지 대고 있으면 페이지를 넘긴다(아이폰 홈 화면처럼).
    /// 끝 칸 가운데(가장 좁은 줄에서도 끝에서 약 30pt)보다 바깥이라, 끝 칸에 놓으려고 대고 있는 것으로는 넘기지 않는다
    public static let edgeFlipZone = 16.0
    /// 끝에 이만큼(초) 머물러야 넘긴다 — 지나가기만 하면 넘기지 않는다
    public static let edgeFlipDelay = 0.6

    /// 끄는 칸 가운데 (x, y)가 줄 끝 넘김 띠 안이면 넘어갈 페이지 — 그쪽에 페이지가 없거나 줄 밖(목록 위)이면 nil
    public static func edgeFlipPage(
        x: Double, y: Double, stripWidth: Double, stripHeight: Double, page: Int, pageCount: Int
    ) -> Int? {
        guard acceptsDrop(y: y, stripHeight: stripHeight) else { return nil }
        if x < edgeFlipZone, page > 0 { return page - 1 }
        if x > stripWidth - edgeFlipZone, page < pageCount - 1 { return page + 1 }
        return nil
    }

    /// 도구 목록(격자)에서 (x, y)가 몇 번째 도구 칸인가 — 목록 위·빈 칸·바깥은 nil. `top`은 목록 첫 줄 위쪽, `rowHeight`는 줄 간격 포함 높이
    public static func paletteIndex(
        x: Double, y: Double, top: Double, rowHeight: Double, columns: Int, width: Double, count: Int
    ) -> Int? {
        guard columns > 0, rowHeight > 0, width > 0, y >= top, x >= 0, x < width else { return nil }
        let row = Int((y - top) / rowHeight)
        let column = Int(x / (width / Double(columns)))
        let index = row * columns + column
        return index < count ? index : nil
    }

    /// 누른 x가 몇 번째 칸 위인가 — 칸 폭 안만(사이 틈·바깥은 nil)
    public static func cellIndex(atX x: Double, stripWidth: Double) -> Int? {
        let width = cellWidth(stripWidth: stripWidth)
        return (0..<slotCount).first { index in
            abs(x - cellCenterX(index: index, cellWidth: width, stripWidth: stripWidth)) <= width / 2
        }
    }
}
