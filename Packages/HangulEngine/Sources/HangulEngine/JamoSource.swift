import Foundation

/// 자판 하나를 나타낸다. **자판별 차이는 전부 여기에서만 발생한다.**
///
/// 두벌식은 키 하나가 자모 하나로 바로 매핑되지만, 천지인·단모음은 이전 키와
/// 타이밍에 따라 결과가 달라지므로 내부 상태를 가진다. 그 상태 때문에 `reset()`이
/// 프로토콜에 있다 — 커서 이동, 앱 전환, 툴바 도구 사용, 자판 전환 시 반드시 호출한다.
/// 호출을 빠뜨리면 "ㄱ을 눌렀는데 ㅋ이 나오는" 버그가 된다.
public protocol JamoSource: AnyObject {

    /// 자판 식별자 (`dubeolsik`, `cheonjiin`, `danmoeum`, `naratgeul`)
    var identifier: String { get }

    /// 키 입력 하나를 자모 이벤트로 변환한다.
    /// - Parameters:
    ///   - key: 자판 고유 키 식별자
    ///   - timestamp: 입력 시각. 토글 타임아웃 판정에 쓰는 자판이 있다.
    /// - Returns: 이번 입력으로 발생한 자모 이벤트. **빈 배열 = 자모가 아닌 키**
    ///   (호출자가 조합을 끝내고 그대로 입력한다). 상태만 바뀌었으면 `.pendingChanged`를 낸다.
    func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent]

    /// 내부 상태를 초기화한다.
    func reset()

    /// 아직 자모로 확정되지 않았지만 화면에 보여야 하는 문자 (천지인의 `ㆍ`/`ᆢ`).
    /// 조합 중 글자 **뒤에** 붙여 표시한다. 상태가 없는 자판은 항상 빈 문자열.
    var pendingText: String { get }

    /// 백스페이스를 "마지막 키 입력 취소"로 처리할 자판인가.
    /// 참이면 호출자가 키 로그를 유지하고 백스페이스 시 리셋 후 재생한다 (천지인).
    /// 거짓이면 오토마타의 자모 단위 삭제를 쓴다 (두벌식·단모음).
    var prefersKeystrokeReplayBackspace: Bool { get }

    /// 조합 중 스페이스를 "이동"(확정만, 공백 없음)으로 처리할 자판인가 — Apple 10키 원형 동작.
    /// 참이면 호출자가 조합 중 스페이스에서 공백을 넣지 않고 조합만 확정한다 (천지인 — 같은 자음을
    /// 순환 없이 이어 칠 때 →(이동) 키 대신 스페이스를 쓴다, 2026-09-07). 조합이 없으면 공백.
    var spaceAdvancesWhileComposing: Bool { get }

    /// 호출자가 `accept` **직전마다** 지금 조합 문맥을 알려 준다(나랏글 — 설계 `docs/v1.5.0/design-reviews/naratgeul.md` 1-2절).
    /// 문맥만 보고 판단하는 자판은 자기 「방금 낸 자모」 기록을 두지 않아도 되어 ⌫·확정·리셋 뒤 오토마타와 어긋나지 않는다.
    /// **기본 구현은 아무것도 하지 않는다** — 두벌식·천지인·단모음은 이 문맥을 쓰지 않는다.
    func onContext(_ context: JamoContext)

    /// `pendingText`가 떠 있을 때 ⌫가 보류 글자를 지운 **뒤 조합까지 끝내는가**(나랏글 — 보류 자음 ⌫ = 앞 글자 확정, 삼성 실측).
    /// 거짓이면 보류 글자만 지우고 오토마타 조합은 남긴다(천지인 `ㆍ` 폴백 경로 — 기존 동작).
    var pendingBackspaceEndsComposition: Bool { get }

    /// 키 하나가 이벤트를 여럿 낼 때 호출자가 **이벤트를 모두 오토마타에 먹인 뒤 최종 결과를 한 번에** 문서로 내보내는가
    /// (나랏글 — 보류 해제 키 `안ㅅ + ㅏ`가 지우기 묶음 1번 + 넣기 1번으로 끝난다).
    /// 거짓이면 이벤트마다 문서에 반영한다(기존 동작 — 천지인 자음 키는 보류 점들과 자음을 따로 반영한다).
    var coalescesKeyOutput: Bool { get }
}

public extension JamoSource {
    var pendingText: String { "" }
    var prefersKeystrokeReplayBackspace: Bool { false }
    var spaceAdvancesWhileComposing: Bool { false }
    func onContext(_ context: JamoContext) {}
    var pendingBackspaceEndsComposition: Bool { false }
    var coalescesKeyOutput: Bool { false }
}

/// `JamoSource`가 내보내는 이벤트.
///
/// 천지인처럼 이미 낸 자모를 되돌려 다른 자모로 바꾸는 자판이 있어서,
/// 단순히 "자모를 추가한다"만으로는 표현되지 않는다.
public enum JamoEvent: Equatable, Sendable {
    /// 새 자모를 흘려보낸다
    case emit(Jamo)
    /// 직전에 내보낸 자모를 이 자모로 교체한다 (토글 순환: ㄱ → ㅋ → ㄲ).
    /// 호출자는 `HangulAutomaton.replaceLast(_:)`로 반영한다.
    case replaceLast(Jamo)
    /// 자모는 나오지 않았지만 `pendingText`가 바뀌었다 — 표시만 갱신하면 된다 (천지인 `ㆍ`)
    case pendingChanged
    /// 조합 중 글자의 **마지막 자모 하나를 되돌린다** — 호출자는 오토마타의 기존 `backspace()`를 한 번 부른다(앉 → 안, 닭 → 달).
    /// **조합이 없으면 아무것도 하지 않는다**(오토마타 `backspace()`는 조합이 없으면 문서 글자 삭제를 내므로 호출자가 막는다). 나랏글만 낸다.
    case revertLastJamo
    /// **보류 이벤트** — 자모는 내보내지 않고 받침 뒤 자음을 `pendingText`로 붙잡았다(또는 붙잡은 자모를 바꿨다). 표시만 갱신한다(안ㅅ, 안ㅅ → 안ㅈ).
    /// 동작은 `pendingChanged`와 같다 — 따로 두는 것은 「나랏글 밖 0회」를 셀 수 있게 하려는 것이다. 나랏글만 낸다.
    case holdChanged
    /// **무동작** — 이 키는 아무 일도 하지 않는다(나랏글 획·쌍이 바꿀 것이 없을 때: 스페이스 뒤 획, 애+획, 안ㅉ+획).
    /// 호출자는 키 글자를 넣지 않고 다른 입력 상태(더블스페이스 연쇄·학습 억제·시프트)도 건드리지 않는다.
    /// 다른 이벤트와 함께 내지 않는다. 빈 배열(「자모가 아닌 키 — 조합을 끝내고 그대로 입력」)과 다르다. 나랏글만 낸다.
    case ignored
}

/// `JamoSource.onContext(_:)`가 받는 문맥 — 오토마타가 지금 조합 중인 글자 하나에서 읽은 성분.
///
/// 받침 결합 여부(`canJoinAsFinal`)는 오토마타와 **같은 결합 표**(`HangulSyllable.combineJongseong`·`jongseongIndex`)를 묻는다 —
/// 자판이 한글 규칙을 다시 만들지 않는다. 글자를 담으므로 설명 문자열·반영(`dump`)에 싣지 않는다(보안 규칙 — 입력 텍스트를 로그로 내보내지 않는다).
public struct JamoContext: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// 초성 자모(없으면 nil)
    public let choseong: Character?
    /// 중성 자모(없으면 nil)
    public let jungseong: Character?
    /// 종성 인덱스 — 0 = 받침 없음
    private let jongseongIndex: Int

    private init(choseong: Character?, jungseong: Character?, jongseongIndex: Int) {
        self.choseong = choseong
        self.jungseong = jungseong
        self.jongseongIndex = jongseongIndex
    }

    /// 조합이 없는 문맥
    public static let empty = JamoContext(choseong: nil, jungseong: nil, jongseongIndex: 0)

    /// 오토마타의 조합 글자(`HangulAutomaton.composingText`)에서 문맥을 만든다 — 완성형 음절 하나, 초성 자모 하나, 중성 자모 하나, 빈 문자열 중 하나다.
    /// 그 밖의 글자(여러 글자·겹받침 자모·영문)는 조합 없음으로 본다.
    public static func of(_ composing: String) -> JamoContext {
        guard composing.count == 1, let character = composing.first else { return .empty }
        if let parts = HangulSyllable.decompose(character) {
            return JamoContext(choseong: HangulSyllable.choseongTable[parts.choseong],
                               jungseong: HangulSyllable.jungseongTable[parts.jungseong],
                               jongseongIndex: parts.jongseong)
        }
        if HangulSyllable.choseongIndex(of: character) != nil {
            return JamoContext(choseong: character, jungseong: nil, jongseongIndex: 0)
        }
        if HangulSyllable.jungseongIndex(of: character) != nil {
            return JamoContext(choseong: nil, jungseong: character, jongseongIndex: 0)
        }
        return .empty
    }

    /// 조합 중인 글자가 있는가
    public var isComposing: Bool { choseong != nil || jungseong != nil }

    /// 받침(겹받침이면 겹받침 그대로). 없으면 nil
    public var finalConsonant: Character? { HangulSyllable.jongseongTable[jongseongIndex] }

    /// 받침이 겹받침이면 두 성분, 아니면 nil
    public var finalComponents: (first: Character, second: Character)? {
        guard let parts = HangulSyllable.splitJongseong(jongseongIndex),
              let first = HangulSyllable.jongseongTable[parts.first],
              let second = HangulSyllable.jongseongTable[parts.second] else { return nil }
        return (first, second)
    }

    /// `consonant`가 지금 글자의 받침 자리에 붙을 수 있는가 — 오토마타 `placeAsJongseong`과 같은 판정:
    /// 받침이 있으면 겹받침 결합 표에 있는지, 받침이 없고 초성·중성이 있으면 받침이 될 수 있는 자음인지(ㄸ·ㅃ·ㅉ 불가).
    public func canJoinAsFinal(_ consonant: Character) -> Bool {
        guard let index = HangulSyllable.jongseongIndex(of: consonant), choseong != nil, jungseong != nil else { return false }
        return jongseongIndex == 0 || HangulSyllable.combineJongseong(jongseongIndex, index) != nil
    }

    /// 받침의 마지막 성분을 뺀 문맥 — 겹받침이면 앞 성분만, 홑받침이면 받침 없음, 받침이 없으면 그대로(오토마타 `backspace`의 받침 단계와 같다)
    public func withoutLastFinalComponent() -> JamoContext {
        guard jongseongIndex != 0 else { return self }
        return JamoContext(choseong: choseong, jungseong: jungseong,
                           jongseongIndex: HangulSyllable.splitJongseong(jongseongIndex)?.first ?? 0)
    }

    public var description: String { "JamoContext(composing=\(isComposing))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
