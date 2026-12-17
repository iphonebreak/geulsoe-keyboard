import Foundation
import TadakDomain
import Testing
@testable import KeyboardCore

/// 줄에 보일 글 — 이름표, 둘째 줄 규칙 셋, 형광펜 자리(PDR `snippet-search-tool.md` 4-1·4-2절)
@Suite("채움글 찾기 — 줄 글")
struct SnippetSearchRowTextTests {

    private func panel(_ tail: String, user: [SnippetEntry] = [], withSongs: Bool = false) -> SnippetSearchPanel? {
        let catalog = SnippetSearcherTests.catalog(user: user, packs: withSongs ? ["song": SnippetSearcherTests.songs] : [:])
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: tail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { return nil }
        return panel
    }

    private func rows(_ tail: String, user: [SnippetEntry] = [], withSongs: Bool = false, width: Double = 320) -> [SnippetSearchRowText] {
        guard let panel = panel(tail, user: user, withSongs: withSongs) else { return [] }
        let composer = SnippetSearchRowComposer(panel: panel, panelWidth: width)
        return panel.rows.compactMap(composer.row)
    }

    private func marked(_ line: SnippetSearchLine) -> String {
        var result = "", index = line.text.startIndex
        for range in line.highlights {
            result += line.text[index..<range.lowerBound] + "[" + line.text[range] + "]"
            index = range.upperBound
        }
        return result + line.text[index...]
    }

    @Test("내용에서 걸림 — 걸린 낱말이 든 줄, 낱말 첫머리만 칠한다")
    func bodyLine() {
        let row = rows("축하", user: [SnippetEntry(trigger: "가", title: "찬양", body: "첫 줄\n송축하리 모두 축하해 축하\n끝 줄")])[0]
        #expect(marked(row.title) == "찬양")
        #expect(marked(row.detail) == "송축하리 모두 [축하]해 [축하]")
        #expect(row.badge == "내 채움글")
    }

    @Test("긴 줄 — 앞을 줄여 걸린 말이 보인다. 잘린 자리가 낱말 속이어도 그 글자는 칠하지 않는다")
    func longBodyLine() {
        let body = String(repeating: "가", count: 60) + "송축하 사랑 축하해" + String(repeating: "나", count: 2_900)
        let row = rows("축하", user: [SnippetEntry(trigger: "가", title: "가", body: body)])[0]
        #expect(marked(row.detail).hasPrefix("... 사랑 [축하]해나"))
        #expect(row.detail.text.hasSuffix("..."))
        #expect(row.detail.text.count < 60)
        let cutInsideWord = "가나다라마바사아자차카타파하가나다라송축하리라 축하" + String(repeating: "나", count: 200)
        let second = rows("축하", user: [SnippetEntry(trigger: "가", title: "가", body: cutInsideWord)])[0]
        #expect(marked(second.detail).hasPrefix("...하리라 [축하]나"))
    }

    @Test("판이 넓으면 더 길게 보인다 — 빼는 폭은 36")
    func widthFit() {
        let body = String(repeating: "가 ", count: 200) + "축하"
        func length(_ width: Double) -> Int { rows("가", user: [SnippetEntry(trigger: "나", title: "나", body: body)], width: width)[0].detail.text.count }
        #expect(length(1024) > length(375))
        #expect(BibleVersePreview.Fit(panelWidth: 1036, reservedWidth: 36).windowLength == 100)
        #expect(BibleVersePreview.Fit(panelWidth: 1100).windowLength == 100, "구절 판은 그대로 100을 뺀다")
    }

    @Test("단축어에서 걸리고 제목에는 없음 — 단축어를 보인다")
    func triggerLine() {
        let row = rows("감사", user: [SnippetEntry(triggers: ["고마움", "감 사글"], title: "인사", body: "본문")])[0]
        #expect(marked(row.detail) == "단축어: [감 사]글")
    }

    @Test("제목에서 걸림 — 본문의 빈 줄이 아닌 첫 줄, 제목은 걸린 자리를 모두 칠한다")
    func titleHit() {
        let row = rows("사랑", user: [SnippetEntry(trigger: "사랑", title: "사 랑과 첫사랑", body: "\n\n본문 사랑\n둘째")])[0]
        #expect(marked(row.title) == "[사 랑]과 첫[사랑]")
        #expect(marked(row.detail) == "본문 [사랑]")
    }

    @Test("둘째 줄이 본문 첫 줄이어도 걸린 말을 칠한다 — 낱말 첫머리만")
    func firstLineMarks() {
        func detail(_ body: String) -> String { marked(rows("축하", user: [SnippetEntry(trigger: "가", title: "축하 글", body: body)])[0].detail) }
        #expect(detail("1.축하해 송축하리 축하\n축하") == "1.[축하]해 송축하리 [축하]")
        #expect(detail("송축하리\n축하") == "송축하리")
        #expect(detail("기쁜 날\n축하") == "기쁜 날", "첫 줄에 없으면 칠하지 않고, 그 말이 든 줄로 바꾸지도 않는다")
        // 단축어와 제목 둘 다에서 걸려도 둘째 줄은 본문 첫 줄이다
        let both = rows("축하", user: [SnippetEntry(trigger: "축하글", title: "축하", body: "모두 축하해")])[0]
        #expect(marked(both.detail) == "모두 [축하]해")
    }

    @Test("번호형 — 이름표는 팩 이름과 번호, 제목이 비면 틀 제목")
    func numbered() {
        let row = rows("405", withSongs: true)[0]
        #expect(row.badge == "노래 405")
        #expect(marked(row.title) == "노래 [405]장")
        #expect(marked(row.detail) == "나 같은 사람")
        #expect(row.accessibilityLabel == "채움글 노래 405장, 노래 405, 붙여넣기")
    }

    @Test("번호로 걸린 줄 — 본문 첫 줄에 그 번호가 낱말 첫머리로 있으면 칠하고, 없으면 그대로")
    func numberHitDetail() {
        let pack = ExternalPack(name: "노래", license: "자체", mode: .numbered, template: PackTemplate(
            patterns: [TemplatePattern(prefix: "노래", suffix: "장")], titleFormat: "노래 {n}장",
            items: [PackTemplateItem(n: 7, title: "아침", body: "7.해가 17번 뜨네\n7"), PackTemplateItem(n: 8, title: "저녁", body: "해가 18번 지네\n8")]))
        func detail(_ tail: String) -> String? {
            let catalog = SnippetSearcherTests.catalog(packs: ["song": pack])
            guard case .open(let panel) = SnippetSearchGate.toolTap(
                panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: tail, tailIsTruncated: false,
                hasSelectedText: false, isHeldAfterInsertion: false) else { return nil }
            return panel.rows.first.flatMap(SnippetSearchRowComposer(panel: panel, panelWidth: 320).row).map { marked($0.detail) }
        }
        #expect(detail("7") == "[7].해가 17번 뜨네")
        #expect(detail("8") == "해가 18번 지네")
    }

    @Test("훑어보기 — 첫 단축어 이름표, 단축어가 없으면 이름표도 없다, 형광펜 없음")
    func browse() {
        let result = rows("", user: [SnippetEntry(triggers: ["", "주차안내", "주차"], title: "주차", body: "본문"),
                                      SnippetEntry(triggers: [], title: "무제", body: "첫 줄\n둘째")])
        #expect(result.map(\.badge) == ["단축어 주차안내", nil])
        #expect(result.map(\.detail.text) == ["본문", "첫 줄"])
        #expect(result.allSatisfy { $0.title.highlights.isEmpty && $0.detail.highlights.isEmpty })
        #expect(result[1].accessibilityLabel == "채움글 무제, 붙여넣기")
    }

    @Test("제목이 빈 문구 — 단축어, 단축어도 없으면 본문 첫 줄")
    func emptyTitle() {
        let result = rows("", user: [SnippetEntry(triggers: ["주소"], title: "", body: "본문"), SnippetEntry(triggers: [], title: "", body: "첫 줄\n둘째")])
        #expect(result.map(\.title.text) == ["주소", "첫 줄"])
    }

    @Test("본문 첫 줄 — 칩과 같은 식")
    func firstLine() {
        #expect(SnippetPreviewLine.firstLine(of: "\n\n가\n나") == "가")
        #expect(SnippetPreviewLine.firstLine(of: "") == "")
        #expect(SnippetPreviewLine.firstLine(of: "\n   \n \t\n첫 줄\n둘째") == "첫 줄", "공백뿐인 줄도 건너뛴다")
        #expect(SnippetPreviewLine.firstLine(of: "\r\n  \r\n첫 줄\r\n둘째") == "첫 줄", "엑셀에서 온 본문은 줄바꿈이 CRLF다")
        #expect(SnippetPreviewLine.firstLine(of: "  들여 쓴 줄 \n둘째") == "  들여 쓴 줄 ", "보이는 줄은 손대지 않는다")
        #expect(SnippetPreviewLine.firstLine(of: " \n  ") == "")
    }

    @Test("찾은 줄 앞의 들여쓰기는 빼고 보인다 · 이모지와 결합 문자가 있어도 칠할 자리가 맞다")
    func graphemes() {
        let row = rows("축하", user: [SnippetEntry(trigger: "가", title: "가", body: "앞\r\n  👨‍👩‍👧e\u{301} 축하해\r\n뒤")])[0]
        #expect(marked(row.detail) == "👨‍👩‍👧e\u{301} [축하]해")
    }
}
