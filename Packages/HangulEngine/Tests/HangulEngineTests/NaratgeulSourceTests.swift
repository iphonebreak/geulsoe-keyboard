import Testing
@testable import HangulEngine

/// 나랏글 소스 단위 시험 — 소스·오토마타 수준(문서 반영은 `TypingHarness`). 삼성 실측 기준표 444행은 KeyboardCore의
/// `NaratgeulTableTests`가 컨트롤러 경로로 돌린다. 여기서는 **소스 계약**(보류 조건·무동작·문맥 의존·글자 가림)을 고정한다.
/// 사례는 안드로이드 `NaratgeulSourceTest`(`2b87707`)를 그대로 옮겼다. 설계 `docs/v1.5.0/design-reviews/naratgeul.md` 1-1·1-2절.
@Suite("나랏글 소스")
struct NaratgeulSourceTests {

    /// 공백으로 나눈 키를 누른다 — ⌫ = 지우기, ␣ = 스페이스(자모 아닌 키)
    static func typed(_ keys: String) -> String {
        var harness = TypingHarness(source: NaratgeulSource())
        harness.typeKeys(keys)
        return harness.finish()
    }

    /// 받침 하나짜리 글자 「아+받침」
    static func syllableWithFinal(_ final: Character) -> String {
        let parts = HangulSyllable.decompose("아")!
        let index = HangulSyllable.jongseongIndex(of: final)!
        return String(HangulSyllable.compose(choseong: parts.choseong, jungseong: parts.jungseong, jongseong: index)!)
    }

    // MARK: - 보류

    @Test("보류는 받침 ㄴ 뒤 ㅅ·ㅇ, 받침 ㄹ 뒤 ㄴ·ㅇ 네 경우뿐이다 — 홑받침 전부 × 자음 키 전부")
    func holdHappensInFourCasesOnly() {
        let singles = HangulSyllable.jongseongTable.compactMap { $0 }.filter { final in
            HangulSyllable.jongseongIndex(of: final).flatMap(HangulSyllable.splitJongseong) == nil
        }
        #expect(singles.count == 16, "홑받침 수")
        var held: Set<String> = []
        for final in singles {
            for key in NaratgeulSource.consonantKeyList {
                let source = NaratgeulSource()
                source.onContext(JamoContext.of(Self.syllableWithFinal(final)))
                let events = source.accept(key: String(key), at: 0)
                if events == [.holdChanged] {
                    held.insert(String(final) + String(key))
                    #expect(source.pendingText == String(key))
                } else {
                    #expect(events == [.emit(.consonant(key))], "\(final)+\(key)")
                    #expect(source.pendingText.isEmpty)
                }
            }
        }
        #expect(held == ["ㄴㅅ", "ㄴㅇ", "ㄹㄴ", "ㄹㅇ"])
    }

    @Test("겹받침·받침 없음·초성만·조합 없음 뒤에는 보류하지 않는다")
    func noHoldWithoutSingleFinal() {
        for composing in ["앉", "닭", "아", "ㅇ", "ㅏ", ""] {
            for key in NaratgeulSource.consonantKeyList {
                let source = NaratgeulSource()
                source.onContext(JamoContext.of(composing))
                #expect(source.accept(key: String(key), at: 0) == [.emit(.consonant(key))], "조합 [\(composing)] + \(key)")
            }
        }
    }

    @Test("보류 뒤 자음·모음은 보류 자음을 먼저 내보낸다")
    func heldConsonantIsEmittedFirst() {
        let source = NaratgeulSource()
        source.onContext(JamoContext.of("안"))
        _ = source.accept(key: "ㅅ", at: 0)
        source.onContext(JamoContext.of("안"))
        #expect(source.accept(key: NaratgeulSource.keyAEO, at: 0) == [.emit(.consonant("ㅅ")), .emit(.vowel("ㅏ"))])
        #expect(source.pendingText.isEmpty)
    }

    @Test("와 + 획은 앞 모음을 남기고 바꾼 모음을 보류한다 — 획 한 번 더면 다시 합친다")
    func strokeSplitsAndMergesWa() {
        let source = NaratgeulSource()
        source.onContext(JamoContext.of("와"))
        #expect(source.accept(key: NaratgeulSource.keyStroke, at: 0) == [.replaceLast(.vowel("ㅗ")), .holdChanged])
        #expect(source.pendingText == "ㅑ")
        source.onContext(JamoContext.of("오"))
        #expect(source.accept(key: NaratgeulSource.keyStroke, at: 0) == [.replaceLast(.vowel("ㅘ"))])
        #expect(source.pendingText.isEmpty)
    }

    @Test("보류 모음 뒤 모음 키는 보류 모음을 먼저 내고 그 모음 위에서 판단한다")
    func heldVowelThenVowelKey() {
        let source = NaratgeulSource()
        source.onContext(JamoContext.of("와"))
        _ = source.accept(key: NaratgeulSource.keyStroke, at: 0)
        source.onContext(JamoContext.of("오"))
        // 오ㅑ + ㅣ → 오ㅒ: ㅑ를 내보낸 뒤(오토마타가 오를 확정하고 ㅑ를 조합) ㅣ가 ㅑ를 ㅒ로 바꾼다
        #expect(source.accept(key: "ㅣ", at: 0) == [.emit(.vowel("ㅑ")), .replaceLast(.vowel("ㅒ"))])
        #expect(source.pendingText.isEmpty)
    }

    @Test("리셋은 보류를 버린다")
    func resetDropsHold() {
        let source = NaratgeulSource()
        source.onContext(JamoContext.of("안"))
        _ = source.accept(key: "ㅅ", at: 0)
        source.reset()
        #expect(source.pendingText.isEmpty)
    }

    // MARK: - 키 열

    @Test("소스와 오토마타만으로 기대 글자가 된다", arguments: [
        ("ㅇ ㅏㅓ ㄴ ㅅ 획", "앉"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 획", "안ㅊ"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 획 획", "안ㅅ"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 획 획 획", "앉"),
        ("ㅇ 획 ㅏㅓ ㄹ ㄴ 획 획", "핥"),
        ("ㄴ 획 ㅏㅓ ㄹ ㄱ 획", "달ㅋ"),
        ("ㄱ ㅏㅓ ㄱ ㅅ 획 획 획", "갃"),
        ("ㅇ ㅏㅓ ㄹ ㅁ 획 획 획", "앎"),
        ("ㅇ ㅣ ㄴ 획 쌍", "이ㄸ"),
        ("ㅇ ㅣ ㄴ 획 쌍 ㅏㅓ", "이따"),
        ("ㄴ ㅏㅓ ㄹ ㅅ 쌍 ㅣ", "날씨"),
        ("ㅇ ㅏㅓ ㄴ ㅅ ⌫", "안"),
        ("ㅇ ㅏㅓ ㄴ ㅅ ⌫ ㅅ 획", "안ㅈ"),
        ("ㅇ ㅗㅜ ㅗㅜ ㅏㅓ ⌫ ㅏㅓ", "워"),
        // 와·워에 ㅏㅓ = 무변화(삼성 실측 2026-11-11 — 옛 가설 ㅘ↔ㅝ 토글은 틀림)
        ("ㅇ ㅗㅜ ㅏㅓ ㅏㅓ", "와"),
        ("ㅇ ㅗㅜ ㅗㅜ ㅏㅓ ㅏㅓ", "워"),
        // 외에 ㅏㅓ = 무변화, 와·워에 획 = 마지막 모음에 획을 걸고 앞 모음과 갈라짐
        ("ㅇ ㅗㅜ ㅣ ㅏㅓ", "외"),
        ("ㅇ ㅗㅜ ㅏㅓ 획", "오ㅑ"),
        ("ㅇ ㅗㅜ ㅗㅜ ㅏㅓ 획", "우ㅕ"),
        // 복모음 + 모음 키 = 무변화, ㅐ 계열 + ㅣ = 덧붙음
        ("ㅇ ㅗㅜ ㅏㅓ ㅗㅜ", "와"),
        ("ㅇ ㅗㅜ ㅏㅓ ㅣ ㅏㅓ", "왜"),
        ("ㅇ ㅗㅜ ㅗㅜ ㅣ ㅗㅜ", "위"),
        ("ㅇ ㅗㅜ ㅣ ㅣ", "외"),
        ("ㅇ ㅡ ㅣ ㅡ", "의"),
        ("ㅇ ㅡ ㅣ ㅏㅓ", "의"),
        ("ㅇ ㅏㅓ ㅣ ㅣ", "애ㅣ"),
        // 복모음 + ㅡ, ㅢ + ㅗㅜ도 무변화
        ("ㅇ ㅡ ㅣ ㅗㅜ", "의"),
        ("ㅇ ㅗㅜ ㅏㅓ ㅡ", "와"),
        ("ㅇ ㅗㅜ ㅗㅜ ㅣ ㅡ", "위"),
        // 와·워 + 획으로 갈라진 모음은 보류 — 획 한 번 더면 다시 합친다, ⌫·다른 키면 갈라진 채
        ("ㅇ ㅗㅜ ㅏㅓ 획 획", "와"),
        ("ㅇ ㅗㅜ ㅗㅜ ㅏㅓ 획 획", "워"),
        ("ㅇ ㅗㅜ ㅏㅓ 획 획 획", "오ㅑ"),
        ("ㅇ ㅗㅜ ㅏㅓ 획 ⌫ ㅏㅓ", "오ㅏ"),
        ("ㅇ ㅗㅜ ㅏㅓ 획 ㅣ", "오ㅒ"),
        ("ㅇ ㅗㅜ ㅏㅓ 획 ㄴ", "오ㅑㄴ"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 ⌫ 획", "앋"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 ⌫ ㅅ 획", "앉"),
        ("ㅇ ㅗㅜ ㅏㅓ ㅣ ⌫", "오"),
        ("ㅇ ㅏㅓ ␣ 획", "아 "),
        ("ㅇ ㅏㅓ ㄴ ㅅ ␣", "안ㅅ "),
        ("ㄱ 쌍 ㅏㅓ ㄱ 쌍", "깎"),
    ])
    func sequences(keys: String, expected: String) {
        #expect(Self.typed(keys) == expected, "\(keys)")
    }

    @Test("시각을 보지 않는다 — 같은 키를 0초·0.05초·13초 간격으로 눌러도 같다")
    func ignoresTimestamps() {
        let keys = ["ㅇ", "ㅏㅓ", "ㄴ", "ㅅ", "획", "획", "ㅗㅜ", "쌍", "ㅏㅓ", "ㅏㅓ", "ㅣ"]
        let results = [0.0, 0.05, 13.0].map { step -> String in
            var harness = TypingHarness(source: NaratgeulSource())
            for (index, key) in keys.enumerated() { harness.press(key, at: Double(index) * step) }
            return harness.finish()
        }
        #expect(Set(results).count == 1, "간격마다 결과가 다르다")
    }

    // MARK: - 계약

    @Test("무동작은 다른 이벤트와 함께 오지 않고, 되돌리기는 받침이 있을 때만 보류와 함께 온다 — 무작위 2만 키")
    func contractOverRandomKeys() {
        let keys = NaratgeulSource.letterKeys + [" ", "1"]
        var random = SeededRandom(seed: 20_261_110)
        let source = NaratgeulSource()
        var automaton = HangulAutomaton()
        for _ in 0..<20_000 {
            let context = JamoContext.of(automaton.composingText)
            source.onContext(context)
            let events = source.accept(key: random.pick(keys), at: 0)
            if events.contains(.ignored) { #expect(events == [.ignored]) }
            if events.contains(.revertLastJamo) {
                #expect(context.finalConsonant != nil, "받침 없이 되돌리기")
                #expect(events == [.revertLastJamo, .holdChanged])
            }
            if events.isEmpty {
                _ = automaton.commit()
                source.reset()
            }
            for event in events {
                switch event {
                case .emit(let jamo): _ = automaton.input(jamo)
                case .replaceLast(let jamo): _ = automaton.replaceLast(jamo)
                case .revertLastJamo: _ = automaton.backspace()
                case .pendingChanged: Issue.record("나랏글은 천지인 pending 이벤트를 내지 않는다")
                case .holdChanged, .ignored: break
                }
            }
            // 보류 글자는 늘 자모 하나다(받침 뒤 자음 또는 와·워 + 획으로 갈라진 모음)
            #expect(source.pendingText.count <= 1)
        }
    }

    @Test("문맥을 알려 주지 않으면 조합 없음으로 본다 — 옛 문맥을 다시 쓰지 않는다")
    func missingContextDegradesToEmpty() {
        let source = NaratgeulSource()
        source.onContext(JamoContext.of("ㄱ"))
        #expect(source.accept(key: NaratgeulSource.keyStroke, at: 0) == [.replaceLast(.consonant("ㅋ"))])
        // 다음 키 전에 문맥이 오지 않았다 — 바꿀 것이 없다고 본다
        #expect(source.accept(key: NaratgeulSource.keyStroke, at: 0) == [.ignored])
    }

    @Test("보류 ⌫는 조합을 끝내고, 한 키 접기를 쓰고, 키 재생 ⌫·스페이스 이동은 쓰지 않는다")
    func sourceFlags() {
        let source = NaratgeulSource()
        #expect(source.pendingBackspaceEndsComposition)
        #expect(source.coalescesKeyOutput)
        #expect(!source.prefersKeystrokeReplayBackspace)
        #expect(!source.spaceAdvancesWhileComposing)
        #expect(source.identifier == "naratgeul")
        #expect(Set(NaratgeulSource.letterKeys).count == 12)
        #expect(NaratgeulSource.letterKeys == ["ㄱ", "ㄴ", "ㄹ", "ㅁ", "ㅅ", "ㅇ", "ㅏㅓ", "ㅗㅜ", "ㅣ", "ㅡ", "획", "쌍"])
    }

    @Test("다른 세 자판은 보류 ⌫ 조합 종료·한 키 접기를 쓰지 않는다")
    func otherLayoutsUseDefaults() {
        let sources: [JamoSource] = [DubeolsikSource(), CheonjiinSource(), DanmoeumSource()]
        for source in sources {
            #expect(!source.pendingBackspaceEndsComposition, "\(source.identifier)")
            #expect(!source.coalescesKeyOutput, "\(source.identifier)")
        }
    }

    @Test("자모 아닌 키는 빈 배열이고 보류를 건드리지 않는다")
    func nonJamoKeysLeaveHold() {
        let source = NaratgeulSource()
        source.onContext(JamoContext.of("안"))
        _ = source.accept(key: "ㅅ", at: 0)
        for key in [" ", "1", ",", "ㄷ", "ㅂ", "a", "ㅏ"] {
            #expect(source.accept(key: key, at: 0).isEmpty, "\(key)")
            #expect(source.pendingText == "ㅅ")
        }
    }

    // MARK: - 문맥

    @Test("문맥은 조합 글자 하나에서 성분을 읽는다")
    func contextReadsComponents() {
        let syllable = JamoContext.of("앉")
        #expect(syllable.isComposing)
        #expect(syllable.choseong == "ㅇ")
        #expect(syllable.jungseong == "ㅏ")
        #expect(syllable.finalConsonant == "ㄵ")
        #expect(syllable.finalComponents?.first == "ㄴ")
        #expect(syllable.finalComponents?.second == "ㅈ")
        #expect(syllable.withoutLastFinalComponent() == JamoContext.of("안"))
        #expect(JamoContext.of("안").withoutLastFinalComponent() == JamoContext.of("아"))
        #expect(JamoContext.of("아").withoutLastFinalComponent() == JamoContext.of("아"))

        let initial = JamoContext.of("ㄱ")
        #expect(initial.choseong == "ㄱ" && initial.jungseong == nil && initial.finalConsonant == nil)
        let vowel = JamoContext.of("ㅘ")
        #expect(vowel.choseong == nil && vowel.jungseong == "ㅘ")
        for nothing in ["", "가나", "a", "1", "ㄳ"] {
            #expect(JamoContext.of(nothing) == .empty, "\(nothing)")
            #expect(!JamoContext.of(nothing).isComposing)
        }
    }

    @Test("받침 결합 판정은 오토마타와 같은 표를 쓴다")
    func canJoinAsFinalUsesAutomatonTables() {
        #expect(JamoContext.of("아").canJoinAsFinal("ㄴ"))
        #expect(!JamoContext.of("아").canJoinAsFinal("ㄸ"))   // ㄸ·ㅃ·ㅉ은 받침이 될 수 없다
        #expect(JamoContext.of("안").canJoinAsFinal("ㅈ"))    // ㄵ
        #expect(!JamoContext.of("안").canJoinAsFinal("ㅅ"))
        #expect(!JamoContext.of("앉").canJoinAsFinal("ㅈ"))   // 겹받침에 더 붙지 않는다
        #expect(!JamoContext.of("ㄱ").canJoinAsFinal("ㄱ"))   // 중성이 없다
        #expect(!JamoContext.of("ㅏ").canJoinAsFinal("ㄱ"))   // 초성이 없다
        #expect(!JamoContext.empty.canJoinAsFinal("ㄱ"))
    }

    // MARK: - 글자 가림 (보안 규칙 — 입력 텍스트를 로그로 내보내지 않는다)

    static func containsHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x3131...0x318E).contains($0.value) }
    }

    @Test("문맥·소스의 설명 문자열에 글자가 실리지 않는다")
    func descriptionsAreRedacted() {
        let context = JamoContext.of("앉")
        var dumped = ""
        dump(context, to: &dumped)
        for text in [String(describing: context), String(reflecting: context), "\(context)", dumped] {
            #expect(!Self.containsHangul(text), "문맥 설명에 글자: \(text.count)자")
        }

        let source = NaratgeulSource()
        source.onContext(JamoContext.of("안"))
        _ = source.accept(key: "ㅅ", at: 0)
        #expect(source.pendingText == "ㅅ")
        var dumpedSource = ""
        dump(source, to: &dumpedSource)
        for text in [String(describing: source), String(reflecting: source), "\(source)", dumpedSource] {
            #expect(!Self.containsHangul(text), "소스 설명에 글자: \(text.count)자")
        }
    }
}
