import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

// 칩 확인(v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md` 4-8절)의 호스트 흉내와 시나리오.
// 시험 문자열만 다룬다(사용자 입력이 아니다).

/// 가짜 호스트 — **실제 문서**와 **프록시가 보여 주는 값**을 따로 든다. 프록시 값은 알림이 올 때만 실제 문서로 바뀌고,
/// 그 사이 우리가 지우고 넣은 것은 스스로 계산해 보여 준다(사파리·iOS 27.1에서 본 모양). 시간은 가짜 시계다.
/// `CursorDocument`는 고정 기대값이 걸려 있어 고치지 않고 이 새 타입을 쓴다.
@MainActor
final class ProbeHost: CursorCheckHost, TextOutput {

    enum Notifications {
        /// 옮겨도 알림이 없다
        case none
        /// 한 번 — 메모·주소창
        case single(Duration)
        /// 두 번 — 첫 알림은 옮기기 전 값, 둘째가 진짜(웹 칸)
        case webDouble(first: Duration, second: Duration)
    }

    // 시각
    private(set) var now: Duration = .zero
    private var tasks: [(at: Duration, order: Int, action: @MainActor () -> Void)] = []
    private var order = 0
    var seconds: TimeInterval {
        Double(now.components.seconds) + Double(now.components.attoseconds) / 1e18
    }

    // 실제 문서
    private(set) var characters: [Character]
    private(set) var cursor: Int
    private(set) var selection: Range<Int>?
    var text: String { String(characters) }

    // 프록시
    private(set) var proxy: CursorContext
    var contextLimit = 300
    var givesEmptyContext = false
    var documentIdentifier: UUID? = UUID()
    var notifications: Notifications = .single(.milliseconds(30))
    var onNotification: (() -> Void)?
    private(set) var moves: [Int] = []
    private(set) var deliveredNotifications = 0

    init(text: String = "", cursor: Int? = nil) {
        characters = Array(text)
        self.cursor = cursor ?? text.count
        proxy = CursorContext(before: "", after: "", hasSelection: false)
        proxy = realContext()
    }

    // MARK: 시계

    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) {
        tasks.append((now + delay, order, action))
        order += 1
    }

    func advance(by delay: Duration) {
        let end = now + delay
        while let next = tasks.enumerated().filter({ $0.element.at <= end })
            .min(by: { ($0.element.at, $0.element.order) < ($1.element.at, $1.element.order) }) {
            tasks.remove(at: next.offset)
            now = next.element.at
            next.element.action()
        }
        now = end
    }

    // MARK: 호스트

    var currentDocumentIdentifier: UUID? { documentIdentifier }

    func readCursorContext() -> CursorContext? {
        if givesEmptyContext { return CursorContext(before: "", after: "", hasSelection: false) }
        return CursorContext(before: String(proxy.before.suffix(contextLimit)), after: String(proxy.after.prefix(contextLimit)),
                             hasSelection: proxy.hasSelection)
    }

    /// WebKit처럼 선택이 있으면 선택의 끝에서 센다
    func moveCursor(by offset: Int) {
        moves.append(offset)
        let start = selection?.upperBound ?? cursor
        selection = nil
        cursor = min(max(0, start + offset), characters.count)
        let old = proxy
        switch notifications {
        case .none: break
        case .single(let delay): schedule(after: delay) { self.deliver() }
        case .webDouble(let first, let second):
            schedule(after: first) { self.deliver(old) }
            schedule(after: second) { self.deliver() }
        }
    }

    private func deliver(_ value: CursorContext? = nil) {
        proxy = value ?? realContext()
        deliveredNotifications += 1
        onNotification?()
    }

    func realContext() -> CursorContext {
        let start = selection?.lowerBound ?? cursor
        let end = selection?.upperBound ?? cursor
        return CursorContext(before: String(characters[..<start]), after: String(characters[end...]),
                             hasSelection: selection.map { !$0.isEmpty } ?? false)
    }

    // MARK: 문서 쓰기

    func insertText(_ inserted: String) {
        if let selection {
            characters.removeSubrange(selection)
            cursor = selection.lowerBound
            self.selection = nil
        }
        characters.insert(contentsOf: Array(inserted), at: cursor)
        cursor += inserted.count
        proxy = CursorContext(before: proxy.before + inserted, after: proxy.after, hasSelection: false)
    }

    func deleteBackward(_ count: Int) {
        for _ in 0..<count {
            if let selection, !selection.isEmpty {
                characters.removeSubrange(selection)
                cursor = selection.lowerBound
                self.selection = nil
            } else if cursor > 0 {
                characters.remove(at: cursor - 1)
                cursor -= 1
            }
            proxy = CursorContext(before: String(proxy.before.dropLast()), after: proxy.after, hasSelection: false)
        }
    }

    func replaceBackward(_ deleted: String, with inserted: String) {
        let plan = ReplacementTrim.plan(deleting: deleted, inserting: inserted)
        if plan.deleteCount > 0 { deleteBackward(plan.deleteCount) }
        if !plan.insertion.isEmpty { insertText(plan.insertion) }
    }

    var hasSelectedText: Bool { readCursorContext()?.hasSelection ?? false }
    var documentContextBeforeInput: String? { readCursorContext()?.before }

    // MARK: 키보드가 모르는 일

    /// 다른 칸을 눌렀는데 알림이 없다(iOS 27.1 웹 칸) — 프록시는 앞 칸 값 그대로다
    func switchFieldSilently(text: String, cursor: Int? = nil) {
        characters = Array(text)
        self.cursor = cursor ?? text.count
        selection = nil
    }

    /// 글을 선택했는데 알리지 않는다(iOS 17 웹 칸 두 번 누르기)
    func selectSilently(_ range: Range<Int>) {
        selection = range
        cursor = range.upperBound
    }
}

/// 키보드 배선 흉내 — VC가 하는 일(칩 탭 → 확인 → 결론, 알림 넘기기, 키 줄 세우기)을 그대로 잇는다
@MainActor
final class CheckRig {
    let host: ProbeHost
    let controller: InputController
    let coordinator: CursorCheckCoordinator?
    var replayTime: TimeInterval?
    private(set) var outcomes: [CursorCheckOutcome] = []
    private(set) var settingsApplied = 0

    init(host: ProbeHost = ProbeHost(), source: JamoSource = DubeolsikSource(), checks: Bool = true,
         startsInHangul: Bool = true) {
        self.host = host
        let box = ClockBox()
        controller = InputController(output: host, hangulSource: source, startsInHangul: startsInHangul,
                                     clock: { box.time() })
        coordinator = checks ? CursorCheckCoordinator(host: host) : nil
        box.time = { [unowned self] in self.replayTime ?? self.host.seconds }
        controller.syncWithDocument(documentTail: host.documentContextBeforeInput)
        coordinator?.replayKey = { [unowned self] event, time in
            self.replayTime = time
            self.controller.handle(event)
            self.replayTime = nil
        }
        coordinator?.onDeferredSettings = { [unowned self] in self.settingsApplied += 1 }
        host.onNotification = { [unowned self] in
            let notice = self.coordinator?.textChanged() ?? .notChecking
            guard notice != .consumed else { return }
            self.controller.syncWithDocument(documentTail: self.host.documentContextBeforeInput)
            self.coordinator?.fieldSettled(isWaitingForField: false)
        }
    }

    final class ClockBox {
        var time: () -> TimeInterval = { 0 }
    }

    func type(_ keys: String) {
        for key in keys { press(.character(String(key))) }
    }

    func press(_ event: KeyEvent) {
        if coordinator?.enqueue(event, at: host.seconds) == true { return }
        controller.handle(event)
    }

    @discardableResult
    func tap(_ request: ReplacementRequest) -> CursorCheckStart {
        guard let coordinator else {
            perform(request)
            return .skipped
        }
        let start = coordinator.begin(deletion: controller.plannedDeletion(for: request), skipsCheck: false) { [unowned self] outcome in
            self.outcomes.append(outcome)
            switch outcome {
            case .replace: self.perform(request)
            case .refuse: self.controller.syncWithDocument(documentTail: self.host.documentContextBeforeInput)
            case .drop: break
            }
        }
        if start == .skipped { perform(request) }
        return start
    }

    func perform(_ request: ReplacementRequest) {
        switch request {
        case .snippet(let suggestion): _ = controller.insertSnippet(suggestion)
        case .word(let word, let run): _ = controller.completeWord(word, expectingRun: run)
        case .latinWord(let word, let run): _ = controller.completeLatinWord(word, expectingRun: run)
        case .emoji(let source, let text): _ = controller.replaceCurrentWord(source, with: text)
        }
    }

    func hide() {
        controller.commitComposition()
        coordinator?.keyboardWillHide()
    }

    func settle() { host.advance(by: .seconds(2)) }
}

private let greeting = SnippetSuggestion(trigger: "새해인사", title: "새해인사", body: "새해 복 많이 받으세요")
private func ms(_ value: Int) -> Duration { .milliseconds(value) }

@MainActor
@Suite("칩 확인 — 커서 한 칸 갔다 오기")
struct CursorCheckTests {

    // MARK: - 멀쩡한 앱

    @Test("알림 한 번(메모) — 왼쪽과 오른쪽 답을 받자마자 넣는다")
    func memoPassesImmediately() {
        let rig = CheckRig()
        rig.type("togodlstk")   // 새해인사
        #expect(rig.tap(.snippet(greeting)) == .started)
        #expect(rig.host.text == "새해인사", "확인 중에는 쓰지 않는다")
        rig.host.advance(by: ms(30))
        #expect(rig.host.moves == [-1, 1])
        rig.host.advance(by: ms(30))
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "새해 복 많이 받으세요")
        #expect(rig.host.cursor == rig.host.characters.count)
    }

    @Test("웹 칸 — 옛 값이 먼저 와도 속지 않는다")
    func webOldValueFirst() {
        let host = ProbeHost(text: "앞글씨 ")
        host.notifications = .webDouble(first: ms(8), second: ms(40))
        let rig = CheckRig(host: host)
        rig.type("togodlstk")
        #expect(rig.tap(.snippet(greeting)) == .started)
        rig.host.advance(by: ms(39))
        #expect(rig.host.moves == [-1], "옛 값에 오른쪽을 보내지 않는다")
        rig.settle()
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "앞글씨 새해 복 많이 받으세요")
    }

    @Test("앞 글을 짧게 주는 앱 — 지울 글이 다 안 보이면 확인하지 않고 지금처럼 넣는다")
    func shortContextSkips() {
        let rig = CheckRig()
        rig.type("togodlstk")
        rig.host.contextLimit = 2
        #expect(rig.tap(.snippet(greeting)) == .skipped)
        #expect(rig.host.text == "새해 복 많이 받으세요")
    }

    @Test("앞 글을 짧게 주어도 지울 글이 보이면 확인하고 넣는다")
    func shortContextWithTriggerVisible() {
        let rig = CheckRig(host: ProbeHost(text: "아주 긴 앞 문장 "))
        rig.type("togodlstk")
        rig.host.contextLimit = 5
        #expect(rig.tap(.snippet(greeting)) == .started)
        rig.settle()
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "아주 긴 앞 문장 새해 복 많이 받으세요")
    }

    @Test("앞 글을 늘 비워 주는 앱 — 확인하지 않는다")
    func emptyContextSkips() {
        let rig = CheckRig()
        rig.type("togodlstk")
        rig.host.givesEmptyContext = true
        #expect(rig.tap(.snippet(greeting)) == .skipped)
        #expect(rig.host.text == "새해 복 많이 받으세요")
    }

    @Test("추천단어는 겹친 앞부분을 빼면 지울 글이 없어 확인하지 않는다")
    func wordWithoutDeletionSkips() {
        let rig = CheckRig()
        rig.type("wkehdck")   // 자동차
        #expect(rig.tap(.word("자동차를", typedRun: "자동차")) == .skipped)
        #expect(rig.host.moves.isEmpty)
        #expect(rig.host.text == "자동차를")
    }

    @Test("추천단어도 지울 글자가 남으면 확인한다(조합 중 끝 자음)")
    func wordWithComposingDeletionChecks() {
        let rig = CheckRig()
        rig.type("wkehdc")   // 자동ㅊ
        #expect(rig.tap(.word("자동차를", typedRun: "자동ㅊ")) == .started)
        rig.settle()
        #expect(rig.host.text == "자동차를")
    }

    // MARK: - 사파리가 알려 주지 않을 때

    @Test("27.1 — 칸을 옮긴 뒤 채움글 칩은 새 칸의 글을 지우지 않는다", arguments: [
        ("abcdef", 6), ("", 0), ("abc", 0), ("ab\ncd", 3),
    ])
    func silentFieldSwitchSnippet(_ field: (text: String, cursor: Int)) {
        let rig = CheckRig()
        rig.type("togodlstk")
        rig.host.switchFieldSilently(text: field.text, cursor: field.cursor)
        let start = rig.tap(.snippet(greeting))
        rig.settle()
        #expect(start == .started)
        #expect(rig.outcomes == [.refuse(.mismatch)])
        #expect(rig.host.text == field.text)
        #expect(rig.host.cursor == field.cursor, "커서가 제자리다")
    }

    @Test("27.1 — 알려진 구멍: 새 칸의 첫 글자 바로 뒤에 커서가 있으면 지우지는 않지만 커서가 한 칸 왼쪽에 남는다")
    func silentFieldSwitchAfterFirstCharacter() {
        let rig = CheckRig()
        rig.type("togodlstk")
        rig.host.switchFieldSilently(text: "abc", cursor: 1)
        rig.tap(.snippet(greeting))
        rig.settle()
        #expect(rig.outcomes == [.refuse(.mismatch)])
        #expect(rig.host.text == "abc")
        #expect(rig.host.cursor == 0)
        #expect(rig.host.moves == [-1])
    }

    @Test("27.1 — 다른 뒤 친 글자는 새 칸에 새 글자로 들어간다")
    func silentFieldSwitchThenType() {
        let rig = CheckRig()
        rig.type("togodlstk")
        rig.host.switchFieldSilently(text: "abcdef")
        rig.tap(.snippet(greeting))
        rig.host.advance(by: ms(10))
        rig.type("s")   // 확인 중에 'ㄴ'
        rig.settle()
        #expect(rig.host.text == "abcdefㄴ")
    }

    @Test("27.1 — 추천단어는 확인 없이 덧붙은 글자만 넣어 앞 글을 깎지 않는다")
    func silentFieldSwitchWord() {
        let rig = CheckRig()
        rig.type("wkehdck")
        rig.host.switchFieldSilently(text: "abc")
        rig.tap(.word("자동차를", typedRun: "자동차"))
        #expect(rig.host.text == "abc를")
    }

    @Test("27.1 — 이모지 칩도 새 칸을 지우지 않는다")
    func silentFieldSwitchEmoji() {
        let rig = CheckRig()
        rig.type("wkehdck")
        rig.host.switchFieldSilently(text: "abcdef")
        #expect(rig.tap(.emoji(sourceWord: "자동차", text: "🚗 자동차")) == .started)
        rig.settle()
        #expect(rig.host.text == "abcdef")
    }

    @Test("iOS 17 — 선택을 알리지 않아도 앞 글이 그대로 남는다(확인이 선택을 풀고 낱말 끝에 선다)")
    func hiddenSelection() {
        let rig = CheckRig(host: ProbeHost(text: "앞글씨 "))
        rig.type("wkehdck")
        rig.host.selectSilently(4..<7)
        #expect(rig.tap(.emoji(sourceWord: "자동차", text: "🚗 자동차")) == .started)
        rig.settle()
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "앞글씨 🚗 자동차")
    }

    @Test("대조 — 확인이 없으면 선택을 알리지 않는 칸에서 앞 글이 깎인다(1.5.0의 모습)")
    func hiddenSelectionWithoutCheck() {
        let rig = CheckRig(host: ProbeHost(text: "앞글씨 "), checks: false)
        rig.type("wkehdck")
        rig.host.selectSilently(4..<7)
        rig.tap(.emoji(sourceWord: "자동차", text: "🚗 자동차"))
        #expect(rig.host.text == "앞글🚗 자동차")
    }

    // MARK: - 답이 없거나 늦을 때

    @Test("알림이 아예 없는 앱 — 지금과 같은 글이 나오고 다음부터 확인하지 않는다")
    func noNotifications() {
        let host = ProbeHost()
        host.notifications = .none
        let rig = CheckRig(host: host)
        rig.type("togodlstk")
        #expect(rig.tap(.snippet(greeting)) == .started)
        rig.host.advance(by: ms(299))
        #expect(rig.host.text == "새해인사")
        rig.host.advance(by: ms(1))
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "새해 복 많이 받으세요")
        #expect(rig.host.moves == [-1, 1])
        #expect(rig.coordinator?.checksDisabledSinceAppearance == true)
        rig.type(" togodlstk")
        #expect(rig.tap(.snippet(greeting)) == .skipped)
        #expect(rig.host.text == "새해 복 많이 받으세요 새해 복 많이 받으세요")
        // 다시 뜨면 새로 센다
        rig.coordinator?.resetForAppearance()
        rig.type(" togodlstk")
        #expect(rig.tap(.snippet(greeting)) == .started)
    }

    @Test("알림이 늦어도(50·200ms) 시간 안이면 넣는다", arguments: [50, 200])
    func lateButInTime(_ delay: Int) {
        let host = ProbeHost(text: "앞 ")
        host.notifications = .single(ms(delay))
        let rig = CheckRig(host: host)
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.host.advance(by: ms(2 * delay - 1))
        #expect(rig.outcomes.isEmpty)
        rig.host.advance(by: ms(1))
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "앞 새해 복 많이 받으세요")
    }

    @Test("400ms 늦은 앱 — 답한 적이 없으면 지금처럼 넣는다(보낸 옮기기는 차례대로 처리된다)")
    func lateNeverAnswered() {
        let host = ProbeHost(text: "앞 ")
        host.notifications = .single(ms(400))
        let rig = CheckRig(host: host)
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.settle()
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "앞 새해 복 많이 받으세요")
        #expect(rig.host.cursor == rig.host.characters.count)
    }

    @Test("400ms 늦은 앱 — 답한 적이 있으면(쪽이 바쁨) 넣지 않고 글과 커서를 그대로 둔다")
    func lateAfterAnswered() {
        let host = ProbeHost(text: "앞 ")
        let rig = CheckRig(host: host)
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.settle()
        #expect(rig.outcomes == [.replace])
        host.notifications = .single(ms(400))
        rig.type(" togodlstk")
        let before = rig.host.text
        rig.tap(.snippet(greeting))
        rig.settle()
        #expect(rig.outcomes == [.replace, .refuse(.busy)])
        #expect(rig.host.text == before)
        #expect(rig.host.cursor == rig.host.characters.count, "왼쪽만 보냈어도 오른쪽을 꼭 보낸다")
        // 다시 누르면 된다
        host.notifications = .single(ms(30))
        #expect(rig.tap(.snippet(greeting)) == .started)
        rig.settle()
        #expect(rig.host.text.hasSuffix(" 새해 복 많이 받으세요 새해 복 많이 받으세요"))
    }

    // MARK: - 확인 중에 온 일

    @Test("확인 중 칩을 또 누르면 받지 않는다 — 한 번만 넣는다")
    func secondTapIgnored() {
        let rig = CheckRig()
        rig.type("togodlstk")
        #expect(rig.tap(.snippet(greeting)) == .started)
        #expect(rig.tap(.snippet(greeting)) == .busy)
        rig.settle()
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.text == "새해 복 많이 받으세요")
    }

    @Test("확인 중 키보드가 내려가면 오른쪽을 보내 커서를 돌리고 칩은 버리고, 줄 선 키는 새 글자로 넣는다")
    func keyboardHidesDuringCheck() {
        let rig = CheckRig(host: ProbeHost(text: "앞 "))
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.host.advance(by: ms(5))
        rig.type("s")
        rig.hide()
        #expect(rig.outcomes == [.drop])
        #expect(rig.host.moves == [-1, 1])
        #expect(rig.host.text == "앞 새해인사ㄴ")
        rig.settle()
        #expect(rig.host.text == "앞 새해인사ㄴ")
    }

    @Test("확인 중 칸이 정말 바뀌면(문서 번호) 버리고 오른쪽을 보내지 않는다 — 줄 선 키는 새 칸 정보 뒤에 넣는다")
    func fieldChangesDuringCheck() {
        let rig = CheckRig(host: ProbeHost(text: "앞 "))
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.type("s")
        rig.host.switchFieldSilently(text: "xyz")
        rig.host.documentIdentifier = UUID()
        rig.settle()
        #expect(rig.outcomes == [.drop])
        #expect(rig.host.moves == [-1])
        #expect(rig.host.text == "xyzㄴ")
    }

    @Test("확인 중 설정 반영은 결론과 줄 선 키 뒤로 미룬다")
    func settingsDeferred() {
        let rig = CheckRig()
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        #expect(rig.coordinator?.deferSettingsIfChecking() == true)
        #expect(rig.settingsApplied == 0)
        rig.settle()
        #expect(rig.settingsApplied == 1)
        #expect(rig.coordinator?.deferSettingsIfChecking() == false)
    }

    @Test("확인 중 커서 도구 — 왼쪽 답을 받은 뒤면 바쁜 것으로 보고 넣지 않는다")
    func cursorToolAfterLeftAnswer() {
        let rig = CheckRig(host: ProbeHost(text: "앞 "))
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.host.advance(by: ms(35))
        rig.coordinator?.finishEarly()
        #expect(rig.outcomes == [.refuse(.busy)])
        #expect(rig.host.text == "앞 새해인사")
        rig.settle()
        #expect(rig.host.cursor == rig.host.characters.count)
    }

    @Test("확인 중 커서 도구 — 아무 답도 받기 전이면 오른쪽을 보내고 지금처럼 넣는다")
    func cursorToolBeforeAnswer() {
        let rig = CheckRig(host: ProbeHost(text: "앞 "))
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        rig.host.advance(by: ms(5))
        rig.coordinator?.finishEarly()
        #expect(rig.outcomes == [.replace])
        #expect(rig.host.moves == [-1, 1])
        #expect(rig.host.text == "앞 새해 복 많이 받으세요")
    }

    @Test("줄 선 키가 상한(16)을 넘으면 확인을 끝내고 키는 하나도 버리지 않는다")
    func queueOverflow() {
        let host = ProbeHost()
        host.notifications = .single(ms(250))
        let rig = CheckRig(host: host)
        rig.type("togodlstk")
        rig.tap(.snippet(greeting))
        for _ in 0..<17 { rig.press(.character("a")); rig.host.advance(by: ms(2)) }
        #expect(rig.outcomes == [.replace])
        rig.settle()
        #expect(rig.host.text == "새해 복 많이 받으세요" + String(repeating: "ㅁ", count: 17))
    }

    // MARK: - 네 자판 × 줄 선 키 1~16개

    static let layouts: [(name: String, keys: [String], make: () -> JamoSource)] = [
        ("두벌식", "qwertyuiopasdfghjklzxcvbnm".map(String.init), { DubeolsikSource() }),
        ("천지인", ["ㅣ", "ㆍ", "ㅡ", "ㄱ", "ㄴ", "ㄷ", "ㅂ", "ㅅ", "ㅈ", "ㅇ"], { CheonjiinSource() }),
        ("단모음", "ㅂㅈㄷㄱㅅㅁㄴㅇㄹㅎㅋㅌㅊㅍㅗㅐㅔㅓㅏㅣㅜㅡ".map(String.init), { DanmoeumSource() }),
        ("나랏글", NaratgeulSource.letterKeys + [NaratgeulSource.keyStroke, NaratgeulSource.keyDouble], { NaratgeulSource() }),
    ]

    @Test("네 자판 — 확인 중에 친 키 1~16개가 빠지거나 겹치지 않고 누른 시각대로 처리된다", arguments: 0..<4)
    func queuedKeysMatchReference(_ layoutIndex: Int) {
        let layout = Self.layouts[layoutIndex]
        for count in 1...CursorCheckTuning.queuedKeyLimit {
            var random = SplitMix64(seed: UInt64(layoutIndex * 100 + count))
            let typed = (0..<6).map { _ in random.pick(layout.keys) }
            let queued = (0..<count).map { _ in random.pick(layout.keys + ["⌫", "␣"]) }
            let gaps = (0..<count).map { _ in random.pick([1, 3, 4]) }
            let checked = Self.runQueued(layout.make(), typed: typed, queued: queued, gaps: gaps, checks: true)
            let reference = Self.runQueued(layout.make(), typed: typed, queued: queued, gaps: gaps, checks: false)
            #expect(checked.text == reference.text, "\(layout.name) 키 \(count)개")
            #expect(checked.tail == reference.tail, "\(layout.name) 키 \(count)개 꼬리")
            #expect(checked.started, "\(layout.name) 키 \(count)개 — 확인이 시작돼야 시험이 뜻이 있다")
        }
    }

    /// 칩을 누른 뒤 키를 친다. 확인이 있으면 줄에 섰다가 결론 뒤에, 없으면 그 시각에 바로 처리된다 — 둘이 같아야 한다
    private static func runQueued(_ source: JamoSource, typed: [String], queued: [String], gaps: [Int], checks: Bool)
        -> (text: String, tail: String, started: Bool) {
        let host = ProbeHost(text: "앞 ")
        host.notifications = .single(ms(35))
        let rig = CheckRig(host: host, source: source, checks: checks)
        for key in typed {
            rig.press(.character(key))
            rig.host.advance(by: ms(100))
        }
        let trigger = String(rig.controller.textTail.suffix(2))
        let start = rig.tap(.snippet(SnippetSuggestion(trigger: trigger, title: "t", body: "본문")))
        for (key, gap) in zip(queued, gaps) {
            rig.host.advance(by: ms(gap))
            switch key {
            case "⌫": rig.press(.backspace)
            case "␣": rig.press(.space)
            default: rig.press(.character(key))
            }
        }
        rig.settle()
        return (rig.host.text, rig.controller.textTail, start == .started)
    }
}

/// 판정기 단독 — 알림 모양별 명령
@MainActor
@Suite("칩 확인 — 판정기")
struct CursorCheckSessionTests {

    private func context(_ before: String, _ after: String = "", selected: Bool = false) -> CursorContext {
        CursorContext(before: before, after: after, hasSelection: selected)
    }

    @Test("한 칸씩 기대대로 오면 왼쪽 → 오른쪽 → 맞다")
    func straight() {
        var session = CursorCheckSession(deletion: "사", initial: context("새해인사"))
        #expect(session.start() == [.moveCursor(-1), .armAnswerTimer(token: 1)])
        #expect(session.notified(context("새해인", "사")) == [.moveCursor(1), .armAnswerTimer(token: 2)])
        #expect(session.notified(context("새해인사")) == [.finish(.confirmed)])
        #expect(session.notified(context("새해인사")) == [], "결론은 한 번만")
    }

    @Test("기대와 다른 첫 값은 20ms 조용하면 굳힌다 — 둘째 알림이 오면 그 값을 쓴다")
    func differenceWaitsForQuietOrSecond() {
        var session = CursorCheckSession(deletion: "가", initial: context("가"))
        _ = session.start()
        #expect(session.notified(context("abcde", "f")) == [.armQuietTimer(token: 1)])
        #expect(session.quietElapsed(token: 0) == [])
        #expect(session.quietElapsed(token: 1) == [.moveCursor(1), .armAnswerTimer(token: 2)])
        #expect(session.notified(context("abc", "x")) == [.armQuietTimer(token: 3)])
        #expect(session.notified(context("abcdef")) == [.finish(.mismatch)])
    }

    @Test("같은 값이 거듭 오거나 옮기기 전 값이면 답으로 보지 않는다")
    func duplicatesAndStale() {
        var session = CursorCheckSession(deletion: "사", initial: context("새해인사"))
        _ = session.start()
        #expect(session.notified(context("새해인사")) == [])
        #expect(!session.receivedAnswer)
        #expect(session.notified(nil) == [])
        _ = session.notified(context("새해인", "사"))
        #expect(session.notified(context("새해인", "사")) == [])
        #expect(session.receivedAnswer)
    }

    @Test("시간 제한은 지난 번호를 무시하고, 왼쪽만 보냈으면 오른쪽을 보낸다")
    func timeoutSendsRight() {
        var session = CursorCheckSession(deletion: "사", initial: context("새해인사"))
        _ = session.start()
        #expect(session.answerTimedOut(token: 9) == [])
        #expect(session.answerTimedOut(token: 1) == [.moveCursor(1), .finish(.unanswered)])
        #expect(session.isFinished)
    }

    @Test("일찍 끝내기 — 굳히려고 기다리던 다른 값이 있으면 답한 앱이다, 없으면 답 없음")
    func interruptKeepsPendingAnswer() {
        var pending = CursorCheckSession(deletion: "사", initial: context("새해인사"))
        _ = pending.start()
        _ = pending.notified(context("abcde", "f"))
        #expect(pending.interrupt() == [.moveCursor(1), .finish(.unanswered)])
        #expect(pending.receivedAnswer, "받은 다른 값을 '답한 적 없는 앱'으로 버리지 않는다")
        var silent = CursorCheckSession(deletion: "사", initial: context("새해인사"))
        _ = silent.start()
        #expect(silent.interrupt() == [.moveCursor(1), .finish(.unanswered)])
        #expect(!silent.receivedAnswer)
    }

    @Test("글 맨 앞이면 오른쪽을 보내지 않는다 — 뒤 글이 한 글자면 끝이었다고 보고 보낸다")
    func documentStart() {
        var atStart = CursorCheckSession(deletion: "가", initial: context("가"))
        _ = atStart.start()
        _ = atStart.notified(context("", "abc"))
        #expect(atStart.quietElapsed(token: 1) == [.finish(.mismatch)])
        var singleCharacter = CursorCheckSession(deletion: "가", initial: context("나가"))
        _ = singleCharacter.start()
        _ = singleCharacter.notified(context("", "x"))
        #expect(singleCharacter.quietElapsed(token: 1) == [.moveCursor(1), .armAnswerTimer(token: 2)])
    }

    @Test("선택한 글이 남았거나 앞 글이 분명히 다르면 지울 글이 있어도 멈춘다")
    func judgeRules() {
        var selected = CursorCheckSession(deletion: "차", initial: context("자동차"))
        _ = selected.start()
        _ = selected.notified(context("자동", "차"))
        #expect(selected.notified(context("자동차", selected: true)) == [.finish(.mismatch)])
        var different = CursorCheckSession(deletion: "차", initial: context("abc 자동차"))
        _ = different.start()
        _ = different.notified(context("xyz 자동", "차"))
        _ = different.quietElapsed(token: 1)
        #expect(different.notified(context("xyz 자동차")) == [.finish(.mismatch)])
    }

    @Test("문맥 길이가 들쭉날쭉해도 지울 글이 거기 있으면 맞다")
    func truncatedContexts() {
        var session = CursorCheckSession(deletion: "인사", initial: context("긴 앞 문장 새해인사"))
        _ = session.start()
        #expect(session.notified(context("문장 새해인", "사 뒤")) == [.moveCursor(1), .armAnswerTimer(token: 2)])
        #expect(session.notified(context("새해인사", " 뒤")) == [.finish(.confirmed)])
    }

    @Test("이모지는 앞 글과 뒤 글을 이어 붙여 맞춘다 — 반쪽으로 와도 된다")
    func emojiStep() {
        var session = CursorCheckSession(deletion: "👨‍👩‍👧", initial: context("가족👨‍👩‍👧"))
        _ = session.start()
        // 한 스칼라만 건넌 앱
        #expect(session.notified(context("가족👨‍👩‍", "👧")) == [.moveCursor(1), .armAnswerTimer(token: 2)])
        #expect(session.notified(context("가족👨‍👩‍👧")) == [.finish(.confirmed)])
    }

    @Test("왼쪽 답만 기다리는 길(기기 검증 뒤에만 켠다) — 오른쪽은 보내기만 하고 바로 정한다")
    func leftOnly() {
        var session = CursorCheckSession(deletion: "사", initial: context("새해인사"), waitsForRightAnswer: false)
        _ = session.start()
        #expect(session.notified(context("새해인", "사")) == [.moveCursor(1), .finish(.confirmed)])
        var mismatch = CursorCheckSession(deletion: "가", initial: context("가"), waitsForRightAnswer: false)
        _ = mismatch.start()
        _ = mismatch.notified(context("abcde", "f"))
        #expect(mismatch.quietElapsed(token: 1) == [.moveCursor(1), .armAnswerTimer(token: 2)], "기대와 다르면 오른쪽 답을 기다린다")
    }
}
