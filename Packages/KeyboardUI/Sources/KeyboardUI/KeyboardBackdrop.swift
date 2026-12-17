import SwiftUI
import TadakDomain

/// 키보드 배경을 **어떤 모양으로** 칠하나 — v1.6.0, PDR `docs/v1.6.0/design-reviews/duo-unfolded.md`.
///
/// 펼친 듀오는 시스템이 키보드 자리 좌우 75pt를 비우고 그 자리에 자기 판을 그린다. 판의 색은 우리가 못 바꿔서
/// 테마 배경을 네모로 칠하면 판 위에 네모를 잘못 얹은 것처럼 보인다(사장님 결정 2026-12-17 — 비교 그림으로 고름).
///
/// 칠하는 곳은 두 겹이다 — SwiftUI 루트의 내용 뒤 배경(`KeyboardRootView`)과 UIKit 입력 뷰(조립 지점). **둘 다 이 값 하나를 본다**:
/// 하나만 바꾸면 네모가 그대로 남는다.
public enum KeyboardBackdrop: Equatable, Sendable {
    /// 테마 배경색 네모
    case square
    /// 테마 배경색, 모서리만 둥글게
    case rounded
    /// 칠하지 않는다 — 시스템 판이 그대로 보인다(입력 뷰에는 눈에 안 보이는 색을 깐다, `inputViewColor`)
    case clear

    /// 배경을 비워도 시스템 판과 어긋나지 않는 테마 — 글쇠 기본 테마(`Themes.json`의 첫 항목)
    private static let systemThemeID = "system"
    /// 둥근 모서리(pt). 펼친 화면에서 24면 왼쪽 아래 '123' 키 모서리가 배경 밖으로 나간다(그림 실측)
    private static let roundedRadius: CGFloat = 16

    /// - Parameters:
    ///   - isUnfoldedPhone: 펼친 듀오인가 — 높이·안전 여백이 보는 `KeypadPlacementRule.isUnfoldedPhone` 그 값
    ///   - themeID: **실제로 쓰는** 테마의 id(저장된 id가 없는 테마면 저장소가 기본 테마로 물러난 뒤의 값)
    ///   - appearance: 설정 '모드'. 고정(라이트·다크)이면 시스템 판과 밝기가 어긋날 수 있어 기본 테마도 칠한다
    ///   - keysOnly: 설정 '키만 테마 색'. 켜면 화면·테마·모드와 상관없이 칠하지 않는다(PDR `keys-only-theme-color.md`)
    public static func style(isUnfoldedPhone: Bool, themeID: String, appearance: Appearance, keysOnly: Bool) -> KeyboardBackdrop {
        if keysOnly { return .clear }
        guard isUnfoldedPhone else { return .square }
        return themeID == systemThemeID && appearance == .system ? .clear : .rounded
    }

    /// 배경을 칠하나 — 안 칠하면 배경 위 글자와 키의 색이 달라진다(`ResolvedTheme.backdropText`)
    public var isPainted: Bool { self != .clear }

    public var cornerRadius: CGFloat { self == .rounded ? Self.roundedRadius : 0 }

    /// 툴바 페이지 그림자(`ToolPagesRow`)의 **바깥쪽** 위·아래 모서리 반지름.
    /// - 둥근 배경: 툴바 위 모서리가 곧 배경의 위 모서리라 위만 깎는다 — 안 그러면 비운 모서리에 그림자가 네모로 남는다
    /// - 칠하지 않음: 기댈 배경이 없어 각진 그림자가 판 위에 뜬 네모 조각처럼 보인다 — 위아래를 다 깎는다(2026-12-18 비교 그림으로 정함)
    var pageShadowRadii: (top: CGFloat, bottom: CGFloat) {
        switch self {
        case .square: (0, 0)
        case .rounded: (Self.roundedRadius, 0)
        case .clear: (Self.roundedRadius, Self.roundedRadius)
        }
    }

    /// 칠하지 않을 때 입력 뷰에 까는 색 — 눈에는 안 보인다(0.5%).
    ///
    /// **완전히 투명하면 누름이 사라진다.** 키보드 익스텐션에서는 투명한 자리의 터치가 우리 프로세스에 오기 전에 걸러지는 것을 확인했다
    /// (듀오 시뮬레이터 iOS 27.1, 2026-12-18 — 툴바 아이콘 옆, 이모지 사이 틈).
    /// 잰 경계: 0.00095까지는 안 눌리고 **0.001부터** 눌린다. 0.001은 딱 경계라 다섯 배 여유를 뒀다. 더 올리면 보이기 시작한다 —
    /// 어두운 화면에서 0.005는 256단계 중 많아야 1단계, 0.02는 5단계 밝아진다.
    private static let touchCatchingColor = Color(white: 1, opacity: 0.005)

    /// UIKit 입력 뷰에 깔 색 — **어느 기기든** 칠하지 않는 배경이면 위의 안 보이는 색이다
    public func inputViewColor(theme: Color) -> Color { self == .clear ? Self.touchCatchingColor : theme }

    /// 시스템이 입력 뷰를 우리 높이보다 **작게** 잡은 동안에도 `inputViewColor`를 까나(아이패드 Slide Over로 알려진 길).
    /// 테마 색은 예전처럼 깔지 않는다. 안 보이는 색은 깔아야 빈자리 누름이 안 사라진다 — 이때는 SwiftUI 쪽 배경도 투명하다.
    /// 크게 잡힌 구간과 우리 높이를 아직 모를 때(0)는 여기 해당하지 않는다.
    public func fillsUndersizedInputView(height: CGFloat, preferredHeight: CGFloat) -> Bool {
        self == .clear && height < preferredHeight
    }

    /// 입력 뷰가 자기 네모를 빈틈없이 덮는가 — 아니면 불투명이라고 알리지 않는다(알리면 뒤의 시스템 판을 안 그려도 되는 것으로 안다)
    public var isOpaque: Bool { self == .square }
}

/// 내용(툴바 + 자판·판) 뒤의 배경 — 모양이 바뀌어도 **내용 쪽 뷰 구조는 그대로**다(갈라지는 것은 배경 안쪽뿐).
///
/// 자르지 않고 도형을 뒤에 깐다 — `clipShape`·마스크는 키를 누를 때마다 따로 그리는 비용이 들고 확대 미리보기를 자른다.
struct KeyboardBackdropPaint: ViewModifier {
    let backdrop: KeyboardBackdrop
    let color: Color

    func body(content: Content) -> some View {
        content
            // 네모는 예전 줄 그대로다 — 색을 바로 주는 이 수식어는 안전 여백까지 번지는데, 도형으로 바꾸면 번지지 않아 그림이 달라진다
            .background(backdrop == .square ? color : .clear)
            // 천지인·키패드처럼 화면보다 좁은 자판은 내용도 좁다. 네모일 때 나머지는 입력 뷰가 칠하지만, 둥근 배경은 여기서도 뷰 폭 전체로
            // 그린다 — 안 그러면 자판을 바꿀 때마다 둥근 모서리의 자리가 달라진다
            .frame(maxWidth: backdrop == .rounded ? .infinity : nil)
            .background {
                if backdrop == .rounded {
                    RoundedRectangle(cornerRadius: backdrop.cornerRadius, style: .circular).fill(color)
                }
            }
    }
}
