import TadakDomain

/// 꼬리에서 성경 검색어를 찾아낸 결과 — 무엇으로 찾았고, ✕가 얼마를 지워야 하는가.
public struct BibleSearchResult: Equatable, Sendable {

    /// 실제로 스캔에 쓴 문자열 — 꼬리에서 낱말 창으로 잘라 낸 **원문 그대로**(공백 포함).
    public let matchedQuery: String

    /// 문서 꼬리에 **실제로 들어 있는** 원문 — ✕가 지우고, 구절 삽입이 걷어낼 구간이다.
    ///
    /// ## ★ 이제 `matchedQuery`와 **항상 같다** (말끝 떼기 제거, 2026-09-21)
    ///
    /// 예전에는 달랐다 — 「사랑해」를 치고 「사랑」으로 맞으면 찾은 말과 지울 말이 갈렸다.
    /// **말끝 떼기를 없애면서 그 경우가 사라졌다.** 캐스케이드는 사용자가 친 문자열을
    /// 자르지 않고 그대로만 찾으므로 두 값이 갈릴 자리가 없다.
    /// 이 불변식은 `BibleSearchCascadeTests`가 잠근다.
    ///
    /// **그래도 프로퍼티는 둘 다 남긴다** — 하나로 합치는 것은 삽입 경로·UI까지 건드리는
    /// 별개 리팩터링이고, 의미가 다른 두 개념(찾은 말 / 문서에 있는 말)을 이름 하나로 뭉개면
    /// 나중에 되살리기 어렵다.
    ///
    /// 삽입 경로(`InputController.insertSnippet`)의 꼬리 정합 검사가 이 값으로 성립한다.
    public let typedText: String

    /// 꼬리 끝에서 지울 **글자 수**.
    public var deleteLength: Int { typedText.count }

    /// 랭킹 순으로 정렬된 절 주소들. 본문은 화면에 그려지는 행에서만 읽는다.
    public let matches: [BibleVerseMatch]

    public init(matchedQuery: String, typedText: String, matches: [BibleVerseMatch]) {
        self.matchedQuery = matchedQuery
        self.typedText = typedText
        self.matches = matches
    }
}

/// 입력 꼬리 → 성경 검색어. **낱말 창을 좁혀 가며 사용자가 친 말을 찾는다.**
///
/// 설계 원문: `docs/v1.1.0/design-reviews/v1.1.0-plan-v5.md` 3-1절
/// (2단계 「말끝 떼기」는 2026-09-21 제거 — `bible-suffix-strip-removal.md`),
/// 붙인 말·차례·가지치기는 `docs/v1.6.0/design-reviews/joined-space-search.md`(2026-12-23).
///
/// ## ★ 불변식 — 사용자가 친 말을 몰래 다른 말로 바꾸지 않는다
///
/// 이 캐스케이드가 검색하는 문자열은 **언제나 꼬리의 낱말 경계로 잘라 낸 구간**이다.
/// 낱말을 글자 단위로 자른 조각은 **절대 검색하지 않는다.** 그래서 결과의
/// `matchedQuery`와 `typedText`가 항상 같고, 배지에 뜬 숫자는 **사용자가 보고 있는 말**의 건수다.
/// 붙인 말·모두 무시로 찾아도 결과에 넣는 것은 **꼬리 원문**(띄어쓰기 그대로)이다.
///
/// 예전에는 1단계가 전부 실패하면 마지막 낱말의 끝을 1~3자 떼어 다시 찾았다(「말끝 떼기」).
/// 사람들이 실제로 치는 낱말 3,000개 중 **424개(14.1%)** 에서 발동했고 그중 **24%가 확실히 나빴다** —
/// 「쓰레기」→「쓰레」·「아가씨」→「아가」·「오십시오」→「오십」. 막으려고 붙였던 조사 결합 검사는
/// **전제 자체가 한국어에서 거짓**이었다(「을」·「은」은 관형사형 어미이기도 하다).
/// 근거: `docs/v1.1.0/design-reviews/bible-suffix-strip-critique-A.md`·`-B.md`.
///
/// ## ★ 붙여 친 경우 — 한계였다가 2026-09-21에 닫혔다
///
/// 예전 주석은 「태초에하나님이」처럼 공백 없이 친 경우를 *"형태소 분석 없이는 낱말 경계를 알 수
/// 없어서 **받아들이기로 한 한계**"* 라고 적었다. **사용자가 그 한계를 뒤집었다:**
///
/// > 「오래참음을 입력 하면 나오지 않고 오래 참음 이라고 타이핑 하면 나오는데 띄어쓰기를 해야
/// > 나온다 띄어쓰기 하지 않아도 나왔으면 좋겠다」
///
/// 형태소 분석을 들이지 않고 닫았다 — **공백만 무시하고 같은 글자를 같은 순서로** 찾는다.
/// 말끝 떼기처럼 *다른 낱말*로 바꾸는 것이 아니므로 오전에 잠근 불변식
/// (*사용자가 친 말을 몰래 다른 말로 바꾸지 않는다*)은 그대로다.
/// 채움글 단축어가 이미 띄어쓰기를 안 보는 것(`SnippetEntry.normalizedTrigger`)과 같은 결이다.
///
/// ## ★ 띄어 친 경우 — 2026-12-23
///
/// > 「'주 이름 으로' 검색 하면 '이름으로' 띄어쓰기 붙여 검색하는것은 안되는거냐?」(사장님)
///
/// 예전 차례(창 다섯~하나 똑같은 말을 다 본 뒤 전부 0일 때만 모두 무시)는 '주 이름 으로'를 '으로'(999+)까지
/// 내렸다. 이제 **앞 낱말을 빼기 전에, 사용자가 띄운 자리를 붙여서도 찾는다**(붙인 말 — `SpacedQueryRule`).
///
/// ## ★ 차례 — 창마다 똑같은 말 → 붙인 말, 맨 끝에 모두 무시
///
/// `창5 똑같은 말 → 창5 붙인 말 → 창4 똑같은 말 → 창4 붙인 말 → … → 창1 똑같은 말 → (창5~1 모두 무시)`
///
/// - **같은 창에서 똑같은 말이 하나라도 있으면 붙인 말을 섞지 않는다** — 섞으면 '내 가'(똑같은 말 9절)가
///   '내가'로 크게 불어난다. 결과는 언제나 **한 창의 한 규칙**이다.
/// - **앞 창의 붙인 말은 뒤 창의 똑같은 말을 이긴다** — '주 이름 으로'는 '으로'가 아니라 '이름 으로'(160).
/// - **모두 무시는 맨 마지막이다** — 모두 무시만 쓰면 지금 되는 것이 오염된다(사전 3,000 낱말 전수에서
///   13.6%가 건수가 늘었다 — 「아주」 41 → 97건처럼 **낱말 경계를 넘어** 걸린 것). 붙인 말은 사용자가 띄운
///   자리만 풀어 주므로 '아주'처럼 붙여 친 말은 그대로다('사람 아주'는 '사람아 주'에 안 맞고 '아주' 41).
/// - 창 하나짜리는 띄운 자리가 없어 붙인 말을 보지 않는다. 길이 문턱은 `SpacedQueryRule`(채움글과 공용).
///
/// ## ★ 가지치기 둘 — 결과가 바뀌지 않는 것만 (진행자 결정 2026-12-23)
///
/// 차례만 바꾸면 훑기가 최대 14회(똑같은 말 5 + 붙인 말 4 + 모두 무시 5)로 는다. 그래서 먼저 둘을 훑는다.
/// 둘 다 **본문의 성질**(긴 창이 걸리면 그 꼬리 쪽 짧은 창도 걸린다 — `BibleVerseSearching` 끝 주석)에 기대며,
/// 가지치지 않은 차례와 결과가 같다는 것은 `BibleSearchCascadeTests`가 낱말 목록 꼬리 수백 개로 견준다.
///
/// 1. **마지막 낱말을 똑같이 찾아 0이면** 긴 창의 똑같은 말·붙인 말도 0이다(긴 창에 맞으면 그 끝에 마지막
///    낱말이 그대로 있다) → 곧장 모두 무시. **마지막 낱말이 두 글자 미만('사랑 을'의 '을')이면 찾지 않으므로
///    '0'이 아니라 '모름'이다 — 가지치지 않는다.**
/// 2. **마지막 두 낱말을 붙여 찾아 0이면** 더 긴 창의 붙인 말·똑같은 말도 0이다(똑같은 말 ⊂ 붙인 말, 긴 창의
///    붙인 말은 끝 두 낱말의 붙인 말을 품는다) → 마지막 낱말의 똑같은 말이 답(모름이면 모두 무시).
///    이 훑기는 세 글자 규칙에 걸려도 **가지치기용으로** 돈다 — 그때 그 결과는 답으로 쓰지 않는다.
///
/// 모두 무시를 짧은 창부터 올라가는 셋째 가지치기는 넣지 않았다(전부 0인 꼬리에서만 이득이고 차례가 거꾸로라 읽기 어렵다).
///
/// ## 최악 11회 (가지치기 전 14회, 예전 10회)
///
/// - 마지막 낱말이 0 → 1 + 모두 무시 5 = **6회**.
/// - 끝 두 낱말 붙인 말이 0 → **2회**.
/// - 둘 다 걸림 → 2 + 창5~3 똑같은 말·붙인 말 6 + 창2 똑같은 말 1 = **9회**(창1·창2 붙인 말은 앞의 둘을 다시 쓴다).
/// - **마지막 낱말이 한 글자(모름)이고 끝 두 낱말이 걸리지만 세 글자 규칙에 걸림**('이 그 저 내 네'처럼 끝 두 낱말이 모두 한 글자)
///   → 1 + 7 + 모두 무시 3(창5~3 — 창2·창1은 4글자가 안 된다) = **11회**. 설계 표의 '9회'는 셋째 가지치기까지 넣은 값이다.
///
/// ★ **「프레임 예산의 35%」는 더 이상 현행 결론이 아니다** (2026-09-21 정정, 반론자2).
/// 그 문장은 스캔이 주 스레드에서 돌던 때의 것이고, 지금은 `BibleSearchScheduler`가
/// 스캔을 `Task.detached`로 낸다 — **주 스레드를 막는 시간이 아니다.**
/// 지금 이 숫자가 뜻하는 것은 **결과가 배지에 뜨기까지의 지연**이다.
/// 꼬리별 실측은 `BibleSearchBenchmark`,
/// 근거는 `docs/v1.1.0/design-reviews/bible-space-insensitive-search.md`·`docs/v1.6.0/design-reviews/joined-space-search.md`.
public struct BibleSearchCascade: Sendable {

    /// 낱말 창 상한. **실기 실측 뒤 조정 가능한 값이지 고정 상수가 아니다**(계획서 3-2절).
    public static let wordWindowLimit = 5

    /// 이 길이 미만은 스캔하지 않는다 — 「이」 하나가 24,640건이라 결과로서 의미가 없다.
    public static let minimumQueryLength = 2

    /// ★ **띄어쓰기 무시(모두 무시) 스캔의 최소 길이**(공백 제외 글자 수) — 근거는 `SpacedQueryRule.minimumAnywhereLength`.
    ///
    /// 공백을 뺀 구절은 **낱말 둘 이상**이고 한국어 낱말은 대개 2자 이상이므로 **최소 2+2 = 4자**다.
    /// 이 상한으로 헛것 87개 중 **82개가 걸러지고** 사용자가 신고한 「오래참음」(4자)·「태초에하나님이」(7자)는
    /// **그대로 살아난다.**
    ///
    /// **붙인 말의 문턱**은 이와 같은 4글자에 예외 하나 — **세 글자는 두 낱말이고 뒤 낱말이 한 글자일 때만**
    /// ('사랑 을' 45절). 채움글 찾기와 함께 쓰려고 `SpacedQueryRule.allowsJoining` 한 곳에 둔다.
    ///
    /// **스캐너가 아니라 여기 있는 이유:** 「구절은 낱말 둘 이상」은 도메인 판단이지
    /// 바이트 스캔 사정이 아니다.
    public static let minimumSpaceInsensitiveLength = SpacedQueryRule.minimumAnywhereLength

    private let searcher: any BibleVerseSearching
    private let resultLimit: Int

    /// 한 검색이 들고 올 절의 상한.
    ///
    /// ## ★ 왜 1,000인가 — 배지 건수와 묶여 있다
    ///
    /// 배지에 뜨는 수는 `matches.count`다. 상한을 100으로 두면 「사랑」 517건이 **100건으로**
    /// 보이고, 계획서 2-1의 **999+ 규칙이 영영 발동하지 않는다**(실측으로 잡았다 — 첫 캡처의
    /// 배지가 「성경 구절 100건」이었다). 책 필터 건수도 같이 틀어진다 —
    /// 「아가 54건」이 100건 안에서 센 수가 되어 버린다.
    ///
    /// 1,000이면 999를 한 칸 넘으므로 **넘치는 순간이 곧 999+**다. 절 주소 하나가 24바이트라
    /// 최악이 24KB고, 그마저 패널을 그리는 동안만 산다.
    public static let defaultResultLimit = 1_000

    /// - Parameter resultLimit: 한 검색이 돌려줄 최대 절 수. **정렬 뒤에** 잘린다.
    public init(searcher: any BibleVerseSearching, resultLimit: Int = defaultResultLimit) {
        self.searcher = searcher
        self.resultLimit = resultLimit
    }

    /// - Parameter tail: `InputController.committedTail`(최대 48자, 조합 확정분만).
    /// - Returns: 한 건이라도 맞으면 결과, 전부 실패하면 nil(배지 없음).
    ///
    /// ## ★ 협조적 취소 (2026-09-21, 반론자2)
    ///
    /// 이 함수는 `BibleSearchScheduler`가 만든 **detached 스캔 안에서** 돈다. 취소가 오면
    /// 남은 훑기(최대 11회)를 끝까지 돌 이유가 없다 — 결과는 어차피 버려진다.
    /// 훑기 하나하나는 스캐너가 **절 256개마다** 끊고
    /// (`BibleByteScanner.cancellationCheckInterval`), 훑기 **사이**는 여기서 끊는다.
    ///
    /// ## ★ 꼬리가 공백·개행으로 끝나면 찾지 않는다 (사장님 결정 2026-11-10)
    ///
    /// 낱말 창은 마지막 낱말 끝에서 자르므로 「엘리사 」의 결과는 「엘리사」(공백 없음)다. 그런데 패널 가드와
    /// 구절 삽입(`insertSnippet`)은 **꼬리가 `typedText`로 끝나야** 성립한다 — 배지는 뜨는데 누르면 패널이
    /// 열리자마자 닫혀 아무 일이 없었다(실기 신고). 띄어쓰기를 치면 배지를 숨기는 쪽으로 정했다 —
    /// 결과가 나오면 언제나 꼬리가 `typedText`로 끝난다.
    public func search(tail: String) -> BibleSearchResult? {
        guard let lastCharacter = tail.last, !lastCharacter.isWhitespace else { return nil }
        let windows = Self.windows(of: tail)
        guard let lastWord = windows.first else { return nil }
        guard !Task.isCancelled else { return nil }

        // 가지치기 1 — 마지막 낱말의 똑같은 말. nil은 '모름'(두 글자 미만이라 찾지 않음)
        // 훑는 도중 취소되면 스캐너는 빈 배열을 준다. 여기서 0으로 읽어도 모두 무시가 첫머리에서 취소를 봐 nil이다
        let lastWordHits = exact(lastWord)
        if let hits = lastWordHits, hits.isEmpty { return anywherePass(windows) }

        // 가지치기 2 — 끝 두 낱말의 붙인 말(세 글자 규칙과 무관하게 훑는다)
        var lastTwoJoined: [BibleVerseMatch] = []
        if windows.count >= 2 {
            guard !Task.isCancelled else { return nil }
            lastTwoJoined = searcher.searchJoiningTypedSpaces(windows[1], limit: resultLimit)
            // 취소로 빈 배열이면 0건이 아니다 — 아래에서 마지막 낱말 결과를 돌려주기 전에 본다
            guard !Task.isCancelled else { return nil }
            if lastTwoJoined.isEmpty {
                guard let hits = lastWordHits else { return anywherePass(windows) }
                return Self.result(lastWord, hits)
            }
        }

        // 창마다 똑같은 말 → 붙인 말 (긴 창부터)
        for size in stride(from: windows.count, through: 1, by: -1) {
            guard !Task.isCancelled else { return nil }
            let candidate = windows[size - 1]
            let exactHits = size == 1 ? lastWordHits : exact(candidate)
            if let hits = exactHits, !hits.isEmpty { return Self.result(candidate, hits) }
            guard size >= 2, SpacedQueryRule.allowsJoining(candidate) else { continue }
            guard !Task.isCancelled else { return nil }
            let joinedHits = size == 2
                ? lastTwoJoined
                : searcher.searchJoiningTypedSpaces(candidate, limit: resultLimit)
            if !joinedHits.isEmpty { return Self.result(candidate, joinedHits) }
        }
        guard !Task.isCancelled else { return nil }
        return anywherePass(windows)
    }

    /// 꼬리의 낱말 창 — `[0]`이 마지막 낱말, `[k-1]`이 끝 k 낱말(최대 `wordWindowLimit`).
    ///
    /// 원문 그대로 잘라 낸다 — 낱말 사이 공백을 재조립하지 않는다. 재조립하면 「태초에  하나님이」(공백 둘)가
    /// 본문과 어긋나고, 꼬리 정합 검사(`typedText`)도 깨진다.
    static func windows(of tail: String) -> [String] {
        let words = tail.split(whereSeparator: { $0.isWhitespace })
        guard let lastWord = words.last else { return [] }
        let count = min(words.count, wordWindowLimit)
        return (1...count).map { size in
            String(tail[words[words.count - size].startIndex..<lastWord.endIndex])
        }
    }

    /// 똑같은 말. 2글자 미만이면 nil(스캔 자체를 안 돈다 — '모름').
    private func exact(_ candidate: String) -> [BibleVerseMatch]? {
        guard candidate.count >= Self.minimumQueryLength else { return nil }
        return searcher.search(candidate, limit: resultLimit)
    }

    /// 모두 무시 — 긴 창부터, 공백 뺀 4글자 이상만. 앞의 모든 단계가 0일 때만 온다.
    private func anywherePass(_ windows: [String]) -> BibleSearchResult? {
        for candidate in windows.reversed() {
            guard !Task.isCancelled else { return nil }
            guard SpacedQueryRule.allowsAnywhere(candidate) else { continue }
            let hits = searcher.searchIgnoringSpaces(candidate, limit: resultLimit)
            if !hits.isEmpty { return Self.result(candidate, hits) }
        }
        return nil
    }

    /// ★ 공백을 뺀 문자열을 넣지 않는다 — `matchedQuery == typedText` 불변식과
    ///   구절 삽입의 꼬리 정합 검사가 **꼬리 원문**에 걸려 있다.
    private static func result(_ candidate: String, _ matches: [BibleVerseMatch]) -> BibleSearchResult {
        BibleSearchResult(matchedQuery: candidate, typedText: candidate, matches: matches)
    }
}
