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

    /// 도구 목록을 툴바 칸으로 — 앞 칸부터 6칸씩(네이버식 고정 칸, `ToolbarSlots.packed`), 빈 페이지는 뺀다
    private func slotPages(_ tools: [ToolbarTool]) -> [[ToolbarTool?]] {
        ToolbarSlots.packed([tools]).pages.filter { $0.contains { $0 != nil } }
    }

    /// 칸 배치 한 페이지 — 모자라면 뒤를 빈칸으로 채운다
    private func page(_ slots: [ToolbarTool?]) -> [ToolbarTool?] {
        slots + Array(repeating: nil, count: max(0, ToolbarSlots.slotsPerPage - slots.count))
    }

    /// 구절 판을 열어 그릴 때 — 단어 없음 판·꺼짐 판·결과 판
    private enum BiblePanelProbe: Equatable {
        case noWord
        case featureOff
        case results([BibleSearchRow])
    }

    private func render(width: CGFloat, placement: KeypadPlacement, tools: [ToolbarTool] = [],
                        pages: [[ToolbarTool?]]? = nil, toolPage: Int = 0,
                        fills: Bool = false, layout: LayoutDefinition = .dubeolsik,
                        bibleMatchCount: Int? = nil, onBibleBadgeTap: (() -> Void)? = nil,
                        biblePanel: BiblePanelProbe? = nil,
                        clipboardPanel: ClipboardPanelKind? = nil, clipboardEntries: [String] = []) throws -> Rendered {
        let state = KeyboardViewState(layout: layout, themeSpec: spec, appearance: .light,
                                      keyboardHeight: keyboardHeight, showsKeyPreview: false,
                                      fillsAvailableWidth: fills,
                                      toolPages: pages ?? slotPages(tools), toolPage: toolPage,
                                      bibleMatchCount: bibleMatchCount,
                                      keypadPlacement: placement)
        if let biblePanel {
            state.showsBibleSearchPanel = true
            switch biblePanel {
            case .noWord: state.bibleSearchPanelContent = .noWord
            case .featureOff: state.bibleSearchPanelContent = .featureOff
            case .results(let rows):
                state.bibleSearchPanelContent = .results
                state.bibleSearchQuery = "사랑"
                state.bibleSearchRows = rows
            }
        }
        if let clipboardPanel {
            state.showsClipboardPanel = true
            state.clipboardPanelKind = clipboardPanel
            state.clipboardEntries = clipboardEntries
            state.clipboardHistoryEnabled = true
        }
        let view = KeyboardRootView(state: state, onEvent: { _ in },
                                    onToolTap: clipboardPanel == nil ? nil : { _ in },
                                    onClipboardEntryTap: clipboardPanel == nil ? nil : { _ in },
                                    onBibleBadgeTap: onBibleBadgeTap,
                                    onBibleRowTap: biblePanel == nil ? nil : { _ in },
                                    onKeypadSideButton: { _ in })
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
    /// 자판 영역 세로 줄들(툴바 아래부터 아래 여백까지)
    private var keypadAreaYs: [CGFloat] {
        Array(stride(from: KeyboardRootView.toolbarHeight + 1, to: KeyboardRootView.toolbarHeight + keyboardHeight + KeyboardMetrics.bottomPadding, by: 0.5))
    }

    /// 사각 범위에서 잉크(검정 아님)가 칠해진 상자 — 없으면 nil
    private func inkBox(_ image: Rendered, x x0: CGFloat, _ x1: CGFloat, y ys: [CGFloat])
        -> (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat)? {
        var box: (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat)?
        for y in ys {
            for x in stride(from: max(0, x0), to: x1, by: 0.5) where image.isInk(x: x, y: y) {
                box = (min(box?.minX ?? x, x), max(box?.maxX ?? x, x), min(box?.minY ?? y, y), max(box?.maxY ?? y, y))
            }
        }
        return box
    }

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

    @Test("★ 넓은 화면 가운데 — 키패드가 화면 가운데에, 양쪽 빈자리의 키패드 쪽 가장자리에 버튼 하나씩(2026-12-11 개정 — 예전엔 버튼 없음)",
          arguments: [CGFloat(393), 320, 560])
    func wideMiddle(keypadWidth: CGFloat) throws {
        let width: CGFloat = 1180
        let image = try render(width: width, placement: KeypadPlacement(position: .middle, kind: .wideScreen,
                                                                        keypadWidth: Double(keypadWidth)),
                               fills: true)
        let span = try #require(keySpan(image, y: firstRowY, width: width))
        let left = (width - keypadWidth) / 2
        #expect(abs(span.min - (left + 3)) <= 1, "왼쪽 \(span.min) — 기대 \(left + 3)")
        #expect(abs(span.max - (left + keypadWidth - 3)) <= 1, "오른쪽 \(span.max)")
        // 왼쪽 빈자리 버튼은 그 오른쪽 끝 44pt(키패드 쪽), 오른쪽 빈자리 버튼은 그 왼쪽 끝 44pt — 세로 가운데
        let leftButton = try #require(inkBox(image, x: left - 44, left, y: keypadAreaYs), "왼쪽 빈자리에 버튼이 없다")
        let rightButton = try #require(inkBox(image, x: left + keypadWidth, left + keypadWidth + 44, y: keypadAreaYs),
                                       "오른쪽 빈자리에 버튼이 없다")
        #expect(abs((leftButton.minY + leftButton.maxY) / 2 - areaMiddleY) <= 3, "왼쪽 버튼이 세로 가운데가 아니다 \(leftButton)")
        #expect(abs((rightButton.minY + rightButton.maxY) / 2 - areaMiddleY) <= 3, "오른쪽 버튼이 세로 가운데가 아니다 \(rightButton)")
        // 버튼 하나씩 — 먼 쪽에는 아무것도 없다
        #expect(inkBox(image, x: 0, left - 46, y: keypadAreaYs) == nil, "왼쪽 빈자리 먼 쪽에 무언가 그려졌다")
        #expect(inkBox(image, x: left + keypadWidth + 46, width, y: keypadAreaYs) == nil, "오른쪽 빈자리 먼 쪽에 무언가 그려졌다")
        // 왼쪽 빈자리 = 왼쪽 한 손 기호, 오른쪽 빈자리 = 오른쪽 한 손 기호 — 두 그림은 좌우 거울이라 같은 폭, 다른 모양
        #expect(abs((leftButton.maxX - leftButton.minX) - (rightButton.maxX - rightButton.minX)) <= 1.5)
    }

    @Test("★ 넓은 화면 한쪽 — 빈자리의 키패드 쪽 가장자리에 버튼 둘: 위 = 가운데 아이콘(넓다), 아래 = 지금 버튼(2026-12-11)",
          arguments: [KeypadPosition.left, .right])
    func wideSideHasMiddleAndCurrentButtons(position: KeypadPosition) throws {
        let width: CGFloat = 1180, keypadWidth: CGFloat = 393
        let image = try render(width: width, placement: KeypadPlacement(position: position, kind: .wideScreen,
                                                                        keypadWidth: Double(keypadWidth)),
                               fills: true)
        // 버튼 열 — 키패드 바로 옆 44pt
        let column: (CGFloat, CGFloat) = position == .left ? (keypadWidth, keypadWidth + 44)
                                                           : (width - keypadWidth - 44, width - keypadWidth)
        let upper = try #require(inkBox(image, x: column.0, column.1, y: Array(stride(from: areaMiddleY - 44, to: areaMiddleY, by: 0.5))),
                                 "위 버튼(가운데)이 없다")
        let lower = try #require(inkBox(image, x: column.0, column.1, y: Array(stride(from: areaMiddleY, to: areaMiddleY + 44, by: 0.5))),
                                 "아래 버튼(지금 버튼)이 없다")
        #expect(abs((upper.minY + upper.maxY) / 2 - (areaMiddleY - 22)) <= 3, "위 버튼 세로 자리 \(upper)")
        #expect(abs((lower.minY + lower.maxY) / 2 - (areaMiddleY + 22)) <= 3, "아래 버튼 세로 자리 \(lower)")
        // 가운데 아이콘(삼각형 + 키보드 + 삼각형)은 한 손 기호보다 넓다 — 툴바 가운데 아이콘과 같은 그리기
        #expect(upper.maxX - upper.minX > lower.maxX - lower.minX + 6, "위 \(upper) / 아래 \(lower)")
        // 두 버튼 모두 빈자리 안 — 키패드로 넘치지 않는다
        #expect(upper.minX >= column.0 && upper.maxX <= column.1)
        #expect(lower.minX >= column.0 && lower.maxX <= column.1)
        // 빈자리 먼 쪽에는 아무것도 없다
        let far: (CGFloat, CGFloat) = position == .left ? (keypadWidth + 46, width) : (0, width - keypadWidth - 46)
        #expect(inkBox(image, x: far.0, far.1, y: keypadAreaYs) == nil)
    }

    @Test("★ 아이폰 세로 한쪽 — 버튼은 지금 버튼 하나뿐, 세로 가운데(가운데 버튼 없음 — 1.5.0 처음 그대로)",
          arguments: [KeypadPosition.left, .right])
    func phoneSideKeepsSingleButton(position: KeypadPosition) throws {
        let width: CGFloat = 402, keypadWidth: CGFloat = 320
        let image = try render(width: width, placement: KeypadPlacement(position: position, kind: .phonePortrait,
                                                                        keypadWidth: Double(keypadWidth)))
        let column: (CGFloat, CGFloat) = position == .left ? (keypadWidth, keypadWidth + 44)
                                                           : (width - keypadWidth - 44, width - keypadWidth)
        let button = try #require(inkBox(image, x: column.0, column.1, y: keypadAreaYs), "빈자리 버튼이 없다")
        #expect(abs((button.minY + button.maxY) / 2 - areaMiddleY) <= 3, "세로 가운데가 아니다 \(button)")
        #expect(button.maxY - button.minY < 30, "버튼이 하나보다 크게 그려졌다 \(button)")
    }

    @Test("★ 좁은 빈자리 — 넓은 화면 넓게(560) 가운데, 뷰 폭 639면 양쪽 39.5pt라 버튼을 그리지 않는다. 648(44pt)이면 그린다")
    func narrowMiddleAreaDrawsNoButton() throws {
        for (width, expectsButtons) in [(CGFloat(639), false), (648, true)] {
            let placement = KeypadPlacementRule.placement(stored: .middle, widthLevel: .wide,
                                                          screenShortSide: 1024, viewWidth: Double(width))
            let keypadWidth = CGFloat(try #require(placement.keypadWidth))
            #expect(keypadWidth == 560)
            let image = try render(width: width, placement: placement, fills: true)
            let side = (width - keypadWidth) / 2
            let span = try #require(keySpan(image, y: firstRowY, width: width))
            #expect(abs(span.min - (side + 3)) <= 1, "키패드는 그대로 가운데 \(span)")
            let leftInk = inkBox(image, x: 0, side - 0.5, y: keypadAreaYs)
            let rightInk = inkBox(image, x: width - side + 0.5, width, y: keypadAreaYs)
            #expect((leftInk != nil) == expectsButtons, "폭 \(width) 왼쪽 \(String(describing: leftInk))")
            #expect((rightInk != nil) == expectsButtons, "폭 \(width) 오른쪽 \(String(describing: rightInk))")
            if let leftInk { #expect(leftInk.minX >= 0 && leftInk.maxX <= side, "버튼이 빈자리 밖으로 넘쳤다") }
            if let rightInk { #expect(rightInk.minX >= width - side && rightInk.maxX <= width) }
        }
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
        // 넓은 화면은 버튼이 둘(가운데 위·지금 아래, 2026-12-11) — 세로 가운데 한 줄이 아니라 키패드 쪽 44pt 열 전체를 본다
        #expect(inkBox(image, x: width - 604, width - 560, y: keypadAreaYs) != nil, "빈자리 버튼이 키패드 옆에 없다")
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

    @Test("★ 구절 찾기는 개수가 없어도 아이콘으로 그려진다 — 늘 보임(2026-12-07 사장님 결정)")
    func bibleToolDrawnWithoutCount() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let image = try render(width: width, placement: placement, pages: [page([.bibleSearch])],
                               bibleMatchCount: nil, onBibleBadgeTap: {})
        let span = try #require(toolbarInkSpan(image, width: width), "개수가 없을 때 구절 찾기 칸이 비어 있다")
        #expect(abs((span.min + span.max) / 2 - slotCenterX(0, width: width)) <= 3, "첫 칸 자리에 그려야 한다 \(span)")
    }

    /// 책 필터 줄 바로 아래 구분선(글자 색 0.15)이 판 폭을 가로지르는가.
    ///
    /// 책 칩 자체는 가로 `ScrollView` 안이라 `ImageRenderer`(macOS)가 그리지 않는다 — 실측으로 빈칸이었다.
    /// 그래서 필터 줄과 **한 묶음으로만** 그려지는 구분선을 필터 줄의 표지로 본다(`BibleSearchPanelView` 본문).
    private func bookFilterDividerDrawn(_ image: Rendered, width: CGFloat) -> Bool {
        let xs = Array(stride(from: CGFloat(8), to: width - 8, by: 1))
        return stride(from: KeyboardRootView.toolbarHeight + 30, through: KeyboardRootView.toolbarHeight + 50, by: 0.5).contains { y in
            let lit = xs.filter { x in
                let c = image.rgb(x: x, y: y)
                return c.b > 15 && c.r < 64 && c.g < 64
            }
            return Double(lit.count) >= Double(xs.count) * 0.8
        }
    }

    /// 판 한가운데 띠(돌아가기 막대 위, 가운데 ±60pt)에 글자가 있는가
    private func panelMiddleHasText(_ image: Rendered, width: CGFloat) -> Bool {
        let top = KeyboardRootView.toolbarHeight + 60, bottom = KeyboardRootView.toolbarHeight + 130
        return stride(from: top, through: bottom, by: 0.5).contains { y in
            stride(from: width / 2 - 60, through: width / 2 + 60, by: 0.5).contains { x in
                let c = image.rgb(x: x, y: y)
                return c.b > 64 && c.r < 64 && c.g < 64   // 글자 색(파랑, 투명도 0.6) — 키·행 바탕(빨강·초록)이 아니다
            }
        }
    }

    @Test("★ 단어 없음 판 — 가운데에 문구, 책 필터 줄은 없다(2026-12-07 사장님 결정, 결과 판과 비교)")
    func bibleNoWordPanelDrawn() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let noWord = try render(width: width, placement: placement, onBibleBadgeTap: {}, biblePanel: .noWord)
        #expect(panelMiddleHasText(noWord, width: width), "판 가운데에 '단어를 찾을 수 없어요'가 없다")
        #expect(!bookFilterDividerDrawn(noWord, width: width), "단어 없음 판에 책 필터 줄(구분선)이 그려졌다")
        #expect(!noWord.isKey(x: width / 2, y: firstRowY), "단어 없음 판인데 자판 첫 행 키가 보인다")

        // 같은 자리에서 결과 판은 책 필터 줄을 그린다 — 위 「없다」가 띠를 잘못 잡아 늘 통과하는 것이 아님을 보인다
        let rows = [BibleSearchRow(match: BibleVerseMatch(book: 43, chapter: 3, verse: 16), text: "하나님이 세상을 이처럼 사랑하사")]
        let results = try render(width: width, placement: placement, bibleMatchCount: 1, onBibleBadgeTap: {},
                                 biblePanel: .results(rows))
        #expect(bookFilterDividerDrawn(results, width: width), "결과 판에 책 필터 줄(구분선)이 없다 — 띠 위치를 다시 보라")
    }

    /// 판 안 글줄(돌아가기 막대 위) — 글자 색(파랑) 픽셀이 있는 높이를 이어 붙인 덩어리마다 (위, 아래, 가장 왼쪽 x, 가장 오른쪽 x).
    /// 2pt 넘게 비면 다른 줄이다. 막대(아래 약 40pt)는 띠에서 뺀다 — 막대 글자 '돌아가기'도 파랑이다
    private func panelTextLines(_ image: Rendered, width: CGFloat) -> [(top: CGFloat, bottom: CGFloat, minX: CGFloat, maxX: CGFloat)] {
        let top = KeyboardRootView.toolbarHeight + 4, bottom = KeyboardRootView.toolbarHeight + keyboardHeight - 50
        var lines: [(top: CGFloat, bottom: CGFloat, minX: CGFloat, maxX: CGFloat)] = []
        var lastInkY: CGFloat?
        for y in stride(from: top, through: bottom, by: 0.5) {
            let xs = stride(from: CGFloat(4), to: width - 4, by: 0.5).filter { x in
                let c = image.rgb(x: x, y: y)
                return c.b > 64 && c.r < 64 && c.g < 64
            }
            guard let lo = xs.first, let hi = xs.last else { continue }
            if let last = lastInkY, y - last <= 2, var line = lines.popLast() {
                line.bottom = y; line.minX = min(line.minX, lo); line.maxX = max(line.maxX, hi)
                lines.append(line)
            } else {
                lines.append((y, y, lo, hi))
            }
            lastInkY = y
        }
        return lines
    }

    @Test("★ 꺼짐 판 — 가운데에 두 줄, 책 필터 줄은 없다(2026-12-08 사장님 결정, 단어 없음 판은 한 줄)")
    func bibleFeatureOffPanelDrawn() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let off = try render(width: width, placement: placement, onBibleBadgeTap: {}, biblePanel: .featureOff)
        let lines = panelTextLines(off, width: width)
        #expect(lines.count == 2, "꺼짐 판 글줄이 \(lines.count)줄이다 \(lines)")
        for line in lines {
            // 가로 가운데 — 글줄 양끝의 가운데가 판 가운데(±3pt)
            #expect(abs((line.minX + line.maxX) / 2 - width / 2) <= 3, "가운데 정렬이 아니다 \(line)")
        }
        if lines.count == 2 {
            // 두 줄 묶음이 판 세로 가운데쯤 — 위아래 여백이 고르다(±16pt)
            let panelTop = KeyboardRootView.toolbarHeight, barTop = KeyboardRootView.toolbarHeight + keyboardHeight - 44
            let middle = (lines[0].top + lines[1].bottom) / 2
            #expect(abs(middle - (panelTop + barTop) / 2) <= 16, "세로 가운데가 아니다 \(middle)")
        }
        #expect(!bookFilterDividerDrawn(off, width: width), "꺼짐 판에 책 필터 줄(구분선)이 그려졌다")
        #expect(!off.isKey(x: width / 2, y: firstRowY), "꺼짐 판인데 자판 첫 행 키가 보인다")

        // 같은 자리에서 단어 없음 판은 한 줄이다 — 위 「두 줄」이 띠를 잘못 잡아 늘 둘로 세는 것이 아님을 보인다
        let noWord = try render(width: width, placement: placement, onBibleBadgeTap: {}, biblePanel: .noWord)
        #expect(panelTextLines(noWord, width: width).count == 1)
    }

    /// 판 아래 막대 띠(아래 40pt)에서 글자 색(파랑) 픽셀의 가장 왼쪽·오른쪽 x — 막대 글자('돌아가기'·'모두 지우기')의 폭
    private func barTextSpan(_ image: Rendered, width: CGFloat) -> (min: CGFloat, max: CGFloat)? {
        var minX: CGFloat?, maxX: CGFloat?
        for y in stride(from: KeyboardRootView.toolbarHeight + keyboardHeight - 40,
                        through: KeyboardRootView.toolbarHeight + keyboardHeight, by: 0.5) {
            for x in stride(from: CGFloat(4), to: width - 4, by: 0.5) {
                let c = image.rgb(x: x, y: y)
                if c.b > 64 && c.r < 64 && c.g < 64 { minX = min(minX ?? x, x); maxX = max(maxX ?? x, x) }
            }
        }
        guard let minX, let maxX else { return nil }
        return (minX, maxX)
    }

    @Test("★ 클립보드 안내 판 — 가운데 두 줄과 아래 '돌아가기'만, '모두 지우기'는 없다(2026-12-09 사장님 결정, 기록 판과 비교)")
    func clipboardFullAccessPanelDrawn() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        // 항목을 넣어도 안내 판은 목록을 그리지 않는다 — 조립 지점은 이 판에서 클립보드를 읽지 않지만, 판 자체도 목록을 보지 않음을 보인다.
        // (항목 행은 `ScrollView` 안이라 macOS `ImageRenderer`가 그리지 않는다 — 그래서 '모두 지우기' 막대로 가른다)
        let entries = ["첫째 항목", "둘째 항목"]
        let notice = try render(width: width, placement: placement, clipboardPanel: .fullAccessRequired, clipboardEntries: entries)
        let lines = panelTextLines(notice, width: width)
        #expect(lines.count == 2, "안내 판 글줄이 \(lines.count)줄이다 \(lines)")
        for line in lines {
            #expect(abs((line.minX + line.maxX) / 2 - width / 2) <= 3, "가운데 정렬이 아니다 \(line)")
        }
        if lines.count == 2 {
            let panelTop = KeyboardRootView.toolbarHeight, barTop = KeyboardRootView.toolbarHeight + keyboardHeight - 44
            let middle = (lines[0].top + lines[1].bottom) / 2
            #expect(abs(middle - (panelTop + barTop) / 2) <= 16, "세로 가운데가 아니다 \(middle)")
        }
        #expect(!notice.isKey(x: width / 2, y: firstRowY), "안내 판인데 자판 첫 행 키가 보인다")
        // 아래 막대 — '돌아가기' 하나만, 판 가운데에 좁게(모두 지우기가 없다)
        let noticeBar = try #require(barTextSpan(notice, width: width), "안내 판 아래에 '돌아가기'가 없다")
        #expect(abs((noticeBar.min + noticeBar.max) / 2 - width / 2) <= 3, "'돌아가기'가 가운데가 아니다 \(noticeBar)")
        #expect(noticeBar.max - noticeBar.min < 80, "막대 글자가 넓다 — '모두 지우기'가 그려졌나 \(noticeBar)")

        // 같은 항목으로 기록 판은 '모두 지우기'를 함께 그려 막대 글자가 넓다 — 위 「좁다」가 띠를 잘못 잡아 늘 통과하는 것이 아님을 보인다
        let history = try render(width: width, placement: placement, clipboardPanel: .history, clipboardEntries: entries)
        let historyBar = try #require(barTextSpan(history, width: width), "기록 판 막대 글자가 없다 — 띠 위치를 다시 보라")
        #expect(historyBar.max - historyBar.min > 120, "기록 판에 '모두 지우기'가 없다 \(historyBar)")
        #expect(panelTextLines(history, width: width).isEmpty, "기록 판(항목 있음)에 안내 줄이 그려졌다")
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

    @Test("★ 가운데 아이콘은 키보드 양옆에 안쪽 삼각형 — 지금 오른쪽(다음 = 가운데)이면 그려지고, 한 손 기호보다 넓다")
    func middleIconHasInwardArrows() throws {
        let width: CGFloat = 402
        // 버튼은 다음 위치를 그린다 — 오른쪽이면 가운데 아이콘, 가운데면 왼쪽 한 손 기호
        let nextMiddle = try render(width: width, placement: KeypadPlacement(position: .right, kind: .phonePortrait, keypadWidth: 320),
                                    tools: [.oneHanded])
        let nextLeft = try render(width: width, placement: KeypadPlacement(position: .middle, kind: .phonePortrait, keypadWidth: nil),
                                  tools: [.oneHanded])
        let middleSpan = try #require(toolbarInkSpan(nextMiddle, width: width))
        let leftSpan = try #require(toolbarInkSpan(nextLeft, width: width))
        #expect(middleSpan.max - middleSpan.min > leftSpan.max - leftSpan.min + 8,
                "가운데 \(middleSpan) / 왼쪽 \(leftSpan)")
        // 가운데 정렬은 그대로 — 두 아이콘의 가운데가 같은 자리
        #expect(abs((middleSpan.min + middleSpan.max) - (leftSpan.min + leftSpan.max)) / 2 <= 1.5)
    }

    /// 툴바 아래쪽 가운데(예전 페이지 점 자리 — 2026-12-07 그림자로 바꾸며 뺐다)에 잉크가 있는가
    private func hasPageDots(_ image: Rendered, width: CGFloat) -> Bool {
        let bottom = KeyboardRootView.toolbarHeight
        return stride(from: bottom - 9, through: bottom - 2, by: 0.5).contains { y in
            stride(from: width / 2 - 12, through: width / 2 + 12, by: 0.5).contains { image.isInk(x: $0, y: y) }
        }
    }

    /// 툴바 위쪽(아이콘 위, y 4~9) 한 띠에서 글자 색(시험 테마는 파랑, 배경은 검정) 그림자의 가장 진한 값
    private func edgeTint(_ image: Rendered, from x0: CGFloat, to x1: CGFloat) -> UInt8 {
        var strongest: UInt8 = 0
        for y in stride(from: CGFloat(4), through: 9, by: 1) {
            for x in stride(from: x0, to: x1, by: 0.5) { strongest = max(strongest, image.rgb(x: x, y: y).b) }
        }
        return strongest
    }

    @Test("★ 두 페이지면 다른 페이지가 있는 쪽 가장자리에 그림자 — 1페이지는 오른쪽, 2페이지는 왼쪽, 한 페이지면 없음, 점은 없다")
    func edgeShadowTowardOtherPage() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let pages = [page([.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss]), page([.oneHanded])]
        let threshold: UInt8 = 12

        let first = try render(width: width, placement: placement, pages: pages, toolPage: 0)
        #expect(edgeTint(first, from: width - 30, to: width) > threshold, "1페이지인데 오른쪽 그림자가 없다")
        #expect(edgeTint(first, from: 0, to: 30) <= 2, "1페이지인데 왼쪽에 그림자")
        // 가장 진한 끝이 화면 끝에 닿는다 — 툴바 좌우 여백 앞에서 끊기면 그 자리에 선이 생긴다(2026-12-07 렌더 확인)
        #expect(edgeTint(first, from: width - 1.5, to: width) > threshold, "그림자가 화면 오른쪽 끝에 닿지 않는다")
        #expect(!hasPageDots(first, width: width), "페이지 점은 뺐다")

        let second = try render(width: width, placement: placement, pages: pages, toolPage: 1)
        #expect(edgeTint(second, from: 0, to: 30) > threshold, "2페이지인데 왼쪽 그림자가 없다")
        #expect(edgeTint(second, from: 0, to: 1.5) > threshold, "그림자가 화면 왼쪽 끝에 닿지 않는다")
        #expect(edgeTint(second, from: width - 30, to: width) <= 2, "2페이지인데 오른쪽에 그림자")

        let one = try render(width: width, placement: placement, pages: [pages[0]])
        #expect(edgeTint(one, from: 0, to: 30) <= 2 && edgeTint(one, from: width - 30, to: width) <= 2,
                "한 페이지인데 그림자가 있다")
    }

    /// 한 페이지 줄(툴바 좌우 여백 안, 6칸 고르게)에서 `index`번 칸의 가운데 x — 그리는 쪽과 같은 수(여백·간격)로 낸다
    private func slotCenterX(_ index: Int, width: CGFloat) -> CGFloat {
        let inset = KeyboardRootView.toolbarHorizontalPadding
        let spacing = KeyboardMetrics.toolButtonSpacing
        let count = CGFloat(ToolbarSlots.slotsPerPage)
        let cell = (width - inset * 2 - spacing * (count - 1)) / count
        return inset + CGFloat(index) * (cell + spacing) + cell / 2
    }

    @Test("★ 고정 칸 — 빈칸이 있어도 도구는 자기 칸 자리에 그려진다(가운데로 모이지 않는다)", arguments: [0, 3, 5])
    func toolDrawnAtItsSlot(index: Int) throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        var slots = page([])
        slots[index] = .emoji   // 좌우 대칭 아이콘 — 커서 화살표는 잉크가 한쪽으로 쏠려 가운데를 재기 어렵다
        let image = try render(width: width, placement: placement, pages: [slots])
        let span = try #require(toolbarInkSpan(image, width: width))
        #expect(abs((span.min + span.max) / 2 - slotCenterX(index, width: width)) <= 3,
                "\(index)번 칸 가운데 \(slotCenterX(index, width: width)) / 그린 자리 \(span)")
    }

    @Test("★ 두 페이지는 지금 페이지 번호대로 그린다 — 0이면 1페이지만, 1이면 2페이지만")
    func twoPagesDrawCurrentPageOnly() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        // 1페이지는 첫 칸(왼쪽 끝)에만, 2페이지는 끝 칸(오른쪽 끝)에만 도구가 있다
        let pages = [page([.cursorLeft]), page([nil, nil, nil, nil, nil, .oneHanded])]
        let first = try render(width: width, placement: placement, pages: pages, toolPage: 0)
        let firstSpan = try #require(toolbarInkSpan(first, width: width))
        #expect(firstSpan.max < width / 2, "1페이지인데 오른쪽에 잉크 \(firstSpan)")

        let second = try render(width: width, placement: placement, pages: pages, toolPage: 1)
        let secondSpan = try #require(toolbarInkSpan(second, width: width))
        #expect(secondSpan.min > width / 2, "2페이지인데 왼쪽에 잉크 \(secondSpan)")
    }

    @Test("페이지 번호가 범위 밖이면 마지막 페이지 — 페이지 수가 줄어도 빈 화면이 아니다")
    func outOfRangePageClamps() throws {
        let width: CGFloat = 375
        let placement = KeypadPlacement(position: .full, kind: .phonePortrait, keypadWidth: nil)
        let image = try render(width: width, placement: placement,
                               pages: [page([.cursorLeft]), page([nil, nil, nil, nil, nil, .oneHanded])], toolPage: 5)
        let span = try #require(toolbarInkSpan(image, width: width))
        #expect(span.min > width / 2)
    }

    @Test("넓은 화면 키패드 폭은 KeyboardUI 아이폰 기준 폭과 같은 수다 — 두 상수가 갈라지지 않게")
    func wideKeypadWidthMatchesPhoneReference() {
        #expect(CGFloat(KeypadPlacementRule.wideScreenKeypadWidth) == KeyboardMetrics.phoneReferenceWidth)
    }
}

@Suite("툴바 「한 손 키보드」 아이콘·VoiceOver 값 (14-4절)")
struct OneHandedToolIconTests {

    @Test("위치마다의 모양 — 왼쪽·오른쪽 한 손 기호, 가운데는 안쪽 삼각형 + 키보드, 끔은 키보드")
    func glyphs() {
        #expect(OneHandedToolIcon.glyph(for: .left) == .symbol("keyboard.onehanded.left"))
        #expect(OneHandedToolIcon.glyph(for: .right) == .symbol("keyboard.onehanded.right"))
        #expect(OneHandedToolIcon.glyph(for: .middle) == .keyboardBetweenInwardArrows)
        #expect(OneHandedToolIcon.glyph(for: .full) == .symbol("keyboard"))
    }

    @Test("★ 버튼은 누르면 갈 **다음 위치**를 그린다 — 왼쪽이면 오른쪽, 오른쪽이면 가운데, 가운데·끔이면 왼쪽(사장님 결정 2026-12-07)")
    func buttonShowsNextPosition() {
        #expect(OneHandedToolIcon.buttonGlyph(current: .left) == .symbol("keyboard.onehanded.right"))
        #expect(OneHandedToolIcon.buttonGlyph(current: .right) == .keyboardBetweenInwardArrows)
        #expect(OneHandedToolIcon.buttonGlyph(current: .middle) == .symbol("keyboard.onehanded.left"))
        #expect(OneHandedToolIcon.buttonGlyph(current: .full) == .symbol("keyboard.onehanded.left"))
        for position in KeypadPosition.allCases {
            #expect(OneHandedToolIcon.buttonGlyph(current: position) == OneHandedToolIcon.glyph(for: position.cycled))
        }
    }

    @Test("VoiceOver 힌트는 누르면 갈 위치를 말한다")
    func hintsNameNextPosition() {
        #expect(OneHandedToolIcon.accessibilityHint(current: .left) == "누르면 오른쪽으로 옮겨요")
        #expect(OneHandedToolIcon.accessibilityHint(current: .right) == "누르면 가운데로 옮겨요")
        #expect(OneHandedToolIcon.accessibilityHint(current: .middle) == "누르면 왼쪽으로 옮겨요")
        #expect(OneHandedToolIcon.accessibilityHint(current: .full) == "누르면 왼쪽으로 옮겨요")
    }

    @Test("★ 빈자리의 바로 가는 버튼(가운데·왼쪽·오른쪽) VoiceOver 힌트 — 갈 위치를 말하고, 화면 문구 금지 문자가 없다(2026-12-11)")
    func directButtonHints() {
        #expect(OneHandedToolIcon.moveHint(to: .middle) == "누르면 가운데로 옮겨요")
        #expect(OneHandedToolIcon.moveHint(to: .left) == "누르면 왼쪽으로 옮겨요")
        #expect(OneHandedToolIcon.moveHint(to: .right) == "누르면 오른쪽으로 옮겨요")
        let forbidden = Set("「」『』“”‘’·・—–…•※×▶◀⌫⏎⇧〜～")
        for position in KeypadPosition.allCases {
            #expect(!OneHandedToolIcon.moveHint(to: position).contains { forbidden.contains($0) })
        }
    }

    @Test("★ 빈자리 버튼 VoiceOver 이름 — 바로 가는 버튼은 갈 곳을 붙이고, 지금 버튼은 '한 손 키보드' 그대로(2026-12-11 사장님 결정)")
    func sideButtonNames() {
        #expect(OneHandedToolIcon.sideButtonName == "한 손 키보드")
        #expect(OneHandedToolIcon.moveButtonName(to: .middle) == "한 손 키보드 가운데로")
        #expect(OneHandedToolIcon.moveButtonName(to: .left) == "한 손 키보드 왼쪽으로")
        #expect(OneHandedToolIcon.moveButtonName(to: .right) == "한 손 키보드 오른쪽으로")
        let forbidden = Set("「」『』“”‘’·・—–…•※×▶◀⌫⏎⇧〜～")
        for position in KeypadPosition.allCases {
            #expect(!OneHandedToolIcon.moveButtonName(to: position).contains { forbidden.contains($0) })
        }
        #expect(!OneHandedToolIcon.sideButtonName.contains { forbidden.contains($0) })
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
