import SwiftUI
import Testing
import TadakDomain
import KeyboardCore
@testable import KeyboardUI

// 긴 제목 채움글 칩(v1.6.0) — 어떤 제목이어도 칩은 주어진 폭 안, ✕는 제자리. 본문 미리보기가 먼저 사라지고 그다음 제목이 말줄임,
// 「+n」은 늘 온전하다. 화면에 다 들어가던 칩은 **그림까지** 전과 같다(옛 `HStack` 칩을 여기 남겨 대조한다).
// 문제 기록: `docs/v1.6.0/release/research-pack-search-inside.md` 「이 일과 별개로 찾은 기존 문제」.

@Suite("채움글 칩 한 줄 나누기 — 폭 계산")
struct SnippetChipRowLayoutPlanTests {

    /// - Parameter body: 본문 첫 줄 전체 폭 — 기본은 늘 잘리는 긴 본문. 잘리면 10pt씩 끊어져 자리보다 좁게 그려진다
    private func plan(_ available: CGFloat?, body: CGFloat = 500) -> SnippetChipRowLayout.Plan {
        SnippetChipRowLayout.plan(available: available, titleWidth: 100, badgeWidth: 20) { room in
            guard let room, room < body else { return body }
            return (room / 10).rounded(.down) * 10
        }
    }

    @Test("제한이 없거나 넉넉하면 제목(「+n」 포함) 한 노드 전부 + 남는 자리는 본문")
    func roomy() {
        #expect(plan(nil) == .init(title: 100, badge: 0, preview: .ideal))
        #expect(plan(.infinity) == .init(title: 100, badge: 0, preview: .ideal))
        #expect(plan(150) == .init(title: 100, badge: 0, preview: .width(44)))
        #expect(plan(106, body: 0) == .init(title: 100, badge: 0, preview: .width(0)), "본문이 비어도 앞 간격은 그대로")
    }

    @Test("본문이 글자 둘과 말줄임표만큼도 못 보이면 감춘다 — 앞 간격도 없다")
    func fragmentIsHidden() {
        #expect(SnippetChipRowLayout.minimumCutPreviewWidth == 30)
        #expect(plan(144) == .init(title: 100, badge: 0, preview: .width(38)))
        #expect(plan(136) == .init(title: 100, badge: 0, preview: .width(30)), "칩이 낸 폭(100+6+30)을 다시 제안해도 답이 같다")
        #expect(plan(135.9) == .init(title: 100, badge: 0, preview: .hidden), "자리 29.9에는 20만 그려진다")
        #expect(plan(109) == .init(title: 100, badge: 0, preview: .hidden))
        #expect(plan(106) == .init(title: 100, badge: 0, preview: .hidden))
    }

    @Test("짧은 본문은 온전히 들어가면 자리가 좁아도 보인다")
    func shortPreviewStays() {
        #expect(plan(118, body: 12) == .init(title: 100, badge: 0, preview: .width(12)))
        #expect(plan(117.9, body: 12).preview == .hidden)
    }

    @Test("본문 자리가 없으면 본문만 사라진다 — 제목은 아직 그대로")
    func previewGoesFirst() {
        #expect(plan(105.999, body: 0) == .init(title: 100, badge: 0, preview: .width(0)), "소수 오차로 앞 간격까지 없애지 않는다 · 음수 폭을 내지 않는다")
        #expect(plan(105.9, body: 0) == .init(title: 100, badge: 0, preview: .hidden))
        #expect(plan(100) == .init(title: 100, badge: 0, preview: .hidden))
        #expect(plan(99.999) == .init(title: 100, badge: 0, preview: .hidden), "더하고 빼며 생긴 소수 오차로 자르지 않는다")
    }

    @Test("제목도 안 들어가면 「+n」 몫을 먼저 떼고 제목을 줄인다")
    func titleTruncates() {
        #expect(plan(99) == .init(title: 79, badge: 20, preview: .hidden))
        #expect(plan(30) == .init(title: 10, badge: 20, preview: .hidden))
        #expect(plan(5) == .init(title: 0, badge: 20, preview: .hidden), "음수 폭을 내지 않는다")
    }
}

@MainActor
@Suite("긴 제목 채움글 칩 — 그린 화면")
struct SnippetChipWidthRenderTests {

    /// 배경 검정 · 문자 키 빨강 · 글자 노랑
    private let spec = ThemeSpec(
        id: "chip-width", displayName: "chip-width",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                     functionKey: "#00FF00", keyText: "#FFFF00", accent: "#FFFF00"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                    functionKey: "#00FF00", keyText: "#FFFF00", accent: "#FFFF00"))
    private var theme: ResolvedTheme { ResolvedTheme(spec: spec, appearance: .light, systemColorScheme: .light) }
    private let scale: CGFloat = 2

    private struct Rendered {
        let pixels: [UInt8]
        let width: Int
        let height: Int
        func channel(_ c: Int, _ x: Int, _ y: Int) -> Int { Int(pixels[(y * width + x) * 4 + c]) }
        /// 칩이나 글자가 칠해진 세로줄의 왼쪽·오른쪽 끝(px)
        func inkSpan(in xs: Range<Int>, rows: Range<Int>) -> ClosedRange<Int>? {
            let hits = xs.filter { x in rows.contains { channel(0, x, $0) > 64 } }
            guard let lo = hits.first, let hi = hits.last else { return nil }
            return lo...hi
        }
        /// 렌더 흔들림(±1)만 봐주는 같은 그림 비교(`SnippetChipTests`의 `nearlyEquals`와 같은 문턱)
        func nearlyEquals(_ other: Rendered) -> Bool {
            guard width == other.width, height == other.height else { return false }
            return pixels == other.pixels
                || zip(pixels, other.pixels).allSatisfy { abs(Int($0) - Int($1)) <= 4 }
        }
        /// 글자(노랑 — 칩 빨강에는 없는 초록 성분)의 양과 오른쪽 끝(px)
        func glyphs(in xs: Range<Int>) -> (amount: Int, right: Int) {
            var amount = 0, right = 0
            for x in xs {
                for y in 0..<height where channel(1, x, y) > 32 {
                    amount += channel(1, x, y)
                    right = max(right, x)
                }
            }
            return (amount, right)
        }
        /// 글자가 칠해진 가로줄의 위·아래 끝(px)
        func glyphRows(in xs: Range<Int>) -> ClosedRange<Int>? {
            let hits = (0..<height).filter { y in xs.contains { channel(1, $0, y) > 32 } }
            guard let top = hits.first, let bottom = hits.last else { return nil }
            return top...bottom
        }
    }

    private func render(_ view: some View, proposedWidth: CGFloat? = nil, scale: CGFloat? = nil) throws -> Rendered {
        let renderer = ImageRenderer(content: view.background(Color.black))
        renderer.scale = scale ?? self.scale
        if let proposedWidth { renderer.proposedSize = ProposedViewSize(width: proposedWidth, height: nil) }
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    nonisolated private static func title(_ length: Int) -> String {
        String(String(repeating: "사랑의 하늘 아버지 은혜로다 ", count: 6).prefix(length))
    }

    private func suggestion(_ title: String, count: Int = 0, body: String = "새해 복 많이 받으세요 올해도 건강하세요") -> SnippetSuggestion {
        SnippetSuggestion(trigger: "사랑", title: title, body: body, alternativeCount: count)
    }

    /// **v1.5.0 칩 겉모양 그대로** — 제목이 절대 줄지 않던 `HStack`. 들어가던 칩이 안 바뀌었는지의 기준
    private func legacyFace(_ suggestion: SnippetSuggestion) -> some View {
        HStack(spacing: 6) {
            SnippetChipTitle.text(title: suggestion.title, alternativeCount: suggestion.alternativeCount, theme: theme)
                .lineLimit(1)
                .fixedSize()
            Text(SnippetChipTitle.previewLine(suggestion.body))
                .font(.system(size: 14))
                .foregroundStyle(theme.keyText)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(theme.characterKey, in: Capsule())
    }

    /// 옛 칩에서 본문이 글자 둘도 못 되는 조각으로 잘려 있었나 — v1.6.0에서 일부러 감추는 칩(`previewNeverShowsFragment`)
    private func showsFragment(_ old: Rendered, of chip: SnippetSuggestion, scale: CGFloat? = nil) throws -> Bool {
        let scale = scale ?? self.scale
        let whole = try render(legacyFace(chip), scale: scale)
        guard old.width < whole.width else { return false }
        let title = try render(SnippetChipTitle.text(title: chip.title, alternativeCount: chip.alternativeCount, theme: theme).fixedSize(),
                               scale: scale)
        let shown = CGFloat(old.width - title.width) / scale - 24 - SnippetChipRowLayout.spacing
        return shown < SnippetChipRowLayout.minimumCutPreviewWidth
    }

    // MARK: 들어가던 칩은 그대로

    @Test("들어가던 칩은 그림까지 전과 같다 — 제목·「+n」·본문·폭 조합", arguments: [
        "창세기 1:1", "새해 인사", "😊 이모지 제목", "Holy, Holy, Holy", title(15), title(20)
    ], ["", "짧다", "태초에 하나님이 천지를 창조하시니라", "Hello 👨‍👩‍👧 world, long enough body to be cut somewhere"])
    func fittingChipsUnchanged(title: String, body: String) throws {
        var compared = 0
        for count in [0, 1, 41] {
            let chip = suggestion(title, count: count, body: body)
            for width in [nil, 231.5, 287, 352] as [CGFloat?] {
                let old = try render(legacyFace(chip), proposedWidth: width)
                if let width, CGFloat(old.width) / scale > width + 0.5 { continue }   // 전에 넘치던 칩 — 아래 시험 몫
                if try showsFragment(old, of: chip) { continue }                      // 본문이 조각으로 잘리던 칩 — 아래 시험 몫
                let new = try render(SnippetChipFace(suggestion: chip, theme: theme), proposedWidth: width)
                #expect(new.nearlyEquals(old), "+\(count) · 폭 \(width.map { "\($0)" } ?? "제한 없음") — \(old.width)px → \(new.width)px")
                compared += 1
            }
        }
        #expect(compared >= 3, "비교한 그림이 없다")
    }

    /// 3배 화면은 글자 폭이 1/3pt로 올림돼, 폭을 더하고 빼는 사이 본문 자리가 0보다 아주 조금 작아질 수 있다.
    /// 그때 본문 앞 간격(6pt)까지 사라지면 칩이 좁아진다 — 본문이 빈 칩이 딱 이 경우다
    @Test("3배로 그려도 들어가던 칩은 전과 같다 — 본문이 빈 칩 포함", arguments: ["", "짧다"], [0, 1, 99])
    func fittingChipsUnchangedAtTripleScale(body: String, count: Int) throws {
        let source = "주님의 높고 위대하심을 Holy 찬양"
        for length in 1...source.count {
            let chip = suggestion(String(source.prefix(length)), count: count, body: body)
            let old = try render(legacyFace(chip), scale: 3)
            // 제한 없음 · 예전 칩이 딱 맞는 폭
            for width in [nil, CGFloat(old.width) / 3] as [CGFloat?] {
                let new = try render(SnippetChipFace(suggestion: chip, theme: theme), proposedWidth: width, scale: 3)
                let before = try render(legacyFace(chip), proposedWidth: width, scale: 3)
                #expect(new.nearlyEquals(before), "\(length)글자 · 폭 \(width.map { "\($0)" } ?? "제한 없음")")
            }
        }
    }

    // MARK: 넘치던 칩은 폭 안으로

    @Test("어떤 제목이어도 칩은 주어진 폭 안이고, 잘린 칩은 그 폭을 거의 다 쓴다", arguments: [20, 24, 30, 45, 60], [0, 1, 7, 41])
    func longTitleStaysInside(length: Int, count: Int) throws {
        for width in [120, 180, 287, 305, 352] as [CGFloat] {
            let image = try render(SnippetChipFace(suggestion: suggestion(Self.title(length), count: count), theme: theme),
                                   proposedWidth: width)
            let drawn = CGFloat(image.width) / scale
            #expect(drawn <= width + 0.5, "\(length)글자 +\(count) · 폭 \(width) → \(drawn)")
            // 제목이 잘린 칩은 폭을 다 쓰고, 제목은 들어가지만 본문을 감춘 칩은 그만큼(앞 간격 6 + 두 글자가 못 되는 자리) 좁다
            let title = try render(SnippetChipTitle.text(title: Self.title(length), alternativeCount: count, theme: theme).fixedSize())
            let slack: CGFloat = CGFloat(title.width) / scale + 24 > width ? 30 : 50
            #expect(drawn > width - slack, "자리를 버리지 않는다 — \(drawn)")
            #expect(image.height == 62 || image.height == 61, "높이는 그대로 — \(image.height)px")
        }
    }

    /// 「+n」 자리의 글자 양과 오른쪽 끝이 안 잘린 칩과 같다 — 사라지거나 잘리거나 두 번 그려지면 양이 크게 다르다.
    /// (그림 그대로 비교하지 않는다 — 안 잘린 칩에서는 제목에 바로 이어져 글자가 픽셀 사이에 놓일 수 있다)
    @Test("제목이 잘려도 「+n」은 온전하다", arguments: [1, 7, 41], [CGFloat(120), 287, 305, 352])
    func badgeIsNeverCut(count: Int, width: CGFloat) throws {
        let trailing = Int(12 * scale), gap = Int(SnippetChipRowLayout.spacing * scale)
        // 「 +n」의 앞 공백(약 3pt)을 뺀 자리 — 말줄임표와 겹치지 않는다
        let badgeWidth = try render(SnippetChipTitle.badgeText(alternativeCount: count, theme: theme).fixedSize()).width - 4
        let whole = try render(legacyFace(suggestion("짧은 제목", count: count, body: "")))
        let expected = whole.glyphs(in: (whole.width - trailing - gap - badgeWidth)..<(whole.width - trailing - gap))
        let cut = try render(SnippetChipFace(suggestion: suggestion(Self.title(60), count: count), theme: theme), proposedWidth: width)
        let actual = cut.glyphs(in: (cut.width - trailing - badgeWidth)..<(cut.width - trailing))
        #expect(expected.amount > 1000, "전제 — 기준 그림에 「+n」이 있다")
        #expect(abs(actual.amount - expected.amount) * 12 < expected.amount, "글자 양 \(expected.amount) → \(actual.amount)")
        #expect(abs((cut.width - actual.right) - (whole.width - gap - expected.right)) <= 1, "오른쪽 끝")
    }

    /// 「+n」은 잘린 칩에서만 따로 선 노드다 — 제목에 이어 붙어 있을 때와 같은 줄에 서야 한다
    @Test("잘린 칩의 「+n」은 안 잘린 칩과 위아래 자리가 같다", arguments: [1, 7, 99], [CGFloat(2), 3])
    func badgeKeepsItsRows(count: Int, scale: CGFloat) throws {
        let trailing = Int(12 * scale), gap = Int(SnippetChipRowLayout.spacing * scale)
        // 「 +n」의 앞 공백(약 3pt)을 뺀 자리
        let badgeWidth = try render(SnippetChipTitle.badgeText(alternativeCount: count, theme: theme).fixedSize(), scale: scale).width
            - Int(2 * scale)
        for (short, long) in [("사랑의 하늘", Self.title(60)), ("Holy", String(repeating: "Holy gypsy ", count: 8)),
                              ("😊 사랑", String(repeating: "😊 사랑 ", count: 15))] {
            let whole = try render(SnippetChipFace(suggestion: suggestion(short, count: count, body: ""), theme: theme), scale: scale)
            let expected = try #require(
                whole.glyphRows(in: (whole.width - trailing - gap - badgeWidth)..<(whole.width - trailing - gap)))
            for width in [CGFloat(120), 287, 305] {
                let cut = try render(SnippetChipFace(suggestion: suggestion(long, count: count), theme: theme),
                                     proposedWidth: width, scale: scale)
                #expect(cut.height == whole.height)
                let actual = cut.glyphRows(in: (cut.width - trailing - badgeWidth)..<(cut.width - trailing))
                #expect(actual == expected, "\(short) +\(count) · 폭 \(width)")
            }
        }
    }

    @Test("잘린 칩에는 본문이 없다 — 본문이 달라도 같은 그림")
    func previewVanishesBeforeTitleIsCut() throws {
        let a = try render(SnippetChipFace(suggestion: suggestion(Self.title(30), count: 3, body: "본문 하나"), theme: theme), proposedWidth: 305)
        let b = try render(SnippetChipFace(suggestion: suggestion(Self.title(30), count: 3, body: "전혀 다른 긴 본문이 여기에"), theme: theme), proposedWidth: 305)
        #expect(a.nearlyEquals(b))
    }

    /// 제목은 다 들어가고 본문 자리만 좁아지는 폭들 — 옛 칩에서 본문이 온전했거나 두 글자 넘게 보였으면 옛 그림 그대로,
    /// 아니면 제목만 있는 칩이다. 잘린 글자 조각이 남는 폭이 없어야 한다(`verify-se2-first-three-shots/40` 둘째 줄).
    /// 본문이 딱 들어가는 폭 둘레는 촘촘히 본다 — 글자는 잰 폭보다 픽셀 올림만큼 좁아도 온전히 들어간다
    @Test("본문 자리가 좁아지면 조각 없이 제목만 남는다", arguments: ["어느 멋진 날에 부르는 노래", "짧다", "Holy", ""], [CGFloat(2), 3])
    func previewNeverShowsFragment(body: String, scale: CGFloat) throws {
        let chip = suggestion(Self.title(8), count: 7, body: body)
        let titleWidth = CGFloat(try render(
            SnippetChipTitle.text(title: chip.title, alternativeCount: 7, theme: theme).fixedSize(), scale: scale).width) / scale
        let whole = try render(legacyFace(chip), scale: scale)
        let titleOnly = try render(SnippetChipFace(suggestion: chip, theme: theme), proposedWidth: titleWidth + 24, scale: scale)
        let ideal = CGFloat(whole.width) / scale - titleWidth - 24 - SnippetChipRowLayout.spacing
        let rooms = [0, 3, 8, 13, 20, 26, 30, 33, 36, 37, 40, 48]
            + [-0.5, -0.3, -0.2, -0.1, 0].map { ideal + $0 }.filter { $0 >= 0 && $0 < 48 }
        var hidden = 0
        for room in rooms {
            let width = titleWidth + 24 + SnippetChipRowLayout.spacing + room
            let old = try render(legacyFace(chip), proposedWidth: width, scale: scale)
            let new = try render(SnippetChipFace(suggestion: chip, theme: theme), proposedWidth: width, scale: scale)
            if try old.nearlyEquals(whole) || !showsFragment(old, of: chip, scale: scale) {
                #expect(new.nearlyEquals(old), "자리 \(room) — 전과 같아야 한다")
            } else {
                #expect(new.nearlyEquals(titleOnly), "자리 \(room) — 조각이 남았다")
                hidden += 1
            }
        }
        #expect(body.isEmpty ? hidden == 0 : hidden > 0, "감춘 폭 \(hidden)개")
    }

    // MARK: 툴바 — ✕ 제자리

    private func toolbar(width: CGFloat, _ suggestion: SnippetSuggestion) throws -> Rendered {
        let state = KeyboardViewState(layout: .dubeolsik, themeSpec: spec, appearance: .light, keyboardHeight: 216,
                                      showsKeyPreview: false, snippetSuggestion: suggestion)
        return try render(KeyboardRootView(state: state, onEvent: { _ in }, onSnippetTap: { _ in }, onDismissSuggestions: {})
            .frame(width: width).environment(\.colorScheme, .light))
    }

    @Test("툴바 — 제목이 60글자여도 칩은 ✕ 왼쪽에 있고 ✕는 짧은 제목일 때와 같은 자리", arguments: [CGFloat(375), 393, 440], [0, 41])
    func dismissStaysInPlace(width: CGFloat, count: Int) throws {
        let rows = 0..<Int(KeyboardRootView.toolbarHeight * scale)
        let short = try toolbar(width: width, suggestion("새해 인사", count: count))
        // 안쪽 여백 10 · ✕ 30 · 간격 10
        let chipArea = 0..<Int((width - 45) * scale), dismissArea = Int((width - 45) * scale)..<Int(width * scale)
        let dismiss = try #require(short.inkSpan(in: dismissArea, rows: rows))
        for length in [20, 30, 60] {
            let image = try toolbar(width: width, suggestion(Self.title(length), count: count))
            #expect(image.inkSpan(in: dismissArea, rows: rows) == dismiss, "\(length)글자 — ✕ 자리")
            let chip = try #require(image.inkSpan(in: chipArea, rows: rows))
            #expect(chip.lowerBound >= Int(10 * scale) - 1 && chip.upperBound <= Int((width - 50) * scale), "\(length)글자 — 칩 \(chip)")
        }
    }

    // MARK: VoiceOver

    @Test("VoiceOver는 화면에서 잘려도 제목 전체를 읽는다")
    func accessibilityLabelIsWhole() {
        let long = Self.title(60)
        #expect(suggestion(long, count: 3).accessibilityLabel == "채움글 \(long) 붙여넣기")
    }
}
