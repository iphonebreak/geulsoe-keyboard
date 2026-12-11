import SwiftUI
import KeyboardCore
import TadakDomain

/// 빈자리 버튼에서 일어난 일 — 조립 지점이 `KeypadPositionTapGate`로 판정하고 옮긴다(타이머·저장은 조립 지점 몫).
public enum KeypadSideButtonEvent: Equatable, Sendable {
    /// 지금 버튼에서 손을 뗐다 — 한 번(끔)·두 번(반대쪽) 판정은 게이트가 한다
    case released
    /// 바로 가는 버튼(넓은 화면의 가운데 버튼, 가운데일 때 양쪽 왼쪽·오른쪽 버튼)에서 손을 뗐다 — 기다리지 않고 그 위치로(2026-12-11)
    case releasedDirect(KeypadPosition)
    /// VoiceOver 사용자 지정 동작 — 이 행동을 바로 한다(VoiceOver는 두 번 탭이 곧 실행이라 연속 두 번이 어렵다)
    case action(KeypadPositionTapGate.Action)
}

/// 작은 키패드 옆 빈자리(v1.5.0 W·P, PDR `wide-screen-keypad.md` 4-2·4-3·14-8절).
///
/// 키보드 배경색이고, 버튼 밖을 눌러도 아무 일 없다(입력이 호스트로 넘어가지 않는다 — 지금 좌우 띠와 같다).
/// 버튼은 빈자리의 **키패드에 붙은 쪽** 가장자리(엄지가 닿는 곳)에 세로로 쌓아 세로 가운데에 둔다. 버튼마다 터치 영역 44pt.
/// 어떤 버튼을 둘지는 KeyboardCore `KeypadSideButtonLayout` 한 함수가 정한다 — 넓은 화면 한쪽 = 가운데 버튼(위) + 지금 버튼(아래),
/// 넓은 화면 가운데 = 이 빈자리 쪽으로 가는 버튼 하나, 아이폰 세로 한쪽 = 지금 버튼 하나, 빈자리가 44pt보다 좁으면 없음.
/// 지금 버튼의 아이콘은 두 번 누름의 결과(반대쪽)를 가리키는 한 손 키보드 기호다. 한 번 누름(끔)은 그림에 없다(사장님 결정 2026-11-26).
/// 진동·소리 없음(툴바 도구와 같다). 키패드(`KeyboardLayoutView`)와는 형제라 버튼이 생기고 사라져도 키캡 서브트리는 그대로다.
struct KeypadSideArea: View {

    let placement: KeypadPlacement
    /// 이 빈자리가 키패드의 어느 쪽에 있는가
    let area: KeypadSideButtonLayout.Area
    let height: CGFloat
    let theme: ResolvedTheme
    let onEvent: (KeypadSideButtonEvent) -> Void

    /// 버튼 터치 영역 — HIG 최소 44pt. `KeypadPlacementRule.minimumEmptyWidth`와 같은 수다(빈자리가 이보다 좁으면 버튼을 두지 않는다)
    static let buttonSize = CGFloat(KeypadSideButtonLayout.buttonSize)
    /// 기호 하나일 때 아이콘 크기
    private static let symbolSize: CGFloat = 22

    var body: some View {
        GeometryReader { geometry in
            let buttons = KeypadSideButtonLayout.buttons(for: placement, area: area, areaWidth: Double(geometry.size.width))
            // 키패드에 붙은 쪽 가장자리 — 빈자리가 키패드 왼쪽이면 오른쪽 끝
            ZStack(alignment: area == .left ? .trailing : .leading) {
                // 빈자리 전체가 터치를 받아 삼킨다(배경 칠은 루트가 한다 — 여기는 투명 + 히트 영역만)
                Color.clear
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(buttons, id: \.self) { button($0) }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    @ViewBuilder
    private func button(_ kind: KeypadSideButton) -> some View {
        switch kind {
        case .turnOffOrOpposite:
            sideButton(glyph: .symbol(oppositeIconName)) { onEvent(.released) }
                // 보이는 이름은 애플과 같은 '한 손 키보드'(사장님 결정 2026-11-26 — 설정 앱 줄과 같은 말). 한 번 누름 = 한 손 키보드 끔
                .accessibilityLabel(OneHandedToolIcon.sideButtonName)
                // VoiceOver에서는 두 번 탭이 곧 한 번 누름이라 「두 번 누르면」을 말하지 않는다 — 반대쪽은 사용자 지정 동작으로 고른다
                .accessibilityHint("누르면 한 손 키보드를 꺼요")
                .accessibilityAction(named: Text("끄기")) { onEvent(.action(.turnOff)) }
                .accessibilityAction(named: Text("반대쪽으로")) { onEvent(.action(.moveToOpposite)) }
        case .moveTo(let destination):
            // 아이콘은 갈 위치의 모양 — 가운데는 툴바 도구의 가운데 아이콘과 같은 그리기(`ToolGlyphImage`), 왼쪽·오른쪽은 그쪽 한 손 기호
            sideButton(glyph: OneHandedToolIcon.glyph(for: destination)) { onEvent(.releasedDirect(destination)) }
                // 이름에 갈 곳을 붙인다 — 지금 버튼('한 손 키보드')과 가른다(사장님 결정 2026-12-11). 힌트는 툴바 도구와 같은 문장 그대로
                .accessibilityLabel(OneHandedToolIcon.moveButtonName(to: destination))
                .accessibilityHint(OneHandedToolIcon.moveHint(to: destination))
        }
    }

    private func sideButton(glyph: ToolGlyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ToolGlyphImage(glyph: glyph, symbolSize: Self.symbolSize)
                .foregroundStyle(theme.keyText.opacity(0.85))
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 지금 버튼 — 두 번 누름의 결과 쪽을 가리킨다(키패드가 왼쪽이면 오른쪽 한 손 기호)
    private var oppositeIconName: String {
        placement.position == .right ? "keyboard.onehanded.left" : "keyboard.onehanded.right"
    }
}
