import SwiftUI
import KeyboardCore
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
/// `KeypadPlacement.position`(아이폰 세로에 저장된 가운데는 끔 — 16절)이고 다음은 `KeypadPlacement.toolDestination`이다:
/// 넓은 화면은 왼쪽이면 오른쪽, 오른쪽이면 가운데, 가운데면 끔(키보드 기호), 끔이면 왼쪽 그림. 아이폰 세로는 가운데를 건너뛰어
/// 오른쪽이면 끔, 끔(저장된 가운데 포함)이면 왼쪽(2026-12-13, **2026-12-22 개정 — 순환에 끔이 든다**). 가운데를 넣을지는 KeyboardCore `KeypadPlacement.Kind.offersMiddle` 한 곳이 정한다 — 실제로 옮기는
/// `KeypadPositionModel.advance(kind:)`와 같은 식이다. VoiceOver 값은 지금 위치, 힌트는 다음 위치를 말한다.
/// 가운데는 끔(키보드 기호)과 구별되게 키보드 양옆에 안쪽 삼각형을 단다(PDR `toolbar-pages.md` 「가운데 아이콘」).
/// 설정 앱 순서 편집은 `ToolbarTool.oneHanded.symbolName`(왼쪽 한 손 기호) 고정이다.
enum OneHandedToolIcon {

    /// 툴바 버튼에 그릴 모양 — 누르면 갈 다음 위치의 모양
    static func buttonGlyph(for placement: KeypadPlacement) -> ToolGlyph {
        glyph(for: placement.toolDestination)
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

    /// VoiceOver 값 — 지금 위치, 설정 앱 목록과 같은 낱말(아이폰 세로에 저장된 가운데는 배치가 끔으로 내린다)
    static func accessibilityValue(for placement: KeypadPlacement) -> String {
        placement.position.displayName
    }

    /// VoiceOver 힌트 — 누르면 갈 위치(순환의 끝에서는 '누르면 한 손 키보드를 꺼요' — 2026-12-22)
    static func accessibilityHint(for placement: KeypadPlacement) -> String {
        moveHint(to: placement.toolDestination)
    }

    /// 그 위치로 옮기는 VoiceOver 힌트 — 툴바 도구가 갈 위치로 쓴다(끔으로 갈 때는 끈다고 말한다)
    static func moveHint(to destination: KeypadPosition) -> String {
        switch destination {
        case .left: "누르면 왼쪽으로 옮겨요"
        case .right: "누르면 오른쪽으로 옮겨요"
        case .middle: "누르면 가운데로 옮겨요"
        case .full: "누르면 한 손 키보드를 꺼요"
        }
    }
}

/// 도구 모양 그리기 — 툴바 도구 버튼(2026-12-11에 빈자리 버튼과 함께 쓰려고 뺐다, 빈자리 버튼은 2026-12-12 삭제).
/// 기호 하나는 `symbolSize` medium, 가운데는 안쪽 삼각형 둘 사이에 키보드(`OneHandedToolIcon.MiddleGlyph` 치수 고정).
struct ToolGlyphImage: View {

    let glyph: ToolGlyph
    /// 기호 하나일 때 글꼴 크기 — 툴바 20pt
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
