import Testing
import TadakDomain
@testable import KeyboardCore

/// 작은 **가짜 본문**에서 세 규칙으로 실제로 찾는 대역 — 물어본 순서까지 기록한다.
///
/// KeyboardCore는 `TadakData`를 import하지 않는다 — 실제 `bible.tdb` 스캔은
/// `TadakDataTests`가 맡고, 여기서는 **캐스케이드 규칙만** 고정한다.
///
/// ## ★ 질의마다 답을 지어 주지 않는다 (2026-12-23)
///
/// 캐스케이드의 가지치기는 '긴 창이 걸리면 그 꼬리 쪽 짧은 창도 걸린다'는 **본문의 성질**에 기댄다
/// (`BibleVerseSearching` 끝 주석). 예전 대역은 '태초에 하나님이'만 걸리고 '하나님이'는 안 걸린다고 답해
/// 그 성질을 어겼다. 이 대역은 절 글을 들고 똑같은 말·붙인 말·모두 무시를 **스캐너와 따로** 구현해 찾는다 —
/// 형광펜(`BibleVersePreview`)의 구현을 빌리지 않는다(같은 실수를 두 번 하지 않게).
final class CorpusSearcher: BibleVerseSearching, @unchecked Sendable {

    enum Rule: String { case exact = "똑같은", joined = "붙인", anywhere = "무시" }

    struct Query: Equatable, Hashable {
        let rule: Rule
        let text: String
    }

    private let verses: [[Character]]
    private(set) var log: [Query] = []

    init(_ verses: [String]) {
        self.verses = verses.map(Array.init)
    }

    /// 본문 훑기에 쓴 질의 글들(규칙 무관, 차례대로).
    var queries: [String] { log.map(\.text) }
    func queries(_ rule: Rule) -> [String] { log.filter { $0.rule == rule }.map(\.text) }

    func search(_ query: String, limit: Int) -> [BibleVerseMatch] { run(query, .exact, limit) }
    func searchJoiningTypedSpaces(_ query: String, limit: Int) -> [BibleVerseMatch] { run(query, .joined, limit) }
    func searchIgnoringSpaces(_ query: String, limit: Int) -> [BibleVerseMatch] { run(query, .anywhere, limit) }

    private func run(_ query: String, _ rule: Rule, _ limit: Int) -> [BibleVerseMatch] {
        log.append(Query(rule: rule, text: query))
        // 스캐너처럼 공백 뺀 2글자 미만은 찾지 않는다
        guard query.filter({ !$0.isWhitespace }).count >= 2 else { return [] }
        let hits = verses.indices.filter { Self.matches(query, rule, in: verses[$0]) }
        return hits.prefix(limit).map { BibleVerseMatch(book: 1, chapter: 1, verse: $0 + 1) }
    }

    static func matches(_ query: String, _ rule: Rule, in text: [Character]) -> Bool {
        if rule == .exact {
            let needle = Array(query)
            guard text.count >= needle.count else { return false }
            return (0...(text.count - needle.count)).contains { start in
                needle.indices.allSatisfy { text[start + $0] == needle[$0] }
            }
        }
        // 찾을 말 글자마다 '바로 앞에 띄웠나'
        var needle: [Character] = []
        var gapBefore: [Bool] = []
        var sawSpace = false
        for character in query {
            if character.isWhitespace { sawSpace = true; continue }
            gapBefore.append(sawSpace && !needle.isEmpty)
            needle.append(character)
            sawSpace = false
        }
        for start in text.indices where !text[start].isWhitespace {
            var cursor = start
            var index = 0
            while index < needle.count, cursor < text.count {
                if text[cursor].isWhitespace {
                    let mayskip = rule == .anywhere || gapBefore[index]
                    if !mayskip { break }
                    cursor += 1
                    continue
                }
                if text[cursor] != needle[index] { break }
                cursor += 1
                index += 1
            }
            if index == needle.count { return true }
        }
        return false
    }
}

/// 정한 번째 훑기 안에서 **자기 태스크를 취소하고** 빈 배열을 주는 대역 — 스캐너가 훑는 도중 취소되면 하는 일과 같다.
final class CancellingSearcher: BibleVerseSearching, @unchecked Sendable {
    private let corpus: CorpusSearcher
    private let cancelAt: Int?
    private(set) var scans = 0

    /// - Parameter cancelAt: 몇 번째 훑기(0부터)에서 취소하나. nil이면 취소하지 않는다(훑기 수 세기)
    init(_ verses: [String], cancelAt: Int?) {
        corpus = CorpusSearcher(verses)
        self.cancelAt = cancelAt
    }

    func search(_ query: String, limit: Int) -> [BibleVerseMatch] {
        scan { corpus.search(query, limit: limit) }
    }
    func searchJoiningTypedSpaces(_ query: String, limit: Int) -> [BibleVerseMatch] {
        scan { corpus.searchJoiningTypedSpaces(query, limit: limit) }
    }
    func searchIgnoringSpaces(_ query: String, limit: Int) -> [BibleVerseMatch] {
        scan { corpus.searchIgnoringSpaces(query, limit: limit) }
    }

    private func scan(_ body: () -> [BibleVerseMatch]) -> [BibleVerseMatch] {
        defer { scans += 1 }
        guard scans == cancelAt else { return body() }
        withUnsafeCurrentTask { $0?.cancel() }
        return []
    }
}

/// 가지치지 않은 차례 — 설계 2절을 글자 그대로 옮긴 기준. 캐스케이드는 이것과 **결과가 같아야** 한다.
///
/// `창5 똑같은 말 → 창5 붙인 말 → … → 창1 똑같은 말 → (창5~1 모두 무시)`.
private func unprunedSearch(tail: String, searcher: some BibleVerseSearching) -> BibleSearchResult? {
    guard let last = tail.last, !last.isWhitespace else { return nil }
    let words = tail.split(whereSeparator: { $0.isWhitespace })
    guard let lastWord = words.last else { return nil }
    let windows = (1...min(words.count, BibleSearchCascade.wordWindowLimit)).map {
        String(tail[words[words.count - $0].startIndex..<lastWord.endIndex])
    }
    let limit = BibleSearchCascade.defaultResultLimit
    for candidate in windows.reversed() {
        if candidate.count >= BibleSearchCascade.minimumQueryLength {
            let hits = searcher.search(candidate, limit: limit)
            if !hits.isEmpty { return BibleSearchResult(matchedQuery: candidate, typedText: candidate, matches: hits) }
        }
        let wordCount = candidate.split(whereSeparator: { $0.isWhitespace }).count
        if wordCount >= 2, SpacedQueryRule.allowsJoining(candidate) {
            let hits = searcher.searchJoiningTypedSpaces(candidate, limit: limit)
            if !hits.isEmpty { return BibleSearchResult(matchedQuery: candidate, typedText: candidate, matches: hits) }
        }
    }
    for candidate in windows.reversed() where candidate.filter({ !$0.isWhitespace }).count >= 4 {
        let hits = searcher.searchIgnoringSpaces(candidate, limit: limit)
        if !hits.isEmpty { return BibleSearchResult(matchedQuery: candidate, typedText: candidate, matches: hits) }
    }
    return nil
}

/// 시험용 가짜 본문 — 붙인 말·똑같은 말·모두 무시가 갈리는 모양을 고루 담는다.
private let sampleVerses = [
    "태초에 하나님이 천지를 창조하시니라",
    "주의 이름으로 구원을 얻으리라",
    "내 이름으로 기도하라 주의 이름으로",
    "믿음으로 말미암아 의롭다 하심을 얻었으니",
    "하나님의 사랑이 우리 마음에 부은 바 됨이니",
    "사랑하는 자들아 서로 사랑하자",
    "너는 내 사랑을 받으라 사랑을 입으라",
    "사람 예수 그리스도라",
    "사람예수 이름",
    "오래 참음과 자비와 양선과",
    "아주 좋았더라",
    "사람아 주를 찬송하라",
    "우리가 서서 기다리니",
    "가서 전하라 하시니",
    "주위에 둘러 진 치고",
    "주기도 하고 받기도 하며",
    "기도하라 쉬지 말고",
    "내 가 그를 보내리라",
    "내가 너와 함께 하리라",
    "여호와는 나의 목자시니 내게 부족함이 없으리로다",
    "이름이 기묘자라",
    "너는 가라 가서 전하라",
    "포도주를 마시고",
    "마바 사람이 왔다",
    "넷다섯 그리고 다섯",
    "하나 둘 셋 넷 다섯 여섯 일곱",
]

private let genesisOneOne = BibleVerseMatch(book: 1, chapter: 1, verse: 1)

private func cascade(_ verses: [String] = sampleVerses) -> (BibleSearchCascade, CorpusSearcher) {
    let searcher = CorpusSearcher(verses)
    return (BibleSearchCascade(searcher: searcher), searcher)
}

@Suite("성경 검색 캐스케이드")
struct BibleSearchCascadeTests {

    // MARK: - 낱말 창

    @Test("낱말 창을 좁혀 가다 맞는 데서 멈춘다 — 가지치기 둘을 먼저 훑는다")
    func narrowsWordWindow() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "어제 목사님이 태초에 하나님이")

        #expect(result?.matchedQuery == "태초에 하나님이")
        #expect(result?.matches == [genesisOneOne])
        #expect(searcher.log == [
            .init(rule: .exact, text: "하나님이"),                       // 가지치기 1
            .init(rule: .joined, text: "태초에 하나님이"),                // 가지치기 2
            .init(rule: .exact, text: "어제 목사님이 태초에 하나님이"),     // 넓은 창부터
            .init(rule: .joined, text: "어제 목사님이 태초에 하나님이"),
            .init(rule: .exact, text: "목사님이 태초에 하나님이"),
            .init(rule: .joined, text: "목사님이 태초에 하나님이"),
            .init(rule: .exact, text: "태초에 하나님이"),
        ])
    }

    @Test("맞은 구간만 지운다 — 앞 낱말은 건드리지 않는다")
    func deleteLengthIsTheWindow() {
        let result = cascade().0.search(tail: "어제 목사님이 태초에 하나님이")
        // 「태초에 하나님이」 = 공백 포함 8자
        #expect(result?.deleteLength == 8)
    }

    @Test("낱말 창은 5개가 상한이다")
    func windowIsCappedAtFive() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "하나 둘 셋 넷 다섯 여섯 일곱")

        // 본문에는 일곱 낱말이 다 있지만 창은 다섯까지
        #expect(result?.matchedQuery == "셋 넷 다섯 여섯 일곱")
        #expect(!searcher.queries.contains { $0.hasPrefix("둘") || $0.hasPrefix("하나") })
        #expect(BibleSearchCascade.wordWindowLimit == 5)
    }

    @Test("낱말 사이 공백을 원문 그대로 들고 간다")
    func preservesOriginalSpacing() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "태초에  하나님이")

        // 공백 둘을 하나로 재조립하면 본문과 어긋난다. 본문은 공백 하나라 붙인 말로 걸린다
        #expect(searcher.queries.contains("태초에  하나님이"))
        #expect(result?.typedText == "태초에  하나님이")
    }

    // MARK: - ★ 말끝 떼기 제거 (사용자 결정 2026-09-21)
    //
    // 아래는 **예전에 2단계(어미 폴백)를 확인하던 테스트를 뒤집은 것**이다. 지우지 않고
    // 뒤집는 이유는 같은 입력이 이제 무엇을 내는지가 이 변경의 계약이기 때문이다 —
    // 다음 사람이 「왜 「사랑해」에 배지가 안 뜨지」 할 때 여기서 답을 찾아야 한다.
    //
    // 근거: `docs/v1.1.0/design-reviews/bible-suffix-strip-critique-A.md`·`-B.md`,
    //       결정 기록 `bible-suffix-strip-removal.md`.

    /// 예전 이름 `trimsSuffixOfLastWord` — 「마지막 낱말에서 어미를 뗀다」를 뒤집었다.
    @Test("★ 마지막 낱말을 자르지 않는다 — 친 그대로만 찾는다")
    func neverStripsSuffix() {
        // 본문에 「사랑」은 있지만 사용자가 친 것은 「사랑해」다.
        let (cascade, searcher) = cascade()
        #expect(cascade.search(tail: "사랑해") == nil)
        #expect(searcher.queries == ["사랑해"])
    }

    /// ★ **받아들인 손실을 명시로 잠근다.**
    ///
    /// 「사랑해」·「감사합니다」는 예전에 각각 517·176건을 자동으로 찾아 줬다.
    /// 이제 안 찾는다. **이것은 버그가 아니라 사용자 결정(2026-09-21)이다.**
    ///
    /// **어간은 친 낱말의 접두사라 지우개 한두 번이면 그대로 나온다** —
    /// 「사랑해」를 치는 도중에 이미 「사랑」 517건 배지가 떠 있었다.
    @Test("★ 받아들인 손실 — 좋은 사례도 이제 안 찾는다", arguments: [
        "사랑해", "사랑합니다", "감사합니다", "기도했어요", "위로해", "용서해",
    ])
    func acceptedLossIsLocked(tail: String) {
        // 어간은 본문에 있다 — 그런데도 nil이어야 한다.
        let (cascade, _) = cascade(sampleVerses + ["감사 위로 용서"])
        #expect(cascade.search(tail: tail) == nil)
    }

    @Test("★ 「하세요」는 배지가 뜨지 않는다 — 이제 자르지 않으니까")
    func haseyoProducesNoBadge() {
        let (cascade, searcher) = cascade(["노래하세 기뻐하세"])
        #expect(cascade.search(tail: "하세요") == nil)
        #expect(!searcher.queries.contains("하세"))
    }

    /// ★ **이 테스트가 「다음 말끝」 회귀를 원천 차단하는 장치다.**
    ///
    /// 캐스케이드가 검색한 문자열은 규칙과 상관없이 전부 꼬리의 **낱말 경계로 잘라 낸 구간**이어야 한다.
    @Test("★ 낱말을 글자 단위로 자른 조각은 절대 검색하지 않는다", arguments: [
        "사랑해", "오십시오", "그러니까", "쓰레기", "아가씨", "자기야", "알았어",
        "어제 목사님이 태초에 하나님이", "하나 둘 셋 넷 다섯 사랑하는자들", "태초에하나님이", "주 이름 으로",
    ])
    func neverQueriesSubwordFragment(tail: String) {
        let (cascade, searcher) = cascade()
        _ = cascade.search(tail: tail)
        #expect(searcher.queries.allSatisfy(Set(BibleSearchCascade.windows(of: tail)).contains))
    }

    /// ★ **이 변경의 핵심 계약.** 찾은 말과 문서에 있는 말이 갈릴 자리가 없어졌다.
    @Test("★ 불변식 — 결과가 나오면 언제나 matchedQuery == typedText", arguments: [
        "사랑", "태초에 하나님이", "어제 목사님이 태초에 하나님이", "태초에  하나님이", "믿음",
        "주 이름 으로", "사랑 을", "오래참음", "하나님 의 사랑",
    ])
    func matchedQueryAlwaysEqualsTypedText(tail: String) {
        let found = cascade().0.search(tail: tail)
        // ★ 이 단언이 없으면 캐스케이드가 망가져 전부 nil이 될 때 **핵심 계약 테스트가 조용히 통과한다.**
        #expect(found != nil)
        guard let result = found else { return }
        #expect(result.matchedQuery == result.typedText)
        #expect(result.deleteLength == result.matchedQuery.count)
        #expect(tail.hasSuffix(result.typedText))
    }

    @Test("낱말 창은 친 구절 그대로 찾는다")
    func wordWindowSearchesVerbatim() {
        let result = cascade().0.search(tail: "어제 태초에 하나님이")
        #expect(result?.matchedQuery == "태초에 하나님이")
        #expect(result?.typedText == "태초에 하나님이")
    }

    // MARK: - ★ 붙인 말 (사장님 결정 2026-12-23)
    //
    // > 「'주 이름 으로' 검색 하면 '이름으로' 띄어쓰기 붙여 검색하는것은 안되는거냐?」

    @Test("★ 앞 창의 붙인 말이 뒤 창의 똑같은 말을 이긴다 — '주 이름 으로'는 '으로'가 아니라 '이름 으로'")
    func earlierJoinedBeatsLaterExact() {
        let (cascade, searcher) = cascade(sampleVerses + ["으로 시작하는 절"])
        let result = cascade.search(tail: "주 이름 으로")

        #expect(result?.matchedQuery == "이름 으로")
        #expect(result?.matches.count == 2)   // '이름으로'가 든 두 절
        #expect(searcher.queries(.exact).contains("으로"))   // 가지치기 1로 훑었지만 답은 아니다
    }

    @Test("★ 같은 창에서 똑같은 말이 있으면 붙인 말을 섞지 않는다")
    func sameWindowExactBlocksJoined() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "사람 예수")

        // 본문에는 '사람 예수'(1절)와 '사람예수'(1절)가 있다 — 똑같은 말 하나만
        #expect(result?.matchedQuery == "사람 예수")
        #expect(result?.matches == [BibleVerseMatch(book: 1, chapter: 1, verse: 8)])
        // 끝 두 낱말의 붙인 말은 가지치기용으로 한 번만 훑었고 결과에 섞이지 않았다
        #expect(searcher.queries(.joined) == ["사람 예수"])
    }

    @Test("창마다 똑같은 말 → 붙인 말 차례다")
    func joinedFollowsExactPerWindow() {
        let (cascade, searcher) = cascade()
        _ = cascade.search(tail: "주의 이름 으로")

        let windowLog = Array(searcher.log.dropFirst(2))   // 가지치기 둘 뒤
        #expect(windowLog.first == .init(rule: .exact, text: "주의 이름 으로"))
        #expect(windowLog.dropFirst().first == .init(rule: .joined, text: "주의 이름 으로"))
    }

    @Test("★ 세 글자는 두 낱말이고 뒤 낱말이 한 글자일 때만 붙인다 — '사랑 을'은 붙임")
    func threeLettersWithOneLetterTailJoins() {
        let result = cascade().0.search(tail: "사랑 을")
        #expect(result?.matchedQuery == "사랑 을")
        #expect(result?.matches.count == 1)
    }

    @Test("★ '오늘 날'은 붙이지 않는다 — '날'은 조사가 아니다(1.6.1), 한 글자 낱말은 똑같은 말로도 안 센다")
    func unfinishedOneLetterTailDoesNotJoin() {
        // 가지치기 2는 끝 두 낱말을 규칙과 무관하게 훑지만 그 결과는 답으로 쓰지 않는다
        #expect(cascade(["오늘날 우리가", "날이 저물매"]).0.search(tail: "오늘 날") == nil)
    }

    @Test("★ '주 기도'는 붙이지 않는다 — 한 글자 + 두 글자는 뜻이 바뀌기 쉽다")
    func oneLetterThenTwoLettersDoesNotJoin() {
        let result = cascade().0.search(tail: "주 기도")
        // 붙이면 '주기도 하고'(1절), 규칙으로 '기도'(똑같은 말)
        #expect(result?.matchedQuery == "기도")
    }

    @Test("한 낱말 창은 붙인 말을 보지 않는다 — 띄운 자리가 없다")
    func singleWordNeverJoins() {
        let (cascade, searcher) = cascade()
        _ = cascade.search(tail: "이름으로")
        _ = cascade.search(tail: "사랑")
        #expect(searcher.queries(.joined).isEmpty)
    }

    @Test("사용자가 붙여 쓴 글자 사이에 본문 공백이 끼면 붙인 말로 안 맞는다 — '사람 아주'는 '아주'")
    func joinedRespectsTypedJoins() {
        let result = cascade().0.search(tail: "사람 아주")
        #expect(result?.matchedQuery == "아주")
        #expect(cascade().0.search(tail: "우리 가서")?.matchedQuery == "가서")
    }

    // MARK: - ★ 줄바꿈은 띄운 자리가 아니다 (진행자 결정 2026-12-23)
    //
    // 꼬리에는 붙여넣은 글의 앞 줄이 남을 수 있다. 줄바꿈을 사이에 둔 말이 붙인 말로 걸리면
    // 그 구절을 넣을 때 지울 글이 줄바꿈 앞 낱말까지라 앞 줄 글이 지워진다.

    @Test("★ 줄바꿈을 사이에 둔 말은 붙인 말로 찾지 않는다 — '믿음(줄바꿈)으로'는 '으로'",
          arguments: ["믿음\n으로", "믿음\r\n으로", "믿음\u{2028}으로", "그 믿음\n으로"])
    func newlineIsNotATypedGap(tail: String) {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: tail)
        #expect(result?.matchedQuery == "으로")
        #expect(result?.typedText == "으로")
        // 줄바꿈 든 창은 붙인 말 단계로 고르지 않는다(가지치기 2의 훑기는 더 넓게 볼 뿐이라 돌아도 된다)
        #expect(searcher.queries(.joined).count <= 1)
    }

    @Test("같은 줄이면 붙인 말이 된다 — '믿음 으로'는 '믿음 으로'")
    func sameLineStillJoins() {
        let result = cascade().0.search(tail: "믿음 으로")
        #expect(result?.matchedQuery == "믿음 으로")
        #expect(result?.matches.count == 1)
        // 앞 줄은 남겨 두고 이 줄 안에서는 붙인다
        #expect(cascade().0.search(tail: "어제\n믿음 으로")?.matchedQuery == "믿음 으로")
    }

    @Test("줄바꿈 든 말의 문턱 — 붙인 말은 아니고, 모두 무시는 전처럼 줄을 넘는다")
    func newlineThreshold() {
        #expect(!SpacedQueryRule.allowsJoining("하나님\n사랑"))
        #expect(!SpacedQueryRule.allowsJoining("사랑\n을"))
        #expect(!SpacedQueryRule.allowsJoining("주의 이름\n으로"))
        #expect(SpacedQueryRule.allowsJoining("하나님 사랑"))
        #expect(SpacedQueryRule.allowsAnywhere("오래\n참음"))
        // '오래(줄바꿈)참음'은 붙인 말이 아니라 마지막 낱말 '참음'(똑같은 말)이 답이다
        #expect(cascade().0.search(tail: "오래\n참음")?.matchedQuery == "참음")
        // 마지막 낱말이 0이면 모두 무시로 가고, 거기서는 줄바꿈도 공백처럼 건넌다(전부터 있던 동작)
        #expect(cascade().0.search(tail: "오\n래참음")?.matchedQuery == "오\n래참음")
    }

    // MARK: - ★ 훑는 도중 취소 — 빈 결과를 0건으로 읽지 않는다

    @Test("★ 끝 두 낱말 훑기 도중 취소되면 마지막 낱말 결과가 아니라 nil — '주 사랑'")
    func cancelDuringLastTwoJoinedIsNil() async {
        // 훑기 차례: 0 = '사랑' 똑같은 말(가지치기 1), 1 = '주 사랑' 붙인 말(가지치기 2)
        let searcher = CancellingSearcher(sampleVerses, cancelAt: 1)
        let cascade = BibleSearchCascade(searcher: searcher)
        let result = await Task { cascade.search(tail: "주 사랑") }.value
        #expect(result == nil)
        #expect(searcher.scans == 2)
    }

    @Test("★ 어느 훑기에서 취소되든 nil이다 — 가지치기 둘·창 돌기·모두 무시 모두",
          arguments: ["주 사랑", "어제 목사님이 태초에 하나님이", "이 그 저 내 네", "회식 오래참음", "오\n래참음", "믿음\n으로"])
    func cancelAtAnyScanIsNil(tail: String) async {
        let counter = CancellingSearcher(sampleVerses, cancelAt: nil)
        _ = BibleSearchCascade(searcher: counter).search(tail: tail)
        #expect(counter.scans >= 1)
        for index in 0..<counter.scans {
            let searcher = CancellingSearcher(sampleVerses, cancelAt: index)
            let cascade = BibleSearchCascade(searcher: searcher)
            let result = await Task { cascade.search(tail: tail) }.value
            #expect(result == nil, "취소한 훑기 \(index)")
            #expect(searcher.scans == index + 1, "취소 뒤 더 훑지 않는다")
        }
    }

    // MARK: - ★ 가지치기 둘 (진행자 결정 2026-12-23)

    @Test("★ 가지치기 1 — 마지막 낱말이 0이면 곧장 모두 무시로 간다")
    func lastWordMissGoesToAnywhere() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "하나 둘 셋 오래참음")

        #expect(result?.matchedQuery == "오래참음")
        #expect(searcher.queries(.exact) == ["오래참음"])
        #expect(searcher.queries(.joined).isEmpty)
    }

    @Test("★ 가지치기 1의 '모름' — 마지막 낱말이 한 글자면 가지치지 않는다")
    func oneLetterLastWordIsUnknownNotZero() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "회식 사랑 을")

        // '을'은 찾지 않는다(두 글자 미만) — 0으로 보면 곧장 모두 무시로 가 '사랑 을'(3글자)이 사라진다
        #expect(!searcher.queries.contains("을"))
        #expect(result?.matchedQuery == "사랑 을")
    }

    @Test("★ 가지치기 2 — 끝 두 낱말 붙인 말이 0이면 마지막 낱말의 똑같은 말이 답")
    func lastTwoJoinedMissAnswersLastWord() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "하나 둘 셋 회식 기도")

        #expect(result?.matchedQuery == "기도")
        #expect(searcher.log == [.init(rule: .exact, text: "기도"), .init(rule: .joined, text: "회식 기도")])
    }

    @Test("★ 최악은 본문 훑기 11회 — 마지막 낱말이 한 글자이고 끝 두 낱말이 한 글자씩일 때")
    func worstCaseIsElevenScans() {
        // 끝 두 낱말 '마 바'는 붙여서 걸리지만(본문 '마바') 두 글자라 답이 못 된다
        let (cascade, searcher) = cascade()
        #expect(cascade.search(tail: "하나 둘 다라 마 바") == nil)
        #expect(searcher.queries.count == 11)
        // 붙인 말 1(가지치기) + 창5~3 똑같은 말·붙인 말 6 + 창2 똑같은 말 1 + 모두 무시 창5~3
        #expect(searcher.queries(.anywhere).count == 3)
    }

    @Test("마지막 낱말이 두 글자 이상이면 최악 9회")
    func worstCaseWithKnownLastWordIsNine() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "가나 다라 마사 넷 다섯")

        #expect(result?.matchedQuery == "넷 다섯")
        #expect(searcher.queries.count == 9)
    }

    @Test("마지막 낱말이 0이면 6회 — 똑같은 말 1 + 모두 무시 5")
    func allMissIsSixScans() {
        let (cascade, searcher) = cascade()
        #expect(cascade.search(tail: "하나둘 셋넷 다섯여섯 일곱여덟 아홉열하나") == nil)
        #expect(searcher.queries.count == 6)
        #expect(searcher.queries(.anywhere).count == 5)
    }

    /// ★ **가지치기가 결과를 바꾸지 않는다** — 가지치지 않은 차례(설계 2절 그대로)와 낱말 목록으로 만든
    /// 꼬리 수백 개에서 견준다. 한 글자 마지막 낱말·이중 띄어쓰기·줄바꿈 낀 꼬리를 섞는다.
    @Test("★ 가지치기한 결과 = 가지치지 않은 차례의 결과 (꼬리 수백 개)")
    func pruningMatchesUnprunedOrder() {
        let tails = generatedTails()
        #expect(tails.count >= 900)

        var stages: [String: Int] = [:]
        var mismatches = 0
        for tail in tails {
            let pruned = CorpusSearcher(sampleVerses)
            let reference = CorpusSearcher(sampleVerses)
            let got = BibleSearchCascade(searcher: pruned).search(tail: tail)
            let want = unprunedSearch(tail: tail, searcher: reference)
            if got != want { mismatches += 1 }
            // 같은 질의를 같은 규칙으로 두 번 훑지 않는다
            if Set(pruned.log).count != pruned.log.count { mismatches += 1 }
            if pruned.queries.count > 11 { mismatches += 1 }
            stages[stage(of: want, in: reference), default: 0] += 1
        }
        // 사용자 글이 아니지만 꼬리를 출력에 남기지 않는다 — 수만 본다
        #expect(mismatches == 0)
        // 견준 꼬리에 단계가 고루 들어 있어야 시험이 뜻이 있다
        #expect(stages["똑같은", default: 0] >= 50)
        #expect(stages["붙인", default: 0] >= 20)
        #expect(stages["무시", default: 0] >= 5)
        #expect(stages["없음", default: 0] >= 20)
    }

    // MARK: - ★ 모두 무시 (사용자 지시 2026-09-21)
    //
    // > 「오래참음을 입력 하면 나오지 않고 오래 참음 이라고 타이핑 하면 나오는데
    // >  띄어쓰기를 해야 나온다 띄어쓰기 하지 않아도 나왔으면 좋겠다」

    /// ★ 똑같은 말이 1건이라도 있으면 모두 무시는 **아예 안 돈다** — 「아주」 같은 기존 결과가 안 늘어난다.
    @Test("★ 똑같은 말이 1건이라도 있으면 모두 무시를 안 돌린다")
    func exactResultSuppressesLoosePass() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "아주")

        #expect(result?.matches.count == 1)          // '사람아 주'는 섞이지 않았다
        #expect(searcher.queries(.anywhere).isEmpty)
    }

    @Test("앞 단계가 전부 0이어야 모두 무시가 돈다")
    func loosePassRunsOnlyWhenExactFails() {
        let (cascade, searcher) = cascade()
        let result = cascade.search(tail: "오래참음")

        #expect(result?.matches.count == 1)
        #expect(searcher.queries(.anywhere) == ["오래참음"])
        #expect(searcher.queries.count <= 11)
    }

    @Test("★ 「오래참음」이 본문의 「오래 참음」을 찾는다")
    func spaceInsensitiveFindsSpacedVerse() {
        let result = cascade().0.search(tail: "오래참음")
        // ★ 공백을 뺀 문자열을 넣지 않는다 — 꼬리 원문 그대로다
        #expect(result?.matchedQuery == "오래참음")
        #expect(result?.typedText == "오래참음")
    }

    @Test("★ 공백을 빼고 4자 미만이면 모두 무시를 안 돌린다", arguments: ["그건", "이거", "말이야", "가 나"])
    func shortCandidatesSkipLoosePass(tail: String) {
        let (cascade, searcher) = cascade()
        _ = cascade.search(tail: tail)
        #expect(searcher.queries(.anywhere).isEmpty)
    }

    @Test("딱 4자면 모두 무시를 돌린다")
    func fourCharactersRunsLoosePass() {
        let (cascade, searcher) = cascade([])
        _ = cascade.search(tail: "오래참음")
        #expect(searcher.queries(.anywhere) == ["오래참음"])
        #expect(BibleSearchCascade.minimumSpaceInsensitiveLength == 4)
        #expect(SpacedQueryRule.minimumJoinedLength == 4)
    }

    @Test("공백은 길이에서 빼고 센다 — 「오래 참음」은 4자다")
    func lengthIgnoresSpaces() {
        let (cascade, searcher) = cascade([])
        _ = cascade.search(tail: "오래 참음")
        #expect(searcher.queries(.anywhere).contains("오래 참음"))
    }

    @Test("모두 무시 결과에도 matchedQuery == typedText 불변식이 산다")
    func invariantHoldsForLooseResults() {
        let result = cascade().0.search(tail: "어제 태초에하나님이")
        #expect(result?.matchedQuery == "태초에하나님이")
        #expect(result?.matchedQuery == result?.typedText)
    }

    // MARK: - 2글자 미만

    @Test("2글자 미만은 스캔을 아예 안 돌린다", arguments: ["이", "주", "", "  "])
    func shortTailIsNeverScanned(tail: String) {
        let (cascade, searcher) = cascade()
        #expect(cascade.search(tail: tail) == nil)
        #expect(searcher.queries.isEmpty)
    }

    @Test("한 낱말 꼬리는 그 낱말 하나만 검색한다")
    func singleWordTailQueriesOnce() {
        let (cascade, searcher) = cascade()
        _ = cascade.search(tail: "사랑해")
        #expect(searcher.queries == ["사랑해"])
    }

    // MARK: - 실패

    @Test("전부 실패하면 nil이다 — 배지 없음")
    func noMatchReturnsNil() {
        #expect(cascade().0.search(tail: "어제 회식했다") == nil)
    }

    // MARK: - 끝 공백 (사장님 결정 2026-11-10 — 띄어쓰기 치면 배지 숨김)

    @Test("★ 꼬리가 공백·개행으로 끝나면 스캔하지 않는다 — 배지 없음",
          arguments: ["엘리사 ", "엘리사  ", "엘리사\n", "엘리사\t", "엘리사\u{3000}", "태초에 하나님이 "])
    func trailingWhitespaceHidesBadge(tail: String) {
        let (cascade, searcher) = cascade(["선지자 엘리사", "태초에 하나님이"])
        #expect(cascade.search(tail: tail) == nil)
        #expect(searcher.queries.isEmpty)
    }

    @Test("공백 없이 끝나면 그대로 찾는다 — 낱말 사이 공백은 상관없다", arguments: ["엘리사", "선지자의 엘리사"])
    func noTrailingWhitespaceStillSearches(tail: String) {
        let result = cascade(["엘리사가 가니라"]).0.search(tail: tail)
        #expect(result?.typedText == "엘리사")
        #expect(tail.hasSuffix(result?.typedText ?? "x"))   // 패널 가드·구절 삽입의 꼬리 정합이 성립한다
    }

    @Test("붙여 친 경우는 낱말 하나로 떨어진다")
    func noSpacesFallsBackToSingleToken() {
        let (cascade, searcher) = cascade([])
        _ = cascade.search(tail: "태초에하나님이")
        // 똑같은 말로 한 번, 0건이라 모두 무시로 한 번 — 이 두 번째가 2026-09-21 사용자 요청을 푸는 자리다
        #expect(searcher.log == [.init(rule: .exact, text: "태초에하나님이"), .init(rule: .anywhere, text: "태초에하나님이")])
    }

    @Test("기본 상한이 999+ 규칙과 맞물린다")
    func defaultLimitMatchesBadgeCap() {
        #expect(BibleSearchCascade.defaultResultLimit > 999)
    }

    @Test("상한을 그대로 넘겨 준다")
    func passesResultLimitThrough() {
        let verses = (1...10).map { "사랑은 오래 참고 \($0)" }
        let result = BibleSearchCascade(searcher: CorpusSearcher(verses), resultLimit: 3).search(tail: "사랑은")
        #expect(result?.matches.count == 3)
    }
}

// MARK: - 꼬리 만들기

/// 가짜 본문 낱말 + 본문에 없는 낱말 + 한 글자 낱말 + 붙여 친 낱말. 꼬리는 1~6낱말, 사이는 공백 하나가 대부분이고
/// 가끔 이중 띄어쓰기·줄바꿈.
private func generatedTails() -> [String] {
    let corpusWords = Set(sampleVerses.flatMap { $0.split(separator: " ").map(String.init) })
    let extra = [
        "주", "을", "가", "내", "의", "자", "이", "는", "으로", "이름", "하는", "사랑", "하나님", "기도", "예수",
        "사람", "아주", "우리", "가서", "오래참음", "이름으로", "주의", "믿음", "회식", "목사님", "그", "저", "네",
        "마", "바", "다라", "주기도", "서서", "참음", "오래", "사랑을", "나의", "목자", "시니",
    ]
    let vocabulary = (corpusWords.sorted() + extra)
    var state: UInt64 = 0x2026_1223
    func next(_ bound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(bound))
    }
    var tails: [String] = []
    for _ in 0..<600 {
        let count = 1 + next(6)
        var tail = ""
        for index in 0..<count {
            if index > 0 {
                let roll = next(20)
                tail += roll == 0 ? "\n" : roll == 1 ? "  " : " "
            }
            tail += vocabulary[next(vocabulary.count)]
        }
        tails.append(tail)
    }
    // 본문 절에서 낱말 몇 개를 떼어 띄어쓰기를 흔든 꼬리 — 붙인 말·모두 무시가 나오게
    let verseWords = sampleVerses.map { $0.split(separator: " ").map(String.init) }
    for _ in 0..<400 {
        let words = verseWords[next(verseWords.count)]
        let start = next(words.count)
        let length = 1 + next(min(4, words.count - start))
        var pieces: [String] = []
        for word in words[start..<(start + length)] {
            let roll = next(4)
            if roll == 0, word.count >= 2 {
                // 낱말 안을 띄운다 → 붙인 말로만 맞는 꼬리
                let cut = word.index(word.startIndex, offsetBy: 1 + next(word.count - 1))
                pieces += [String(word[..<cut]), String(word[cut...])]
            } else if roll == 1, let previous = pieces.popLast() {
                // 앞 낱말과 붙인다 → 모두 무시로만 맞는 꼬리
                pieces.append(previous + word)
            } else {
                pieces.append(word)
            }
        }
        let separator = next(10)
        var tail = pieces.joined(separator: separator == 0 ? "  " : separator == 1 ? "\n" : " ")
        for _ in 0..<next(3) { tail = vocabulary[next(vocabulary.count)] + " " + tail }
        tails.append(tail)
    }
    // 가지치지 않은 차례가 뒤집히기 쉬운 손꼽은 꼬리
    tails += ["주 이름 으로", "주의 이름 으로", "하나님 의 사랑", "사랑 하는 자", "너는 내 사랑 을", "주 기도",
              "사람 아주", "우리 가서", "이름 이", "포도주 사람 예수", "하나 둘 다라 마 바", "이름  으로", "주의\n이름 으로",
              "믿음\n으로", "하나님의\n사랑", "사랑\n을", "주의 이름\n으로", "그 믿음\n으로", "오래\n참음", "오\n래참음"]
    return tails
}

/// 기준 결과가 어느 단계에서 났나 — 기준 대역의 마지막 질의 규칙.
private func stage(of result: BibleSearchResult?, in searcher: CorpusSearcher) -> String {
    guard result != nil, let last = searcher.log.last else { return "없음" }
    return last.rule.rawValue
}
