import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// **키 하나의 문서 연산열** — 나랏글은 키 하나의 이벤트를 모두 오토마타에 먹인 뒤 한 번에 낸다(`JamoSource.coalescesKeyOutput`) —
/// 글자 키 하나 = 지우기 묶음 ≤ 1 + 넣기 ≤ 1. 기존 세 자판은 기본값(안 접음)이라 이벤트마다 반영한다(연산열 불변 —
/// `ThreeLayoutControllerGoldenTests` 900행). 설계 `docs/v1.5.0/design-reviews/naratgeul.md` 1-3절, 안드로이드 `NaratgeulKeyOutputTest`.
///
/// iOS는 조합을 「직전 조합 글자 수만큼 지우고 다시 넣기」로 표현한다 — 안드로이드의 `Commit`·`SetComposing`이 여기서는
/// `delete(조합 글자 수)` + `insert(확정분 + 조합 + 보류)` 한 쌍이다.
@MainActor
@Suite("나랏글 키 하나의 연산열")
struct NaratgeulKeyOutputTests {

    typealias Operation = CursorDocument.Operation

    /// 접기를 끈 나랏글 — **시험 안에서만 만든 변이**(접기 전 동작). 위 시험이 이 회귀를 잡는지 보는 데만 쓴다
    final class UncoalescedNaratgeul: JamoSource {
        let inner = NaratgeulSource()
        var identifier: String { inner.identifier }
        func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent] { inner.accept(key: key, at: timestamp) }
        func reset() { inner.reset() }
        var pendingText: String { inner.pendingText }
        var prefersKeystrokeReplayBackspace: Bool { inner.prefersKeystrokeReplayBackspace }
        var spaceAdvancesWhileComposing: Bool { inner.spaceAdvancesWhileComposing }
        func onContext(_ context: JamoContext) { inner.onContext(context) }
        var pendingBackspaceEndsComposition: Bool { inner.pendingBackspaceEndsComposition }
        var coalescesKeyOutput: Bool { false }
    }

    /// 천지인에 접기를 켠 변이 — 접기를 공유하면 천지인 연산열이 바뀐다는 것을 보이는 데만 쓴다
    final class CoalescedCheonjiin: JamoSource {
        let inner = CheonjiinSource()
        var identifier: String { inner.identifier }
        func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent] { inner.accept(key: key, at: timestamp) }
        func reset() { inner.reset() }
        var pendingText: String { inner.pendingText }
        var prefersKeystrokeReplayBackspace: Bool { inner.prefersKeystrokeReplayBackspace }
        var spaceAdvancesWhileComposing: Bool { inner.spaceAdvancesWhileComposing }
        var coalescesKeyOutput: Bool { true }
    }

    /// 한 키에 이벤트 둘(ㄱ과 ㅏ)을 내는 시험용 자판
    final class TwoEventSource: JamoSource {
        let coalescesKeyOutput: Bool
        init(coalesces: Bool) { coalescesKeyOutput = coalesces }
        let identifier = "two-event"
        func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent] { [.emit(.consonant("ㄱ")), .emit(.vowel("ㅏ"))] }
        func reset() {}
    }

    static func press(_ controller: InputController, _ key: String) {
        switch key {
        case "⌫": controller.handle(.backspace)
        case "␣": controller.handle(.space)
        default: controller.handle(.character(key))
        }
    }

    /// `prefix`를 친 뒤 `key` 하나가 낸 문서 연산열과 최종 문서(조합 확정 전 화면 그대로)
    static func opsOfLastKey(_ prefix: String, _ key: String,
                             source: JamoSource = NaratgeulSource()) -> (ops: [Operation], text: String) {
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: source, clock: { 0 })
        for token in prefix.split(separator: " ") { press(controller, String(token)) }
        let mark = document.operations.count
        press(controller, key)
        return (Array(document.operations[mark...]), document.text)
    }

    @Test("키 하나의 연산열이 정해진 모양이다", arguments: [
        // 보류 해제(보류 + 모음) — 접기 전에는 delete(2)·insert(안ㅅ)·delete(1)·insert(사)
        ("ㅇ ㅏㅓ ㄴ ㅅ", "ㅏㅓ", [Operation.delete(2), .insert("안사")], "안사"),
        ("ㅇ ㅏㅓ ㄴ ㅇ", "ㅏㅓ", [.delete(2), .insert("안아")], "안아"),
        ("ㅇ ㅏㅓ ㄹ ㅇ", "ㅏㅓ", [.delete(2), .insert("알아")], "알아"),
        ("ㅇ ㅏㅓ ㄹ ㄴ", "ㅣ", [.delete(2), .insert("알니")], "알니"),
        ("ㄴ ㅏㅓ ㄹ ㅅ 쌍", "ㅣ", [.delete(2), .insert("날씨")], "날씨"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 쌍", "ㅏㅓ", [.delete(2), .insert("안짜")], "안짜"),
        // 보류 해제(보류 + 자음) — 접기 전에는 delete(2)·insert(안ㅅ)·delete(1)·insert(ㅅㄱ)
        ("ㅇ ㅏㅓ ㄴ ㅅ", "ㄱ", [.delete(2), .insert("안ㅅㄱ")], "안ㅅㄱ"),
        ("ㅇ ㅏㅓ ㄹ ㄴ", "ㅁ", [.delete(2), .insert("알ㄴㅁ")], "알ㄴㅁ"),
        // 보류·병합·재분리 — 교체 한 쌍
        ("ㅇ ㅏㅓ ㄴ", "ㅅ", [.delete(1), .insert("안ㅅ")], "안ㅅ"),
        ("ㅇ ㅏㅓ ㄴ ㅅ", "획", [.delete(2), .insert("앉")], "앉"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획", "획", [.delete(1), .insert("안ㅊ")], "안ㅊ"),
        ("ㅇ ㅏㅓ ㄴ ㅅ 획 획", "획", [.delete(2), .insert("안ㅅ")], "안ㅅ"),
        ("ㄴ 획 ㅏㅓ ㄹ ㄱ", "획", [.delete(1), .insert("달ㅋ")], "달ㅋ"),
        ("ㅇ ㅏㅓ ㄹ ㅁ 획", "획", [.delete(1), .insert("앒")], "앒"),
        ("ㅇ ㅗㅜ ㅏㅓ", "획", [.delete(1), .insert("오ㅑ")], "오ㅑ"),
        ("ㅇ ㅗㅜ ㅏㅓ 획", "획", [.delete(2), .insert("와")], "와"),
        // 병합 뒤 모음 — 도깨비불(두벌식과 같은 모양)
        ("ㅇ ㅏㅓ ㄴ ㅅ 획", "ㅏㅓ", [.delete(1), .insert("안자")], "안자"),
        // 보류 ⌫ — 보류를 지우고 조합을 끝낸다(글자 키가 아니다 — 접기와 무관)
        ("ㅇ ㅏㅓ ㄴ ㅅ", "⌫", [.delete(2), .insert("안")], "안"),
    ] as [(String, String, [Operation], String)])
    func exactOperations(prefix: String, key: String, expected: [Operation], text: String) {
        let (ops, document) = Self.opsOfLastKey(prefix, key)
        #expect(ops == expected, "\(prefix) + \(key)")
        #expect(document == text)
    }

    @Test("글자 키는 확정된 앞 글자를 지우지 않는다 — 지우는 수는 늘 직전 조합 글자 수다(무작위 2만 키)")
    func letterKeysNeverDeleteCommittedText() {
        var random = SplitMix64(seed: 2026_11_26)
        let keys = NaratgeulSource.letterKeys + ["⌫", "␣"]
        let document = CursorDocument()
        let source = NaratgeulSource()
        let controller = InputController(output: document, hangulSource: source, clock: { 0 })
        var letterKeys = 0
        for _ in 0..<20_000 {
            let key = random.pick(keys)
            // 문서의 조합 영역 = 오토마타 조합 글자 하나 + 보류 자모(있으면). 보류는 늘 조합 중에만 선다
            let composingBefore = controller.isComposing ? 1 + source.pendingText.count : 0
            let mark = document.operations.count
            let overDeletesBefore = document.overDeletes
            Self.press(controller, key)
            #expect(document.text.hasSuffix(controller.textTail), "꼬리가 문서 끝과 어긋났다")
            guard NaratgeulSource.letterKeys.contains(key) else { continue }
            letterKeys += 1
            let ops = Array(document.operations[mark...])
            let deletes = ops.compactMap { operation -> Int? in
                if case .delete(let count) = operation { return count }
                return nil
            }
            let inserts = ops.filter { operation in
                if case .insert = operation { return true }
                return false
            }
            #expect(deletes.count <= 1 && inserts.count <= 1, "\(key) 연산 \(ops.count)개")
            #expect(deletes.allSatisfy { $0 == composingBefore }, "\(key) — 조합 \(composingBefore)자인데 \(deletes)자를 지웠다")
            #expect(document.overDeletes == overDeletesBefore, "\(key)가 문서 처음 너머를 지웠다")
        }
        #expect(letterKeys > 15_000)
    }

    @Test("무동작 키는 연산이 없고 문서 변경 번호도 그대로다")
    func ignoredKeyHasNoOperations() {
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: NaratgeulSource(), clock: { 0 })
        for key in ["ㄱ", "ㅏㅓ"] { Self.press(controller, key) }
        let (ops, revision) = (document.operations.count, controller.documentRevision)
        Self.press(controller, NaratgeulSource.keyDouble)
        #expect(document.operations.count == ops)
        #expect(controller.documentRevision == revision)
        #expect(document.text == "가")
        #expect(controller.isComposing, "조합도 그대로다")
    }

    @Test("무동작 키는 스페이스 두 번 마침표 연쇄를 끊지 않는다")
    func ignoredKeyKeepsDoubleSpaceChain() {
        var now: TimeInterval = 0
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: NaratgeulSource(), clock: { now })
        for key in ["ㅇ", "ㅏㅓ", "␣"] { now += 0.1; Self.press(controller, key) }
        now += 0.1
        Self.press(controller, NaratgeulSource.keyStroke)   // 조합 없음 — 무동작
        now += 0.1
        Self.press(controller, "␣")
        #expect(document.text == "아. ")
    }

    @Test("무동작 키는 시프트 한 번·자동 대문자 상태를 건드리지 않는다")
    func ignoredKeyKeepsShift() {
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: NaratgeulSource(), clock: { 0 })
        controller.handle(.shift)
        #expect(controller.shift == .once)
        Self.press(controller, NaratgeulSource.keyStroke)
        #expect(controller.shift == .once, "무동작 키가 시프트를 소비했다")
        Self.press(controller, "ㄱ")
        #expect(controller.shift == .off, "글자 키는 시프트를 소비한다")
    }

    @Test("변이(접기 끔)는 접기 전 연산열을 낸다 — 위 시험이 이 회귀를 잡는다")
    func uncoalescedVariantIsCaught() {
        let vowel = Self.opsOfLastKey("ㅇ ㅏㅓ ㄴ ㅅ", "ㅏㅓ", source: UncoalescedNaratgeul())
        #expect(vowel.ops == [.delete(2), .insert("안ㅅ"), .delete(1), .insert("사")])
        #expect(vowel.ops != [.delete(2), .insert("안사")])
        let consonant = Self.opsOfLastKey("ㅇ ㅏㅓ ㄴ ㅅ", "ㄱ", source: UncoalescedNaratgeul())
        #expect(consonant.ops == [.delete(2), .insert("안ㅅ"), .delete(1), .insert("ㅅㄱ")])
        // 최종 글자는 같다 — 차이는 호스트가 보는 중간 상태뿐(그래서 최종 문서만 보는 시험은 못 잡는다)
        #expect(vowel.text == "안사" && consonant.text == "안ㅅㄱ")
    }

    @Test("기존 세 자판과 기본 구현은 접지 않는다")
    func defaultIsNotCoalesced() {
        let sources: [JamoSource] = [DubeolsikSource(), CheonjiinSource(), DanmoeumSource()]
        for source in sources { #expect(!source.coalescesKeyOutput, "\(source.identifier)") }
        #expect(NaratgeulSource().coalescesKeyOutput)
    }

    @Test("컨트롤러는 속성이 거짓이면 이벤트마다, 참이면 한 번에 낸다")
    func controllerHonorsCoalescing() {
        #expect(Self.opsOfLastKey("", "x", source: TwoEventSource(coalesces: false)).ops == [.insert("ㄱ"), .delete(1), .insert("가")])
        #expect(Self.opsOfLastKey("", "x", source: TwoEventSource(coalesces: true)).ops == [.insert("가")])
    }

    @Test("천지인 자음 키는 보류 점들과 자음을 따로 낸다 — 접기를 공유하면 연산열이 바뀌는 자판이라 기본값이 거짓이어야 한다")
    func cheonjiinMustNotCoalesce() {
        // ㅇ ㆍ ㆍ 뒤 ㄴ — 천지인 소스가 emit(ㆍ)·emit(ㆍ)·emit(ㄴ) 셋을 낸다
        let plain = Self.opsOfLastKey("ㅇ ㆍ ㆍ", "ㄴ", source: CheonjiinSource())
        #expect(plain.ops == [.delete(3), .insert("ㅇㆍ"), .insert("ㆍ"), .insert("ㄴ")])
        // 시험 안 변이: 천지인에 접기를 켜면 연산열이 달라진다(최종 글자는 같다)
        let forced = Self.opsOfLastKey("ㅇ ㆍ ㆍ", "ㄴ", source: CoalescedCheonjiin())
        #expect(forced.ops == [.delete(3), .insert("ㅇㆍㆍㄴ")])
        #expect(plain.text == "ㅇㆍㆍㄴ" && forced.text == "ㅇㆍㆍㄴ")
    }

    @Test("되돌리기는 조합이 없으면 문서를 지우지 않는다")
    func revertWithoutCompositionIsGuarded() {
        /// 조합 없이 되돌리기를 내는 시험용 자판(소스 계약 위반) — 컨트롤러가 막는지 본다
        final class RevertingSource: JamoSource {
            let coalescesKeyOutput: Bool
            init(coalesces: Bool) { coalescesKeyOutput = coalesces }
            let identifier = "reverting"
            func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent] {
                key == "r" ? [.revertLastJamo] : (key == "a" ? [.emit(.vowel("ㅏ"))] : [])
            }
            func reset() {}
        }
        for coalesces in [false, true] {
            let document = CursorDocument()
            let controller = InputController(output: document, hangulSource: RevertingSource(coalesces: coalesces), clock: { 0 })
            controller.insertProvidedText("확정")
            let mark = document.operations.count
            controller.handle(.character("r"))
            #expect(document.text == "확정", "접기 \(coalesces)")
            #expect(document.operations[mark...].allSatisfy { if case .delete(let count) = $0 { count == 0 } else { true } })
        }
    }
}
