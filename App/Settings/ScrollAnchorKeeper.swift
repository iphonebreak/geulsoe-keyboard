import SwiftUI
import UIKit
import TadakDomain

/// 듀오를 접거나 펴도 설정 목록에서 보던 줄을 지킨다(v1.6.1). `settingsFormWidth()`가 아이폰 목록에 붙인다 — 붙이는 곳은 거기 한 곳이다.
///
/// 원인은 시스템 쪽이다: 화면이 바깥 화면 ↔ 안쪽 화면으로 옮겨 갈 때 SwiftUI 목록이 재 둔 줄 높이를 버리고 어림값으로 다시 짜
/// 내용 높이가 잠깐 절반 아래로 줄고, UIKit이 넘친 자리를 끝으로 당긴다(높이가 돌아와도 자리는 그대로 — 맨 위로 튄 것처럼 보인다).
/// 그래서 보던 줄을 기억했다가 **화면이 바뀐 때만** 애니메이션 없이 되돌린다. 언제 기억하고 되돌릴지는 TadakDomain `ScrollAnchorRule`.
///
/// - 숨은 UIView 하나를 목록 뒤에 깔고, 그 뷰에서 가장 가까운 `UICollectionView`(SwiftUI `Form`·`List`의 바탕)를 찾아 KVO로만 본다.
///   제스처 인식기를 더하지 않는다(툴바 편집기·키보드 탭의 누름 인식기와 겹치지 않게).
/// - 자리 숫자만 다룬다. 줄 내용·설정 값은 읽지 않는다.
/// - 구현·측정 `docs/v1.6.1/release/impl-v161-unfold-scroll-jump.md`
struct ScrollAnchorKeeperAttachment: UIViewRepresentable {

    func makeUIView(context: Context) -> ScrollAnchorFinderView {
        ScrollAnchorFinderView()
    }

    func updateUIView(_ view: ScrollAnchorFinderView, context: Context) {}
}

/// 목록 뒤에 깔리는 빈 뷰 — 창에 붙으면 가까운 목록을 찾아 `ScrollAnchorKeeper`를 단다
final class ScrollAnchorFinderView: UIView {

    /// 찾기를 다음 차례로 미루는 최대 횟수 — 목록이 이 뷰보다 늦게 붙는 경우
    private static let findRetryLimit = 5
    /// 위로 올라가며 찾는 조상 수 상한(뷰 컨트롤러의 뿌리 뷰에서도 멈춘다)
    private static let ancestorLimit = 8
    /// 한 조상 아래로 내려가며 찾는 깊이 상한
    private static let descendantDepthLimit = 6

    private var keeper: ScrollAnchorKeeper?
    private var findRetries = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        findRetries = 0
        attachIfNeeded()
    }

    private func attachIfNeeded() {
        guard window != nil, keeper?.collectionView == nil else { return }
        if let found = nearestCollectionView() {
            keeper = ScrollAnchorKeeper(collectionView: found) { [weak self] in self?.setNeedsLayout() }
            return
        }
        guard findRetries < Self.findRetryLimit else { return }
        findRetries += 1
        DispatchQueue.main.async { [weak self] in self?.attachIfNeeded() }
    }

    /// 미룬 되돌리기를 그리기 전에 — 이 뷰는 목록 레이아웃 바깥이라, 목록 레이아웃 도중 다시 표시해 두면 목록 레이아웃이 끝난 뒤 불린다
    /// (`ScrollAnchorKeeper.layoutPassDidRun`). 같은 그리기 묶음 안이라는 보장은 문서로 확인하지 않았다 — 듀오 펴기 실측에서 같이 걸어 둔
    /// 다음 차례 것보다 먼저 불렸고, 넣은 뒤 녹화 40번에서 튄 프레임이 0이었다
    override func layoutSubviews() {
        super.layoutSubviews()
        keeper?.layoutPassDidRun()
    }

    private func nearestCollectionView() -> UICollectionView? {
        var ancestor = superview
        var level = 0
        while let current = ancestor, level < Self.ancestorLimit {
            if let found = Self.firstCollectionView(under: current) { return found }
            if current.next is UIViewController { return nil }
            ancestor = current.superview
            level += 1
        }
        return nil
    }

    /// 너비 우선 — 가까운 것부터
    private static func firstCollectionView(under root: UIView) -> UICollectionView? {
        var level: [UIView] = [root]
        for _ in 0..<descendantDepthLimit {
            var next: [UIView] = []
            for view in level {
                if let found = view as? UICollectionView { return found }
                next.append(contentsOf: view.subviews)
            }
            if next.isEmpty { return nil }
            level = next
        }
        return nil
    }
}

/// 목록 하나의 보던 줄을 기억하고 되돌린다
@MainActor
final class ScrollAnchorKeeper {

    /// 자리 비교에서 같다고 볼 차이(pt)
    private static let tolerance: CGFloat = 0.5
    /// 레이아웃 도중 UIKit이 되돌린 자리를 이만큼 다시 옮기면 그 레이아웃 안에서는 더 고치지 않는다 — 서로 고치며 레이아웃이 끝없이 돈다.
    /// 가까운 차이(`nearbyGap`)는 UIKit 자리를 따르고, 먼 차이는 미뤄 한 번 맞춘다 — 먼저 그리기 전(숨은 뷰 레이아웃)에, 한 번의 되돌리는 기간에
    /// `ScrollAnchorRule.beforeRenderRestoreLimit`번까지. 그 횟수를 넘었거나 숨은 뷰 레이아웃이 불리지 않으면 다음 차례에 맞춘다(`scheduleDeferredRestore`).
    /// 실측: 펼친 키보드 탭에서 UIKit(`UICollectionView`의 자리 복원)이 접힌 높이로 셈한 자리를 고집했다
    private static let undoLimit = 2
    /// UIKit 자리를 따라도 보던 줄이 화면에 남는 차이(pt)
    private static let nearbyGap: CGFloat = 40

    private enum Anchor {
        /// 맨 위 — 큰 제목 머리까지 다시 보인다
        case top
        /// 화면 안에서 시작하는 첫 줄과, 그 줄이 목록 위 끝에서 몇 pt 아래 있었는지
        case rowBelowTop(IndexPath, pointsFromViewTop: CGFloat)
        /// 화면을 다 덮는 긴 줄 — 그 줄과, 보이는 위 끝이 그 줄 안 어디에 있었는지
        case rowCoveringTop(IndexPath, pointsFromRowTop: CGFloat, rowHeight: CGFloat)
    }

    private(set) weak var collectionView: UICollectionView?
    private var rule = ScrollAnchorRule()
    private var anchor: Anchor?
    /// 마지막으로 기억할 때 목록이 놓였던 화면 — 그 사이 화면이 바뀌었는지 본다(`rememberedScreen`)
    private weak var anchorScreen: UIScreen?
    /// 화면을 기억한 적이 있나 — `anchorScreen`은 약한 참조라 접히며 떨어진 화면이 풀리면 nil이 된다. 그것을 '기억한 적 없음'과 가른다
    private var hasAnchorScreen = false
    private var lastWidth: CGFloat
    private var offsetBeforeSizeChange: CGFloat?
    private var heightBeforeSizeChange: CGFloat = 0
    private var isRestoring = false
    private var lastRestoredOffset: CGFloat?
    private var undoCount = 0
    private var isDeferredRestorePending = false
    /// 그리기 전 되돌리기를 걸어 두었다 — 숨은 뷰의 다음 레이아웃에서 한다
    private var isBeforeRenderRestorePending = false
    /// 이번 되돌리는 기간에 그리기 전 되돌리기를 건 횟수(`ScrollAnchorRule.deferredRestoreTiming`)
    private var beforeRenderCount = 0
    /// 숨은 뷰에 레이아웃을 다시 표시한다 — 그리기 전 되돌리기 자리
    private let requestLayoutPass: () -> Void
    private var timerGeneration = 0
    private var scheduledDeadline: Double?
    private var observations: [NSKeyValueObservation] = []
    /// 지금 처리 중인 크기 변화가 '줄었지만 자리가 새 끝 안'이다 — 그동안은 되돌리지 않는다(`ScrollAnchorRule.leavesShrinkToUIKit`)
    private var leavesPositionToUIKit = false
    private nonisolated(unsafe) var screenObservers: [NSObjectProtocol] = []

    init(collectionView: UICollectionView, requestLayoutPass: @escaping () -> Void) {
        self.collectionView = collectionView
        self.requestLayoutPass = requestLayoutPass
        lastWidth = collectionView.bounds.width
        observe(collectionView)
        capture()
    }

    deinit {
        screenObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: 보기

    private func observe(_ view: UICollectionView) {
        observations = [
            view.observe(\.contentOffset, options: [.old]) { [weak self] _, change in
                let old = change.oldValue?.y
                MainActor.assumeIsolated { self?.offsetChanged(from: old) }
            },
            view.observe(\.contentSize, options: [.prior, .new]) { [weak self] _, change in
                let isPrior = change.isPrior
                MainActor.assumeIsolated { self?.sizeChanged(isPrior: isPrior) }
            },
            // `frame`은 애플이 KVO를 보장하지 않는다 — 크기가 `bounds`·`center`로만 바뀌면 안 올 수 있다. 안 와도 '폭 변화로 1초 멈춤'이
            // 빠지고 크기 변화가 0.5초 잠잠해지기를 기다릴 뿐 되돌리기는 일어나지 않아 해가 없다(화면이 바뀐 것은 `send`가 화면 객체로 따로 본다)
            view.observe(\.frame, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.frameChanged() }
            },
        ]
        // 화면이 붙고 떨어진 알림 — 듀오를 접고 펼 때 온다. 일반 아이폰에 외부 모니터·AirPlay가 붙고 떨어질 때도 와서,
        // 알림만으로는 되돌리지 않는다 — 목록이 놓인 화면 객체가 실제로 바뀌었거나(`followScreen`), 손 아닌 무너짐과 짝으로 올 때만(`screenNotified`)
        for name in [UIScreen.didConnectNotification, UIScreen.didDisconnectNotification] {
            screenObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenNotified() }
            })
        }
    }

    private var isUserScrolling: Bool {
        guard let view = collectionView else { return false }
        return view.isTracking || view.isDragging || view.isDecelerating
    }

    private func offsetChanged(from old: CGFloat?) {
        guard !isRestoring else { return }
        // 되돌린 자리를 UIKit이 곧바로 다시 옮겼다 — 몇 번 되풀이되면 가까운 자리는 UIKit에 맡긴다(`restore`)
        if let restored = lastRestoredOffset, let old, abs(old - restored) <= Self.tolerance, !isUserScrolling {
            undoCount += 1
        }
        // 크기를 바꾸는 도중 UIKit이 당긴 자리는 크기 변화 하나로 본다(`sizeChanged`)
        guard offsetBeforeSizeChange == nil else { return }
        send(isUserScrolling ? .userScrolled : .layoutChanged)
    }

    private func sizeChanged(isPrior: Bool) {
        guard let view = collectionView else { return }
        if isPrior {
            offsetBeforeSizeChange = view.contentOffset.y
            heightBeforeSizeChange = view.contentSize.height
            return
        }
        let before = offsetBeforeSizeChange ?? view.contentOffset.y
        offsetBeforeSizeChange = nil
        guard !isUserScrolling else { return }
        let collapsed = ScrollAnchorRule.isCollapse(heightBefore: heightBeforeSizeChange, heightAfter: view.contentSize.height,
                                                    offsetBefore: before, maxOffsetAfter: maxOffset(of: view))
        // 줄었어도 자리가 새 끝 안이면 이 변화에서는 옮기지 않는다 — UIKit이 보이는 줄을 제자리에 두고 높이가 돌아오면 되돌린다
        leavesPositionToUIKit = ScrollAnchorRule.leavesShrinkToUIKit(heightBefore: heightBeforeSizeChange, heightAfter: view.contentSize.height,
                                                                      offsetBefore: before, maxOffsetAfter: maxOffset(of: view))
        send(collapsed ? .contentCollapsed : .layoutChanged)
        leavesPositionToUIKit = false
    }

    private func frameChanged() {
        guard let view = collectionView, !isRestoring else { return }
        let width = view.bounds.width
        guard abs(width - lastWidth) > Self.tolerance else { return }
        lastWidth = width
        send(.widthChanged)
    }

    // MARK: 판정과 실행

    private func send(_ event: ScrollAnchorRule.Event) {
        guard let view = collectionView, view.window != nil else { return }
        let now = CACurrentMediaTime()
        // 손으로 내리면 화면이 바뀌었어도 손이 이기고, 그 자리를 기억하며 화면도 새로 적는다(`capture`)
        if event != .userScrolled { followScreen(of: view, at: now) }
        perform(handle(event, at: now), byUser: event == .userScrolled)
        scheduleTimer()
    }

    /// 화면 알림 — 목록이 놓인 화면 객체가 이미 바뀌었으면 바로 되돌리기를 시작한다. 펼 때는 알림 순간 객체가 아직 옛것이라
    /// 규칙에 알림만 알린다(`screenNotified`): 손 아닌 무너짐과 짧은 시간 안에 짝으로 오면 객체가 바뀌기를 기다리지 않고 시작하고,
    /// 알림만 오면(일반 아이폰의 외부 모니터·AirPlay) 아무 일도 없다. 객체가 바뀐 것은 다음 크기 변화(`send`)에서도 알아챈다
    private func screenNotified() {
        guard let view = collectionView, view.window != nil else { return }
        let now = CACurrentMediaTime()
        if !followScreen(of: view, at: now) { perform(handle(.screenNotified, at: now)) }
        scheduleTimer()
    }

    /// 기억한 뒤 목록이 다른 화면으로 옮겨 갔으면(듀오 접기·펴기, 보이지 않던 탭이 펼친 뒤 다시 보일 때) 되돌리기를 시작한다
    @discardableResult
    private func followScreen(of view: UICollectionView, at now: Double) -> Bool {
        let screen = view.window?.windowScene?.screen
        guard ScrollAnchorRule.isScreenMove(rememberedScreen(comparedWith: screen)) else { return false }
        anchorScreen = screen
        perform(handle(.screenChanged, at: now))
        return true
    }

    /// 규칙에 사건을 넘긴다 — 되돌리기가 새로 시작되면(화면 바뀜, 알림과 무너짐의 짝) UIKit과 서로 고친 횟수를 비운다
    private func handle(_ event: ScrollAnchorRule.Event, at now: Double) -> ScrollAnchorRule.Action {
        let startBefore = rule.episodeStart
        let action = rule.handle(event, at: now)
        if let start = rule.episodeStart, start != startBefore {
            lastRestoredOffset = nil
            undoCount = 0
            beforeRenderCount = 0
        }
        return action
    }

    private func rememberedScreen(comparedWith screen: UIScreen?) -> ScrollAnchorRule.RememberedScreen {
        guard hasAnchorScreen else { return .notRemembered }
        guard let screen else { return .currentUnknown }
        guard let remembered = anchorScreen else { return .released }
        return remembered === screen ? .same : .different
    }

    private func perform(_ action: ScrollAnchorRule.Action, byUser: Bool = false) {
        switch action {
        case .none: break
        case .captureAnchor: capture(keepingIfInPlace: !byUser)
        case .restoreAnchor: restore()
        case .finishEpisode: finish()
        }
    }

    private func scheduleTimer() {
        guard let deadline = rule.nextDeadline else {
            scheduledDeadline = nil
            return
        }
        guard deadline != scheduledDeadline else { return }
        scheduledDeadline = deadline
        timerGeneration += 1
        let generation = timerGeneration
        let delay = max(0, deadline - CACurrentMediaTime())
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, generation == self.timerGeneration else { return }
            self.scheduledDeadline = nil
            self.send(.timerFired)
        }
    }

    // MARK: 자리

    private func minOffset(of view: UICollectionView) -> CGFloat {
        -view.adjustedContentInset.top
    }

    private func maxOffset(of view: UICollectionView) -> CGFloat {
        let inset = view.adjustedContentInset
        return max(-inset.top, view.contentSize.height - view.bounds.height + inset.bottom)
    }

    /// - Parameter keepingIfInPlace: 지금 자리가 기억한 줄이 가리키는 자리 그대로면 줄을 바꾸지 않는다. 접은 화면에서 위 줄(채움글 안내 카드)이
    ///   줄어 기억한 줄을 같은 높이에 둘 수 없으면 자리가 맨 위로 밀리는데, 그걸 다시 기억하면 펼 때 맨 위로 갔다(실측). 손으로 내리면 늘 새로 기억한다
    private func capture(keepingIfInPlace: Bool = false) {
        lastRestoredOffset = nil
        undoCount = 0
        guard let view = collectionView, view.window != nil else { return }
        if keepingIfInPlace, let target = target(in: view), abs(view.contentOffset.y - target) <= Self.tolerance { return }
        if let screen = view.window?.windowScene?.screen {
            anchorScreen = screen
            hasAnchorScreen = true
        }
        let offset = view.contentOffset.y
        if offset <= minOffset(of: view) + Self.tolerance {
            anchor = .top
            return
        }
        let inset = view.adjustedContentInset
        let viewportTop = offset + inset.top
        let viewportBottom = offset + view.bounds.height - inset.bottom
        let visible = view.indexPathsForVisibleItems.compactMap { path in
            view.layoutAttributesForItem(at: path).map { (path, $0.frame) }
        }.filter { $0.1.maxY > viewportTop && $0.1.minY < viewportBottom }
        // 위 끝에 조금 걸친 줄보다 화면 안에서 시작하는 첫 줄이 보던 줄이다 — 걸친 줄의 높이가 폭 따라 크게 바뀌면(채움글 안내 카드)
        // 그 줄 안 비율로는 아래 줄들이 화면 밖으로 밀렸다(실측). 화면을 다 덮는 긴 줄뿐이면 그 줄 안 자리를 기억한다
        let starting = visible.filter { $0.1.minY >= viewportTop - Self.tolerance }
        if let first = starting.min(by: { $0.1.minY < $1.1.minY }) {
            anchor = .rowBelowTop(first.0, pointsFromViewTop: first.1.minY - offset)
        } else if let covering = visible.min(by: { $0.1.minY < $1.1.minY }) {
            anchor = .rowCoveringTop(covering.0, pointsFromRowTop: viewportTop - covering.1.minY, rowHeight: covering.1.height)
        }
    }

    private func restore() {
        guard !leavesPositionToUIKit, let view = collectionView, let target = target(in: view) else { return }
        let gap = abs(view.contentOffset.y - target)
        guard gap > Self.tolerance else { return }
        if undoCount >= Self.undoLimit {
            // 레이아웃 도중 UIKit과 서로 고치고 있다 — 가까운 차이는 맡기고, 먼 차이는 미뤄 한 번 맞춘다(그리기 전 먼저, 안 되면 다음 차례)
            if gap >= Self.nearbyGap { scheduleDeferredRestore() }
            return
        }
        apply(target, to: view)
    }

    private func apply(_ target: CGFloat, to view: UICollectionView) {
        isRestoring = true
        // 화면이 바뀌기 전 무너짐 때 UIKit이 걸어 둔 자리 당기기 애니메이션이 남아 있으면 먼저 멈춘다 — 안 멈추면 되돌린 자리를
        // 매 프레임 다시 끌고 간다(`setContentOffset(_:animated: false)`로는 멈추지 않았다, 실측). iOS 17.0~17.3은 이 API가 없어 멈추지 않는다
        if #available(iOS 17.4, *) {
            view.stopScrollingAndZooming()
        }
        view.setContentOffset(CGPoint(x: view.contentOffset.x, y: target), animated: false)
        isRestoring = false
        lastRestoredOffset = target
    }

    /// 이 레이아웃이 끝난 뒤 한 번 — 그리기 전에 하고(숨은 뷰의 레이아웃), 그 횟수가 상한에 걸렸으면 다음 차례에.
    /// 다음 차례로만 밀면 그 사이 화면이 먼저 그려져 틀린 자리가 펴는 첫 프레임에 찍혔다. 다음 차례 것은 그리기 전 것이 불리지 않을 때의 받침이기도 하다
    private func scheduleDeferredRestore() {
        if ScrollAnchorRule.deferredRestoreTiming(beforeRenderCount: beforeRenderCount) == .beforeRender, !isBeforeRenderRestorePending {
            isBeforeRenderRestorePending = true
            beforeRenderCount += 1
            requestLayoutPass()
        }
        guard !isDeferredRestorePending else { return }
        isDeferredRestorePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isDeferredRestorePending = false
            self.isBeforeRenderRestorePending = false
            self.runDeferredRestore()
        }
    }

    /// 숨은 뷰가 레이아웃됐다 — 그리기 전 되돌리기를 걸어 두었으면 지금 한다
    func layoutPassDidRun() {
        guard isBeforeRenderRestorePending else { return }
        isBeforeRenderRestorePending = false
        runDeferredRestore()
    }

    /// 미룬 되돌리기 — 되돌리는 기간 안이고 손으로 내리는 중이 아닐 때만
    private func runDeferredRestore() {
        guard let until = rule.episodeUntil, CACurrentMediaTime() < until, !isUserScrolling,
              let view = collectionView, view.window != nil, let target = target(in: view) else { return }
        undoCount = 0
        guard abs(view.contentOffset.y - target) > Self.tolerance else { return }
        apply(target, to: view)
    }

    /// 기억한 줄의 자리를 지금 내용 범위 안으로 — 넘치게 두면 UIKit이 레이아웃마다 끝으로 당겨 서로 고치게 된다.
    /// 높이가 잠깐 줄어든 동안은 줄어든 끝에 머물고, 높이가 돌아오는 크기 변화에서 다시 맞춘다
    private func target(in view: UICollectionView) -> CGFloat? {
        unclampedTarget(in: view).map { min(max($0, minOffset(of: view)), maxOffset(of: view)) }
    }

    private func unclampedTarget(in view: UICollectionView) -> CGFloat? {
        switch anchor {
        case nil: return nil
        case .top: return minOffset(of: view)
        case let .rowBelowTop(path, fromViewTop):
            guard let frame = frame(of: path, in: view) else { return nil }
            // 같은 화면 높이에 — 다만 그사이 큰 제목 막대가 다시 펼쳐져 가리는 자리면 막대 바로 아래로.
            // 펼 때 UIKit이 자리를 맨 위 근처로 당기며 큰 제목이 다시 펼쳐진 채 남는다(위 여백 24 → 82pt, 실측)
            return frame.minY - max(fromViewTop, view.adjustedContentInset.top)
        case let .rowCoveringTop(path, points, oldHeight):
            guard let frame = frame(of: path, in: view) else { return nil }
            // 줄 높이가 바뀌었으면 줄 안 같은 비율로
            let inside = oldHeight > 0 ? points / oldHeight * frame.height : points
            return frame.minY + inside - view.adjustedContentInset.top
        }
    }

    private func frame(of path: IndexPath, in view: UICollectionView) -> CGRect? {
        guard path.section < view.numberOfSections, path.item < view.numberOfItems(inSection: path.section) else { return nil }
        return view.layoutAttributesForItem(at: path)?.frame
    }

    /// 되돌리기 끝 — 높이가 자리 잡았는데도 넘쳐 있으면 끝에 맞추고, 지금 줄을 기억한다
    private func finish() {
        if let view = collectionView, view.contentOffset.y > maxOffset(of: view) + Self.tolerance {
            isRestoring = true
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: maxOffset(of: view)), animated: false)
            isRestoring = false
        }
        capture(keepingIfInPlace: true)
    }
}
