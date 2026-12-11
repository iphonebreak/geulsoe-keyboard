import Foundation
import TadakDomain

/// 자판 위치 상태 — 키보드 기억·App Group 거울 쓰기와 빈자리 버튼 판정(v1.5.0 W·P, PDR `wide-screen-keypad.md` 4-3·5·5-2절).
///
/// 조립 지점(`KeypadPositionCoordinator`)은 시계·타이머·`onChange`만 댄다. **언제 무엇을 쓰는가**는 전부 여기서 정해
/// `swift test`가 가짜 저장소로 쓰기 횟수를 센다(리뷰 M4 — 전체 접근 판정이 시험 밖에 있었다).
///
/// - **기억**(`KeypadPositionMemoryStore`, 키보드 전용 컨테이너 — 전체 접근 무관): 설정 앱 값과 둘 중 **마지막으로 고른 쪽**을
///   `KeypadPositionResolver`가 고른다. 바뀔 때만 쓴다(등장마다 다시 쓰지 않는다).
/// - **거울**(`KeypadPositionMirrorStore`, App Group — 키보드의 App Group 쓰기 넷째): **전체 접근이 있을 때만** 쓴다.
///   없으면 쓰기 시도 자체를 하지 않는다. 읽기도 전체 접근일 때만 한다(쓸 일이 없으면 볼 일도 없다).
/// - **빈자리 버튼**: `KeypadPositionTapGate`가 한 번·두 번을 가른다. 시간은 인자로 받는다.
public final class KeypadPositionModel {

    /// 누름·타이머 한 번의 결과 — 조립 지점이 타이머를 걸거나 다시 그린다
    public enum TapOutcome: Equatable, Sendable {
        /// 행동했다. `moved`가 참이면 위치가 바뀌었다(다시 그린다). 걸린 타이머는 버린다
        case acted(moved: Bool)
        /// 두 번 누름을 기다린다 — 이 시각에 `expire`를 부른다
        case waiting(deadline: TimeInterval)
        /// 아무 일 없음(행동 직후 무시 구간의 누름, 대기 없는 타이머)
        case none
    }

    private let memoryStore: KeypadPositionMemoryStore
    private let mirrorStore: KeypadPositionMirrorStore
    private var gate = KeypadPositionTapGate()
    /// 마지막으로 본 설정 앱 번호 — 버튼으로 고를 때 기억에 함께 적어야 다음 설정 읽기에서 이 값이 이긴다
    private var appRevision = 0

    /// 기억한 위치(화면 판정 전) — 한쪽을 쓸 수 없는 화면이면 조립 지점이 넓게 그린다(W4)
    public private(set) var position: KeypadPosition = .full

    public init(memoryStore: KeypadPositionMemoryStore, mirrorStore: KeypadPositionMirrorStore) {
        self.memoryStore = memoryStore
        self.mirrorStore = mirrorStore
    }

    /// 두 번 누름 대기 마감 — 대기 중이 아니면 nil
    public var pendingDeadline: TimeInterval? { gate.pendingDeadline }

    /// 설정을 읽을 때(등장·설정 변경 알림) — 앱 값과 기억을 맞춘다.
    /// - Returns: 위치가 바뀌었는가
    @discardableResult
    public func reconcile(settings: KeyboardSettings, hasFullAccess: Bool) -> Bool {
        appRevision = settings.keypadPositionRevision
        let resolved = KeypadPositionResolver.resolve(
            appPosition: settings.keypadPosition, appRevision: appRevision, stored: memoryStore.load())
        if resolved.changed { memoryStore.save(resolved.memory) }
        // 전체 접근을 꺼 둔 동안 버튼으로 옮긴 값은 켜진 뒤 첫 설정 읽기에서 거울로 간다
        if hasFullAccess, mirrorStore.load() != resolved.memory { mirrorStore.save(resolved.memory) }
        let moved = resolved.position != position
        position = resolved.position
        return moved
    }

    /// 빈자리 버튼에서 손을 뗐다 — `current`는 지금 그려진 유효 위치(한쪽일 때만 버튼이 있다)
    public func release(at time: TimeInterval, current: KeypadPosition, hasFullAccess: Bool) -> TapOutcome {
        if let action = gate.release(at: time) {
            return .acted(moved: apply(action, current: current, hasFullAccess: hasFullAccess))
        }
        if let deadline = gate.pendingDeadline { return .waiting(deadline: deadline) }
        return .none
    }

    /// 바로 가는 버튼(넓은 화면의 가운데 버튼, 가운데일 때 양쪽 왼쪽·오른쪽 버튼)에서 손을 뗐다 — 기다리지 않고 바로 옮긴다.
    /// 지금 버튼의 대기는 버린다. 행동 직후 무시 구간이면 `.none`(대기도 없다).
    public func releaseDirect(to destination: KeypadPosition, at time: TimeInterval, hasFullAccess: Bool) -> TapOutcome {
        if let action = gate.releaseDirect(to: destination, at: time) {
            // 바로 가는 행동은 지금 위치와 무관하다 — `current`가 결과를 바꾸지 않는다
            return .acted(moved: apply(action, current: position, hasFullAccess: hasFullAccess))
        }
        if let deadline = gate.pendingDeadline { return .waiting(deadline: deadline) }
        return .none
    }

    /// `time`에 시작한 키 누름을 받나 — 바로 가는 버튼으로 옮긴 직후 0.3초 안이면 거짓(`KeypadPositionTapGate.acceptsKeyPress`).
    /// 키캡이 닿을 때 한 번 묻는다. 지금 버튼·툴바 도구·VoiceOver 동작으로 옮긴 뒤에는 늘 참
    public func acceptsKeyPress(at time: TimeInterval) -> Bool {
        gate.acceptsKeyPress(at: time)
    }

    /// 마감 타이머가 울렸다. **마감 전에 울렸으면**(타이머가 이르다) 대기를 그대로 두고 다시 걸 시각을 돌려준다(리뷰 L2 —
    /// 예전에는 대기가 남은 채 타이머가 없어 다음 누름이 「두 번째」로 읽혔다).
    public func expire(at time: TimeInterval, hasFullAccess: Bool) -> TapOutcome {
        if let action = gate.expire(at: time) {
            // 타이머가 내는 행동은 끄기(넓게)뿐이라 `current`가 결과를 바꾸지 않는다
            return .acted(moved: apply(action, current: position, hasFullAccess: hasFullAccess))
        }
        if let deadline = gate.pendingDeadline { return .waiting(deadline: deadline) }
        return .none
    }

    /// VoiceOver 사용자 지정 동작 — 기다리지 않고 바로 한다(대기는 버린다)
    /// - Returns: 위치가 바뀌었는가
    @discardableResult
    public func perform(_ action: KeypadPositionTapGate.Action, current: KeypadPosition, hasFullAccess: Bool) -> Bool {
        gate.cancel()
        return apply(action, current: current, hasFullAccess: hasFullAccess)
    }

    /// 툴바 「한 손 키보드」 도구를 눌렀다 — 기억한 값에서 다음 위치로(왼쪽 → 오른쪽 → 가운데 → 왼쪽, 끔이면 왼쪽 — 14절 R1).
    /// 빈자리 버튼 대기는 버린다(늦게 울린 타이머가 끔으로 되돌리지 않게). 저장은 빈자리 버튼과 같다 — 기억 늘, 거울은 전체 접근일 때만.
    /// - Returns: 옮긴 위치(늘 바뀐다 — 순환에 제자리가 없다)
    @discardableResult
    public func advance(hasFullAccess: Bool) -> KeypadPosition {
        gate.cancel()
        let destination = position.cycled
        save(destination, hasFullAccess: hasFullAccess)
        return destination
    }

    /// 대기를 버린다 — 키를 눌렀거나 키보드가 내려갔다(아무 일 없음, PDR 4-3)
    public func cancelPending() {
        gate.cancel()
    }

    /// 옮긴다 — 기억(늘) + 거울(전체 접근일 때만). 같은 자리면 아무것도 쓰지 않는다
    private func apply(_ action: KeypadPositionTapGate.Action, current: KeypadPosition, hasFullAccess: Bool) -> Bool {
        let destination = action.destination(from: current)
        guard destination != position else { return false }
        save(destination, hasFullAccess: hasFullAccess)
        return true
    }

    /// 기억(늘) + 거울(전체 접근일 때만)에 적고 위치를 바꾼다
    private func save(_ destination: KeypadPosition, hasFullAccess: Bool) {
        let memory = KeypadPositionResolver.choose(destination, appRevision: appRevision)
        memoryStore.save(memory)
        if hasFullAccess { mirrorStore.save(memory) }
        position = destination
    }
}
