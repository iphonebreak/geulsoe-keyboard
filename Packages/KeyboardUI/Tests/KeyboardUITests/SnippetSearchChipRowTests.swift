#if os(macOS)
import AppKit
import KeyboardCore
import SwiftUI
import TadakDomain
import Testing
@testable import KeyboardUI

/// 채움글 찾기 판 위 줄 — 낱말마다 고르는 칩(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩'),
/// 그리고 두 판이 같이 쓰게 묶은 칩 모양(`SearchChip`)이 **옛 그림과 같은지**.
///
/// macOS `ImageRenderer`는 `ScrollView` 안을 그리지 않는다 — 줄 내용(`SnippetSearchFilterChips`)만 따로 그린다.
/// 팔레트: 배경 검정 · 고르지 않은 칩 초록 · 고른 칩 파랑 · 글자 노랑(구분선은 노랑 0.2라 어두운 노랑).
@MainActor
@Suite("채움글 찾기 판 — 낱말 칩과 칩 모양 한 벌")
struct SnippetSearchChipRowTests {

    private static let spec = ThemeSpec(
        id: "snippet-chip-probe", displayName: "snippet-chip-probe",
        light: .init(keyboardBackground: "#000000", characterKey: "#FF0000", functionKey: "#00FF00", keyText: "#FFFF00", accent: "#0000FF"),
        dark: .init(keyboardBackground: "#000000", characterKey: "#C00000", functionKey: "#00C000", keyText: "#FFFF00", accent: "#0000FF"))
    private static let scale: CGFloat = 2

    private func theme(dark: Bool = false) -> ResolvedTheme {
        ResolvedTheme(spec: Self.spec, appearance: dark ? .dark : .light, systemColorScheme: dark ? .dark : .light)
    }

    // MARK: 재료

    private static let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: [
        SnippetEntry(triggers: [], title: "가", body: "나 같은 죄인 살리신"),
        SnippetEntry(triggers: [], title: "나", body: "나 홀로 걷네"),
        SnippetEntry(trigger: "같은글", title: "다", body: "같은 마음으로"),
        SnippetEntry(triggers: [], title: "라", body: "죄인 오라 하시네"),
    ], packs: [:], builtInGroups: []).searchCatalog

    private static func panel(_ tail: String, selected: Bool = false) throws -> SnippetSearchPanel {
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: tail, tailIsTruncated: false,
            hasSelectedText: selected, isHeldAfterInsertion: false) else { throw NotOpened() }
        return panel
    }
    private struct NotOpened: Error {}

    private static func withChips(_ tail: String = "나 같은 죄인") throws -> SnippetSearchPanel {
        let opened = try panel(tail)
        let first = try #require(opened.firstResult)
        return opened.withWordChoices(try #require(SnippetSearchWordChoices.make(tail: tail, isTruncated: false, first: first, catalog: catalog)))
    }

    // MARK: 그리기

    private struct Rendered: Equatable {
        let pixels: [UInt8]
        let width: Int
        let height: Int

        func rgb(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let offset = (y * width + x) * 4
            return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
        }

        /// 조건에 맞는 픽셀이 있는 세로줄들을 이어진 덩어리로 묶는다
        func columns(_ matches: ((r: Int, g: Int, b: Int)) -> Bool) -> [ClosedRange<Int>] {
            var groups: [ClosedRange<Int>] = []
            for x in 0..<width where (0..<height).contains(where: { matches(rgb(x, $0)) }) {
                if let last = groups.last, last.upperBound == x - 1 {
                    groups[groups.count - 1] = last.lowerBound...x
                } else {
                    groups.append(x...x)
                }
            }
            return groups
        }
    }

    private func render(_ view: some View) throws -> Rendered {
        let renderer = ImageRenderer(content: view.fixedSize().background(Color.black))
        renderer.scale = Self.scale
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Rendered(pixels: pixels, width: image.width, height: image.height)
    }

    private func row(_ panel: SnippetSearchPanel, dark: Bool = false) -> SnippetSearchFilterChips {
        SnippetSearchFilterChips(panel: panel, theme: theme(dark: dark), onSelect: { _, _ in }, onWordAction: { _ in })
    }

    private static func isSelected(_ c: (r: Int, g: Int, b: Int)) -> Bool { c.b > 150 && c.r < 60 && c.g < 60 }
    private static func isSeparator(_ c: (r: Int, g: Int, b: Int)) -> Bool { (30...80).contains(c.r) && (30...80).contains(c.g) && c.b < 20 }
    private static func isChip(_ c: (r: Int, g: Int, b: Int)) -> Bool { isSelected(c) || (c.g > 150 && c.r < 60 && c.b < 60) }

    // MARK: 옛 코드 (커밋 17eeaab) — 그림이 바뀌지 않았는지 견줄 자

    /// 옛 `SnippetSearchFilterChips.chip`·`BibleSearchChipRow.bookButton`(두 벌이 같은 코드였다)
    private struct LegacyTextChip: View {
        let label: String
        let isSelected: Bool
        let theme: ResolvedTheme

        var body: some View {
            Button {} label: {
                Text(label)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? theme.keyboardBackground : theme.keyText)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(isSelected ? theme.accent : theme.functionKey, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    /// 옛 `BibleSearchChipRow.wordChip`(이번 묶기 전)
    private struct LegacyWordChip: View {
        let name: String
        let count: String
        let isSelected: Bool
        let theme: ResolvedTheme

        var body: some View {
            Button {} label: {
                WidthCap(maxWidth: 160 - 20) {
                    HStack(spacing: 0) {
                        Text(name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(count)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? theme.keyboardBackground : theme.keyText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? theme.accent : theme.functionKey, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    /// 옛 `SnippetSearchFilterChips`의 줄(다시 찾기 칩이 없을 때) — 굵은 찾은 말 + 구분선 + 고르기 칩, 훑어보기는 고르기 칩만
    private struct LegacyFilterRow: View {
        let panel: SnippetSearchPanel
        let theme: ResolvedTheme

        var body: some View {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    if let query = panel.query {
                        SnippetSearchQueryLabel(query: query, theme: theme)
                        Rectangle()
                            .fill(theme.backdropText.opacity(0.2))
                            .frame(width: 1, height: 16)
                    }
                    ForEach(panel.filters) { filter in
                        LegacyTextChip(label: filter.chipLabel, isSelected: filter.scope == panel.selected, theme: theme)
                    }
                }
            }
        }
    }

    // MARK: 칩 모양 한 벌 — 옛 그림과 같다

    @Test("글 칩 — 책·종류·묶음 칩이 옛 두 벌과 픽셀까지 같다",
          arguments: ["전체(357)", "단축어, 제목(42)", "창세기 999+", "내 채움글(2)"], [false, true])
    func textChipSamePicture(label: String, selected: Bool) throws {
        for dark in [false, true] {
            let new = try render(SearchChip(label: .text(label), isSelected: selected, theme: theme(dark: dark), action: {}))
            let old = try render(LegacyTextChip(label: label, isSelected: selected, theme: theme(dark: dark)))
            #expect(new == old, "\(label) \(selected) \(dark)")
        }
    }

    @Test("낱말 칩 — 구절 찾기 낱말 칩의 옛 그림과 픽셀까지 같다(긴 이름 말줄임 포함)",
          arguments: [("포도주", "(181)"), ("사람", " 999+"), (String(repeating: "가나다라 ", count: 9) + "예수", "(5)")], [false, true])
    func wordChipSamePicture(parts: (String, String), selected: Bool) throws {
        let new = try render(SearchChip(label: .named(name: parts.0, count: parts.1, maxWidth: 160), isSelected: selected, theme: theme(), action: {}))
        let old = try render(LegacyWordChip(name: parts.0, count: parts.1, isSelected: selected, theme: theme()))
        #expect(new == old)
    }

    @Test("★ 칩이 없는 판은 지금 그림과 같다 — 한 낱말 목록, 칩을 세기 전의 여러 낱말 목록(다시 찾기 칩 없음), 훑어보기",
          arguments: ["죄인", "나 같은 죄인", ""], [false, true])
    func noChipsSamePicture(tail: String, dark: Bool) throws {
        let panel = try Self.panel(tail)
        #expect(panel.wordChoices == nil)
        for scoped in [panel, panel.selecting(panel.filters.last?.scope ?? .all)] {
            let new = try render(row(scoped, dark: dark))
            let old = try render(LegacyFilterRow(panel: scoped, theme: theme(dark: dark)))
            #expect(new == old, "'\(tail)'")
        }
    }

    // MARK: 낱말 칩

    @Test("접힌 낱말 칩 하나가 구분선 앞, 종류 칩이 뒤 — 접힌 칩과 '전체'가 골라져 있고 굵은 찾은 말 글자는 없다")
    func order() throws {
        let image = try render(row(try Self.withChips()))
        let separator = try #require(image.columns(Self.isSeparator).first)
        let selected = image.columns(Self.isSelected)
        #expect(selected.count == 2)
        #expect(selected[0].upperBound < separator.lowerBound, "처음 칩이 구분선 앞")
        #expect(selected[1].lowerBound > separator.upperBound, "'전체'가 구분선 뒤")
        let chips = image.columns(Self.isChip)
        #expect(chips.filter { $0.upperBound < separator.lowerBound }.count == 1, "낱말 칩 넷이 접힌 칩 하나로")
        #expect(chips.filter { $0.lowerBound > separator.upperBound }.count == 2, "전체, 내용 — 처음 찾은 말은 첫 항목의 내용에서만 나온다")
        #expect(chips.first?.lowerBound ?? .max <= 2, "맨 앞이 칩이다 — 굵은 글자가 아니다")
        #expect(CGFloat(image.height) / Self.scale <= 34, "줄 높이 34 안")
        #expect(image.columns(Self.isSeparator).count == 1, "다시 찾기 칩 앞 구분선은 없다")
    }

    @Test("낱말을 고르면 접힌 칩이 그 낱말로 바뀌고(여전히 하나), 종류 칩은 그 낱말의 수로 바뀐다")
    func choosingChangesFoldedChip() throws {
        let panel = try Self.withChips()
        let first = try render(row(panel))
        let chosen = try render(row(try #require(panel.choosingWord(2))))
        let separator = try #require(chosen.columns(Self.isSeparator).first)
        #expect(chosen.columns(Self.isChip).filter { $0.upperBound < separator.lowerBound }.count == 1)
        #expect(chosen.columns(Self.isSelected)[0] != first.columns(Self.isSelected)[0], "'나 같은 죄인' → '같은'으로 칩 폭이 바뀌었다")
        #expect(chosen != first)
    }

    @Test("처음 찾은 말이 길면 접힌 칩은 화살표까지 140pt에서 이름 끝을 줄이고 수는 남긴다")
    func longFirstChip() throws {
        let long = String(repeating: "가나다라 ", count: 6) + "죄인"
        let catalog = SnippetSourceComposer.compose(order: [.userSnippets], userEntries: [
            SnippetEntry(triggers: [], title: "긴", body: long + " 끝"), SnippetEntry(triggers: [], title: "짧은", body: "가나다라 하나"),
        ], packs: [:], builtInGroups: []).searchCatalog
        guard case .open(let opened) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: long, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false), let first = opened.firstResult else { throw NotOpened() }
        let choices = try #require(SnippetSearchWordChoices.make(tail: long, isTruncated: false, first: first, catalog: catalog))
        let image = try render(row(opened.withWordChoices(choices)))
        let box = try #require(image.columns(Self.isSelected).first)
        #expect(CGFloat(box.count) / Self.scale <= SearchWordFoldedChip.maxWidth + 0.5)
        #expect(CGFloat(box.count) / Self.scale >= SearchWordFoldedChip.maxWidth - 16, "넘쳐서 상한 가까이 찼다(말줄임 뒤 내용 폭에 맞춘다)")
        #expect(SnippetSearchFilterChips.wordChipParts(choices.chips[0]).count == "(1)", "수는 따로 그려 자르지 않는다")
    }

    @Test("칩 글자 — 이름과 괄호 수(고르기 칩과 같은 `SnippetSearchText.chip` 모양)")
    func chipText() throws {
        let chips = try #require(try Self.withChips().wordChoices).chips
        #expect(chips.map { SnippetSearchFilterChips.wordChipParts($0).name + SnippetSearchFilterChips.wordChipParts($0).count }
                == chips.map { SnippetSearchText.chip(name: $0.word, count: $0.count) })
        #expect(chips.map(\.word) == ["나 같은 죄인", "나", "같은", "죄인"])
    }

    @Test("두 판이 같은 낱말 칩 그림 글자를 낸다 — 이름, 수, 고른 번호, 펼쳤나, VoiceOver 값")
    func items() throws {
        let panel = try Self.withChips()
        let choices = try #require(panel.wordChoices)
        let items = SnippetSearchFilterChips.items(choices)
        #expect(items.chips.map { $0.name + $0.count } == choices.chips.map { SnippetSearchText.chip(name: $0.word, count: $0.count) })
        #expect(items.selectedIndex == 0 && !items.isExpanded)
        #expect(items.spokenValue == choices.spokenValue)
        let opened = try #require(choices.applying(.toggle, at: 0))
        #expect(SnippetSearchFilterChips.items(opened).isExpanded)
    }

    // MARK: 펼친 판 — 화면 밖 호스팅 뷰로 판 전체를 그린다(스크롤 안까지)

    @Test("펼친 동안 구분선과 종류 칩은 숨고 낱말 칩이 여러 줄로 놓인다 — 판 높이는 그대로")
    func expandedPanelHidesFilters() throws {
        let panel = try Self.withChips()
        let opened = try #require(panel.applyingWordAction(.toggle, at: 0))
        let size = CGSize(width: SearchWordFoldViewTests.se2Width, height: 216)
        func top(_ panel: SnippetSearchPanel) throws -> ScreenPicture {
            try ScreenPicture.draw(SnippetSearchPanelView(panel: panel, theme: theme(), onRowTap: { _ in }, onSelect: { _, _ in },
                                                          onWordAction: { _ in }, onClose: {}).background(Color.black), size: size)
        }
        let foldedPicture = try top(panel)
        let openedPicture = try top(opened)
        func chips(_ picture: ScreenPicture, _ y: Int) -> Int {
            var count = 0
            var inside = false
            for x in 0..<picture.width {
                let c = picture.rgba(x, y)
                let chip = (c[2] > 150 && c[0] < 60 && c[1] < 60) || (c[1] > 150 && c[0] < 60 && c[2] < 60)
                if chip && !inside { count += 1 }
                inside = chip
            }
            return count
        }
        func separators(_ picture: ScreenPicture) -> Int {
            picture.count { x, y in y < Int(40 * Self.scale) && { let c = picture.rgba(x, y); return (30...80).contains(c[0]) && (30...80).contains(c[1]) && c[2] < 20 }() }
        }
        let rowY = Int(11 * Self.scale)   // 칩 위 끝(7) 조금 아래 — 칩 글자(가운데)에 걸리지 않는 높이
        #expect(chips(foldedPicture, rowY) == 3, "접힘: 접힌 칩 + 전체 + 내용")
        #expect(separators(foldedPicture) > 0)
        #expect(separators(openedPicture) == 0, "펼친 동안 구분선이 없다")
        #expect(chips(openedPicture, rowY) == 4, "펼침: 낱말 칩 넷이 한 줄에")
        #expect(foldedPicture.height == openedPicture.height)
    }
}
#endif
