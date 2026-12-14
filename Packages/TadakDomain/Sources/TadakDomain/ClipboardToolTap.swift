/// 툴바 '클립보드'를 눌렀을 때 **무엇을 할지** (2026-12-09 사장님 결정 — 도구가 전체 접근과 무관하게 늘 보인다).
///
/// 사장님 원문: 「전체 권한이 없으면 툴바 도구설정에 클립보드를 넣어도 툴바에 아이콘이 안뜨냐? 클립보드 아이콘을 툴바에 뜨도록 하고
/// 누르면 전체권한이 없다고 표시 할수 없는가?」. 예전에는 전체 접근이 없으면 칸 자체를 접었다(`KeyboardSettings.toolPages`).
/// 이제 칸은 툴바 편집(`disabledTools`)만 정하고, 전체 접근이 없을 때 누르면 기록 판 대신 **안내 판**이 열린다 —
/// 구절 찾기 꺼짐 판과 같은 모양(자판 자리, 가운데 두 줄 `ClipboardToolText.fullAccessRequiredLines`, '돌아가기').
///
/// ★ 안내 판을 여는 경로는 클립보드를 **읽지 않고** App Group에 **쓰지 않는다** — 그 일은 기록 판을 여는 쪽에만 있다.
///
/// 판정은 여기 한 곳이다 — 익스텐션 타깃은 `swift test`가 닿지 않아서(`BibleSearchToolTap`과 같은 이유).
/// 설계: `docs/v1.5.0/design-reviews/clipboard-tool-always-visible.md`
public enum ClipboardToolTap: Equatable, Sendable {
    /// 열린 판(기록 판·안내 판)을 닫는다
    case closePanel
    /// 클립보드 기록 판을 연다 — 전체 접근이 있을 때만
    case openHistoryPanel
    /// 안내 판을 연다 — 전체 접근이 없을 때. 클립보드를 읽지 않는다
    case openFullAccessPanel

    /// - Parameters:
    ///   - isPanelOpen: 클립보드 판(어느 판이든)이 지금 열려 있는가 — '돌아가기'도 같은 탭이라 열려 있으면 닫는다
    ///   - hasFullAccess: 키보드의 `hasFullAccess`
    public static func action(isPanelOpen: Bool, hasFullAccess: Bool) -> ClipboardToolTap {
        if isPanelOpen { return .closePanel }
        return hasFullAccess ? .openHistoryPanel : .openFullAccessPanel
    }
}

/// 클립보드 도구 안내 판의 문구 — 키보드가 그리고 시험이 본다(`BibleSearchText`와 같은 이유로 도메인에 둔다).
public enum ClipboardToolText {

    /// 전체 접근이 없을 때 클립보드 도구를 누르면 열리는 **안내 판** 가운데 두 줄(2026-12-09 사장님 결정).
    /// 둘째 줄의 자리는 설정 앱 '툴바' 탭 '클립보드' 절의 '전체 접근 켜는 방법 보기' 버튼이다(`App/Settings/ToolbarTab.swift`).
    public static let fullAccessRequiredLines = [
        "클립보드는 전체 접근을 허용해야 쓸 수 있어요",
        "글쇠 앱 툴바 탭의 클립보드에서 켜는 방법을 볼 수 있어요",
    ]

    /// 안내 판이 열릴 때 VoiceOver가 읽는 알림 — 두 줄을 한 문장씩 마침표로 잇는다(줄바꿈은 소리로 나지 않는다)
    public static var fullAccessRequiredNotice: String { fullAccessRequiredLines.joined(separator: ". ") }
}
