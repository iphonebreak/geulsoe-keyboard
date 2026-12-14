// 설정 앱 툴바 도구 편집 — 네이버식 고정 칸 (v1.5.0, 2026-12-07 사장님 결정, PDR `docs/v1.5.0/design-reviews/toolbar-pages.md` 「네이버식 고정 칸」).
//
// 위 미리보기는 칸 배치(`toolbarEditorSlots`), 아래 목록은 모든 도구(`toolbarEditorPalette`)다.
// 2026-12-08부터 구절 찾기도 다른 도구와 같다 — 목록에 늘 있고, 미리보기에서 접히지 않으며, 끌어내면 빠진다(`disabledTools`).
// 넣기·옮기기·빼기는 `ToolbarSlots`의 함수가 하고, 저장은 `withToolbarEditorSlots` 하나로 한다.
// 앱 타깃은 `swift test`가 닿지 않아 식을 여기 둔다.

public extension KeyboardSettings {

    /// 이 도구가 **툴바에 있는가**(설정 앱 편집기 기준 — 전체 접근·화면 판정은 보지 않는다). 모든 도구를 `disabledTools`가 정한다
    /// (구절 찾기도 — 2026-12-08, 그 전에는 채움글 > 성경 스위치가 정했다. 스위치는 이제 기능만 켜고 끈다)
    func isOnToolbarInEditor(_ tool: ToolbarTool) -> Bool {
        !disabledTools.contains(tool)
    }

    /// 미리보기에 그릴 칸 배치 — 지금 칸 배치 그대로. 전체 접근·한 손 키보드·비밀번호 칸 판정은 편집기에서 보지 않는다
    /// (키보드와 달리 모든 켜진 도구가 제 칸에 보인다. 예전에는 꺼진 구절 찾기를 여기서 접었다 — 2026-12-08에 없앴다)
    func toolbarEditorSlots() -> ToolbarSlots {
        effectiveToolSlots
    }

    /// 아래 도구 목록 — 저장 순서와 무관하게 **늘 같은 순서**(`allCases`), 모든 도구(구절 찾기도 늘 — 2026-12-08)
    func toolbarEditorPalette() -> [ToolbarTool] {
        ToolbarTool.allCases
    }

    /// ★ 미리보기에서 고친 칸 배치를 저장분으로 바꾼 **새 값**.
    ///
    /// - 칸에 있는 도구는 켜짐, 칸에 없는 도구는 꺼짐(`disabledTools` — 이미 꺼져 있던 것의 순서는 지키고 새로 뺀 것은 뒤에).
    ///   구절 찾기도 같다(2026-12-08 — 예전에는 꺼짐 목록에 넣지 않고 꺼져 접힌 칸을 원래 번호에 되꽂았다).
    /// - 옛 저장 구조(`toolOrder`·`secondPageTools`)도 칸 순서대로 맞춘다 — 옛 함수·옛 판이 읽어도 순서가 어긋나지 않게.
    /// - 미리보기 배치가 지금과 같으면 **그대로 돌려준다**(불필요한 App Group 쓰기·키보드 재로드가 없다).
    func withToolbarEditorSlots(_ shown: ToolbarSlots) -> KeyboardSettings {
        guard shown != toolbarEditorSlots() else { return self }
        let placed = Set(shown.allTools)
        let newlyOff = ToolbarTool.allCases.filter { !placed.contains($0) && !disabledTools.contains($0) }
        var copy = self
        copy.disabledTools = disabledTools.filter { !placed.contains($0) } + newlyOff
        copy.toolSlots = shown
        let normalized = copy.effectiveToolSlots
        copy.toolSlots = normalized
        copy.toolOrder = normalized.allTools + orderedTools.filter { normalized.position(of: $0) == nil }
        copy.secondPageTools = normalized.tools(onPage: 1).compactMap { $0 }
        return copy
    }
}
