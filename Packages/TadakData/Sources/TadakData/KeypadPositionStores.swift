import Foundation
import TadakDomain

/// 자판 위치 — **키보드 자신의 기억**(`UserDefaults.standard`, App Group 아님. PDR `wide-screen-keypad.md` 5절).
///
/// 툴바 「한 손 키보드」 도구로 옮긴 위치와 그때 본 설정 번호를 둔다. `KeyboardOwnEmojiHistoryRepository`·
/// `KeyboardOwnPasteboardConsumptionStore`와 같은 자리·같은 패턴이라 **전체 접근과 무관하게** 쓰이고,
/// 매니페스트 사유도 같다(`CA92.1`). 담는 것은 정수 하나와 위치 하나뿐이다 — 입력 내용이 아니다.
///
/// ★ **키보드 익스텐션에서만 쓴다.** 설정 앱에서 만들면 앱 자신의 standard를 읽는다 — 앱은 거울(`AppGroupKeypadPositionMirrorStore`)을 읽는다.
public struct KeyboardOwnKeypadPositionStore: KeypadPositionMemoryStore {

    static let key = "keyboard.keypadPosition"
    /// nil = 익스텐션 자신의 도메인(`UserDefaults.standard`). 시험만 따로 스위트를 준다
    let suiteName: String?

    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults? {
        suiteName.map { UserDefaults(suiteName: $0) } ?? .standard
    }

    public func load() -> KeypadPositionMemory? {
        KeypadPositionMemoryCoding.load(from: defaults, key: Self.key)
    }

    public func save(_ memory: KeypadPositionMemory) {
        KeypadPositionMemoryCoding.save(memory, to: defaults, key: Self.key)
    }
}

/// 자판 위치 — 설정 앱 표시용 **App Group 거울**(W5, PDR 5-2절). 키보드가 쓰고 앱이 읽는다.
///
/// 내용은 키보드 전용 기억과 **같은 두 값**이다. `KeyboardSettings`(`keyboard.settings`)와 **다른 키**에 둔다 —
/// 같은 값을 두 프로세스가 덮어쓰면 설정 전체가 경합한다(학습 단어 키를 따로 둔 것과 같은 이유).
/// 키보드는 **전체 접근이 있을 때만** `save`를 부른다 — 그 판정은 부르는 쪽 몫이다(없으면 쓰기 시도 자체를 하지 않는다).
/// 키보드의 App Group 쓰기 넷째다(클립보드 기록·학습 단어·종료 흔적 발신함에 이어).
public struct AppGroupKeypadPositionMirrorStore: KeypadPositionMirrorStore {

    static let key = "keyboard.keypadPositionMirror"
    let suiteName: String

    public init(suiteName: String = AppGroupSettingsRepository.appGroupIdentifier) {
        self.suiteName = suiteName
    }

    public func load() -> KeypadPositionMemory? {
        KeypadPositionMemoryCoding.load(from: UserDefaults(suiteName: suiteName), key: Self.key)
    }

    /// 쓰기 실패(전체 접근 없음)는 감지되지 않을 수 있다 — 지속을 보장하지 않는다
    public func save(_ memory: KeypadPositionMemory) {
        KeypadPositionMemoryCoding.save(memory, to: UserDefaults(suiteName: suiteName), key: Self.key)
    }
}

/// 두 저장소가 같은 형식(JSON 한 덩어리 — 번호와 위치를 한 번에 써 반쯤 쓴 값이 생기지 않는다)으로 읽고 쓴다
private enum KeypadPositionMemoryCoding {

    /// 없거나 깨졌으면(JSON 아님·모르는 위치·필드 없음·데이터 아닌 값) nil
    static func load(from defaults: UserDefaults?, key: String) -> KeypadPositionMemory? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(KeypadPositionMemory.self, from: data)
    }

    static func save(_ memory: KeypadPositionMemory, to defaults: UserDefaults?, key: String) {
        guard let defaults, let data = try? JSONEncoder().encode(memory) else { return }
        defaults.set(data, forKey: key)
    }
}
