import Foundation
import TadakDomain

/// 빈자리 버튼 누름 판정 — **한 번 누르면 끔(넓게), 두 번 누르면 반대쪽으로**(v1.5.0 W6, PDR `wide-screen-keypad.md` 4-3절).
///
/// 한 번 누름은 두 번 누름을 기다리는 시간(`doubleTapWindow`)이 지난 뒤에 동작한다 — 첫 누름에 바로 넓게 바꾸면
/// 빈자리가 사라져 둘째 누름이 받을 곳이 없다. 순수 상태기계이고 시간은 인자로 받는다(천지인·단모음 `JamoSource.accept(key:at:)`와
/// 같은 주입 방식). 타이머는 UI 몫이다 — `release`가 nil을 내면 `pendingDeadline`에 타이머를 걸고 그때 `expire`를 부른다.
///
/// | 입력 | 결과 |
/// |---|---|
/// | 대기 없음 + 손 뗌 | 대기 시작(마감 = t + 0.3), nil |
/// | 대기 중 + 손 뗌, t ≤ 마감 | `.moveToOpposite`, 대기 취소 |
/// | 대기 중 + 손 뗌, t > 마감(타이머가 늦었다) | `.turnOff`, 이 누름은 소비(둘째로도 첫째로도 치지 않음) |
/// | 대기 중 + 타이머, t ≥ 마감 | `.turnOff` |
/// | 행동 뒤 0.3초 안 손 뗌 | 무시(「세 번 → 반대쪽 한 번」) |
/// | `cancel`(키 누름·키보드 내림) | 대기를 버린다 — 아무 일 없음 |
public struct KeypadPositionTapGate: Equatable, Sendable {

    public enum Action: Equatable, Sendable {
        /// 한 손 키보드 끄기(넓게) — 1.5.0 개정 전 이름은 `moveToCenter`였다(그때는 끔을 「가운데」라 불렀다)
        case turnOff
        case moveToOpposite

        /// 지금 위치에서 이 행동으로 옮길 위치
        public func destination(from current: KeypadPosition) -> KeypadPosition {
            switch self {
            case .turnOff: .full
            case .moveToOpposite: current.opposite
            }
        }
    }

    /// 두 번 누름 대기(초) — 실기 손맛으로 조정한다
    public static let doubleTapWindow: TimeInterval = 0.3

    /// 첫 누름 뒤 두 번째 누름을 받는 마감. 대기 중이 아니면 nil — UI가 이 시각에 타이머를 건다
    public private(set) var pendingDeadline: TimeInterval?
    /// 이 시각까지 들어온 누름은 무시한다(마지막 행동 + `doubleTapWindow`)
    private var ignoresReleasesUntil: TimeInterval?

    public init() {}

    /// 버튼에서 손을 뗐다
    public mutating func release(at time: TimeInterval) -> Action? {
        if let ignoresReleasesUntil, time <= ignoresReleasesUntil { return nil }
        ignoresReleasesUntil = nil
        guard let deadline = pendingDeadline else {
            pendingDeadline = time + Self.doubleTapWindow
            return nil
        }
        return act(time <= deadline ? .moveToOpposite : .turnOff, at: time)
    }

    /// 마감 타이머가 울렸다. 대기 중이고 마감이 지났을 때만 끈다(넓게)
    public mutating func expire(at time: TimeInterval) -> Action? {
        guard let deadline = pendingDeadline, time >= deadline else { return nil }
        return act(.turnOff, at: time)
    }

    /// 대기를 버린다 — 키를 눌렀거나 키보드가 내려갔다(아무 일 없음)
    public mutating func cancel() {
        pendingDeadline = nil
    }

    private mutating func act(_ action: Action, at time: TimeInterval) -> Action {
        pendingDeadline = nil
        ignoresReleasesUntil = time + Self.doubleTapWindow
        return action
    }
}
