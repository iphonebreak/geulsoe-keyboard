// 설정 앱 툴바 순서 편집 — 두 줄(1페이지·2페이지) 배치와 끌기 자리 계산 (v1.5.0, PDR `docs/design-reviews/toolbar-pages.md` 「설정 앱 편집」).
//
// 앱 타깃(`App/Settings/ToolbarOrderPreview.swift`)은 `swift test`가 닿지 않는다. 칸 폭·칸 가운데·놓을 자리 판정을 여기 두어
// 화면과 시험(`ToolbarPageEditorLayoutTests`)이 같은 함수를 부른다 — `ToolbarStripLabel`과 같은 이유.
// 단위는 pt, 좌표는 두 줄을 함께 담은 컨테이너 기준이다.

/// 끌어 놓을 자리 — 어느 줄의 몇 번째
public struct ToolbarPageSlot: Equatable, Sendable {
    public var onSecondPage: Bool
    public var index: Int

    public init(onSecondPage: Bool, index: Int) {
        self.onSecondPage = onSecondPage
        self.index = index
    }
}

/// 두 줄 각각의 도구 순서. 끌기 중이면 끌리는 도구를 놓을 자리에 넣은 **가상 배치**다.
public struct ToolbarPageArrangement: Equatable, Sendable {
    public var first: [ToolbarTool]
    public var second: [ToolbarTool]

    public init(first: [ToolbarTool], second: [ToolbarTool]) {
        self.first = first
        self.second = second
    }

    public func tools(onSecondPage: Bool) -> [ToolbarTool] { onSecondPage ? second : first }

    /// 칸 폭을 정하는 칸 수 — 두 줄 중 긴 쪽(두 줄 칸 폭을 같게 맞춘다), 둘 다 비어도 1
    public var cellCount: Int { max(first.count, second.count, 1) }

    public func slot(of tool: ToolbarTool) -> ToolbarPageSlot? {
        if let index = first.firstIndex(of: tool) { return ToolbarPageSlot(onSecondPage: false, index: index) }
        if let index = second.firstIndex(of: tool) { return ToolbarPageSlot(onSecondPage: true, index: index) }
        return nil
    }

    /// `tool`을 빼서 `slot`에 넣은 새 배치 — 번호가 범위 밖이면 그 줄 끝(또는 앞)
    public func moving(_ tool: ToolbarTool, to slot: ToolbarPageSlot) -> ToolbarPageArrangement {
        var result = self
        result.first.removeAll { $0 == tool }
        result.second.removeAll { $0 == tool }
        if slot.onSecondPage {
            result.second.insert(tool, at: min(max(slot.index, 0), result.second.count))
        } else {
            result.first.insert(tool, at: min(max(slot.index, 0), result.first.count))
        }
        return result
    }
}

/// 칸 폭·칸 가운데·놓을 자리
public enum ToolbarPageEditorLayout {
    /// 줄 바탕 안쪽 좌우 여백
    public static let stripInset = 8.0
    /// 칸 사이 간격
    public static let cellSpacing = 6.0
    /// 칸 폭 상한 — 아이패드에서 과하게 벌어지지 않게
    public static let cellMaxWidth = 84.0
    /// 줄 경계를 넘을 때의 이력 — 경계 근처에서 손이 떨려도 대상 줄이 왕복하지 않는다
    public static let pageSwitchHysteresis = 8.0
    /// 칸 경계 이력(칸 단위) — 한 칸 올라선 뒤 0.4~1.6칸 사이에서는 자리가 그대로다(1.2칸 불감대)
    public static let slotHysteresis = 0.6

    /// 칸 폭 = `min(84, (줄 폭 − 안쪽 여백×2 − 간격×(n−1)) ÷ n)`. 0칸은 1칸으로 본다
    public static func cellWidth(stripWidth: Double, count: Int) -> Double {
        let n = Double(max(count, 1))
        let inner = stripWidth - stripInset * 2 - cellSpacing * (n - 1)
        return max(1, min(cellMaxWidth, inner / n))
    }

    /// 한 줄에 `count`칸을 가운데로 모았을 때 `index`번 칸의 가운데 x — 키보드 도구 행도 가운데로 모은다
    public static func cellCenterX(index: Int, count: Int, cellWidth: Double, stripWidth: Double) -> Double {
        let total = Double(count) * cellWidth + Double(max(count - 1, 0)) * cellSpacing
        return (stripWidth - total) / 2 + cellWidth / 2 + Double(index) * (cellWidth + cellSpacing)
    }

    /// 끌던 칸의 가운데(`x`·`y`)로 놓을 자리를 고른다.
    ///
    /// 줄: 두 줄 가운데의 중간(`pageBoundaryY`)을 **이력 8pt**를 두고 넘어야 바뀐다. 자리: 그 줄에 들어갈 칸 수로 자리 가운데를 내고,
    /// 지금 자리에서 0.6칸 넘게 가야 한 칸 옮긴다(`round()`만 쓰면 0.5 지점에서 손 떨림 한 픽셀에 자리가 왕복한다).
    /// 대상 줄이 그대로면 자리 가운데도 그대로라(칸 수가 같다) 칸이 비키는 것이 다시 목표를 흔들지 않는다.
    /// 줄이 바뀌는 순간(또는 `current`가 없을 때)에는 가장 가까운 칸으로 반올림한다.
    public static func targetSlot(
        x: Double, y: Double, current: ToolbarPageSlot?, tool: ToolbarTool,
        in saved: ToolbarPageArrangement, stripWidth: Double, pageBoundaryY: Double
    ) -> ToolbarPageSlot {
        var onSecond = current?.onSecondPage ?? false
        if onSecond, y < pageBoundaryY - pageSwitchHysteresis { onSecond = false }
        if !onSecond, y > pageBoundaryY + pageSwitchHysteresis { onSecond = true }

        let virtual = saved.moving(tool, to: ToolbarPageSlot(onSecondPage: onSecond, index: 0))
        let count = virtual.tools(onSecondPage: onSecond).count
        let width = cellWidth(stripWidth: stripWidth, count: virtual.cellCount)
        let step = width + cellSpacing
        let firstCenter = cellCenterX(index: 0, count: count, cellWidth: width, stripWidth: stripWidth)
        let raw = (x - firstCenter) / step

        var index: Int
        if let current, current.onSecondPage == onSecond {
            index = min(current.index, count - 1)
            while raw > Double(index) + slotHysteresis, index < count - 1 { index += 1 }
            while raw < Double(index) - slotHysteresis, index > 0 { index -= 1 }
        } else {
            index = min(max(Int(raw.rounded()), 0), count - 1)
        }
        return ToolbarPageSlot(onSecondPage: onSecond, index: index)
    }
}
