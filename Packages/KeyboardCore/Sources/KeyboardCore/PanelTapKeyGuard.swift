import Foundation

/// 판을 닫은 누름의 둘째 누름이 밑에 드러난 키에 닿지 않게 한다 — 자판 자리를 덮는 판의 줄·돌아가기를 아주 빠르게 두 번 누르면
/// 첫 누름이 판을 닫고 둘째 누름이 키에 떨어져 글자가 하나 붙었다(SE2, 2026-12-22). PDR `docs/v1.6.0/design-reviews/key-after-panel-tap.md`.
///
/// **판 안 누름 뒤 0.4초 안에, 그 누름 자리에서 30pt 안에 닿은 키 누름만 버린다**(3절, 2026-12-22 진행자 결정).
/// - 시간만 보면 이모지 자판 '가'·'돌아가기' 다음 바로 친 첫 글자를 삼킨다 — 그래서 자리도 본다
/// - 자리만 보면 판을 닫고 한참 뒤 그 자리 키를 못 친다 — 그래서 시간도 본다
/// - 0.4초 안의 누름은 모두 버린다(한 번 버렸다고 끝내지 않는다 — 세 번 두드려도 붙지 않게)
/// - 자리를 모르면(판 누름 자리·키 누름 자리 어느 쪽이든) 버리지 않는다
/// - VoiceOver·스위치 제어가 켜져 있으면 거르지 않는다(누르는 키는 초점으로 고른 것이라 둘째 누름일 수 없다)
///
/// 시계는 밖에서 받는다(`systemUptime`). 키캡은 **닿을 때 한 번** 묻고, 버린 누름은 손을 뗄 때까지 버린다.
/// 자리는 메모리에만 둔다 — 저장·로그·분석에 넣지 않는다.
public struct PanelTapKeyGuard: Equatable, Sendable {

    /// 창 좌표의 한 점(pt) — KeyboardCore는 CoreGraphics를 쓰지 않는다
    public struct Location: Equatable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// 판 누름 뒤 키 누름을 거르는 시간 — 접힘 거르기(`SearchWordFold.tapQuietInterval`)와 같은 값 하나를 쓴다.
    /// 둘 다 '자리가 바뀐 뒤 두 번 누름의 둘째'를 막고, SE2의 약 0.33초 간격 두 번 누름을 덮으려 정한 값이다
    public static let quietInterval: TimeInterval = SearchWordFold.tapQuietInterval

    /// 같은 자리로 보는 거리(pt) — 손가락으로 같은 곳을 두 번 누를 때의 흔들림을 덮고, 옆옆 키는 건드리지 않는다(SE2 글자 키 폭 약 37pt)
    public static let sameSpotRadius: Double = 30

    /// 마지막 판 누름 시각(`systemUptime`)과 자리 — 없으면 거르지 않는다
    private var lastTapAt: TimeInterval?
    private var lastTapLocation: Location?

    public init() {}

    /// 판 안을 손가락으로 눌러 판이 닫힐 수 있다 — 단추가 손을 뗀 때(동기) 적는다. 자리는 입력 뷰 히트 테스트가 적어 둔 그 누름의 자리
    public mutating func recordPanelTap(at time: TimeInterval, location: Location?) {
        lastTapAt = time
        lastTapLocation = location
    }

    /// `time`에 `location`에 닿은 키 누름을 받나 — 판 누름 뒤 0.4초 안(0.4초에는 받는다)이면서 30pt 안이면 거짓
    public func acceptsKeyPress(at time: TimeInterval, location: Location?, assistiveTechnologyRunning: Bool) -> Bool {
        guard !assistiveTechnologyRunning,
              let lastTapAt, time - lastTapAt < Self.quietInterval,
              let lastTapLocation, let location else { return true }
        let dx = location.x - lastTapLocation.x
        let dy = location.y - lastTapLocation.y
        return (dx * dx + dy * dy) > Self.sameSpotRadius * Self.sameSpotRadius
    }

    /// 키보드가 나타날 때·사라질 때 — 남은 판 누름을 잊는다
    public mutating func reset() {
        self = PanelTapKeyGuard()
    }
}
