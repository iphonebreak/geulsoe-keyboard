import Testing
@testable import TadakDomain

/// 듀오를 접거나 펴도 설정 목록에서 보던 줄을 지키는 판정(v1.6.1).
/// 설계·측정: `docs/v1.6.1/release/impl-v161-unfold-scroll-jump.md`
@Suite("설정 목록 보던 줄 지키기 — 화면이 바뀔 때만 되돌린다")
struct ScrollAnchorRuleTests {

    // MARK: 자리 기억

    @Test("손으로 내리면 그 자리를 기억한다")
    func userScrollCaptures() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
    }

    @Test("★ 손이 아닌 자리 변화(입력 칸 따라가기 등)는 잠잠해진 뒤에 기억한다 — 펴기 직전 다시 짠 자리를 기억하지 않게")
    func layoutChangeCapturesAfterSettling() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.layoutChanged, at: 0) == .none)
        #expect(rule.nextDeadline == ScrollAnchorRule.settleDelay)
        #expect(rule.handle(.layoutChanged, at: 0.2) == .none)
        #expect(rule.nextDeadline == 0.2 + ScrollAnchorRule.settleDelay)
        #expect(rule.handle(.timerFired, at: 0.2 + ScrollAnchorRule.settleDelay) == .captureAnchor)
        #expect(rule.nextDeadline == nil)
    }

    @Test("★ 손 아닌 변화 뒤 잠잠해지기 전에 화면이 바뀌면 그 변화 전 자리로 되돌린다(개인정보 화면 실측)")
    func layoutBeforeScreenChange() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
        #expect(rule.handle(.layoutChanged, at: 5.0) == .none)
        #expect(rule.handle(.screenChanged, at: 5.25) == .restoreAnchor)
    }

    // MARK: 화면이 바뀌지 않으면 아무것도 되돌리지 않는다 (일반 아이폰·접은 듀오·아이패드)

    @Test("★ 내용이 지금 자리보다 짧아져도(줄 지우기·접기) 되돌리지 않는다 — 잠깐 기억만 멈춘다")
    func shrinkAloneNeverRestores() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.contentCollapsed, at: 0) == .none)
        #expect(rule.handle(.layoutChanged, at: 0.1) == .none)
        #expect(rule.handle(.layoutChanged, at: 0.5) == .none)
        #expect(rule.handle(.timerFired, at: ScrollAnchorRule.holdDuration) == .captureAnchor)
        #expect(rule.handle(.layoutChanged, at: 1.5) == .none)
    }

    @Test("★ 폭만 바뀌면(돌리기·Split View) 되돌리지 않는다")
    func widthChangeAloneNeverRestores() {
        var rule = ScrollAnchorRule()
        var actions: [ScrollAnchorRule.Action] = []
        actions.append(rule.handle(.widthChanged, at: 0))
        actions.append(rule.handle(.contentCollapsed, at: 0.05))
        actions.append(rule.handle(.layoutChanged, at: 0.2))
        actions.append(rule.handle(.timerFired, at: 1.05))
        actions.append(rule.handle(.layoutChanged, at: 1.2))
        actions.append(rule.handle(.timerFired, at: 1.2 + ScrollAnchorRule.settleDelay))
        #expect(!actions.contains(.restoreAnchor))
        #expect(!actions.contains(.finishEpisode))
        #expect(actions.last == .captureAnchor)
    }

    @Test("★ 무너짐 뒤의 멈춤은 손 아닌 변화로 줄어들지 않는다 — 줄면 그 사이 무너진 자리를 기억한다")
    func layoutChangeDoesNotShortenCollapseHold() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.contentCollapsed, at: 0) == .none)
        #expect(rule.handle(.layoutChanged, at: 0.1) == .none)
        #expect(rule.nextDeadline == ScrollAnchorRule.holdDuration)
        #expect(rule.handle(.timerFired, at: 0.1 + ScrollAnchorRule.settleDelay + 0.1) == .none)
        #expect(rule.handle(.timerFired, at: ScrollAnchorRule.holdDuration) == .captureAnchor)
    }

    @Test("기억을 멈춘 동안 다른 변화가 와도 멈춤은 늘어나기만 한다")
    func holdExtendsButNeverShrinks() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.contentCollapsed, at: 0)
        _ = rule.handle(.widthChanged, at: 0.5)
        #expect(rule.handle(.timerFired, at: 1.0) == .none)
        #expect(rule.handle(.timerFired, at: 1.5) == .captureAnchor)
    }

    // MARK: 화면이 바뀌면 (듀오 접기·펴기)

    @Test("★ 화면이 바뀌면 기억한 자리로 되돌리고, 이어지는 손 아닌 변화마다 다시 되돌린다")
    func screenChangeRestores() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.screenChanged, at: 0) == .restoreAnchor)
        #expect(rule.handle(.widthChanged, at: 0.01) == .restoreAnchor)
        #expect(rule.handle(.contentCollapsed, at: 0.05) == .restoreAnchor)
        #expect(rule.handle(.layoutChanged, at: 0.2) == .restoreAnchor)
    }

    @Test("★ 화면이 바뀌기 전에 내용이 먼저 무너져도(실측 순서) 그 전에 기억한 자리로 되돌린다")
    func collapseBeforeScreenChange() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
        #expect(rule.handle(.contentCollapsed, at: 5.0) == .none)
        #expect(rule.handle(.layoutChanged, at: 5.05) == .none)   // 맨 위로 끌려간 자리는 기억하지 않는다
        #expect(rule.handle(.screenChanged, at: 5.1) == .restoreAnchor)
    }

    @Test("폭이 먼저 바뀌고 화면이 나중에 바뀌어도(접을 때 순서) 되돌린다")
    func widthBeforeScreenChange() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.widthChanged, at: 0) == .none)
        #expect(rule.handle(.layoutChanged, at: 0.02) == .none)
        #expect(rule.handle(.screenChanged, at: 0.1) == .restoreAnchor)
    }

    @Test("되돌리는 동안 변화가 이어지면 조금씩 늘리되 시작부터 상한을 넘지 않는다")
    func episodeExtensionIsBounded() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.nextDeadline == ScrollAnchorRule.episodeDuration)
        _ = rule.handle(.layoutChanged, at: 0.9)
        #expect(rule.nextDeadline == 0.9 + ScrollAnchorRule.episodeExtension)
        for time in [1.1, 1.3, 1.5, 1.7, 1.9] {
            #expect(rule.handle(.layoutChanged, at: time) == .restoreAnchor)
        }
        #expect(rule.nextDeadline == ScrollAnchorRule.episodeLimit)
        #expect(rule.handle(.layoutChanged, at: 1.99) == .restoreAnchor)
        #expect(rule.handle(.timerFired, at: ScrollAnchorRule.episodeLimit) == .finishEpisode)
    }

    @Test("되돌리는 기간이 끝나면 한 번 마무리하고, 그 뒤로는 평소처럼 기억한다")
    func episodeFinishes() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.handle(.timerFired, at: 0.5) == .none)
        #expect(rule.handle(.timerFired, at: ScrollAnchorRule.episodeDuration) == .finishEpisode)
        #expect(rule.nextDeadline == nil)
        #expect(rule.handle(.layoutChanged, at: 1.2) == .none)
    }

    @Test("기간이 지난 뒤 처음 온 변화는 되돌리지 않고 마무리한다")
    func lateEventFinishes() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.handle(.layoutChanged, at: 3.0) == .finishEpisode)
        #expect(rule.handle(.layoutChanged, at: 3.1) == .none)
    }

    @Test("★ 되돌리는 중에 손으로 내리면 손이 이긴다 — 되돌리기를 끝내고 그 자리를 기억한다")
    func userScrollWinsDuringEpisode() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.handle(.userScrolled, at: 0.3) == .captureAnchor)
        #expect(rule.nextDeadline == nil)
        #expect(rule.handle(.userScrolled, at: 0.4) == .captureAnchor)
    }

    @Test("되돌리는 중에 화면이 또 바뀌면(빠르게 접고 펴기) 그때부터 다시 센다")
    func secondScreenChangeRestarts() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.handle(.screenChanged, at: 0.8) == .restoreAnchor)
        #expect(rule.nextDeadline == 0.8 + ScrollAnchorRule.episodeDuration)
    }

    @Test("기간이 지난 뒤 화면이 바뀌면 새로 되돌린다")
    func screenChangeAfterExpiredEpisode() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.handle(.screenChanged, at: 5.0) == .restoreAnchor)
        #expect(rule.nextDeadline == 5.0 + ScrollAnchorRule.episodeDuration)
    }
    // MARK: 무너짐 판정 — 어림 높이로 다시 짜며 내용이 크게 줄었나

    @Test("★ 자리가 넘치면(UIKit이 끝으로 당긴다) 조금 줄어도 무너짐이다")
    func collapsePastOffset() {
        #expect(ScrollAnchorRule.isCollapse(heightBefore: 853.5, heightAfter: 800, offsetBefore: 400, maxOffsetAfter: 300))
    }

    @Test("★ 맨 위에 있어 넘치지 않아도 높이가 크게 줄면 무너짐이다 — 채움글 화면 1,028 → 609pt(실측)")
    func collapseAtTop() {
        #expect(ScrollAnchorRule.isCollapse(heightBefore: 1028.7, heightAfter: 609.7, offsetBefore: -82, maxOffsetAfter: 0))
    }

    @Test("줄 하나 숨기기처럼 조금 줄고 자리가 안 넘치면 무너짐이 아니다")
    func smallShrinkIsNotCollapse() {
        #expect(!ScrollAnchorRule.isCollapse(heightBefore: 960, heightAfter: 908, offsetBefore: 100, maxOffsetAfter: 300))
    }

    @Test("높이가 늘거나 그대로면 무너짐이 아니다")
    func growthIsNotCollapse() {
        #expect(!ScrollAnchorRule.isCollapse(heightBefore: 609, heightAfter: 1311, offsetBefore: -82, maxOffsetAfter: 700))
        #expect(!ScrollAnchorRule.isCollapse(heightBefore: 960, heightAfter: 960, offsetBefore: 100, maxOffsetAfter: 300))
    }

    @Test("경계 — 줄어든 비율이 문턱과 같으면 무너짐, 문턱보다 덜 줄면 아니다")
    func collapseThreshold() {
        let ratio = ScrollAnchorRule.collapseRatio
        #expect(ScrollAnchorRule.isCollapse(heightBefore: 1000, heightAfter: 1000 * ratio, offsetBefore: 0, maxOffsetAfter: 500))
        #expect(!ScrollAnchorRule.isCollapse(heightBefore: 1000, heightAfter: 1000 * ratio + 1, offsetBefore: 0, maxOffsetAfter: 500))
    }

    // MARK: 화면이 바뀌었나 — 화면 알림만으로는 되돌리지 않는다

    @Test("★ 목록이 놓인 화면 객체가 기억할 때와 다르면 화면이 바뀐 것이다(듀오 접기·펴기)")
    func differentScreenIsMove() {
        #expect(ScrollAnchorRule.isScreenMove(.different))
    }

    @Test("★ 화면이 그대로면 바뀐 것이 아니다 — 일반 아이폰에 외부 모니터·AirPlay가 붙고 떨어져도 되돌리지 않는다")
    func sameScreenIsNotMove() {
        #expect(!ScrollAnchorRule.isScreenMove(.same))
    }

    @Test("★ 기억한 화면 객체가 풀렸으면 바뀐 것이다 — 접히며 떨어진 화면이 풀려도 펴기를 놓치지 않게")
    func releasedScreenIsMove() {
        #expect(ScrollAnchorRule.isScreenMove(.released))
    }

    @Test("기억한 적이 없거나 지금 화면을 모르면 바뀐 것으로 보지 않는다")
    func unknownIsNotMove() {
        #expect(!ScrollAnchorRule.isScreenMove(.notRemembered))
        #expect(!ScrollAnchorRule.isScreenMove(.currentUnknown))
    }

    // MARK: 화면 알림과 무너짐이 짝으로 오면 — 화면 객체가 바뀌기를 기다리지 않는다

    @Test("★ 일반 아이폰에 외부 모니터·AirPlay가 붙고 떨어지면(알림만, 무너짐 없음) 되돌리는 기간이 열리지 않는다")
    func notificationAloneNeverRestores() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
        #expect(rule.handle(.screenNotified, at: 5.0) == .none)
        #expect(rule.episodeUntil == nil)
        #expect(rule.handle(.layoutChanged, at: 5.05) == .none)
        #expect(rule.handle(.widthChanged, at: 5.06) == .none)
        #expect(rule.handle(.screenNotified, at: 5.1) == .none)
        #expect(rule.episodeUntil == nil)
        #expect(rule.handle(.timerFired, at: 5.06 + ScrollAnchorRule.holdDuration) == .captureAnchor)
    }

    @Test("★ 듀오 — 무너짐 뒤 곧 알림이 오면 그때 되돌리기를 시작한다(실측: 무너짐이 알림보다 20~71ms 앞)")
    func collapseThenNotificationStarts() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
        #expect(rule.handle(.contentCollapsed, at: 5.0) == .none)
        #expect(rule.handle(.layoutChanged, at: 5.03) == .none)
        #expect(rule.handle(.screenNotified, at: 5.07) == .restoreAnchor)
        #expect(rule.episodeUntil == 5.07 + ScrollAnchorRule.episodeDuration)
    }

    @Test("★ 듀오 — 알림 뒤 곧 무너지면 화면 객체가 바뀌기 전이라도 그때 되돌리기를 시작한다(실측: 무너짐이 알림보다 22~51ms 뒤)")
    func notificationThenCollapseStarts() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
        #expect(rule.handle(.screenNotified, at: 5.0) == .none)
        #expect(rule.handle(.layoutChanged, at: 5.02) == .none)
        #expect(rule.handle(.contentCollapsed, at: 5.035) == .restoreAnchor)
        #expect(rule.episodeUntil == 5.035 + ScrollAnchorRule.episodeDuration)
        #expect(rule.handle(.layoutChanged, at: 5.045) == .restoreAnchor)
    }

    @Test("경계 — 두 사건 사이가 짝 시간과 같으면 짝이다")
    func pairingWindowBoundary() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenNotified, at: 0)
        #expect(rule.handle(.contentCollapsed, at: ScrollAnchorRule.screenPairingWindow) == .restoreAnchor)
        var other = ScrollAnchorRule()
        _ = other.handle(.contentCollapsed, at: 0)
        #expect(other.handle(.screenNotified, at: ScrollAnchorRule.screenPairingWindow) == .restoreAnchor)
    }

    @Test("★ 두 사건 사이가 벌어지면(어느 쪽이 먼저든) 짝이 아니다 — 무너짐은 평소처럼 기억만 멈춘다")
    func farApartIsNotPair() {
        let late = ScrollAnchorRule.screenPairingWindow + 0.01
        var notifiedFirst = ScrollAnchorRule()
        #expect(notifiedFirst.handle(.screenNotified, at: 1.0) == .none)
        #expect(notifiedFirst.handle(.contentCollapsed, at: 1.0 + late) == .none)
        #expect(notifiedFirst.episodeUntil == nil)
        #expect(notifiedFirst.nextDeadline == 1.0 + late + ScrollAnchorRule.holdDuration)

        var collapsedFirst = ScrollAnchorRule()
        #expect(collapsedFirst.handle(.contentCollapsed, at: 1.0) == .none)
        #expect(collapsedFirst.handle(.screenNotified, at: 1.0 + late) == .none)
        #expect(collapsedFirst.episodeUntil == nil)
    }

    @Test("★ 알림 뒤 손으로 내리면 손이 이긴다 — 그 뒤 무너져도 알림과 짝짓지 않는다")
    func userScrollAfterNotificationCancelsPairing() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.screenNotified, at: 1.0) == .none)
        #expect(rule.handle(.userScrolled, at: 1.02) == .captureAnchor)
        #expect(rule.handle(.contentCollapsed, at: 1.04) == .none)
        #expect(rule.episodeUntil == nil)
    }

    @Test("무너짐 뒤 손으로 내리면 그 무너짐은 알림과 짝짓지 않는다")
    func userScrollAfterCollapseCancelsPairing() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.contentCollapsed, at: 1.0) == .none)
        #expect(rule.handle(.userScrolled, at: 1.02) == .captureAnchor)
        #expect(rule.handle(.screenNotified, at: 1.04) == .none)
        #expect(rule.episodeUntil == nil)
    }

    @Test("★ 짝으로 시작한 뒤 화면 객체가 바뀐 것이 이어서 잡히면 기간만 다시 센다 — 기억한 줄은 그대로(새로 기억하지 않는다)")
    func screenChangeAfterPairingKeepsAnchor() {
        var rule = ScrollAnchorRule()
        #expect(rule.handle(.userScrolled, at: 0) == .captureAnchor)
        var actions: [ScrollAnchorRule.Action] = []
        actions.append(rule.handle(.screenNotified, at: 5.0))
        actions.append(rule.handle(.contentCollapsed, at: 5.03))
        actions.append(rule.handle(.layoutChanged, at: 5.04))
        actions.append(rule.handle(.screenChanged, at: 5.06))
        #expect(rule.episodeUntil == 5.06 + ScrollAnchorRule.episodeDuration)
        actions.append(rule.handle(.widthChanged, at: 5.07))
        actions.append(rule.handle(.contentCollapsed, at: 5.1))
        actions.append(rule.handle(.timerFired, at: 5.5))
        #expect(!actions.contains(.captureAnchor))
        #expect(!actions.contains(.finishEpisode))
        #expect(actions.filter { $0 == .restoreAnchor }.count == 5)
        #expect(rule.handle(.timerFired, at: 5.06 + ScrollAnchorRule.episodeDuration) == .finishEpisode)
    }

    @Test("되돌리는 중에 온 알림은 기간을 늘리거나 다시 세지 않는다(접을 때 늦게 오는 끊김 알림)")
    func notificationDuringEpisodeIsIgnored() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        #expect(rule.handle(.screenNotified, at: 0.1) == .none)
        #expect(rule.episodeUntil == ScrollAnchorRule.episodeDuration)
    }

    @Test("되돌리는 기간이 끝났는데 시계가 아직 울리지 않은 때 온 화면 알림은 마무리하면서 그 시각을 기억한다 — 이어 0.15초 안에 무너지면 짝으로 시작")
    func notificationAfterExpiredEpisodeIsRemembered() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenChanged, at: 0)
        let expired = ScrollAnchorRule.episodeDuration + 0.05
        #expect(rule.handle(.screenNotified, at: expired) == .finishEpisode)
        #expect(rule.episodeUntil == nil)
        #expect(rule.handle(.contentCollapsed, at: expired + 0.1) == .restoreAnchor)
        #expect(rule.episodeStart == expired + 0.1)
    }

    @Test("짝은 한 번만 쓴다 — 되돌리기가 끝난 뒤의 무너짐은 지난 알림과 짝짓지 않는다")
    func pairingIsUsedOnce() {
        var rule = ScrollAnchorRule()
        _ = rule.handle(.screenNotified, at: 0)
        #expect(rule.handle(.contentCollapsed, at: 0.03) == .restoreAnchor)
        #expect(rule.handle(.timerFired, at: 0.03 + ScrollAnchorRule.episodeDuration) == .finishEpisode)
        #expect(rule.handle(.contentCollapsed, at: 0.03 + ScrollAnchorRule.episodeDuration + 0.01) == .none)
        #expect(rule.episodeUntil == nil)
    }

    @Test("짝 시간은 실측 간격보다 넉넉하되 짧다 — 무너짐이 알림보다 최대 71ms 앞, 51ms 뒤")
    func pairingWindowCoversMeasuredGaps() {
        #expect(ScrollAnchorRule.screenPairingWindow >= 0.071 * 1.5)
        #expect(ScrollAnchorRule.screenPairingWindow <= 0.2)
    }

    // MARK: 줄었지만 자리가 범위 안 — UIKit이 보이는 줄을 제자리에 두게 맡긴다

    @Test("★ 툴바 탭 펴기: 1,033 → 817pt로 줄었지만 자리 126이 새 끝 안이면 맡긴다 — 어림 줄 자리로 옮기면 UIKit이 되돌리지 않아 51pt 아래가 그려졌다")
    func shrinkInRangeIsLeftToUIKit() {
        #expect(ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 1033.0, heightAfter: 817.0, offsetBefore: 126, maxOffsetAfter: 173))
        // 펼친 폭에서 다시 어림으로 줄 때(997 → 817)도 — 무너짐 비율에 못 미쳐도 같다
        #expect(ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 997.0, heightAfter: 817.0, offsetBefore: 126, maxOffsetAfter: 173))
    }

    @Test("★ 화면 탭 펴기: 853 → 420pt로 줄어 자리가 새 끝을 넘으면(UIKit이 맨 위로 당김) 맡기지 않는다 — 높이가 돌아오면 되돌린다")
    func clampedShrinkIsNotLeft() {
        #expect(!ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 853.5, heightAfter: 420.3, offsetBefore: 150, maxOffsetAfter: -82))
    }

    @Test("늘거나 그대로면 맡기지 않는다 — 높이가 돌아오는 변화에서 보던 줄로 맞춘다")
    func growthIsNotLeft() {
        #expect(!ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 817, heightAfter: 1033, offsetBefore: 75, maxOffsetAfter: 389))
        #expect(!ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 817, heightAfter: 817, offsetBefore: 75, maxOffsetAfter: 173))
    }

    @Test("새 끝에 딱 닿은 자리는 범위 안이다")
    func shrinkToExactEndIsLeft() {
        #expect(ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 1000, heightAfter: 900, offsetBefore: 300, maxOffsetAfter: 300))
        #expect(!ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: 1000, heightAfter: 900, offsetBefore: 301, maxOffsetAfter: 300))
    }

    // MARK: 미룬 되돌리기 — 그리기 전에, 횟수 상한

    @Test("★ 미룬 되돌리기는 그리기 전에 한다 — 다음 차례로 밀면 그 사이 틀린 자리(개인정보 292pt)가 펴는 첫 프레임에 찍혔다")
    func deferredRestoreRunsBeforeRender() {
        #expect(ScrollAnchorRule.deferredRestoreTiming(beforeRenderCount: 0) == .beforeRender)
        #expect(ScrollAnchorRule.deferredRestoreTiming(beforeRenderCount: ScrollAnchorRule.beforeRenderRestoreLimit - 1) == .beforeRender)
    }

    @Test("★ 그리기 전 되돌리기도 상한에 걸리면 다음 차례로 넘긴다 — UIKit과 서로 고치며 끝없이 돌지 않게")
    func deferredRestoreFallsBackToNextTurn() {
        #expect(ScrollAnchorRule.deferredRestoreTiming(beforeRenderCount: ScrollAnchorRule.beforeRenderRestoreLimit) == .nextTurn)
        #expect(ScrollAnchorRule.deferredRestoreTiming(beforeRenderCount: ScrollAnchorRule.beforeRenderRestoreLimit + 5) == .nextTurn)
        #expect(ScrollAnchorRule.beforeRenderRestoreLimit >= 1 && ScrollAnchorRule.beforeRenderRestoreLimit <= 5)
    }
}
