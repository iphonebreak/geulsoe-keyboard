import Foundation

/// 칩 확인을 키보드에 잇는 쪽(v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md` 4-4·4-5절).
///
/// 키보드(조립 지점)가 하는 일은 셋뿐이다 — 커서 옮기기, 알림 넘기기, 시간 재기(`CursorCheckHost`).
/// 언제 확인할지, 확인하는 동안 온 키·알림·누름을 어떻게 할지, 결론을 넣을지는 모두 여기서 정한다.
///
/// - 확인은 한 번에 하나다. 결론은 한 번만 낸다 — 확인마다 번호를 매기고, 시간과 알림이 함께 와도 먼저 온 것만 쓴다.
/// - 확인하는 동안 친 키는 **누른 시각과 함께** 줄 세웠다가 결론을 먼저 적용한 뒤 처리한다(연타·띄어쓰기 두 번 판정이 누른 때 기준).
/// - 커서 앞뒤 글은 `CursorCheckSession`이 메모리에서 견주기만 한다. 여기 남는 것은 지울 글을 든 확인 한 벌뿐이고,
///   끝나면 버린다(보안 규칙 — 로그·파일·네트워크 없음).
@MainActor
public protocol CursorCheckHost: AnyObject {
    /// 커서를 글자 수만큼 옮긴다 — `textDocumentProxy.adjustTextPosition(byCharacterOffset:)`
    func moveCursor(by offset: Int)
    /// 지금 커서 주변 글 — 비밀번호 칸이거나 모르면 nil
    func readCursorContext() -> CursorContext?
    /// 커서가 있는 문서의 번호 — 칸에 이어지지 않은 동안 nil(**프록시에서 바로 읽지 않는다** — VC의 `documentIdentifier`)
    var currentDocumentIdentifier: UUID? { get }
    /// `delay` 뒤에 `action`을 한 번 부른다(주기 확인 아님)
    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void)
}

/// 확인의 결론 — 부르는 쪽(칩·줄 탭)이 할 일
public enum CursorCheckOutcome: Equatable, Sendable {
    /// 넣는다 — 지울 글이 거기 있거나, 이번에 뜬 뒤 답을 준 적 없는 앱이라 지금처럼 한다
    case replace
    /// 넣지 않는다 — 다르거나(`mismatch`) 답한 적 있는 앱이 시간 안에 답하지 않았다(`busy`, 다시 누르면 된다).
    /// 부르는 쪽은 문서를 다시 읽어 꼬리를 세우고 후보를 다시 낸다
    case refuse(Refusal)
    /// 그만둔다 — 키보드가 내려가거나 칸이 바뀌었다. 아무것도 넣지 않는다
    case drop

    public enum Refusal: Equatable, Sendable {
        case mismatch, busy
    }
}

/// `begin`의 대답
public enum CursorCheckStart: Equatable, Sendable {
    /// 확인을 시작했다 — 결론은 나중에 `completion`으로 온다
    case started
    /// 확인하지 않는다 — 지금 바로 넣는다(지금과 같다)
    case skipped
    /// 다른 확인이 진행 중이다 — 이 누름은 받지 않는다(첫 누름의 결론이 나면 후보가 다시 선다)
    case busy
}

/// 알림을 받은 뒤 키보드가 할 일
public enum CursorCheckNotice: Equatable, Sendable {
    /// 확인 중이 아니다 — 평소대로 칸을 따라간다
    case notChecking
    /// 확인이 가져갔다 — 칸 정보·후보 갱신은 결론 뒤에 한 번 한다
    case consumed
    /// 칸이 정말 바뀌어 확인을 버렸다 — 평소대로 칸을 따라간다(줄 선 키는 새 칸 정보가 온 뒤 처리된다)
    case abandoned
}

@MainActor
public final class CursorCheckCoordinator {

    private weak var host: CursorCheckHost?
    private let waitsForRightAnswer: Bool

    /// 줄 선 키를 처리한다 — 키와 **누른 시각**. 결론 뒤에 차례대로 부른다
    public var replayKey: ((KeyEvent, TimeInterval) -> Void)?
    /// 확인하는 동안 미뤄 둔 설정 반영 — 결론과 줄 선 키를 처리한 뒤 한 번 부른다
    public var onDeferredSettings: (() -> Void)?

    private var session: CursorCheckSession?
    private var completion: ((CursorCheckOutcome) -> Void)?
    private var startDocumentIdentifier: UUID?
    /// 확인 번호 — 끝난 확인의 시간 알림을 버린다
    private var checkNumber = 0
    private var queuedKeys: [(event: KeyEvent, time: TimeInterval)] = []
    /// 칸이 바뀌어 확인을 버린 뒤 새 칸 정보를 기다리는 중 — 그동안 온 키도 줄에 선다
    private var holdsKeysForNewField = false
    private var holdNumber = 0
    private var settingsDeferred = false

    /// 이번에 뜬 뒤 옮기기에 답을 준 적이 있나 — 없는 앱은 시간이 지나도 지금처럼 넣는다(4-5절)
    public private(set) var answeredSinceAppearance = false
    /// 답을 준 적 없이 시간이 지났다 — 이번에 떠 있는 동안 더 확인하지 않는다
    public private(set) var checksDisabledSinceAppearance = false

    public init(host: CursorCheckHost, waitsForRightAnswer: Bool = CursorCheckTuning.waitsForRightAnswer) {
        self.host = host
        self.waitsForRightAnswer = waitsForRightAnswer
    }

    /// 확인 중인가
    public var isChecking: Bool { session != nil }
    /// 확인 중이거나 새 칸 정보를 기다리며 키를 붙들고 있나 — 칩·줄 누름과 문서에 쓰는 누름을 받지 않는다
    public var isBusy: Bool { session != nil || holdsKeysForNewField }

    /// 키보드가 새로 뜰 때 — 답을 준 적이 있는지는 뜰 때마다 새로 센다
    public func resetForAppearance() {
        answeredSinceAppearance = false
        checksDisabledSinceAppearance = false
    }

    /// 칩·줄을 눌렀을 때 확인을 시작한다.
    /// - Parameters:
    ///   - deletion: 그 치환이 실제로 지울 글(`InputController.plannedDeletion`). nil이나 빈 글이면 확인하지 않는다.
    ///   - skipsCheck: 비밀번호 칸·VoiceOver·스위치 제어 — 확인하지 않고 지금처럼 한다(4-1·4-5절).
    ///   - completion: `.started`일 때만, 결론이 나면 **한 번** 부른다. 그 뒤에 줄 선 키를 처리한다.
    public func begin(deletion: String?, skipsCheck: Bool,
                      completion: @escaping (CursorCheckOutcome) -> Void) -> CursorCheckStart {
        guard !isBusy else { return .busy }
        guard !skipsCheck, !checksDisabledSinceAppearance, let deletion, !deletion.isEmpty, let host,
              let documentIdentifier = host.currentDocumentIdentifier,
              let context = host.readCursorContext(),
              !context.hasSelection, context.before.hasSuffix(deletion)
        else { return .skipped }
        checkNumber += 1
        startDocumentIdentifier = documentIdentifier
        self.completion = completion
        var started = CursorCheckSession(deletion: deletion, initial: context, waitsForRightAnswer: waitsForRightAnswer)
        let commands = started.start()
        session = started
        run(commands)
        return .started
    }

    /// 호스트 알림(`textDidChange`·`selectionDidChange`) — 확인 중이면 가져간다
    public func textChanged() -> CursorCheckNotice {
        guard session != nil, let host else { return .notChecking }
        let documentIdentifier = host.currentDocumentIdentifier
        guard let documentIdentifier, documentIdentifier == startDocumentIdentifier else {
            abandonForNewField()
            return .abandoned
        }
        apply { $0.notified(host.readCursorContext()) }
        return .consumed
    }

    /// 확인 중에 친 키 — 줄에 세웠으면 참(부르는 쪽은 지금 처리하지 않는다). 줄이 찼으면 확인을 시간이 지난 것처럼 끝내고
    /// 줄 선 키를 처리한 뒤 거짓을 돌려준다(부르는 쪽이 이 키를 이어서 처리한다)
    public func enqueue(_ event: KeyEvent, at time: TimeInterval) -> Bool {
        guard isBusy else { return false }
        guard queuedKeys.count < CursorCheckTuning.queuedKeyLimit else {
            finishEarly()
            return false
        }
        queuedKeys.append((event, time))
        return true
    }

    /// 커서 도구·트랙패드·판 열기·한영·123 — 확인을 시간이 지난 것처럼 끝내고 줄 선 키를 처리한다. 부르는 쪽은 그 뒤에 제 일을 한다
    public func finishEarly() {
        if session != nil {
            apply { $0.interrupt() }
        } else if holdsKeysForNewField {
            releaseHeldKeys()
        }
    }

    /// 키보드가 내려감·다른 키보드로 — 그 자리에서 끝낸다. 왼쪽만 보냈으면 오른쪽을 보내고, 칩은 버리고, 줄 선 키를 처리한다.
    /// 앞 조합은 부르는 쪽이 이 함수 **전에** 놓아둔다(문서를 고치지 않고 확정) — 줄 선 키가 새 글자로 들어가게
    public func keyboardWillHide() {
        if var current = session {
            if current.owesRightMove { host?.moveCursor(by: 1) }
            current.abandon()
            answeredSinceAppearance = answeredSinceAppearance || current.receivedAnswer
            conclude(.drop)
        } else if holdsKeysForNewField {
            releaseHeldKeys()
        }
    }

    /// 설정 즉시 반영 — 확인 중이면 결론 뒤로 미루고 참을 돌려준다(자판이 바뀌면 조합이 끊긴다)
    public func deferSettingsIfChecking() -> Bool {
        guard isBusy else { return false }
        settingsDeferred = true
        return true
    }

    /// 키보드가 칸을 따라간 뒤마다 — 새 칸 정보를 기다리는 중이 아니면 붙들던 키를 처리한다
    public func fieldSettled(isWaitingForField: Bool) {
        guard holdsKeysForNewField, !isWaitingForField else { return }
        releaseHeldKeys()
    }

    // MARK: - 안쪽

    private func apply(_ step: (inout CursorCheckSession) -> [CursorCheckSession.Command]) {
        guard var current = session else { return }
        let commands = step(&current)
        session = current
        run(commands)
    }

    private func run(_ commands: [CursorCheckSession.Command]) {
        let number = checkNumber
        for command in commands {
            switch command {
            case .moveCursor(let offset):
                host?.moveCursor(by: offset)
            case .armAnswerTimer(let token):
                host?.schedule(after: CursorCheckTuning.answerTimeout) { [weak self] in
                    guard let self, self.checkNumber == number else { return }
                    self.apply { $0.answerTimedOut(token: token) }
                }
            case .armQuietTimer(let token):
                host?.schedule(after: CursorCheckTuning.differenceQuietWindow) { [weak self] in
                    guard let self, self.checkNumber == number else { return }
                    self.apply { $0.quietElapsed(token: token) }
                }
            case .finish(let verdict):
                finish(verdict)
            }
        }
    }

    private func finish(_ verdict: CursorCheckSession.Verdict) {
        guard let current = session else { return }
        let answered = answeredSinceAppearance || current.receivedAnswer
        answeredSinceAppearance = answered
        switch verdict {
        case .confirmed:
            conclude(.replace)
        case .mismatch:
            conclude(.refuse(.mismatch))
        case .unanswered where answered:
            conclude(.refuse(.busy))
        case .unanswered:
            // 답을 준 적 없는 앱 — 확인할 길이 없을 뿐 문제가 있다는 뜻이 아니다. 지금처럼 넣고 더 묻지 않는다
            checksDisabledSinceAppearance = true
            conclude(.replace)
        }
    }

    /// 결론은 한 번만 — 확인을 먼저 비우고 부른 뒤 줄 선 키, 미룬 설정 순서로 처리한다
    private func conclude(_ outcome: CursorCheckOutcome) {
        session = nil
        checkNumber += 1
        startDocumentIdentifier = nil
        let pending = completion
        completion = nil
        pending?(outcome)
        flushQueuedKeys()
    }

    /// 칸이 바뀜(문서 번호가 비거나 달라짐) — 확인을 버리고 오른쪽도 보내지 않는다. 줄 선 키는 새 칸 정보가 온 뒤 처리한다
    private func abandonForNewField() {
        guard var current = session else { return }
        current.abandon()
        answeredSinceAppearance = answeredSinceAppearance || current.receivedAnswer
        session = nil
        checkNumber += 1
        startDocumentIdentifier = nil
        holdsKeysForNewField = true
        holdNumber += 1
        let number = holdNumber
        let pending = completion
        completion = nil
        pending?(.drop)
        // 새 칸 정보가 끝내 안 와도 키를 오래 붙들지 않는다 — 한 번만 돈다
        host?.schedule(after: CursorCheckTuning.answerTimeout) { [weak self] in
            guard let self, self.holdsKeysForNewField, self.holdNumber == number else { return }
            self.releaseHeldKeys()
        }
    }

    private func releaseHeldKeys() {
        holdsKeysForNewField = false
        holdNumber += 1
        flushQueuedKeys()
    }

    private func flushQueuedKeys() {
        guard !holdsKeysForNewField else { return }
        let keys = queuedKeys
        queuedKeys.removeAll()
        for key in keys { replayKey?(key.event, key.time) }
        if settingsDeferred, !isBusy {
            settingsDeferred = false
            onDeferredSettings?()
        }
    }
}
