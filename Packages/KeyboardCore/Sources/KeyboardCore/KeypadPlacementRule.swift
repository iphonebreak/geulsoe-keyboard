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
    /// 넓은 화면은 왼쪽 → 오른쪽 → 가운데 → 왼쪽, 아이폰 세로는 왼쪽 ↔ 오른쪽(끔·저장된 가운데는 왼쪽).
    /// 실제로 옮기는 `KeypadPositionModel.advance(kind:)`와 같은 식(`cycled(includesMiddle: kind.offersMiddle)`)이다.
    public var toolDestination: KeypadPosition {
        position.cycled(includesMiddle: kind.offersMiddle)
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
    /// 넓은 화면 작은 키패드가 보통 폭(393)일 때의 자판 기준 높이 — 아이폰 216 규칙(VC `phoneBaseHeight`와 같은 수)
    public static let wideScreenReferenceHeight: Double = 216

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
