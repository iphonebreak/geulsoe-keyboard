import Testing
@testable import TadakDomain

/// 채움글 찾기 문구(PDR `snippet-search-tool.md` 4-4·4-5절) — 글자를 고정한다
@Suite("채움글 찾기 — 문구")
struct SnippetSearchTextTests {

    @Test("안내 판 세 종류")
    func notices() {
        #expect(SnippetSearchText.notFoundLines(query: "컴퓨터") == ["찾은 채움글이 없어요", "찾는 말: 컴퓨터"])
        #expect(SnippetSearchText.featureOffLines == ["채움글이 꺼져 있어요", "글쇠 앱 툴바 탭의 채움글에서 켜 주세요"])
        #expect(SnippetSearchText.emptyLines == ["채움글이 없어요", "글쇠 앱 툴바 탭의 채움글에서 추가해 주세요"])
    }

    @Test("고르기 칩·이름표·둘째 줄")
    func labels() {
        #expect(SnippetSearchText.chip(name: SnippetSearchText.allName, count: 357) == "전체(357)")
        #expect(SnippetSearchText.chip(name: SnippetSearchText.titlesName, count: 42) == "단축어, 제목(42)")
        #expect(SnippetSearchText.chip(name: SnippetSearchText.bodiesName, count: 315) == "내용(315)")
        #expect(SnippetSearchText.quoted("사랑") == "'사랑'")
        #expect(SnippetSearchText.triggerBadge("주차안내") == "단축어 주차안내")
        #expect(SnippetSearchText.triggerLinePrefix == "단축어: ")
        #expect(SnippetSearchText.numberBadge(origin: "찬송가", number: 239) == "찬송가 239")
    }

    @Test("조사 — 받침이 없거나 ㄹ이면 '로', 있으면 '으로', 한글 음절로 안 끝나면 '(으)로'", arguments: [
        ("죄인", "으로"), ("친구", "로"), ("길", "로"), ("사랑", "으로"), ("love", "(으)로"), ("405", "(으)로"), ("ㅋ", "(으)로"), ("", "(으)로"),
    ])
    func particle(word: String, expected: String) {
        #expect(SnippetSearchText.narrowChip(word: word, count: 82) == "'\(word)'\(expected) 찾기(82)")
        #expect(SnippetSearchText.narrowSpoken(word: word, count: 82) == "\(word)\(expected) 찾기, 82개")
    }

    @Test("VoiceOver 문장")
    func spoken() {
        #expect(SnippetSearchText.spokenCount(name: "사랑", count: 357) == "사랑, 357개")
        #expect(SnippetSearchText.resultsFilterLabel == "찾은 곳 고르기")
        #expect(SnippetSearchText.browseFilterLabel == "묶음 고르기")
        #expect(SnippetSearchText.rowLabel(title: "나 같은 죄인 살리신", badge: "찬송가 405") == "채움글 나 같은 죄인 살리신, 찬송가 405, 붙여넣기")
        #expect(SnippetSearchText.rowLabel(title: "주차", badge: nil) == "채움글 주차, 붙여넣기")
        #expect(SnippetSearchText.spokenNotice(["가", "나"]) == "가, 나")
    }

    @Test("화면 문구에 금지 문자가 없다(`.claude/rules/ui-text-chars.md`)")
    func noForbiddenCharacters() {
        let texts = SnippetSearchText.notFoundLines(query: "가") + SnippetSearchText.featureOffLines + SnippetSearchText.emptyLines + [
            SnippetSearchText.chip(name: SnippetSearchText.allName, count: 1), SnippetSearchText.titlesName, SnippetSearchText.bodiesName,
            SnippetSearchText.quoted("가"), SnippetSearchText.triggerBadge("가"), SnippetSearchText.triggerLinePrefix,
            SnippetSearchText.numberBadge(origin: "가", number: 1), SnippetSearchText.narrowChip(word: "love", count: 1),
            SnippetSearchText.narrowSpoken(word: "가", count: 1), SnippetSearchText.spokenCount(name: "가", count: 1),
            SnippetSearchText.resultsFilterLabel, SnippetSearchText.browseFilterLabel, SnippetSearchText.filterHint,
            SnippetSearchText.rowLabel(title: "가", badge: "나"), SnippetSearchText.back,
        ]
        let forbidden = Set("「」『』“”‘’·・—–…•※×▶◀⌫⏎⇧〜～")
        for text in texts { #expect(!text.contains { forbidden.contains($0) }, "\(text)") }
    }
}
