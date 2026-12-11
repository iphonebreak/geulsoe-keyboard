import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// 빈자리 버튼 — 한 번 누르면 끄기(꽉 채움), 두 번 누르면 반대쪽으로 (v1.5.0 W6, 14절에서 '가운데로' → '끄기'). PDR `wide-screen-keypad.md` 4-3절·10절.
// 시간은 인자로 넣는다 — 천지인·단모음 `JamoSource.accept(key:at:)`와 같은 방식(주입 시계).

@Suite("자판 위치 — 빈자리 버튼 누름 판정 (4-3절)")
struct KeypadPositionTapGateTests {

    @Test("★ 한 번 + 0.3초 → 끄기")
    func singleTapExpiresToTurnOff() {
        var gate = KeypadPositionTapGate()
        #expect(gate.release(at: 0) == nil)
        #expect(gate.pendingDeadline == KeypadPositionTapGate.doubleTapWindow)
        #expect(gate.expire(at: 0.29) == nil, "마감 전 타이머는 아무 일 없음")
        #expect(gate.expire(at: 0.3) == .turnOff)
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.5) == nil, "한 번만 낸다")
    }

    @Test("★ 0.29초 안 두 번 → 반대쪽, 끄기는 없다")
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

    @Test("★ 0.31초 뒤 둘째(타이머가 늦었다) → 끄기 하나만, 둘째는 새 대기를 열지 않는다")
    func lateSecondTapGivesTurnOffOnly() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.release(at: 0.31) == .turnOff)
        #expect(gate.pendingDeadline == nil, "둘째 누름은 소비됐다 — 첫 누름으로 치지 않는다")
        #expect(gate.expire(at: 0.31) == nil)
        #expect(gate.expire(at: 1) == nil)
    }

    @Test("0.3초 타이머가 먼저 끄기를 낸 뒤 0.31초 둘째 → 무시")
    func secondTapAfterExpiryIsIgnored() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.expire(at: 0.3) == .turnOff)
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

    @Test("행동 → 옮길 위치 — 끄기는 늘 끔(꽉 채움), 반대쪽은 지금의 반대쪽")
    func destination() {
        #expect(KeypadPositionTapGate.Action.turnOff.destination(from: .left) == .full)
        #expect(KeypadPositionTapGate.Action.turnOff.destination(from: .right) == .full)
        #expect(KeypadPositionTapGate.Action.moveToOpposite.destination(from: .left) == .right)
        #expect(KeypadPositionTapGate.Action.moveToOpposite.destination(from: .right) == .left)
    }

    // MARK: 바로 가는 버튼 — 넓은 화면의 가운데 버튼, 가운데일 때 양쪽 왼쪽·오른쪽 버튼(2026-12-11 사장님 결정)

    @Test("★ 한쪽에서 가운데 버튼 → 기다리지 않고 바로 가운데")
    func middleButtonActsImmediately() {
        var gate = KeypadPositionTapGate()
        #expect(gate.releaseDirect(to: .middle, at: 0) == .moveTo(.middle))
        #expect(gate.pendingDeadline == nil, "두 번 누름 대기를 열지 않는다")
        #expect(gate.expire(at: 0.3) == nil)
    }

    @Test("★ 지금 버튼 한 번 누름 대기 중 가운데 버튼 → 대기를 버리고 가운데만, 끄기는 뒤늦게 돌지 않는다")
    func middleButtonDropsPendingTurnOff() {
        var gate = KeypadPositionTapGate()
        #expect(gate.release(at: 0) == nil)
        #expect(gate.pendingDeadline != nil)
        #expect(gate.releaseDirect(to: .middle, at: 0.1) == .moveTo(.middle))
        #expect(gate.pendingDeadline == nil)
        #expect(gate.expire(at: 0.3) == nil, "늦게 온 타이머가 끄기를 내면 안 된다")
        #expect(gate.expire(at: 1) == nil)
    }

    @Test("★ 가운데에서 왼쪽 버튼 → 왼쪽, 오른쪽 버튼 → 오른쪽", arguments: [KeypadPosition.left, .right])
    func sideButtonsMoveToThatSide(side: KeypadPosition) {
        var gate = KeypadPositionTapGate()
        #expect(gate.releaseDirect(to: side, at: 0) == .moveTo(side))
        #expect(KeypadPositionTapGate.Action.moveTo(side).destination(from: .middle) == side)
    }

    @Test("★ 바로 가는 버튼도 행동 뒤 0.3초 안 누름은 무시 — 어느 버튼이든 연달아 옮기지 않는다")
    func directButtonsShareIgnoreWindow() {
        var gate = KeypadPositionTapGate()
        #expect(gate.releaseDirect(to: .middle, at: 0) == .moveTo(.middle))
        #expect(gate.releaseDirect(to: .left, at: 0.2) == nil, "가운데로 옮긴 뒤 0.3초 안 왼쪽 버튼은 무시")
        #expect(gate.release(at: 0.25) == nil, "지금 버튼도 무시하고 대기를 열지 않는다")
        #expect(gate.pendingDeadline == nil)
        #expect(gate.releaseDirect(to: .left, at: 0.31) == .moveTo(.left), "0.3초가 지나면 받는다")
    }

    @Test("지금 버튼으로 옮긴 직후 0.3초 안 가운데 버튼은 무시")
    func middleButtonIgnoredRightAfterDoubleTap() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.release(at: 0.1) == .moveToOpposite)
        #expect(gate.releaseDirect(to: .middle, at: 0.3) == nil)
        #expect(gate.releaseDirect(to: .middle, at: 0.41) == .moveTo(.middle))
    }

    @Test("바로 가는 행동의 옮길 위치는 지금 위치와 무관하다")
    func directDestinationIgnoresCurrent() {
        for current in KeypadPosition.allCases {
            #expect(KeypadPositionTapGate.Action.moveTo(.middle).destination(from: current) == .middle)
        }
    }

    // MARK: 옮긴 뒤 0.3초 키 무시 — 바로 가는 버튼만(2026-12-11 사장님 결정, PDR 14-8절)

    @Test("아무 행동도 없으면 키 누름을 받는다")
    func keyPressAcceptedByDefault() {
        let gate = KeypadPositionTapGate()
        #expect(gate.acceptsKeyPress(at: 0))
        #expect(gate.acceptsKeyPress(at: 100))
    }

    @Test("★ 바로 가는 버튼으로 옮긴 뒤 0.3초 안에 시작한 키 누름은 받지 않고, 0.3초 뒤 시작한 누름은 받는다",
          arguments: [KeypadPosition.middle, .left, .right])
    func keyPressIgnoredRightAfterDirectMove(destination: KeypadPosition) {
        var gate = KeypadPositionTapGate()
        #expect(gate.releaseDirect(to: destination, at: 10) == .moveTo(destination))
        #expect(!gate.acceptsKeyPress(at: 10))
        #expect(!gate.acceptsKeyPress(at: 10.15))
        #expect(!gate.acceptsKeyPress(at: 10.3), "마감 시각까지는 무시(빈자리 버튼 무시 구간과 같은 경계)")
        #expect(gate.acceptsKeyPress(at: 10.31))
        #expect(gate.acceptsKeyPress(at: 20))
    }

    @Test("★ 지금 버튼(한 번 = 끄기, 두 번 = 반대쪽)으로 옮긴 뒤에는 키 누름을 막지 않는다")
    func keyPressAcceptedAfterCurrentButton() {
        var gate = KeypadPositionTapGate()
        _ = gate.release(at: 0)
        #expect(gate.release(at: 0.1) == .moveToOpposite)
        #expect(gate.acceptsKeyPress(at: 0.11), "두 번 누름(반대쪽) 직후")

        var single = KeypadPositionTapGate()
        _ = single.release(at: 5)
        #expect(single.expire(at: 5.3) == .turnOff)
        #expect(single.acceptsKeyPress(at: 5.31), "한 번 누름(끄기) 직후")
        #expect(single.acceptsKeyPress(at: 5.1), "대기 중에도")
    }

    @Test("무시 구간에 걸려 버려진 바로 가는 누름은 키 무시 구간을 늘리지 않는다")
    func ignoredDirectReleaseDoesNotExtendKeyWindow() {
        var gate = KeypadPositionTapGate()
        #expect(gate.releaseDirect(to: .middle, at: 0) == .moveTo(.middle))
        #expect(gate.releaseDirect(to: .left, at: 0.2) == nil)
        #expect(gate.acceptsKeyPress(at: 0.31), "버려진 둘째 누름으로 0.5초까지 늘어나지 않는다")
    }

    @Test("키 무시 구간은 0.3초")
    func keyPressIgnoreWindow() {
        #expect(KeypadPositionTapGate.keyPressIgnoreWindow == 0.3)
    }

    @Test("두 번 누름 대기 0.3초")
    func window() {
        #expect(KeypadPositionTapGate.doubleTapWindow == 0.3)
    }
}
