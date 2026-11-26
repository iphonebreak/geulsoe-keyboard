import SwiftUI
import KeyboardCore

/// 툴바 칩 누름 — 짧은 탭, 그리고 길게(450ms) 눌러 **무장하는 순간** 고르는 패널 열기(U7 · R49).
/// 채움글 칩(`SnippetChip`)과 이모지 칩(v1.5.0, PDR `emoji-chip-alternatives.md`)이 **같은 누름**을 쓴다 — 단계는 `ChipPressState`,
/// 단계마다 할 일은 KeyboardCore `SnippetCandidateGate`의 R49 판정이다. 이 뷰는 그 둘을 제스처에 잇기만 한다.
///
/// ★ **누르는 도중 서브트리 구조를 바꾸지 않는다**(CLAUDE.md 작업 원칙). 표면(`face`)은 눌림·무장을 **값으로만** 받아
///   투명도로 그린다 — 표면 쪽에 `if`로 노드를 넣고 빼지 않는다. 크기 재기 배경은 늘 붙어 있다(키캡 선례).
///
/// `Button`이 아니므로 버튼 의미(VoiceOver 「버튼」·기본 동작)는 **부르는 쪽**이 접근성 수식어로 단다(지시서 6절 R2).
struct PressableChip<Face: View, HitShape: Shape>: View {

    let hitShape: HitShape
    /// 길게 누르기를 받나 — 아니면 무장 타이머가 돌지 않아 `Button`과 같다(짧은 탭만)
    let acceptsLongPress: Bool
    /// 짧은 탭
    let onTap: () -> Void
    /// 450ms 무장 시점에 묻는다 — 조립 지점이 **지금 칩·꼬리**로 대답한다. nil이면 무장하지 않는다
    var onArm: (() -> Bool)? = nil
    /// 무장 순간 — 고르는 패널을 연다(R49 — 손가락은 아직 칩 위)
    var onOpen: (() -> Void)? = nil
    /// 무장 피드백 — 키 터치다운과 같은 콜백(소리, 진동은 Full Access일 때만 — 조립 지점 규칙 그대로)
    var onPress: (() -> Void)? = nil
    /// 표면 — `(눌림, 무장)`을 받아 투명도로만 그린다
    @ViewBuilder let face: (_ isPressed: Bool, _ isArmed: Bool) -> Face

    @State private var press = ChipPressState()
    @State private var armTask: Task<Void, Never>?
    /// 손가락이 칩에 닿아 있나 — `@GestureState`라 제스처가 끝나거나 **시스템이 취소하면 SwiftUI가 스스로 거짓으로 돌린다**.
    /// `press`(`@State`)는 취소 때 `onEnded`가 오지 않아 그대로 남는다 — 이 값이 거짓이 되면 남은 누름을 버린다(R49 검증 2-2)
    @GestureState private var isTouching = false
    /// 누름 회차 — 한 박자 미룬 정리가 그사이 시작된 **다음** 누름을 건드리지 않게
    @State private var touchGeneration = 0
    /// 칩 실측 크기 — 손가락이 칩 밖으로 나갔는지 본다. **항상 있는 배경**이라 구조를 바꾸지 않는다
    @State private var size: CGSize = .zero

    var body: some View {
        face(press.showsPressed, press.showsArmed)
            .background(
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { size = geometry.size }
                        .onChange(of: geometry.size) { _, newSize in size = newSize }
                }
            )
            .contentShape(hitShape)
            .gesture(pressGesture)
            // 터치가 끝났다(정상 손 뗌이든 시스템 취소든) — 상태 값만 본다(뷰 구조 불변)
            .onChange(of: isTouching) { _, touching in
                if !touching { scheduleTouchLostCleanup() }
            }
            // 칩이 교체·퇴장으로 사라지면 타이머·누름을 버린다(새는 작업 없음)
            .onDisappear {
                armTask?.cancel()
                armTask = nil
                press.reset()
            }
    }

    private var longPressWired: Bool { acceptsLongPress && onArm != nil && onOpen != nil }

    /// 눌림 즉시 반응하도록 키캡과 같은 `DragGesture(minimumDistance: 0)`. 판정은 `ChipPressState`가 한다
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                if press.phase == .idle {
                    touchGeneration &+= 1
                    press.touchDown()
                    if longPressWired { startArmTimer() }
                } else if press.move(inside: ChipPressState.isInside(value.location, size: size)) {
                    cancelArmTimer()
                }
            }
            .onEnded { value in
                cancelArmTimer()
                // 무장(= 패널을 이미 연) 뒤 손 뗌은 `.none` — 삽입도 닫기도 없다(R49). 떼는 순간 처리는 이 한 곳뿐이다
                switch press.release(inside: ChipPressState.isInside(value.location, size: size)) {
                case .tap: onTap()
                case .none: break
                }
            }
    }

    /// 450ms 뒤 조립 지점에 묻고, 허락되면 무장(점선)·피드백 1회·**패널 열기**(R49 — 손가락은 아직 칩 위).
    ///
    /// ★ 누르는 중 서브트리 불변 — 여기서 바뀌는 것은 이 칩의 `@State`(점선 투명도)와 조립 지점의 패널 상태뿐이다. 패널은
    /// 루트 `VStack`의 **둘째 자식**(자판 자리)만 바꾸고 첫째 자식인 툴바와 이 칩은 같은 뷰로 남아 진행 중인 `DragGesture`가 이어진다.
    /// 패널 열기는 조립 지점에서 한 박자 미뤄(`DispatchQueue.main.async`) 이 콜백 밖에서 일어난다
    private func startArmTimer() {
        armTask?.cancel()
        armTask = Task {
            try? await Task.sleep(for: ChipPressState.armDelay)
            guard !Task.isCancelled else { return }
            if press.timerFired(canArm: { onArm?() ?? false }) {
                onPress?()
                onOpen?()
            }
        }
    }

    /// 터치가 끝난 뒤 정리 — **한 박자 미뤄** 손 뗌(`onEnded`)이 먼저 처리되게 한다. 정상 손 뗌이면 그때 이미 idle이라
    /// `touchLost()`가 아무것도 안 한다(이중 정리 무해). 시스템 취소면 남은 누름을 버리고 무장 타이머를 멈춘다 —
    /// 유령 패널·다음 탭 삼킴이 없다. 그사이 새 누름이 시작됐으면(회차가 바뀜) 건드리지 않는다
    private func scheduleTouchLostCleanup() {
        let generation = touchGeneration
        Task { @MainActor in
            guard generation == touchGeneration, press.touchLost() else { return }
            cancelArmTimer()
        }
    }

    private func cancelArmTimer() {
        armTask?.cancel()
        armTask = nil
    }
}
