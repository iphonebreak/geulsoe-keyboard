/// 띄어 친 찾을 말을 **붙여서도** 찾아도 되는가 — 구절 찾기와 채움글 찾기가 함께 쓰는 문턱 하나.
///
/// 설계 `docs/v1.6.0/design-reviews/joined-space-search.md` 2절(사장님 결정 2026-12-23).
///
/// 세 가지 띄어쓰기 규칙이 있다.
/// - **똑같은 말** — 띄어쓰기까지 그대로. 문턱은 찾는 쪽마다 다르다(구절 2글자, 채움글은 낱말).
/// - **붙인 말** — 사용자가 **띄운 자리에서만** 본문 띄어쓰기가 있어도·없어도(여러 칸이어도) 맞는다.
///   사용자가 붙여 쓴 글자 사이에 본문 띄어쓰기가 끼면 안 맞는다('사람 아주'는 '사람아 주'에 안 맞는다).
/// - **모두 무시** — 띄어쓰기를 어디서나 무시한다('오래참음' → '오래 참음'). 맨 마지막 단계.
///
/// 이 타입은 뒤의 둘의 **길이 문턱**만 쥔다. 글자 수는 언제나 **공백을 뺀** `Character` 수다.
public enum SpacedQueryRule {

    /// 붙인 말의 기본 문턱(공백 뺀 글자 수). 세 글자는 `allowsJoining`의 예외 하나만 받는다(뒤 글자가 조사나 '님').
    public static let minimumJoinedLength = 4

    /// ★ **모두 무시의 최소 길이**(공백 뺀 글자 수) — `BibleSearchCascade.minimumSpaceInsensitiveLength`가 이 값이다.
    ///
    /// 공백을 뺀 구절은 **낱말 둘 이상**이고 한국어 낱말은 대개 2자 이상이므로 **최소 2+2 = 4자**다.
    /// 실측(2026-09-21, 정확 0건인 낱말이 느슨으로 걸리는 비율): 2자 356개 중 43개(그건·이건… 거의 헛것) ·
    /// 3자 746개 중 39개 · **4자 276개 중 5개** · 5자 50개 중 0개.
    public static let minimumAnywhereLength = 4

    /// ★ 세 글자 붙인 말을 받는 **뒤 낱말 한 글자** — 조사 한 글자와 높임 '님', 그리고 '으'(1.6.1, 진행자 결정 2026-12-30).
    ///
    /// '으'는 조사 '으로'·'으며'의 첫 글자다 — 넣지 않으면 '이름 으로'를 치는 도중 '이름 으'에서 수가 사라졌다가 '로'에서 다시 붙었다.
    /// '으'로 시작하는 낱말은 드물어 헛것이 거의 없다. '대'·'하'·'함'·'라'는 다른 낱말의 첫 글자일 때가 많아 넣지 않는다.
    /// 목록 밖의 한 글자('날', '나', '고', '보', '하')는 다 치지 않은 낱말의 첫 글자일 때가 많아 붙이지 않는다.
    /// '나'(조사 '나')는 일부러 뺐다 — '기도 나'가 '기도나'로 걸려 '기도 나오다'를 치는 중에 결과가 떴다.
    /// 구절 찾기(`BibleSearchCascade`)와 채움글 찾기(`SnippetSearcher`)가 이 목록 하나를 함께 쓴다.
    /// TadakData 시험(`BibleJoinedSpaceTests.joinableEndings`)에 같은 목록이 있다 — 고치면 함께 고친다.
    public static let joinableSingleLetterEndings: Set<Character> = [
        "을", "를", "이", "가", "은", "는", "의", "에", "도", "로", "과", "와", "만", "아", "야", "여", "께", "님", "으",
    ]

    /// 띄어 친 `query`를 붙인 말로 찾아도 되는가.
    ///
    /// - 낱말이 하나면 **아니다** — 띄운 자리가 없어 똑같은 말과 같다.
    /// - 공백 뺀 4글자부터 된다.
    /// - **세 글자는 두 낱말이고 뒤 낱말이 한 글자이며, 그 글자가 `joinableSingleLetterEndings`(조사 한 글자, '님', '으')일
    ///   때만** 된다('사랑 을', '이름 이', '하나 님' — 1.6.1, 진행자 결정 2026-12-30).
    ///   뒤 글자가 조사가 아니면 대개 **아직 다 치지 않은 낱말의 첫 글자**다 — '오늘 날씨'를 치는 중의 '오늘 날'이
    ///   '오늘날' 209절을 띄웠다(`docs/v1.6.0/release/verify-side-effects-screen.md` 1-1절, '기도 나'·'삼가 고'·
    ///   '바다 보'·'아파 하'도 같다). 한 글자 + 두 글자('주 기도', '주 위에')는 붙이면 앞 글자가 다른 낱말의 일부가
    ///   되기 쉬워 전부터 안 된다('주위에' 23절, '주기도 하고' 2절).
    /// - **줄바꿈이 든 말은 아니다**(진행자 결정 2026-12-23) — 줄바꿈은 띄운 자리가 아니다. 꼬리에는 붙여넣은 글의
    ///   앞 줄이 남을 수 있어 '하나님(줄바꿈)사랑'이 붙인 말로 걸리면, 그 구절을 넣을 때 지울 글이 줄바꿈 앞
    ///   낱말까지라 앞 줄 글이 지워진다. 전처럼 '사랑'으로 내려간다. 채움글 찾기는 찾을 말을 지금 줄에서만
    ///   만들어(`SnippetSearchQuery`) 이 거름에 닿지 않는다. 맨 끝 모두 무시가 줄을 넘는 것은 전부터 있던 동작이라 그대로다.
    public static func allowsJoining(_ query: some StringProtocol) -> Bool {
        guard !query.contains(where: \.isNewline) else { return false }
        let words = query.split(whereSeparator: { $0.isWhitespace })
        guard words.count >= 2 else { return false }
        let letters = words.reduce(0) { $0 + $1.count }
        if letters >= minimumJoinedLength { return true }
        guard letters == 3, words.count == 2, let last = words.last, last.count == 1, let ending = last.first else { return false }
        return joinableSingleLetterEndings.contains(ending)
    }

    /// 모두 무시로 찾아도 되는가 — 공백 뺀 글자 수가 `minimumAnywhereLength` 이상.
    public static func allowsAnywhere(_ query: some StringProtocol) -> Bool {
        var letters = 0
        for character in query where !character.isWhitespace {
            letters += 1
            if letters >= minimumAnywhereLength { return true }
        }
        return false
    }
}
