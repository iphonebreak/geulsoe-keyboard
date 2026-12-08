import CoreGraphics
import Testing
@testable import KeyboardUI

/// 툴바 두 페이지 넘김 판정(v1.5.0, PDR `toolbar-pages.md`) — 손을 뗄 때 어느 페이지에 멈출지, 밀 때 얼마나 따라올지.
@Suite("툴바 페이지 넘김 판정")
struct ToolPageSwipeTests {

    private let width: CGFloat = 375

    @Test("행 폭의 4분의 1 넘게 왼쪽으로 밀고 떼면 다음 페이지")
    func farEnoughForward() {
        #expect(ToolPageSwipe.targetPage(current: 0, pageCount: 2, translation: -width * 0.3,
                                         predicted: -width * 0.3, width: width) == 1)
    }

    @Test("조금만 밀고 떼면 제자리")
    func notFarEnough() {
        #expect(ToolPageSwipe.targetPage(current: 0, pageCount: 2, translation: -width * 0.1,
                                         predicted: -width * 0.2, width: width) == 0)
    }

    @Test("짧게 밀어도 빠르게 튕기면(예상 끝이 행 폭 절반 넘게) 넘어간다")
    func flingForward() {
        #expect(ToolPageSwipe.targetPage(current: 0, pageCount: 2, translation: -width * 0.1,
                                         predicted: -width * 0.8, width: width) == 1)
    }

    @Test("오른쪽으로 밀면 앞 페이지")
    func backward() {
        #expect(ToolPageSwipe.targetPage(current: 1, pageCount: 2, translation: width * 0.4,
                                         predicted: width * 0.4, width: width) == 0)
    }

    @Test("첫 페이지에서 오른쪽, 끝 페이지에서 왼쪽으로 밀면 그대로")
    func clampedAtEdges() {
        #expect(ToolPageSwipe.targetPage(current: 0, pageCount: 2, translation: width,
                                         predicted: width, width: width) == 0)
        #expect(ToolPageSwipe.targetPage(current: 1, pageCount: 2, translation: -width,
                                         predicted: -width, width: width) == 1)
    }

    @Test("멀리 밀었다가 반대로 튕기면 그대로 — 두 방향이 겹치면 움직이지 않는다")
    func conflictingDirectionsStay() {
        #expect(ToolPageSwipe.targetPage(current: 0, pageCount: 2, translation: -width * 0.3,
                                         predicted: width * 0.6, width: width) == 0)
    }

    @Test("페이지가 줄어 지금 번호가 범위 밖이면 범위 안으로 본다")
    func currentOutOfRange() {
        #expect(ToolPageSwipe.targetPage(current: 3, pageCount: 2, translation: 0, predicted: 0, width: width) == 1)
        #expect(ToolPageSwipe.targetPage(current: -1, pageCount: 2, translation: 0, predicted: 0, width: width) == 0)
        #expect(ToolPageSwipe.clamped(5, pageCount: 2) == 1)
        #expect(ToolPageSwipe.clamped(-2, pageCount: 2) == 0)
        #expect(ToolPageSwipe.clamped(1, pageCount: 0) == 0)
    }

    @Test("페이지가 하나 이하이거나 폭을 모르면 넘기지 않는다")
    func degenerate() {
        #expect(ToolPageSwipe.targetPage(current: 1, pageCount: 1, translation: -width,
                                         predicted: -width, width: width) == 0)
        #expect(ToolPageSwipe.targetPage(current: 0, pageCount: 2, translation: -width,
                                         predicted: -width, width: 0) == 0)
    }

    @Test("넘어갈 페이지 쪽으로는 손가락만큼 따라오고, 바깥쪽으로는 덜 따라온다")
    func edgeResistance() {
        #expect(ToolPageSwipe.visibleOffset(translation: -100, current: 0, pageCount: 2) == -100)
        #expect(ToolPageSwipe.visibleOffset(translation: 100, current: 1, pageCount: 2) == 100)
        let pastStart = ToolPageSwipe.visibleOffset(translation: 100, current: 0, pageCount: 2)
        let pastEnd = ToolPageSwipe.visibleOffset(translation: -100, current: 1, pageCount: 2)
        #expect(pastStart > 0 && pastStart < 100)
        #expect(pastEnd < 0 && pastEnd > -100)
    }

    @Test("가장자리 그림자는 다른 페이지가 있는 쪽에만 — 1페이지는 오른쪽, 2페이지는 왼쪽, 한 페이지면 없다")
    func edgeShadowSides() {
        #expect(ToolPageSwipe.showsShadow(.trailing, page: 0, pageCount: 2))
        #expect(!ToolPageSwipe.showsShadow(.leading, page: 0, pageCount: 2))
        #expect(ToolPageSwipe.showsShadow(.leading, page: 1, pageCount: 2))
        #expect(!ToolPageSwipe.showsShadow(.trailing, page: 1, pageCount: 2))
        // 범위 밖 번호는 마지막 페이지로 본다(그리는 쪽과 같은 규칙)
        #expect(ToolPageSwipe.showsShadow(.leading, page: 5, pageCount: 2))
        #expect(!ToolPageSwipe.showsShadow(.trailing, page: 5, pageCount: 2))
        #expect(!ToolPageSwipe.showsShadow(.leading, page: 0, pageCount: 1))
        #expect(!ToolPageSwipe.showsShadow(.trailing, page: 0, pageCount: 1))
    }

    @Test("VoiceOver 페이지 문구")
    func spokenPosition() {
        #expect(ToolPageSwipe.spokenPosition(page: 0, pageCount: 2) == "2페이지 중 1페이지")
        #expect(ToolPageSwipe.spokenPosition(page: 1, pageCount: 2) == "2페이지 중 2페이지")
    }
}
