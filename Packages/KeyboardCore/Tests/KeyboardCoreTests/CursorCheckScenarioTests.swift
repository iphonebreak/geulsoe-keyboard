import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

// 검증자 시나리오(2026-12-18 검증 `docs/v1.6.0/release/verify-stale-guard.md`에서 옮김).
// 고치기 전(확인 없음 + 통째로 바꾸기)과 뒤(확인 + 앞부분 남기기)를 같은 흉내 호스트에서 견준다.
// `CursorCheckTests`의 `ProbeHost`와 따로 둔다 — 검증자가 짠 모양 그대로 두어야 개발자 흉내와 다른 눈이 남는다.

@MainActor
fileprivate final class ScenarioHost: CursorCheckHost, TextOutput {
    enum Notify { case none, single(Duration), web(Duration, Duration), sync }
    var now: Duration = .zero
    var tasks: [(at: Duration, order: Int, action: @MainActor () -> Void)] = []
    var order = 0
    var seconds: TimeInterval { Double(now.components.seconds) + Double(now.components.attoseconds) / 1e18 }
    var characters: [Character]
    var cursor: Int
    var selection: Range<Int>?
    var text: String { String(characters) }
    var proxy: CursorContext
    var documentIdentifier: UUID? = UUID()
    var notify: Notify = .single(.milliseconds(30))
    var notifiesWhenNotMoved = true
    var trims = true
    var onNotification: (() -> Void)?
    var moves: [Int] = []
    var firstWriteAt: Duration?

    init(text: String = "", cursor: Int? = nil) {
        characters = Array(text); self.cursor = cursor ?? text.count
        proxy = CursorContext(before: "", after: "", hasSelection: false)
        proxy = real()
    }
    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) { tasks.append((now + delay, order, action)); order += 1 }
    func advance(by delay: Duration) {
        let end = now + delay
        while let next = tasks.enumerated().filter({ $0.element.at <= end }).min(by: { ($0.element.at, $0.element.order) < ($1.element.at, $1.element.order) }) {
            tasks.remove(at: next.offset); now = next.element.at; next.element.action()
        }
        now = end
    }
    var currentDocumentIdentifier: UUID? { documentIdentifier }
    func readCursorContext() -> CursorContext? { proxy }
    func moveCursor(by offset: Int) {
        moves.append(offset)
        let start = selection?.upperBound ?? cursor
        let hadSelection = selection != nil
        selection = nil
        let target = min(max(0, start + offset), characters.count)
        let moved = target != cursor || hadSelection
        cursor = target
        let old = proxy
        guard moved || notifiesWhenNotMoved else { return }
        switch notify {
        case .none: break
        case .single(let d): schedule(after: d) { self.deliver() }
        case .web(let a, let b): schedule(after: a) { self.deliver(old) }; schedule(after: b) { self.deliver() }
        case .sync: deliver()
        }
    }
    func deliver(_ value: CursorContext? = nil) { proxy = value ?? real(); onNotification?() }
    func real() -> CursorContext {
        let s = selection?.lowerBound ?? cursor, e = selection?.upperBound ?? cursor
        return CursorContext(before: String(characters[..<s]), after: String(characters[e...]), hasSelection: selection.map { !$0.isEmpty } ?? false)
    }
    func insertText(_ t: String) {
        if firstWriteAt == nil { firstWriteAt = now }
        if let sel = selection { characters.removeSubrange(sel); cursor = sel.lowerBound; selection = nil }
        characters.insert(contentsOf: Array(t), at: cursor); cursor += t.count
        proxy = CursorContext(before: proxy.before + t, after: proxy.after, hasSelection: false)
    }
    func deleteBackward(_ count: Int) {
        if count > 0, firstWriteAt == nil { firstWriteAt = now }
        for _ in 0..<count {
            if let sel = selection, !sel.isEmpty { characters.removeSubrange(sel); cursor = sel.lowerBound; selection = nil }
            else if cursor > 0 { characters.remove(at: cursor - 1); cursor -= 1 }
            proxy = CursorContext(before: String(proxy.before.dropLast()), after: proxy.after, hasSelection: false)
        }
    }
    func replaceBackward(_ deleted: String, with inserted: String) {
        guard trims else { deleteBackward(deleted.count); insertText(inserted); return }
        let plan = ReplacementTrim.plan(deleting: deleted, inserting: inserted)
        if plan.deleteCount > 0 { deleteBackward(plan.deleteCount) }
        if !plan.insertion.isEmpty { insertText(plan.insertion) }
    }
    var hasSelectedText: Bool { proxy.hasSelection }
    var documentContextBeforeInput: String? { proxy.before }
    func switchSilently(_ t: String, cursor c: Int? = nil) { characters = Array(t); cursor = c ?? t.count; selection = nil }
    func selectSilently(_ r: Range<Int>) { selection = r; cursor = r.upperBound }
}

@MainActor
fileprivate final class ScenarioRig {
    let host: ScenarioHost; let controller: InputController; let coordinator: CursorCheckCoordinator?
    var replayTime: TimeInterval?
    var outcomes: [CursorCheckOutcome] = []
    var tapAt: Duration = .zero
    final class Box { var t: () -> TimeInterval = { 0 } }
    init(host: ScenarioHost, source: JamoSource = DubeolsikSource(), fixed: Bool) {
        self.host = host; host.trims = fixed
        let box = Box()
        controller = InputController(output: host, hangulSource: source, clock: { box.t() })
        coordinator = fixed ? CursorCheckCoordinator(host: host) : nil
        box.t = { [unowned self] in self.replayTime ?? self.host.seconds }
        controller.syncWithDocument(documentTail: host.documentContextBeforeInput)
        coordinator?.replayKey = { [unowned self] e, t in self.replayTime = t; self.controller.handle(e); self.replayTime = nil }
        host.onNotification = { [unowned self] in
            if self.coordinator?.textChanged() == .consumed { return }
            self.controller.syncWithDocument(documentTail: self.host.documentContextBeforeInput)
            self.coordinator?.fieldSettled(isWaitingForField: false)
        }
    }
    func type(_ s: String, gap: Duration = .milliseconds(100)) { for k in s { press(.character(String(k))); host.advance(by: gap) } }
    func press(_ e: KeyEvent) { if coordinator?.enqueue(e, at: host.seconds) == true { return }; controller.handle(e) }
    func tap(_ r: ReplacementRequest) {
        tapAt = host.now; host.firstWriteAt = nil
        guard let coordinator else { perform(r); return }
        let s = coordinator.begin(deletion: controller.plannedDeletion(for: r), skipsCheck: false) { [unowned self] o in
            self.outcomes.append(o)
            switch o { case .replace: self.perform(r); case .refuse: self.controller.syncWithDocument(documentTail: self.host.documentContextBeforeInput); case .drop: break }
        }
        if s == .skipped { perform(r) }
    }
    func perform(_ r: ReplacementRequest) {
        switch r {
        case .snippet(let s): _ = controller.insertSnippet(s)
        case .word(let w, let run): _ = controller.completeWord(w, expectingRun: run)
        case .latinWord(let w, let run): _ = controller.completeLatinWord(w, expectingRun: run)
        case .emoji(let s, let t): _ = controller.replaceCurrentWord(s, with: t)
        }
    }
    func settle() { host.advance(by: .seconds(2)) }
}

private let greet = SnippetSuggestion(trigger: "새해인사", title: "새해인사", body: "새해 복")
private func ms(_ v: Int) -> Duration { .milliseconds(v) }

@MainActor
@Suite("칩 확인 — 검증자 시나리오")
struct CursorCheckScenarioTests {
    struct Result { let text: String; let cursor: Int }

    fileprivate static func run(fixed: Bool, notify: ScenarioHost.Notify, notifiesWhenNotMoved: Bool = true, prefix: String = "",
                    typed: String, mutate: (ScenarioHost) -> Void, request: ReplacementRequest) -> Result {
        let host = ScenarioHost(text: prefix); host.notify = notify; host.notifiesWhenNotMoved = notifiesWhenNotMoved
        let rig = ScenarioRig(host: host, fixed: fixed)
        rig.type(typed)
        mutate(host)
        rig.tap(request)
        rig.settle()
        return Result(text: host.text, cursor: host.cursor)
    }

    /// 검증 보고의 34줄 표(`before-after.tsv`의 '후' 열)를 그대로 고정한다
    @Test("고친 뒤 결과 표 — 웹·메모·iOS 17 숨은 선택·27.1 칸 옮김")
    func afterTable() {
        let web = ScenarioHost.Notify.web(ms(8), ms(50)), memo = ScenarioHost.Notify.single(ms(35))
        let emoji = ReplacementRequest.emoji(sourceWord: "자동차", text: "🚗"), word = ReplacementRequest.word("자동차를", typedRun: "자동차")
        let composingWord = ReplacementRequest.word("자동차를", typedRun: "자동ㅊ")
        func check(_ name: String, notify: ScenarioHost.Notify, nm: Bool = true, prefix: String = "", typed: String,
                   mutate: (ScenarioHost) -> Void = { _ in }, _ request: ReplacementRequest, _ text: String, _ cursor: Int) {
            let after = Self.run(fixed: true, notify: notify, notifiesWhenNotMoved: nm, prefix: prefix, typed: typed, mutate: mutate, request: request)
            #expect(after.text == text && after.cursor == cursor, "\(name): \(after.text.debugDescription) 커서 \(after.cursor)")
        }
        check("웹 평소 채움글", notify: web, prefix: "앞 ", typed: "togodlstk", .snippet(greet), "앞 새해 복", 6)
        check("메모 평소 채움글", notify: memo, prefix: "앞 ", typed: "togodlstk", .snippet(greet), "앞 새해 복", 6)
        check("웹 평소 이모지", notify: web, prefix: "앞 ", typed: "wkehdck", emoji, "앞 🚗", 3)
        check("웹 평소 추천(조합 끝 자음)", notify: web, prefix: "앞 ", typed: "wkehdc", composingWord, "앞 자동차를", 6)
        check("17 선택 채움글", notify: web, prefix: "앞글씨 ", typed: "togodlstk", mutate: { $0.selectSilently(4..<8) }, .snippet(greet), "앞글씨 새해 복", 8)
        check("17 선택 이모지", notify: web, prefix: "앞글씨 ", typed: "wkehdck", mutate: { $0.selectSilently(4..<7) }, emoji, "앞글씨 🚗", 5)
        check("17 선택 추천", notify: web, prefix: "앞글씨 ", typed: "wkehdck", mutate: { $0.selectSilently(4..<7) }, word, "앞글씨 를", 5)
        // 27.1 칸 옮김 — (칸, 커서, [채움글, 이모지, 추천, 채움글(못 움직이면 알림 없음)]의 결과)
        let fields: [(String, String, Int, [(String, Int)])] = [
            ("빈 칸", "", 0, [("", 0), ("", 0), ("를", 1), ("새해 복", 4)]),
            ("글 끝", "abcdef", 6, [("abcdef", 6), ("abcdef", 6), ("abcdef를", 7), ("abcdef", 6)]),
            ("가운데", "abcdef", 3, [("abcdef", 3), ("abcdef", 3), ("abc를def", 4), ("abcdef", 3)]),
            // 맨 앞 + 못 움직이면 알림 없음: 'a'가 지워진다 — 알려진 좁은 경우. 기기에서 맨 앞 왼쪽 옮기기의 알림을 잰 뒤 정한다
            ("맨 앞", "abcdef", 0, [("abcdef", 0), ("abcdef", 0), ("를abcdef", 1), ("새해 복bcdef", 4)]),
            ("첫 글자 뒤", "abcdef", 1, [("abcdef", 0), ("abcdef", 0), ("a를bcdef", 2), ("abcdef", 0)]),
            ("한 글자 맨 앞", "a", 0, [("a", 1), ("a", 1), ("를a", 1), ("새해 복", 4)]),
            ("줄 처음", "ab\ncd", 3, [("ab\ncd", 3), ("ab\ncd", 3), ("ab\n를cd", 4), ("ab\ncd", 3)]),
        ]
        for (name, text, cursor, expected) in fields {
            let move: (ScenarioHost) -> Void = { $0.switchSilently(text, cursor: cursor) }
            check("27.1 \(name) 채움글", notify: memo, typed: "togodlstk", mutate: move, .snippet(greet), expected[0].0, expected[0].1)
            check("27.1 \(name) 이모지", notify: memo, typed: "wkehdck", mutate: move, emoji, expected[1].0, expected[1].1)
            check("27.1 \(name) 추천", notify: memo, typed: "wkehdck", mutate: move, word, expected[2].0, expected[2].1)
            check("27.1 \(name) 채움글(못 움직이면 알림 없음)", notify: memo, nm: false, typed: "togodlstk", mutate: move, .snippet(greet), expected[3].0, expected[3].1)
        }
        check("알림 없는 앱 채움글", notify: .none, prefix: "앞 ", typed: "togodlstk", .snippet(greet), "앞 새해 복", 6)
    }

    @Test("확인 중 띄어쓰기 두 번을 0.4초 떨어져 치면 마침표가 되지 않는다(누른 시각 기준)")
    func doubleSpacePressTime() {
        let host = ScenarioHost(text: "앞 "); host.notify = .single(ms(280))
        let rig = ScenarioRig(host: host, fixed: true)
        rig.controller.doubleSpacePeriod = true
        // 한 번 답을 받게 해 둔다
        rig.type("togodlstk"); rig.tap(.snippet(greet)); rig.settle()
        rig.type("togodlstk")
        rig.tap(.snippet(greet))
        host.advance(by: ms(20)); rig.press(.space)
        host.advance(by: ms(400)); rig.press(.space)
        rig.settle()
        #expect(!host.text.hasSuffix(". "), "\(host.text)")
        #expect(host.text.hasSuffix("새해 복  "), "\(host.text)")
    }

    @Test("단모음 — 확인 중 ㄱ 두 번을 0.4초 떨어져 치면 ㄲ이 아니다")
    func danmoeumPressTime() {
        let host = ScenarioHost(text: "앞 "); host.notify = .single(ms(280))
        let rig = ScenarioRig(host: host, source: DanmoeumSource(), fixed: true)
        rig.type("ㅅㅐ"); let trigger = rig.controller.textTail
        rig.tap(.snippet(SnippetSuggestion(trigger: String(trigger.suffix(1)), title: "t", body: "본")))
        rig.settle()
        rig.type("ㅅㅐ")
        rig.tap(.snippet(SnippetSuggestion(trigger: "새", title: "t", body: "본")))
        host.advance(by: ms(20)); rig.press(.character("ㄱ"))
        host.advance(by: ms(400)); rig.press(.character("ㄱ"))
        rig.settle()
        #expect(host.text.hasSuffix("ㄱㄱ"), "\(host.text)")
    }

    @Test("알림을 동기로 주는 호스트에서 확인 중 내려가면 넣지 않는다")
    func hideWithSyncHost() {
        let host = ScenarioHost(text: "앞 "); host.notify = .single(ms(30))
        let rig = ScenarioRig(host: host, fixed: true)
        rig.type("togodlstk")
        rig.tap(.snippet(greet))
        host.notify = .sync
        rig.controller.commitComposition(); rig.coordinator?.keyboardWillHide()
        rig.settle()
        #expect(host.text == "앞 새해인사", "\(host.text) \(rig.outcomes)")
    }

    @Test("확인을 잇달아 하면 앞 확인의 시간 알림이 뒤 확인을 끝내지 않는다")
    func previousTimerDoesNotEndNextCheck() {
        let host = ScenarioHost(text: "앞 "); host.notify = .single(ms(30))
        let rig = ScenarioRig(host: host, fixed: true)
        rig.type("togodlstk")
        rig.tap(.snippet(greet))          // 0ms 왼쪽 시간 알림은 300ms에 울린다
        host.advance(by: ms(100))
        #expect(rig.outcomes == [.replace])
        host.notify = .single(ms(250))
        rig.tap(.emoji(sourceWord: "복", text: "🍀"))   // 100ms — 왼쪽 답은 350ms
        rig.settle()
        #expect(rig.outcomes == [.replace, .replace], "\(rig.outcomes)")
        #expect(host.text == "앞 새해 🍀", "\(host.text)")
    }

    @Test("27.1 글 끝 — 다른 값이 시간 제한 10ms 전에 와 굳히기 전에 시간이 다 되면, 그 값으로 '다르다'를 정하고 넣지 않는다")
    func lateDifferenceAtTimeout() {
        let host = ScenarioHost(); host.notify = .single(ms(290))
        let rig = ScenarioRig(host: host, fixed: true)
        rig.type("togodlstk")
        host.switchSilently("abcdef", cursor: 6)
        rig.tap(.snippet(greet))        // 290ms에 다른 값, 300ms에 시간 제한 — 310ms 굳히기보다 먼저 울린다
        rig.settle()
        #expect(host.text == "abcdef" && host.cursor == 6, "새 칸 글: \(host.text) 커서 \(host.cursor) 결론: \(rig.outcomes)")
    }

    @Test("27.1 — '다르다'를 굳히는 20ms 사이에 한영·커서 도구가 와도 받은 다른 값으로 넣지 않는다")
    func interruptDuringQuietWindow() {
        let host = ScenarioHost(); host.notify = .single(ms(30))
        let rig = ScenarioRig(host: host, fixed: true)
        rig.type("togodlstk")
        host.switchSilently("abcdef", cursor: 6)
        rig.tap(.snippet(greet))
        host.advance(by: ms(35))        // 30ms에 다른 값이 왔고 50ms에 굳는다
        rig.coordinator?.finishEarly()  // 한영·123·커서 도구·줄 넘침과 같은 길
        rig.settle()
        #expect(host.text == "abcdef", "새 칸 글: \(host.text) 결론: \(rig.outcomes)")
    }
}
