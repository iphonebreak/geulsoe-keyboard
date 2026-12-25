/// 문자 자판의 언어 — 한영 키가 오가는 둘. 자판 종류(두벌식·천지인 등)는 설정이 정하고 여기에는 없다.
///
/// 원시 값은 키보드 전용 저장소에 그대로 적힌다(PDR `docs/v1.6.0/design-reviews/last-language.md`) — 바꾸면 저장된 기억을 잃는다.
public enum LetterLanguage: String, Equatable, Sendable {
    case hangul
    case english
}

/// 마지막으로 한영 키로 고른 언어 하나를 두는 저장소 — 구현은 TadakData `KeyboardOwnLastLanguageStore`
/// (키보드 자신의 `UserDefaults`, 전체 접근 무관). 언제 적고 언제 쓰는지는 KeyboardCore `StartLanguageRule`이 정한다.
public protocol LastLanguageStore: Sendable {
    /// 없거나 모르는 값이면 nil
    func load() -> LetterLanguage?
    func save(_ language: LetterLanguage)
}
