// 설정 앱 툴바 도구 편집 — 네이버식 고정 칸 (v1.5.0, 2026-12-07 사장님 결정, PDR `docs/design-reviews/toolbar-pages.md` 「네이버식 고정 칸」).
//
// 위 미리보기는 칸 배치(`toolbarEditorSlots`, 꺼진 구절 찾기만 접음), 아래 목록은 모든 도구(`toolbarEditorPalette`)다.
// 넣기·옮기기·빼기는 `ToolbarSlots`의 함수가 하고, 저장은 `withToolbarEditorSlots` 하나로 한다.
// 앱 타깃은 `swift test`가 닿지 않아 식을 여기 둔다.

public extension KeyboardSettings {

    /// 이 도구가 **툴바에 있는가**(설정 앱 편집기 기준 — 전체 접근·화면 판정은 보지 않는다).
    /// 끌 수 있는 도구는 `disabledTools`가, 구절 찾기는 채움글 > 성경 스위치(`bibleSearchEnabled`)가 정한다.
    func isOnToolbarInEditor(_ tool: ToolbarTool) -> Bool {
        tool.isToggleableInSettings ? !disabledTools.contains(tool) : bibleSearchEnabled
    }

    /// 미리보기에 그릴 칸 배치 — 지금 칸 배치에서 **편집기에 안 보이는 도구(꺼진 구절 찾기)만 접은 것**.
    /// 전체 접근·한 손 키보드 판정은 편집기에서 보지 않는다(키보드와 달리 모든 켜진 도구가 제 칸에 보인다)
    func toolbarEditorSlots() -> ToolbarSlots {
        effectiveToolSlots.collapsing { !isShownInToolbarEditor($0) }
    }

    /// 아래 도구 목록 — 저장 순서와 무관하게 **늘 같은 순서**(`allCases`). 구절 찾기는 켜졌을 때만(꺼지면 아예 안 보인다 — 2026-09-22 지시)
    func toolbarEditorPalette() -> [ToolbarTool] {
        ToolbarTool.allCases.filter(isShownInToolbarEditor)
    }

    /// ★ 미리보기에서 고친 칸 배치를 저장분으로 바꾼 **새 값**.
    ///
    /// - 칸에 있는 도구는 켜짐, 끌 수 있는 도구 중 칸에 없는 것은 꺼짐(`disabledTools` — 이미 꺼져 있던 것의 순서는 지키고 새로 뺀 것은 뒤에).
    /// - 꺼져 접혀 있던 구절 찾기는 **원래 칸 번호에 되꽂는다**(`ToolbarSlots.restoring` — 그 페이지 끝 빈칸 하나를 지운다). 그 페이지 마지막 칸까지
    ///   다른 도구로 찼으면 **끝 칸이 빈 페이지의 끝 칸**에 둔다(접으면 보이는 배치가 그대로 — 켜면 그 자리에서 보인다, 드문 경우로 받아들임).
    ///   두 페이지 끝 칸이 모두 찼을 때만 정규화가 첫 빈칸으로 보낸다.
    /// - 구절 찾기는 `disabledTools`에 절대 넣지 않는다(켜고 끄기는 채움글 > 성경). 칸에서 빠져 와도 정규화가 첫 빈칸에 넣는다.
    /// - 옛 저장 구조(`toolOrder`·`secondPageTools`)도 칸 순서대로 맞춘다 — 옛 함수·옛 판이 읽어도 순서가 어긋나지 않게.
    /// - 미리보기 배치가 지금과 같으면 **그대로 돌려준다**(불필요한 App Group 쓰기·키보드 재로드가 없다).
    func withToolbarEditorSlots(_ shown: ToolbarSlots) -> KeyboardSettings {
        guard shown != toolbarEditorSlots() else { return self }
        // 편집기에 안 보이는 도구가 배치에 섞여 와도 무시한다 — 아래에서 원래 칸에 되꽂는다
        var slots = shown.collapsing { !isShownInToolbarEditor($0) }
        let current = effectiveToolSlots
        for tool in current.allTools where !isShownInToolbarEditor(tool) {
            if let position = current.position(of: tool) {
                slots = slots.restoring(tool, at: position)
            }
            // 원래 페이지의 끝 칸까지 찼으면 **끝 칸이 빈 페이지의 끝 칸**에 — 접으면 보이는 배치가 그대로인 유일한 자리다.
            // (첫 빈칸에 넣으면 그 빈칸이 사용자가 비운 칸일 때 접히며 뒤 도구가 당겨져, 놓은 자리가 어긋나 보인다)
            for page in 0..<ToolbarSlots.pageCount where slots.position(of: tool) == nil {
                slots = slots.restoring(tool, at: ToolbarSlotPosition(page: page, index: ToolbarSlots.slotsPerPage - 1))
            }
        }
        let placed = Set(slots.allTools)
        let newlyOff = ToolbarTool.allCases.filter {
            $0.isToggleableInSettings && !placed.contains($0) && !disabledTools.contains($0)
        }
        var copy = self
        copy.disabledTools = disabledTools.filter { !placed.contains($0) } + newlyOff
        copy.toolSlots = slots
        let normalized = copy.effectiveToolSlots
        copy.toolSlots = normalized
        copy.toolOrder = normalized.allTools + orderedTools.filter { normalized.position(of: $0) == nil }
        copy.secondPageTools = normalized.tools(onPage: 1).compactMap { $0 }
        return copy
    }
}
