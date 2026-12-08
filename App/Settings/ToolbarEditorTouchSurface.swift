import SwiftUI
import UIKit

/// 툴바 도구 편집의 터치 알림 — `ToolbarOrderPreview`가 판정(TadakDomain)·그리기로 잇는다.
/// 좌표는 모두 **편집 영역**(미리보기 줄 왼쪽 위가 원점, pt) 기준이다 — 터치 층이 편집 영역 전체를 같은 원점으로 덮는다.
struct ToolbarEditorTouchHandlers {
    /// 이 자리를 꾹 누르면 도구를 집을 수 있는가(툴바 아이콘·목록 칸 위). 아니면 꾹 누름이 실패해 스크롤·넘김을 막지 않는다
    var canLift: @MainActor (CGPoint) -> Bool = { _ in false }
    /// 꾹 눌러 집었다(손가락 자리)
    var lifted: @MainActor (CGPoint) -> Void = { _ in }
    /// 집은 채 끌고 있다
    var dragged: @MainActor (CGPoint) -> Void = { _ in }
    /// 손을 뗐다 — nil이면 **시스템 취소**(전화·알림·다른 인식기) — 아무 것도 바꾸지 않고 정리만 한다
    var dropped: @MainActor (CGPoint?) -> Void = { _ in }
    /// 이 자리에서 옆으로 밀면 줄을 넘기는가(미리보기 줄 위)
    var canSwipe: @MainActor (CGPoint) -> Bool = { _ in false }
    /// 미는 중 — 닿은 자리부터의 가로 거리
    var swiped: @MainActor (CGFloat) -> Void = { _ in }
    /// 밀기 끝 — 가로 거리와 손을 뗄 때의 가로 빠르기(pt/초). 빠르기가 nil이면 취소(제자리로)
    var swipeEnded: @MainActor (_ translation: CGFloat, _ velocity: CGFloat?) -> Void = { _, _ in }
    /// 이 자리를 짧게 누르면 할 일이 있는가(페이지 점)
    var canTap: @MainActor (CGPoint) -> Bool = { _ in false }
    var tapped: @MainActor (CGPoint) -> Void = { _ in }
}

/// 툴바 도구 편집 영역 위의 **투명 UIKit 터치 층**(2026-12-07 사장님 실기 — 「뻑뻑하다」·편집 버튼 없이 끌기).
///
/// **왜 UIKit인가:** 편집 영역은 위아래로 스크롤되는 설정 `Form` 안에 있다. SwiftUI `DragGesture`는 시스템·스크롤 인식기의
/// 판정을 기다렸다 움직여(키캡의 `KeyTouchSurface`와 같은 종류 — `docs/v1.4.0/design-reviews/key-touch-uikit.md`) 줄 넘김이 늦고 끊겼다.
/// UIKit 인식기는 방향을 보고 스크롤과 정식으로 순서를 정한다.
///
/// - **꾹 누르기**(`UILongPressGestureRecognizer`, 0.3초·흔들림 10pt): 도구 위에서만 시작하고 시작한 뒤에는 끄는 동안 계속 위치를 준다.
///   0.3초 전에 10pt 넘게 움직이면 실패해 스크롤·넘김이 그대로 된다.
/// - **옆으로 밀기**(`UIPanGestureRecognizer`): 미리보기 줄에서 **가로가 더 큰** 움직임만. 설정 화면 스크롤(`UIScrollView` 팬)은
///   이 인식기가 실패하기를 기다린다 — 세로 움직임이면 곧바로 실패하므로 스크롤이 늦지 않는다.
/// - **짧게 누르기**(`UITapGestureRecognizer`): 페이지 점만.
/// - VoiceOver에는 보이지 않는다 — 아래 SwiftUI 칸들의 이름·동작이 그대로 읽힌다.
/// - 판정(어느 도구·놓을 자리·넘김)은 TadakDomain(`ToolbarPageEditorLayout`·`ToolbarPageTurn`)과 `ToolbarOrderPreview`, 이 파일은 배선만.
///   iOS 전용이라 `swift test`가 컴파일하지 않는다 — 고치면 `xcodebuild build`까지 돌린다.
struct ToolbarEditorTouchSurface: UIViewRepresentable {

    let handlers: ToolbarEditorTouchHandlers

    func makeUIView(context: Context) -> ToolbarEditorTouchView {
        let view = ToolbarEditorTouchView()
        view.handlers = handlers
        return view
    }

    func updateUIView(_ view: ToolbarEditorTouchView, context: Context) {
        // 폭·페이지가 바뀌면 클로저도 새 값을 본다 — 진행 중인 인식 상태는 인식기에 남는다
        view.handlers = handlers
    }

    /// 편집 화면이 사라졌다 — 알림을 비운다(떨어져 나간 뷰의 인식기가 늦게 보내는 알림이 저장을 건드리지 않게)
    static func dismantleUIView(_ view: ToolbarEditorTouchView, coordinator: ()) {
        view.handlers = ToolbarEditorTouchHandlers()
    }
}

/// 편집 영역 크기의 투명 뷰 — 그리지 않고 인식기만 단다
final class ToolbarEditorTouchView: UIView, UIGestureRecognizerDelegate {

    /// 이만큼(초) 누르고 있어야 집힌다 — 사장님 결정 2026-12-07 「꾹 눌러 집기, 약 0.3초」
    static let liftDelay: TimeInterval = 0.3
    /// 집히기 전 이만큼(pt) 넘게 움직이면 집기가 아니다(스크롤·넘김으로 넘긴다)
    static let liftSlop: CGFloat = 10

    var handlers = ToolbarEditorTouchHandlers()

    private let lift = UILongPressGestureRecognizer()
    private let swipe = UIPanGestureRecognizer()
    private let tap = UITapGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true

        lift.minimumPressDuration = Self.liftDelay
        lift.allowableMovement = Self.liftSlop
        lift.addTarget(self, action: #selector(handleLift(_:)))
        swipe.maximumNumberOfTouches = 1
        swipe.addTarget(self, action: #selector(handleSwipe(_:)))
        tap.addTarget(self, action: #selector(handleTap(_:)))
        for recognizer in [lift, swipe, tap] as [UIGestureRecognizer] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func handleLift(_ recognizer: UILongPressGestureRecognizer) {
        let location = recognizer.location(in: self)
        switch recognizer.state {
        case .began: handlers.lifted(location)
        case .changed: handlers.dragged(location)
        case .ended: handlers.dropped(location)
        case .cancelled, .failed: handlers.dropped(nil)
        default: break
        }
    }

    @objc private func handleSwipe(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began {
            // 넘김으로 인정되기까지 움직인 거리(인식기의 시작 문턱)를 버린다 — 시작하는 순간 줄이 그만큼 한 번에 튀지 않게
            // (2026-12-07 사장님 실기 「뚝뚝 끊긴다」). 줄은 여기서부터 손가락을 따른다
            recognizer.setTranslation(.zero, in: self)
        }
        let translation = recognizer.translation(in: self).x
        switch recognizer.state {
        case .began, .changed: handlers.swiped(translation)
        case .ended: handlers.swipeEnded(translation, recognizer.velocity(in: self).x)
        case .cancelled, .failed: handlers.swipeEnded(translation, nil)
        default: break
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        handlers.tapped(recognizer.location(in: self))
    }

    // MARK: 시작 판정

    /// `UIView`의 판정이자 delegate 판정(같은 이름이라 하나로 둔다). UIView 쪽은 **이 뷰에서 시작한 터치의 조상 인식기**
    /// (설정 화면 스크롤 팬 등)에도 불리므로, 우리 인식기가 아니면 기본 판정(`super`)을 그대로 따른다
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        let location = recognizer.location(in: self)
        if recognizer === lift { return handlers.canLift(location) }
        if recognizer === tap { return handlers.canTap(location) }
        if recognizer === swipe {
            // 가로가 더 큰 움직임만 — 세로면 곧바로 실패해 설정 화면 스크롤로 넘긴다. 자리는 **닿은 곳**으로 본다
            let velocity = swipe.velocity(in: self)
            let moved = swipe.translation(in: self)
            let start = CGPoint(x: location.x - moved.x, y: location.y - moved.y)
            return abs(velocity.x) > abs(velocity.y) && handlers.canSwipe(start)
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    // MARK: UIGestureRecognizerDelegate

    /// ★ 설정 화면 스크롤(조상 `UIScrollView`의 팬)은 줄 넘김 밀기가 **실패하기를 기다린다** — 미리보기 줄에서 옆으로 밀면
    /// 넘김이 이기고, 위아래로 밀면 넘김이 바로 실패해 스크롤이 늦지 않는다. 꾹 누르기는 기다리게 하지 않는다(스크롤을 늦추지 않음)
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        recognizer === swipe && other.view is UIScrollView
    }
}
