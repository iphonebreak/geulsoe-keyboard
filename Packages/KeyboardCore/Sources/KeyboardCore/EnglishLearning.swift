import Foundation

// v1.5.0 영어 단어 학습 — 거름망과 막는 칸(PDR `english-word-suggestions.md` 「1.5.0 개정」 B·C).
// 규칙은 안드로이드 글쇠 `docs/decisions/english-learning.md` 3·4절과 같다 — 두 앱이 같은 단어를 배운다.
// 조립 지점(익스텐션 타깃)은 `swift test`가 닿지 않아 판정식을 여기 둔다.

/// 영어 run을 배울지와 학습 키(B-4 표).
///
/// - 앞뒤 아포스트로피는 뗀다(`'twas'` → `twas`). 글자 수는 가운데 아포스트로피를 포함해 3~20자.
/// - **첫 글자 뒤 대문자가 있으면 배우지 않는다** — `NASA`·`iPhone`·`GitHub`·`userId`(이름·제품·식별자일 가능성).
///   첫 글자만 대문자는 문장 첫머리라 소문자로 배운다(`Kubectl` → `kubectl`).
/// - 모음(a e i o u y)이 없으면 배우지 않는다(`xkcd`·`hmm` — `gym`·`myth`는 배운다).
/// - 사전에 있는 단어 거름은 엔진이 한다(`SuggestionEngine.learnLatin`).
public enum EnglishLearningFilter {

    static let lengthRange = 3...20
    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]

    /// 배우면 소문자 조회 키(`LatinWordRun.lookupKey`), 아니면 nil
    public static func learningKey(forRun run: String) -> String? {
        var body = Substring(run)
        while let first = body.first, LatinWordRun.isApostrophe(first) { body = body.dropFirst() }
        while let last = body.last, LatinWordRun.isApostrophe(last) { body = body.dropLast() }
        guard lengthRange.contains(body.count), body.allSatisfy(LatinWordRun.isRunCharacter),
              !body.dropFirst().contains(where: \.isUppercase)
        else { return nil }
        let key = LatinWordRun.lookupKey(String(body))
        guard key.contains(where: vowels.contains) else { return nil }
        return key
    }
}

/// 학습을 막는 입력란(C절) — `textContentType`이 아이디·비밀번호·인증번호·이메일·URL·이름·주소·전화번호·카드이거나
/// 키보드 종류가 이메일·URL(`isEmailOrURLField`)이면 **한글·영어 모두** 학습하지 않는다(사장님 결정 2026-11-26 — 이메일·URL 칸은
/// 두 언어 모두, 처리방침 「이메일, 인터넷 주소 입력란에서는 학습하지 않으며」). 추천 표시는 막지 않는다.
///
/// 값은 `UITextContentType`의 원시값이다 — KeyboardCore는 UIKit을 모르므로 조립 지점이 `rawValue`를 넘긴다.
/// 원시값은 맥 카탈리스트(iOS 18 SDK)에서 찍어 확인했다(2026-11-26, 애플 철자 `honorifix`도 그대로).
/// 이 값은 판정에만 쓰고 저장·기록하지 않는다(보안 규칙 「학습 데이터」).
public enum LearningFieldGate {

    static let blockedContentTypes: Set<String> = [
        // 사장님 결정분 — 아이디·비밀번호·인증번호·이메일·URL
        "username", "password", "new-password", "one-time-code", "email", "url",
        // 이름
        "name", "honorifix-prefix", "given-name", "additional-name", "family-name", "honorifix-suffix", "nickname",
        // 주소
        "street-address", "address-line1", "address-line2", "address-level1", "address-level2", "address-level1+2",
        "address-level3", "country-name", "postal-code", "location",
        // 전화번호·카드
        "tel", "cc-number", "cc-name", "cc-given-name", "cc-additional-name", "cc-family-name", "cc-csc",
        "cc-exp", "cc-exp-month", "cc-exp-year", "cc-type"
    ]

    /// - Parameter isEmailOrURLField: `keyboardType`이 `.emailAddress`·`.URL`(`EnglishFieldTraits.isEmailOrURL`)
    public static func allowsLearning(textContentType: String?, isEmailOrURLField: Bool) -> Bool {
        guard !isEmailOrURLField else { return false }
        guard let textContentType else { return true }
        return !blockedContentTypes.contains(textContentType)
    }
}

/// 영어 학습을 해도 되는 입력란인가(조립 지점 `onLatinWordCommitted`) — 영어 추천을 끄는 입력란(B5 C13: 이메일·URL·ASCII 전용·
/// 비밀번호·자동 교정 끔)과 막는 칸(`LearningFieldGate`) 모두에서 0. 영어 문맥(C4)은 보지 않는다 — 확정 시점 run이 곧 판정 대상이다
public enum EnglishLearningGate {
    /// - Parameter settingEnabled: `KeyboardSettings.allowsEnglishSuggestions(isSecureTextEntry:)` — 추천을 끄면 학습도 끈다
    public static func allows(field: EnglishFieldTraits, textContentType: String?, settingEnabled: Bool) -> Bool {
        settingEnabled && !field.isEmailOrURL && !field.isASCIICapable && !field.isSecure && !field.autocorrectionDisabled
            && LearningFieldGate.allowsLearning(textContentType: textContentType, isEmailOrURLField: field.isEmailOrURL)
    }
}
