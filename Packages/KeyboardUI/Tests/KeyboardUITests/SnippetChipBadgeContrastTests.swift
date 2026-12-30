#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 채움글 칩 '+n'의 대비 — 칩 바탕 위에서 4.5 이상(1.6.1). 규칙은 `FaintTextContrast` 한 곳, 색은 `ResolvedTheme.chipBadgeText`.
///
/// 테마가 늘면 `ShippedThemes`가 먼저 떨어지고, 목록을 늘리면 이 시험이 새 테마의 네 조합(팔레트 둘 × 배경 칠함·안 칠함)을 본다.
/// **한계**: macOS SwiftUI 렌더다 — 실기 화면은 실기 몫이다.
@MainActor
@Suite("채움글 칩 '+n' 대비")
struct SnippetChipBadgeContrastTests {

    private struct Combo: CustomStringConvertible {
        let themeID: String
        let dark: Bool
        let painted: Bool
        var description: String { "\(themeID) \(dark ? "다크" : "라이트") \(painted ? "칠함" : "안 칠함")" }
    }

    private func combos() throws -> [(Combo, ThemeSpec, ResolvedTheme, ThemeSpec.Palette)] {
        try ShippedThemes.all().flatMap { spec in
            [false, true].flatMap { dark in
                [true, false].map { painted in
                    let theme = ResolvedTheme(spec: spec, appearance: dark ? .dark : .light,
                                              systemColorScheme: dark ? .dark : .light, paintsBackground: painted)
                    let base = dark ? spec.dark : spec.light
                    return (Combo(themeID: spec.id, dark: dark, painted: painted), spec, theme, painted ? base : base.onSystemPanel)
                }
            }
        }
    }

    @Test("★ 실은 테마 모두 — 실제 칩에 그린 '+n'이 그 칩의 바탕 위에서 대비 4.5 이상이다")
    func renderedBadgeMeetsContrast() throws {
        for (combo, _, theme, palette) in try combos() {
            let measured = try renderedChip(theme: theme)
            // 잰 바탕이 규칙이 계산한 바탕과 같아야 한다 — 칩 바탕 색이 바뀌면 여기서 떨어진다
            let expected = try #require(FaintTextContrast.rgb(hex: palette.characterKey))
            #expect(Self.close(measured.background, expected), "\(combo): 칩 바탕 \(measured.background) ≠ \(palette.characterKey)")
            #expect(measured.ratio >= FaintTextContrast.minimumRatio, "\(combo): \(measured.ratio)")
        }
    }

    @Test("★ 0.55로 이미 4.5를 넘던 조합은 색이 그대로다 — 픽셀이 같다")
    func alreadyReadableUnchanged() throws {
        var unchanged = 0
        for (combo, _, theme, palette) in try combos() {
            let foreground = try #require(FaintTextContrast.rgb(hex: palette.keyText))
            let background = try #require(FaintTextContrast.rgb(hex: palette.characterKey))
            let before = FaintTextContrast.ratio(FaintTextContrast.blend(foreground, over: background, opacity: 0.55), background)
            guard before >= FaintTextContrast.minimumRatio else { continue }
            #expect(theme.chipBadgeText == theme.keyText.opacity(0.55), "\(combo)")
            unchanged += 1
        }
        #expect(unchanged > 0)   // 시스템 라이트 — 이 시험이 빈 검사가 되지 않게
    }

    @Test("'+n'은 제목보다 늘 흐리다 — 불투명이 되지 않는다")
    func staysFainterThanTitle() throws {
        for (combo, _, _, palette) in try combos() {
            let opacity = FaintTextContrast.opacity(text: palette.keyText, on: palette.characterKey)
            #expect(opacity >= FaintTextContrast.baseOpacity && opacity < 1, "\(combo)")
        }
    }

    @Test("테마 이름이 아니라 색으로 고른다 — 지어낸 팔레트도 같은 규칙", arguments: [
        ("#FFFFFF", "#777777", 0.95),   // 제목도 4.48 — 끝까지 못 넘으면 가장 진한 값
        ("#000000", "#FFFFFF", 0.55),
        ("#FFFFFF", "#000000", 0.55),
        ("#E8E9F5", "#3D4180", 0.70),
    ])
    func syntheticPalettes(text: String, background: String, expected: Double) {
        #expect(abs(FaintTextContrast.opacity(text: text, on: background) - expected) < 0.001)
    }

    @Test("색을 못 읽으면 예전 값 그대로")
    func malformedHexKeepsBase() {
        #expect(FaintTextContrast.opacity(text: "zz", on: "#FFFFFF") == FaintTextContrast.baseOpacity)
    }

    // MARK: 그리기

    private typealias Pixels = (data: [UInt8], width: Int, height: Int)

    /// 실제 칩(`SnippetChipFace`)을 그려 칩 바탕 픽셀과 '+n' 자리 픽셀의 대비를 잰다.
    ///
    /// '+n' 자리는 같은 칩을 '+n' 없이 한 번 더 그려 찾는다 — 없는 그림의 글자가 끝나는 열보다 오른쪽이고
    /// 오른쪽 안쪽 여백(12pt)보다 왼쪽인 열이 '+n'이다. 본문은 비워 미리보기 글자가 끼지 않게 한다.
    /// 그 자리에서 바탕과 가장 멀리 떨어진 픽셀을 쓴다(글자 안쪽은 덮임이 온전하다).
    private func renderedChip(theme: ResolvedTheme) throws -> (background: FaintTextContrast.RGB, ratio: Double) {
        let scale = 3
        let withBadge = try pixels(of: chip(alternativeCount: 2, theme: theme), scale: scale)
        let withoutBadge = try pixels(of: chip(alternativeCount: 0, theme: theme), scale: scale)
        let padding = 12 * scale
        #expect(withBadge.height == withoutBadge.height && withBadge.width > withoutBadge.width)

        // 바탕 — 가운데 열의 위쪽 안쪽 여백(7pt) 한가운데. 글자가 닿지 않고 캡슐 안이다
        let backgroundPoint = (x: withBadge.width / 2, y: 7 * scale / 2)
        #expect(alpha(withBadge, backgroundPoint.x, backgroundPoint.y) == 255, "칩 바탕이 불투명하지 않다")
        let background = color(withBadge, backgroundPoint.x, backgroundPoint.y)

        // 제목 끝 — '+n' 없는 그림에서 바탕과 다른 픽셀이 있는 가장 오른쪽 열
        let titleEnd = try #require((padding..<(withoutBadge.width - padding)).last { x in
            (0..<withoutBadge.height).contains { y in
                alpha(withoutBadge, x, y) == 255 && FaintTextContrast.ratio(color(withoutBadge, x, y), background) > 1.05
            }
        })
        let badgeColumns = (titleEnd + 1)..<(withBadge.width - padding)
        #expect(!badgeColumns.isEmpty)
        let ratio = badgeColumns.flatMap { x in
            (0..<withBadge.height).filter { alpha(withBadge, x, $0) == 255 }
                .map { FaintTextContrast.ratio(color(withBadge, x, $0), background) }
        }.max() ?? 1
        #expect(ratio > 1.05, "'+n' 자리에 글자가 없다")
        return (background, ratio)
    }

    private func chip(alternativeCount: Int, theme: ResolvedTheme) -> SnippetChipFace {
        SnippetChipFace(suggestion: SnippetSuggestion(trigger: "새해인사", title: "새해인사", body: "",
                                                      alternativeCount: alternativeCount),
                        theme: theme)
    }

    private func pixels(of view: some View, scale: Int) throws -> Pixels {
        let renderer = ImageRenderer(content: view)
        renderer.scale = CGFloat(scale)
        let image = try #require(renderer.cgImage)
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (data, image.width, image.height)
    }

    private func alpha(_ image: Pixels, _ x: Int, _ y: Int) -> UInt8 {
        image.data[(y * image.width + x) * 4 + 3]
    }

    private func color(_ image: Pixels, _ x: Int, _ y: Int) -> FaintTextContrast.RGB {
        let index = (y * image.width + x) * 4
        return FaintTextContrast.RGB(red: Double(image.data[index]) / 255, green: Double(image.data[index + 1]) / 255,
                                     blue: Double(image.data[index + 2]) / 255)
    }

    /// 8비트 렌더 오차(2/255)까지 같은 색
    private static func close(_ a: FaintTextContrast.RGB, _ b: FaintTextContrast.RGB) -> Bool {
        let tolerance = 2.5 / 255
        return abs(a.red - b.red) <= tolerance && abs(a.green - b.green) <= tolerance && abs(a.blue - b.blue) <= tolerance
    }
}
#endif
