import SwiftUI
import Testing
import TadakDomain
import KeyboardCore
@testable import KeyboardUI

/// 확대 미리보기 상자의 세로 자리(2026-12-08 사장님 실기 — 숫자 패드 맨 윗줄 '2'의 상자가 키보드 위 경계에서 잘렸다).
///
/// 키보드 익스텐션은 자기 뷰 밖을 그릴 수 없다. 상자는 키 위에 뜨는데, 키 위에 남은 공간(맨 윗줄이면 툴바 46pt)보다
/// 상자가 높으면 윗부분이 잘린다. **크기는 그대로 두고** 모자란 만큼만 내려 상자 윗변이 뷰 위 경계에서 여백을 둔 자리에 오게 한다.
@Suite("확대 미리보기 — 상자 세로 자리")
struct KeyPreviewPlacementTests {

    private let gap = KeyPreviewPlacement.gap
    private let margin = KeyPreviewPlacement.topMargin

    @Test("공간이 충분하면 지금 자리 그대로 — 상자 아래변이 키 윗변에서 간격만큼 위")
    func enoughSpaceKeepsPosition() {
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: 200) == -(52 + gap))
        // 둘째 줄 이하(툴바 46 + 행 48.75 + 행 간격 7)
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: 101.75) == -(52 + gap))
    }

    @Test("공간이 모자라면 모자란 만큼만 내린다 — 상자 윗변이 뷰 위 경계에서 여백 자리")
    func shortSpaceLowersBox() {
        // 아이폰 숫자 패드 맨 윗줄: 상자 높이 = 키 높이 48.75 × 1.07, 위 공간 46(툴바)
        let box = 48.75 * KeyCapView.previewHeightRatio
        let offset = KeyPreviewPlacement.offsetY(boxHeight: box, spaceAbove: 46)
        #expect(offset == -(46 - margin))
        // 키보드 뷰 좌표에서 상자 윗변 = 키 윗변 + 오프셋 = 여백 — 위로 넘지 않는다
        #expect(46 + offset == margin)
        // 두벌식 맨 윗줄(46 × 52 상수)도 위 공간 46 < 52 + 간격이라 내려온다
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: 46) == -(46 - margin))
    }

    @Test("경계값 — 딱 맞으면 그대로, 1pt 모자라면 1pt 내린다")
    func boundary() {
        let exact = 52 + gap + margin
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: exact) == -(52 + gap))
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: exact - 1) == -(52 + gap - 1))
    }

    @Test("위 공간이 여백보다 작거나 음수면 상자를 키 윗변에 둔다 — 키 아래로 내리지는 않는다")
    func noSpaceSitsOnKeyTop() {
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: margin) == 0)
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: 0) == 0)
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 52, spaceAbove: -10) == 0)
    }

    @Test("위치를 모르면(좌표 공간 밖) 지금 자리 그대로")
    func unknownSpaceKeepsPosition() {
        #expect(KeyPreviewPlacement.offsetY(boxHeight: 70, spaceAbove: nil) == -(70 + gap))
    }
}

/// 그린 화면으로 본다 — 툴바 46pt 아래 숫자 패드 맨 윗줄 크기의 키에 미리보기 상자를 띄워 상자가 뷰 위로 넘지 않는지.
///
/// 키캡의 누름 상태는 키캡 안 `@State`라 밖에서 켤 수 없다 — 그래서 키캡이 쓰는 **같은 상자 뷰**(`KeyPreviewBubble`)를
/// 키 자리에 같은 방식(`overlay(alignment: .top)` + 루트 좌표 공간)으로 얹어 그린다.
/// **한계**: macOS SwiftUI 렌더다(`KeypadSideRenderTests`와 같은 한계) — 기기 잘림 자체는 실기 몫이다.
@MainActor
@Suite("확대 미리보기 — 그린 화면에서 상자가 뷰 위로 넘지 않는다")
struct KeyPreviewBubbleRenderTests {

    private let spec = ThemeSpec(
        id: "preview-probe", displayName: "preview-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                     functionKey: "#00FF00", keyText: "#0000FF", accent: "#007AFF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                    functionKey: "#00FF00", keyText: "#0000FF", accent: "#007AFF"))
    private let scale: CGFloat = 2

    /// 툴바(검정 46pt) + 키(녹색 — 기능 키 색으로 칠해 상자(빨강)와 가른다) + 키 위 상자
    private func render(keySize: CGSize, toolbar: CGFloat) throws -> (pixels: [UInt8], width: Int, height: Int) {
        let theme = ResolvedTheme(spec: spec, appearance: .light, systemColorScheme: .light)
        let view = VStack(spacing: 0) {
            Color.black.frame(height: toolbar)
            Color(red: 0, green: 1, blue: 0)
                .frame(width: keySize.width, height: keySize.height)
                .overlay(alignment: .top) {
                    KeyPreviewBubble(label: "2", keySize: keySize, theme: theme)
                }
            Color.black.frame(height: 40)
        }
        .frame(width: 200)
        .background(Color.black)
        .coordinateSpace(.named(KeyPreviewPlacement.rootSpace))
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (pixels, width, height)
    }

    /// 가운데 세로줄에서 상자 색(빨강)이 처음 나오는 y(pt)
    private func firstBoxRow(_ r: (pixels: [UInt8], width: Int, height: Int)) -> CGFloat? {
        let x = r.width / 2
        for y in 0..<r.height {
            let i = (y * r.width + x) * 4
            if r.pixels[i] > 128, r.pixels[i + 1] < 64 { return CGFloat(y) / scale }
        }
        return nil
    }

    @Test("★ 숫자 패드 맨 윗줄(아이폰 393pt 세로) — 상자 윗변이 뷰 위 경계 안, 여백 자리")
    func numberPadTopRowStaysInside() throws {
        let key = CGSize(width: 125, height: 48.75)
        let top = try #require(firstBoxRow(try render(keySize: key, toolbar: 46)))
        #expect(top > 0, "상자가 뷰 맨 위 줄까지 닿으면 그 위는 잘린 것이다")
        #expect(abs(top - KeyPreviewPlacement.topMargin) <= 1)
    }

    @Test("위 공간이 충분하면 상자는 키 위 간격 자리 그대로")
    func roomyKeepsPosition() throws {
        let key = CGSize(width: 125, height: 48.75)
        let box = KeyCapView.previewSize(keySize: key)
        let top = try #require(firstBoxRow(try render(keySize: key, toolbar: 120)))
        #expect(abs(top - (120 - box.height - KeyPreviewPlacement.gap)) <= 1)
    }
}

/// 가로 자리 — 상자가 키보다 넓어 맨 왼쪽·오른쪽 열 키의 상자가 뷰 옆 경계 밖으로 나갔다(숫자 패드 '1'·'3' 약 12pt, 문자 'q'·'p' 약 3pt).
/// 세로와 같은 방식으로 **모자란 만큼만** 안쪽으로 민다.
@Suite("확대 미리보기 — 상자 가로 자리")
struct KeyPreviewHorizontalPlacementTests {

    private let margin = KeyPreviewPlacement.sideMargin

    @Test("양옆 공간이 충분하면 그대로(키 가운데)")
    func enoughRoomKeepsCenter() {
        #expect(KeyPreviewPlacement.offsetX(boxWidth: 155.7, keyWidth: 125.7, roomLeft: 133.7, roomRight: 133.7) == 0)
    }

    @Test("왼쪽 끝 열 — 넘친 만큼 오른쪽으로 민다(상자 왼변 = 여백)")
    func leftEdgePushesRight() {
        // 숫자 패드 '1': 키 왼변 x 3, 넘침 15
        let dx = KeyPreviewPlacement.offsetX(boxWidth: 155.7, keyWidth: 125.7, roomLeft: 3, roomRight: 264.3)
        #expect(abs(dx - (15 + margin - 3)) < 0.0001)
        #expect(abs((3 - 15 + dx) - margin) < 0.0001)
    }

    @Test("오른쪽 끝 열 — 넘친 만큼 왼쪽으로 민다(상자 오른변 = 뷰 폭 − 여백)")
    func rightEdgePushesLeft() {
        let dx = KeyPreviewPlacement.offsetX(boxWidth: 46, keyWidth: 34.2, roomLeft: 355.8, roomRight: 3)
        #expect(abs(dx - -(5.9 + margin - 3)) < 0.0001)
    }

    @Test("경계값 — 딱 맞으면 그대로, 1pt 모자라면 1pt")
    func boundary() {
        #expect(KeyPreviewPlacement.offsetX(boxWidth: 60, keyWidth: 40, roomLeft: 10 + margin, roomRight: 100) == 0)
        #expect(KeyPreviewPlacement.offsetX(boxWidth: 60, keyWidth: 40, roomLeft: 9 + margin, roomRight: 100) == 1)
    }

    @Test("상자가 키보다 좁으면 옆변이 이미 키 안쪽 — 여백 이상 들어와 있으면 그대로")
    func narrowerBoxNeverMoves() {
        // 상자 옆변이 키 옆변에서 5pt 안쪽 = 뷰 경계에서 5pt ≥ 여백 2pt
        #expect(KeyPreviewPlacement.offsetX(boxWidth: 30, keyWidth: 40, roomLeft: 0, roomRight: 0) == 0)
    }

    @Test("뷰가 상자보다 좁으면 왼변을 살린다 — 오른쪽으로만 민다")
    func tooNarrowKeepsLeftEdge() {
        let dx = KeyPreviewPlacement.offsetX(boxWidth: 100, keyWidth: 40, roomLeft: 5, roomRight: 5)
        #expect(dx == 30 + margin - 5)
    }

    @Test("루트 공간을 모르면 그대로")
    func unknownRoomKeepsCenter() {
        #expect(KeyPreviewPlacement.offsetX(boxWidth: 100, keyWidth: 40, roomLeft: nil, roomRight: nil) == 0)
    }
}

/// **실제 루트 뷰**(`KeyboardRootView`)를 그려 본다 — 좌표 공간 연결, 눌린 키가 옆 키 위에 그려지는지, 가장자리 열 상자가 뷰 안인지.
///
/// 누름 상태는 키캡 안 `@State`라 밖에서 켤 수 없다 — 시험 전용 환경값 `keyPreviewPinnedKeyIDForTesting`으로 「이 id의 키가 눌린 것처럼
/// 미리보기를 띄운다」를 켠다(제품 경로는 이 값을 넣지 않는다 — 기본 nil). 키 색은 문자 빨강·기능 초록·글자 파랑, 상자는 문자 키 색(빨강).
/// **한계**: macOS SwiftUI 렌더다 — 기기에서 잘리는 모습·터치는 실기 몫이다.
@MainActor
@Suite("확대 미리보기 — 루트 뷰를 그려 본 상자")
struct KeyPreviewRootRenderTests {

    private let spec = ThemeSpec(
        id: "preview-root-probe", displayName: "preview-root-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                     functionKey: "#00FF00", keyText: "#0000FF", accent: "#007AFF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                    functionKey: "#00FF00", keyText: "#0000FF", accent: "#007AFF"))
    private let scale: CGFloat = 2
    private let width: CGFloat = 393
    private let keyboardHeight: CGFloat = 216

    private struct Rendered {
        let pixels: [UInt8]
        let pixelWidth: Int
        let pixelHeight: Int
        let scale: CGFloat
        func rgb(_ x: CGFloat, _ y: CGFloat) -> (r: UInt8, g: UInt8, b: UInt8) {
            let px = min(pixelWidth - 1, max(0, Int(x * scale))), py = min(pixelHeight - 1, max(0, Int(y * scale)))
            let i = (py * pixelWidth + px) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2])
        }
        func isRed(_ x: CGFloat, _ y: CGFloat) -> Bool { let c = rgb(x, y); return c.r > 160 && c.g < 80 }
        func isGreen(_ x: CGFloat, _ y: CGFloat) -> Bool { let c = rgb(x, y); return c.g > 160 && c.r < 80 }
    }

    private func render(_ layout: LayoutDefinition, pinned: String) throws -> Rendered {
        let state = KeyboardViewState(layout: layout, themeSpec: spec, appearance: .light,
                                      keyboardHeight: keyboardHeight, showsKeyPreview: true)
        let view = KeyboardRootView(state: state, onEvent: { _ in })
            .frame(width: width)
            .background(Color.black)
            .environment(\.colorScheme, .light)
            .environment(\.keyPreviewPinnedKeyIDForTesting, pinned)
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

    /// 열 정렬 자판(키패드·숫자 패드) 첫 행 키의 가로 범위 — `KeyboardMetrics.keyWidths`와 같은 식
    private func keyRange(_ layout: LayoutDefinition, index: Int) -> (minX: CGFloat, maxX: CGFloat) {
        let widths = KeyboardMetrics.keyWidths(row: layout.rows[0], in: layout, totalWidth: width - 6)
        let minX = 3 + widths.prefix(index).reduce(0, +) + KeyboardMetrics.keySpacing * CGFloat(index)
        return (minX, minX + widths[index])
    }

    private let keyTop = KeyboardRootView.toolbarHeight

    @Test("★ 좌표 공간 연결 — 숫자 패드 '2' 상자 윗변이 루트 윗변 아래 여백 자리(뷰 맨 위 줄에 닿지 않음)")
    func rootSpaceConnected() throws {
        let image = try render(.numberPad(.plain), pinned: "np-2")
        let x = (keyRange(.numberPad(.plain), index: 1).minX + keyRange(.numberPad(.plain), index: 1).maxX) / 2
        #expect(!image.isRed(x, 0.25), "상자가 뷰 맨 위까지 닿았다 — 루트 좌표 공간을 못 찾아 예전 자리로 갔다")
        #expect(image.isRed(x, KeyPreviewPlacement.topMargin + 1))
    }

    @Test("★ 눌린 키의 상자가 오른쪽 옆 키 위에 그려진다 — 키패드형 숫자 '3' 상자가 ⌫(초록) 위")
    func pressedKeyDrawsAboveRightNeighbor() throws {
        let layout = LayoutDefinition.keypadNumberPage
        let image = try render(layout, pinned: "kp-3")
        let three = keyRange(layout, index: 2)
        let backspace = keyRange(layout, index: 3)
        let box = KeyCapView.previewSize(keySize: CGSize(width: three.maxX - three.minX, height: 48.75))
        let overflowRight = three.maxX + (box.width - (three.maxX - three.minX)) / 2
        #expect(overflowRight > backspace.minX + 4, "상자가 ⌫ 자리까지 넘쳐야 이 시험이 뜻이 있다")
        // 상자가 내려와 ⌫ 윗부분과 겹치는 띠: 가로 ⌫ 왼변 ~ 상자 오른변, 세로 키 윗변 + 3
        let x = (backspace.minX + overflowRight) / 2
        #expect(image.isGreen(backspace.minX + 30, keyTop + 24), "⌫ 자체는 초록으로 보여야 한다")
        #expect(image.isRed(x, keyTop + 3), "⌫가 상자 위를 덮었다 — 눌린 키가 옆 키보다 위에 그려지지 않았다")
    }

    @Test("★ 맨 왼쪽 열('1') 상자가 뷰 왼쪽 경계 안 — 여백 자리에서 시작한다")
    func leftEdgeColumnStaysInside() throws {
        let image = try render(.numberPad(.plain), pinned: "np-1")
        let y = KeyPreviewPlacement.topMargin + 12   // 툴바 띠(검정) 안, 상자 모서리 둥근 부분(8pt) 아래 — 상자만 칠해진다
        #expect(!image.isRed(0.25, y), "상자가 뷰 왼쪽 끝까지 닿았다 — 밖으로 넘친 것이다")
        let firstRed = stride(from: CGFloat(0), to: 60, by: 0.5).first { image.isRed($0, y) }
        let left = try #require(firstRed)
        #expect(abs(left - KeyPreviewPlacement.sideMargin) <= 1)
    }

    @Test("★ 맨 오른쪽 열('3') 상자가 뷰 오른쪽 경계 안")
    func rightEdgeColumnStaysInside() throws {
        let image = try render(.numberPad(.plain), pinned: "np-3")
        let y = KeyPreviewPlacement.topMargin + 12
        #expect(!image.isRed(width - 0.25, y), "상자가 뷰 오른쪽 끝까지 닿았다 — 밖으로 넘친 것이다")
        let lastRed = stride(from: width, to: width - 60, by: -0.5).first { image.isRed($0, y) }
        let right = try #require(lastRed)
        #expect(abs(right - (width - KeyPreviewPlacement.sideMargin)) <= 1)
    }
}
