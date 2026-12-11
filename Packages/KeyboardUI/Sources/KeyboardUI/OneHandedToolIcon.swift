import SwiftUI
import TadakDomain

/// 툴바 도구 버튼에 그릴 모양 — SF Symbol 하나, 또는 여럿을 이은 모양.
enum ToolGlyph: Equatable {
    case symbol(String)
    /// 키보드 양옆에 안쪽을 가리키는 삼각형(가운데 위치 — v1.5.0 사장님 결정 2026-12-04). 치수는 `MiddleGlyph`
    case keyboardBetweenInwardArrows
}

/// 툴바 「한 손 키보드」 도구의 아이콘·VoiceOver 문구(v1.5.0, PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 14-4절).
///
/// 버튼 아이콘은 **누르면 갈 다음 위치**를 보인다(사장님 결정 2026-12-07 — 예전엔 지금 위치). 지금 위치는
/// `KeypadPlacement.position`(아이폰 세로의 가운데는 넓게 그려도 `.middle`)이고 다음은 `KeypadPosition.cycled`라
/// 왼쪽이면 오른쪽, 오른쪽이면 가운데, 가운데·끔이면 왼쪽 그림이다. VoiceOver 값은 지금 위치, 힌트는 다음 위치를 말한다.
/// 가운데는 끔(키보드 기호)과 구별되게 키보드 양옆에 안쪽 삼각형을 단다(PDR `toolbar-pages.md` 「가운데 아이콘」).
/// 설정 앱 순서 편집은 `ToolbarTool.oneHanded.symbolName`(왼쪽 한 손 기호) 고정이다.
enum OneHandedToolIcon {

    /// 툴바 버튼에 그릴 모양 — 누르면 갈 다음 위치의 모양
    static func buttonGlyph(current: KeypadPosition) -> ToolGlyph {
        glyph(for: current.cycled)
    }

    /// 위치마다의 모양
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

    /// VoiceOver 힌트 — 누르면 갈 위치(순환은 끔으로 가지 않는다)
    static func accessibilityHint(current: KeypadPosition) -> String {
        moveHint(to: current.cycled)
    }

    /// 빈자리 지금 버튼(한 번 = 끄기, 두 번 = 반대쪽)의 VoiceOver 이름 — 애플과 같은 '한 손 키보드'(사장님 결정 2026-11-26, 설정 앱 줄과 같은 말)
    static let sideButtonName = "한 손 키보드"

    /// 빈자리의 바로 가는 버튼(가운데·왼쪽·오른쪽)의 VoiceOver 이름 — 갈 곳을 붙인다(사장님 결정 2026-12-11).
    /// 넓은 화면 한쪽의 가운데 버튼이 바로 아래 지금 버튼과 같은 이름이면 힌트를 끈 사용자가 둘을 가르지 못했다
    static func moveButtonName(to destination: KeypadPosition) -> String {
        switch destination {
        case .left: "한 손 키보드 왼쪽으로"
        case .right: "한 손 키보드 오른쪽으로"
        case .middle: "한 손 키보드 가운데로"
        case .full: "한 손 키보드 끄기"
        }
    }

    /// 그 위치로 옮기는 버튼의 VoiceOver 힌트 — 툴바 도구와 빈자리의 바로 가는 버튼(가운데·왼쪽·오른쪽)이 함께 쓴다
    static func moveHint(to destination: KeypadPosition) -> String {
        switch destination {
        case .left: "누르면 왼쪽으로 옮겨요"
        case .right: "누르면 오른쪽으로 옮겨요"
        case .middle: "누르면 가운데로 옮겨요"
        case .full: "누르면 한 손 키보드를 꺼요"
        }
    }
}

/// 도구 모양 그리기 — 툴바 도구 버튼과 빈자리 버튼이 **같은 그리기**를 쓴다(가운데 아이콘이 둘에서 같은 모양이게, 2026-12-11).
/// 기호 하나는 `symbolSize` medium, 가운데는 안쪽 삼각형 둘 사이에 키보드(`OneHandedToolIcon.MiddleGlyph` 치수 고정).
struct ToolGlyphImage: View {

    let glyph: ToolGlyph
    /// 기호 하나일 때 글꼴 크기 — 툴바 20pt, 빈자리 버튼 22pt
    let symbolSize: CGFloat

    var body: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: symbolSize, weight: .medium))
        case .keyboardBetweenInwardArrows:
            let metrics = OneHandedToolIcon.MiddleGlyph.self
            HStack(spacing: metrics.spacing) {
                Image(systemName: metrics.leadingArrow)
                    .font(.system(size: metrics.arrowSize, weight: .medium))
                Image(systemName: metrics.keyboard)
                    .font(.system(size: metrics.keyboardSize, weight: .medium))
                Image(systemName: metrics.trailingArrow)
                    .font(.system(size: metrics.arrowSize, weight: .medium))
            }
        }
    }
}
