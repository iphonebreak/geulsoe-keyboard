import Foundation
import KeyboardCore
import KeyboardUI
import TadakDomain

/// 자판 위치(v1.5.0 W·P) — 조립 지점 쪽 배선. PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 4-3·5·5-2절.
///
/// **판정은 전부 KeyboardCore `KeypadPositionModel`에 있다** — 기억·거울을 언제 쓰는가(전체 접근이 없으면 거울을
/// 읽지도 쓰지도 않는다), 한 번·두 번 누름, 이른 타이머 다시 걸기. `swift test`가 가짜 저장소로 쓰기 횟수를 센다.
/// 여기는 시계·타이머·`onChange`뿐이다. 화면 판정(`KeypadPlacementRule`)과 높이는 VC가 `position`으로 낸다.
@MainActor
final class KeypadPositionCoordinator {

    private let model: KeypadPositionModel
    private var expireWork: DispatchWorkItem?

    /// 기억한 위치(화면 판정 전) — 한쪽을 쓸 수 없는 화면이면 VC가 넓게 그린다(W4)
    var position: KeypadPosition { model.position }
    /// 빈자리 버튼·툴바 도구로 위치가 바뀌었다 — VC가 배치·높이를 다시 건다
    var onChange: (() -> Void)?

    init(memoryStore: KeypadPositionMemoryStore, mirrorStore: KeypadPositionMirrorStore) {
        model = KeypadPositionModel(memoryStore: memoryStore, mirrorStore: mirrorStore)
    }

    /// 설정을 읽을 때(등장·설정 변경 알림) — 앱 값과 기억을 맞춘다. 배치·높이는 부르는 쪽이 이어서 건다
    func reconcile(settings: KeyboardSettings, hasFullAccess: Bool) {
        model.reconcile(settings: settings, hasFullAccess: hasFullAccess)
    }

    /// 빈자리 버튼 — `current`는 지금 그려진 유효 위치(지금 버튼은 한쪽일 때만 있다)
    func handle(_ event: KeypadSideButtonEvent, current: KeypadPosition, hasFullAccess: Bool) {
        switch event {
        case .released:
            let now = Self.now
            follow(model.release(at: now, current: current, hasFullAccess: hasFullAccess),
                   now: now, hasFullAccess: hasFullAccess)
        case .releasedDirect(let destination):
            // 바로 가는 버튼(가운데·왼쪽·오른쪽) — 기다리지 않는다. 걸린 한 번 누름 타이머는 `.acted`에서 버린다
            let now = Self.now
            follow(model.releaseDirect(to: destination, at: now, hasFullAccess: hasFullAccess),
                   now: now, hasFullAccess: hasFullAccess)
        case .action(let action):
            // VoiceOver 사용자 지정 동작 — 기다리지 않고 바로 한다
            cancelTimer()
            if model.perform(action, current: current, hasFullAccess: hasFullAccess) { onChange?() }
        }
    }

    /// 툴바 「한 손 키보드」 도구 — 다음 위치로(왼쪽 → 오른쪽 → 가운데, 14절 R1). 빈자리 버튼 대기·타이머는 버린다
    func advance(hasFullAccess: Bool) {
        cancelTimer()
        model.advance(hasFullAccess: hasFullAccess)
        onChange?()
    }

    /// 지금 닿은 키 누름을 받나 — 바로 가는 빈자리 버튼으로 옮긴 직후 0.3초면 거짓(판정은 모델, 여기는 시계만 댄다).
    /// 키캡이 닿을 때 동기로 한 번 묻는다(PDR 14-8절 — 빠른 두 번 누름의 둘째가 옮겨 온 키패드의 키로 들어가지 않게)
    func acceptsKeyPress() -> Bool {
        model.acceptsKeyPress(at: Self.now)
    }

    /// 대기를 버린다 — 키를 눌렀거나 키보드가 내려갔다(아무 일 없음, PDR 4-3)
    func cancelPending() {
        model.cancelPending()
        cancelTimer()
    }

    private func follow(_ outcome: KeypadPositionModel.TapOutcome, now: TimeInterval, hasFullAccess: Bool) {
        switch outcome {
        case .acted(let moved):
            cancelTimer()
            if moved { onChange?() }
        case .waiting(let deadline):
            scheduleExpire(after: deadline - now, hasFullAccess: hasFullAccess)
        case .none:
            break
        }
    }

    private func scheduleExpire(after delay: TimeInterval, hasFullAccess: Bool) {
        cancelTimer()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let now = Self.now
            // 이르게 울렸으면 모델이 같은 마감을 다시 알려 준다 — 그대로 다시 건다(리뷰 L2)
            self.follow(self.model.expire(at: now, hasFullAccess: hasFullAccess), now: now, hasFullAccess: hasFullAccess)
        }
        expireWork = work
        // 마감에 딱 맞춰 울리면 부동소수 오차로 마감 전으로 볼 수 있다 — 아주 조금 늦게 건다
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay) + 0.005, execute: work)
    }

    private func cancelTimer() {
        expireWork?.cancel()
        expireWork = nil
    }

    /// 단조 시계 — 한영 키 두 번 탭(`InputModeListGate`)과 같은 원천. 매니페스트 SystemBootTime `35F9.1`에 이미 선언돼 있다
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
