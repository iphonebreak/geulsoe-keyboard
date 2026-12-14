import SwiftUI
import Testing
import KeyboardCore
import TadakDomain
@testable import KeyboardUI

// v1.5.0 이모지 칩 「+n」과 고르는 패널 — PDR `docs/v1.5.0/design-reviews/emoji-chip-alternatives.md`

private let row = WordSuggestionCandidate.row(words: ["자동차는"], emoji: "🚗", sourceWord: "자동차", alternativeCount: 4)

@Suite("이모지 칩 — 「+n」 글자")
struct EmojiChipBadgeTests {

    @Test("「+n」은 이모지만 있는 칩에만, 혼합 칩·단어 칩엔 없다(결정 1)")
    func badgeOnlyOnEmojiOnlyChip() {
        #expect(EmojiWordChipFace.badge(for: row[2]) == " +4")
        #expect(EmojiWordChipFace.badge(for: row[1]) == "")
        #expect(EmojiWordChipFace.badge(for: row[0]) == "")
    }

    @Test("다른 후보가 없으면 빈 글자(자리 0)")
    func noBadgeWithoutAlternatives() {
        let single = WordSuggestionCandidate.row(words: [], emoji: "🍎", sourceWord: "사과", alternativeCount: 0)
        #expect(EmojiWordChipFace.badge(for: single[1]) == "")
    }

    @Test("패널 머리줄 — 치던 단어와 칸 수")
    func panelHeader() throws {
        let panel = try #require(EmojiAlternativesGate.panel(pressed: row[2], bundle: ["🚕", "🚗", "🚘", "🛻", "🛞"]))
        #expect(EmojiAlternativesPanelView.header(for: panel) == "'자동차' 이모지 5개")
    }
}

@MainActor
@Suite("이모지 칩 — 그린 화면")
struct EmojiChipRenderTests {

    private let spec = ThemeSpec(
        id: "emoji-chip-probe", displayName: "emoji-chip-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000",
                     functionKey: "#00FF00", keyText: "#FFFF00", accent: "#FFFF00"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#C00000",
                    functionKey: "#00C000", keyText: "#FFFF00", accent: "#FFFF00"))
    private var theme: ResolvedTheme { ResolvedTheme(spec: spec, appearance: .light, systemColorScheme: .light) }
    private let scale: CGFloat = 2

    private struct Rendered {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        func nearlyEquals(_ other: Rendered, tolerance: Int = 4) -> Bool {
            guard width == other.width, height == other.height else { return false }
            return zip(pixels, other.pixels).allSatisfy { abs(Int($0) - Int($1)) <= tolerance }
        }
    }

    private func render(_ view: some View) throws -> Rendered {
        let renderer = ImageRenderer(content: view.background(Color.black))
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    /// 1.4.0 이모지 칩 글자 그대로(`Button(candidate.insertionText)`의 라벨과 같은 수식어) — 「자리 0」의 기준
    private func legacyLabel(_ candidate: WordSuggestionCandidate) -> some View {
        Text(verbatim: candidate.insertionText)
            .font(.system(size: 17))
            .foregroundStyle(theme.keyText)
            .lineLimit(1)
            .minimumScaleFactor(KeyboardMetrics.wordChipMinimumScale)
            .padding(.horizontal, 4)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
    }

    @Test("자리 0 — 다른 후보가 없는 칩·혼합 칩은 1.4.0 칩 글자와 같은 그림이다", arguments: [0, 1])
    func unchangedWithoutBadge(index: Int) throws {
        let single = WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "자동차", alternativeCount: 0)
        let mixedWithCount = row[1]
        let candidate = index == 0 ? single[1] : mixedWithCount
        // 같은 렌더러 상태에서 비교하려고 기준을 한 번 데운다(`SnippetChipRenderTests` 렌더 흔들림 주석)
        _ = try render(legacyLabel(candidate).frame(width: 90))
        let legacy = try render(legacyLabel(candidate).frame(width: 90))
        let face = try render(EmojiWordChipFace(candidate: candidate, theme: theme, padding: 4).frame(width: 90))
        #expect(face.nearlyEquals(legacy))
    }

    @Test("「+n」이 붙으면 그림이 바뀐다 — 보이는 이모지 뒤에 더 그린다")
    func badgeChangesDrawing() throws {
        let plain = WordSuggestionCandidate.row(words: [], emoji: "🚗", sourceWord: "자동차", alternativeCount: 0)[1]
        _ = try render(EmojiWordChipFace(candidate: plain, theme: theme, padding: 4).fixedSize())
        let without = try render(EmojiWordChipFace(candidate: plain, theme: theme, padding: 4).fixedSize())
        let with = try render(EmojiWordChipFace(candidate: row[2], theme: theme, padding: 4).fixedSize())
        #expect(with.width > without.width)
    }

    @Test("구조 불변 — 표면 뷰 타입이 「+n」·눌림·무장과 무관하고 조건 분기가 없다")
    func faceHasNoConditionalSubtree() {
        let faces = [
            EmojiWordChipFace(candidate: row[1], theme: theme, padding: 4),
            EmojiWordChipFace(candidate: row[2], theme: theme, padding: 4, isPressed: true, isArmed: true)
        ]
        let types = faces.map { String(reflecting: type(of: $0.body)) }
        #expect(types[0] == types[1])
        for forbidden in ["_ConditionalContent", "Swift.Optional<SwiftUI.", "AnyView", "ForEach"] {
            #expect(!types[0].contains(forbidden), "\(forbidden) — \(types[0])")
        }
        #expect(types[0].contains("_OverlayModifier") && types[0].contains("_OpacityEffect"), "\(types[0])")
    }
}
