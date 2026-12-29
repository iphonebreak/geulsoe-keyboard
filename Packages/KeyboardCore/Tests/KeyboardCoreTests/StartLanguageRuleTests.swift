import Testing
import TadakDomain
@testable import KeyboardCore

/// 시작 언어 판정(v1.6.0, PDR `last-language.md`) — 「전에 쓰던 언어로 다시 열기」.
///
/// 시험 속 키보드(`Keyboard`)는 조립 지점이 하는 일을 그대로 흉내 낸다: 판정이 언어를 돌려주면 그 언어로 바꾸고,
/// 저장하라고 하면 센다. 저장소를 새 규칙에 넘기는 것이 「키보드가 새로 떴을 때」다.
@Suite("시작 언어 — 전에 쓰던 언어로 다시 열기")
struct StartLanguageRuleTests {

    private struct Keyboard {
        private(set) var rule: StartLanguageRule
        private(set) var language: LetterLanguage
        private(set) var stored: LetterLanguage?
        private(set) var saveCount = 0

        /// 새 뷰 컨트롤러 — 저장값으로 시작한다
        init(stored: LetterLanguage?) {
            rule = StartLanguageRule(remembered: stored)
            language = rule.startLanguage
            self.stored = stored
        }

        mutating func appear(in field: StartLanguageField?) {
            rule.remember(stored)
            apply(field, isAppearing: true)
        }

        mutating func move(to field: StartLanguageField?) {
            apply(field, isAppearing: false)
        }

        mutating func toggle(isSecure: Bool = false) {
            language = language == .hangul ? .english : .hangul
            if let saved = rule.languageToSave(afterTogglingTo: language, isSecure: isSecure) {
                stored = saved
                saveCount += 1
            }
        }

        private mutating func apply(_ field: StartLanguageField?, isAppearing: Bool) {
            if let target = rule.language(entering: field, isAppearing: isAppearing) { language = target }
        }
    }

    private func appeared(stored: LetterLanguage?, in field: StartLanguageField?) -> Keyboard {
        var keyboard = Keyboard(stored: stored)
        keyboard.appear(in: field)
        return keyboard
    }

    private static let latinFields: [StartLanguageField] = [.email, .url, .asciiCapable]

    // MARK: 새로 뜰 때

    @Test("일반 칸에서 영어를 고르고 다시 뜨면 영어로 시작한다")
    func englishSurvivesReappearance() {
        var first = appeared(stored: nil, in: .general)
        #expect(first.language == .hangul, "기억이 없으면 한글")
        first.toggle()
        #expect(first.stored == .english)

        let second = Keyboard(stored: first.stored)
        #expect(second.language == .english, "칸을 알기 전 첫 배열부터 영어다")
        #expect(appeared(stored: first.stored, in: .general).language == .english)
    }

    @Test("기억이 없으면 한글이고 저장하지 않는다")
    func noMemoryStartsInHangul() {
        let keyboard = appeared(stored: nil, in: .general)
        #expect(keyboard.language == .hangul)
        #expect(keyboard.saveCount == 0)
    }

    @Test("일반 칸에서 한영 두 번이면 마지막 언어를 기억한다")
    func lastToggleWins() {
        var keyboard = appeared(stored: nil, in: .general)
        keyboard.toggle()
        keyboard.toggle()
        #expect(keyboard.stored == .hangul)
        #expect(keyboard.saveCount == 2)
        #expect(appeared(stored: keyboard.stored, in: .general).language == .hangul)
    }

    @Test("영문 칸은 기억과 무관하게 영어로 시작하고, 저절로 된 영어는 저장하지 않는다", arguments: latinFields)
    func latinFieldStartsInEnglish(field: StartLanguageField) {
        for stored in [LetterLanguage?.none, .hangul, .english] {
            let keyboard = appeared(stored: stored, in: field)
            #expect(keyboard.language == .english)
            #expect(keyboard.saveCount == 0)
        }
    }

    @Test("영문 칸에서 직접 누른 한영은 저장하지 않고, 다음 일반 칸은 기억한 언어로 시작한다", arguments: latinFields)
    func toggleInLatinFieldIsNotRemembered(field: StartLanguageField) {
        var keyboard = appeared(stored: .english, in: field)
        keyboard.toggle()
        #expect(keyboard.language == .hangul)
        #expect(keyboard.saveCount == 0)
        #expect(appeared(stored: keyboard.stored, in: .general).language == .english)
        #expect(appeared(stored: keyboard.stored, in: field).language == .english, "같은 칸에 다시 뜨면 다시 영어")
    }

    @Test("영문 칸에서 한글로 바꾼 뒤 같은 뷰 컨트롤러가 그 칸에 다시 뜨면 영어다", arguments: latinFields)
    func reappearingInSameLatinFieldStartsInEnglish(field: StartLanguageField) {
        var keyboard = appeared(stored: .hangul, in: field)
        keyboard.toggle()
        #expect(keyboard.language == .hangul)
        keyboard.appear(in: field)              // 규칙 값은 그대로 — 새로 뜬 것만 다르다
        #expect(keyboard.language == .english)
        #expect(keyboard.saveCount == 0)
    }

    @Test("함께 살아 있던 뷰 컨트롤러가 다시 뜨면 낡은 값 대신 새로 읽은 값을 쓴다")
    func reappearanceUsesFreshlyReadMemory() {
        var rule = StartLanguageRule(remembered: .hangul)
        #expect(rule.language(entering: .general, isAppearing: true) == .hangul)
        rule.remember(.english)
        #expect(rule.language(entering: .general, isAppearing: true) == .english)
    }

    // MARK: 떠 있는 채로 칸을 옮길 때

    @Test("이메일에서 일반 칸으로 옮기면 기억한 언어로 돌아간다", arguments: [LetterLanguage.hangul, .english])
    func leavingLatinFieldRestoresMemory(stored: LetterLanguage) {
        var keyboard = appeared(stored: stored, in: .general)
        keyboard.move(to: .email)
        #expect(keyboard.language == .english)
        keyboard.toggle()                       // 그 칸에서만 사는 한글
        keyboard.move(to: .general)
        #expect(keyboard.language == stored)
        #expect(keyboard.saveCount == 0)
    }

    @Test("영문 칸에서 일반 칸으로 나온 뒤 누른 한영은 한 번 저장한다", arguments: latinFields)
    func toggleAfterLeavingLatinFieldIsSavedOnce(field: StartLanguageField) {
        var keyboard = appeared(stored: .hangul, in: field)
        keyboard.move(to: .general)
        #expect(keyboard.saveCount == 0)
        keyboard.toggle()
        #expect(keyboard.saveCount == 1, "영문 칸에 들렀다고 저장이 막히면 안 된다")
        #expect(keyboard.stored == .english)
    }

    @Test("일반 칸에서 고른 언어는 영문 칸에 들렀다 나와도 남는다 — 처음 저장값으로 돌아가지 않는다", arguments: [LetterLanguage.hangul, .english])
    func leavingLatinFieldRestoresNewlyChosenLanguage(stored: LetterLanguage) {
        var keyboard = appeared(stored: stored, in: .general)
        keyboard.toggle()
        let chosen = keyboard.language
        #expect(chosen != stored)
        keyboard.move(to: .email)
        #expect(keyboard.language == .english)
        keyboard.move(to: .general)
        #expect(keyboard.language == chosen)
    }

    @Test("이메일 → 숫자 → 일반도 기억한 언어로 돌아간다")
    func leavingLatinFieldThroughNumberPadRestoresMemory() {
        var keyboard = appeared(stored: .hangul, in: .email)
        keyboard.move(to: .numeric)
        #expect(keyboard.language == .english, "숫자 칸은 언어를 건드리지 않는다")
        keyboard.move(to: .general)
        #expect(keyboard.language == .hangul)
    }

    @Test("종류가 다른 영문 칸으로 옮기면 한글로 바꿔 두었어도 영어다")
    func movingBetweenLatinFieldsStartsInEnglish() {
        var keyboard = appeared(stored: .hangul, in: .email)
        keyboard.toggle()
        keyboard.move(to: .url)
        #expect(keyboard.language == .english)
    }

    @Test("이메일 → 일반 → 이메일은 영어 → 기억한 언어 → 영어")
    func returningToSameLatinFieldStartsInEnglishAgain() {
        var keyboard = appeared(stored: .hangul, in: .email)
        keyboard.move(to: .general)
        #expect(keyboard.language == .hangul)
        keyboard.move(to: .email)
        #expect(keyboard.language == .english)
    }

    @Test("일반 칸끼리 옮기거나 같은 칸이 다시 적용돼도 아무것도 하지 않는다")
    func generalFieldsNeverChangeLanguage() {
        var rule = StartLanguageRule(remembered: .hangul)
        _ = rule.language(entering: .general, isAppearing: true)
        for _ in 0..<3 { #expect(rule.language(entering: .general, isAppearing: false) == nil) }
        #expect(rule.language(entering: .numeric, isAppearing: false) == nil)
        #expect(rule.language(entering: .general, isAppearing: false) == nil, "일반 → 숫자 → 일반도 그대로")
    }

    @Test("이메일에서 한글로 바꾼 뒤 같은 종류가 다시 적용돼도 한글 그대로다", arguments: latinFields)
    func sameLatinFieldReappliedKeepsUserChoice(field: StartLanguageField) {
        var keyboard = appeared(stored: .english, in: field)
        keyboard.toggle()
        for _ in 0..<3 { keyboard.move(to: field) }
        #expect(keyboard.language == .hangul)
    }

    @Test("종류를 모르면 아무것도 하지 않고, 이어서 일반 칸이 오면 기억한 언어로 돌아간다")
    func unknownFieldChangesNothing() {
        var keyboard = appeared(stored: .hangul, in: .email)
        keyboard.move(to: nil)
        #expect(keyboard.language == .english)
        keyboard.move(to: .general)
        #expect(keyboard.language == .hangul)
    }

    @Test("이메일 → 모름 → 이메일은 같은 칸으로 본다 — 바꿔 둔 한글이 튀지 않는다")
    func unknownBetweenSameLatinFieldKeepsUserChoice() {
        var keyboard = appeared(stored: .english, in: .email)
        keyboard.toggle()
        keyboard.move(to: nil)
        keyboard.move(to: .email)
        #expect(keyboard.language == .hangul)
    }

    @Test("종류를 모르는 채 뜨면 기억한 언어로 시작해 있고, 늦게 온 종류가 이메일이면 영어가 된다")
    func appearingWithUnknownField() {
        for stored in [LetterLanguage.hangul, .english] {
            var keyboard = appeared(stored: stored, in: nil)
            #expect(keyboard.language == stored)
            keyboard.move(to: .general)
            #expect(keyboard.language == stored)
            keyboard.move(to: .email)
            #expect(keyboard.language == .english)
        }
        var late = appeared(stored: .hangul, in: nil)
        late.move(to: .email)
        #expect(late.language == .english)
    }

    // MARK: 비밀번호 칸

    @Test("비밀번호 칸에서 누른 한영은 저장하지 않고, 기억도 바뀌지 않는다")
    func secureToggleIsNotRemembered() {
        var keyboard = appeared(stored: .hangul, in: .general)
        keyboard.toggle(isSecure: true)
        #expect(keyboard.language == .english)
        #expect(keyboard.saveCount == 0)
        keyboard.move(to: .email)
        keyboard.move(to: .general)
        #expect(keyboard.language == .hangul, "기억은 한글 그대로다")
    }

    @Test("비밀번호 여부만 바뀌면(비밀번호 보기) 언어는 그대로다")
    func secureChangeAloneKeepsLanguage() {
        var keyboard = appeared(stored: .hangul, in: .general)
        keyboard.toggle(isSecure: true)
        keyboard.move(to: .general)   // 종류는 같고 비밀번호 여부만 바뀐 재적용
        #expect(keyboard.language == .english)
    }
}
