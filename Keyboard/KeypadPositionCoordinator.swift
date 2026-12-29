import Foundation
import KeyboardCore
import TadakDomain

/// 자판 위치(v1.5.0 W·P) — 조립 지점 쪽 배선. PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 4-3·5·5-2·15절.
///
/// **판정은 전부 KeyboardCore `KeypadPositionModel`에 있다** — 기억·거울을 언제 쓰는가(전체 접근이 없으면 거울을
/// 읽지도 쓰지도 않는다). `swift test`가 가짜 저장소로 쓰기 횟수를 센다.
/// 여기는 `onChange`뿐이다. 화면 판정(`KeypadPlacementRule`)과 높이는 VC가 `position`으로 낸다.
/// 키보드 안에서 위치를 바꾸는 길은 툴바 「한 손 키보드」 도구 하나다(빈자리 버튼은 2026-12-12에 없앴다).
@MainActor
final class KeypadPositionCoordinator {

    private let model: KeypadPositionModel

    /// 기억한 위치(화면 판정 전) — 한쪽을 쓸 수 없는 화면이면 VC가 넓게 그린다(W4)
    var position: KeypadPosition { model.position }
    /// 툴바 도구로 위치가 바뀌었다 — VC가 배치·높이를 다시 건다
    var onChange: (() -> Void)?

    init(memoryStore: KeypadPositionMemoryStore, mirrorStore: KeypadPositionMirrorStore) {
        model = KeypadPositionModel(memoryStore: memoryStore, mirrorStore: mirrorStore)
    }

    /// 설정을 읽을 때(등장·설정 변경 알림) — 앱 값과 기억을 맞춘다. 배치·높이는 부르는 쪽이 이어서 건다
    func reconcile(settings: KeyboardSettings, hasFullAccess: Bool) {
        model.reconcile(settings: settings, hasFullAccess: hasFullAccess)
    }

    /// 툴바 「한 손 키보드」 도구 — 다음 위치로(넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 끔, 아이폰 세로는 왼쪽 → 오른쪽 → 끔 — 14절 R1·16절, 2026-12-22 개정)
    /// - Parameter kind: 지금 화면 판정 — 가운데를 넣을지는 KeyboardCore `kind.offersMiddle`이 정한다
    func advance(kind: KeypadPlacement.Kind, hasFullAccess: Bool) {
        model.advance(kind: kind, hasFullAccess: hasFullAccess)
        onChange?()
    }
}
