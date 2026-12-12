import Testing
import TadakDomain
@testable import KeyboardCore

// 자판 위치 — 한쪽 위치를 쓰는 화면 판정 (v1.5.0 W·P). PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 3절 표·10절.
//
// isWideScreen    = 짧은 변 ≥ 600 ∧ 뷰 폭 ≥ 600          → 393
// isPhonePortrait = 짧은 변 < 600 ∧ 뷰 폭 ≤ 짧은 변 + 1  → 320
// 그 밖·창 없음 → 넓게(끔). 폭은 단계(14절 R5)에서 내고 뷰 폭 − 44까지 줄인다 — 하한(280·320)보다 좁아지면 넓게.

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
        let placement = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        #expect(placement.kind == screen.kind)
        #expect(placement.keypadWidth == screen.keypadWidth)
        #expect(placement.position == (screen.kind == .full ? .full : stored))
    }

    @Test("끔을 고르면 어느 화면이든 넓게 — 판정(kind)은 화면 그대로 둔다", arguments: Self.screens)
    func fullChoice(screen: PlacementCase) {
        let placement = KeypadPlacementRule.placement(stored: .full, widthLevel: .standard, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        #expect(placement.position == .full)
        #expect(placement.keypadWidth == nil)
        #expect(placement.kind == screen.kind)
    }

    @Test("★ 가운데 — 넓은 화면은 한쪽과 같은 폭을 가운데에, 아이폰 세로는 끔으로 보이고 넓게, 못 쓰는 화면은 끔 (14절 R2·16절)",
          arguments: Self.screens)
    func middleChoice(screen: PlacementCase) {
        let placement = KeypadPlacementRule.placement(stored: .middle, widthLevel: .standard,
                                                      screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        #expect(placement.kind == screen.kind)
        switch screen.kind {
        case .wideScreen:
            #expect(placement.position == .middle)
            #expect(placement.keypadWidth == screen.keypadWidth)
        case .phonePortrait:
            #expect(placement.position == .full, "아이폰 세로의 가운데는 끔으로 보인다 — VoiceOver 값·아이콘이 이 값을 본다(16절)")
            #expect(placement.keypadWidth == nil, "그림은 끔과 같다(넓게)")
        case .full:
            #expect(placement.position == .full)
            #expect(placement.keypadWidth == nil)
        }
    }

    @Test("불변식 — 키패드 폭이 있다 ⇔ 작은 키패드를 그린다(한쪽, 또는 넓은 화면 가운데)",
          arguments: Self.screens, KeypadPosition.allCases)
    func widthIffCompact(screen: PlacementCase, stored: KeypadPosition) {
        let placement = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        let compact = placement.position == .left || placement.position == .right || placement.position == .middle
        #expect((placement.keypadWidth != nil) == compact)
        #expect(placement.isCompact == compact)
    }

    // MARK: 가운데를 고를 수 있는 화면 (16절, 2026-12-13)

    @Test("★ 가운데를 고를 수 있는 화면은 넓은 화면뿐이다 — 판정 한 곳(`Kind.offersMiddle`)")
    func offersMiddleOnlyOnWideScreen() {
        #expect(KeypadPlacement.Kind.wideScreen.offersMiddle)
        #expect(!KeypadPlacement.Kind.phonePortrait.offersMiddle)
        #expect(!KeypadPlacement.Kind.full.offersMiddle)
    }

    @Test("★ 불변식 — 배치의 위치가 가운데면 그 화면은 가운데를 고를 수 있다(가운데가 넓게 그려지는 화면엔 가운데가 없다)",
          arguments: Self.screens, KeypadPosition.allCases)
    func middleOnlyWhereOffered(screen: PlacementCase, stored: KeypadPosition) {
        let placement = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard,
                                                      screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        if placement.position == .middle { #expect(placement.kind.offersMiddle) }
        #expect(placement.toolDestination != .full, "순환은 끔으로 가지 않는다")
        if !placement.kind.offersMiddle { #expect(placement.toolDestination != .middle) }
    }

    @Test("★ 설정 앱 판정은 키보드 판정의 필요조건 — 키보드가 가운데를 내는 화면이면 설정 앱(화면 짧은 변만)도 가운데를 보인다",
          arguments: Self.screens)
    func settingsMiddleFollowsKeyboard(screen: PlacementCase) {
        let placement = KeypadPlacementRule.placement(stored: .middle, widthLevel: .standard,
                                                      screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        guard placement.kind.offersMiddle else { return }
        #expect(screen.shortSide.map(KeypadPosition.offersMiddle(screenShortSide:)) == true)
    }

    @Test("설정 앱 판정 표 — 일반 폰·접은 듀오는 가운데 없음, 펼친 듀오·아이패드는 있음(Split View·플로팅으로 키보드만 좁아도 화면 기준이라 있음)")
    func settingsMiddleByScreen() {
        let expected: [String: Bool] = [
            "아이폰 SE 세로 375": false, "Pro Max 가로 956 — 짧은 변이 거른다": false, "듀오 접힘 466": false,
            "듀오 펼침 세로(뷰 669)": true, "아이패드 mini 세로 744": true,
            "아이패드 Split View 좁은 창 375 — 뷰 폭이 거른다": true, "아이패드 플로팅 키보드 320 — 뷰 폭이 거른다": true
        ]
        for screen in Self.screens {
            guard let want = expected[screen.name], let shortSide = screen.shortSide else { continue }
            #expect(KeypadPosition.offersMiddle(screenShortSide: shortSide) == want, "\(screen.name)")
        }
        #expect(Set(expected.keys).isSubset(of: Set(Self.screens.map(\.name))), "표 이름이 바뀌면 이 시험도 고친다")
        #expect(KeypadPlacementRule.wideScreenMinimumWidth == KeypadPosition.wideScreenMinimumWidth, "기준 수는 한 곳에서 온다")
    }

    @Test("★ 도구가 갈 위치 — 넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 왼쪽, 아이폰 세로는 왼쪽 ↔ 오른쪽(저장된 가운데·끔은 왼쪽)",
          arguments: KeypadPosition.allCases)
    func toolDestination(stored: KeypadPosition) {
        let wide = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard, screenShortSide: 820, viewWidth: 820)
        let phone = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard, screenShortSide: 402, viewWidth: 402)
        let expectedWide: [KeypadPosition: KeypadPosition] = [.full: .left, .left: .right, .right: .middle, .middle: .left]
        let expectedPhone: [KeypadPosition: KeypadPosition] = [.full: .left, .left: .right, .right: .left, .middle: .left]
        #expect(wide.toolDestination == expectedWide[stored])
        #expect(phone.toolDestination == expectedPhone[stored])
    }

    // MARK: 경계

    @Test("짧은 변 경계 — 599.5는 넓은 화면 아님, 600은 넓은 화면(뷰 폭 1000)")
    func shortSideBoundary() {
        #expect(KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: 599.5, viewWidth: 1000).kind == .full)
        #expect(KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: 600, viewWidth: 1000).kind == .wideScreen)
    }

    @Test("뷰 폭 경계 — 599.5는 넓은 화면 아님, 600은 넓은 화면(짧은 변 744)")
    func viewWidthBoundary() {
        #expect(KeypadPlacementRule.placement(stored: .right, widthLevel: .standard, screenShortSide: 744, viewWidth: 599.5).kind == .full)
        #expect(KeypadPlacementRule.placement(stored: .right, widthLevel: .standard, screenShortSide: 744, viewWidth: 600).kind == .wideScreen)
    }

    @Test("짧은 변 599.5 · 뷰 폭 600 — 식 그대로면 폰 세로다(가상의 화면 — 뷰 폭 ≤ 짧은 변 + 1)")
    func combinedBoundaryFollowsFormula() {
        let placement = KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: 599.5, viewWidth: 600)
        #expect(placement.kind == .phonePortrait)
        #expect(placement.keypadWidth == 320)
    }

    @Test("폰 세로 — 뷰 폭 = 짧은 변 ± 1은 폰 세로, + 1을 넘으면 넓게",
          arguments: [(401.0, KeypadPlacement.Kind.phonePortrait), (402, .phonePortrait), (403, .phonePortrait), (403.5, .full)])
    func phonePortraitTolerance(viewWidth: Double, kind: KeypadPlacement.Kind) {
        #expect(KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: 402, viewWidth: viewWidth).kind == kind)
    }

    // MARK: 방어

    @Test("빈자리가 44pt보다 좁으면 넓게 — 확대 보기 SE(320 세로)")
    func tooNarrowForEmptySide() {
        let placement = KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: 320, viewWidth: 320)
        #expect(placement == KeypadPlacement(position: .full, kind: .full, keypadWidth: nil))
    }

    @Test("★ 빈자리 경계 — 폭은 뷰 폭 − 44까지 줄이고, 줄인 폭이 아이폰 하한 280보다 좁으면 넓게 (14-3절)")
    func emptySideBoundary() {
        // 보통 320 + 44 = 364 — 줄이지 않는다
        let roomy = KeypadPlacementRule.placement(stored: .right, widthLevel: .standard, screenShortSide: 364, viewWidth: 364)
        #expect(roomy.position == .right)
        #expect(roomy.keypadWidth == 320)
        // 0.5 좁으면 예전에는 넓게 — 지금은 폭을 줄여 한쪽에 둔다
        let squeezed = KeypadPlacementRule.placement(stored: .right, widthLevel: .standard, screenShortSide: 363.5, viewWidth: 363.5)
        #expect(squeezed.position == .right)
        #expect(squeezed.keypadWidth == 319.5)
        // 하한: 280 + 44 = 324
        #expect(KeypadPlacementRule.placement(stored: .right, widthLevel: .narrow, screenShortSide: 324, viewWidth: 324).keypadWidth == 280)
        #expect(KeypadPlacementRule.placement(stored: .right, widthLevel: .narrow, screenShortSide: 323.5, viewWidth: 323.5)
                == KeypadPlacement(position: .full, kind: .full, keypadWidth: nil))
    }

    @Test("레이아웃 전 뷰 폭 0 — 넓게(첫 프레임 오독 방어)")
    func zeroWidthBeforeLayout() {
        #expect(KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: 402, viewWidth: 0)
                == KeypadPlacement(position: .full, kind: .full, keypadWidth: nil))
    }

    @Test("상수 — 600 · 393 · 320 · 1 · 44 · 216")
    func constants() {
        #expect(KeypadPlacementRule.wideScreenMinimumWidth == 600)
        #expect(KeypadPlacementRule.wideScreenKeypadWidth == 393)
        #expect(KeypadPlacementRule.phonePortraitKeypadWidth == 320)
        #expect(KeypadPlacementRule.phonePortraitTolerance == 1)
        #expect(KeypadPlacementRule.minimumEmptyWidth == 44)
        #expect(KeypadPlacementRule.wideScreenReferenceHeight == 216)
    }

    // MARK: 폭 단계 (14절 R5)

    @Test("★ 단계별 폭 — 아이폰 280/320/360, 넓은 화면 320/393/560",
          arguments: [(KeypadWidthLevel.narrow, 280.0, 320.0), (.standard, 320, 393), (.wide, 360, 560)])
    func levelWidths(level: KeypadWidthLevel, phone: Double, wide: Double) {
        #expect(KeypadPlacementRule.keypadWidth(kind: .phonePortrait, level: level) == phone)
        #expect(KeypadPlacementRule.keypadWidth(kind: .wideScreen, level: level) == wide)
    }

    @Test("★ 화면별 실제 폭 — 빈자리 44pt를 남기는 만큼 줄인다 (14-3절 [계산])",
          arguments: [
            // (짧은 변, 뷰 폭, 좁게, 보통, 넓게)
            (375.0, 375.0, 280.0, 320.0, 331.0),     // SE — 넓게가 줄어든다
            (402, 402, 280, 320, 358),               // 18 Pro
            (440, 440, 280, 320, 360),               // Pro Max — 줄지 않는다
            (744, 744, 320, 393, 560),               // 아이패드 mini 세로
            (820, 1180, 320, 393, 560),              // 아이패드 11인치 가로
            (744, 600, 320, 393, 556)                // 뷰 폭 600 — 넓게만 줄어든다
          ])
    func actualWidths(shortSide: Double, viewWidth: Double, narrow: Double, standard: Double, wide: Double) {
        func width(_ level: KeypadWidthLevel) -> Double? {
            KeypadPlacementRule.placement(stored: .left, widthLevel: level, screenShortSide: shortSide, viewWidth: viewWidth).keypadWidth
        }
        #expect(width(.narrow) == narrow)
        #expect(width(.standard) == standard)
        #expect(width(.wide) == wide)
    }

    @Test("가운데·한쪽은 같은 폭을 쓴다 — 순환할 때 폭이 튀지 않는다", arguments: KeypadWidthLevel.allCases)
    func middleUsesSameWidth(level: KeypadWidthLevel) {
        let side = KeypadPlacementRule.placement(stored: .left, widthLevel: level, screenShortSide: 820, viewWidth: 820)
        let middle = KeypadPlacementRule.placement(stored: .middle, widthLevel: level, screenShortSide: 820, viewWidth: 820)
        #expect(side.keypadWidth == middle.keypadWidth)
    }

    /// 옛 `KeypadSideButtonLayoutTests`에서 옮겼다(2026-12-12 빈자리 버튼 삭제, PDR 15절) — 버튼은 없앴지만 빈자리 44pt 식은 그대로 둔다
    @Test("한쪽 빈자리는 배치 규칙이 44pt를 늘 남긴다 — 넓은 화면 600~1400pt 전 폭, 모든 폭 단계")
    func sideAreaAlwaysKeepsMinimumEmptyWidth() {
        for level in KeypadWidthLevel.allCases {
            for viewWidth in stride(from: 600.0, through: 1400, by: 1) {
                let placement = KeypadPlacementRule.placement(stored: .left, widthLevel: level,
                                                              screenShortSide: 1024, viewWidth: viewWidth)
                guard let keypadWidth = placement.keypadWidth else { continue }
                #expect(viewWidth - keypadWidth >= KeypadPlacementRule.minimumEmptyWidth, "\(level) \(viewWidth)")
            }
        }
    }

    // MARK: 넓은 화면 높이 (14절 R6)

    @Test("★ 넓은 화면 작은 키패드 높이 = 216 × 폭 / 393, 꽉 채운 높이를 넘지 않는다")
    func wideScreenHeight() {
        func height(_ width: Double, full: Double) -> Double? {
            KeypadPlacementRule.compactBaseHeight(
                for: KeypadPlacement(position: .left, kind: .wideScreen, keypadWidth: width), fullHeight: full)
        }
        #expect(height(393, full: 287) == 216)
        #expect(abs((height(320, full: 287) ?? 0) - 175.877) < 0.01)
        #expect(height(560, full: 287) == 287, "11인치 세로 — 꽉 채운 높이에서 멈춘다")
        #expect(abs((height(560, full: 325) ?? 0) - 307.786) < 0.01, "11인치 가로 — 상한 아래")
        #expect(height(560, full: 216) == 216, "펼친 듀오 — 아이폰 높이 규칙이라 216에서 멈춘다")
        // 가운데도 같다
        #expect(KeypadPlacementRule.compactBaseHeight(
            for: KeypadPlacement(position: .middle, kind: .wideScreen, keypadWidth: 393), fullHeight: 287) == 216)
    }

    @Test("작은 키패드가 아니거나 아이폰 세로면 높이를 정하지 않는다(nil — 지금 규칙 그대로)")
    func compactHeightNotApplicable() {
        #expect(KeypadPlacementRule.compactBaseHeight(
            for: KeypadPlacement(position: .left, kind: .phonePortrait, keypadWidth: 360), fullHeight: 216) == nil)
        #expect(KeypadPlacementRule.compactBaseHeight(
            for: KeypadPlacement(position: .full, kind: .wideScreen, keypadWidth: nil), fullHeight: 287) == nil)
        #expect(KeypadPlacementRule.compactBaseHeight(
            for: KeypadPlacement(position: .full, kind: .full, keypadWidth: nil), fullHeight: 216) == nil)
    }
}
