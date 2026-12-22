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

    @Test("★ 전체 접근을 꺼 둔 동안 툴바 도구로 옮긴 값은 켜진 뒤 첫 설정 읽기에서 거울로 간다")
    func movedWithoutFullAccessReachesMirrorLater() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: false) == .right)
        #expect(mirror.saves.isEmpty, "전체 접근 없음 — 거울에 쓰지 않는다")
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: true)
        #expect(model.position == .right, "앱 번호가 그대로라 키보드 값이 남는다")
        #expect(mirror.saves == [KeypadPositionMemory(seenRevision: 1, position: .right)])
    }
}

@Suite("자판 위치 — 툴바 「한 손 키보드」 순환 (14절 R1)")
struct KeypadPositionCycleTests {

    @Test("★ 넓은 화면: 왼쪽 → 오른쪽 → 가운데 → 끔 → 왼쪽 — 누를 때마다 기억에 쓴다, 전체 접근이면 거울에도 (2026-12-22 개정)")
    func cyclesAndSaves() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.left, revision: 3), hasFullAccess: true)
        let (memoryBase, mirrorBase) = (memory.saves.count, mirror.saves.count)

        #expect(model.advance(kind: .wideScreen, hasFullAccess: true) == .right)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: true) == .middle)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: true) == .full)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: true) == .left)
        #expect(model.position == .left)
        #expect(Array(memory.saves.dropFirst(memoryBase)) == [
            KeypadPositionMemory(seenRevision: 3, position: .right),
            KeypadPositionMemory(seenRevision: 3, position: .middle),
            KeypadPositionMemory(seenRevision: 3, position: .full),
            KeypadPositionMemory(seenRevision: 3, position: .left)
        ], "앱 번호를 함께 적어야 다음 설정 읽기에서 키보드 값이 이긴다")
        #expect(mirror.saves.count == mirrorBase + 4)
    }

    @Test("★ 아이폰 세로: 왼쪽 → 오른쪽 → 끔 → 왼쪽 — 가운데를 건너뛴다 (2026-12-22 개정)")
    func phoneCyclesWithoutMiddle() {
        let memory = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 3), hasFullAccess: false)
        #expect(model.advance(kind: .phonePortrait, hasFullAccess: false) == .right)
        #expect(model.advance(kind: .phonePortrait, hasFullAccess: false) == .full)
        #expect(model.advance(kind: .phonePortrait, hasFullAccess: false) == .left)
        #expect(model.advance(kind: .phonePortrait, hasFullAccess: false) == .right)
        #expect(!memory.saves.contains { $0.position == .middle })
    }

    @Test("★ 도구로 끈 끔은 키보드를 내렸다 띄워도 남는다 — 새 모델이 같은 앱 번호로 기억을 읽는다 (2026-12-22)",
          arguments: [true, false])
    func offSurvivesReload(hasFullAccess: Bool) {
        let memory = CountingStore(), mirror = CountingStore()
        let appSettings = settings(.left, revision: 5)
        let first = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        first.reconcile(settings: appSettings, hasFullAccess: hasFullAccess)
        _ = first.advance(kind: .phonePortrait, hasFullAccess: hasFullAccess)   // 오른쪽
        #expect(first.advance(kind: .phonePortrait, hasFullAccess: hasFullAccess) == .full)

        // 키보드를 내렸다 띄움 — 컨트롤러가 새로 만들어져 모델도 새로, 저장소(전용 컨테이너·App Group)는 그대로
        let second = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        second.reconcile(settings: appSettings, hasFullAccess: hasFullAccess)
        #expect(second.position == .full, "앱 값(왼쪽)이 아니라 도구로 고른 끔")
        #expect(second.advance(kind: .phonePortrait, hasFullAccess: hasFullAccess) == .left, "끔에서 다시 누르면 왼쪽")
    }

    @Test("★ 도구로 끄면 거울에 끔이 적혀 설정 앱 줄이 '끔'으로 보인다 — 전체 접근일 때 (2026-12-22)")
    func offReachesMirror() {
        let mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: mirror)
        let appSettings = settings(.right, revision: 2)
        model.reconcile(settings: appSettings, hasFullAccess: true)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: true) == .middle)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: true) == .full)
        #expect(mirror.stored == KeypadPositionMemory(seenRevision: 2, position: .full))
        // 설정 앱 줄(`OneHandedKeyboardChoice.displayed`)이 쓰는 판정 그대로 — 가운데 있는 화면·없는 화면 모두 끔
        let shown = KeypadPositionResolver.displayed(appPosition: appSettings.keypadPosition,
                                                     appRevision: appSettings.keypadPositionRevision,
                                                     mirror: mirror.stored)
        #expect(shown == .full)
        #expect(shown.shown(includesMiddle: true).displayName == "끔")
        #expect(shown.shown(includesMiddle: false).displayName == "끔")
    }

    @Test("★ 아이폰에 저장돼 있던 가운데·끔 — 누르면 왼쪽(가운데는 끔으로 보인다), 저장값은 누르기 전까지 그대로", arguments: [KeypadPosition.middle, .full])
    func phoneStoredMiddleOrFullGoesLeft(start: KeypadPosition) {
        let memory = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: CountingStore())
        model.reconcile(settings: settings(start, revision: 1), hasFullAccess: false)
        #expect(model.position == start, "읽을 때 이관하지 않는다")
        #expect(memory.saves == [KeypadPositionMemory(seenRevision: 1, position: start)])
        #expect(model.advance(kind: .phonePortrait, hasFullAccess: false) == .left)
    }

    @Test("★ 모델이 옮기는 곳 = 배치가 아이콘·힌트로 보이는 곳 — 화면 넷 × 저장값 넷",
          arguments: [(402.0, 402.0), (820, 820), (375, 667), (820, 320)], KeypadPosition.allCases)
    func advanceMatchesPlacementDestination(screen: (Double, Double), stored: KeypadPosition) {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(stored, revision: 1), hasFullAccess: false)
        let placement = KeypadPlacementRule.placement(stored: model.position, widthLevel: .standard,
                                                      screenShortSide: screen.0, viewWidth: screen.1)
        guard placement.kind != .full else { return }   // 도구가 보이지 않는 화면
        #expect(model.advance(kind: placement.kind, hasFullAccess: false) == placement.toolDestination)
    }

    @Test("★ 전체 접근 없음 — 거울은 건드리지 않고 기억만 쓴다")
    func cycleWithoutFullAccess() {
        let memory = CountingStore(), mirror = CountingStore()
        let model = KeypadPositionModel(memoryStore: memory, mirrorStore: mirror)
        model.reconcile(settings: settings(.full, revision: 1), hasFullAccess: false)
        #expect(model.advance(kind: .wideScreen, hasFullAccess: false) == .left, "끔에서는 왼쪽으로 시작한다")
        #expect(memory.saves.last == KeypadPositionMemory(seenRevision: 1, position: .left))
        #expect(mirror.saves.isEmpty)
        #expect(mirror.loads == 0)
    }

    @Test("앱에서 새로 고르면 앱 값이 이긴다 — 순환으로 옮긴 값보다")
    func appChoiceAfterCycleWins() {
        let model = KeypadPositionModel(memoryStore: CountingStore(), mirrorStore: CountingStore())
        model.reconcile(settings: settings(.left, revision: 1), hasFullAccess: false)
        _ = model.advance(kind: .wideScreen, hasFullAccess: false)
        #expect(model.position == .right)
        model.reconcile(settings: settings(.left, revision: 2), hasFullAccess: false)
        #expect(model.position == .left)
    }
}
