import SwiftUI
import Testing
import TadakDomain
import KeyboardCore
@testable import KeyboardUI

/// 자판 위치(v1.5.0 W·P, PDR `wide-screen-keypad.md` 4-2·4-2-1·4-3) — 루트 뷰를 **실제로 그려** 키패드 상자와 빈자리 버튼 자리를 픽셀로 본다.
///
/// 배경 검정 · 문자 키 빨강 · 기능 키 초록 · 글자(빈자리 버튼 아이콘 포함) 파랑. 키 경계는 「빨강·초록 픽셀이 있는가」로만 읽는다.
/// **한계**: macOS SwiftUI 렌더다(`KeyboardRowRenderTests`와 같은 한계) — 기기 픽셀·터치 영역은 시뮬레이터·실기 몫이다.
@MainActor
@Suite("자판 위치 — 그린 화면의 키패드 상자와 빈자리 버튼")
struct KeypadSideRenderTests {

    private let spec = ThemeSpec(
        id: "side-probe", displayName: "side-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                     functionKey: "#00FF00", keyText: "#0000FF", accent: "#007AFF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                    functionKey: "#00FF00", keyText: "#0000FF", accent: "#007AFF"))
    private let scale: CGFloat = 2
    private let keyboardHeight: CGFloat = 216

    private struct Rendered {
        let pixels: [UInt8]
        let pixelWidth: Int
        let pixelHeight: Int
        let scale: CGFloat

        func rgb(x: CGFloat, y: CGFloat) -> (r: UInt8, g: UInt8, b: UInt8) {
            let px = min(pixelWidth - 1, Int(x * scale)), py = min(pixelHeight - 1, Int(y * scale))
            let i = (py * pixelWidth + px) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2])
        }
        /// 키(빨강·초록)인가
        func isKey(x: CGFloat, y: CGFloat) -> Bool {
            let c = rgb(x: x, y: y)
            return max(c.r, c.g) > 64
        }
        /// 검정이 아닌가(키·글자·아이콘)
        func isInk(x: CGFloat, y: CGFloat) -> Bool {
            let c = rgb(x: x, y: y)
            return max(c.r, c.g, c.b) > 64
        }
    }

    private func render(width: CGFloat, placement: KeypadPlacement, tools: [ToolbarTool] = [],
                        pages: [[ToolbarTool]]? = nil, toolPage: Int = 0,
                        fills: Bool = false, layout: LayoutDefinition = .dubeolsik) throws -> Rendered {
        let state = KeyboardViewState(layout: layout, themeSpec: spec, appearance: .light,
                                      keyboardHeight: keyboardHeight, showsKeyPreview: false,
                                      fillsAvailableWidth: fills,
                                      toolPages: pages ?? (tools.isEmpty ? [] : [tools]), toolPage: toolPage,
                                      keypadPlacement: placement)
        let view = KeyboardRootView(state: state, onEvent: { _ in }, onKeypadSideButton: { _ in })
            .frame(width: width)
            .background(Color.black)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, pixelWidth: image.width, pixelHeight: image.height, scale: scale)
    }

    /// 자판 첫 행 가운데 높이(툴바 아래)
    private var firstRowY: CGFloat {
        let rowHeight = (keyboardHeight - KeyboardMetrics.rowSpacing * 3) / 4
        return KeyboardRootView.toolbarHeight + rowHeight / 2
    }
    /// 자판 영역 세로 가운데(빈자리 버튼 높이)
    private var areaMiddleY: CGFloat { KeyboardRootView.toolbarHeight + (keyboardHeight + KeyboardMetrics.bottomPadding) / 2 }

    /// 한 행에서 키가 칠해진 가장 왼쪽·오른쪽 x(pt)
    private func keySpan(_ image: Rendered, y: CGFloat, width: CGFloat) -> (min: CGFloat, max: CGFloat)? {
        let xs = stride(from: CGFloat(0), to: width, by: 0.5).filter { image.isKey(x: $0, y: y) }
        guard let lo = xs.first, let hi = xs.last else { return nil }
        return (lo, hi)
    }

    @Test("끔 — 키가 화면 좌우 여백 3pt 안쪽 끝까지 찬다(지금 모습)", arguments: [CGFloat(375), 402, 440])
    func fullFillsWidth(width: CGFloat) throws {
        let image = try render(width: width, placement: KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil))
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - 3) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
    }

    @Test("아이폰 세로 왼쪽 — 키패드 320pt 안에만 키, 빈자리 버튼은 키패드 쪽 가장자리", arguments: [CGFloat(375), 402, 440])
    func phoneLeft(width: CGFloat) throws {
        let image = try render(width: width, placement: KeypadPlacement(position: .left, kind: .phonePortrait, keypadWidth: 320))
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - 3) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - 317) <= 1, "오른쪽 \(span.max) — 키패드 320 - 여백 3")
        // 버튼 아이콘은 빈자리의 키패드 쪽 44pt 안에, 먼 쪽 끝에는 없다
        let near = stride(from: CGFloat(320), to: 364, by: 0.5).contains { image.isInk(x: $0, y: areaMiddleY) }
        #expect(near, "빈자리 버튼이 키패드 옆에 없다")
        if width - 320 > 60 {
            let far = stride(from: CGFloat(366), to: width, by: 0.5).contains { image.isInk(x: $0, y: areaMiddleY) }
            #expect(!far, "빈자리 먼 쪽에 무언가 그려졌다")
        }
    }

    @Test("아이폰 세로 오른쪽 — 키패드가 오른쪽 끝 320pt, 빈자리 버튼은 그 왼쪽 가장자리", arguments: [CGFloat(375), 440])
    func phoneRight(width: CGFloat) throws {
        let image = try render(width: width, placement: KeypadPlacement(position: .right, kind: .phonePortrait, keypadWidth: 320))
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - (width - 317)) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
        let near = stride(from: width - 364, to: width - 320, by: 0.5).contains { image.isInk(x: $0, y: areaMiddleY) }
        #expect(near, "빈자리 버튼이 키패드 옆에 없다")
    }

    @Test("넓은 화면 오른쪽 — 키패드 393pt, 툴바는 화면 폭 그대로(도구 아이콘이 키패드 밖에도 있다)")
    func wideRight() throws {
        let width: CGFloat = 1180
        let image = try render(width: width, placement: KeypadPlacement(position: .right, kind: .wideScreen, keypadWidth: 393),
                               tools: ToolbarTool.allCases)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - (width - 390)) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
        // 도구 행은 화면 가운데로 모인다 — 키패드(787~1180) 왼쪽에도 아이콘이 있어야 툴바가 화면 폭이다
        let toolbarY = KeyboardRootView.toolbarHeight / 2
        let outside = stride(from: CGFloat(0), to: width - 393, by: 0.5).contains { image.isInk(x: $0, y: toolbarY) }
        #expect(outside, "툴바가 키패드 폭으로 줄었다")
    }

    @Test("꽉 채우기(아이패드) — 넓은 화면 끔은 키가 좌우 여백 3pt 안쪽 끝까지 찬다")
    func fillsReachesEdges() throws {
        let width: CGFloat = 1180
        let image = try render(width: width, placement: KeypadPlacement(position: .full, kind: .wideScreen, keypadWidth: nil),
                               fills: true)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - 3) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
    }

    @Test("꽉 채우기 꺼짐(아이폰 가로·듀오) — 넓은 화면 가운데는 열 수에서 낸 폭 상한으로 가운데 모인다")
    func notFillingKeepsContentMaxWidth() throws {
        let width: CGFloat = 1180
        let image = try render(width: width, placement: KeypadPlacement(position: .full, kind: .wideScreen, keypadWidth: nil))
        let maxWidth = KeyboardMetrics.contentMaxWidth(units: LayoutDefinition.dubeolsik.referenceUnits)
        #expect(maxWidth < width - 100, "시험 전제 — 폭 상한 \(maxWidth)이 화면보다 넉넉히 좁아야 한다")
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        let inset = (width - maxWidth) / 2 + 3
        #expect(abs(span.min - inset) <= 1, "왼쪽 \(span.min) — 기대 \(inset)")
        #expect(abs(span.max - (width - inset)) <= 1, "오른쪽 \(span.max)")
    }

    @Test("꽉 채우기 켬이어도 숫자 패드는 폭 상한으로 가운데 모인다 — 13인치 가로(N4, 애플과 같은 방향)")
    func numberPadStaysCenteredWhenFilling() throws {
        let width: CGFloat = 1376
        let layout = LayoutDefinition.numberPad(.plain)
        let image = try render(width: width, placement: KeypadPlacement(position: .full, kind: .wideScreen, keypadWidth: nil),
                               fills: true, layout: layout)
        let maxWidth = KeyboardMetrics.contentMaxWidth(for: layout)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        let inset = (width - maxWidth) / 2 + 3
        #expect(abs(span.min - inset) <= 1, "왼쪽 \(span.min) — 기대 \(inset)")
        #expect(abs(span.max - (width - inset)) <= 1, "오른쪽 \(span.max)")
    }

    @Test("아이패드 한쪽 붙임의 숫자 패드 — 숫자 패드 폭 상한(N4)이 걸리지 않아 키패드 393pt가 화면 오른쪽 끝에 붙는다")
    func wideRightNumberPadWhenFilling() throws {
        let width: CGFloat = 1376
        let layout = LayoutDefinition.numberPad(.plain)
        let image = try render(width: width, placement: KeypadPlacement(position: .right, kind: .wideScreen, keypadWidth: 393),
                               fills: true, layout: layout)
        // 상한(약 587)이 걸리면 자판 줄이 가운데 587pt로 줄어 키패드가 약 589~982에 그려진다 — 오른쪽 끝이어야 화면 폭이다
        // (툴바·패널은 같은 `areaMaxWidth`를 쓴다 — 도구 아이콘은 원래 가운데로 모여 이 구분에 쓸 수 없다)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - (width - 390)) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
    }

    // MARK: 가운데·폭 단계 (14절 R2·R5)

    @Test("★ 넓은 화면 가운데 — 키패드가 화면 가운데에, 좌우 빈자리에는 버튼이 없다", arguments: [CGFloat(393), 320, 560])
    func wideMiddle(keypadWidth: CGFloat) throws {
        let width: CGFloat = 1180
        let image = try render(width: width, placement: KeypadPlacement(position: .middle, kind: .wideScreen,
                                                                        keypadWidth: Double(keypadWidth)),
                               fills: true)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        let left = (width - keypadWidth) / 2
        #expect(abs(span.min - (left + 3)) <= 1, "왼쪽 \(span.min) — 기대 \(left + 3)")
        #expect(abs(span.max - (left + keypadWidth - 3)) <= 1, "오른쪽 \(span.max)")
        let leftInk = stride(from: CGFloat(0), to: left - 1, by: 0.5).contains { image.isInk(x: $0, y: areaMiddleY) }
        let rightInk = stride(from: left + keypadWidth + 1, to: width, by: 0.5).contains { image.isInk(x: $0, y: areaMiddleY) }
        #expect(!leftInk && !rightInk, "가운데에는 빈자리 버튼이 없다")
    }

    @Test("★ 아이폰 세로 가운데 — 끔과 같이 넓게 그린다", arguments: [CGFloat(375), 440])
    func phoneMiddleFillsWidth(width: CGFloat) throws {
        let image = try render(width: width, placement: KeypadPlacement(position: .middle, kind: .phonePortrait, keypadWidth: nil))
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - 3) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
    }

    @Test("넓은 화면 넓게(560) 오른쪽 — 키패드 560pt가 오른쪽 끝에, 빈자리 버튼은 그 왼쪽 가장자리")
    func wideRightWideLevel() throws {
        let width: CGFloat = 1180
        let image = try render(width: width, placement: KeypadPlacement(position: .right, kind: .wideScreen, keypadWidth: 560),
                               fills: true)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        #expect(abs(span.min - (width - 557)) <= 1, "왼쪽 \(span.min)")
        #expect(abs(span.max - (width - 3)) <= 1, "오른쪽 \(span.max)")
        let near = stride(from: width - 604, to: width - 560, by: 0.5).contains { image.isInk(x: $0, y: areaMiddleY) }
        #expect(near, "빈자리 버튼이 키패드 옆에 없다")
    }

    @Test("툴바 「한 손 키보드」 도구가 그려진다 — 도구 하나만 두면 툴바에 아이콘이 있다")
    func oneHandedToolDrawn() throws {
        let width: CGFloat = 402
        let image = try render(width: width, placement: KeypadPlacement(position: .left, kind: .phonePortrait, keypadWidth: 320),
                               tools: [.oneHanded])
        let toolbarY = KeyboardRootView.toolbarHeight / 2
        let ink = stride(from: CGFloat(0), to: width, by: 0.5).contains { image.isInk(x: $0, y: toolbarY) }
        #expect(ink, "도구 아이콘이 없다")
    }

    /// 툴바 한가운데 띠(y 19~27)에서 잉크가 있는 가장 왼쪽·오른쪽 x
    private func toolbarInkSpan(_ image: Rendered, width: CGFloat) -> (min: CGFloat, max: CGFloat)? {
        var minX: CGFloat?, maxX: CGFloat?
        for y in stride(from: CGFloat(19), through: 27, by: 0.5) {
            for x in stride(from: CGFloat(0), to: width, by: 0.5) where image.isInk(x: x, y: y) {
                minX = min(minX ?? x, x); maxX = max(maxX ?? x, x)
            }
        }
        guard let minX, let maxX else { return nil }
        return (minX, maxX)
    }

    @Test("★ 가운데 아이콘은 키보드 양옆에 안쪽 삼각형 — 끔의 키보드 아이콘보다 넓다")
    func middleIconHasInwardArrows() throws {
        let width: CGFloat = 402
        let middle = try render(width: width, placement: KeypadPlacement(position: .middle, kind: .phonePortrait, keypadWidth: nil),
                                tools: [.oneHanded])
        let full = try render(width: width, placement: KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil),
                              tools: [.oneHanded])
        let middleSpan = try #require(toolbarInkSpan(middle, width: width))
        let fullSpan = try #require(toolbarInkSpan(full, width: width))
        #expect(middleSpan.max - middleSpan.min > fullSpan.max - fullSpan.min + 8,
                "가운데 \(middleSpan) / 끔 \(fullSpan)")
        // 가운데 정렬은 그대로 — 두 아이콘의 가운데가 같은 자리
        #expect(abs((middleSpan.min + middleSpan.max) - (fullSpan.min + fullSpan.max)) / 2 <= 1.5)
    }

    /// 툴바 아래쪽 가운데(페이지 점 자리)에 잉크가 있는가
    private func hasPageDots(_ image: Rendered, width: CGFloat) -> Bool {
        let bottom = KeyboardRootView.toolbarHeight
        return stride(from: bottom - 9, through: bottom - 2, by: 0.5).contains { y in
            stride(from: width / 2 - 12, through: width / 2 + 12, by: 0.5).contains { image.isInk(x: $0, y: y) }
        }
    }

    @Test("★ 도구가 두 페이지면 툴바 아래 가운데에 페이지 점, 한 페이지면 없다")
    func pageDotsOnlyWithTwoPages() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let two = try render(width: width, placement: placement,
                             pages: [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss], [.oneHanded]])
        #expect(hasPageDots(two, width: width), "두 페이지인데 점이 없다")
        let one = try render(width: width, placement: placement,
                             pages: [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss]])
        #expect(!hasPageDots(one, width: width), "한 페이지인데 점이 있다")
    }

    /// 툴바 한가운데 띠에 잉크가 있는가
    private func hasCenterInk(_ image: Rendered, width: CGFloat) -> Bool {
        stride(from: CGFloat(19), through: 27, by: 0.5).contains { y in
            stride(from: width / 2 - 6, through: width / 2 + 6, by: 0.5).contains { image.isInk(x: $0, y: y) }
        }
    }

    @Test("★ 두 페이지는 지금 페이지 번호대로 그린다 — 0이면 1페이지만, 1이면 2페이지만")
    func twoPagesDrawCurrentPageOnly() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        // 1페이지 커서 둘은 가운데를 비우고 양옆에, 2페이지 한 손 키보드 하나는 한가운데에 그려진다
        let pages: [[ToolbarTool]] = [[.cursorLeft, .cursorRight], [.oneHanded]]
        let first = try render(width: width, placement: placement, pages: pages, toolPage: 0)
        let firstSpan = try #require(toolbarInkSpan(first, width: width))
        #expect(firstSpan.min < width / 2 - 30 && firstSpan.max > width / 2 + 30, "1페이지 커서 두 개가 안 보인다 \(firstSpan)")
        #expect(!hasCenterInk(first, width: width), "1페이지인데 한가운데에 2페이지 아이콘")

        let second = try render(width: width, placement: placement, pages: pages, toolPage: 1)
        let secondSpan = try #require(toolbarInkSpan(second, width: width))
        #expect(hasCenterInk(second, width: width), "2페이지인데 한 손 키보드 아이콘이 없다")
        #expect(secondSpan.max - secondSpan.min < 40, "2페이지에 1페이지 커서가 함께 그려졌다 \(secondSpan)")
    }

    @Test("페이지 번호가 범위 밖이면 마지막 페이지 — 페이지 수가 줄어도 빈 화면이 아니다")
    func outOfRangePageClamps() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let image = try render(width: width, placement: placement,
                               pages: [[.cursorLeft, .cursorRight], [.oneHanded]], toolPage: 5)
        #expect(hasCenterInk(image, width: width))
    }

    @Test("넓은 화면 키패드 폭은 KeyboardUI 아이폰 기준 폭과 같은 수다 — 두 상수가 갈라지지 않게")
    func wideKeypadWidthMatchesPhoneReference() {
        #expect(CGFloat(KeypadPlacementRule.wideScreenKeypadWidth) == KeyboardMetrics.phoneReferenceWidth)
    }
}

@Suite("툴바 「한 손 키보드」 아이콘·VoiceOver 값 (14-4절)")
struct OneHandedToolIconTests {

    @Test("아이콘은 지금 그린 위치 — 왼쪽·오른쪽 한 손 기호, 가운데는 안쪽 삼각형 + 키보드, 끔은 키보드")
    func glyphs() {
        #expect(OneHandedToolIcon.glyph(for: .left) == .symbol("keyboard.onehanded.left"))
        #expect(OneHandedToolIcon.glyph(for: .right) == .symbol("keyboard.onehanded.right"))
        #expect(OneHandedToolIcon.glyph(for: .middle) == .keyboardBetweenInwardArrows)
        #expect(OneHandedToolIcon.glyph(for: .full) == .symbol("keyboard"))
    }

    @Test("VoiceOver 값은 설정 앱 목록과 같은 낱말")
    func accessibilityValues() {
        #expect(OneHandedToolIcon.accessibilityValue(for: .full) == "끔")
        #expect(OneHandedToolIcon.accessibilityValue(for: .left) == "왼쪽")
        #expect(OneHandedToolIcon.accessibilityValue(for: .middle) == "가운데")
        #expect(OneHandedToolIcon.accessibilityValue(for: .right) == "오른쪽")
        for position in KeypadPosition.allCases {
            #expect(OneHandedToolIcon.accessibilityValue(for: position) == position.displayName)
        }
    }
}
