import Foundation
import Testing
import TadakDomain
@testable import TadakData

/// 자판 위치 저장소 둘 — 키보드 전용 기억(`UserDefaults.standard`)과 App Group 거울(PDR `wide-screen-keypad.md` 5절·5-2절).
///
/// **호스트(macOS)에서의 왕복**만 잰다. 새 인스턴스로 읽는 것이 「키보드 프로세스가 새로 떴을 때」의 흉내다.
/// 담는 것은 번호 하나와 위치 하나뿐이다 — 입력 내용 없음.
@Suite("자판 위치 — 저장소", .serialized)
struct KeypadPositionStoreTests {

    private func withSuite(_ body: (String) throws -> Void) rethrows {
        let suite = "tadak.tests.keypadPosition.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try body(suite)
    }

    private let memory = KeypadPositionMemory(seenRevision: 6, position: .left)

    // MARK: 키보드 전용 기억

    @Test("★ 키보드 기억을 새 인스턴스가 읽는다 — 프로세스가 다시 떠도 빈자리 버튼으로 옮긴 위치가 남는다")
    func ownRoundTripAcrossInstances() {
        withSuite { suite in
            KeyboardOwnKeypadPositionStore(suiteName: suite).save(memory)
            #expect(KeyboardOwnKeypadPositionStore(suiteName: suite).load() == memory)
        }
    }

    @Test("키보드 기억 — 비어 있으면 nil")
    func ownEmptyLoad() {
        withSuite { suite in
            #expect(KeyboardOwnKeypadPositionStore(suiteName: suite).load() == nil)
        }
    }

    @Test("키보드 기억 — 다시 쓰면 마지막 값만 남는다")
    func ownOverwrites() {
        withSuite { suite in
            let store = KeyboardOwnKeypadPositionStore(suiteName: suite)
            store.save(memory)
            store.save(KeypadPositionMemory(seenRevision: 6, position: .right))
            #expect(store.load() == KeypadPositionMemory(seenRevision: 6, position: .right))
        }
    }

    @Test("키보드 기억 — 깨진 데이터는 nil(크래시 없음)", arguments: Self.corruptPayloads)
    func ownCorruptIsNil(payload: Data) {
        withSuite { suite in
            UserDefaults(suiteName: suite)?.set(payload, forKey: KeyboardOwnKeypadPositionStore.key)
            #expect(KeyboardOwnKeypadPositionStore(suiteName: suite).load() == nil)
        }
    }

    @Test("키보드 기억 — 데이터가 아닌 값(문자열)도 nil")
    func ownNonDataIsNil() {
        withSuite { suite in
            UserDefaults(suiteName: suite)?.set("left", forKey: KeyboardOwnKeypadPositionStore.key)
            #expect(KeyboardOwnKeypadPositionStore(suiteName: suite).load() == nil)
        }
    }

    @Test("키보드 기억은 App Group 스위트에 쓰지 않는다 — 기본은 익스텐션 자신의 도메인(standard)")
    func ownUsesStandardDomain() {
        #expect(KeyboardOwnKeypadPositionStore().suiteName == nil)
    }

    // MARK: App Group 거울

    @Test("★ 거울을 새 인스턴스(설정 앱)가 읽는다")
    func mirrorRoundTripAcrossInstances() {
        withSuite { suite in
            AppGroupKeypadPositionMirrorStore(suiteName: suite).save(memory)
            #expect(AppGroupKeypadPositionMirrorStore(suiteName: suite).load() == memory)
        }
    }

    @Test("거울 — 비어 있으면 nil")
    func mirrorEmptyLoad() {
        withSuite { suite in
            #expect(AppGroupKeypadPositionMirrorStore(suiteName: suite).load() == nil)
        }
    }

    @Test("거울 — 깨진 데이터는 nil(크래시 없음)", arguments: Self.corruptPayloads)
    func mirrorCorruptIsNil(payload: Data) {
        withSuite { suite in
            UserDefaults(suiteName: suite)?.set(payload, forKey: AppGroupKeypadPositionMirrorStore.key)
            #expect(AppGroupKeypadPositionMirrorStore(suiteName: suite).load() == nil)
        }
    }

    @Test("거울 — 데이터가 아닌 값(숫자)도 nil")
    func mirrorNonDataIsNil() {
        withSuite { suite in
            UserDefaults(suiteName: suite)?.set(2, forKey: AppGroupKeypadPositionMirrorStore.key)
            #expect(AppGroupKeypadPositionMirrorStore(suiteName: suite).load() == nil)
        }
    }

    @Test("거울은 App Group에 있고 키 이름은 keyboard.keypadPositionMirror")
    func mirrorLivesInAppGroup() {
        #expect(AppGroupKeypadPositionMirrorStore().suiteName == AppGroupSettingsRepository.appGroupIdentifier)
        #expect(AppGroupKeypadPositionMirrorStore.key == "keyboard.keypadPositionMirror")
    }

    @Test("★ 거울은 설정과 다른 키다 — 거울을 써도 설정은 그대로, 설정을 써도 거울은 그대로")
    func mirrorDoesNotTouchSettings() {
        #expect(AppGroupKeypadPositionMirrorStore.key != "keyboard.settings")
        withSuite { suite in
            var settings = KeyboardSettings.default
            settings.keypadPosition = .right
            settings.keypadPositionRevision = 3
            #expect(AppGroupSettingsRepository(suiteName: suite).save(settings))
            AppGroupKeypadPositionMirrorStore(suiteName: suite).save(memory)
            #expect(AppGroupSettingsRepository(suiteName: suite).load() == settings)
            #expect(AppGroupSettingsRepository(suiteName: suite).save(.default))
            #expect(AppGroupKeypadPositionMirrorStore(suiteName: suite).load() == memory)
        }
    }

    @Test("두 저장소는 키 이름이 다르다 — 같은 도메인에 놓여도 섞이지 않는다")
    func storesUseDistinctKeys() {
        #expect(KeyboardOwnKeypadPositionStore.key != AppGroupKeypadPositionMirrorStore.key)
        withSuite { suite in
            KeyboardOwnKeypadPositionStore(suiteName: suite).save(memory)
            #expect(AppGroupKeypadPositionMirrorStore(suiteName: suite).load() == nil)
        }
    }

    // MARK: 픽스처

    /// JSON 아님 · 모르는 위치 · 번호 없음
    static let corruptPayloads: [Data] = [
        Data([0x00, 0xFF, 0x13]),
        Data(#"{"seenRevision":1,"position":"floating"}"#.utf8),
        Data(#"{"position":"left"}"#.utf8)
    ]
}
