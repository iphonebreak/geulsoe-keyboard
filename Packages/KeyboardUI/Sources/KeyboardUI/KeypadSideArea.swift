import SwiftUI
import KeyboardCore
import TadakDomain

/// 빈자리 버튼에서 일어난 일 — 조립 지점이 `KeypadPositionTapGate`로 판정하고 옮긴다(타이머·저장은 조립 지점 몫).
public enum KeypadSideButtonEvent: Equatable, Sendable {
    /// 버튼에서 손을 뗐다 — 한 번(끔)·두 번(반대쪽) 판정은 게이트가 한다
    case released
    /// VoiceOver 사용자 지정 동작 — 이 행동을 바로 한다(VoiceOver는 두 번 탭이 곧 실행이라 연속 두 번이 어렵다)
    case action(KeypadPositionTapGate.Action)
}

/// 한쪽 키패드 옆 빈자리(v1.5.0 W·P, PDR `wide-screen-keypad.md` 4-2·4-3).
///
/// 키보드 배경색이고, 눌러도 아무 일 없다(입력이 호스트로 넘어가지 않는다 — 지금 좌우 띠와 같다).
/// 버튼은 **하나** — 빈자리의 **키패드에 붙은 쪽** 가장자리(엄지가 닿는 곳), 세로 가운데. 터치 영역 44pt.
/// 아이콘은 두 번 누름의 결과(반대쪽)를 가리키는 한 손 키보드 기호다. 한 번 누름(끔)은 그림에 없다 — 설정 앱에 안내 문구도 없다(사장님 결정 2026-11-26).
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
        // 보이는 이름은 애플과 같은 '한 손 키보드'(사장님 결정 2026-11-26 — 설정 앱 줄과 같은 말). 한 번 누름 = 한 손 키보드 끔(가운데 = 작은 키패드를 가운데에, 1.5.0 14절 — 빈자리 버튼 없음)
        .accessibilityLabel("한 손 키보드")
        // VoiceOver에서는 두 번 탭이 곧 한 번 누름이라 「두 번 누르면」을 말하지 않는다 — 반대쪽은 사용자 지정 동작으로 고른다
        .accessibilityHint("누르면 한 손 키보드를 꺼요")
        .accessibilityAction(named: Text("끄기")) { onEvent(.action(.turnOff)) }
        .accessibilityAction(named: Text("반대쪽으로")) { onEvent(.action(.moveToOpposite)) }
    }

    /// 두 번 누름의 결과 쪽을 가리킨다 — 키패드가 왼쪽이면 오른쪽 한 손 기호
    private var iconName: String {
        keypadPosition == .right ? "keyboard.onehanded.left" : "keyboard.onehanded.right"
    }
}
