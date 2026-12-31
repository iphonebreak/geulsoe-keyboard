import Foundation
import Testing
import TadakDomain
@testable import TadakData

/// 붙인 말 — 사용자가 **띄운 자리에서만** 본문 띄어쓰기가 있어도·없어도 맞는다. 실데이터 `bible.tdb` 기준.
///
/// > 「'주 이름 으로' 검색 하면 '이름으로' 띄어쓰기 붙여 검색하는것은 안되는거냐?」 → 「1.6.0에서 둘 다 고치자」
/// > (사장님, 2026-12-23)
///
/// 설계 `docs/v1.6.0/design-reviews/joined-space-search.md` 3-1절 표를 그대로 고정한다.
@Suite("성경 검색 붙인 말")
struct BibleJoinedSpaceTests {

    private let repository = BundledBibleRepository()
    private let searcher: BundledBibleSearcher

    init() { searcher = repository.makeSearcher() }
    private let all = 10_000

    // MARK: - 스캐너 규칙

    @Test("★ '이름 으로'가 본문 '이름으로'를 찾는다 — 띄운 자리는 공백이 없어도 맞는다")
    func joinsTypedGap() {
        #expect(searcher.search("이름 으로", limit: all).isEmpty)
        #expect(searcher.searchJoiningTypedSpaces("이름 으로", limit: all).count == 160)
    }

    @Test("띄운 자리는 여러 칸이어도 같다", arguments: ["이름 으로", "이름  으로", "이름\t으로"])
    func severalTypedSpaces(query: String) {
        #expect(searcher.searchJoiningTypedSpaces(query, limit: all).count == 160)
    }

    @Test("★ 붙여 쓴 글자 사이에 본문 공백이 끼면 안 맞는다 — '사람 아주'는 '사람아 주'에, '우리 가서'는 '우리가 서서'에",
          arguments: ["사람 아주", "우리 가서"])
    func typedJoinsStayJoined(query: String) {
        // 모두 무시로는 걸린다 — 그 자리가 본문에 있다
        #expect(!searcher.searchIgnoringSpaces(query, limit: all).isEmpty)
        #expect(searcher.searchJoiningTypedSpaces(query, limit: all).isEmpty)
    }

    @Test("똑같은 말 ⊂ 붙인 말 ⊂ 모두 무시", arguments: ["사람 예수", "주의 이름으로", "하나님 의 사랑", "사랑 하는 자"])
    func rulesNest(query: String) {
        let exact = Set(searcher.search(query, limit: all))
        let joined = Set(searcher.searchJoiningTypedSpaces(query, limit: all))
        let anywhere = Set(searcher.searchIgnoringSpaces(query, limit: all))
        #expect(exact.isSubset(of: joined))
        #expect(joined.isSubset(of: anywhere))
    }

    @Test("편집 안내 절은 붙인 말에서도 빠진다")
    func editorialNoticesExcluded() {
        #expect(searcher.searchJoiningTypedSpaces("포함 되어 있음", limit: all).isEmpty)
    }

    @Test("한 낱말이면 똑같은 말과 같다 — 랭킹(정의형 포함)도 같다")
    func singleWordEqualsExact() {
        #expect(searcher.searchJoiningTypedSpaces("믿음", limit: all) == searcher.search("믿음", limit: all))
    }

    @Test("정의형 판정은 실제 소비 길이로 본다 — '믿 음'으로 찾아도 히브리서 11:1이 1위")
    func definitionalUsesConsumedLength() {
        #expect(searcher.searchJoiningTypedSpaces("믿 음", limit: all).first == BibleVerseMatch(book: 58, chapter: 11, verse: 1))
    }

    @Test("공백 뺀 2글자 미만은 붙인 말도 안 돈다", arguments: ["이", "주", "", " ", "주 "])
    func shortQueryRefused(query: String) {
        #expect(searcher.searchJoiningTypedSpaces(query, limit: all).isEmpty)
    }

    // MARK: - ★ 3-1절 표 — 캐스케이드를 거친 결과

    @Test("★ 바뀌는 것 — 앞 낱말을 빼기 전에 붙여서도 찾는다", arguments: [
        ("주 이름 으로", "이름 으로", 160),
        ("이름 으로", "이름 으로", 160),
        ("주의 이름 으로", "주의 이름 으로", 26),
        ("믿음 으로", "믿음 으로", 59),
        ("하나님 의 사랑", "하나님 의 사랑", 11),
        ("사랑 하는 자", "사랑 하는 자", 103),
        ("사랑 을", "사랑 을", 45),
        ("이름 이", "이름 이", 98),
        ("여호와 는 나의 목자 시니", "여호와 는 나의 목자 시니", 1),
    ])
    func changedResults(tail: String, query: String, count: Int) {
        let result = cascade(tail)
        #expect(result?.query == query)
        #expect(result?.count == count)
    }

    @Test("★ 그대로인 것 — 결과와 차례가 바뀌지 않는다", arguments: [
        ("사람 예수", "사람 예수", 5),
        ("포도주 사람 예수", "사람 예수", 5),
        ("오래참음", "오래참음", 9),
        ("오래 참음", "오래 참음", 9),
        ("주의 이름으로", "주의 이름으로", 26),
        ("아주", "아주", 41),
        ("사람 아주", "아주", 41),
    ])
    func unchangedResults(tail: String, query: String, count: Int) {
        let result = cascade(tail)
        #expect(result?.query == query)
        #expect(result?.count == count)
    }

    @Test("그대로인 것 — 마지막 낱말로 내려간다", arguments: [("너는 가라", "가라"), ("우리 가서", "가서")])
    func unchangedFallsToLastWord(tail: String, lastWord: String) {
        let result = cascade(tail)
        #expect(result?.query == lastWord)
        #expect(result?.count == searcher.search(lastWord, limit: 1_000).count)   // 캐스케이드 상한(999+)
    }

    /// ★ 줄바꿈은 띄운 자리가 아니다(진행자 결정 2026-12-23) — 꼬리에 남은 붙여넣은 글의 앞 줄을 지우지 않게.
    @Test("★ 줄바꿈을 사이에 둔 말은 전처럼 마지막 낱말로 — '하나님(줄바꿈)사랑'은 '사랑' 517",
          arguments: [("하나님\n사랑", "사랑", 517), ("믿음\n으로", "으로", nil), ("주의 이름\n으로", "으로", nil)])
    func newlineFallsToLastWord(tail: String, lastWord: String, count: Int?) {
        let result = cascade(tail)
        #expect(result?.query == lastWord)
        #expect(result?.count == (count ?? searcher.search(lastWord, limit: 1_000).count))
        // 스캐너의 붙인 말은 줄바꿈도 띄운 자리로 본다 — 문턱이 막지 않았다면 줄을 건너 걸렸을 말이다
        #expect(!searcher.searchJoiningTypedSpaces(tail, limit: 1_000).isEmpty)
    }

    @Test("같은 줄이면 붙인 말이 된다 — '어제(줄바꿈)믿음 으로'는 '믿음 으로' 59")
    func sameLineStillJoins() {
        let result = cascade("어제\n믿음 으로")
        #expect(result?.query == "믿음 으로")
        #expect(result?.count == 59)
    }

    /// ★ `KeyboardCore.SpacedQueryRule.joinableSingleLetterEndings`와 같은 목록 — TadakData는 KeyboardCore를 import하지 못한다.
    /// 이 시험 모듈의 사본은 이것 하나다 — `BibleSearchBenchmark`의 차례 사본도 이 목록을 쓴다.
    static let joinableEndings: Set<Character> = ["을", "를", "이", "가", "은", "는", "의", "에", "도", "로",
                                                   "과", "와", "만", "아", "야", "여", "께", "님", "으"]

    // MARK: - ★ 1.6.1 세 글자 문턱 — 뒤 글자가 조사나 '님'일 때만

    @Test("★ 1.6.1 그대로인 세 글자 — 뒤 글자가 조사나 '님'", arguments: [
        ("사랑 을", "사랑 을", 45), ("이름 이", "이름 이", 98), ("하나 님", "하나 님", 1_000),
        // '으'(진행자 결정 2026-12-30) — '이름 으로'를 치는 도중 '로' 전에도 수가 붙어 있다(1.6.0과 같은 수)
        ("이름 으", "이름 으", 160), ("사랑 으", "사랑 으", 10),
        ("주 이름 으", "이름 으", 160), ("주의 사랑 으", "사랑 으", 10),
    ])
    func threeLetterParticleUnchanged(tail: String, query: String, count: Int) {
        let result = cascade(tail)
        #expect(result?.query == query)
        #expect(result?.count == count)
    }

    @Test("★ 1.6.1 붙이지 않는 세 글자 — '오늘 날'은 '오늘날' 209절을 띄우던 것", arguments: [
        "오늘 날", "기도 나", "삼가 고", "바다 보", "아파 하",
    ])
    func threeLetterUnfinishedWordNoResult(tail: String) {
        #expect(!searcher.searchJoiningTypedSpaces(tail, limit: all).isEmpty)   // 붙이면 걸리는 말이다
        #expect(cascade(tail) == nil)                                           // 한 글자 낱말은 똑같은 말로도 안 센다
    }

    /// 캐스케이드의 **가지치지 않은 차례**를 옮긴 것 — TadakData는 의존성 방향 때문에 KeyboardCore를 import하지 못한다.
    ///
    /// ★ `KeyboardCore.BibleSearchCascade`와 같은 차례여야 한다. 가지치기한 캐스케이드가 이 차례와 결과가 같다는 것은
    /// `KeyboardCoreTests/BibleSearchCascadeTests.pruningMatchesUnprunedOrder`가 지킨다. 문턱(세 글자 규칙)은
    /// `KeyboardCore.SpacedQueryRule`과 같은 값이다.
    private func cascade(_ tail: String) -> (query: String, count: Int)? {
        let words = tail.split(whereSeparator: { $0.isWhitespace })
        guard let lastWord = words.last else { return nil }
        let windows = (1...min(words.count, 5)).map {
            String(tail[words[words.count - $0].startIndex..<lastWord.endIndex])
        }
        func letters(_ text: String) -> Int { text.filter { !$0.isWhitespace }.count }
        func allowsJoining(_ text: String) -> Bool {
            guard !text.contains(where: \.isNewline) else { return false }   // 줄바꿈은 띄운 자리가 아니다
            let parts = text.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { return false }
            return letters(text) >= 4
                || (letters(text) == 3 && parts.count == 2 && parts[1].count == 1 && Self.joinableEndings.contains(parts[1].first!))
        }
        for candidate in windows.reversed() {
            if candidate.count >= 2 {
                let hits = searcher.search(candidate, limit: 1_000)
                if !hits.isEmpty { return (candidate, hits.count) }
            }
            if allowsJoining(candidate) {
                let hits = searcher.searchJoiningTypedSpaces(candidate, limit: 1_000)
                if !hits.isEmpty { return (candidate, hits.count) }
            }
        }
        for candidate in windows.reversed() where letters(candidate) >= 4 {
            let hits = searcher.searchIgnoringSpaces(candidate, limit: 1_000)
            if !hits.isEmpty { return (candidate, hits.count) }
        }
        return nil
    }
}
