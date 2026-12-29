#if os(macOS)
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 툴바 가장자리 그림자의 모양 — v1.6.0, 시안 `docs/v1.6.0/design/keys-only-theme/review.md`의 '듀오에서 확인한 뒤 다듬은 것'.
///
/// 네모 배경은 예전 그림 그대로이고, 그 밖(안 칠함, 둥근 배경)에서는 위아래와 안쪽이 서서히 사라지는 반달이다.
/// **한계**: macOS SwiftUI 렌더다 — iOS 판 위의 모습은 실기 몫이다.
@MainActor
@Suite("툴바 가장자리 그림자의 모양")
struct ToolPageEdgeShadowTests {

    private static let size = CGSize(width: 393, height: KeyboardRootView.toolbarHeight)
    private static let scale = 2
    nonisolated private static let halfMoons: [KeyboardBackdrop] = [.clear, .rounded]
    /// 시안의 표 — 가운데에서 끝까지의 거리를 여덟으로 나눈 자리의 진하기(%)
    private static let fade = [22.0, 21.1, 18.6, 15.0, 11.0, 7.0, 3.4, 0.9, 0]

    private func row(page: Int, color: Color = .black, backdrop: KeyboardBackdrop) -> some View {
        ToolPagesRow(pages: [[nil], [nil]], currentPage: .constant(page), shadowColor: color, backdrop: backdrop) { _ in Color.clear }
    }

    private func draw(page: Int, color: Color = .black, backdrop: KeyboardBackdrop) throws -> ScreenPicture {
        try ScreenPicture.draw(row(page: page, color: color, backdrop: backdrop), size: Self.size, scale: CGFloat(Self.scale))
    }

    @Test("★ 네모 배경 — 예전 그림과 픽셀까지 같다(22pt 네모, 가로 그라데이션)", arguments: [0, 1])
    func squareIsUnchanged(page: Int) throws {
        for color in [Color.black, .white, Color(hex: "#E8E9F5")] {
            let isLeading = page == 1
            // 1.5.0부터 쓰던 그리기를 그대로 적었다 — 제품 코드의 값을 빌려 오면 함께 바뀌어 아무것도 못 잡는다
            let before = Rectangle()
                .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0)],
                                     startPoint: isLeading ? .leading : .trailing, endPoint: isLeading ? .trailing : .leading))
                .frame(width: 22)
                .frame(maxWidth: .infinity, alignment: isLeading ? .leading : .trailing)
            let expected = try ScreenPicture.draw(before, size: Self.size, scale: CGFloat(Self.scale))
            #expect(try draw(page: page, color: color, backdrop: .square) == expected)
            #expect(expected.count { expected.rgba($0, $1)[3] > 0 } > 2_000)
        }
    }

    @Test("★ 네모가 아닌 배경 — 바깥쪽 변 가운데가 가장 진하고, 시안의 표대로 옅어져 위아래와 안쪽 끝에서 0이다", arguments: halfMoons)
    func halfMoonFades(backdrop: KeyboardBackdrop) throws {
        let picture = try draw(page: 0, backdrop: backdrop)
        let edge = picture.width - 1, middle = picture.height / 2
        func percent(_ x: Int, _ y: Int) -> Double { Double(picture.rgba(x, y)[3]) / 255 * 100 }
        for (step, expected) in Self.fade.enumerated() {
            let fraction = Double(step) / 8
            // 끝자리는 그림 밖 첫 픽셀이 된다 — 한 칸 안쪽을 본다
            let inward = min(Int(14 * fraction * Double(Self.scale)), 27), away = min(Int(23 * fraction * Double(Self.scale)), 45)
            #expect(abs(percent(edge - inward, middle) - expected) < 1.6, "안쪽으로 \(fraction) \(percent(edge - inward, middle))")
            #expect(abs(percent(edge, middle - away) - expected) < 1.6, "위로 \(fraction) \(percent(edge, middle - away))")
            #expect(abs(percent(edge, min(middle + away, picture.height - 1)) - expected) < 1.6, "아래로 \(fraction)")
        }
        // 위아래 끝 줄과 14pt보다 안쪽은 비어 있다 — 그라데이션은 256단계 가운데 1만큼 흩뿌려진다
        for x in 0..<picture.width { #expect(picture.rgba(x, 0)[3] <= 1 && picture.rgba(x, picture.height - 1)[3] <= 1, "\(x)") }
        #expect(picture.count { x, y in x < picture.width - 14 * Self.scale && picture.rgba(x, y)[3] > 1 } == 0)
    }

    @Test("★ 둘째 페이지의 왼쪽은 첫 페이지의 오른쪽을 좌우로 뒤집은 그림이다", arguments: halfMoons)
    func leadingMirrorsTrailing(backdrop: KeyboardBackdrop) throws {
        let first = try draw(page: 0, backdrop: backdrop), second = try draw(page: 1, backdrop: backdrop)
        let different = first.count { x, y in
            zip(first.rgba(x, y), second.rgba(first.width - 1 - x, y)).contains { abs($0 - $1) > 1 }
        }
        #expect(different == 0)
        #expect(first.count { first.rgba($0, $1)[3] > 0 } > 500)
    }

    @Test("둥근 배경과 안 칠한 배경의 그림자는 같다", arguments: [0, 1])
    func halfMoonsAreSame(page: Int) throws {
        #expect(try draw(page: page, backdrop: .rounded) == draw(page: page, backdrop: .clear))
    }

    /// 미는 중에 설정이 바뀌거나 화면을 접고 펴도 넘김이 이어져야 한다. 배경 모양으로 뷰를 가르면 형식에 조건 뷰가 나타난다
    @Test("★ 배경 모양이 바뀌어도 줄의 뷰 구조는 그대로다 — 갈라지는 자리가 없다")
    func structureHasNoBranch() {
        let structure = String(reflecting: type(of: row(page: 0, backdrop: .square).bodyForTesting))
        #expect(structure.contains("_OverlayModifier"), "그림자를 얹는 자리가 안 보이면 이 시험은 아무것도 못 본다")
        for branch in ["_ConditionalContent", "AnyView", "Optional<"] { #expect(!structure.contains(branch), "\(branch)") }
    }
}

private extension View {
    var bodyForTesting: Body { body }
}
#endif
