/// 설정 목록에서 보던 줄을 언제 기억하고 언제 되돌릴지 정한다(v1.6.1).
///
/// 듀오를 펴면 화면이 바깥 화면에서 안쪽 화면으로 옮겨 가는데, 그 직전·직후에 SwiftUI 목록(`Form`·`List`)이
/// 재 둔 줄 높이를 버리고 어림값으로 다시 짜 내용 높이가 절반 아래로 잠깐 줄어든다(화면 탭 853 → 420pt).
/// 그 순간 UIKit이 넘친 자리를 끝으로 당기며(맨 위로 가기도 하고, 애니메이션으로 가기도 한다) 높이가 돌아와도 자리는
/// 그대로라 목록이 맨 위로 튄 것처럼 보였다. 이 판정은 **화면이 바뀐 때만** 기억한 줄로 되돌린다 — 폭만 바뀌는 돌리기·
/// Split View, 줄을 지워 내용이 짧아진 일반 경우에는 되돌리지 않고 잠깐 기억만 멈춘다(지금 동작 그대로).
/// 화면이 바뀐 것은 둘로 안다 — 목록이 놓인 화면 객체가 바뀌었거나(`isScreenMove`), 화면 알림과 손 아닌 무너짐이
/// `screenPairingWindow` 안에 짝으로 왔다(펼 때 알림 순간에는 화면 객체가 아직 옛것이라 그것만 기다리면 맨 위가 그려졌다).
///
/// 시각은 초 단위 아무 단조 시계(`CACurrentMediaTime` 등). 구현·측정 `docs/v1.6.1/release/impl-v161-unfold-scroll-jump.md`
public struct ScrollAnchorRule: Equatable, Sendable {

    public enum Event: Equatable, Sendable {
        /// 손으로 끄는 중이거나 튕겨 가는 중의 자리 변화
        case userScrolled
        /// 손이 아닌데 내용이 무너졌다(`isCollapse`) — 펴기·접기 직전 어림 높이로 다시 짠 것일 수 있다
        case contentCollapsed
        /// 목록 폭이 바뀌었다
        case widthChanged
        /// 목록이 놓인 화면이 바뀌었다(듀오 접기·펴기) — `isScreenMove`가 참일 때만
        case screenChanged
        /// 화면 연결·끊김 알림이 왔는데 목록이 놓인 화면 객체는 아직 그대로다. 혼자서는 아무것도 하지 않고,
        /// 손 아닌 무너짐과 `screenPairingWindow` 안에 짝으로 오면(어느 쪽이 먼저든) 화면이 바뀐 것으로 보고 되돌리기를 시작한다
        case screenNotified
        /// 그 밖의 손 아닌 자리·크기 변화 — 평소에는 `settleDelay`만큼 잠잠해지면 기억한다
        case layoutChanged
        /// `nextDeadline`에 맞춰 건 시계가 울렸다
        case timerFired
    }

    public enum Action: Equatable, Sendable {
        case none
        /// 지금 보이는 맨 윗줄을 기억한다
        case captureAnchor
        /// 기억한 줄을 기억한 자리로 되돌린다(애니메이션 없이)
        case restoreAnchor
        /// 되돌리기를 끝낸다 — 자리가 범위를 넘었으면 안으로 넣고, 지금 줄을 기억한다
        case finishEpisode
    }

    /// 무너짐·폭 변화 뒤 이만큼은 자리를 새로 기억하지 않는다 — 그 사이 화면이 바뀌면 무너지기 전 자리로 되돌린다.
    /// 실측: 무너짐에서 화면 바뀜 알림까지 최대 약 0.3초
    public static let holdDuration: Double = 1.0
    /// 손 아닌 자리·크기 변화는 이만큼 잠잠해진 뒤에 기억한다 — 펴기 직전 다시 짠 자리를 기억하면 그 자리로 되돌리게 된다.
    /// 실측: 다시 짜기에서 화면 바뀜 알림까지 최대 약 0.3초(무너짐 판정에 걸리지 않을 만큼 덜 줄어든 화면 — 개인정보 처리방침)
    public static let settleDelay: Double = 0.5
    /// 화면이 바뀐 뒤 되돌리는 기간. 실측: 화면이 바뀐 뒤 높이가 자리 잡기까지 약 0.4초
    public static let episodeDuration: Double = 1.0
    /// 되돌리는 기간 끝 무렵에도 변화가 오면 이만큼 늘린다
    public static let episodeExtension: Double = 0.3
    /// 화면이 바뀐 때부터 되돌리기는 이 시간을 넘지 않는다
    public static let episodeLimit: Double = 2.0

    /// 화면 알림과 손 아닌 무너짐을 한 번의 화면 바뀜으로 묶는 시간(초, 어느 쪽이 먼저든).
    /// 듀오를 펴면 무너짐이 알림보다 20~71ms 앞이거나 22~51ms 뒤에 온다(실측). 알림 뒤에 무너졌는데 화면 객체가 아직 옛것이면
    /// 객체가 바뀔 때까지(최대 55ms) 맨 위로 끌려간 자리가 그려졌다. 일반 아이폰에 외부 모니터·AirPlay가 붙을 때는 목록이 무너지지 않는다.
    /// 한계: 일반 아이폰에서도 외부 화면 알림과 목록이 크게 줄어드는 일이 우연히 이 시간 안에 겹치면 되돌리기가 열릴 수 있다.
    /// 두 화면(듀오 안쪽 화면 / 외부 화면)을 가를 확인된 값이 없어 그대로 둔다
    public static let screenPairingWindow: Double = 0.15

    /// 내용 높이가 이 비율 이하로 줄면 무너짐이다. 실측: 펴기 직전 화면 탭 853 → 420pt(0.49), 채움글 화면 1,028 → 609pt(0.59).
    /// 줄 한두 개를 숨기는 평소 변화(키보드 탭 960 → 908pt 등)는 이보다 덜 준다
    public static let collapseRatio: Double = 0.8

    /// 내용 높이 변화가 무너짐인가 — 자리가 새 끝을 넘었거나(UIKit이 끝으로 당긴다), 높이가 `collapseRatio` 이하로 줄었다
    /// (맨 위 근처라 넘치지 않아도 그 사이 다시 기억하면 무너진 자리를 기억하게 된다)
    public static func isCollapse(heightBefore: Double, heightAfter: Double, offsetBefore: Double, maxOffsetAfter: Double) -> Bool {
        guard heightAfter < heightBefore else { return false }
        return offsetBefore > maxOffsetAfter + 0.5 || heightAfter <= heightBefore * collapseRatio
    }

    /// 내용 높이가 줄었는데 자리가 새 끝 안에 있나 — 그러면 그 크기 변화에서는 자리를 옮기지 않고 UIKit에 맡긴다.
    /// UIKit은 어림 높이로 다시 짤 때 보이는 줄이 화면에서 제자리에 있게 자리를 함께 옮기고, 높이가 돌아오면 되돌린다
    /// (툴바 탭 펴기 실측: 1,033 → 817pt에서 126 → 75, 1,033pt로 돌아오며 126). 그 사이 우리가 어림 줄 자리(75)로 먼저 옮기면
    /// UIKit이 되돌리지 않아 51pt 아래가 50~180ms 그려졌다. 자리가 새 끝을 넘으면(UIKit이 끝으로 당긴다) 맡기지 않는다
    public static func leavesShrinkToUIKit(heightBefore: Double, heightAfter: Double, offsetBefore: Double, maxOffsetAfter: Double) -> Bool {
        heightAfter < heightBefore - 0.5 && offsetBefore <= maxOffsetAfter + 0.5
    }

    /// 레이아웃 도중 UIKit과 서로 고쳐 미룬 되돌리기를 언제 할까
    public enum DeferredRestoreTiming: Equatable, Sendable {
        /// 이 레이아웃이 끝난 뒤, 화면을 그리기 전
        case beforeRender
        /// 다음 차례(메인 큐) — 그리기 전 되돌리기가 상한에 걸렸다
        case nextTurn
    }

    /// 한 번의 되돌리는 기간 안에서 그리기 전 되돌리기를 할 수 있는 횟수 — 넘으면 다음 차례로 넘겨 끝없이 돌지 않게 한다
    public static let beforeRenderRestoreLimit = 3

    /// 미룬 되돌리기를 그리기 전에 할지 — 다음 차례로 밀면 그 사이 화면이 먼저 그려져 틀린 자리가 펴는 첫 프레임에 찍혔다
    /// (개인정보 처리방침 실측: 어림 자리 292pt가 남은 채 그려져 -252pt 40~53ms)
    public static func deferredRestoreTiming(beforeRenderCount: Int) -> DeferredRestoreTiming {
        beforeRenderCount < beforeRenderRestoreLimit ? .beforeRender : .nextTurn
    }

    /// 마지막으로 기억할 때 목록이 놓였던 화면이 지금 어떤가 — 장치가 화면 객체(약한 참조)를 견주어 만든다
    public enum RememberedScreen: Equatable, Sendable {
        /// 아직 기억한 적이 없다
        case notRemembered
        /// 지금 목록이 놓인 화면을 모른다(창이나 장면이 없다)
        case currentUnknown
        /// 지금 화면과 같은 객체다
        case same
        /// 지금 화면과 다른 객체다
        case different
        /// 기억한 화면 객체가 풀렸다 — 접히며 떨어진 화면. 지금 화면은 살아 있으니 그것일 수 없다
        case released
    }

    /// 목록이 놓인 화면이 바뀌었나 — 이것이 참일 때만 `screenChanged`를 보낸다.
    /// 화면 연결·끊김 알림만으로는 보내지 않는다: 그 알림은 일반 아이폰에 외부 모니터·AirPlay가 붙고 떨어질 때도 오는데,
    /// 그때 앱 창은 본 화면에 그대로 있다. 실측(듀오 펴기): 연결 알림이 온 순간 창의 화면 객체는 아직 옛것이고 15~55ms 뒤 다음 크기 변화 때
    /// 바뀌어 있다. 접기는 화면 객체가 먼저 바뀌고 끊김 알림이 15~110ms 뒤에 온다
    public static func isScreenMove(_ remembered: RememberedScreen) -> Bool {
        switch remembered {
        case .different, .released: return true
        case .notRemembered, .currentUnknown, .same: return false
        }
    }

    public private(set) var holdUntil: Double?
    public private(set) var episodeStart: Double?
    public private(set) var episodeUntil: Double?
    /// 짝을 기다리는 화면 알림·손 아닌 무너짐의 시각 — 되돌리기를 시작하거나 손으로 내리면 지운다
    public private(set) var notifiedAt: Double?
    public private(set) var collapsedAt: Double?

    public init() {}

    /// 다음에 `timerFired`를 받아야 할 시각. nil이면 시계가 필요 없다
    public var nextDeadline: Double? { episodeUntil ?? holdUntil }

    public mutating func handle(_ event: Event, at time: Double) -> Action {
        if event == .userScrolled {
            reset()
            return .captureAnchor
        }
        if let until = episodeUntil, let start = episodeStart {
            if time < until {
                switch event {
                case .screenChanged: beginEpisode(at: time)
                case .timerFired, .screenNotified: return .none
                default: episodeUntil = min(start + Self.episodeLimit, max(until, time + Self.episodeExtension))
                }
                return .restoreAnchor
            }
            reset()
            if event == .screenNotified { notifiedAt = time }
            if event != .screenChanged { return .finishEpisode }
        }
        switch event {
        case .screenChanged:
            beginEpisode(at: time)
            return .restoreAnchor
        case .screenNotified:
            if let collapsed = collapsedAt, time - collapsed <= Self.screenPairingWindow {
                beginEpisode(at: time)
                return .restoreAnchor
            }
            notifiedAt = time
            return .none
        case .contentCollapsed:
            if let notified = notifiedAt, time - notified <= Self.screenPairingWindow {
                beginEpisode(at: time)
                return .restoreAnchor
            }
            collapsedAt = time
            holdUntil = max(holdUntil ?? time, time + Self.holdDuration)
            return .none
        case .widthChanged:
            holdUntil = max(holdUntil ?? time, time + Self.holdDuration)
            return .none
        case .layoutChanged:
            holdUntil = max(holdUntil ?? time, time + Self.settleDelay)
            return .none
        case .timerFired:
            guard let hold = holdUntil, time >= hold else { return .none }
            holdUntil = nil
            return .captureAnchor
        case .userScrolled:
            return .captureAnchor
        }
    }

    private mutating func beginEpisode(at time: Double) {
        holdUntil = nil
        notifiedAt = nil
        collapsedAt = nil
        episodeStart = time
        episodeUntil = time + Self.episodeDuration
    }

    private mutating func reset() {
        holdUntil = nil
        notifiedAt = nil
        collapsedAt = nil
        episodeStart = nil
        episodeUntil = nil
    }
}
