import Foundation
import TadakDomain

/// 마지막으로 고른 언어 — **키보드 자신의 기억**(`UserDefaults.standard`, App Group 아님. PDR `docs/v1.6.0/design-reviews/last-language.md`).
///
/// `KeyboardOwnKeypadPositionStore`와 같은 자리·같은 패턴이라 **전체 접근과 무관하게** 쓰이고 매니페스트 사유도 같다(`CA92.1`).
/// 담는 것은 `hangul`·`english` 중 하나뿐이다 — 입력 내용이 아니다.
///
/// ★ **키보드 익스텐션에서만 쓴다.** 설정 앱에서 만들면 앱 자신의 standard를 읽는다.
public struct KeyboardOwnLastLanguageStore: LastLanguageStore {

    static let key = "keyboard.lastLanguage"
    /// nil = 익스텐션 자신의 도메인(`UserDefaults.standard`). 시험만 따로 스위트를 준다
    let suiteName: String?

    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults? {
        suiteName.map { UserDefaults(suiteName: $0) } ?? .standard
    }

    /// 없거나 모르는 값이면 nil — 시작 언어는 한글이 된다
    public func load() -> LetterLanguage? {
        defaults?.string(forKey: Self.key).flatMap(LetterLanguage.init(rawValue:))
    }

    public func save(_ language: LetterLanguage) {
        defaults?.set(language.rawValue, forKey: Self.key)
    }
}
