import CoreGraphics
import Foundation
import Testing
@testable import KeyboardUI

/// 키캡 터치 추적기 — iOS에서 키캡 누름을 SwiftUI `DragGesture` 대신 UIKit 인식기로 받는다(3행 지연, PDR `key-touch-uikit.md`).
///
/// 인식기(`KeyTouchRecognizer`)는 `swift test`가 누를 수 없어(UITouch를 만들 수 없다) **어느 터치를 따라가고 무엇을 알릴지**만
/// 이 값 타입에 두고 여기서 고정한다. 알림 뒤의 일(클릭음·⌫ 반복·무장·트랙패드)은 그대로 `KeyCapPressState`다.
@Suite("키캡 — UIKit 터치 추적기")
struct KeyTouchTrackerTests {

    typealias Tracker = KeyTouchTracker<Int>

    @Test("닿으면 바로 알린다 — 첫 손가락만 따라간다")
    func beganTracksFirstTouch() {
        var tracker = Tracker()

        #expect(tracker.began(1, x: 100) == .began)
        #expect(tracker.isTracking)
    }

    @Test("같은 키에 둘째 손가락 — 무시한다(첫 누름을 건드리지 않는다)")
    func secondTouchIsIgnored() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(tracker.began(2, x: 140) == nil)
        #expect(tracker.moved(2, x: 180) == nil)
        #expect(tracker.ended(2) == nil)
        #expect(tracker.isTracking)
        #expect(tracker.ended(1) == .ended)
    }

    @Test("움직임은 닿은 자리부터의 가로 이동량 — 트랙패드가 쓴다(DragGesture translation.width와 같은 뜻)")
    func movedReportsHorizontalTranslation() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(tracker.moved(1, x: 112) == .moved(12))
        #expect(tracker.moved(1, x: 90) == .moved(-10))
    }

    @Test("손 뗌 — 한 번만 알리고 추적을 끝낸다")
    func endedOnce() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(tracker.ended(1) == .ended)
        #expect(!tracker.isTracking)
        #expect(tracker.ended(1) == nil)
        #expect(tracker.moved(1, x: 120) == nil)
    }

    @Test("시스템 취소 — 터치 잃음(입력 없이 버림)")
    func cancelledIsLost() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(tracker.cancelled(1) == .lost)
        #expect(!tracker.isTracking)
    }

    @Test("다른 인식기에 밀려 초기화됨(reset) — 따라가던 터치가 있으면 터치 잃음")
    func resetWhileTrackingIsLost() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(tracker.reset() == .lost)
        #expect(!tracker.isTracking)
    }

    @Test("손 뗌 뒤 UIKit이 부르는 reset — 아무것도 알리지 않는다(이중 정리 없음)")
    func resetAfterEndIsSilent() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)
        _ = tracker.ended(1)

        #expect(tracker.reset() == nil)
        var fresh = Tracker()
        #expect(fresh.reset() == nil)
    }

    @Test("취소 뒤 UIKit이 부르는 reset — 터치 잃음을 두 번 알리지 않는다")
    func resetAfterCancelIsSilent() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)
        _ = tracker.cancelled(1)

        #expect(tracker.reset() == nil)
    }

    @Test("닿기 전의 움직임·손 뗌 — 무시한다")
    func eventsBeforeBeganAreIgnored() {
        var tracker = Tracker()

        #expect(tracker.moved(1, x: 120) == nil)
        #expect(tracker.ended(1) == nil)
        #expect(!tracker.isTracking)
    }

    @Test("끝난 뒤 새 누름 — 새 시작점에서 다시 잰다")
    func nextPressStartsFresh() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)
        _ = tracker.ended(1)

        #expect(tracker.began(2, x: 300) == .began)
        #expect(tracker.moved(2, x: 308) == .moved(8))
    }

    @Test("따라가지 않는 터치의 취소 — 무시한다")
    func cancelOfOtherTouchIsIgnored() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(tracker.cancelled(2) == nil)
        #expect(tracker.isTracking)
    }
}

/// 키캡 인식기를 누가 밀어낼 수 있는가(v1.6.0) — 칩과 글자 키를 같은 순간 누르면 칩의 SwiftUI 인식기가 키캡 인식기를 밀어내
/// 글자가 사라졌다(조사 `chip-key-same-moment-research.md`). 창에 붙은 시스템 인식기에만 지금처럼 밀린다.
///
/// UIKit이 언제 `reset`을 부르는지는 macOS에서 잴 수 없다 — 판정 함수와, 그 판정대로 초기화가 오고 안 오는 순서를 추적기로 고정하고,
/// iOS 배선(`canBePrevented(by:)`)은 소스를 읽어 지킨다.
@Suite("키캡 — 다른 인식기에 밀리는가")
struct KeyTouchPreventionTests {

    typealias Tracker = KeyTouchTracker<Int>

    @Test("창이 아닌 뷰(SwiftUI 호스트의 칩·버튼)에 붙은 인식기에는 밀리지 않는다")
    func viewRecognizerCannotPrevent() {
        #expect(!KeyTouchPrevention.canBePrevented(byRecognizerOn: .view))
    }

    @Test("창에 붙은 시스템 인식기와 붙은 곳을 모르는 인식기에는 지금처럼 밀린다")
    func windowAndDetachedCanPrevent() {
        #expect(KeyTouchPrevention.canBePrevented(byRecognizerOn: .window))
        #expect(KeyTouchPrevention.canBePrevented(byRecognizerOn: .detached))
    }

    /// UIKit이 하는 일 — 다른 인식기가 인식하면 밀릴 수 있는 인식기만 실패로 돌려 `reset`한다
    private func otherRecognized(on host: KeyTouchPrevention.Host, _ tracker: inout Tracker) -> Tracker.Event? {
        KeyTouchPrevention.canBePrevented(byRecognizerOn: host) ? tracker.reset() : nil
    }

    @Test("글자 키를 누른 채 칩을 누름 — 칩 인식기가 인식해도 초기화되지 않고, 손 뗌에 글자를 낸다")
    func chipDoesNotDropKey() {
        var tracker = Tracker()
        #expect(tracker.began(1, x: 100) == .began)

        #expect(otherRecognized(on: .view, &tracker) == nil)
        #expect(tracker.isTracking)
        #expect(tracker.ended(1) == .ended)
    }

    @Test("창에 붙은 시스템 인식기가 이기면 — 지금처럼 터치 잃음, 손 뗌에 아무것도 내지 않는다")
    func windowRecognizerDropsKey() {
        var tracker = Tracker()
        _ = tracker.began(1, x: 100)

        #expect(otherRecognized(on: .window, &tracker) == .lost)
        #expect(tracker.ended(1) == nil)
    }

    // MARK: - iOS 배선 (UIKit 쪽은 macOS 시험이 컴파일하지 않으므로 소스를 읽는다)

    private static func surfaceSource() throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/KeyboardUI/KeyTouchSurface.swift").standardizedFileURL
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { line in line.range(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    @Test("★ 키캡 인식기의 canBePrevented(by:)가 이 판정을 쓴다 — 빠지면 칩과 함께 누른 글자가 다시 사라진다")
    func recognizerUsesRule() throws {
        let code = try Self.surfaceSource()
        #expect(code.contains("override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {"
            + " KeyTouchPrevention.canBePrevented(byRecognizerOn: KeyTouchPrevention.Host(preventingGestureRecognizer.view)) }"))
        // 창(하위 클래스 포함)만 창으로 본다
        #expect(code.contains("case nil: self = .detached case is UIWindow: self = .window default: self = .view"))
    }

    @Test("★ 키캡 인식기는 끝까지 인식하지 않는다 — 상태를 실패로만 바꾼다(다른 인식기를 막지 않는다)")
    func recognizerNeverRecognizes() throws {
        let code = try Self.surfaceSource()
        let assignments = code.matches(of: /state = \.(\w+)/).map { String($0.output.1) }
        #expect(assignments == ["failed"])
        #expect(!code.contains("canPrevent("))
    }
}
