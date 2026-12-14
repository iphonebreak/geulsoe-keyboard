import TadakDomain

/// 클립보드 판(자판 자리)에 무엇을 그리나 — `KeyboardViewState.clipboardPanelKind`.
///
/// 기록 판 말고 하나는 **안내 판**이다 — 전체 접근이 없을 때 클립보드 도구를 누르면 열린다(2026-12-09 사장님 결정).
/// 항목 목록·'모두 지우기' 없이 가운데 두 줄과 '돌아가기'만 있다(구절 찾기 꺼짐 판·클립보드 판 빈 상태와 같은 모양).
/// 플래그 둘이 아니라 값 하나라 기록 판과 안내 판이 동시에 켜질 수 없다(`BibleSearchPanelContent`와 같은 이유).
/// KeyboardCore의 `ClipboardPanelContent`(기록 판의 읽기·항목 판정)와는 다른 것이다.
/// 설계: `docs/v1.5.0/design-reviews/clipboard-tool-always-visible.md`
public enum ClipboardPanelKind: Equatable, Sendable {
    /// 클립보드 기록 판(항목 목록, 비었으면 빈 상태 안내)
    case history
    /// 전체 접근 안내 판 — 가운데 '클립보드는 전체 접근을 허용해야 쓸 수 있어요' / '글쇠 앱 툴바 탭의 클립보드에서 켜는 방법을 볼 수 있어요'
    case fullAccessRequired

    /// 가운데 안내 줄 — 기록 판이면 nil(목록이나 빈 상태를 그린다)
    public var messageLines: [String]? {
        switch self {
        case .history: nil
        case .fullAccessRequired: ClipboardToolText.fullAccessRequiredLines
        }
    }

    /// 판이 열릴 때 VoiceOver가 한 번 읽는 알림 — 기록 판이면 nil
    public var announcement: String? {
        switch self {
        case .history: nil
        case .fullAccessRequired: ClipboardToolText.fullAccessRequiredNotice
        }
    }
}
