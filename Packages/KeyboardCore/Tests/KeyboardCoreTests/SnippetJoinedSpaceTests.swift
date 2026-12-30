import Foundation
import TadakDomain
import Testing
@testable import KeyboardCore

// 채움글 찾기의 띄어 친 말 — 내용은 똑같은 말 먼저, 없으면 붙인 말, 다섯~하나가 모두 0이면 모두 무시
// (PDR `docs/v1.6.0/design-reviews/joined-space-search.md` 4절, 사장님 결정 2026-12-23). 본문은 시험용으로 지어낸 글이다.

@Suite("채움글 찾기 — 띄어 친 말")
struct SnippetJoinedSpaceTests {

    private func entry(_ title: String, _ body: String, triggers: [String] = []) -> SnippetEntry {
        SnippetEntry(triggers: triggers, title: title, body: body)
    }

    private func catalog(_ entries: SnippetEntry...) -> SnippetSearchCatalog {
        SnippetSearcherTests.catalog(order: [.userSnippets], user: entries, packs: [:])
    }

    private func find(_ tail: String, in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        SnippetSearcher.search(tail: tail, isTruncated: false, in: catalog)
    }

    private func id(_ item: Int) -> SnippetSearchItemID { SnippetSearchItemID(section: 0, item: item) }

    // MARK: 찾기

    @Test("★ 내용 '이름으로'를 '이름 으로'로 찾는다 — 마지막 낱말 '으로'가 낱말 첫머리가 아니어도 지름길에서 빠지지 않는다")
    func joinedBodyFound() {
        let found = find("이름 으로", in: catalog(entry("노래", "그 이름으로 부르네"), entry("찬양", "주의 이름으로 모였네")))
        #expect(found?.hits.query.text == "이름 으로")
        #expect(found?.hits.bodies == [id(0), id(1)])
        #expect(found?.hits.bodyRule == .joined)
    }

    @Test("★ 제목에 걸린 것과 내용 붙인 말이 함께 센다 — 제목 하나가 걸렸다고 내용을 막지 않는다")
    func titlePlusJoinedBodies() {
        let found = find("이름 으로", in: catalog(entry("이름 으로 부르는 노래", "첫 줄"), entry("가", "그 이름으로"), entry("나", "주 이름으로")))
        #expect(found?.hits.titles == [id(0)])
        #expect(found?.hits.bodies == [id(1), id(2)])
        #expect(found?.hits.count == 3)
    }

    @Test("★ 제목과 내용(붙인 말)에 함께 걸린 항목은 목록에 한 번만 나오고 한 번만 센다")
    func titleAndJoinedBodyCountOnce() {
        let found = find("이름 으로", in: catalog(entry("이름 으로 부르는 노래", "그 이름으로 부르네"), entry("가", "주 이름으로")))
        #expect(found?.hits.bodyRule == .joined)
        #expect(found?.hits.titles == [id(0)])
        #expect(found?.hits.bodies == [id(1)])
        let listed = (found?.hits.titles ?? []) + (found?.hits.bodies ?? [])   // 판 목록 = 제목 + 내용
        #expect(listed.count == Set(listed).count)
        #expect(found?.hits.count == 2)
    }

    @Test("★ 사용자가 붙여 쓴 글자 사이에 본문 공백이 끼면 안 맞는다 — '사람 아주'는 '사람아 주'에")
    func typedJoinsStayJoined() {
        let found = find("사람 아주", in: catalog(entry("가", "사람아 주를 보라"), entry("나", "아주 좋다")))
        #expect(found?.hits.query.text == "아주")
        #expect(found?.hits.bodies == [id(1)])
    }

    @Test("낱말 첫머리가 아니면 붙인 말도 안 맞는다")
    func joinedNeedsWordStart() {
        #expect(find("이름 으로", in: catalog(entry("가", "주이름으로 모였네"))) == nil)
    }

    @Test("★ 같은 창에 똑같은 말이 있으면 붙인 말을 섞지 않는다")
    func exactBlocksJoined() {
        let found = find("나의 사랑", in: catalog(entry("가", "나의 사랑 노래"), entry("나", "나의사랑 노래")))
        #expect(found?.hits.bodies == [id(0)])
        #expect(found?.hits.bodyRule == .exact)
    }

    @Test("★ 1.6.1 세 글자는 뒤 글자가 조사나 '님'일 때만 붙인다 — '오늘 날'은 '오늘날'을 찾지 않는다",
          arguments: ["오늘 날", "기도 나", "삼가 고", "바다 보", "아파 하"])
    func threeLetterUnfinishedWordNotJoined(tail: String) {
        let joinedBody = tail.replacingOccurrences(of: " ", with: "") + " 우리가"
        let found = find(tail, in: catalog(entry("가", joinedBody)))
        #expect(found?.hits.bodies.contains(id(0)) != true)
        #expect(found?.hits.query.text != tail)
    }

    @Test("★ 1.6.1 뒤 글자가 조사나 '님'이면 그대로 붙인다", arguments: ["사랑 을", "이름 이", "하나 님"])
    func threeLetterParticleStillJoined(tail: String) {
        let found = find(tail, in: catalog(entry("가", "그 " + tail.replacingOccurrences(of: " ", with: "") + " 노래")))
        #expect(found?.hits.bodies == [id(0)])
        #expect(found?.hits.bodyRule == .joined)
    }

    @Test("세 글자 규칙 — '사랑 을'은 붙이고 '주 기도'는 안 붙인다")
    func threeLetterRule() {
        let songs = catalog(entry("가", "주의 사랑을 노래해"), entry("나", "주기도 하네"), entry("다", "기도 하자"))
        #expect(find("사랑 을", in: songs)?.hits.bodies == [id(0)])
        #expect(find("주 기도", in: songs)?.hits.query.text == "기도")
    }

    @Test("★ 줄바꿈은 띄운 자리가 아니다 — 줄을 건너 맞지 않는다(붙인 말·모두 무시 둘 다)")
    func newlineIsNotAGap() {
        // '이름 으로'는 줄을 건너 맞지 않아 마지막 낱말 '으로'(둘째 줄 첫머리)로 내려간다
        #expect(find("이름 으로", in: catalog(entry("가", "그 이름\n으로 부르네")))?.hits.query.text == "으로")
        #expect(find("오래참음", in: catalog(entry("가", "오래\n참음"))) == nil)
        #expect(find("오래참음", in: catalog(entry("가", "오래  참음")))?.hits.bodies == [id(0)], "한 줄 안의 여러 칸은 넘는다")
    }

    @Test("★ '오래참음'은 내용 '오래 참음'을 찾는다 — 다섯~하나가 모두 0일 때 마지막 단계")
    func anywhereIsLast() {
        let found = find("기쁨 오래참음", in: catalog(entry("가", "사랑은 오래 참고 오래 참음으로")))
        #expect(found?.hits.query.text == "오래참음")
        #expect(found?.hits.bodyRule == .anywhere)
        #expect(found?.lastWord == nil, "한 낱말이면 마지막 낱말 결과가 없다")
    }

    @Test("모두 무시는 공백 뺀 4글자부터")
    func anywhereNeedsFourLetters() {
        #expect(find("기쁨 사랑해", in: catalog(entry("가", "사랑 해"))) == nil)
    }

    @Test("모두 무시도 낱말 첫머리에서만")
    func anywhereNeedsWordStart() {
        #expect(find("오래참음", in: catalog(entry("가", "그오래 참음"))) == nil)
    }

    // MARK: 낱말 칩

    @Test("★ 낱말 칩의 수는 그 낱말 하나를 이 찾기에 넣은 값이다 — 똑같은 말이 0이면 모두 무시")
    func wordChipCountsUseSameSearch() throws {
        let songs = catalog(entry("가", "오래 참음 노래 부르세"), entry("나", "노래 하자"))
        let made = try SnippetWordFixture.choices("오래참음 노래", in: songs)
        let earlier = try #require(made?.chips.first { $0.kind == .earlierWord })
        #expect(earlier.word == "오래참음")
        #expect(earlier.count == 1)
        #expect(earlier.hits.bodyRule == .anywhere)
        let single = try #require(SnippetSearchQuery.windows(inTail: "오래참음", isTruncated: false).last)
        let alone = SnippetSearcher.wordHits(for: single, in: songs)
        #expect(earlier.hits.bodies == alone.bodies && earlier.hits.titles == alone.titles && earlier.hits.bodyRule == alone.bodyRule)
    }

    @Test("마지막 낱말 결과도 같은 한 낱말 찾기다")
    func lastWordUsesSameSearch() throws {
        let songs = catalog(entry("가", "그 이름으로 부르네"), entry("나", "기쁨으로 노래"))
        let found = try #require(find("이름 으로", in: songs))
        let lastWord = try #require(SnippetSearchQuery.windows(inTail: "으로", isTruncated: false).last)
        #expect(found.lastWord == SnippetSearcher.wordHits(for: lastWord, in: songs))
    }

    // MARK: 형광펜

    private func rows(_ tail: String, _ entries: SnippetEntry...) -> [SnippetSearchRowText] {
        let catalog = SnippetSearcherTests.catalog(order: [.userSnippets], user: entries, packs: [:])
        guard case .open(let panel) = SnippetSearchGate.toolTap(
            panel: nil, isSecureTextEntry: false, isSnippetsEnabled: true, catalog: catalog, tail: tail, tailIsTruncated: false,
            hasSelectedText: false, isHeldAfterInsertion: false) else { return [] }
        let composer = SnippetSearchRowComposer(panel: panel, panelWidth: 320)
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

    @Test("★ 붙인 말 결과는 붙인 말 자리만 칠한다 — 붙여 쓴 글자 사이 공백 자리(모두 무시로만 맞는 곳)는 안 칠한다")
    func joinedHighlight() {
        let row = rows("이름 으로", entry("가", "이름으 로 말고 이름으로 부르네"))
        #expect(row.map { marked($0.detail) } == ["이름으 로 말고 [이름으로] 부르네"])
    }

    @Test("모두 무시 결과는 모두 무시 자리를 칠한다")
    func anywhereHighlight() {
        let row = rows("오래참음", entry("가", "사랑은 오래 참음으로"))
        #expect(row.map { marked($0.detail) } == ["사랑은 [오래 참음]으로"])
    }

    @Test("제목만 걸린 항목의 첫 줄은 그 결과의 규칙으로 칠한다")
    func titleRowUsesResultRule() {
        let rows = rows("이름 으로", entry("이름으로", "이름 으로 와 이름으 로"), entry("나", "그 이름으로"))
        // 결과 규칙은 붙인 말 — 첫 줄에서 '이름 으로'(띄운 자리)는 칠하고 '이름으 로'는 안 칠한다
        #expect(rows.first.map { marked($0.detail) } == "[이름 으로] 와 이름으 로")
    }
}
