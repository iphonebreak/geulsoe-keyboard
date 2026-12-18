/// 칩 확인(v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md` 3절 「커서로 확인하기」·4-5절).
///
/// 사파리는 글을 선택했거나 다른 칸으로 옮긴 것을 키보드에 알려 주지 않을 때가 있고, 그때 프록시는 우리가 지우고 넣은 것을
/// 스스로 계산해 보여 준다. 그래서 칩이 지우기 전에 커서를 왼쪽 한 칸, 오른쪽 한 칸 옮겨 **호스트가 새로 보내 주는 값**으로
/// 지울 글이 정말 커서 앞에 있는지 본다. 이 파일은 그 판정만 하는 순수 상태 기계다 — 커서 옮기기·시간 재기·알림 받기는
/// 부르는 쪽(`CursorCheckCoordinator` → 키보드)이 한다.
///
/// 커서 앞뒤 글과 선택 여부는 **메모리에서 견주기만** 한다. 로그·파일·네트워크·크래시 보고 어디에도 넣지 않는다(보안 규칙).

/// 커서 주변 글 한 벌 — 프록시의 `documentContextBeforeInput`·`AfterInput`·`selectedText` 유무
public struct CursorContext: Equatable, Sendable {
    public var before: String
    public var after: String
    public var hasSelection: Bool

    public init(before: String, after: String, hasSelection: Bool) {
        self.before = before
        self.after = after
        self.hasSelection = hasSelection
    }
}

/// 칩 확인의 이름 붙인 값 — 모두 어림이다(설계 4-5절·미해결 질문). 기기에서 잰 뒤 여기만 고친다
public enum CursorCheckTuning {
    /// 한 번 옮긴 뒤 답을 기다리는 한도. 왼쪽과 오른쪽이 각각 이만큼 기다린다(조사의 SE2 웹 칸 답은 46~54ms·9~18ms)
    public static let answerTimeout: Duration = .milliseconds(300)
    /// 기대와 다른 값이 왔을 때 '다르다'로 굳히기 전 조용히 기다리는 시간 — 그 안에 둘째 알림이 오면 둘째 값을 쓴다
    /// (웹 칸은 옮길 때마다 알림이 두 번 오고 첫 알림은 옛 값이다)
    public static let differenceQuietWindow: Duration = .milliseconds(20)
    /// 확인하는 동안 줄 세우는 키의 상한 — 넘치면 키를 버리지 않고 확인을 시간이 지난 것처럼 끝낸다
    public static let queuedKeyLimit = 16
    /// 왼쪽 답과 오른쪽 답을 **모두** 기다린다 — 조사에서 실제로 동작한 방식이다(설계 1절 '둘').
    /// 거짓이면 왼쪽 답만으로 정하고 오른쪽은 보내기만 한다(약 0.04~0.07초로 줄 것으로 보인다). 오른쪽과 지우기를 이어 보냈을 때
    /// 글이 맞는지 기기에서 재기 전에는 바꾸지 않는다 — 조사에서 기다리지 않고 섞어 보냈더니 글이 사라진 적이 있다
    public static let waitsForRightAnswer = true
    /// 한 번 옮길 때 건너는 글자의 유니코드 스칼라 상한 — 가족 이모지처럼 긴 글자도 들어간다
    static let maximumScalarsPerStep = 32
}

/// 확인 한 번 — 왼쪽 한 칸 → 답 → 오른쪽 한 칸 → 답 → 판정
public struct CursorCheckSession: Sendable {

    public enum Verdict: Equatable, Sendable {
        /// 지울 글이 정말 커서 바로 앞에 있고 선택한 글이 없다
        case confirmed
        /// 다르다 — 지우지 않는다
        case mismatch
        /// 시간 안에 답이 없었다 — 넣을지는 '이번에 뜬 뒤 답을 준 적이 있나'로 부르는 쪽이 정한다(4-5절)
        case unanswered
    }

    public enum Command: Equatable, Sendable {
        /// 커서를 글자 수만큼 옮긴다(`adjustTextPosition`)
        case moveCursor(Int)
        /// `CursorCheckTuning.answerTimeout` 뒤에 `answerTimedOut(token:)`을 부른다
        case armAnswerTimer(token: Int)
        /// `CursorCheckTuning.differenceQuietWindow` 뒤에 `quietElapsed(token:)`을 부른다
        case armQuietTimer(token: Int)
        /// 끝 — 한 확인에 한 번만 나온다
        case finish(Verdict)
    }

    private enum Phase: Sendable {
        case idle, left, right, finished
    }

    private enum Direction {
        case left, right
    }

    /// 지울 글(겹친 앞부분을 뺀 뒤)
    public let deletion: String
    /// 확인을 시작할 때 프록시가 준 값 — 사파리에서는 스스로 계산한 낡은 값일 수 있다
    public let initial: CursorContext
    private let waitsForRightAnswer: Bool

    private var phase: Phase = .idle
    /// 지금 옮기기 **전**의 값 — 이 값 그대로 온 알림은 옛 값이라 보지 않는다
    private var reference: CursorContext
    /// 기대와 다른 첫 값 — 둘째 알림이나 조용한 시간을 기다린다
    private var pendingDifference: CursorContext?
    private var lastSeen: CursorContext?
    private var answerToken = 0
    private var quietToken = 0

    /// 이번 확인에서 값이 움직인 답을 한 번이라도 받았나(옛 값 그대로의 알림은 답이 아니다)
    public private(set) var receivedAnswer = false
    /// 왼쪽을 보냈고 오른쪽은 아직 안 보냈다 — 도중에 끝내면 오른쪽을 꼭 보낸다(보낸 옮기기는 차례대로 처리된다, 4-5절)
    public private(set) var owesRightMove = false

    public init(deletion: String, initial: CursorContext, waitsForRightAnswer: Bool = CursorCheckTuning.waitsForRightAnswer) {
        self.deletion = deletion
        self.initial = initial
        self.reference = initial
        self.waitsForRightAnswer = waitsForRightAnswer
    }

    public var isFinished: Bool { phase == .finished }

    public mutating func start() -> [Command] {
        guard phase == .idle else { return [] }
        phase = .left
        owesRightMove = true
        answerToken += 1
        return [.moveCursor(-1), .armAnswerTimer(token: answerToken)]
    }

    /// 호스트 알림(`textDidChange`·`selectionDidChange`) — 그때 읽은 값. 모르면(nil) 보지 않는다
    public mutating func notified(_ context: CursorContext?) -> [Command] {
        guard phase == .left || phase == .right, let context else { return [] }
        // 같은 값이 거듭 오면(알림 두 가지가 함께 오는 등) 한 번으로 본다
        guard context != lastSeen else { return [] }
        lastSeen = context
        // 옮기기 전 값 그대로 — 옛 값이다(웹 칸의 첫 알림)
        guard context != reference else { return [] }
        if Self.isOneStepMove(from: reference, to: context, direction: phase == .left ? .left : .right) {
            return phaseAnswered(context)
        }
        // 기대와 다르다 — 둘째 알림이면 그 값으로, 첫 알림이면 조금 더 기다린다
        if pendingDifference != nil {
            return phaseAnswered(context)
        }
        pendingDifference = context
        quietToken += 1
        return [.armQuietTimer(token: quietToken)]
    }

    public mutating func quietElapsed(token: Int) -> [Command] {
        guard phase == .left || phase == .right, token == quietToken, let pending = pendingDifference else { return [] }
        return phaseAnswered(pending)
    }

    public mutating func answerTimedOut(token: Int) -> [Command] {
        guard phase == .left || phase == .right, token == answerToken else { return [] }
        if let pending = pendingDifference { return phaseAnswered(pending) }
        return finishUnanswered()
    }

    /// 커서 도구·판 열기·한영·123·줄이 넘침 — 시간이 지난 것과 같게 지금 끝낸다(4-4절)
    public mutating func interrupt() -> [Command] {
        guard phase == .left || phase == .right else { return [] }
        // '다르다'를 굳히려고 기다리던 값이 있으면 이 앱은 답한 것이다 — 시간이 지났다면 그 값으로 '다르다'가 됐을 것이므로
        // '답한 적 없는 앱'(지금처럼 넣기)으로 보내지 않는다. 결론은 '바쁨'(넣지 않음)이 된다(검증 2026-12-18)
        if pendingDifference != nil { receivedAnswer = true }
        return finishUnanswered()
    }

    /// 칸이 정말 바뀜·키보드가 내려감 — 결론 없이 그만둔다. 왼쪽만 보냈으면 오른쪽을 보낼지는 부르는 쪽이 정한다(`owesRightMove`)
    public mutating func abandon() {
        phase = .finished
    }

    // MARK: - 판정

    private mutating func finishUnanswered() -> [Command] {
        var commands: [Command] = []
        if owesRightMove {
            owesRightMove = false
            commands.append(.moveCursor(1))
        }
        phase = .finished
        commands.append(.finish(.unanswered))
        return commands
    }

    private mutating func phaseAnswered(_ value: CursorContext) -> [Command] {
        receivedAnswer = true
        pendingDifference = nil
        quietToken += 1
        answerToken += 1
        switch phase {
        case .left:
            let movedAsExpected = Self.isOneStepMove(from: reference, to: value, direction: .left)
            // 커서가 글 맨 앞이었다(또는 빈 칸) — 왼쪽으로 못 갔으니 오른쪽을 보내면 한 칸 밀린다(4-1절 '글 맨 앞').
            // 남는 구멍: 원래 첫 글자 바로 뒤였던 것과 구별되지 않아, 뒤 글이 한 글자면 끝에 있었다고 보고 보낸다
            if !movedAsExpected, value.before.isEmpty, value.after.count != 1 {
                owesRightMove = false
                phase = .finished
                return [.finish(.mismatch)]
            }
            if !waitsForRightAnswer, movedAsExpected {
                // 왼쪽 답만으로 정한다 — 왼쪽 값에 건넌 글자를 되붙이면 원래 자리의 커서 앞 글이다
                owesRightMove = false
                phase = .finished
                let restored = Self.shiftedRight(value)
                return [.moveCursor(1), .finish(judge(restored))]
            }
            owesRightMove = false
            phase = .right
            reference = value
            lastSeen = value
            return [.moveCursor(1), .armAnswerTimer(token: answerToken)]
        case .right:
            phase = .finished
            return [.finish(judge(value))]
        case .idle, .finished:
            return []
        }
    }

    /// 지울 글이 정말 커서 바로 앞에 있고 선택한 글이 없나. 앞 글이 분명히 다르면(서로가 서로의 끝이 아니면) 지울 글이 있어도 멈춘다 —
    /// 문맥 길이를 들쭉날쭉 주는 앱에서 멀쩡한 칩을 막지 않으려고 '처음과 완전히 같음'이 아니라 이 조건을 쓴다(3절)
    private func judge(_ final: CursorContext) -> Verdict {
        guard !final.hasSelection, final.before.hasSuffix(deletion),
              final.before.hasSuffix(initial.before) || initial.before.hasSuffix(final.before)
        else { return .mismatch }
        return .confirmed
    }

    // MARK: - 한 칸 옮긴 모양인가

    /// `from`에서 커서를 한 글자 옮기면 `to`가 되나. 글자 수가 아니라 **앞 글과 뒤 글을 이어 붙여** 맞춰 본다 —
    /// 앱마다 한 칸의 단위가 달라(WebKit은 눈에 보이는 글자) 이모지·결합 글자가 반쪽으로 올 수 있다(4-1절).
    /// 문맥은 앞뒤가 잘려 올 수 있어 서로가 서로의 끝·처음이면 같다고 본다
    private static func isOneStepMove(from: CursorContext, to: CursorContext, direction: Direction) -> Bool {
        let fromBefore = Array(from.before.unicodeScalars), fromAfter = Array(from.after.unicodeScalars)
        let toBefore = Array(to.before.unicodeScalars), toAfter = Array(to.after.unicodeScalars)
        switch direction {
        case .left:
            let limit = min(fromBefore.count, toAfter.count, CursorCheckTuning.maximumScalarsPerStep)
            guard limit >= 1 else { return false }
            return (1...limit).contains { step in
                let moved = fromBefore.suffix(step)
                return toAfter.starts(with: moved)
                    && suffixConsistent(Array(fromBefore.dropLast(step)), toBefore)
                    && prefixConsistent(Array(toAfter.dropFirst(step)), fromAfter)
            }
        case .right:
            let limit = min(fromAfter.count, toBefore.count, CursorCheckTuning.maximumScalarsPerStep)
            guard limit >= 1 else { return false }
            return (1...limit).contains { step in
                let moved = fromAfter.prefix(step)
                return toBefore.suffix(step).elementsEqual(moved)
                    && suffixConsistent(Array(toBefore.dropLast(step)), fromBefore)
                    && prefixConsistent(Array(fromAfter.dropFirst(step)), toAfter)
            }
        }
    }

    /// 왼쪽 값에서 오른쪽으로 한 글자 되돌린 모양 — 왼쪽 답만 기다리는 길에서만 쓴다
    private static func shiftedRight(_ context: CursorContext) -> CursorContext {
        guard let first = context.after.first else { return context }
        return CursorContext(before: context.before + String(first), after: String(context.after.dropFirst()), hasSelection: false)
    }

    private static func suffixConsistent(_ lhs: [Unicode.Scalar], _ rhs: [Unicode.Scalar]) -> Bool {
        lhs.count <= rhs.count ? rhs.suffix(lhs.count).elementsEqual(lhs) : lhs.suffix(rhs.count).elementsEqual(rhs)
    }

    private static func prefixConsistent(_ lhs: [Unicode.Scalar], _ rhs: [Unicode.Scalar]) -> Bool {
        lhs.count <= rhs.count ? rhs.starts(with: lhs) : lhs.starts(with: rhs)
    }
}
