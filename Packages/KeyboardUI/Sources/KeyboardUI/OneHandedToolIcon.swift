import TadakDomain

/// 툴바 도구 버튼에 그릴 모양 — SF Symbol 하나, 또는 여럿을 이은 모양.
enum ToolGlyph: Equatable {
    case symbol(String)
    /// 키보드 양옆에 안쪽을 가리키는 삼각형(가운데 위치 — v1.5.0 사장님 결정 2026-12-04). 치수는 `MiddleGlyph`
    case keyboardBetweenInwardArrows
}

/// 툴바 「한 손 키보드」 도구의 아이콘·VoiceOver 문구(v1.5.0, PDR `docs/design-reviews/wide-screen-keypad.md` 14-4절).
///
/// 아이콘은 **지금 그린 위치**를 보인다(`KeypadPlacement.position` — 아이폰 세로의 가운데는 넓게 그려도 `.middle`).
/// 가운데는 끔(키보드 기호)과 구별되게 키보드 양옆에 안쪽 삼각형을 단다(PDR `toolbar-pages.md` 「가운데 아이콘」).
/// 설정 앱 순서 편집은 `ToolbarTool.oneHanded.symbolName`(왼쪽 한 손 기호) 고정이다.
enum OneHandedToolIcon {

    static func glyph(for position: KeypadPosition) -> ToolGlyph {
        switch position {
        case .left: .symbol("keyboard.onehanded.left")
        case .right: .symbol("keyboard.onehanded.right")
        case .middle: .keyboardBetweenInwardArrows
        case .full: .symbol("keyboard")
        }
    }

    /// 가운데 아이콘 치수 — 좌우 한 손 기호(20pt)와 폭·무게가 비슷한 시안(삼각형 7pt + 키보드 18pt, 간격 1.5pt)
    enum MiddleGlyph {
        static let arrowSize: Double = 7
        static let keyboardSize: Double = 18
        static let spacing: Double = 1.5
        static let leadingArrow = "arrowtriangle.right.fill"
        static let keyboard = "keyboard"
        static let trailingArrow = "arrowtriangle.left.fill"
    }

    /// VoiceOver 값 — 설정 앱 목록과 같은 낱말
    static func accessibilityValue(for position: KeypadPosition) -> String {
        position.displayName
    }

    static let accessibilityHint = "누르면 다음 위치로 옮겨요"
}
