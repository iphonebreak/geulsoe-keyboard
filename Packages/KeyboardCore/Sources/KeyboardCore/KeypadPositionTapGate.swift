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
/// | 바로 가는 버튼 손 뗌(`releaseDirect`) | 그 위치로 **바로**(`.moveTo`), 대기 중이던 한 번 누름은 버린다(끄기가 뒤늦게 돌지 않게) |
/// | 행동 뒤 0.3초 안 바로 가는 버튼 손 뗌 | 무시 — 무시 구간은 지금 버튼과 **함께 쓴다**(어느 버튼이든 연달아 옮기지 않는다) |
/// | 바로 가는 행동 뒤 0.3초 안에 시작한 키 누름 | 받지 않는다(`acceptsKeyPress` 거짓) — 지금 버튼 행동 뒤에는 받는다 |
///
/// 바로 가는 버튼(2026-12-11 사장님 결정, PDR 14-8절): 넓은 화면 한쪽일 때의 **가운데** 버튼, 넓은 화면 가운데일 때 양쪽 빈자리의 **왼쪽·오른쪽** 버튼.
///
/// **옮긴 뒤 0.3초 키 무시(바로 가는 버튼만, 2026-12-11 사장님 결정):** 바로 가는 버튼은 첫 누름에 키패드를 옮기므로, 빠르게 두 번 누르면
/// 둘째 누름이 옮겨 온 키패드의 키(가운데 → 왼쪽이면 오른쪽 끝 열 = 지우기 키 근처)에 떨어진다. 그래서 바로 가는 행동 뒤
/// `keyPressIgnoreWindow` 안에 **시작한** 키 누름은 받지 않는다(`acceptsKeyPress`) — 키캡이 닿을 때 한 번 묻고 그 누름 전체를 버린다.
/// 지금 버튼(한 번 = 끄기, 두 번 = 반대쪽)·툴바 도구·VoiceOver 동작으로 옮긴 뒤에는 막지 않는다(지금 버튼은 첫 누름에 화면이 바뀌지 않는다).
public struct KeypadPositionTapGate: Equatable, Sendable {

    public enum Action: Equatable, Sendable {
        /// 한 손 키보드 끄기(넓게) — 1.5.0 개정 전 이름은 `moveToCenter`였다(그때는 끔을 「가운데」라 불렀다)
        case turnOff
        case moveToOpposite
        /// 바로 가는 버튼 — 그 위치로(가운데·왼쪽·오른쪽, 2026-12-11)
        case moveTo(KeypadPosition)

        /// 지금 위치에서 이 행동으로 옮길 위치
        public func destination(from current: KeypadPosition) -> KeypadPosition {
            switch self {
            case .turnOff: .full
            case .moveToOpposite: current.opposite
            case .moveTo(let destination): destination
            }
        }
    }

    /// 두 번 누름 대기(초) — 실기 손맛으로 조정한다
    public static let doubleTapWindow: TimeInterval = 0.3

    /// 첫 누름 뒤 두 번째 누름을 받는 마감. 대기 중이 아니면 nil — UI가 이 시각에 타이머를 건다
    public private(set) var pendingDeadline: TimeInterval?
    /// 이 시각까지 들어온 누름은 무시한다(마지막 행동 + `doubleTapWindow`)
    private var ignoresReleasesUntil: TimeInterval?

    /// 바로 가는 버튼으로 옮긴 뒤 키 누름을 받지 않는 시간(초) — 빈자리 버튼 무시 구간과 같은 0.3초
    public static let keyPressIgnoreWindow: TimeInterval = 0.3
    /// 이 시각까지 **시작한** 키 누름은 받지 않는다(마지막 바로 가는 행동 + `keyPressIgnoreWindow`). 지금 버튼·툴바 도구는 걸지 않는다
    private var ignoresKeyPressesUntil: TimeInterval?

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

    /// 바로 가는 버튼(가운데·왼쪽·오른쪽)에서 손을 뗐다 — 두 번 누름을 기다리지 않는다.
    /// 지금 버튼의 한 번 누름 대기가 걸려 있으면 버린다(늦게 울린 타이머가 끄기를 내지 않게). 행동 뒤 무시 구간은 지금 버튼과 같다.
    public mutating func releaseDirect(to destination: KeypadPosition, at time: TimeInterval) -> Action? {
        if let ignoresReleasesUntil, time <= ignoresReleasesUntil { return nil }
        ignoresReleasesUntil = nil
        ignoresKeyPressesUntil = time + Self.keyPressIgnoreWindow
        return act(.moveTo(destination), at: time)
    }

    /// `time`에 시작한 키 누름을 받나 — 바로 가는 버튼으로 옮긴 뒤 `keyPressIgnoreWindow` 안(마감 시각 포함)이면 거짓.
    /// 키캡은 **닿을 때 한 번만** 묻는다 — 받지 않은 누름은 0.3초가 지나도 끝까지 버리고, 받은 누름은 도중에 거두지 않는다
    public func acceptsKeyPress(at time: TimeInterval) -> Bool {
        guard let ignoresKeyPressesUntil else { return true }
        return time > ignoresKeyPressesUntil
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
