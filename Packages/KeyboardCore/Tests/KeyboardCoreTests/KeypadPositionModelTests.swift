import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// 자판 위치 상태 — 키보드 기억·App Group 거울을 **언제 쓰는가** (v1.5.0 W·P). PDR `wide-screen-keypad.md` 5절·5-2절.
// 핵심: 거울(App Group)은 전체 접근이 있을 때만 쓰고 읽는다. 기억은 바뀔 때만 쓴다.

/// 쓰기·읽기 횟수를 세는 가짜 저장소 — 기억·거울 둘 다 이것으로 바꿔 끼운다
private final class CountingStore: KeypadPositionMemoryStore, KeypadPositionMirrorStore, @unchecked Sendable {
    var stored: KeypadPositionMemory?
    private(set) var saves: [KeypadPositionMemory] = []
    private(set) var loads = 0

    init(_ stored: KeypadPositionMemory? = nil) { self.stored = stored }

    func load() -> KeypadPositionMemory? {
        loads += 1
        return stored
    }

    func save(_ memory: KeypadPositionMemory) {
        saves.append(memory)
        stored = memory
    }
}

private func settings(_ position: KeypadPosition, revision: Int) -> KeyboardSettings {
    var settings = KeyboardSettings()
    settings.keypadPosition = position
    settings.keypadPositionRevision = revision
    return settings
}

@Suite("자판 위치 — 기억·거울 쓰기 (5절·5-2절)")
struct KeypadPositionModelTests {

    // MARK: 설정 읽기

    @Test("★ 전체 접근 없음 — 거울은 읽지도 쓰지도 않는다, 기억만 쓴다")
    func reconcileWithoutFullAccessNeverTouchesMirror() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        #expect(model.position == .left)
        #expect(memory.saves == [KeypadPositionMemory(seenRevision: 1, position: .left)])
        #expect(mirror.saves.isEmpty)
        #expect(mirror.loads == 0, "쓸 일이 없으면 볼 일도 없다")
    }

    @Test("★ 같은 설정을 다시 읽으면 아무것도 다시 쓰지 않는다(등장마다 쓰지 않게)")
    func reconcileTwiceWritesOnce() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.right, revision: 2), hasFullAccess: true)
        model.reconcile(settings: settings(.right, revision: 2), hasFullAccess: true)
        #expect(memory.saves.count == 1)
        #expect(mirror.saves.count == 1)
    }

    @Test("전체 접근 있음 — 거울이 기억과 다를 때만 거울에 쓴다")
    func reconcileWritesMirrorOnlyWhenDifferent() {
        let same = KeypadPositionMemory(seenRevision: 3, position: .left)
        let memory = CountingStore(same), mirror = CountingStore(same)
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.right, revision: 3), hasFullAccess: true)
        #expect(model.position == .left, "번호가 같으면 키보드에서 고른 값이 이긴다")
        #expect(memory.saves.isEmpty)
        #expect(mirror.saves.isEmpty)
    }

    @Test("설정 앱 번호가 바뀌면 앱 값이 이기고 기억을 새로 쓴다")
    func appRevisionChangeWins() {
        let memory = CountingStore(KeypadPositionMemory(seenRevision: 3, position: .left))
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: CountingStore())
        let moved = model.reconcile(settings: settings(.right, revision: 4), hasFullAccess: false)
        #expect(moved)
        #expect(model.position == .right)
        #expect(memory.saves == [KeypadPositionMemory(seenRevision: 4, position: .right)])
    }

    @Test("★ 전체 접근을 꺼 둔 동안 버튼으로 옮긴 값은 켜진 뒤 첫 설정 읽기에서 거울로 간다")
    func movedWithoutFullAccessReachesMirrorLater() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        _ = model.release(at: 0, current: .left, hasFullAccess: false)
        #expect(model.release(at: 0.1, current: .left, hasFullAccess: false) == .acted(moved: true))
        #expect(mirror.saves.isEmpty, "전체 접근 없음 — 거울에 쓰지 않는다")
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: true)
        #expect(model.position == .right, "앱 번호가 그대로라 키보드 값이 남는다")
        #expect(mirror.saves == [KeypadPositionMemory(seenRevision: 1, position: .right)])
    }

    // MARK: 빈자리 버튼

    @Test("★ 두 번 누름 — 기억에 쓰고, 거울은 전체 접근일 때만", arguments: [false, true])
    func doubleTapWritesMirrorOnlyWithFullAccess(hasFullAccess: Bool) {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.left, revision: 5), hasFullAccess: hasFullAccess)
        let mirrorWritesBefore = mirror.saves.count
        #expect(model.release(at: 10, current: .left, hasFullAccess: hasFullAccess)
                == .waiting(deadline: 10 + KeypadPositionTapGate.doubleTapWindow))
        #expect(model.release(at: 10.2, current: .left, hasFullAccess: hasFullAccess) == .acted(moved: true))
        #expect(model.position == .right)
        let chosen = KeypadPositionMemory(seenRevision: 5, position: .right)
        #expect(memory.saves.last == chosen, "기억에는 지금 앱 번호와 함께 적는다")
        #expect(mirror.saves.count - mirrorWritesBefore == (hasFullAccess ? 1 : 0))
    }

    @Test("한 번 누름 — 마감 타이머가 울리면 끔(꽉 채움)으로")
    func singleTapExpiresToTurnOff() {
        let memory = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: CountingStore())
        model.reconcile(settings: settings(.right, revision: 1), hasFullAccess: false)
        guard case .waiting(let deadline) = model.release(at: 0, current: .right, hasFullAccess: false) else {
            Issue.record("대기를 열어야 한다"); return
        }
        #expect(model.expire(at: deadline, hasFullAccess: false) == .acted(moved: true))
        #expect(model.position == .full)
        #expect(memory.saves.last == KeypadPositionMemory(seenRevision: 1, position: .full))
    }

    @Test("★ 타이머가 마감 전에 울리면 대기를 남기고 같은 마감을 다시 알려 준다(리뷰 L2)")
    func earlyTimerRearms() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        let deadline = KeypadPositionTapGate.doubleTapWindow
        #expect(model.release(at: 0, current: .left, hasFullAccess: false) == .waiting(deadline: deadline))
        #expect(model.expire(at: deadline - 0.01, hasFullAccess: false) == .waiting(deadline: deadline))
        #expect(model.position == .left)
        #expect(model.expire(at: deadline, hasFullAccess: false) == .acted(moved: true))
        #expect(model.position == .full)
    }

    @Test("대기를 버린 뒤 늦게 온 타이머는 아무 일 없음")
    func cancelledPendingIgnoresTimer() {
        let memory = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        let writes = memory.saves.count
        _ = model.release(at: 0, current: .left, hasFullAccess: false)
        model.cancelPending()
        #expect(model.pendingDeadline == nil)
        #expect(model.expire(at: 1, hasFullAccess: false) == TapOutcome.none)
        #expect(model.position == .left)
        #expect(memory.saves.count == writes)
    }

    @Test("VoiceOver 동작은 기다리지 않고 바로 옮기고, 열려 있던 대기는 버린다")
    func accessibilityActionActsImmediately() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        _ = model.release(at: 0, current: .left, hasFullAccess: false)
        #expect(model.perform(.moveToOpposite, current: .left, hasFullAccess: false))
        #expect(model.position == .right)
        #expect(model.pendingDeadline == nil)
        #expect(model.expire(at: 1, hasFullAccess: false) == TapOutcome.none)
    }

    @Test("★ 가운데 버튼 — 바로 가운데로, 기억에 쓰고 거울은 전체 접근일 때만", arguments: [false, true])
    func middleButtonMovesAndSaves(hasFullAccess: Bool) {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.right, revision: 4), hasFullAccess: hasFullAccess)
        let mirrorWritesBefore = mirror.saves.count
        #expect(model.releaseDirect(to: .middle, at: 10, hasFullAccess: hasFullAccess) == .acted(moved: true))
        #expect(model.position == .middle)
        #expect(memory.saves.last == KeypadPositionMemory(seenRevision: 4, position: .middle))
        #expect(mirror.saves.count - mirrorWritesBefore == (hasFullAccess ? 1 : 0))
    }

    @Test("★ 지금 버튼 대기 중 가운데 버튼 — 가운데로 가고, 늦게 온 타이머는 끄지 않는다")
    func middleButtonDuringPendingDoesNotTurnOffLater() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        _ = model.release(at: 0, current: .left, hasFullAccess: false)
        #expect(model.releaseDirect(to: .middle, at: 0.1, hasFullAccess: false) == .acted(moved: true))
        #expect(model.pendingDeadline == nil)
        #expect(model.expire(at: 0.31, hasFullAccess: false) == TapOutcome.none)
        #expect(model.position == .middle)
    }

    @Test("★ 가운데에서 왼쪽·오른쪽 버튼 — 그쪽으로", arguments: [KeypadPosition.left, .right])
    func sideButtonFromMiddle(side: KeypadPosition) {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.middle, revision: 1), hasFullAccess: false)
        #expect(model.releaseDirect(to: side, at: 0, hasFullAccess: false) == .acted(moved: true))
        #expect(model.position == side)
    }

    @Test("★ 바로 가는 버튼으로 옮긴 뒤 0.3초 안 키 누름은 받지 않는다 — 0.3초 뒤는 받는다", arguments: [KeypadPosition.left, .right])
    func directMoveIgnoresKeyPresses(side: KeypadPosition) {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.middle, revision: 1), hasFullAccess: false)
        #expect(model.acceptsKeyPress(at: 9.9))
        #expect(model.releaseDirect(to: side, at: 10, hasFullAccess: false) == .acted(moved: true))
        #expect(!model.acceptsKeyPress(at: 10.05))
        #expect(!model.acceptsKeyPress(at: 10.29))
        #expect(model.acceptsKeyPress(at: 10.31))
    }

    @Test("★ 지금 버튼·툴바 도구·VoiceOver 동작으로 옮긴 뒤에는 키 누름을 막지 않는다")
    func otherMovesKeepKeyPresses() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)

        _ = model.release(at: 0, current: .left, hasFullAccess: false)
        #expect(model.release(at: 0.1, current: .left, hasFullAccess: false) == .acted(moved: true), "두 번 = 반대쪽")
        #expect(model.acceptsKeyPress(at: 0.11))

        _ = model.release(at: 1, current: .right, hasFullAccess: false)
        #expect(model.expire(at: 1.31, hasFullAccess: false) == .acted(moved: true), "한 번 = 끄기")
        #expect(model.acceptsKeyPress(at: 1.32))

        #expect(model.advance(hasFullAccess: false) == .left, "툴바 도구")
        #expect(model.acceptsKeyPress(at: 2))

        #expect(model.perform(.moveToOpposite, current: .left, hasFullAccess: false), "VoiceOver 사용자 지정 동작")
        #expect(model.acceptsKeyPress(at: 3))
    }

    @Test("이미 그 자리면 아무것도 쓰지 않는다")
    func sameDestinationWritesNothing() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.full, revision: 1), hasFullAccess: true)
        let (memoryWrites, mirrorWrites) = (memory.saves.count, mirror.saves.count)
        #expect(!model.perform(.turnOff, current: .full, hasFullAccess: true))
        #expect(memory.saves.count == memoryWrites)
        #expect(mirror.saves.count == mirrorWrites)
    }
}

@Suite("자판 위치 — 툴바 「한 손 키보드」 순환 (14절 R1)")
struct KeypadPositionCycleTests {

    @Test("★ 왼쪽 → 오른쪽 → 가운데 → 왼쪽 — 누를 때마다 기억에 쓴다, 전체 접근이면 거울에도")
    func cyclesAndSaves() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.left, revision: 3), hasFullAccess: true)
        let (memoryBase, mirrorBase) = (memory.saves.count, mirror.saves.count)

        #expect(model.advance(hasFullAccess: true) == .right)
        #expect(model.advance(hasFullAccess: true) == .middle)
        #expect(model.advance(hasFullAccess: true) == .left)
        #expect(model.position == .left)
        #expect(Array(memory.saves.dropFirst(memoryBase)) == [
            KeypadPositionMemory(seenRevision: 3, position: .right),
            KeypadPositionMemory(seenRevision: 3, position: .middle),
            KeypadPositionMemory(seenRevision: 3, position: .left)
        ], "앱 번호를 함께 적어야 다음 설정 읽기에서 키보드 값이 이긴다")
        #expect(mirror.saves.count == mirrorBase + 3)
    }

    @Test("★ 전체 접근 없음 — 거울은 건드리지 않고 기억만 쓴다")
    func cycleWithoutFullAccess() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.full, revision: 1), hasFullAccess: false)
        #expect(model.advance(hasFullAccess: false) == .left, "끔에서는 왼쪽으로 시작한다")
        #expect(memory.saves.last == KeypadPositionMemory(seenRevision: 1, position: .left))
        #expect(mirror.saves.isEmpty)
        #expect(mirror.loads == 0)
    }

    @Test("순환은 빈자리 버튼 대기를 버린다 — 늦게 울린 타이머가 끔으로 되돌리지 않게")
    func cycleCancelsPendingTap() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        _ = model.release(at: 0, current: .left, hasFullAccess: false)
        #expect(model.pendingDeadline != nil)
        #expect(model.advance(hasFullAccess: false) == .right)
        #expect(model.pendingDeadline == nil)
        #expect(model.expire(at: 1, hasFullAccess: false) == TapOutcome.none)
        #expect(model.position == .right)
    }

    @Test("앱에서 새로 고르면 앱 값이 이긴다 — 순환으로 옮긴 값보다")
    func appChoiceAfterCycleWins() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        _ = model.advance(hasFullAccess: false)
        #expect(model.position == .right)
        model.reconcile(settings: settings(.left, revision: 2), hasFullAccess: false)
        #expect(model.position == .left)
    }
}

private typealias TapOutcome = KeypadPositionModel.TapOutcome
