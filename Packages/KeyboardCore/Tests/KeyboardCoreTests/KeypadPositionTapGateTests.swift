import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// 빈자리 버튼 — 한 번 누르면 가운데로, 두 번 누르면 반대쪽으로 (v1.5.0 W6). PDR `wide-screen-keypad.md` 4-3절·10절.
// 시간은 인자로 넣는다 — 천지인·단모음 `JamoSource.accept(key:at:)`와 같은 방식(주입 시계).

@Suite("자판 위치 — 빈자리 버튼 누름 판정 (4-3절)")
struct KeypadPositionTapGateTests {

    @Test("★ 한 번 + 0.3초 → 가운데")
    func singleTapExpiresToCenter() {
        var gate = KeypadPositionTapGate()
        #expect(gate.release(at: 0) == nil)
        #expect(gate.pendingDeadline == KeypadPositionTapGate.doubleTapWindow)
        #expect(gate.expire(at: 0.29) == nil, "마감 전 타이머는 아무 일 없음")
        #expect(gate.expire(at: 0.3) == .moveToCenter)
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.5) == nil, "한 번만 낸다")
    }

    @Test("★ 0.29초 안 두 번 → 반대쪽, 가운데는 없다")
    func doubleTapMovesToOpposite() {
        var gate = KeypadPositionTapGate()
        #expect(gate.release(at: 0) == nil)
        #expect(gate.release(at: 0.29) == .moveToOpposite)
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.3) == nil, "대기를 취소했으니 늦게 온 타이머는 아무 일 없음")
    }

    @Test("마감 바로 그 시각의 둘째 누름도 두 번 누름이다")
    func secondTapAtDeadlineCounts() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.release(at: 0.3) == .moveToOpposite)
    }

    @Test("★ 0.31초 뒤 둘째(타이머가 늦었다) → 가운데 하나만, 둘째는 새 대기를 열지 않는다")
    func lateSecondTapGivesCenterOnly() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.release(at: 0.31) == .moveToCenter)
        #expect(gate.pendingDeadline == nil, "둘째 누름은 소비됐다 — 첫 누름으로 치지 않는다")
        #expect(gate.expire(at: 0.31) == nil)
        #expect(gate.expire(at: 1) == nil)
    }

    @Test("0.3초 타이머가 먼저 가운데를 낸 뒤 0.31초 둘째 → 무시")
    func secondTapAfterExpiryIsIgnored() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.expire(at: 0.3) == .moveToCenter)
        #expect(gate.release(at: 0.31) == nil)
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.61) == nil)
    }

    @Test("대기 중 cancel(키 누름·키보드 내림) → 아무 일 없음")
    func cancelDropsPending() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        gate.cancel()
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.3) == nil)
    }

    @Test("cancel 뒤 다시 누르면 새 첫 누름이다")
    func tapAfterCancelStartsFresh() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        gate.cancel()
        #expect(gate.release(at: 0.1) == nil, "둘째로 치지 않는다")
        #expect(gate.pendingDeadline == 0.1 + KeypadPositionTapGate.doubleTapWindow)
    }

    @Test("★ 세 번 빠르게 → 반대쪽 한 번")
    func tripleTapMovesOnce() {
        var gate = KeypadPositionTapGate()
        #expect(gate.release(at: 0) == nil)
        #expect(gate.release(at: 0.1) == .moveToOpposite)
        #expect(gate.release(at: 0.2) == nil, "옮긴 뒤 0.3초 안 누름은 무시")
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.5) == nil)
    }

    @Test("행동 뒤 0.3초가 지나면 다시 첫 누름으로 받는다")
    func acceptsNewTapAfterIgnoreWindow() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        _ = gate.release(at: 0.1)
        #expect(gate.release(at: 0.41) == nil)
        #expect(gate.pendingDeadline == 0.41 + KeypadPositionTapGate.doubleTapWindow)
    }

    @Test("대기 없이 온 타이머는 아무 일 없음")
    func expireWithoutPending() {
        var gate = KeypadPositionTapGate()
        #expect(gate.expire(at: 10) == nil)
    }

    @Test("행동 → 옮길 위치 — 가운데로는 늘 가운데, 반대쪽은 지금의 반대쪽")
    func destination() {
        #expect(KeypadPositionTapGate.Action.moveToCenter.destination(from: .left) == .center)
        #expect(KeypadPositionTapGate.Action.moveToCenter.destination(from: .right) == .center)
        #expect(KeypadPositionTapGate.Action.moveToOpposite.destination(from: .left) == .right)
        #expect(KeypadPositionTapGate.Action.moveToOpposite.destination(from: .right) == .left)
    }

    @Test("두 번 누름 대기 0.3초")
    func window() {
        #expect(KeypadPositionTapGate.doubleTapWindow == 0.3)
    }
}
