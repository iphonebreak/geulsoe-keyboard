import Foundation

/// 키보드 배경의 모양 — **판정은 여기 하나다**(1.6.1). 키보드(KeyboardUI `KeyboardBackdrop.style`)와 설정 앱의 그림
/// (채움글 안내의 모형 키보드, 테마 카드)이 같은 함수를 쓴다. 앱은 KeyboardUI·KeyboardCore를 링크하지 않아 TadakDomain에 둔다.
///
/// 펼친 듀오의 배경(사장님 결정 2026-12-17, 설계 `docs/v1.6.0/design-reviews/duo-unfolded.md`):
/// 펼친 화면만 기본 테마(`system`)에 모드 '시스템'이면 칠하지 않고(iOS 판이 그대로 보인다), 그 밖은 테마 배경색에 모서리 16pt.
/// 다른 화면은 네모 그대로. '키만 테마 색'을 켜면 어느 화면이든 칠하지 않는다(`keys-only-theme-color.md`).
public enum KeyboardBackdropRule {

    public enum Shape: Equatable, Sendable {
        /// 테마 배경색 네모
        case square
        /// 테마 배경색, 모서리만 둥글게
        case rounded
        /// 칠하지 않는다 — iOS 판이 그대로 보인다
        case clear

        /// 배경을 칠하나 — 안 칠하면 배경 위 글자와 키의 색이 달라진다
        public var isPainted: Bool { self != .clear }

        /// 둥근 모서리(pt) — 둥근 모양만 `roundedCornerRadius`, 나머지는 0
        public var cornerRadius: Double { self == .rounded ? KeyboardBackdropRule.roundedCornerRadius : 0 }
    }

    /// 배경을 비워도 iOS 판과 어긋나지 않는 테마 — 글쇠 기본 테마(`Themes.json`의 첫 항목)
    public static let systemThemeID = "system"
    /// 둥근 모서리(pt). 펼친 화면에서 24면 왼쪽 아래 '123' 키 모서리가 배경 밖으로 나간다(그림 실측)
    public static let roundedCornerRadius: Double = 16

    /// - Parameters:
    ///   - isUnfoldedPhone: 펼친 듀오인가 — 키보드는 KeyboardCore `KeypadPlacementRule.isUnfoldedPhone`, 설정 앱은 `isUnfoldedPhone(isPhone:screenShortSide:)`
    ///   - themeID: **실제로 쓰는** 테마의 id(저장된 id가 없는 테마면 저장소가 기본 테마로 물러난 뒤의 값)
    ///   - appearance: 설정 '모드'. 고정(라이트·다크)이면 iOS 판과 밝기가 어긋날 수 있어 기본 테마도 칠한다
    ///   - keysOnly: 설정 '키만 테마 색'. 켜면 화면·테마·모드와 상관없이 칠하지 않는다
    public static func shape(isUnfoldedPhone: Bool, themeID: String, appearance: Appearance, keysOnly: Bool) -> Shape {
        if keysOnly { return .clear }
        guard isUnfoldedPhone else { return .square }
        return themeID == systemThemeID && appearance == .system ? .clear : .rounded
    }

    /// 설정 앱이 그림을 펼친 화면 모양으로 그리나 — 아이폰이고 앱이 떠 있는 **화면**(창 아님)의 짧은 변이
    /// `KeypadPosition.wideScreenMinimumWidth` 이상. 한 손 키보드 목록(`KeypadPosition.offersMiddle(screenShortSide:)`)과 같은 기준 수다.
    /// 화면을 아직 모르면(nil) 아니라고 본다 — 예전 그림 그대로
    public static func isUnfoldedPhone(isPhone: Bool, screenShortSide: Double?) -> Bool {
        guard isPhone, let screenShortSide else { return false }
        return screenShortSide >= KeypadPosition.wideScreenMinimumWidth
    }
}
