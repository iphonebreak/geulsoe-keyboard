import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// **커서를 옮긴 자리가 우연히 조합 글자로 끝날 때**(v1.5.0, 사장님 결정 2026-11-26 「확인하고 고친다」).
///
/// iOS는 조합 글자를 지우고 다시 넣는다(marked text 없음). 그래서 sync가 오면 「문서가 우리 조합 글자로 끝나는가」로 메아리를
/// 가려 왔다. 사용자가 조합 중에 손으로 커서를 **같은 글자 바로 뒤**로 옮기면 이 판정이 메아리로 보아, 다음 자모가 **그 자리의
/// 앞 글자를 지우고** 합쳐 넣었다(「나가 다 가」에서 첫 「가」 뒤로 옮기고 ㄴ → 「나간 다 가」). 안드로이드는 편집기의 조합 영역
/// 보고로 막았다(`d7d76dd`) — iOS에는 그 보고가 없어, 새 커서 앞 줄이 ① 추적해 온 글과 **확실히 다르고**(한쪽이 다른 쪽의 끝도 아님)
/// ② 지금 치던 **같은 줄의 앞쪽**이라는 증거가 있을 때만 메아리가 아니라고 본다(`InputController.isCursorMove`).
/// ②가 없는 어긋남은 호스트가 우리가 넣은 글을 거절하거나 바꿔 넣은 것일 수 있다 — 그때 끊으면 거절될 때마다 조합이 깨진다(리뷰 반영).
@MainActor
@Suite("커서 이동 뒤 조합 메아리")
struct CursorMoveEchoTests {

    enum Layout: String, CaseIterable, CustomStringConvertible, Sendable {
        case dubeolsik = "두벌식"
        case cheonjiin = "천지인"
        case danmoeum = "단모음"
        case naratgeul = "나랏글"

        func makeSource() -> JamoSource {
            switch self {
            case .dubeolsik: DubeolsikSource()
            case .cheonjiin: CheonjiinSource()
            case .danmoeum: DanmoeumSource()
            case .naratgeul: NaratgeulSource()
            }
        }

        /// 「가」를 치는 키들
        var ga: [String] {
            switch self {
            case .dubeolsik: ["r", "k"]
            case .cheonjiin: ["ㄱ", "ㅣ", "ㆍ"]
            case .danmoeum: ["ㄱ", "ㅏ"]
            case .naratgeul: ["ㄱ", NaratgeulSource.keyAEO]
            }
        }

        /// 「나」를 치는 키들
        var na: [String] {
            switch self {
            case .dubeolsik: ["s", "k"]
            case .cheonjiin: ["ㄴ", "ㅣ", "ㆍ"]
            case .danmoeum: ["ㄴ", "ㅏ"]
            case .naratgeul: ["ㄴ", NaratgeulSource.keyAEO]
            }
        }

        /// 받침이 될 수 있는 ㄴ 키
        var nieun: String { self == .dubeolsik ? "s" : "ㄴ" }

        var description: String { rawValue }
    }

    final class Clock {
        var now: TimeInterval = 0
    }

    /// 호스트 문서에 `existing`이 이미 있고(등장 sync), 그 뒤에 「가」를 조합 중인 상태
    static func setUp(_ layout: Layout, existing: String) -> (CursorDocument, InputController, Clock) {
        let clock = Clock()
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: layout.makeSource(), clock: { clock.now })
        controller.doubleSpacePeriod = false
        document.hostInsert(existing)
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        for key in layout.ga {
            clock.now += 2   // 천지인·단모음 연타 시간을 넘긴다 — 키마다 새 입력
            controller.handle(.character(key))
        }
        return (document, controller, clock)
    }

    @Test("조합 중 커서를 같은 글자 뒤로 옮기면 다음 자모가 그 앞 글자와 합쳐지지 않는다", arguments: Layout.allCases)
    func moveToCoincidentSyllableStartsNewComposition(_ layout: Layout) {
        let (document, controller, clock) = Self.setUp(layout, existing: "나가 다 ")
        #expect(document.text == "나가 다 가")
        #expect(controller.isComposing)
        document.moveCursor(to: 2)   // 「나가」 뒤 — 커서 앞이 조합 글자 「가」로 끝난다
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(!controller.isComposing, "앞 문맥 「나」가 꼬리 「나가 다 」와 어긋난다 — 메아리가 아니다")
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == "나가ㄴ 다 가", "옮긴 자리의 「가」를 「간」으로 바꾸면 안 된다")
        #expect(controller.textTail == "나가ㄴ")
    }

    @Test("우리 편집의 메아리(커서 그대로)는 조합을 이어 간다", arguments: Layout.allCases)
    func echoKeepsComposition(_ layout: Layout) {
        let (document, controller, clock) = Self.setUp(layout, existing: "나가 다 ")
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(controller.isComposing)
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == "나가 다 간")
    }

    @Test("호스트가 문맥을 짧게 주면(꼬리의 끝만) 메아리로 본다", arguments: Layout.allCases)
    func shortHostContextKeepsComposition(_ layout: Layout) {
        let (document, controller, clock) = Self.setUp(layout, existing: "나가 다 ")
        controller.syncWithDocument(documentTail: " 가")   // 호스트가 마지막 두 글자만 줬다
        #expect(controller.isComposing)
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == "나가 다 간")
    }

    @Test("앞을 모르는 꼬리(sync nil 뒤)는 문서 앞이 무엇이든 메아리로 본다", arguments: Layout.allCases)
    func unknownTailKeepsComposition(_ layout: Layout) {
        let (document, controller, clock) = Self.setUp(layout, existing: "")
        document.moveCursor(to: 0)
        document.hostInsert("나가 다 ")   // 키보드가 모르는 글이 앞에 생겼다
        document.moveCursor(to: document.characters.count)
        controller.syncWithDocument(documentTail: nil)
        // sync(nil)은 조합을 버린다 — 다시 「가」를 친 뒤 호스트 메아리가 앞 글까지 실어 온다
        for key in layout.ga {
            clock.now += 2
            controller.handle(.character(key))
        }
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(controller.isComposing, "꼬리가 비어 있으면 앞 글과 어긋났다고 할 수 없다")
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == "나가 다 가간")
    }

    @Test("48자를 넘어 앞이 잘린 줄의 메아리도 조합을 이어 간다", arguments: Layout.allCases)
    func truncatedLineKeepsComposition(_ layout: Layout) {
        let long = String(repeating: "나다 ", count: 20)   // 60자
        let (document, controller, clock) = Self.setUp(layout, existing: long)
        #expect(controller.textTailIsTruncated)
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(controller.isComposing)
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == long + "간")
    }

    @Test("둘째 줄에서 조합 중 — 앞 줄은 비교하지 않는다", arguments: Layout.allCases)
    func secondLineEchoKeepsComposition(_ layout: Layout) {
        let (document, controller, clock) = Self.setUp(layout, existing: "첫 줄\n나 ")
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(controller.isComposing)
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == "첫 줄\n나 간")
    }

    @Test("48자를 넘어 앞이 잘린 줄에서도 같은 줄 앞쪽으로 옮기면 끊는다", arguments: Layout.allCases)
    func truncatedLineMoveStartsNewComposition(_ layout: Layout) {
        let long = String(repeating: "나다 ", count: 20)   // 60자
        let (document, controller, clock) = Self.setUp(layout, existing: long + "나가 다 ")
        #expect(controller.textTailIsTruncated)
        document.moveCursor(to: long.count + 2)   // 「…나가」 뒤 — 잘린 꼬리 안쪽
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(!controller.isComposing)
        clock.now += 2
        controller.handle(.character(layout.nieun))
        #expect(document.text == long + "나가ㄴ 다 가")
    }

    /// 알려진 한계 — 옮긴 자리 앞이 추적 중인 글의 끝과 같은 꼴이면(반복 글) 메아리와 구별할 수 없다. 고치면 이 시험을 바꾼다
    @Test("알려진 한계: 같은 줄 반복 글(「나가 나가」)의 앞 「나가」 뒤로 옮기면 잇는다", arguments: Layout.allCases)
    func repeatedTextMoveIsKnownLimit(_ layout: Layout) {
        let (document, controller, _) = Self.setUp(layout, existing: "나가 나")
        document.moveCursor(to: 2)
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(controller.isComposing)
    }

    /// 알려진 한계 — 다른 줄로 옮긴 것은 같은 줄 앞쪽이라는 증거가 없어 메아리로 본다. 고치면 이 시험을 바꾼다
    @Test("알려진 한계: 앞 줄 끝이 조합 글자로 끝나는 자리로 옮기면 잇는다", arguments: Layout.allCases)
    func otherLineMoveIsKnownLimit(_ layout: Layout) {
        let (document, controller, _) = Self.setUp(layout, existing: "첫 줄 가\n나 ")
        document.moveCursor(to: 5)   // 「첫 줄 가」 뒤
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        #expect(controller.isComposing)
    }

    // MARK: - 우리가 넣은 글을 거절하거나 바꿔 넣는 호스트

    /// 호스트가 언제 textDidChange를 보내나 — 문서가 실제로 바뀔 때마다, 또는 우리가 지울 때만(VC `textDidChange` 주석의 호스트).
    /// 거절된 삽입은 문서를 바꾸지 않으므로 어느 쪽도 메아리를 보내지 않는다
    enum EchoPolicy: String, CaseIterable, CustomStringConvertible, Sendable {
        case everyChange = "바뀔 때마다"
        case afterDeleteOnly = "지울 때만"
        var description: String { rawValue }
    }

    /// 커서는 늘 끝에 있고, 넣을 글에 막는 글자가 있으면 그 삽입을 통째로 버리고(입력란 거름), 바꿀 글자는 바꿔 넣는다. 시험 문자열만 다룬다
    final class FilteringDocument: TextOutput {
        let rejected: Set<Character>
        let replacements: [Character: Character]
        private(set) var characters: [Character] = []
        private(set) var changed = false
        private(set) var deleted = false

        init(rejected: Set<Character> = [], replacements: [Character: Character] = [:]) {
            self.rejected = rejected
            self.replacements = replacements
        }

        var text: String { String(characters) }
        var documentContextBeforeInput: String? { text }

        func insertText(_ inserted: String) {
            guard !inserted.isEmpty, !inserted.contains(where: rejected.contains) else { return }
            characters.append(contentsOf: inserted.map { replacements[$0] ?? $0 })
            changed = true
        }

        func deleteBackward(_ count: Int) {
            guard count > 0, !characters.isEmpty else { return }
            characters.removeLast(min(count, characters.count))
            changed = true
            deleted = true
        }

        /// 이번 이벤트 뒤 메아리를 보내나 — 묻고 나면 기록을 비운다
        func takeEcho(_ policy: EchoPolicy) -> Bool {
            defer { changed = false; deleted = false }
            return policy == .everyChange ? changed : deleted
        }
    }

    /// 호스트 메아리 방식대로 sync하며 이벤트를 친다
    static func typeEchoing(_ events: [KeyEvent], into document: FilteringDocument, _ controller: InputController,
                            _ clock: Clock, _ policy: EchoPolicy) {
        for event in events {
            clock.now += 2
            controller.handle(event)
            if document.takeEcho(policy) { controller.syncWithDocument(documentTail: document.text) }
        }
    }

    nonisolated static let filterCases: [(Layout, EchoPolicy)] = Layout.allCases.flatMap { layout in EchoPolicy.allCases.map { (layout, $0) } }

    static func characters(_ keys: [String]) -> [KeyEvent] { keys.map { .character($0) } }

    @Test("공백을 받지 않는 입력란 — 다음 글자의 조합이 깨지지 않는다", arguments: filterCases)
    func rejectedSpaceKeepsNextComposition(_ layout: Layout, _ policy: EchoPolicy) {
        let clock = Clock()
        let document = FilteringDocument(rejected: [" "])
        let controller = InputController(output: document, hangulSource: layout.makeSource(), clock: { clock.now })
        controller.doubleSpacePeriod = false
        // 천지인은 조합 중 스페이스가 이동이라 한 번 더 눌러야 공백을 넣는다
        let spaces: [KeyEvent] = layout == .cheonjiin ? [.space, .space] : [.space]
        Self.typeEchoing(Self.characters(layout.ga) + spaces + Self.characters(layout.na + [layout.nieun]),
                         into: document, controller, clock, policy)
        #expect(document.text == "가난")
        #expect(controller.textTail == "가난")
    }

    @Test("이모지를 받지 않는 입력란 — 다음 글자의 조합이 깨지지 않는다", arguments: filterCases)
    func rejectedEmojiKeepsNextComposition(_ layout: Layout, _ policy: EchoPolicy) {
        let clock = Clock()
        let document = FilteringDocument(rejected: ["😀"])
        let controller = InputController(output: document, hangulSource: layout.makeSource(), clock: { clock.now })
        Self.typeEchoing(Self.characters(layout.ga), into: document, controller, clock, policy)
        controller.insertProvidedText("😀")
        _ = document.takeEcho(policy)   // 거절 — 바뀐 것이 없다
        Self.typeEchoing(Self.characters(layout.na + [layout.nieun]), into: document, controller, clock, policy)
        #expect(document.text == "가난")
    }

    @Test("따옴표를 바꿔 넣는 호스트 — 다음 글자의 조합이 깨지지 않는다", arguments: filterCases)
    func replacedQuoteKeepsNextComposition(_ layout: Layout, _ policy: EchoPolicy) {
        let clock = Clock()
        let document = FilteringDocument(replacements: ["'": "’"])
        let controller = InputController(output: document, hangulSource: layout.makeSource(), clock: { clock.now })
        Self.typeEchoing(Self.characters(layout.ga) + [.character("'")] + Self.characters(layout.na + [layout.nieun]),
                         into: document, controller, clock, policy)
        #expect(document.text == "가’난")
    }

    // MARK: - 연타 키

    static let cycle: KeyEvent = .multiTap([".", ",", "-"])

    @Test("연타 중 커서를 같은 기호 뒤로 옮기면 그 기호를 바꾸지 않는다")
    func multiTapMoveToCoincidentSymbolDoesNotCycle() {
        let clock = Clock()
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: DubeolsikSource(), clock: { clock.now })
        document.hostInsert("나. 다 ")
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        controller.handle(Self.cycle)
        #expect(document.text == "나. 다 .")
        document.moveCursor(to: 2)   // 「나.」 뒤 — 커서 앞이 연타 글자 「.」로 끝난다
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        clock.now += 0.2
        controller.handle(Self.cycle)
        #expect(document.text == "나.. 다 .", "옮긴 자리의 「.」를 「,」로 바꾸면 안 된다")
    }

    @Test("연타 메아리(커서 그대로)는 순환을 이어 간다")
    func multiTapEchoStillCycles() {
        let clock = Clock()
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: DubeolsikSource(), clock: { clock.now })
        document.hostInsert("나. 다 ")
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        controller.handle(Self.cycle)
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        clock.now += 0.2
        controller.handle(Self.cycle)
        #expect(document.text == "나. 다 ,")
    }

    @Test("연타 — 호스트가 문맥을 짧게 준 메아리·둘째 줄 메아리는 순환을 이어 간다", arguments: ["나. 다 ", "첫\n나. 다 "])
    func multiTapShortAndSecondLineEchoStillCycle(existing: String) {
        let clock = Clock()
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: DubeolsikSource(), clock: { clock.now })
        document.hostInsert(existing)
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        controller.handle(Self.cycle)
        controller.syncWithDocument(documentTail: " .")   // 마지막 두 글자만
        clock.now += 0.2
        controller.handle(Self.cycle)
        controller.syncWithDocument(documentTail: document.textBeforeCursor())
        clock.now += 0.2
        controller.handle(Self.cycle)
        #expect(document.text == existing + "-")
    }
}
