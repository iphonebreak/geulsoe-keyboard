import SwiftUI
import KeyboardCore
import TadakDomain

/// 빈자리 버튼에서 일어난 일 — 조립 지점이 `KeypadPositionTapGate`로 판정하고 옮긴다(타이머·저장은 조립 지점 몫).
public enum KeypadSideButtonEvent: Equatable, Sendable {
    /// 버튼에서 손을 뗐다 — 한 번(가운데)·두 번(반대쪽) 판정은 게이트가 한다
    case released
    /// VoiceOver 사용자 지정 동작 — 이 행동을 바로 한다(VoiceOver는 두 번 탭이 곧 실행이라 연속 두 번이 어렵다)
    case action(KeypadPositionTapGate.Action)
}

/// 한쪽 키패드 옆 빈자리(v1.5.0 W·P, PDR `wide-screen-keypad.md` 4-2·4-3).
///
/// 키보드 배경색이고, 눌러도 아무 일 없다(입력이 호스트로 넘어가지 않는다 — 지금 좌우 띠와 같다).
/// 버튼은 **하나** — 빈자리의 **키패드에 붙은 쪽** 가장자리(엄지가 닿는 곳), 세로 가운데. 터치 영역 44pt.
/// 아이콘은 두 번 누름의 결과(반대쪽)를 가리키는 한 손 키보드 기호다. 한 번 누름(가운데)은 그림에 없다 — 설정 앱 보조 글이 알린다.
/// 진동·소리 없음(툴바 도구와 같다).
struct KeypadSideArea: View {

    /// 키패드가 붙은 쪽(`.left`·`.right`) — 빈자리는 그 반대편에 있다
    let keypadPosition: KeypadPosition
    let height: CGFloat
    let theme: ResolvedTheme
    let onEvent: (KeypadSideButtonEvent) -> Void

    /// 버튼 터치 영역 — HIG 최소 44pt. `KeypadPlacementRule.minimumEmptyWidth`와 같은 수다(빈자리가 이보다 좁으면 한쪽에 붙이지 않는다)
    static let buttonSize: CGFloat = 44

    var body: some View {
        ZStack(alignment: keypadPosition == .right ? .trailing : .leading) {
            // 빈자리 전체가 터치를 받아 삼킨다(배경 칠은 루트가 한다 — 여기는 투명 + 히트 영역만)
            Color.clear
                .contentShape(Rectangle())
                .accessibilityHidden(true)
            button
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    private var button: some View {
        Button { onEvent(.released) } label: {
            Image(systemName: iconName)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(theme.keyText.opacity(0.85))
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("자판 위치")
        .accessibilityHint("한 번 누르면 가운데로, 두 번 누르면 반대쪽으로 옮겨요")
        .accessibilityAction(named: Text("가운데로")) { onEvent(.action(.moveToCenter)) }
        .accessibilityAction(named: Text("반대쪽으로")) { onEvent(.action(.moveToOpposite)) }
    }

    /// 두 번 누름의 결과 쪽을 가리킨다 — 키패드가 왼쪽이면 오른쪽 한 손 기호
    private var iconName: String {
        keypadPosition == .right ? "keyboard.onehanded.left" : "keyboard.onehanded.right"
    }
}
