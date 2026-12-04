import TadakDomain

/// 툴바 「한 손 키보드」 도구의 아이콘·VoiceOver 문구(v1.5.0, PDR `docs/design-reviews/wide-screen-keypad.md` 14-4절).
///
/// 아이콘은 **지금 그린 위치**를 보인다(`KeypadPlacement.position` — 아이폰 세로의 가운데는 넓게 그려도 `.middle`).
/// 설정 앱 순서 편집은 `ToolbarTool.oneHanded.symbolName`(왼쪽 한 손 기호) 고정이다.
enum OneHandedToolIcon {

    static func symbolName(for position: KeypadPosition) -> String {
        switch position {
        case .left: "keyboard.onehanded.left"
        case .right: "keyboard.onehanded.right"
        case .middle, .full: "keyboard"
        }
    }

    /// VoiceOver 값 — 설정 앱 목록과 같은 낱말
    static func accessibilityValue(for position: KeypadPosition) -> String {
        position.displayName
    }

    static let accessibilityHint = "누르면 다음 위치로 옮겨요"
}
