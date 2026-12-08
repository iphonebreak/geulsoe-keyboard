import Foundation

/// 나랏글 자판(획추가 방식). iOS 원본이 없어 기준은 안드로이드 글쇠가 **삼성 키보드 나랏글에서 실측한 기준표**다
/// (`Packages/KeyboardCore/Tests/KeyboardCoreTests/Resources/naratgeul/naratgeul-table.tsv`, 안드로이드 `2b87707`).
/// 표와 분기는 안드로이드 `NaratgeulSource.kt`를 **줄 단위로 옮겼다** — 표 한 칸이라도 「더 그럴듯하게」 고치면 삼성과 어긋난다
/// (설계 `docs/v1.5.0/design-reviews/naratgeul.md` 1-1절). **오토마타는 바꾸지 않는다.**
///
/// - 키 12개: 자음 `ㄱ ㄴ ㄹ ㅁ ㅅ ㅇ` · 모음 `keyAEO` `keyOU` `ㅣ` `ㅡ` · `keyStroke`(획추가) · `keyDouble`(쌍자음).
///   **시간 제한이 없다**(12초까지 실측) — `timestamp`를 보지 않는다.
/// - **방금 낸 자모를 기록하지 않는다.** 매 키 직전 호출자가 알려 주는 문맥(`onContext` — 오토마타의 조합 글자)으로만 판단한다.
///   그래서 ⌫·확정·리셋 뒤에도 오토마타와 어긋나지 않는다(워 ⌫ ㅏㅓ → 워). 자기 상태는 보류 자모 하나(`pendingText`)뿐이다.
/// - **보류:** 받침 뒤 자음이 받침과 바로 결합하지 않지만 획으로 바꾸면 겹받침이 될 수 있으면(받침 ㄴ 뒤 ㅅ·ㅇ키, 받침 ㄹ 뒤 ㄴ·ㅇ키 — 네 경우뿐)
///   그 자음을 내보내지 않고 붙잡는다(`안ㅅ` — 앞 글자는 조합에 남는다). 획·쌍으로 바꾸다 겹받침이 되면 `.emit`으로 내보내
///   오토마타의 기존 받침 배치가 `앉`을 만든다. 겹받침에 다시 획을 누르면 `.revertLastJamo` + 보류로 갈라진다(`앉 → 안ㅊ`).
/// - **모음 보류**(같은 꼴): 받침 없는 와·워에 획을 누르면 앞 모음만 남기고 바꾼 모음을 붙잡는다(`와 → 오ㅑ`).
///   획을 한 번 더 누르면 앞 모음과 다시 합친다(`오ㅑ → 와`). 다른 키가 오면 보류 모음을 먼저 내보내 갈라진 채 간다.
/// - 키 하나의 이벤트는 호출자가 모두 오토마타에 먹인 뒤 한 번에 문서로 낸다(`coalescesKeyOutput`).
/// - 백스페이스는 오토마타의 자모 단위다. 보류 자모의 ⌫은 조합까지 끝낸다(`pendingBackspaceEndsComposition` — 오ㅑ ⌫ ㅏㅓ → 오ㅏ).
/// - 획·쌍이 바꿀 것이 없으면 `.ignored`(무동작 — 키 글자를 넣지 않는다).
///
/// 글자를 담는 상태가 있으나 `description`은 상태 유무만 싣는다(보안 규칙 — 입력 텍스트를 로그로 내보내지 않는다).
public final class NaratgeulSource: JamoSource, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {

    public let identifier = "naratgeul"

    /// 다음 `accept` 한 번에만 쓰는 문맥 — 호출자가 키마다 다시 알려 준다
    private var context: JamoContext = .empty

    /// 보류 중인 자모 — 받침 뒤에 붙잡아 둔 다음 글자 초성 후보(자음), 또는 와·워 + 획으로 갈라진 뒤 모음(`isVowel`)
    private var held: Character?

    public init() {}

    public var pendingText: String { held.map(String.init) ?? "" }

    public var pendingBackspaceEndsComposition: Bool { true }

    /// 보류 해제 키(`emit(보류)` + `emit(새 자모)`)를 지우기 묶음 1번 + 넣기 1번으로 내보내게 한다
    public var coalescesKeyOutput: Bool { true }

    public func onContext(_ context: JamoContext) {
        self.context = context
    }

    public func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent] {
        let current = context
        // 문맥은 이 키 하나에만 쓴다 — 알려 주지 않은 채 다음 키가 오면 「조합 없음」으로 본다(옛 문맥으로 판단하지 않는다)
        context = .empty
        switch key {
        case Self.keyStroke:
            return transform(current, consonants: Self.strokeConsonants, vowels: Self.strokeVowels,
                             vowelSplits: Self.strokeVowelSplits)
        case Self.keyDouble:
            return transform(current, consonants: Self.doubleConsonants, vowels: [:])
        case Self.keyAEO, Self.keyOU, Self.keyI, Self.keyEU:
            return acceptVowelKey(current, key: key)
        default:
            // 자모가 아닌 키 — 보류는 건드리지 않는다(호출자가 조합 확정 때 보류 글자를 그대로 확정하고 `reset`한다)
            guard key.count == 1, let consonant = key.first, Self.consonantKeys.contains(consonant) else { return [] }
            return acceptConsonant(current, consonant: consonant)
        }
    }

    public func reset() {
        held = nil
        context = .empty
    }

    public var description: String { "NaratgeulSource(holding=\(held != nil))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }

    // MARK: - 자음

    private func acceptConsonant(_ current: JamoContext, consonant: Character) -> [JamoEvent] {
        if let pending = held {
            // 보류 자모를 내보내고 새 자음을 잇는다 — 그 뒤 조합은 낱자음(보류 자음) 또는 초성 없는 낱모음(보류 모음)이라 새 자음은 보류 대상이 아니다
            held = nil
            return [.emit(Self.jamo(of: pending)), .emit(.consonant(consonant))]
        }
        if shouldHold(current, consonant: consonant) {
            held = consonant
            return [.holdChanged]
        }
        return [.emit(.consonant(consonant))]
    }

    /// 받침이 홑받침이고, 이 자음은 받침과 바로 결합하지 않지만 획 순환 안의 자음이 받침과 결합하면 보류한다.
    /// 결합 판정은 오토마타와 같은 표(`JamoContext.canJoinAsFinal`)라 이 조건이 참인 것은 네 경우뿐이다(받침 ㄴ + ㅅ·ㅇ, 받침 ㄹ + ㄴ·ㅇ — 시험이 고정한다).
    private func shouldHold(_ current: JamoContext, consonant: Character) -> Bool {
        if current.finalConsonant == nil || current.finalComponents != nil { return false }
        if current.canJoinAsFinal(consonant) { return false }
        return Self.strokeCycle(consonant).contains(where: current.canJoinAsFinal)
    }

    // MARK: - 모음

    private func acceptVowelKey(_ current: JamoContext, key: String) -> [JamoEvent] {
        let base: Character
        switch key {
        case Self.keyAEO: base = "ㅏ"
        case Self.keyOU: base = "ㅗ"
        default: base = key.first ?? "ㅣ"
        }
        if let pending = held {
            held = nil
            if Self.isVowel(pending) {
                // 보류 모음을 내보내면 오토마타는 앞 글자를 확정하고 그 모음을 조합한다(오 + ㅑ → 오ㅑ) — 모음 키는 그 모음 위에서 판단한다(오ㅑ + ㅣ → 오ㅒ)
                let after = acceptVowelKey(JamoContext.of(String(pending)), key: key).filter { $0 != .ignored }
                return [.emit(.vowel(pending))] + after
            }
            // 보류 자음 + 모음 = 다음 글자(안ㅅ + ㅏ → 안사). 보류가 겹받침이 되는 길은 획·쌍뿐이다
            return [.emit(.consonant(pending)), .emit(.vowel(base))]
        }
        if let vowel = current.jungseong, current.finalConsonant == nil {
            if Self.vowelKeyUnchanged[key]?.contains(vowel) == true { return Self.ignored }
            if let next = Self.vowelKeyTransitions[key]?[vowel] { return [.replaceLast(.vowel(next))] }
        }
        return [.emit(.vowel(base))]
    }

    // MARK: - 획·쌍

    /// 획·쌍 공통 — 보류 자음이 있으면 그것을, 없으면 조합 중 글자의 **마지막 자모**(받침 → 받침의 뒤 성분, 받침 없음 → 중성, 초성만 → 초성)를 바꾼다.
    /// 중성이 `vowelSplits`의 복모음이면 앞 모음만 남기고 바꾼 뒤 모음을 보류한다(와 + 획 → 오ㅑ — 앞 글자는 조합에 남아 다음 획에서 다시 합쳐진다).
    /// 바꿀 것이 없으면 무동작.
    private func transform(
        _ current: JamoContext,
        consonants: [Character: Character],
        vowels: [Character: Character],
        vowelSplits: [Character: (front: Character, next: Character)] = [:]
    ) -> [JamoEvent] {
        if let pending = held {
            if Self.isVowel(pending) { return transformHeldVowel(current, pending: pending, vowels: vowels) }
            guard let next = consonants[pending] else { return Self.ignored }
            if current.canJoinAsFinal(next) {
                // 앞 받침과 겹받침이 된다(안ㅅ → 앉) 또는 받침이 될 수 있다(이ㄸ → 읻) — 내보내면 오토마타가 받침으로 붙인다
                held = nil
                return [.emit(.consonant(next))]
            }
            held = next
            return [.holdChanged]
        }
        if current.finalConsonant != nil {
            return transformFinal(current, consonants: consonants)
        }
        if let jungseong = current.jungseong, let split = vowelSplits[jungseong] {
            held = split.next
            return [.replaceLast(.vowel(split.front)), .holdChanged]
        }
        if let jungseong = current.jungseong {
            return vowels[jungseong].map { [.replaceLast(.vowel($0))] } ?? Self.ignored
        }
        if let choseong = current.choseong {
            return consonants[choseong].map { [.replaceLast(.consonant($0))] } ?? Self.ignored
        }
        return Self.ignored   // 조합이 없다 — 스페이스·쉼표 뒤 획·쌍은 무동작
    }

    /// 보류 모음을 바꾼다. 바꾼 모음이 조합 중 글자의 중성(받침 없음)과 다시 합쳐지면(`strokeVowelMerges`) 중성을 그 복모음으로 바꾸고 보류를 푼다
    /// (오ㅑ + 획 → 와), 아니면 바꾼 모음을 계속 보류한다. 바꿀 표가 없으면(쌍) 무동작.
    private func transformHeldVowel(_ current: JamoContext, pending: Character,
                                    vowels: [Character: Character]) -> [JamoEvent] {
        guard let next = vowels[pending] else { return Self.ignored }
        if let front = current.jungseong, current.finalConsonant == nil,
           let merged = Self.strokeVowelMerges[Self.vowelPairKey(front, next)] {
            held = nil
            return [.replaceLast(.vowel(merged))]
        }
        held = next
        return [.holdChanged]
    }

    /// 받침의 마지막 성분을 바꾼다. 바꾼 자음이 받침 자리에 그대로 남으면(앞 성분과 겹받침 — 앏 → 앒, 또는 홑받침 교체 — 안 → 앋) `.replaceLast`,
    /// 남지 못하면(앉 → 안ㅊ, 읻 + 쌍 → 이ㄸ) 마지막 성분을 되돌리고 바꾼 자음을 보류한다 — 앞 글자가 조합에 남아 다음 획에서 다시 합쳐질 수 있다.
    private func transformFinal(_ current: JamoContext, consonants: [Character: Character]) -> [JamoEvent] {
        guard let last = current.finalComponents?.second ?? current.finalConsonant,
              let next = consonants[last] else { return Self.ignored }
        // 마지막 성분을 뺀 뒤의 글자 — 겹받침이면 앞 성분만 남은 글자, 홑받침이면 받침 없는 글자
        if current.withoutLastFinalComponent().canJoinAsFinal(next) { return [.replaceLast(.consonant(next))] }
        held = next
        return [.revertLastJamo, .holdChanged]
    }

    // MARK: - 키·표

    /// ㅏㅓ 두 글자 키(한 번 ㅏ, 한 번 더 ㅓ)
    public static let keyAEO = "ㅏㅓ"
    /// ㅗㅜ 두 글자 키(한 번 ㅗ, 한 번 더 ㅜ)
    public static let keyOU = "ㅗㅜ"
    /// 획추가 키
    public static let keyStroke = "획"
    /// 쌍자음 키
    public static let keyDouble = "쌍"
    static let keyI = "ㅣ"
    static let keyEU = "ㅡ"

    /// 자음 키 6개 — 키 식별값은 자모 그대로(순서는 배열 순서)
    public static let consonantKeyList: [Character] = ["ㄱ", "ㄴ", "ㄹ", "ㅁ", "ㅅ", "ㅇ"]
    static let consonantKeys: Set<Character> = Set(consonantKeyList)

    /// 배열의 글자 키 12개 식별값(배열 정의·시험이 쓴다)
    public static let letterKeys: [String] =
        consonantKeyList.map(String.init) + [keyAEO, keyOU, keyI, keyEU, keyStroke, keyDouble]

    private static let ignored: [JamoEvent] = [.ignored]

    /// 획추가 — 자음. ㄹ·ㄲ·ㄸ·ㅃ·ㅆ·ㅉ은 없다(무동작)
    static let strokeConsonants: [Character: Character] = [
        "ㄱ": "ㅋ", "ㅋ": "ㄱ",
        "ㄴ": "ㄷ", "ㄷ": "ㅌ", "ㅌ": "ㄴ",
        "ㅁ": "ㅂ", "ㅂ": "ㅍ", "ㅍ": "ㅁ",
        "ㅅ": "ㅈ", "ㅈ": "ㅊ", "ㅊ": "ㅅ",
        "ㅇ": "ㅎ", "ㅎ": "ㅇ",
    ]

    /// 획추가 — 모음(ㅏ↔ㅑ, ㅓ↔ㅕ, ㅗ↔ㅛ, ㅜ↔ㅠ). ㅐ·ㅔ·ㅡ·ㅣ·복모음은 없다(무동작)
    static let strokeVowels: [Character: Character] = [
        "ㅏ": "ㅑ", "ㅑ": "ㅏ", "ㅓ": "ㅕ", "ㅕ": "ㅓ",
        "ㅗ": "ㅛ", "ㅛ": "ㅗ", "ㅜ": "ㅠ", "ㅠ": "ㅜ",
    ]

    /// 쌍자음(한 번 더 누르면 원래대로). ㄴ·ㅁ·ㅇ·ㄹ·ㅋ 등은 없다(무동작)
    static let doubleConsonants: [Character: Character] = [
        "ㄱ": "ㄲ", "ㄲ": "ㄱ", "ㄷ": "ㄸ", "ㄸ": "ㄷ", "ㅂ": "ㅃ", "ㅃ": "ㅂ",
        "ㅅ": "ㅆ", "ㅆ": "ㅅ", "ㅈ": "ㅉ", "ㅉ": "ㅈ",
    ]

    /// 모음 키 + 조합 중 모음(받침 없음) → 바뀐 모음. 표에 없으면 새 모음을 낸다(`vowelKeyUnchanged`는 먼저 무동작).
    /// ㅏㅓ: 토글(ㅏ↔ㅓ)·ㅗ/ㅜ 뒤 ㅘ/ㅝ. ㅗㅜ: 토글. ㅣ: ㅐ ㅒ ㅔ ㅖ ㅚ ㅟ ㅢ ㅙ ㅞ.
    static let vowelKeyTransitions: [String: [Character: Character]] = [
        keyAEO: ["ㅏ": "ㅓ", "ㅓ": "ㅏ", "ㅗ": "ㅘ", "ㅜ": "ㅝ"],
        keyOU: ["ㅗ": "ㅜ", "ㅜ": "ㅗ"],
        keyI: [
            "ㅏ": "ㅐ", "ㅑ": "ㅒ", "ㅓ": "ㅔ", "ㅕ": "ㅖ",
            "ㅗ": "ㅚ", "ㅜ": "ㅟ", "ㅡ": "ㅢ", "ㅘ": "ㅙ", "ㅝ": "ㅞ",
        ],
    ]

    /// 모음 키 + 조합 중 모음(받침 없음)이 **무변화**인 칸 — 무동작(`.ignored`), 새 모음을 붙이지 않는다(전부 삼성 실측).
    /// 복모음 7개(ㅘ ㅝ ㅙ ㅞ ㅚ ㅟ ㅢ)는 모음 키 네 개 모두에 무변화다 — 예외는 ㅘ·ㅝ + ㅣ(ㅙ·ㅞ로 결합) 하나.
    /// ㅐ·ㅔ·ㅒ·ㅖ에 ㅣ·ㅏㅓ는 삼성도 낱 모음이 덧붙는다(여기 넣지 않는다).
    static let vowelKeyUnchanged: [String: Set<Character>] = [
        keyAEO: ["ㅘ", "ㅝ", "ㅚ", "ㅟ", "ㅢ", "ㅙ", "ㅞ"],
        keyOU: ["ㅘ", "ㅝ", "ㅙ", "ㅞ", "ㅚ", "ㅟ", "ㅢ"],
        keyI: ["ㅙ", "ㅞ", "ㅚ", "ㅟ", "ㅢ"],
        keyEU: ["ㅢ", "ㅘ", "ㅝ", "ㅙ", "ㅞ", "ㅚ", "ㅟ"],
    ]

    /// 획추가 — 복모음의 **마지막 모음**에 획을 걸어 앞 모음과 가른다: 복모음 → (남는 앞 모음, 보류할 모음).
    /// 와 + 획 = 오ㅑ, 워 + 획 = 우ㅕ. 다른 복모음(ㅙ·ㅞ·ㅚ·ㅟ·ㅢ)은 마지막 성분에 획 표가 없어 무동작 그대로다.
    static let strokeVowelSplits: [Character: (front: Character, next: Character)] = [
        "ㅘ": ("ㅗ", "ㅑ"),
        "ㅝ": ("ㅜ", "ㅕ"),
    ]

    /// 보류 모음 다시 합치기 — (조합 중 중성, 획으로 바뀐 보류 모음) → 복모음. `strokeVowelSplits`의 역방향이다(오ㅑ + 획 = 와, 우ㅕ + 획 = 워).
    static let strokeVowelMerges: [String: Character] = [
        vowelPairKey("ㅗ", "ㅏ"): "ㅘ",
        vowelPairKey("ㅜ", "ㅓ"): "ㅝ",
    ]

    private static func vowelPairKey(_ front: Character, _ next: Character) -> String {
        String(front) + String(next)
    }

    /// 한글 호환 자모의 모음 범위(ㅏ~ㅣ) — 보류 자모가 모음인지 가른다
    static func isVowel(_ jamo: Character) -> Bool {
        guard let scalar = jamo.unicodeScalars.first, jamo.unicodeScalars.count == 1 else { return false }
        return (0x314F...0x3163).contains(scalar.value)
    }

    private static func jamo(of character: Character) -> Jamo {
        isVowel(character) ? .vowel(character) : .consonant(character)
    }

    /// `consonant`에서 획을 눌러 갈 수 있는 자음들(자기 자신 제외)
    static func strokeCycle(_ consonant: Character) -> [Character] {
        var cycle: [Character] = []
        var next = strokeConsonants[consonant]
        while let current = next, current != consonant {
            cycle.append(current)
            next = strokeConsonants[current]
        }
        return cycle
    }
}
