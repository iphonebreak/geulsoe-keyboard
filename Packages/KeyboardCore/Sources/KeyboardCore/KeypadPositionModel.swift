import Foundation
import TadakDomain

/// 자판 위치 상태 — 키보드 기억·App Group 거울 쓰기(v1.5.0 W·P, PDR `wide-screen-keypad.md` 4-3·5·5-2절).
///
/// 조립 지점(`KeypadPositionCoordinator`)은 `onChange`만 댄다. **언제 무엇을 쓰는가**는 전부 여기서 정해
/// `swift test`가 가짜 저장소로 쓰기 횟수를 센다(리뷰 M4 — 전체 접근 판정이 시험 밖에 있었다).
///
/// - **기억**(`KeypadPositionMemoryStore`, 키보드 전용 컨테이너 — 전체 접근 무관): 설정 앱 값과 둘 중 **마지막으로 고른 쪽**을
///   `KeypadPositionResolver`가 고른다. 바뀔 때만 쓴다(등장마다 다시 쓰지 않는다).
/// - **거울**(`KeypadPositionMirrorStore`, App Group — 키보드의 App Group 쓰기 넷째): **전체 접근이 있을 때만** 쓴다.
///   없으면 쓰기 시도 자체를 하지 않는다. 읽기도 전체 접근일 때만 한다(쓸 일이 없으면 볼 일도 없다).
/// - 키보드 안에서 위치를 바꾸는 길은 **툴바 「한 손 키보드」 도구 하나**다(`advance`). 빈자리 버튼은 2026-12-12에 없앴다(PDR 15절).
public final class KeypadPositionModel {

    private let memoryStore: KeypadPositionMemoryStore
    private let mirrorStore: KeypadPositionMirrorStore
    /// 마지막으로 본 설정 앱 번호 — 키보드에서 고를 때 기억에 함께 적어야 다음 설정 읽기에서 이 값이 이긴다
    private var appRevision = 0

    /// 기억한 위치(화면 판정 전) — 한쪽을 쓸 수 없는 화면이면 조립 지점이 넓게 그린다(W4)
    public private(set) var position: KeypadPosition = .full

    public init(memoryStore: KeypadPositionMemoryStore, mirrorStore: KeypadPositionMirrorStore) {
        self.memoryStore = memoryStore
        self.mirrorStore = mirrorStore
    }

    /// 설정을 읽을 때(등장·설정 변경 알림) — 앱 값과 기억을 맞춘다.
    /// - Returns: 위치가 바뀌었는가
    @discardableResult
    public func reconcile(settings: KeyboardSettings, hasFullAccess: Bool) -> Bool {
        appRevision = settings.keypadPositionRevision
        let resolved = KeypadPositionResolver.resolve(
            appPosition: settings.keypadPosition, appRevision: appRevision, stored: memoryStore.load())
        if resolved.changed { memoryStore.save(resolved.memory) }
        // 전체 접근을 꺼 둔 동안 툴바 도구로 옮긴 값은 켜진 뒤 첫 설정 읽기에서 거울로 간다
        if hasFullAccess, mirrorStore.load() != resolved.memory { mirrorStore.save(resolved.memory) }
        let moved = resolved.position != position
        position = resolved.position
        return moved
    }

    /// 툴바 「한 손 키보드」 도구를 눌렀다 — 기억한 값에서 다음 위치로(14절 R1, 16절 2026-12-13 개정, 2026-12-22 개정 — 끔이 순환에 든다).
    /// 넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 끔 → 왼쪽, 아이폰 세로는 왼쪽 → 오른쪽 → 끔 → 왼쪽. 끔·(아이폰에 저장된) 가운데면 왼쪽.
    /// 끔도 다른 위치처럼 기억·거울에 적는다 — 키보드를 다시 띄워도 끔이 남고, 설정 앱 줄도 끔으로 보인다.
    /// 가운데를 넣을지는 `kind.offersMiddle` 한 곳이 정한다 — 아이콘(`KeypadPlacement.toolDestination`)과 같은 식이다.
    /// 기억에는 늘, 거울에는 전체 접근일 때만 적는다.
    /// - Parameter kind: 지금 화면 판정(`KeypadPlacement.kind`)
    /// - Returns: 옮긴 위치(늘 바뀐다 — 순환에 제자리가 없다)
    @discardableResult
    public func advance(kind: KeypadPlacement.Kind, hasFullAccess: Bool) -> KeypadPosition {
        let destination = position.cycled(includesMiddle: kind.offersMiddle)
        save(destination, hasFullAccess: hasFullAccess)
        return destination
    }

    /// 기억(늘) + 거울(전체 접근일 때만)에 적고 위치를 바꾼다
    private func save(_ destination: KeypadPosition, hasFullAccess: Bool) {
        let memory = KeypadPositionResolver.choose(destination, appRevision: appRevision)
        memoryStore.save(memory)
        if hasFullAccess { mirrorStore.save(memory) }
        position = destination
    }
}
