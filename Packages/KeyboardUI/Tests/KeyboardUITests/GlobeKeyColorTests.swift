#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 숫자 패드 지구본의 색 — v1.6.0, PDR `docs/v1.6.0/design-reviews/keys-only-theme-color.md` 6절.
///
/// 지구본은 다른 키처럼 테마의 기능 키 위에 놓인다. 시스템 글자색으로 그리면 어두운 테마를 밝은 화면에 쓸 때 검게 묻힌다.
/// 그림 자체는 조립 지점의 UIKit 단추라 여기서는 **색이 넘어가는지**를 본다(단추가 그 색을 쓰는지는 `KeyboardControllerWiringTests`).
@MainActor
@Suite("숫자 패드 지구본 색")
struct GlobeKeyColorTests {

    private static let size = CGSize(width: 393, height: 246)

    private func rgb(_ color: Color) -> [Int] {
        let color = NSColor(color)
        return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    /// 지구본 키 한가운데 — 숫자 패드 마지막 줄의 배열과 키 폭에서 낸다
    private func globeCenter(_ state: KeyboardViewState) throws -> CGPoint {
        let row = try #require(state.layout.rows.last)
        let index = try #require(row.firstIndex { $0.id == "globe" })
        let widths = KeyboardMetrics.keyWidths(row: row, in: state.layout, totalWidth: Self.size.width - 6)
        let x = 3 + widths[..<index].reduce(0, +) + KeyboardMetrics.keySpacing * CGFloat(index) + widths[index] / 2
        return CGPoint(x: x, y: Self.size.height - KeyboardMetrics.bottomPadding - 20)
    }

    private func color(_ picture: ScreenPicture, _ point: CGPoint) -> [Int] {
        Array(picture.rgba(Int(point.x * 2), Int(point.y * 2)).prefix(3))
    }

    @Test("★ 네 테마 × 세 모드 × 밝고 어두운 화면 — 지구본은 그 테마의 키 글자색이다", arguments: ShippedThemes.ids, [Appearance.system, .light, .dark])
    func globeUsesKeyText(themeID: String, mode: Appearance) throws {
        let spec = try ShippedThemes.theme(themeID)
        for dark in [false, true] {
            let state = try KeyboardScreen.numberPad.state(theme: spec, mode: mode)
            let picture = try ScreenPicture.draw(KeyboardScreen.root(state) { AnyView($0) }, size: Self.size, dark: dark)
            let theme = ResolvedTheme(spec: spec, appearance: mode, systemColorScheme: dark ? .dark : .light)
            #expect(color(picture, try globeCenter(state)) == rgb(theme.keyText), "어두운 화면 \(dark)")
        }
    }

    @Test("★ 떠 있는 채 테마를 바꾸면 지구본 색도 따라온다 — 단추를 한 번 만들어 넘기면 안 따라온다")
    func globeFollowsThemeChange() throws {
        let state = try KeyboardScreen.numberPad.state(theme: try ShippedThemes.theme("pure-light"))
        let host = NSHostingView(rootView: KeyboardScreen.root(state) { AnyView($0) }.environment(\.colorScheme, .light))
        host.safeAreaRegions = []
        host.frame = NSRect(origin: .zero, size: Self.size)
        _ = try ScreenPicture.draw(host)
        let midnight = try ShippedThemes.theme("midnight")
        state.themeSpec = midnight
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let expected = ResolvedTheme(spec: midnight, appearance: .system, systemColorScheme: .light).keyText
        #expect(color(try ScreenPicture.draw(host), try globeCenter(state)) == rgb(expected))
    }
}
#endif
