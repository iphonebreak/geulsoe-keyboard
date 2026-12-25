import Foundation
import Testing
@testable import KeyboardCore

/// 판을 닫은 누름의 둘째 누름 거르기 — PDR `docs/v1.6.0/design-reviews/key-after-panel-tap.md` 3·5·7절
@Suite("판 누름 뒤 키 누름 거르기")
struct PanelTapKeyGuardTests {

    typealias Location = PanelTapKeyGuard.Location

    private let spot = Location(x: 100, y: 200)

    private func guardAfterTap(at time: TimeInterval = 10, location: Location? = Location(x: 100, y: 200)) -> PanelTapKeyGuard {
        var keyGuard = PanelTapKeyGuard()
        keyGuard.recordPanelTap(at: time, location: location)
        return keyGuard
    }

    @Test("판 누름이 없으면 받는다")
    func acceptsWithoutPanelTap() {
        #expect(PanelTapKeyGuard().acceptsKeyPress(at: 10, location: spot, assistiveTechnologyRunning: false))
    }

    @Test("★ 0.4초 안 + 30pt 안이면 버린다 — 같은 자리, 0.1초와 약 0.33초 간격", arguments: [0.0, 0.1, 0.33, 0.399])
    func refusesSameSpotSoon(delay: Double) {
        let keyGuard = guardAfterTap()
        #expect(!keyGuard.acceptsKeyPress(at: 10 + delay, location: spot, assistiveTechnologyRunning: false))
        #expect(!keyGuard.acceptsKeyPress(at: 10 + delay, location: Location(x: 118, y: 224), assistiveTechnologyRunning: false),
                "30pt 경계(18, 24) 안")
    }

    @Test("0.4초 안 + 30pt 밖이면 받는다 — 줄을 고르고 다른 자리 글자·띄어쓰기를 바로 친다",
          arguments: [Location(x: 131, y: 200), Location(x: 100, y: 169), Location(x: 122, y: 222), Location(x: 300, y: 260)])
    func acceptsElsewhereSoon(location: Location) {
        #expect(guardAfterTap().acceptsKeyPress(at: 10.1, location: location, assistiveTechnologyRunning: false))
    }

    @Test("0.4초가 지나면 같은 자리도 받는다 — 경계는 접힘 거르기처럼 0.4초에 받는다", arguments: [0.4, 0.5, 3.0])
    func acceptsSameSpotLater(delay: Double) {
        #expect(guardAfterTap().acceptsKeyPress(at: 10 + delay, location: spot, assistiveTechnologyRunning: false))
    }

    @Test("자리를 모르면 받는다 — 판 누름 자리든 키 누름 자리든")
    func acceptsUnknownLocation() {
        #expect(guardAfterTap(location: nil).acceptsKeyPress(at: 10.1, location: spot, assistiveTechnologyRunning: false))
        #expect(guardAfterTap().acceptsKeyPress(at: 10.1, location: nil, assistiveTechnologyRunning: false))
    }

    @Test("VoiceOver·스위치 제어가 켜져 있으면 받는다")
    func acceptsWithAssistiveTechnology() {
        #expect(guardAfterTap().acceptsKeyPress(at: 10.1, location: spot, assistiveTechnologyRunning: true))
    }

    @Test("한 번 버렸다고 끝내지 않는다 — 0.4초 안의 셋째 누름도 버린다")
    func keepsRefusingWithinWindow() {
        let keyGuard = guardAfterTap()
        #expect(!keyGuard.acceptsKeyPress(at: 10.1, location: spot, assistiveTechnologyRunning: false))
        #expect(!keyGuard.acceptsKeyPress(at: 10.3, location: spot, assistiveTechnologyRunning: false))
    }

    @Test("reset 뒤에는 받는다 — 키보드를 내렸다 올린 직후")
    func acceptsAfterReset() {
        var keyGuard = guardAfterTap()
        keyGuard.reset()
        #expect(keyGuard.acceptsKeyPress(at: 10.1, location: spot, assistiveTechnologyRunning: false))
        #expect(keyGuard == PanelTapKeyGuard())
    }

    @Test("새 판 누름이 앞 것을 덮는다 — 시각과 자리 모두")
    func laterTapReplaces() {
        var keyGuard = guardAfterTap()
        keyGuard.recordPanelTap(at: 11, location: Location(x: 300, y: 50))
        #expect(keyGuard.acceptsKeyPress(at: 11.1, location: spot, assistiveTechnologyRunning: false), "앞 자리는 잊는다")
        #expect(!keyGuard.acceptsKeyPress(at: 11.1, location: Location(x: 300, y: 50), assistiveTechnologyRunning: false))
    }

    @Test("시간 값은 접힘 거르기(`SearchWordFold.tapQuietInterval`) 하나를 같이 쓴다, 거리는 30pt")
    func constants() {
        #expect(PanelTapKeyGuard.quietInterval == SearchWordFold.tapQuietInterval)
        #expect(PanelTapKeyGuard.quietInterval == 0.4)
        #expect(PanelTapKeyGuard.sameSpotRadius == 30)
    }
}
