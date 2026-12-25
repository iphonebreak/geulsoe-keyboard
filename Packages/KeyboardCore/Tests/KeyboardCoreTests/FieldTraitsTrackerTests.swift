import Testing
import TadakDomain
@testable import KeyboardCore

/// 칸을 옮기는 사이 끼는 값(v1.6.0, PDR `auto-capitalization.md` 마지막 개정).
///
/// SE2 실기(iOS 17.0.3 사파리)에서 칸을 58번 옮겨 잰 차례다. 새 칸에 이어지기 전 약 10ms 동안 **종류는 앞 칸 그대로, 리턴 키와 대문자 규칙은
/// 기본값, 커서 앞 글은 nil, 문서 번호도 nil**인 값이 한 번 끼고, 이어서 새 칸의 값이 한꺼번에 온다.
/// 그 값을 그대로 걸어 이메일 칸으로 들어갈 때 대문자 자판이 한 장 스쳤다(30번 중 12번, `docs/v1.6.0/release/verify-se2-snippet-search.md`).
@MainActor
@Suite("칸 정보를 모르는 동안")
struct FieldTraitsTrackerTests {

    private enum ReturnKey { case plain, go }

    private struct Traits: Equatable {
        var kind: StartLanguageField
        var returnKey: ReturnKey
        var capitalization: AutoCapitalization
        var isSecure = false
    }

    /// 앱이 한 번 알려 주는 것
    private struct Field: Equatable {
        var traits: Traits
        var text: String?
        var hasDocument = true

        /// 폼 안의 일반 칸 — 리턴 키가 '이동'이다
        static let formText = Field(traits: Traits(kind: .general, returnKey: .go, capitalization: .sentences), text: "abc")
        /// 폼 밖의 일반 칸 — 특성을 하나도 안 정했다
        static let plain = Field(traits: Traits(kind: .general, returnKey: .plain, capitalization: .sentences), text: "abc")
        static let email = Field(traits: Traits(kind: .email, returnKey: .go, capitalization: AutoCapitalization.none), text: nil)
        static let url = Field(traits: Traits(kind: .url, returnKey: .go, capitalization: .sentences), text: nil)
        static let number = Field(traits: Traits(kind: .numeric, returnKey: .plain, capitalization: AutoCapitalization.none), text: "12")
        static let password = Field(traits: Traits(kind: .general, returnKey: .go, capitalization: AutoCapitalization.none, isSecure: true), text: nil)

        var emptied: Field { Field(traits: traits, text: nil, hasDocument: hasDocument) }
        /// 이 칸에서 나갈 때 끼는 값
        var between: Field {
            Field(traits: Traits(kind: traits.kind, returnKey: .plain, capitalization: .sentences), text: nil, hasDocument: false)
        }
        /// 번호를 안 주는 앱의 같은 칸
        var withoutDocument: Field { Field(traits: traits, text: text, hasDocument: false) }
    }

    /// 눈에 보이는 것
    private struct Look: Equatable {
        var kind: StartLanguageField
        var returnKey: ReturnKey
        var mode: InputMode
        var isShifted: Bool
    }

    /// 조립 지점(`KeyboardViewController`)이 하는 일 그대로 — 읽고, 문서와 맞추고, 칸에 맞추고, 멈춤을 푼다.
    /// 조립 지점이 이 차례를 지키는지는 `KeyboardControllerWiringTests`가 소스로 본다
    @MainActor
    private final class Keyboard {
        let output = RecordingOutput()
        let controller: InputController
        var tracker: FieldTraitsTracker<Traits>
        var languageRule: StartLanguageRule
        /// 마지막으로 건 칸 모양 — 조립 지점의 `appliedFieldSignature`
        private var applied: Traits?

        init(remembered: LetterLanguage = .english, on field: Field) {
            languageRule = StartLanguageRule(remembered: remembered)
            controller = InputController(output: output, startsInHangul: remembered == .hangul)
            tracker = FieldTraitsTracker(field.traits)
            follow(field, isAppearing: true)
        }

        func textDidChange(_ field: Field) { follow(field, isAppearing: false) }

        func waitLimitPassed(_ field: Field) {
            tracker.stopWaiting()
            follow(field, isAppearing: false)
        }

        private func follow(_ field: Field, isAppearing: Bool) {
            tracker.update(field.traits, hasDocument: field.hasDocument, isAppearing: isAppearing)
            if tracker.isWaiting { controller.holdsAutoCapitalization = true }
            controller.syncWithDocument(documentTail: field.text)
            let shown = tracker.shown
            if let language = languageRule.language(entering: shown.kind, isAppearing: isAppearing) {
                controller.setLetterLanguage(language)
            }
            // 칸 모양이 같으면 규칙을 다시 걸지 않는다 — 다시 걸면 자동 대문자도 다시 판정돼 제품에 없는 동작이 시험에만 생긴다
            if isAppearing || shown != applied {
                applied = shown
                controller.setNumberPad(shown.kind == .numeric ? .plain : nil)
                controller.autoCapitalization = shown.capitalization.inField(isEmailOrURL: shown.kind == .email || shown.kind == .url)
            }
            controller.holdsAutoCapitalization = tracker.isWaiting
        }

        var look: Look {
            Look(kind: tracker.shown.kind, returnKey: tracker.shown.returnKey, mode: controller.mode, isShifted: controller.shift != .off)
        }
    }

    /// 그 칸에서 새로 뜬 키보드의 모양
    private func freshLook(on field: Field, remembered: LetterLanguage = .english) -> Look { Keyboard(remembered: remembered, on: field).look }

    private static let fields: [Field] = [.formText, .formText.emptied, .plain, .plain.emptied, .email, .url, .number, .number.emptied]

    // MARK: 칸을 옮기는 차례

    @Test("★ 어느 칸에서 어느 칸으로 옮겨도 앞 칸 모양에서 새 칸 모양으로 한 번만 바뀐다 — 낀 값의 대문자와 기본 리턴이 안 스친다",
          arguments: [LetterLanguage.english, .hangul], [1, 2])
    func betweenFields(remembered: LetterLanguage, count: Int) {
        for start in Self.fields {
            for target in Self.fields {
                // 실측은 앞 칸의 종류가 남는다. 다른 판의 iOS가 종류까지 기본값으로 주더라도 같아야 한다
                var blankKind = start.between
                blankKind.traits.kind = .general
                for between in [start.between, blankKind] {
                    let keyboard = Keyboard(remembered: remembered, on: start)
                    var looks = [keyboard.look]
                    for step in Array(repeating: between, count: count) + [target] {
                        keyboard.textDidChange(step)
                        if keyboard.look != looks.last { looks.append(keyboard.look) }
                    }
                    // 숫자 칸은 언어를 정하지 않으므로, 들어오기 전 언어가 새로 뜬 키보드와 같은지도 여기서 함께 본다
                    let before = freshLook(on: start, remembered: remembered), after = freshLook(on: target, remembered: remembered)
                    #expect(looks == (before == after ? [before] : [before, after]), "\(start) → \(target)")
                    #expect(!keyboard.tracker.isWaiting)
                }
            }
        }
    }

    @Test("★ 특성을 안 정한 진짜 빈 일반 칸은 기다리지 않는다 — 문서 번호가 있다. 첫 글자가 바로 대문자다")
    func realBlankField() {
        for start in [Field.email, .url, .number, .formText] {
            let keyboard = Keyboard(on: start)
            keyboard.textDidChange(start.between)
            #expect(keyboard.tracker.isWaiting)
            keyboard.textDidChange(.plain.emptied)
            #expect(!keyboard.tracker.isWaiting)
            #expect(keyboard.look == freshLook(on: .plain.emptied))
            keyboard.controller.handle(.character("h"))
            #expect(keyboard.output.text == "H")
        }
    }

    /// 앞은 전부터 그랬다 — 빈 칸은 커서 앞 글이 nil로 와서 판정하지 않고, 칸 모양이 같아 규칙도 다시 걸지 않는다.
    /// 뒤는 기다림이 풀릴 때 판정해서 켜진다(특성을 안 정한 칸끼리는 전에는 앞 칸의 소문자가 남았다)
    @Test("★ 앱이 글을 보내 같은 칸이 비면 기다리지도, 대문자를 켜지도 않는다. 같은 모양의 다른 빈 칸으로 옮기면 켠다")
    func emptiedBySending() {
        for field in [Field.formText, .plain] {
            let sent = Keyboard(on: field)
            #expect(sent.controller.shift == .off)
            sent.textDidChange(field.emptied)
            #expect(!sent.tracker.isWaiting)
            #expect(sent.controller.shift == .off)

            let moved = Keyboard(on: field)
            moved.textDidChange(field.between)
            #expect(moved.controller.shift == .off)
            moved.textDidChange(field.emptied)
            #expect(moved.controller.shift == .once)
        }
    }

    @Test("★ 앞 칸에서 켜져 있던 자동 대문자는 모르는 동안 그대로이고, 새 칸이 오면 그 칸에 맞춘다")
    func shiftStaysWhileWaiting() {
        let keyboard = Keyboard(on: .formText.emptied)
        #expect(keyboard.controller.shift == .once)
        keyboard.textDidChange(.formText.between)
        #expect(keyboard.controller.shift == .once)
        keyboard.textDidChange(.email)
        #expect(keyboard.controller.shift == .off)
    }

    // MARK: 번호를 안 주는 앱

    @Test("★ 키보드가 새로 뜰 때는 번호가 비어 있어도 기다리지 않는다 — 앞에 이메일 칸이었어도 온 값을 보인다")
    func appearingNeverWaits() {
        var tracker = FieldTraitsTracker(Field.email.traits)
        tracker.update(Field.email.traits, hasDocument: true, isAppearing: true)
        tracker.update(Field.plain.traits, hasDocument: false, isAppearing: true)
        #expect(!tracker.isWaiting)
        #expect(tracker.shown == Field.plain.traits)
        // 그 뒤에도 번호를 받기 전에는 기다리지 않는다
        tracker.update(Field.url.traits, hasDocument: false, isAppearing: false)
        #expect(!tracker.isWaiting)
        #expect(tracker.shown == Field.url.traits)
    }

    @Test("★ 처음부터 번호를 안 주는 앱 — 칸을 옮겨도, 글자를 쳐도 기다리지 않는다")
    func neverIdentified() {
        let keyboard = Keyboard(on: .number.withoutDocument)
        keyboard.textDidChange(.plain.emptied.withoutDocument)
        #expect(keyboard.look == freshLook(on: .plain.emptied))
        for event in "hi".map({ KeyEvent.character(String($0)) }) + [.character("."), .space] {
            keyboard.controller.handle(event)
            var field = Field.plain.withoutDocument
            field.text = keyboard.output.text
            keyboard.textDidChange(field)
            #expect(!keyboard.tracker.isWaiting)
        }
        #expect(keyboard.output.text == "Hi. ")
        #expect(keyboard.controller.shift == .once)
    }

    @Test("★ 주던 번호를 끝내 안 주면 — 시간이 다 된 뒤 온 값으로 바뀌고, 번호가 다시 올 때까지 또 기다리지 않는다")
    func stopsWaiting() {
        let keyboard = Keyboard(on: .number)
        let silent = Field.plain.emptied.withoutDocument
        keyboard.textDidChange(silent)
        #expect(keyboard.look == freshLook(on: .number), "그동안 숫자 패드가 남는다")
        keyboard.waitLimitPassed(silent)
        #expect(keyboard.look == freshLook(on: .plain.emptied))
        keyboard.textDidChange(silent)
        #expect(!keyboard.tracker.isWaiting)
        keyboard.textDidChange(.email.withoutDocument)
        #expect(keyboard.look == freshLook(on: .email))
        // 번호가 다시 오면 다음 칸 사이는 또 기다린다
        keyboard.textDidChange(.formText)
        keyboard.textDidChange(.formText.between)
        #expect(keyboard.tracker.isWaiting)
    }

    @Test("시간이 다 된 순간 새 칸이 이미 와 있으면 그 칸이다")
    func arrivedAtLimit() {
        let keyboard = Keyboard(on: .formText)
        keyboard.textDidChange(.formText.between)
        keyboard.waitLimitPassed(.email)
        #expect(keyboard.look == freshLook(on: .email))
        keyboard.textDidChange(.email.between)
        #expect(keyboard.tracker.isWaiting)
    }

    @Test("★ 시간 제한 — 실측(길어야 19ms)의 다섯 배는 넘고, 앞 칸의 숫자 패드가 남아 보일 만큼 길지 않다")
    func limitValue() {
        #expect(FieldTraitsWait.limit >= .milliseconds(95))
        #expect(FieldTraitsWait.limit <= .milliseconds(150))
    }

    @Test("★ 비밀번호 칸 — 들어가면 바로이고, 나오는 사이에는 풀리지 않고, 새 칸이 오거나 시간이 다 되면 풀린다")
    func secure() {
        let keyboard = Keyboard(on: .formText)
        keyboard.textDidChange(.formText.between)
        keyboard.textDidChange(.password)
        #expect(keyboard.tracker.shown.isSecure)
        keyboard.textDidChange(.password.between)
        #expect(keyboard.tracker.shown.isSecure)
        let between = keyboard.tracker
        keyboard.textDidChange(.formText)
        #expect(!keyboard.tracker.shown.isSecure)
        keyboard.tracker = between
        keyboard.waitLimitPassed(.password.between)
        #expect(!keyboard.tracker.shown.isSecure)
    }
}
