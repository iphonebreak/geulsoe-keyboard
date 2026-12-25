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
        // 2026-12-22 개정 — 옛 「순환은 끔으로 가지 않는다」 대신: 끔으로 가는 것은 순환의 마지막 칸(넓은 화면 가운데, 아이폰 세로 오른쪽)에서뿐
        if placement.toolDestination == .full {
            #expect(placement.position == (placement.kind.offersMiddle ? .middle : .right))
        }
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

    @Test("★ 도구가 갈 위치 — 넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 끔 → 왼쪽, 아이폰 세로는 왼쪽 → 오른쪽 → 끔 → 왼쪽(저장된 가운데는 왼쪽) (2026-12-22 개정)",
          arguments: KeypadPosition.allCases)
    func toolDestination(stored: KeypadPosition) {
        let wide = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard, screenShortSide: 820, viewWidth: 820)
        let phone = KeypadPlacementRule.placement(stored: stored, widthLevel: .standard, screenShortSide: 402, viewWidth: 402)
        let expectedWide: [KeypadPosition: KeypadPosition] = [.full: .left, .left: .right, .right: .middle, .middle: .full]
        let expectedPhone: [KeypadPosition: KeypadPosition] = [.full: .left, .left: .right, .right: .full, .middle: .left]
        #expect(wide.toolDestination == expectedWide[stored])
        #expect(phone.toolDestination == expectedPhone[stored])
    }

    @Test("★ 도구로 끈 뒤에도 도구가 툴바에 남는다 — 끔이어도 화면 판정(kind)은 그대로라 툴바가 도구를 접지 않는다 (2026-12-22)",
          arguments: [(820.0, 820.0), (402, 402), (673, 673)])
    func offKeepsToolOnToolbar(screen: (Double, Double)) {
        let on = KeypadPlacementRule.placement(stored: .left, widthLevel: .standard, screenShortSide: screen.0, viewWidth: screen.1)
        let off = KeypadPlacementRule.placement(stored: .full, widthLevel: .standard, screenShortSide: screen.0, viewWidth: screen.1)
        #expect(on.kind != .full)
        #expect(off.position == .full)
        #expect(off.kind == on.kind, "끔이 화면 판정을 바꾸지 않는다")
        #expect(off.toolDestination == .left, "다시 누르면 왼쪽")

        // 조립 지점(VC)과 같은 식 — `keypadPositionAvailable: placement.kind != .full`
        var settings = KeyboardSettings()
        settings.disabledTools.removeAll { $0 == .oneHanded }   // 도구는 기본 꺼짐 — 툴바에 둔 사용자
        let tools = settings.visibleTools(isSecureTextEntry: false, keypadPositionAvailable: off.kind != .full)
        #expect(tools.contains(.oneHanded))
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
        #expect(height(393, full: 194) == 194, "펼친 듀오 — 꽉 찬 높이 194에서 멈춘다(보통)")
        #expect(height(560, full: 194) == 194, "펼친 듀오 — 꽉 찬 높이 194에서 멈춘다(넓게)")
        #expect(abs((height(320, full: 194) ?? 0) - 175.877) < 0.01, "펼친 듀오 좁게 — 상한 아래라 예전과 같다")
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

    // MARK: 펼친 듀오 (v1.6.0 — 설정 100%를 애플 키보드와 비슷하게)

    @Test("★ 꽉 찬 자판 기준 높이 — 펼친 듀오 194, 그 밖의 아이폰 216")
    func phoneBaseHeights() {
        #expect(KeypadPlacementRule.phoneBaseHeight(isUnfolded: true) == 194)
        #expect(KeypadPlacementRule.phoneBaseHeight(isUnfolded: false) == 216)
    }

    @Test("★ 펼친 듀오만 참 — 화면 짧은 변만 본다(키보드 폭은 늦게 온다). 접은 듀오·일반 아이폰·아이패드는 거짓",
          arguments: [
            // (아이폰인가, 화면 짧은 변, 펼친 듀오인가)
            (true, 669.0, true),      // 듀오 펼침(실측 951x669)
            (true, 600, true),        // 경계
            (true, 599.9, false),
            (true, 466, false),       // 듀오 접음(실측 466x678)
            (true, 375, false),       // SE
            (true, 402, false),       // 18 Pro
            (true, 440, false),       // Pro Max
            (false, 744, false),      // 아이패드 mini
            (false, 820, false)       // 아이패드 11인치
          ])
    func unfoldedPhoneScreens(isPhone: Bool, shortSide: Double, expected: Bool) {
        // 화면을 믿을 수 있으면 기억은 보지 않는다
        for lastKnown in [false, true] {
            #expect(KeypadPlacementRule.isUnfoldedPhone(
                isPhone: isPhone, screenShortSide: shortSide, hasBegunAppearing: true, lastKnown: lastKnown) == expected)
        }
    }

    @Test("★ 화면을 믿을 수 없을 때(등장 시작 전 · 창 없음)는 마지막에 안 값 — 처음이면 거짓, 아이패드는 언제나 거짓")
    func unfoldedPhoneBeforeAppearing() {
        for (shortSide, hasBegunAppearing) in [(nil, false), (nil, true), (466.0, false), (669.0, false)] as [(Double?, Bool)] {
            func judge(isPhone: Bool, lastKnown: Bool) -> Bool {
                KeypadPlacementRule.isUnfoldedPhone(
                    isPhone: isPhone, screenShortSide: shortSide, hasBegunAppearing: hasBegunAppearing, lastKnown: lastKnown)
            }
            #expect(!judge(isPhone: true, lastKnown: false))
            #expect(judge(isPhone: true, lastKnown: true))
            #expect(!judge(isPhone: false, lastKnown: true))
        }
    }

    /// 등장하는 동안 들어오는 레이아웃 한 번
    struct AppearanceStep: Sendable {
        let screenShortSide: Double?
        let hasBegunAppearing: Bool
    }

    /// 시뮬레이터에서 잰 차례(`docs/v1.6.0/release/verify-duo-height.md` '펼친 채 뜰 때 첫 레이아웃의 폭'). 펼친 채 떠도 화면 크기가
    /// **접은 값(466x678)으로 먼저** 온다. 키보드 폭은 그보다 더 늦게 맞지만(466 → 801) 판정이 보지 않아 차례에 없다
    @Test("★ 등장하는 동안의 판정 — 펼친 채 다시 뜨면 높이가 흔들리지 않고, 접고 편 뒤에는 한 번만 바로잡는다",
          arguments: [
            // 이름, 지난 등장의 판정, 등장 차례, 차례마다 나올 자판 높이
            ("펼친 채 다시 등장", true,
             [.init(screenShortSide: nil, hasBegunAppearing: false),    // viewDidLoad — 창 없음
              .init(screenShortSide: 466, hasBegunAppearing: false),    // 첫 레이아웃 — 접은 화면 값
              .init(screenShortSide: 669, hasBegunAppearing: true),     // viewWillAppear — 화면만 펼친 값, 폭은 466
              .init(screenShortSide: 669, hasBegunAppearing: true)],    // 폭까지 801
             [194, 194, 194, 194]),
            ("프로세스 첫 등장 — 기억이 없어 한 번 바로잡는다", false,
             [.init(screenShortSide: nil, hasBegunAppearing: false), .init(screenShortSide: 466, hasBegunAppearing: false),
              .init(screenShortSide: 669, hasBegunAppearing: true), .init(screenShortSide: 669, hasBegunAppearing: true)],
             [216, 216, 194, 194]),
            ("내린 채 접고 등장", true,
             [.init(screenShortSide: nil, hasBegunAppearing: false), .init(screenShortSide: 466, hasBegunAppearing: false),
              .init(screenShortSide: 466, hasBegunAppearing: true)],
             [194, 194, 216]),
            ("내린 채 펴고 등장", false,
             [.init(screenShortSide: 466, hasBegunAppearing: false), .init(screenShortSide: 669, hasBegunAppearing: true)],
             [216, 194]),
            ("띄운 채 접었다 펴기", true,
             [.init(screenShortSide: 669, hasBegunAppearing: true), .init(screenShortSide: 466, hasBegunAppearing: true),
              .init(screenShortSide: 669, hasBegunAppearing: true)],
             [194, 216, 194]),
            ("일반 아이폰", false,
             [.init(screenShortSide: nil, hasBegunAppearing: false), .init(screenShortSide: 402, hasBegunAppearing: false),
              .init(screenShortSide: 402, hasBegunAppearing: true)],
             [216, 216, 216])
          ] as [(String, Bool, [AppearanceStep], [Double])])
    func appearanceSequence(name: String, remembered: Bool, steps: [AppearanceStep], heights: [Double]) {
        // 조립 지점처럼 나온 값을 바로 기억한다 — 화면을 믿을 수 없는 동안은 기억이 그대로 나오므로 덮어써도 바뀌지 않는다
        var lastKnown = remembered
        let result = steps.map { step in
            lastKnown = KeypadPlacementRule.isUnfoldedPhone(
                isPhone: true, screenShortSide: step.screenShortSide, hasBegunAppearing: step.hasBegunAppearing, lastKnown: lastKnown)
            return KeypadPlacementRule.phoneBaseHeight(isUnfolded: lastKnown)
        }
        #expect(result == heights, "\(name)")
    }

    /// 등장하는 동안의 레이아웃 한 번 — 배치는 키보드 폭까지 본다
    struct PlacementStep: Sendable {
        let screenShortSide: Double?
        let hasBegunAppearing: Bool
        let width: Double
    }

    private static let staleStep = PlacementStep(screenShortSide: 466, hasBegunAppearing: false, width: 466)

    /// 위와 같은 실측 차례에 폭을 더했다. 펼쳐서 뜰 때 아이폰 세로 → 꽉 채움 → 넓은 화면으로 바뀌던 것을 막는다
    /// (추천단어 개수와 한 손 키보드 도구가 갈래를, 높이가 폭을 본다)
    @Test("★ 등장하는 동안의 한 손 키보드 배치 — 펼친 채 다시 뜨면 처음부터 끝까지 그대로다",
          arguments: [
            // 이름, 지난 등장의 (판정, 펼친 화면), 차례, 차례마다의 갈래, 차례마다의 키패드 폭(왼쪽 좁게)
            ("펼친 채 다시 등장", KeypadScreen(shortSide: 669, viewWidth: 801), true,
             [.init(screenShortSide: nil, hasBegunAppearing: false, width: 0), staleStep,
              .init(screenShortSide: 669, hasBegunAppearing: true, width: 466), .init(screenShortSide: 669, hasBegunAppearing: true, width: 801)],
             [.wideScreen, .wideScreen, .wideScreen, .wideScreen], [320, 320, 320, 320]),
            ("프로세스 첫 등장 — 기억이 없어 폭이 오면 바로잡는다", nil, false,
             [staleStep, .init(screenShortSide: 669, hasBegunAppearing: true, width: 466),
              .init(screenShortSide: 669, hasBegunAppearing: true, width: 801)],
             [.phonePortrait, .full, .wideScreen], [280, nil, 320]),
            ("내린 채 접고 등장 — 한 번 바로잡는다", KeypadScreen(shortSide: 669, viewWidth: 801), true,
             [staleStep, .init(screenShortSide: 466, hasBegunAppearing: true, width: 466)],
             [.wideScreen, .phonePortrait], [320, 280]),
            ("띄운 채 접었다 펴기 — 화면이 먼저 온다", nil, true,
             [.init(screenShortSide: 669, hasBegunAppearing: true, width: 801), .init(screenShortSide: 466, hasBegunAppearing: true, width: 801),
              .init(screenShortSide: 466, hasBegunAppearing: true, width: 466), .init(screenShortSide: 669, hasBegunAppearing: true, width: 466),
              .init(screenShortSide: 669, hasBegunAppearing: true, width: 801)],
             [.wideScreen, .full, .phonePortrait, .wideScreen, .wideScreen], [320, nil, 280, 320, 320])
          ] as [(String, KeypadScreen?, Bool, [PlacementStep], [KeypadPlacement.Kind], [Double?])])
    func placementSequence(name: String, remembered: KeypadScreen?, wasUnfolded: Bool, steps: [PlacementStep],
                           kinds: [KeypadPlacement.Kind], widths: [Double?]) {
        var lastKnown = wasUnfolded
        var lastUnfolded = remembered
        let result = steps.map { step in
            let current = KeypadScreen(shortSide: step.screenShortSide, viewWidth: step.width)
            lastKnown = KeypadPlacementRule.isUnfoldedPhone(
                isPhone: true, screenShortSide: step.screenShortSide, hasBegunAppearing: step.hasBegunAppearing, lastKnown: lastKnown)
            let screen = KeypadPlacementRule.placementScreen(current: current, isUnfolded: lastKnown, lastUnfolded: lastUnfolded)
            lastUnfolded = KeypadPlacementRule.rememberedUnfoldedScreen(current: current, isUnfolded: lastKnown, last: lastUnfolded)
            return KeypadPlacementRule.placement(stored: .left, widthLevel: .narrow, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
        }
        #expect(result.map(\.kind) == kinds, "\(name)")
        #expect(result.map(\.keypadWidth) == widths, "\(name)")
    }

    @Test("★ 펼친 듀오가 아니면 기억이 있어도 언제나 지금 화면 그대로 — 기억도 바뀌지 않는다",
          arguments: [(nil, 0.0), (375, 375), (402, 874), (466, 466), (744, 320), (820, 1180), (1024, 375)] as [(Double?, Double)])
    func placementScreenStaysCurrent(shortSide: Double?, width: Double) {
        let current = KeypadScreen(shortSide: shortSide, viewWidth: width)
        let last = KeypadScreen(shortSide: 669, viewWidth: 801)
        #expect(KeypadPlacementRule.placementScreen(current: current, isUnfolded: false, lastUnfolded: last) == current)
        #expect(KeypadPlacementRule.rememberedUnfoldedScreen(current: current, isUnfolded: false, last: last) == last)
        #expect(KeypadPlacementRule.rememberedUnfoldedScreen(current: current, isUnfolded: false, last: nil) == nil)
    }

    @Test("★ 펼친 화면의 기억 — 화면과 폭이 둘 다 펼친 값일 때만 적고, 폭이 넓으면 기억보다 지금 값을 쓴다")
    func rememberedUnfoldedScreen() {
        let last = KeypadScreen(shortSide: 669, viewWidth: 801)
        for (shortSide, width) in [(nil, 801), (466, 801), (669, 466), (669, 599.9), (599.9, 801)] as [(Double?, Double)] {
            let current = KeypadScreen(shortSide: shortSide, viewWidth: width)
            #expect(KeypadPlacementRule.rememberedUnfoldedScreen(current: current, isUnfolded: true, last: last) == last)
        }
        let edge = KeypadScreen(shortSide: 600, viewWidth: 600)
        #expect(KeypadPlacementRule.rememberedUnfoldedScreen(current: edge, isUnfolded: true, last: last) == edge)
        #expect(KeypadPlacementRule.placementScreen(current: edge, isUnfolded: true, lastUnfolded: last) == edge)
        let narrow = KeypadScreen(shortSide: 669, viewWidth: 599.9)
        #expect(KeypadPlacementRule.placementScreen(current: narrow, isUnfolded: true, lastUnfolded: last) == last)
        #expect(KeypadPlacementRule.placementScreen(current: narrow, isUnfolded: true, lastUnfolded: nil) == narrow)
    }

    @Test("★ 펼친 듀오에서 그리는 폭 — 기억한 폭보다 뷰가 좁아도 빈자리 44pt를 남기고 화면 안에 든다. 위치·갈래·높이는 그대로",
          arguments: [(320, [276, 276, 276]), (400, [320, 356, 356]), (466, [320, 393, 422]),
                      (519, [320, 393, 475]), (655, [320, 393, 560]), (801, [320, 393, 560])] as [(Double, [Double])],
          [KeypadPosition.left, .right, .middle])
    func drawnWidthFitsView(row: (viewWidth: Double, widths: [Double]), stored: KeypadPosition) {
        let current = KeypadScreen(shortSide: 669, viewWidth: row.viewWidth)
        let screen = KeypadPlacementRule.placementScreen(
            current: current, isUnfolded: true, lastUnfolded: KeypadScreen(shortSide: 669, viewWidth: 801))
        for (level, expected) in zip([KeypadWidthLevel.narrow, .standard, .wide], row.widths) {
            let placement = KeypadPlacementRule.placement(
                stored: stored, widthLevel: level, screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)
            let drawn = KeypadPlacementRule.drawnPlacement(placement, isUnfolded: true, viewWidth: row.viewWidth)
            #expect(drawn == KeypadPlacement(position: stored, kind: .wideScreen, keypadWidth: expected), "\(level)")
            #expect(expected + KeypadPlacementRule.minimumEmptyWidth <= row.viewWidth)
            // 높이를 내는 배치(자르기 전)는 뷰 폭과 무관하다
            #expect(placement.keypadWidth == KeypadPlacementRule.keypadWidth(kind: .wideScreen, level: level))
        }
    }

    @Test("★ 그리는 폭을 자르지 않는 경우 — 펼친 듀오가 아닌 기기, 레이아웃 전(폭 0), 꽉 찬 자판")
    func drawnWidthUntouched() {
        let wide = KeypadPlacement(position: .left, kind: .wideScreen, keypadWidth: 560)
        let phone = KeypadPlacement(position: .right, kind: .phonePortrait, keypadWidth: 360)
        for viewWidth in [0, 320, 400, 466, 519, 655, 801] as [Double] {
            #expect(KeypadPlacementRule.drawnPlacement(wide, isUnfolded: false, viewWidth: viewWidth) == wide)
            #expect(KeypadPlacementRule.drawnPlacement(phone, isUnfolded: false, viewWidth: viewWidth) == phone)
            let full = KeypadPlacement(position: .full, kind: .wideScreen, keypadWidth: nil)
            #expect(KeypadPlacementRule.drawnPlacement(full, isUnfolded: true, viewWidth: viewWidth) == full)
        }
        #expect(KeypadPlacementRule.drawnPlacement(wide, isUnfolded: true, viewWidth: 0) == wide)
        #expect(KeypadPlacementRule.drawnPlacement(wide, isUnfolded: true, viewWidth: 30).keypadWidth == 0, "음수 폭은 내지 않는다")
    }

    @Test("★ 아이폰 기기인가 — 아이패드에서 아이폰 전용 앱을 쓸 때는 idiom이 아이폰이어도 기기 이름으로 거른다")
    func phoneHardware() {
        #expect(KeypadPlacementRule.isPhoneHardware(isPhoneIdiom: true, deviceModel: "iPhone"))
        #expect(!KeypadPlacementRule.isPhoneHardware(isPhoneIdiom: true, deviceModel: "iPad"))
        #expect(!KeypadPlacementRule.isPhoneHardware(isPhoneIdiom: false, deviceModel: "iPad"))
        #expect(!KeypadPlacementRule.isPhoneHardware(isPhoneIdiom: false, deviceModel: "iPhone"))
    }
}
