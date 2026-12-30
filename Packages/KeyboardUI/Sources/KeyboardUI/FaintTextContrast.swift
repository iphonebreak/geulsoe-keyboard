import Foundation

/// 흐린 글자의 진하기를 **대비로** 고르는 규칙 — 테마 이름으로 가르지 않고 팔레트의 색 값만 본다(1.6.1).
///
/// 채움글 칩의 '+n'은 `keyText`를 0.55로 흐려 칩 바탕 위에 그렸는데, 미드나이트·퓨어 다크·퓨어 라이트·시스템 다크에서
/// 글자 대비 기준 4.5에 못 미쳤다(`docs/v1.6.0/design-reviews/keys-only-theme-color.md` 2절 표, 1.6.1에서 잰 표는
/// `docs/v1.6.1/release/impl-v161-small-fixes.md`). 0.55에서 이미 4.5 이상인 조합은 **0.55 그대로**라 픽셀이 같다.
/// 대비는 WCAG 2 상대 휘도 식, 흐린 글자는 sRGB 값에서 바탕과 섞어 잰다(그리는 방식과 같다).
enum FaintTextContrast {

    /// 글자 대비 기준
    static let minimumRatio = 4.5
    /// 처음 보는 진하기 — 1.6.0까지의 값. 이 값으로 기준을 넘으면 바꾸지 않는다
    static let baseOpacity = 0.55
    /// 진하기를 올리는 한 걸음
    static let step = 0.05
    /// 가장 진한 값 — 제목(불투명)보다 늘 흐리게 남긴다
    static let maximumOpacity = 0.95

    /// `text`를 `background` 위에 흐려 그릴 때 대비가 기준을 넘는 **가장 흐린** 진하기(`baseOpacity`부터 `step`씩).
    /// 끝까지 못 넘으면 `maximumOpacity`. 색을 읽지 못하면(형식 오류) `baseOpacity` 그대로
    static func opacity(text: String, on background: String) -> Double {
        guard let foreground = rgb(hex: text), let backdrop = rgb(hex: background) else { return baseOpacity }
        let steps = Int(((maximumOpacity - baseOpacity) / step).rounded())
        for index in 0...steps {
            let opacity = baseOpacity + Double(index) * step
            if ratio(blend(foreground, over: backdrop, opacity: opacity), backdrop) >= minimumRatio { return opacity }
        }
        return maximumOpacity
    }

    /// 두 색의 대비(1~21)
    static func ratio(_ first: RGB, _ second: RGB) -> Double {
        let (lighter, darker) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
        return (lighter + 0.05) / (darker + 0.05)
    }

    struct RGB: Equatable {
        let red: Double, green: Double, blue: Double
    }

    /// `"#RRGGBB"` / `"#RRGGBBAA"` — 불투명도는 보지 않는다(칩 바탕·글자색은 불투명이다)
    static func rgb(hex: String) -> RGB? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6 || cleaned.count == 8, let value = UInt64(cleaned.prefix(6), radix: 16) else { return nil }
        return RGB(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                   blue: Double(value & 0xFF) / 255)
    }

    static func blend(_ foreground: RGB, over background: RGB, opacity: Double) -> RGB {
        func mix(_ front: Double, _ back: Double) -> Double { front * opacity + back * (1 - opacity) }
        return RGB(red: mix(foreground.red, background.red), green: mix(foreground.green, background.green),
                   blue: mix(foreground.blue, background.blue))
    }

    private static func luminance(_ color: RGB) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }
}
