import Testing
import TadakDomain
@testable import KeyboardCore

/// 이메일·URL 칸의 자동 대문자(v1.6.0, PDR `auto-capitalization.md` 마지막 개정).
///
/// 앱이 칸을 옮길 때 대문자 규칙을 입력란 종류보다 먼저 바꿔 알려 주면 「이메일 칸인데 문장 첫 글자 대문자」인 순간이 생기고,
/// 그때 영어 대문자 자판이 스쳤다(`docs/v1.6.0/release/verify-se2-first-three.md`).
@MainActor
@Suite("자동 대문자 — 이메일·URL 칸")
struct AutoCapitalizationFieldTests {

    @Test("이메일·URL 칸에서는 첫 글자 대문자(문장·낱말)를 하지 않고, 모든 글자 대문자는 앱이 준 그대로다", arguments: [
        (AutoCapitalization.none, AutoCapitalization.none), (.sentences, .none), (.words, .none), (.allCharacters, .allCharacters)
    ])
    func emailOrURLField(rule: AutoCapitalization, expected: AutoCapitalization) {
        #expect(rule.inField(isEmailOrURL: true) == expected)
    }

    @Test("그 밖의 칸은 앱이 준 규칙 그대로다", arguments: [AutoCapitalization.none, .sentences, .words, .allCharacters])
    func otherFieldsKeepTheRule(rule: AutoCapitalization) {
        #expect(rule.inField(isEmailOrURL: false) == rule)
    }

    /// 조립 지점이 하는 일 그대로 — 칸에 맞춘 규칙을 컨트롤러에 건다
    private func apply(_ rule: AutoCapitalization, isEmailOrURL: Bool, to controller: InputController) {
        controller.autoCapitalization = rule.inField(isEmailOrURL: isEmailOrURL)
    }

    private func emailController(_ output: RecordingOutput) -> InputController {
        let controller = InputController(output: output, startsInHangul: false)
        controller.syncWithDocument(documentTail: nil)
        apply(.none, isEmailOrURL: true, to: controller)
        return controller
    }

    @Test("이메일 칸에서 대문자 규칙만 먼저 바뀌어도 시프트가 켜지지 않는다", arguments: [AutoCapitalization.sentences, .words])
    func ruleArrivingBeforeFieldTypeDoesNotShift(rule: AutoCapitalization) {
        let controller = emailController(RecordingOutput())
        apply(rule, isEmailOrURL: true, to: controller)
        #expect(controller.shift == .off)
        controller.setLetterLanguage(.hangul)            // 이어서 종류가 왔다 — 한글을 기억한 일반 칸
        apply(rule, isEmailOrURL: false, to: controller)
        #expect(controller.mode == .hangul)
        #expect(controller.shift == .off)
    }

    @Test("영어로 쓰던 사람은 일반 칸에 오면 첫 글자가 대문자다")
    func englishUserStillStartsWithCapitalInGeneralField() {
        let output = RecordingOutput()
        let controller = emailController(output)
        apply(.sentences, isEmailOrURL: true, to: controller)
        #expect(controller.shift == .off)
        controller.setLetterLanguage(.english)
        apply(.sentences, isEmailOrURL: false, to: controller)
        #expect(controller.shift == .once)
        controller.handle(.character("a"))
        controller.handle(.character("b"))
        #expect(output.text == "Ab")
    }

    @Test("일반 칸에서 자동으로 켜진 대문자는 이메일 칸에 오면 꺼진다")
    func autoShiftTurnsOffInEmailField() {
        let controller = InputController(output: RecordingOutput(), startsInHangul: false)
        controller.syncWithDocument(documentTail: nil)
        apply(.sentences, isEmailOrURL: false, to: controller)
        #expect(controller.shift == .once)
        apply(.sentences, isEmailOrURL: true, to: controller)
        #expect(controller.shift == .off)
    }

    @Test("이메일 칸에서 사용자가 켠 시프트와 고정은 그대로다", arguments: [(1, ShiftState.once), (2, .capsLock)])
    func manualShiftSurvives(taps: Int, expected: ShiftState) {
        let controller = emailController(RecordingOutput())
        for _ in 0..<taps { controller.handle(.shift) }
        #expect(controller.shift == expected)
        apply(.sentences, isEmailOrURL: true, to: controller)
        #expect(controller.shift == expected)
    }
}
