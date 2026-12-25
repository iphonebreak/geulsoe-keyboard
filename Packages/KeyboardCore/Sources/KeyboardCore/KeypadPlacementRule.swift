import TadakDomain

/// 자판을 어떻게 그릴지 — 판정 결과 (v1.5.0 W·P, PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 3절·4-2절·14절).
///
/// ## 필드 셋이 뜻하는 것
///
/// | 필드 | 뜻 | VC가 쓰는 곳 |
/// |---|---|---|
/// | `kind` | **이 화면이 한쪽 위치를 쓸 수 있는가**(화면 판정 그대로 — 고른 값과 무관) | 높이 규칙 갈래 · 툴바 「한 손 키보드」 도구 보이기 |
/// | `position` | 보이는 위치 — 쓸 수 없는 화면이면 `.full`. 가운데를 고를 수 없는 화면(아이폰 세로)의 저장된 가운데도 `.full`(16절) | 키패드를 어느 쪽에 붙일지 · 툴바 아이콘·VoiceOver 값 |
/// | `keypadWidth` | 작은 키패드 폭. **작은 키패드를 그릴 때만** 있다(한쪽, 또는 넓은 화면 가운데) | 키패드 상자 폭 · 빈자리 폭 |
///
/// `kind`를 고른 값과 섞지 않는 이유: 끔을 골라도 「이 화면은 한쪽을 쓸 수 있다」는 사실은 그대로다 — 회전·Split View로
/// 판정이 바뀌는 것과 사용자가 끈 것을 VC가 구분할 수 있고, 판정만 따로 시험할 수 있다. 「지금 작은 키패드를 그리나」는
/// `keypadWidth != nil`(= `isCompact`) 하나로 본다 — 높이와 SwiftUI 상태가 **같은 이 값**을 봐야 종횡비가 어긋나지 않는다.
/// 빈자리가 모자라 넓게 그리는 화면은 `kind`도 `.full`이다(쓸 수 없는 화면).
public struct KeypadPlacement: Equatable, Sendable {

    public enum Kind: Equatable, Sendable {
        /// 한쪽 위치를 쓰지 않는 화면 — 아이폰 가로·플로팅·Slide Over·창 없음·빈자리 모자람
        case full
        /// 넓은 화면(아이패드·펼친 듀오) — 작은 키패드 320/393/560pt, 높이는 폭에 비례(14절 R6)
        case wideScreen
        /// 아이폰 세로(접은 듀오 포함) — 작은 키패드 280/320/360pt, 높이 그대로. 가운데는 없다(16절 — 예전엔 넓게, 14절 R2)
        case phonePortrait

        /// ★ **가운데를 고를 수 있는 화면인가 — 판정 한 곳**(PDR 16절, 사장님 결정 2026-12-13).
        ///
        /// 가운데를 작은 키패드로 그리는 화면(넓은 화면)만 참이다. 아이폰 세로의 가운데는 끔과 같은 꽉 찬 자판이라
        /// 고를 까닭이 없다 — 배치(`KeypadPlacementRule.placement`의 보이는 위치)·툴바 순환(`KeypadPlacement.toolDestination`,
        /// `KeypadPositionModel.advance`)이 모두 이 값 하나를 본다. `.full`(도구가 보이지 않는 화면)은 거짓.
        /// 설정 앱은 키보드 뷰 폭을 몰라 화면 짧은 변만 보는 짝 판정 TadakDomain `KeypadPosition.offersMiddle(screenShortSide:)`를 쓴다
        /// — 이 값이 참인 화면이면 그 판정도 참이다(시험 `KeypadPlacementRuleTests` 「설정 앱 판정은 키보드 판정의 필요조건」).
        public var offersMiddle: Bool { self == .wideScreen }
    }

    public let position: KeypadPosition
    public let kind: Kind
    /// 작은 키패드 폭(pt). 넓게 그리면 nil
    public let keypadWidth: Double?

    public init(position: KeypadPosition, kind: Kind, keypadWidth: Double?) {
        self.position = position
        self.kind = kind
        self.keypadWidth = keypadWidth
    }

    /// 작은 키패드를 그리는가(한쪽, 또는 넓은 화면 가운데) — `keypadWidth != nil`과 같다
    public var isCompact: Bool { keypadWidth != nil }

    /// 툴바 「한 손 키보드」 도구를 누르면 갈 위치 — 아이콘·VoiceOver 힌트가 그린다(16절).
    /// 넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 끔 → 왼쪽, 아이폰 세로는 왼쪽 → 오른쪽 → 끔 → 왼쪽(저장된 가운데는 왼쪽 — 2026-12-22 개정).
    /// 끔이어도 `kind`는 화면 판정 그대로라 도구는 툴바에 남고, 다시 누르면 왼쪽이다.
    /// 실제로 옮기는 `KeypadPositionModel.advance(kind:)`와 같은 식(`cycled(includesMiddle: kind.offersMiddle)`)이다.
    public var toolDestination: KeypadPosition {
        position.cycled(includesMiddle: kind.offersMiddle)
    }
}

/// 자판 배치를 정하는 화면 — 화면 짧은 변(창이 붙기 전이면 nil)과 키보드 뷰 폭
public struct KeypadScreen: Equatable, Sendable {
    public let shortSide: Double?
    public let viewWidth: Double

    public init(shortSide: Double?, viewWidth: Double) {
        self.shortSide = shortSide
        self.viewWidth = viewWidth
    }
}

/// 한쪽 위치를 쓰는 화면 판정 — **한 함수**(PDR 3절·14-3절). idiom은 보지 않는다 — 듀오(아이폰 idiom)를 넣고 아이폰 가로를 빼는 것을 이 식이 한다.
///
/// ```
/// isWideScreen    = 화면 짧은 변 ≥ 600 ∧ 키보드 뷰 폭 ≥ 600        → 320 / 393 / 560 (좁게·보통·넓게)
/// isPhonePortrait = 화면 짧은 변 < 600 ∧ 키보드 뷰 폭 ≤ 짧은 변 + 1 → 280 / 320 / 360
/// 그 밖 → 넓게
/// 폭 = min(단계 폭, 뷰 폭 − 44). 하한(좁게 폭)보다 좁아지면 이 화면은 한쪽을 못 쓴다(넓게)
/// ```
/// - 화면 짧은 변은 방향과 무관하다(`windowScene.screen.bounds`의 min). 창이 붙기 전(nil)이면 판정하지 않고 넓게.
/// - 뷰 폭 ≥ 600이 플로팅·Slide Over·좁은 창을 거른다. 뷰 폭 ≤ 짧은 변 + 1이 아이폰 가로를 거른다.
/// - 빈자리 44pt를 늘 남긴다 — 가운데도 같은 식이라 툴바로 순환할 때 폭이 튀지 않는다. 처음엔 빈자리 버튼 터치 영역이었고,
///   버튼을 없앤 뒤(2026-12-12, PDR 15절)에도 키패드 폭이 바뀌지 않게 식을 그대로 둔다.
public enum KeypadPlacementRule {

    /// 넓은 화면 기준 — 화면 짧은 변·키보드 뷰 폭 모두 이 값 이상(안드로이드 `smallestScreenWidthDp ≥ 600`과 같은 뜻).
    /// 수는 TadakDomain `KeypadPosition.wideScreenMinimumWidth` 하나에서 온다 — 설정 앱의 가운데 판정
    /// (`KeypadPosition.offersMiddle(screenShortSide:)`, 화면 짧은 변만)과 같은 기준이다(PDR 16-4절)
    public static let wideScreenMinimumWidth: Double = KeypadPosition.wideScreenMinimumWidth
    /// 넓은 화면 작은 키패드 **보통** 폭 — 아이폰 16 폭(KeyboardUI `KeyboardMetrics.phoneReferenceWidth`와 같은 수)
    public static let wideScreenKeypadWidth: Double = 393
    /// 아이폰 세로 작은 키패드 **보통** 폭 — 애플 한 손 키보드 실측과 같다(PDR 13-2)
    public static let phonePortraitKeypadWidth: Double = 320
    /// 폰 세로 판정 여유 — 뷰 폭이 짧은 변보다 이만큼 넓어도 세로로 본다(반올림 오차)
    public static let phonePortraitTolerance: Double = 1
    /// 빈자리 최소 폭 — 44pt가 늘 남도록 키패드 폭을 줄인다(옛 빈자리 버튼 터치 영역. 버튼은 없앴지만 폭을 바꾸지 않으려고 둔다 — PDR 15절)
    public static let minimumEmptyWidth: Double = 44
    /// 아이폰 자판 기준 높이(배율 100%, 숫자 줄·툴바 뺀 값)
    public static let phoneBaseHeight: Double = 216
    /// 펼친 듀오의 꽉 찬 자판 기준 높이(v1.6.0, 사장님 결정 2026-12-17 「100% 하면 애플 키보드와 비슷하게」) — 애플 한국어 키보드의
    /// 키 영역과 같다. 안쪽 화면은 높이가 669pt뿐이라 216이면 키보드가 화면의 43%를 차지했다
    public static let unfoldedPhoneBaseHeight: Double = 194
    /// 넓은 화면 작은 키패드가 보통 폭(393)일 때의 자판 기준 높이 — 아이폰 216 규칙
    public static let wideScreenReferenceHeight: Double = phoneBaseHeight

    private static let full = KeypadPlacement(position: .full, kind: .full, keypadWidth: nil)

    public static func placement(stored: KeypadPosition, widthLevel: KeypadWidthLevel,
                                 screenShortSide: Double?, viewWidth: Double) -> KeypadPlacement {
        guard let side = sideKeypad(widthLevel: widthLevel, screenShortSide: screenShortSide, viewWidth: viewWidth) else {
            return full
        }
        // 가운데를 고를 수 없는 화면(아이폰 세로)의 저장된 가운데 = 끔(넓게) — 보이는 값도 끔이다(16절, 저장값은 그대로)
        let shown = stored.shown(includesMiddle: side.kind.offersMiddle)
        switch shown {
        case .full:
            return KeypadPlacement(position: .full, kind: side.kind, keypadWidth: nil)
        case .left, .right, .middle:
            return KeypadPlacement(position: shown, kind: side.kind, keypadWidth: side.width)
        }
    }

    /// 단계 폭(줄이기 전) — 화면 갈래별 좁게·보통·넓게(14절 R5). `.full` 갈래는 작은 키패드가 없어 보통 폭을 돌려준다(쓰이지 않음)
    public static func keypadWidth(kind: KeypadPlacement.Kind, level: KeypadWidthLevel) -> Double {
        switch (kind, level) {
        case (.phonePortrait, .narrow): 280
        case (.phonePortrait, .standard), (.full, _): phonePortraitKeypadWidth
        case (.phonePortrait, .wide): 360
        case (.wideScreen, .narrow): 320
        case (.wideScreen, .standard): wideScreenKeypadWidth
        case (.wideScreen, .wide): 560
        }
    }

    /// 펼친 듀오인가 — 아이패드가 아닌데 화면 짧은 변이 600pt 이상이면 참(접은 듀오·일반 아이폰은 그 아래다).
    /// 자판 높이(`phoneBaseHeight(isUnfolded:)`)·SwiftUI 호스트의 안전 여백 무시·배경 모양이 이 값 하나를 본다.
    ///
    /// **키보드 폭은 보지 않는다.** 펼친 채 떠도 시스템은 접은 화면의 값을 먼저 준다(시뮬레이터 실측 2026-12-18 — 화면 466x678·폭 466 →
    /// 화면 951x669·폭 466 → 폭 801). 그대로 믿으면 뜰 때마다 높이가 244 → 266 → 244로 흔들린다. 화면 크기는 `viewWillAppear`부터 맞으므로
    /// 그 전에는 마지막에 안 값을 쓰고, 그보다도 늦게 맞는 폭은 아예 뺀다. 폭이 필요한 한 손 키보드 배치는 `placementScreen`이 메운다.
    ///
    /// 화면을 믿을 수 없으면 `lastKnown`이 그대로 나온다 — 조립 지점이 결과를 바로 기억해도 기억이 틀어지지 않는다.
    /// - Parameters:
    ///   - isPhone: 아이폰 기기인가(`isPhoneHardware`)
    ///   - screenShortSide: 화면 짧은 변. 창이 붙기 전이면 nil
    ///   - hasBegunAppearing: 이번 등장에서 `viewWillAppear`가 왔는가
    ///   - lastKnown: 마지막에 화면을 믿을 수 있었을 때의 판정
    public static func isUnfoldedPhone(isPhone: Bool, screenShortSide: Double?, hasBegunAppearing: Bool, lastKnown: Bool) -> Bool {
        guard isPhone else { return false }
        guard hasBegunAppearing, let screenShortSide else { return lastKnown }
        return screenShortSide >= wideScreenMinimumWidth
    }

    /// 배치(`placement`)를 정할 때 볼 화면 — 펼친 듀오인데 폭이 아직 좁으면 **마지막으로 본 펼친 화면**, 그 밖에는 언제나 지금 값 그대로.
    ///
    /// 펼친 채 떠도 화면과 폭이 접은 값으로 먼저 와서(위 `isUnfoldedPhone`의 실측 차례) 한 손 키보드 배치와 추천단어 개수가
    /// 아이폰 세로 → 꽉 채움 → 넓은 화면으로 바뀌었다 돌아왔다. 기억이 없으면(프로세스 첫 등장) 지금 값을 쓴다 — 폭이 오면 한 번 바로잡힌다.
    public static func placementScreen(current: KeypadScreen, isUnfolded: Bool, lastUnfolded: KeypadScreen?) -> KeypadScreen {
        guard isUnfolded, current.viewWidth < wideScreenMinimumWidth, let lastUnfolded else { return current }
        return lastUnfolded
    }

    /// 화면에 **그릴** 배치 — 펼친 듀오면 키패드 폭만 지금 뷰에 맞춰 자른다(빈자리 44pt를 남긴다). 위치와 갈래는 그대로다.
    ///
    /// 위 `placementScreen`이 기억한 폭으로 배치를 정하는 동안 실제 뷰가 더 좁으면 '넓게'(560pt)의 양 끝 키가 화면 밖으로 나간다.
    /// 등장할 때 잠깐일 수도 있고, 펼친 세로 화면처럼 폭을 아직 못 잰 곳에서는 계속될 수도 있다.
    /// 높이(`compactBaseHeight`)는 자르기 전 배치로 낸다 — 폭이 늦게 와도 높이와 추천단어 개수가 흔들리지 않는다.
    /// - Parameter viewWidth: 지금 키보드 뷰 폭. 레이아웃 전이라 0이면 자르지 않는다
    public static func drawnPlacement(_ placement: KeypadPlacement, isUnfolded: Bool, viewWidth: Double) -> KeypadPlacement {
        guard isUnfolded, viewWidth > 0, let width = placement.keypadWidth else { return placement }
        return KeypadPlacement(position: placement.position, kind: placement.kind,
                               keypadWidth: min(width, max(viewWidth - minimumEmptyWidth, 0)))
    }

    /// 다음 등장에 쓸 '마지막으로 본 펼친 화면' — 펼쳤고 화면과 폭이 **둘 다** 펼친 값일 때만 새로 적는다. 나머지는 `last` 그대로
    public static func rememberedUnfoldedScreen(current: KeypadScreen, isUnfolded: Bool, last: KeypadScreen?) -> KeypadScreen? {
        guard isUnfolded, let shortSide = current.shortSide,
              shortSide >= wideScreenMinimumWidth, current.viewWidth >= wideScreenMinimumWidth else { return last }
        return current
    }

    /// 아이폰 **기기**인가 — 값은 조립 지점이 읽어 넘긴다.
    ///
    /// 아이패드에서 아이폰 전용 앱을 쓰면 idiom이 아이폰으로 나올 수 있어 기기 이름(`UIDevice.model`)으로 한 번 더 거른다. 애플 문서는
    /// 이름이 'iPhone'이나 'iPad'라고만 하고 그 경우의 값은 적지 않았다 — 실기 확인 전이다. 틀려도 아이폰을 잘못 거르지는 않는다.
    public static func isPhoneHardware(isPhoneIdiom: Bool, deviceModel: String) -> Bool {
        isPhoneIdiom && !deviceModel.hasPrefix("iPad")
    }

    /// 아이폰의 꽉 찬 자판 기준 높이 — 펼친 듀오만 194, 나머지는 216
    public static func phoneBaseHeight(isUnfolded: Bool) -> Double {
        isUnfolded ? unfoldedPhoneBaseHeight : phoneBaseHeight
    }

    /// 작은 키패드일 때 자판 기준 높이(14절 R6) — **넓은 화면만** 216 × 폭 / 393, 꽉 채운 높이(`fullHeight`)를 넘지 않는다.
    /// 작은 키패드가 아니거나 아이폰 세로면 nil(부르는 쪽의 지금 규칙 그대로 — 아이폰 세로 높이는 폭과 무관하다).
    public static func compactBaseHeight(for placement: KeypadPlacement, fullHeight: Double) -> Double? {
        guard placement.kind == .wideScreen, let width = placement.keypadWidth else { return nil }
        return min(wideScreenReferenceHeight * width / wideScreenKeypadWidth, fullHeight)
    }

    /// 이 화면이 한쪽 위치를 쓸 수 있으면 그 갈래와 (줄인) 키패드 폭. 못 쓰면 nil
    private static func sideKeypad(widthLevel: KeypadWidthLevel, screenShortSide: Double?,
                                   viewWidth: Double) -> (kind: KeypadPlacement.Kind, width: Double)? {
        guard let shortSide = screenShortSide else { return nil }
        let kind: KeypadPlacement.Kind
        if shortSide >= wideScreenMinimumWidth, viewWidth >= wideScreenMinimumWidth {
            kind = .wideScreen
        } else if shortSide < wideScreenMinimumWidth, viewWidth <= shortSide + phonePortraitTolerance {
            kind = .phonePortrait
        } else {
            return nil
        }
        let width = min(keypadWidth(kind: kind, level: widthLevel), viewWidth - minimumEmptyWidth)
        guard width >= keypadWidth(kind: kind, level: .narrow) else { return nil }
        return (kind, width)
    }
}
