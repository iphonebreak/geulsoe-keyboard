import SwiftUI
import TadakDomain

/// `ThemeSpec`(도메인, hex 문자열) → SwiftUI `Color` 해석. hex 파싱은 프레젠테이션의 몫.
///
/// 팔레트 선택 규칙: `Appearance`가 강제(light/dark)면 그것을, `system`이면
/// 호스트 앱의 colorScheme을 따른다. 모든 테마가 light/dark 쌍을 갖고 있어
/// "항상 어두운 테마"도 데이터로 표현된다 (pure-dark는 두 팔레트 모두 다크 계열).
public struct ResolvedTheme: Equatable {

    /// 누르는 동안 키 표면에 곱하는 진하기
    public static let keyPressedOpacity = 0.6

    public let keyboardBackground: Color
    /// 칩·판의 줄·확대 미리보기의 바탕 — 늘 불투명하다. 키는 `characterKeySurface`
    public let characterKey: Color
    /// 배지와 판의 단추의 바탕 — 늘 불투명하다. 키는 `functionKeySurface`
    public let functionKey: Color
    /// **키캡 표면에만** 쓰는 색. 배경을 칠하지 않고 iOS 판이 어두울 때는 반투명일 수 있다 — 판이 뒤 화면을 따라 밝아지면 키도 함께
    /// 밝아져 묻히지 않는다(`Palette.keySurfaces`). 그 밖에는 위의 둘과 같다
    public let characterKeySurface: Color
    public let functionKeySurface: Color
    /// 누르는 동안 기능 키 표면에 곱하는 진하기. 어두운 iOS 판 위의 **검은** 키만 더 옅게 한다 — 60%면 판과 섞여도 거의 검정이라 눌린 줄 모른다
    public let functionKeyPressedOpacity: Double
    public let keyText: Color
    /// 채움글 칩의 '+n' — `keyText`를 흐리되 칩 바탕(`characterKey`) 위에서 대비 4.5를 넘는 가장 흐린 값(`FaintTextContrast`).
    /// 0.55로 넘는 팔레트는 0.55 그대로다
    public let chipBadgeText: Color
    public let accent: Color
    /// 바탕 없이 **키보드 배경 위에 바로** 놓이는 글자·아이콘·줄의 색(툴바, 추천단어, 판의 머리글과 안내). 키와 자기 바탕이 있는 칩·줄·단추는 `keyText`.
    /// 배경을 칠할 때는 `keyText`와 같다. 안 칠하면 뒤가 iOS 판이라 테마도 설정 '모드'도 아니고 **판의 밝기**(화면 밝기)만 본다
    public let backdropText: Color
    /// 배경을 칠하나(`KeyboardBackdrop.isPainted`)
    public let paintsBackground: Bool
    /// 배경 위 흐린 글자의 진하기를 고르는 값 — `backdropText(_:)`
    private let backdropTextLevel: BackdropTextLevel
    public let keyCornerRadius: CGFloat
    public let isDark: Bool

    /// - Parameter paintsBackground: 거짓이면 키가 iOS 판 위에 바로 놓인다 — 키 색은 판 위에서 쓰는 값(`Palette.onSystemPanel`)이 된다
    public init(spec: ThemeSpec, appearance: Appearance, systemColorScheme: ColorScheme, paintsBackground: Bool = true) {
        let usesDarkPalette: Bool
        switch appearance {
        case .light: usesDarkPalette = false
        case .dark: usesDarkPalette = true
        case .system: usesDarkPalette = (systemColorScheme == .dark)
        }
        let themePalette = usesDarkPalette ? spec.dark : spec.light
        let palette = paintsBackground ? themePalette : themePalette.onSystemPanel

        self.keyboardBackground = Color(hex: palette.keyboardBackground)
        self.characterKey = Color(hex: palette.characterKey)
        self.functionKey = Color(hex: palette.functionKey)
        // 판이 어두운지는 화면 밝기로 정한다 — 설정 '모드'나 어느 팔레트인지로 정하면 다크로 고정하고 밝은 앱에서 쓸 때 흰 글자가 안 읽힌다
        let isDarkScreen = systemColorScheme == .dark
        let surfaces = themePalette.keySurfaces(onDarkPanel: isDarkScreen)
        self.characterKeySurface = paintsBackground ? characterKey : Color(hex: surfaces.character)
        self.functionKeySurface = paintsBackground ? functionKey : Color(hex: surfaces.function)
        let isBlackOnDarkPanel = !paintsBackground && isDarkScreen && functionKeySurface == Color(hex: "#000000")
        self.functionKeyPressedOpacity = isBlackOnDarkPanel ? 0.35 : Self.keyPressedOpacity
        self.keyText = Color(hex: palette.keyText)
        self.chipBadgeText = keyText.opacity(FaintTextContrast.opacity(text: palette.keyText, on: palette.characterKey))
        self.accent = Color(hex: palette.accent)
        self.backdropText = paintsBackground ? keyText : (isDarkScreen ? .white : .black)
        self.paintsBackground = paintsBackground
        self.backdropTextLevel = paintsBackground ? .painted : (isDarkScreen ? .darkPanel : .lightPanel)
        self.keyCornerRadius = CGFloat(spec.keyCornerRadius)
        self.isDark = usesDarkPalette
    }
}

/// 배경 위에 바로 놓인 **흐린 글자** 가운데 배경에 따라 진하기가 달라지는 것. 늘 같은 것(툴바 아이콘 0.85, 점선 0.7, 줄 0.15·0.2)은 그 자리에 적는다
public enum BackdropTextRole: CaseIterable, Sendable {
    /// 판 가운데의 안내 문구와 빈 목록 문구
    case notice
    /// 이모지 칩의 '+22'
    case moreCount
    /// 후보 판, 이모지 고르는 판의 머리글
    case panelHeader
    /// 후보 내리기(X)
    case close
    case unselectedCategory
}

private enum BackdropTextLevel {
    case painted, lightPanel, darkPanel
}

extension ResolvedTheme {

    /// 흐린 글자의 색. 어두운 판은 뒤 화면에 따라 `#6F6F6F`까지 밝아져(SE2, iOS 17) 흐린 흰 글자가 먼저 사라진다 — 그때만 진하게 한다
    public func backdropText(_ role: BackdropTextRole) -> Color {
        let opacity: (painted: Double, lightPanel: Double, darkPanel: Double) = switch role {
        case .notice: (0.6, 0.6, 0.8)
        case .moreCount: (0.55, 0.6, 0.8)
        case .panelHeader: (0.7, 0.7, 0.8)
        case .close: (0.6, 0.6, 0.65)
        case .unselectedCategory: (0.45, 0.45, 0.65)
        }
        return switch backdropTextLevel {
        case .painted: backdropText.opacity(opacity.painted)
        case .lightPanel: backdropText.opacity(opacity.lightPanel)
        case .darkPanel: backdropText.opacity(opacity.darkPanel)
        }
    }
}

extension Color {
    /// `"#RRGGBB"` / `"#RRGGBBAA"` 파싱. 형식이 깨졌으면 자홍색 — 테마 JSON 오류를
    /// 조용히 검정으로 숨기지 않고 눈에 띄게 만든다.
    init(hex: String) {
        var value: UInt64 = 0
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard Scanner(string: cleaned).scanHexInt64(&value),
              cleaned.count == 6 || cleaned.count == 8 else {
            self = .init(red: 1, green: 0, blue: 1)
            return
        }
        if cleaned.count == 6 { value = (value << 8) | 0xFF }
        self = .init(
            red: Double((value >> 24) & 0xFF) / 255,
            green: Double((value >> 16) & 0xFF) / 255,
            blue: Double((value >> 8) & 0xFF) / 255,
            opacity: Double(value & 0xFF) / 255
        )
    }
}

/// 키캡 표면 — 테마 색 단색 + 1pt 아래 그림자. **OS 버전별 표면 분기는 이 타입 밖으로 내보내지 않는다.**
///
/// iOS 26 Liquid Glass는 쓰지 않는다 (2026-09-07 최종 — 실기 iOS 26.1에서 유리가 납작한 회색으로만 렌더되고
/// 상시 유리·인트로·옵트인 테마 세 가지 시도 모두 문제가 있어 테마와 함께 삭제. 근거: PDR clean-architecture-and-themes).
public struct KeyCapSurface: ViewModifier {

    let background: Color
    let cornerRadius: CGFloat

    public init(background: Color, cornerRadius: CGFloat) {
        self.background = background
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        content
            .background(background, in: .rect(cornerRadius: cornerRadius))
            .shadow(color: .black.opacity(0.28), radius: 0, x: 0, y: 1)
    }
}

/// iOS 26부터 ScrollView 가장자리에 자동으로 붙는 흐림 효과(scroll edge effect)를 끈다 — 하위 모든 ScrollView에 걸린다.
///
/// 패널(이모지·클립보드·후보·성경 찾기)의 ScrollView는 툴바 **아래에** 놓일 뿐 막대가 내용을 덮지 않는데도,
/// 실기(15 Pro, iOS 27.2.1)에서 맨 위로 올린 상태에서도 첫 줄 윗부분이 그림자처럼 흐렸다(사장님 지적 2026-11-24).
/// 덮는 막대가 없으니 「밑에 내용이 더 있다」는 표시가 필요 없다. OS 버전 분기는 이 테마 계층에만 둔다(CLAUDE.md).
struct ScrollEdgeEffectSuppression: ViewModifier {

    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .all)
        } else {
            content
        }
    }
}
