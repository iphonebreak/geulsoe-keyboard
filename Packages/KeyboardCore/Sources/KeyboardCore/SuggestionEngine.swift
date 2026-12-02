import Foundation
import HangulEngine
import TadakDomain

/// 음절 문자열 → 평탄한 호환 자모 시퀀스.
///
/// 사전(`words.tdw`)의 키와 같은 규칙이어야 한다 — 겹받침·조합 복모음은 분해하고
/// ㅑㅕㅛㅠ 등 원자 모음은 그대로 둔다. Python 변환기(`tools/convert_words.py`)가
/// 이 규칙을 복제하며, 불일치는 TadakData의 실리소스 조회 테스트가 잡는다.
public enum JamoDecomposer {

    /// 현대 한글 음절이 아닌 문자가 섞이면 nil (추천 대상이 아니다).
    /// 예외: **맨 끝의 단독 자음 1개**는 그대로 시퀀스에 붙는다 — "안녕ㅎ"(초성만 조합 중)이
    /// "안녕하세요"의 자모 접두로 매칭되게 하기 위해서다.
    public static func decompose(_ text: String) -> String? {
        var out = ""
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            guard let (cho, jung, jong) = HangulSyllable.decompose(character) else {
                if index == characters.count - 1,
                   let scalar = character.unicodeScalars.first,
                   character.unicodeScalars.count == 1,
                   (0x3131...0x314E).contains(scalar.value) {
                    out.append(character)
                    return out
                }
                return nil
            }
            out.append(HangulSyllable.choseongTable[cho])
            if let (first, second) = HangulSyllable.splitJungseong(jung) {
                out.append(HangulSyllable.jungseongTable[first])
                out.append(HangulSyllable.jungseongTable[second])
            } else {
                out.append(HangulSyllable.jungseongTable[jung])
            }
            if jong != 0 {
                if let (first, second) = HangulSyllable.splitJongseong(jong) {
                    // 겹받침 테이블의 인덱스는 항상 유효한 종성이다
                    out.append(HangulSyllable.jongseongTable[first]!)
                    out.append(HangulSyllable.jongseongTable[second]!)
                } else {
                    out.append(HangulSyllable.jongseongTable[jong]!)
                }
            }
        }
        return out
    }
}

/// 입력 중인 단어의 완성 후보를 고른다.
///
/// 랭킹: 접두 일치하는 **사용자 학습 단어(카운트 순) > 내장 사전(빈도 순)**. 입력 중인
/// 단어와 동일한 후보는 뺀다. 학습 데이터는 App Group에 저장을 시도하되, 쓰기는
/// Full Access가 있어야 성공한다 — 실패하면 세션 메모리 학습으로 조용히 동작한다 (PDR).
@MainActor
public final class SuggestionEngine {

    private let dictionary: (any WordDictionary)?
    private let userWordRepository: (any UserWordRepository)?
    /// 영어 엔진인가(B5) — 영어 엔진은 `english(dictionary:userWordRepository:userWordLimit:)`로만 만든다
    private var isEnglish = false
    private let userWordLimit: Int
    private var userWords: [String: Int]
    /// 단어 → 자모 키. 매 키 입력마다 사용자 단어 전체를 재분해하지 않기 위한 캐시.
    private var userJamoKeys: [String: String] = [:]
    /// 영어 학습(v1.5.0) — 한 번만 확정된 학습 키. **메모리에만** 두고 2회째에 저장소로 올린다(오래된 순, 상한 `pendingLatinLimit`)
    private var pendingLatinKeys: [String] = []
    static let pendingLatinLimit = 200

    public init(
        dictionary: (any WordDictionary)?,
        userWordRepository: (any UserWordRepository)? = nil,
        userWordLimit: Int = 400
    ) {
        self.dictionary = dictionary
        self.userWordRepository = userWordRepository
        self.userWordLimit = userWordLimit

        var loaded = userWordRepository?.load() ?? [:]
        // 저장분이 상한을 넘어 있을 수 있다 (상한 하향, 외부 쓰기) — learn의 "호출당 1개
        // 제거"는 이 경우를 수렴시키지 못하므로 로드 시점에 상한으로 자른다
        if loaded.count > userWordLimit {
            loaded = Dictionary(uniqueKeysWithValues:
                loaded.sorted { $0.value > $1.value }.prefix(userWordLimit)
                    .map { ($0.key, $0.value) })
        }
        self.userWords = loaded
        for word in loaded.keys {
            userJamoKeys[word] = JamoDecomposer.decompose(word)
        }
    }

    /// **영어 엔진(B5 C1)** — 사전 키는 소문자 lookupKey다. 한글 `learn(word:)`은 영어 엔진에서 늘 아무 것도 하지 않는다.
    /// v1.5.0부터 영어 학습 저장소(`AppGroupUserWordRepository.english()`)를 받는다 — 배우는 길은 `learnLatin(run:)` 하나다
    /// (PDR `english-word-suggestions.md` 「1.5.0 개정」 — N10 번복). 저장소를 안 넘기면 세션 메모리에만 배운다.
    public static func english(
        dictionary: any WordDictionary,
        userWordRepository: (any UserWordRepository)? = nil,
        userWordLimit: Int = 400
    ) -> SuggestionEngine {
        let engine = SuggestionEngine(dictionary: dictionary, userWordRepository: userWordRepository, userWordLimit: userWordLimit)
        engine.isEnglish = true
        engine.userJamoKeys = [:]
        return engine
    }

    /// 입력 중인 단어(마지막 한글 run, 조합 중 음절 포함 — 영어 엔진은 라틴 run)에 대한 후보. 최대 `limit`개.
    public func suggestions(forWord word: String, limit: Int = 3) -> [String] {
        if isEnglish { return englishSuggestions(forWord: word, limit: limit) }
        guard limit > 0, !word.isEmpty, let jamo = JamoDecomposer.decompose(word)
        else { return [] }

        var results: [String] = []

        let userHits = userWords
            .filter { entry in
                entry.key != word && (userJamoKeys[entry.key]?.hasPrefix(jamo) ?? false)
            }
            .sorted { $0.value > $1.value }
            .map(\.key)
        results.append(contentsOf: userHits.prefix(limit))

        if results.count < limit, let dictionary {
            // 자기 자신·사용자 단어와의 중복 제거 몫까지 여유 있게 받는다
            for candidate in dictionary.candidates(jamoPrefix: jamo, limit: limit + 2) {
                if results.count >= limit { break }
                if candidate.word != word, !results.contains(candidate.word) {
                    results.append(candidate.word)
                }
            }
        }
        return results
    }

    /// 확정된 단어를 학습한다. **완성 음절 2자 이상만** — "안녕ㅎ"처럼 조합 중 자음이
    /// 낀 run은 단어가 아니다. 저장 실패는 정상 경로 — 세션 학습으로 남는다.
    public func learn(word: String) {
        guard !isEnglish else { return }   // 영어 엔진은 이 길로 배우지 않는다 — 영어는 `learnLatin(run:)`(v1.5.0)
        guard word.count >= 2,
              word.allSatisfy({ HangulSyllable.decompose($0) != nil }) else { return }
        userWords[word, default: 0] += 1
        userJamoKeys[word] = JamoDecomposer.decompose(word)
        if userWords.count > userWordLimit {
            // 카운트 하위부터 버린다 — init에서 트림하므로 호출당 최대 1개 초과다
            if let lowest = userWords.min(by: { $0.value < $1.value }) {
                userWords.removeValue(forKey: lowest.key)
                userJamoKeys.removeValue(forKey: lowest.key)
            }
        }
        userWordRepository?.save(userWords)
    }

    /// 영어 단어를 배운다(v1.5.0) — 공백·기본 리턴으로 확정된 원본 run. 조립 지점이 막는 칸·비밀번호 칸을 먼저 거른다.
    ///
    /// 거름망(`EnglishLearningFilter`) → **사전에 있으면 0**(`containsKey`) → 이미 저장된 단어는 +1 →
    /// 한 번 본 적 있으면(메모리) 횟수 2로 **처음** 저장 → 처음 보면 메모리에만 둔다. 한 번 친 아이디가 바로 칩이 되지 않는다.
    /// 저장 실패(Full Access 없음)는 정상 경로 — 세션 학습으로 남는다.
    public func learnLatin(run: String) {
        guard let key = latinLearningKey(forRun: run) else { return }
        if let count = userWords[key] {
            userWords[key] = count + 1
        } else if let index = pendingLatinKeys.firstIndex(of: key) {
            pendingLatinKeys.remove(at: index)
            userWords[key] = 2
            evictLatinOverLimit(keeping: key)
        } else {
            pendingLatinKeys.append(key)
            if pendingLatinKeys.count > Self.pendingLatinLimit { pendingLatinKeys.removeFirst() }
            return
        }
        userWordRepository?.save(userWords)
    }

    /// 배울 후보인가 — 거름망 ∧ 사전에 없음(`learnLatin`이 세는 조건 그대로). 조립 지점은 이것이 참일 때만 초기화 토큰
    /// (설정 디코드)을 읽는다 — `the`처럼 배울 일 없는 단어마다 디코드하지 않게(리뷰 2026-11-26)
    public func isLatinLearningCandidate(run: String) -> Bool {
        latinLearningKey(forRun: run) != nil
    }

    /// 배울 학습 키 — 영어 엔진 ∧ 거름망 통과 ∧ **사전을 읽었고** 그 사전에 없을 때만. 사전을 못 읽었으면(파일 없음·깨짐)
    /// 아무것도 배우지 않는다 — 사전에 있는지 모를 때 열리는 쪽으로 실패하지 않는다(리뷰 2026-11-26)
    private func latinLearningKey(forRun run: String) -> String? {
        guard isEnglish, let dictionary, !dictionary.isEmpty,
              let key = EnglishLearningFilter.learningKey(forRun: run), !dictionary.containsKey(key)
        else { return nil }
        return key
    }

    /// 막는 칸·비밀번호 칸에 들어가면 조립 지점이 부른다 — 그 앞뒤 확정이 합쳐져 「두 번」이 되지 않게
    public func discardPendingObservations() {
        pendingLatinKeys.removeAll()
    }

    /// 상한을 넘으면 **횟수가 가장 적은 것부터** 버린다 — 방금 올린 단어도 후보다(한글 `learn`·안드로이드 글쇠와 같은 규칙,
    /// 리뷰 2026-11-26). 같은 횟수면 방금 올린 단어를 살리고(안드로이드 「먼저 들어온 것부터」와 같은 쪽) 옛 단어끼리는
    /// **키 순**으로 버린다 — 저장 형식(JSON 사전)이 들어온 순서를 지키지 못해 결정적인 규칙으로 고정한다. 꽉 찬 뒤 동률에서는
    /// 두 앱이 다른 옛 단어를 남길 수 있다(설계 문서 「1.5.0 개정」 B에 적었다)
    private func evictLatinOverLimit(keeping key: String) {
        while userWords.count > userWordLimit,
              let lowest = userWords.min(by: { lhs, rhs in
                  (lhs.value, lhs.key == key ? 1 : 0, lhs.key) < (rhs.value, rhs.key == key ? 1 : 0, rhs.key)
              }) {
            userWords.removeValue(forKey: lowest.key)
        }
    }

    /// 영어 후보(E3) — 조회는 정규화 키, 자기 자신(키가 같은 것) 제외, 표시는 입력 모양을 따른다:
    /// `hel`→`hello` · `Hel`→`Hello` · `HEL`(2자 이상 전부 대문자)→`HELLO`. 손질 원형(`I'm`·`Monday`·`iPhone`)은 그대로 둔다.
    /// v1.5.0 — **학습 단어(횟수 내림차순) 먼저, 그다음 사전**. 같은 조회 키는 한 번
    private func englishSuggestions(forWord word: String, limit: Int) -> [String] {
        guard limit > 0, word.count >= 2, word.allSatisfy(LatinWordRun.isRunCharacter), let dictionary else { return [] }
        let key = LatinWordRun.lookupKey(word)
        let letters = word.filter(\.isLetter)
        let allCaps = letters.count >= 2 && letters.allSatisfy(\.isUppercase)
        let leadingCapital = letters.first?.isUppercase == true
        func shaped(_ candidate: String) -> String {
            if candidate != candidate.lowercased() { return candidate }
            if allCaps { return candidate.uppercased() }
            if leadingCapital { return candidate.prefix(1).uppercased() + candidate.dropFirst() }
            return candidate
        }
        let learned = userWords
            .filter { $0.key != key && $0.key.hasPrefix(key) }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map(\.key)
        var seenKeys = Set<String>()
        var results: [String] = []
        for candidate in learned + dictionary.candidates(jamoPrefix: key, limit: limit + 2).map(\.word) {
            if results.count >= limit { break }
            let candidateKey = candidate.lowercased()
            guard candidateKey != key, seenKeys.insert(candidateKey).inserted else { continue }
            let display = shaped(candidate)
            if !results.contains(display) { results.append(display) }
        }
        return results
    }
}
