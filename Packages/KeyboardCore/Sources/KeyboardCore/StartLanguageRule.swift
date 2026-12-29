import TadakDomain

/// 시작 언어를 정할 때 보는 입력란 종류 — `UIKeyboardType`을 조립 지점이 옮긴다(KeyboardCore는 UIKit을 모른다).
///
/// 영문 칸 셋을 나눠 두는 것은 「이메일 → URL」처럼 **종류가 바뀌면** 다시 영어로 시작하기 위해서다.
/// 일반 칸끼리(기본·웹 검색·트위터 등)는 언어를 건드리지 않으므로 나누지 않는다.
public enum StartLanguageField: Equatable, Sendable {
    case general
    case email
    case url
    case asciiCapable
    /// 숫자 전용 칸 — 언어가 없다
    case numeric
}

/// 전에 쓰던 언어로 다시 열기(v1.6.0, PDR `docs/v1.6.0/design-reviews/last-language.md`) — **언제 언어를 바꾸고 언제 저장하는지**는 전부 여기서 정한다.
///
/// - 기억하는 것은 **일반 칸에서 한영 키로 마지막에 고른 언어** 하나다. 영문 칸·비밀번호 칸에서 누른 한영은 그 칸에서만 산다.
/// - 언어를 다시 정하는 조건은 입력란 종류뿐이다. 리턴 키·자동 대문자·비밀번호 여부가 바뀌었다고 쓰던 언어가 튀면 안 된다.
/// - 종류를 모르면(nil) **아무것도 하지 않는다** — 칸이 바뀐 것으로도 세지 않는다. 늦게 온 종류가 그때 정한다.
///
/// 조립 지점(`KeyboardViewController`)은 종류를 옮겨 주고, 돌려받은 언어를 컨트롤러에 걸고, 돌려받은 값을 저장하기만 한다.
public struct StartLanguageRule: Equatable, Sendable {

    /// 기억한 언어 — 없으면 한글
    private var remembered: LetterLanguage?
    /// 마지막으로 알았던 입력란 종류(모름은 적지 않는다)
    private var lastField: StartLanguageField?
    /// 지금 언어를 사용자가 아니라 칸이 정했나 — 참이면 일반 칸으로 나올 때 기억한 언어로 되돌리고, 그동안의 한영은 저장하지 않는다
    private var isDecidedByField = false

    public init(remembered: LetterLanguage?) {
        self.remembered = remembered
    }

    /// 키보드가 시작할 언어 — 입력란 종류를 알기 전 첫 배열이 이 언어로 만들어진다
    public var startLanguage: LetterLanguage { remembered ?? .hangul }

    /// 저장소에서 다시 읽은 값으로 맞춘다 — 뜰 때마다 부른다(함께 살아 있던 다른 뷰 컨트롤러가 그 사이 저장했을 수 있다)
    public mutating func remember(_ stored: LetterLanguage?) {
        remembered = stored
    }

    /// 입력란 특성을 적용할 때마다 부른다.
    /// - Parameter isAppearing: 키보드가 새로 뜬 것인가(떠 있는 채로 칸만 바뀌었거나 같은 칸이 다시 온 것이면 거짓)
    /// - Returns: 이 언어로 바꾼다. nil이면 언어를 건드리지 않는다
    public mutating func language(entering field: StartLanguageField?, isAppearing: Bool) -> LetterLanguage? {
        guard let field else { return nil }
        let isFieldChanged = field != lastField
        lastField = field
        switch field {
        case .email, .url, .asciiCapable:
            guard isAppearing || isFieldChanged else { return nil }
            isDecidedByField = true
            return .english
        case .general:
            guard isAppearing || isDecidedByField else { return nil }
            isDecidedByField = false
            return startLanguage
        case .numeric:
            return nil
        }
    }

    /// 한영 키로 언어가 바뀐 **뒤에** 부른다.
    /// - Returns: 저장할 언어. nil이면 저장하지 않는다(영문 칸·비밀번호 칸)
    public mutating func languageToSave(afterTogglingTo language: LetterLanguage, isSecure: Bool) -> LetterLanguage? {
        guard !isDecidedByField, !isSecure else { return nil }
        remembered = language
        return language
    }
}
