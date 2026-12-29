import Foundation
import Testing
@testable import KeyboardCore

/// 채움글 찾기 — 커서 앞 글에서 찾을 말과 지울 글을 만든다(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 2절)
@Suite("채움글 찾기 — 찾을 말")
struct SnippetSearchQueryTests {

    private func windows(_ tail: String, truncated: Bool = false) -> [SnippetSearchQuery] {
        SnippetSearchQuery.windows(inTail: tail, isTruncated: truncated)
    }

    private func pairs(_ tail: String, truncated: Bool = false) -> [String] {
        windows(tail, truncated: truncated).map { "\($0.text)|\($0.deletion)" }
    }

    @Test("한 낱말 — 뒤에 띄어쓰기 없이 붙은 문장부호·낱자·이모지는 지울 글에 든다", arguments: ["사랑", "사랑ㅎ", "사랑.", "사랑🙂", "사랑ㆍ"])
    func singleWord(tail: String) {
        #expect(pairs(tail) == ["사랑|\(tail)"])
    }

    /// 2026-12-22 사장님 결정 — 「'사람 ' 이렇게 띄어쓰기가 들어가 있는경우 채움글 찾기가 되는데 성경 단어 찾기 처럼 안되게 하자」.
    /// 찾을 말의 끝과 커서 사이에 띄어쓰기가 하나라도 있으면 낱말이 없는 것으로 본다(옛 규칙: 띄어쓰기를 몇 번 쳤든 지울 글에 넣고 찾았다)
    @Test(
        "★ 마지막 낱말 뒤에 띄어쓰기가 있으면 찾지 않는다(훑어보기) — 다음 낱말의 첫 자음·점을 친 순간도",
        arguments: ["사람 ", "사람   ", "사람. ", "사람 ㅇ", "사람 ㆍ", "사람 .", "사람 🙂", "사람\u{3000}", "사람\t", "나 같은 죄인 ", "사랑,은혜 ", "love ",
                    "사람 ㅇ ", "예수 사람 ㅇ"])
    func noWordAfterSpace(tail: String) {
        #expect(windows(tail).isEmpty)
        #expect(windows(tail, truncated: true).isEmpty)
    }

    @Test("띄어쓰기 뒤에 새 낱말을 치면 지금 규칙 그대로 — 긴 말부터")
    func nextWordAfterSpace() {
        #expect(pairs("사람 예수") == ["사람 예수|사람 예수", "예수|예수"])
        #expect(pairs("사람 예수.") == ["사람 예수|사람 예수.", "예수|예수."])
        #expect(pairs("사람\n예수") == ["예수|예수"])
    }

    @Test("앞 괄호는 남는다")
    func leadingPunctuationStays() {
        #expect(pairs("(사랑") == ["사랑|사랑"])
        #expect(pairs("🙂사랑") == ["사랑|사랑"])
        #expect(pairs("ㅎ사랑") == ["사랑|사랑"], "낱자는 경계다")
    }

    @Test("쉼표로 이은 두 낱말 — 긴 것부터")
    func commaJoined() {
        #expect(pairs("사랑,은혜") == ["사랑,은혜|사랑,은혜", "은혜|은혜"])
    }

    @Test("여러 낱말 — 셋 → 둘 → 하나")
    func threeWords() {
        #expect(pairs("나 같은 죄인") == ["나 같은 죄인|나 같은 죄인", "같은 죄인|같은 죄인", "죄인|죄인"])
        #expect(windows("나 같은 죄인").map(\.wordCount) == [3, 2, 1])
    }

    @Test("찾을 말 안의 이어진 띄어쓰기는 한 칸 — 지울 글은 친 그대로")
    func collapsesInnerSpaces() {
        #expect(pairs("같은   죄인.").first == "같은 죄인|같은   죄인.")
    }

    @Test("다섯 낱말까지만 본다")
    func atMostFiveWords() {
        let result = windows("하나 둘 셋 넷 다섯 여섯 일곱")
        #expect(result.map(\.wordCount) == [5, 4, 3, 2, 1])
        #expect(result.first?.text == "셋 넷 다섯 여섯 일곱")
    }

    @Test("낱말이 없으면 빈 목록(훑어보기)", arguments: ["", " ", "ㅋㅋ", "!!", "ㆍ", "ㅏ", "🙂", "... "])
    func noWords(tail: String) {
        #expect(windows(tail).isEmpty)
    }

    @Test("줄바꿈 앞은 보지 않는다 — 붙여넣은 여러 줄이 꼬리에 남아 있어도")
    func ignoresPreviousLines() {
        #expect(pairs("사랑\n").isEmpty)
        #expect(pairs("사랑\n은혜") == ["은혜|은혜"])
    }

    @Test("영문·숫자는 친 그대로 — 대소문자는 찾기가 무시한다")
    func latinAndDigits() {
        #expect(pairs("love.") == ["love|love."])
        #expect(pairs("Love") == ["Love|Love"])
        #expect(pairs("405") == ["405|405"])
        #expect(windows("405").first?.number == 405)
        #expect(windows("0405").first?.number == nil, "번호와 똑같지 않다")
        #expect(windows("405장").first?.number == nil)
        #expect(windows("찬송 405").first?.number == nil)
        #expect(windows("찬송 405").last?.number == 405)
        #expect(windows("99999999999999999999999").first?.number == nil)
    }

    @Test("앞이 잘린 꼬리 — 맨 앞에서 시작하는 낱말은 버린다")
    func truncatedTail() {
        #expect(pairs("랑 은혜", truncated: true) == ["은혜|은혜"])
        #expect(pairs(" 사랑 은혜", truncated: true).first == "사랑 은혜|사랑 은혜")
        #expect(pairs(String(repeating: "가", count: 48), truncated: true).isEmpty)
        #expect(pairs("랑\n은혜", truncated: true) == ["은혜|은혜"])
    }

    @Test("찾을 말은 NFC — 자모를 풀어 쓴 문맥이어도. 지울 글은 원문이다")
    func normalizesQueryOnly() {
        let decomposed = "사랑".decomposedStringWithCanonicalMapping
        let query = windows(decomposed + ".").first
        #expect(query.map { Array($0.text.utf8) } == Array("사랑".utf8))
        #expect(query.map { Array($0.deletion.utf8) } == Array((decomposed + ".").utf8))
    }

    @Test("옛 결합형 아래아가 음절에 붙어 한 글자가 돼도 낱말은 음절까지")
    func conjoiningAraeA() {
        #expect(windows("사랑\u{11A2}").first?.text == "사랑")
    }

    @Test("★ 지울 글은 언제나 꼬리의 끝이다 — 무작위 꼬리 5,000개")
    func deletionIsAlwaysSuffix() {
        let pieces = ["사랑", "은", "a", "Love", "7", " ", "  ", ",", ". ", "ㅅ", "ㆍ", "🙂", "👨‍👩‍👧", "(", "\n", "é", "e\u{301}", "\u{11A2}", "1️⃣"]
        var random = SplitMix(seed: 20_261_217)
        for _ in 0..<5_000 {
            let tail = (0..<Int.random(in: 0...12, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
            let queries = windows(tail, truncated: Bool.random(using: &random))
            #expect(queries.count <= SnippetSearchQuery.maximumWordCount)
            for query in queries {
                #expect(tail.hasSuffix(query.deletion) && !query.deletion.isEmpty)
                #expect(!query.text.isEmpty && !query.deletion.contains(where: \.isNewline))
            }
            // 2026-12-22 — 찾을 말 끝과 커서 사이에 띄어쓰기가 없다. 한 낱말 창의 지울 글(= 마지막 낱말 + 커서까지)에 띄어쓰기가 없으면 된다
            if tail.last?.isWhitespace == true { #expect(queries.isEmpty, "\(Array(tail.unicodeScalars))") }
            if let oneWord = queries.last {
                let hasSpaceAfterWord = oneWord.deletion.contains(where: \.isWhitespace)
                #expect(!hasSpaceAfterWord, "\(Array(tail.unicodeScalars))")
            }
            #expect(queries.map(\.wordCount) == Array((1...max(1, queries.count)).reversed()).prefix(queries.count).map { $0 })
        }
    }

    // MARK: 낱말 하나씩 (2026-12-22 개정 — 낱말마다 고르는 칩)

    private func words(_ tail: String, truncated: Bool = false) -> [String] {
        SnippetSearchQuery.words(inTail: tail, isTruncated: truncated).map { "\($0.text)|\($0.deletion)|\($0.wordCount)" }
    }

    @Test("낱말 하나씩 — 꼬리 순서, 마지막 낱말만 지울 글이 있고 모두 한 낱말짜리다")
    func singleWords() {
        #expect(words("나 같은 죄인") == ["나||1", "같은||1", "죄인|죄인|1"])
        #expect(words("나 같은 죄인.") == ["나||1", "같은||1", "죄인|죄인.|1"])
        #expect(words("사랑,은혜") == ["사랑||1", "은혜|은혜|1"], "문장부호도 경계 — 처음 찾기와 같은 낱말 나누기")
        #expect(words("405 찬송").first == "405||1")
        #expect(SnippetSearchQuery.words(inTail: "405 찬송", isTruncated: false).first?.number == 405, "번호 일치가 그대로 걸린다")
    }

    @Test("낱말 하나씩 — 마지막 낱말은 처음 찾기의 가장 짧은 말과 같다", arguments: ["나 같은 죄인", "사랑.", "a b c d e f g", "주ㅎ", "(사랑", "첫 줄\n둘째 줄🙂"])
    func lastWordMatchesShortestWindow(tail: String) {
        #expect(SnippetSearchQuery.words(inTail: tail, isTruncated: false).last == windows(tail).last)
    }

    @Test("낱말 하나씩 — 띄어쓰기 뒤·낱말 없음·앞 줄·잘린 첫 낱말·다섯 넘는 낱말은 처음 찾기와 같은 규칙")
    func singleWordsFollowWindowRules() {
        #expect(words("사랑 ").isEmpty)
        #expect(words("사랑 ㅇ").isEmpty)
        #expect(words("ㅋㅋ").isEmpty)
        #expect(words("사랑\n은혜") == ["은혜|은혜|1"])
        #expect(words("랑 은혜", truncated: true) == ["은혜|은혜|1"])
        #expect(words("가 나 다 라 마 바") == ["나||1", "다||1", "라||1", "마||1", "바|바|1"])
    }

}

/// 씨앗이 고정된 난수 — 실패를 다시 만들 수 있게
struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
