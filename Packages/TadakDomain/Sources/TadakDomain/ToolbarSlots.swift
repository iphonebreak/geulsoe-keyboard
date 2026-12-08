// 툴바 네이버식 고정 칸 (v1.5.0, 2026-12-07 사장님 결정, PDR `docs/design-reviews/toolbar-pages.md` 「네이버식 고정 칸」).
//
// 한 페이지 6칸 × 두 페이지, 칸마다 도구 하나 또는 빈칸. 키보드 툴바·설정 앱 미리보기가 같은 칸 배치를 그린다.
// 놓기 규칙(빈칸 = 그 칸, 차 있으면 뒤로 밀기, 밀 빈칸이 없으면 못 놓음)과 키보드의 접기(안 보이는 도구 칸을 빼고 당김)가 여기 있다.

/// 칸 자리 — 몇 페이지(0 = 1페이지)의 몇째 칸(0부터)
public struct ToolbarSlotPosition: Hashable, Sendable {
    public var page: Int
    public var index: Int

    public init(page: Int, index: Int) {
        self.page = page
        self.index = index
    }
}

/// 두 페이지 × 6칸의 도구 배치. 값을 바꾸는 함수는 모두 **새 값**을 돌려준다.
public struct ToolbarSlots: Equatable, Sendable {
    /// 페이지 수 — 툴바는 두 페이지 고정(사장님 결정 2026-12-04)
    public static let pageCount = 2
    /// 한 페이지 칸 수(사장님 결정 2026-12-07 — 도구 7개를 두 페이지 12칸에)
    public static let slotsPerPage = 6

    /// 늘 `pageCount` × `slotsPerPage`. 한 도구는 한 칸에만 있다
    public private(set) var pages: [[ToolbarTool?]]

    /// 모양을 맞춘다 — 페이지·칸이 모자라면 빈칸으로 채우고 넘치면 자른다. 같은 도구가 또 나오면 뒤엣것은 빈칸
    public init(pages: [[ToolbarTool?]]) {
        var seen = Set<ToolbarTool>()
        self.pages = (0..<Self.pageCount).map { page in
            let source = page < pages.count ? pages[page] : []
            return (0..<Self.slotsPerPage).map { index in
                guard index < source.count, let tool = source[index], seen.insert(tool).inserted else { return nil }
                return tool
            }
        }
    }

    /// 페이지마다 앞 칸부터 채운다. 한 페이지가 넘치면 넘친 도구를 다음 페이지 앞에 넣는다(마지막 페이지에서 넘친 것은 버린다)
    public static func packed(_ pageTools: [[ToolbarTool]]) -> ToolbarSlots {
        var overflow: [ToolbarTool] = []
        var pages: [[ToolbarTool?]] = []
        for page in 0..<pageCount {
            let tools = overflow + (page < pageTools.count ? pageTools[page] : [])
            pages.append(Array(tools.prefix(slotsPerPage)))
            overflow = Array(tools.dropFirst(slotsPerPage))
        }
        return ToolbarSlots(pages: pages)
    }

    public func tools(onPage page: Int) -> [ToolbarTool?] { pages[page] }

    public subscript(position: ToolbarSlotPosition) -> ToolbarTool? { pages[position.page][position.index] }

    /// 칸 순서대로(1페이지 → 2페이지) 놓인 도구들
    public var allTools: [ToolbarTool] { pages.flatMap { $0 }.compactMap { $0 } }

    public func position(of tool: ToolbarTool) -> ToolbarSlotPosition? {
        for (page, slots) in pages.enumerated() {
            if let index = slots.firstIndex(of: tool) { return ToolbarSlotPosition(page: page, index: index) }
        }
        return nil
    }

    private static func isValid(_ position: ToolbarSlotPosition) -> Bool {
        (0..<pageCount).contains(position.page) && (0..<slotsPerPage).contains(position.index)
    }

    /// `tool`의 칸을 빈칸으로 — 없으면 그대로
    public func removing(_ tool: ToolbarTool) -> ToolbarSlots {
        guard let position = position(of: tool) else { return self }
        var result = self
        result.pages[position.page][position.index] = nil
        return result
    }

    /// ★ `tool`을 집어(원래 칸은 빈칸) `position`에 놓은 새 배치 — 놓을 수 없으면 nil.
    ///
    /// - 빈칸이면 그 칸에 넣는다. 다른 도구는 움직이지 않는다.
    /// - 차 있으면 그 칸부터 뒤 도구들을 한 칸씩 밀고, **처음 나오는 빈칸**에서 멈춘다(사장님 결정 「뒤로 밀기」).
    /// - 그 칸 뒤로 페이지 끝까지 빈칸이 없으면 놓을 수 없다(사장님 결정 — 꽉 찬 페이지에서는 왼쪽으로만 옮겨진다).
    ///   같은 페이지에서 집었으면 집은 칸이 빈칸이라, 그 칸이 놓을 칸 뒤에 있을 때 밀림을 받는다.
    /// 배치에 없던 도구(목록에서 끌어 옴)는 넣기만 한다.
    public func placing(_ tool: ToolbarTool, at position: ToolbarSlotPosition) -> ToolbarSlots? {
        guard Self.isValid(position) else { return nil }
        var result = removing(tool)
        var page = result.pages[position.page]
        if page[position.index] != nil {
            guard let blank = page[(position.index + 1)...].firstIndex(where: { $0 == nil }) else { return nil }
            for index in stride(from: blank, to: position.index, by: -1) {
                page[index] = page[index - 1]
            }
        }
        page[position.index] = tool
        result.pages[position.page] = page
        return result
    }

    /// 같은 페이지에서 옆 칸(`delta`만큼)과 자리를 바꾼 새 배치(VoiceOver 「왼쪽으로·오른쪽으로 이동」) — 옆이 빈칸이면 그 칸으로.
    /// 도구가 없거나 페이지 끝을 넘으면 nil
    public func swapping(_ tool: ToolbarTool, by delta: Int) -> ToolbarSlots? {
        guard let from = position(of: tool) else { return nil }
        let target = ToolbarSlotPosition(page: from.page, index: from.index + delta)
        guard delta != 0, Self.isValid(target) else { return nil }
        var result = self
        result.pages[from.page].swapAt(from.index, target.index)
        return result
    }

    /// `tool`을 집어 `page`의 **첫 빈칸**에 넣은 새 배치 — 빈칸이 없으면 nil
    public func placingAtFirstBlank(_ tool: ToolbarTool, onPage page: Int) -> ToolbarSlots? {
        guard (0..<Self.pageCount).contains(page) else { return nil }
        var result = removing(tool)
        guard let blank = result.pages[page].firstIndex(where: { $0 == nil }) else { return nil }
        result.pages[page][blank] = tool
        return result
    }

    /// 숨은 도구(`isHidden`)의 칸을 빼고 뒤 칸을 당겨, 페이지 끝에 빈칸을 붙인 배치(사장님 결정 「칸을 접어 당김」).
    /// 사용자가 비운 칸은 그대로 빈칸이다
    public func collapsing(_ isHidden: (ToolbarTool) -> Bool) -> ToolbarSlots {
        ToolbarSlots(pages: pages.map { page in
            page.filter { tool in tool.map { !isHidden($0) } ?? true }
        })
    }

    /// `collapsing`으로 접었던 `tool`을 원래 칸 번호(`position`)에 되꽂은 배치 — 그 페이지의 **끝 칸 빈칸 하나**를 지우고 넣는다.
    /// 그래서 되꽂은 배치를 다시 접으면 이 배치와 같다. 끝 칸이 차 있으면 그 페이지에 넣을 자리가 없어 그대로 돌려준다
    /// (부르는 쪽의 정규화가 첫 빈칸으로 보낸다)
    public func restoring(_ tool: ToolbarTool, at slot: ToolbarSlotPosition) -> ToolbarSlots {
        guard Self.isValid(slot), position(of: tool) == nil,
              let last = pages[slot.page].last, last == nil else { return self }
        var page = pages[slot.page]
        page.removeLast()
        page.insert(tool, at: slot.index)
        var result = self
        result.pages[slot.page] = page
        return result
    }
}

// MARK: 저장 형식 — 문자열 12개(1페이지 6칸 → 2페이지 6칸, 빈칸은 "")

extension ToolbarSlots: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String].self)
        let tools = raw.map { ToolbarTool(rawValue: $0) }
        self.init(pages: (0..<Self.pageCount).map { page in
            Array(tools.dropFirst(page * Self.slotsPerPage).prefix(Self.slotsPerPage))
        })
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(pages.flatMap { $0 }.map { $0?.rawValue ?? "" })
    }
}
