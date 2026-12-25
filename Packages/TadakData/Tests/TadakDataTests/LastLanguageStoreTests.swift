import Foundation
import Testing
import TadakDomain
@testable import TadakData

/// 마지막 언어 저장소 — 키보드 전용 저장소(`UserDefaults.standard`)에 언어 값 하나(PDR `docs/v1.6.0/design-reviews/last-language.md`).
///
/// **호스트(macOS)에서의 왕복**만 잰다. 새 인스턴스로 읽는 것이 「키보드 프로세스가 새로 떴을 때」의 흉내다.
@Suite("마지막 언어 — 저장소", .serialized)
struct LastLanguageStoreTests {

    private func withSuite(_ body: (String) throws -> Void) rethrows {
        let suite = "tadak.tests.lastLanguage.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try body(suite)
    }

    @Test("새 인스턴스가 저장한 언어를 읽는다", arguments: [LetterLanguage.hangul, .english])
    func roundTripAcrossInstances(language: LetterLanguage) {
        withSuite { suite in
            KeyboardOwnLastLanguageStore(suiteName: suite).save(language)
            #expect(KeyboardOwnLastLanguageStore(suiteName: suite).load() == language)
        }
    }

    @Test("다시 쓰면 마지막 값만 남는다")
    func overwrites() {
        withSuite { suite in
            let store = KeyboardOwnLastLanguageStore(suiteName: suite)
            store.save(.english)
            store.save(.hangul)
            #expect(store.load() == .hangul)
        }
    }

    @Test("비어 있으면 nil")
    func emptyIsNil() {
        withSuite { suite in
            #expect(KeyboardOwnLastLanguageStore(suiteName: suite).load() == nil)
        }
    }

    @Test("모르는 글자열은 nil", arguments: ["", "Hangul", "korean", "hangul "])
    func unknownStringIsNil(value: String) {
        withSuite { suite in
            UserDefaults(suiteName: suite)?.set(value, forKey: KeyboardOwnLastLanguageStore.key)
            #expect(KeyboardOwnLastLanguageStore(suiteName: suite).load() == nil)
        }
    }

    @Test("글자열이 아닌 값은 nil")
    func otherTypesAreNil() {
        withSuite { suite in
            let defaults = UserDefaults(suiteName: suite)
            let store = KeyboardOwnLastLanguageStore(suiteName: suite)
            defaults?.set(Data("english".utf8), forKey: KeyboardOwnLastLanguageStore.key)
            #expect(store.load() == nil)
            defaults?.set(1, forKey: KeyboardOwnLastLanguageStore.key)
            #expect(store.load() == nil)
            defaults?.set(["english"], forKey: KeyboardOwnLastLanguageStore.key)
            #expect(store.load() == nil)
        }
    }

    @Test("저장 형식 고정 — 키와 글자열이 바뀌면 업데이트한 사람의 기억이 사라진다")
    func storageFormatIsPinned() {
        withSuite { suite in
            KeyboardOwnLastLanguageStore(suiteName: suite).save(.english)
            #expect(UserDefaults(suiteName: suite)?.string(forKey: "keyboard.lastLanguage") == "english")
            KeyboardOwnLastLanguageStore(suiteName: suite).save(.hangul)
            #expect(UserDefaults(suiteName: suite)?.string(forKey: "keyboard.lastLanguage") == "hangul")
        }
    }

    @Test("App Group이 아니라 익스텐션 자신의 도메인(standard)에 쓴다")
    func usesStandardDomain() {
        #expect(KeyboardOwnLastLanguageStore().suiteName == nil)
    }
}
