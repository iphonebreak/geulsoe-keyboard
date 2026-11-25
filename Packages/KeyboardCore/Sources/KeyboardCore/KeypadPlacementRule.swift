import TadakDomain

/// 자판을 어떻게 그릴지 — 판정 결과 (v1.5.0 W·P, PDR `docs/design-reviews/wide-screen-keypad.md` 3절·4-2절).
///
/// ## 필드 셋이 뜻하는 것
///
/// | 필드 | 뜻 | VC가 쓰는 곳 |
/// |---|---|---|
/// | `kind` | **이 화면이 한쪽 위치를 쓸 수 있는가**(화면 판정 그대로 — 고른 값과 무관) | 높이 규칙 갈래(넓은 화면 + 한쪽 = 아이폰 216) |
/// | `position` | 유효 위치 — 쓸 수 없는 화면이거나 가운데를 골랐으면 `.center` | 키패드를 어느 쪽에 붙일지 |
/// | `keypadWidth` | 한쪽 키패드 폭(393 · 320). **유효 위치가 한쪽일 때만** 있다 | 키패드 상자 폭 · 빈자리 폭 |
///
/// `kind`를 고른 값과 섞지 않는 이유: 가운데를 골라도 「이 화면은 한쪽을 쓸 수 있다」는 사실은 그대로다 — 회전·Split View로
/// 판정이 바뀌는 것과 사용자가 가운데로 옮긴 것을 VC가 구분할 수 있고, 판정만 따로 시험할 수 있다. 「지금 한쪽에 그리나」는
/// `keypadWidth != nil`(⇔ `position != .center`) 하나로 본다 — 높이와 SwiftUI 상태가 **같은 이 값**을 봐야 종횡비가 어긋나지 않는다.
/// 빈자리가 모자라 넓게 그리는 화면은 `kind`도 `.full`이다(쓸 수 없는 화면).
public struct KeypadPlacement: Equatable, Sendable {

    public enum Kind: Equatable, Sendable {
        /// 한쪽 위치를 쓰지 않는 화면 — 아이폰 가로·플로팅·Slide Over·창 없음·빈자리 모자람
        case full
        /// 넓은 화면(아이패드·펼친 듀오) — 한쪽이면 393pt, 자판 영역 높이는 아이폰 216 규칙
        case wideScreen
        /// 아이폰 세로(접은 듀오 포함) — 한쪽이면 320pt, 높이 그대로
        case phonePortrait
    }

    public let position: KeypadPosition
    public let kind: Kind
    /// 한쪽 키패드 폭(pt). 넓게(가운데) 그리면 nil
    public let keypadWidth: Double?

    public init(position: KeypadPosition, kind: Kind, keypadWidth: Double?) {
        self.position = position
        self.kind = kind
        self.keypadWidth = keypadWidth
    }
}

/// 한쪽 위치를 쓰는 화면 판정 — **한 함수**(PDR 3절). idiom은 보지 않는다 — 듀오(아이폰 idiom)를 넣고 아이폰 가로를 빼는 것을 이 식이 한다.
///
/// ```
/// isWideScreen    = 화면 짧은 변 ≥ 600 ∧ 키보드 뷰 폭 ≥ 600        → 393
/// isPhonePortrait = 화면 짧은 변 < 600 ∧ 키보드 뷰 폭 ≤ 짧은 변 + 1 → 320
/// 그 밖 → 넓게(가운데)
/// ```
/// - 화면 짧은 변은 방향과 무관하다(`windowScene.screen.bounds`의 min). 창이 붙기 전(nil)이면 판정하지 않고 넓게.
/// - 뷰 폭 ≥ 600이 플로팅·Slide Over·좁은 창을 거른다. 뷰 폭 ≤ 짧은 변 + 1이 아이폰 가로를 거른다.
/// - 방어: 뷰 폭이 키패드 + 빈자리 최소 폭(44 — 빈자리 버튼 터치 영역)보다 좁으면 넓게(확대 보기 SE 320 등).
public enum KeypadPlacementRule {

    /// 넓은 화면 기준 — 화면 짧은 변·키보드 뷰 폭 모두 이 값 이상(안드로이드 `smallestScreenWidthDp ≥ 600`과 같은 뜻)
    public static let wideScreenMinimumWidth: Double = 600
    /// 넓은 화면 한쪽 키패드 폭 — 아이폰 16 폭(KeyboardUI `KeyboardMetrics.phoneReferenceWidth`와 같은 수)
    public static let wideScreenKeypadWidth: Double = 393
    /// 아이폰 세로 한쪽 키패드 폭 — 애플 한 손 키보드 실측과 같다(PDR 13-2)
    public static let phonePortraitKeypadWidth: Double = 320
    /// 폰 세로 판정 여유 — 뷰 폭이 짧은 변보다 이만큼 넓어도 세로로 본다(반올림 오차)
    public static let phonePortraitTolerance: Double = 1
    /// 빈자리 최소 폭 — 빈자리 버튼 터치 영역 44pt가 들어가야 한쪽에 붙인다
    public static let minimumEmptyWidth: Double = 44

    private static let full = KeypadPlacement(position: .center, kind: .full, keypadWidth: nil)

    public static func placement(stored: KeypadPosition, screenShortSide: Double?, viewWidth: Double) -> KeypadPlacement {
        guard let side = sideKeypad(screenShortSide: screenShortSide, viewWidth: viewWidth) else { return full }
        guard stored != .center else { return KeypadPlacement(position: .center, kind: side.kind, keypadWidth: nil) }
        return KeypadPlacement(position: stored, kind: side.kind, keypadWidth: side.width)
    }

    /// 이 화면이 한쪽 위치를 쓸 수 있으면 그 갈래와 키패드 폭. 못 쓰면 nil
    private static func sideKeypad(screenShortSide: Double?, viewWidth: Double) -> (kind: KeypadPlacement.Kind, width: Double)? {
        guard let shortSide = screenShortSide else { return nil }
        let candidate: (kind: KeypadPlacement.Kind, width: Double)
        if shortSide >= wideScreenMinimumWidth, viewWidth >= wideScreenMinimumWidth {
            candidate = (.wideScreen, wideScreenKeypadWidth)
        } else if shortSide < wideScreenMinimumWidth, viewWidth <= shortSide + phonePortraitTolerance {
            candidate = (.phonePortrait, phonePortraitKeypadWidth)
        } else {
            return nil
        }
        guard viewWidth >= candidate.width + minimumEmptyWidth else { return nil }
        return candidate
    }
}
