import Testing
import TadakDomain
@testable import KeyboardCore

// 자판 위치 — 한쪽 위치를 쓰는 화면 판정 (v1.5.0 W·P). PDR `docs/design-reviews/wide-screen-keypad.md` 3절 표·10절.
//
// isWideScreen    = 짧은 변 ≥ 600 ∧ 뷰 폭 ≥ 600          → 393
// isPhonePortrait = 짧은 변 < 600 ∧ 뷰 폭 ≤ 짧은 변 + 1  → 320
// 그 밖·창 없음 → 넓게(가운데). 빈자리가 44pt보다 좁으면 넓게.

/// 3절 표의 한 행
struct PlacementCase: Sendable, CustomTestStringConvertible {
    let name: String
    let shortSide: Double?
    let viewWidth: Double
    let kind: KeypadPlacement.Kind
    let keypadWidth: Double?

    var testDescription: String { name }
}

@Suite("자판 위치 — 한쪽 위치 화면 판정 (3절)")
struct KeypadPlacementRuleTests {

    static let screens: [PlacementCase] = [
        PlacementCase(name: "아이폰 SE 세로 375", shortSide: 375, viewWidth: 375, kind: .phonePortrait, keypadWidth: 320),
        PlacementCase(name: "아이폰 SE 가로", shortSide: 375, viewWidth: 667, kind: .full, keypadWidth: nil),
        PlacementCase(name: "아이폰 18 Pro 세로 402", shortSide: 402, viewWidth: 402, kind: .phonePortrait, keypadWidth: 320),
        PlacementCase(name: "Pro Max 세로 440", shortSide: 440, viewWidth: 440, kind: .phonePortrait, keypadWidth: 320),
        PlacementCase(name: "Pro Max 가로 956 — 짧은 변이 거른다", shortSide: 440, viewWidth: 956, kind: .full, keypadWidth: nil),
        PlacementCase(name: "듀오 접힘 466", shortSide: 466, viewWidth: 466, kind: .phonePortrait, keypadWidth: 320),
        PlacementCase(name: "듀오 펼침 가로(뷰 800)", shortSide: 669, viewWidth: 800, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "듀오 펼침 세로(뷰 669)", shortSide: 669, viewWidth: 669, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 mini 세로 744", shortSide: 744, viewWidth: 744, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 mini 가로 1133", shortSide: 744, viewWidth: 1133, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 11인치 세로 820", shortSide: 820, viewWidth: 820, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 11인치 가로 1180", shortSide: 820, viewWidth: 1180, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 13인치 세로 1032", shortSide: 1032, viewWidth: 1032, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 13인치 가로 1376", shortSide: 1032, viewWidth: 1376, kind: .wideScreen, keypadWidth: 393),
        PlacementCase(name: "아이패드 Split View 좁은 창 375 — 뷰 폭이 거른다", shortSide: 820, viewWidth: 375, kind: .full, keypadWidth: nil),
        PlacementCase(name: "짧은 변 600 · 뷰 폭 599 — 어느 쪽도 아니라 넓게", shortSide: 600, viewWidth: 599, kind: .full, keypadWidth: nil),
        PlacementCase(name: "아이패드 플로팅 키보드 320 — 뷰 폭이 거른다", shortSide: 820, viewWidth: 320, kind: .full, keypadWidth: nil),
        PlacementCase(name: "창 없음(짧은 변 모름)", shortSide: nil, viewWidth: 402, kind: .full, keypadWidth: nil)
    ]

    @Test("★ 3절 표 — 한쪽을 고르면 표의 폭으로 그 쪽에", arguments: Self.screens, [KeypadPosition.left, .right])
    func sideChoice(screen: PlacementCase, stored: KeypadPosition) {
        let placement = KeypadPlacementRule.placement(stored: stored, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        #expect(placement.kind == screen.kind)
        #expect(placement.keypadWidth == screen.keypadWidth)
        #expect(placement.position == (screen.kind == .full ? .center : stored))
    }

    @Test("가운데를 고르면 어느 화면이든 넓게 — 판정(kind)은 화면 그대로 둔다", arguments: Self.screens)
    func centerChoice(screen: PlacementCase) {
        let placement = KeypadPlacementRule.placement(stored: .center, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        #expect(placement.position == .center)
        #expect(placement.keypadWidth == nil)
        #expect(placement.kind == screen.kind)
    }

    @Test("불변식 — 키패드 폭이 있다 ⇔ 유효 위치가 한쪽이다", arguments: Self.screens, KeypadPosition.allCases)
    func widthIffSide(screen: PlacementCase, stored: KeypadPosition) {
        let placement = KeypadPlacementRule.placement(stored: stored, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        #expect((placement.keypadWidth != nil) == (placement.position != .center))
    }

    // MARK: 경계

    @Test("짧은 변 경계 — 599.5는 넓은 화면 아님, 600은 넓은 화면(뷰 폭 1000)")
    func shortSideBoundary() {
        #expect(KeypadPlacementRule.placement(stored: .left, screenShortSide: 599.5, viewWidth: 1000).kind == .full)
        #expect(KeypadPlacementRule.placement(stored: .left, screenShortSide: 600, viewWidth: 1000).kind == .wideScreen)
    }

    @Test("뷰 폭 경계 — 599.5는 넓은 화면 아님, 600은 넓은 화면(짧은 변 744)")
    func viewWidthBoundary() {
        #expect(KeypadPlacementRule.placement(stored: .right, screenShortSide: 744, viewWidth: 599.5).kind == .full)
        #expect(KeypadPlacementRule.placement(stored: .right, screenShortSide: 744, viewWidth: 600).kind == .wideScreen)
    }

    @Test("짧은 변 599.5 · 뷰 폭 600 — 식 그대로면 폰 세로다(가상의 화면 — 뷰 폭 ≤ 짧은 변 + 1)")
    func combinedBoundaryFollowsFormula() {
        let placement = KeypadPlacementRule.placement(stored: .left, screenShortSide: 599.5, viewWidth: 600)
        #expect(placement.kind == .phonePortrait)
        #expect(placement.keypadWidth == 320)
    }

    @Test("폰 세로 — 뷰 폭 = 짧은 변 ± 1은 폰 세로, + 1을 넘으면 넓게",
          arguments: [(401.0, KeypadPlacement.Kind.phonePortrait), (402, .phonePortrait), (403, .phonePortrait), (403.5, .full)])
    func phonePortraitTolerance(viewWidth: Double, kind: KeypadPlacement.Kind) {
        #expect(KeypadPlacementRule.placement(stored: .left, screenShortSide: 402, viewWidth: viewWidth).kind == kind)
    }

    // MARK: 방어

    @Test("빈자리가 44pt보다 좁으면 넓게 — 확대 보기 SE(320 세로)")
    func tooNarrowForEmptySide() {
        let placement = KeypadPlacementRule.placement(stored: .left, screenShortSide: 320, viewWidth: 320)
        #expect(placement == KeypadPlacement(position: .center, kind: .full, keypadWidth: nil))
    }

    @Test("빈자리 경계 — 키패드 + 44는 한쪽, 그보다 0.5 좁으면 넓게")
    func emptySideBoundary() {
        let minimum = KeypadPlacementRule.phonePortraitKeypadWidth + KeypadPlacementRule.minimumEmptyWidth
        #expect(KeypadPlacementRule.placement(stored: .right, screenShortSide: minimum, viewWidth: minimum).position == .right)
        #expect(KeypadPlacementRule.placement(stored: .right, screenShortSide: minimum - 0.5, viewWidth: minimum - 0.5).position == .center)
    }

    @Test("레이아웃 전 뷰 폭 0 — 넓게(첫 프레임 오독 방어)")
    func zeroWidthBeforeLayout() {
        #expect(KeypadPlacementRule.placement(stored: .left, screenShortSide: 402, viewWidth: 0)
                == KeypadPlacement(position: .center, kind: .full, keypadWidth: nil))
    }

    @Test("상수 — 600 · 393 · 320 · 1 · 44")
    func constants() {
        #expect(KeypadPlacementRule.wideScreenMinimumWidth == 600)
        #expect(KeypadPlacementRule.wideScreenKeypadWidth == 393)
        #expect(KeypadPlacementRule.phonePortraitKeypadWidth == 320)
        #expect(KeypadPlacementRule.phonePortraitTolerance == 1)
        #expect(KeypadPlacementRule.minimumEmptyWidth == 44)
    }
}
