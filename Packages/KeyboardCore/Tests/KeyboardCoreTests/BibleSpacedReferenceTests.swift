import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// 띄어쓰기로 구절 찾기(「삿 11 4」, v1.6.0) — 설계 `docs/v1.6.0/design-reviews/bible-spaced-reference.md`.
// 새 모양은 하나다: 책 이름 + 장 + 띄어쓰기 한 칸 + 절. 지금 되던 두 모양(N장 M절 · N:M)의 시험은 `SnippetTests`에 그대로 있다.

/// 66권 어느 절이든 아는 fake — 머리말·지울 글 검증용
private struct AnyVerseBible: BibleVerseRepository {
    func text(book: Int, chapter: Int, verse: Int) -> String? { "본문 \(book)/\(chapter)/\(verse)" }
}

/// 장마다 있는 절 수를 아는 fake — 칩이 바뀌는 흐름·「없는 절」 검증용(개역한글 실제 절 수)
private struct CountedBible: BibleVerseRepository {
    let verseCounts: [String: Int]
    func text(book: Int, chapter: Int, verse: Int) -> String? {
        guard let count = verseCounts["\(book):\(chapter)"], (1...count).contains(verse) else { return nil }
        return "본문 \(book)/\(chapter)/\(verse)"
    }
}

@Suite("띄어 친 성경 구절 — 파서")
struct BibleSpacedReferenceParserTests {

    struct Accepted: CustomTestStringConvertible, Sendable {
        let tail: String
        let book: Int, chapter: Int, verse: Int, endVerse: Int
        /// 꼬리 끝에서 지울 글 — 친 원문 그대로
        let trigger: String
        /// 머리말 안의 글(대괄호 없이)
        let label: String
        var testDescription: String { tail }
        init(_ tail: String, _ book: Int, _ chapter: Int, _ verse: Int, _ endVerse: Int? = nil,
             trigger: String? = nil, label: String) {
            self.tail = tail; self.book = book; self.chapter = chapter; self.verse = verse
            self.endVerse = endVerse ?? verse; self.trigger = trigger ?? tail; self.label = label
        }
    }

    static let accepted: [Accepted] = [
        // 이름 + 장 + 한 칸 + 절 — 정식 이름·줄임말, 이름과 장은 붙여도 띄어도
        Accepted("삿 11 4", 7, 11, 4, label: "삿 11:4"),
        Accepted("삿11 4", 7, 11, 4, label: "삿 11:4"),
        Accepted("삿2 4", 7, 2, 4, label: "삿 2:4"),
        Accepted("사사기 11 4", 7, 11, 4, label: "사사기 11:4"),
        Accepted("사사기11 4", 7, 11, 4, label: "사사기 11:4"),
        Accepted("이사야 23 3", 23, 23, 3, label: "이사야 23:3"),
        Accepted("계시록 1 1", 66, 1, 1, label: "계시록 1:1"),
        // 두 낱말 이름 — 「요한」까지 함께 지운다
        Accepted("요한 계시록 1 1", 66, 1, 1, label: "요한 계시록 1:1"),
        Accepted("요한 계시록1 1~3", 66, 1, 1, 3, label: "요한 계시록 1:1~3"),
        // 범위 — 구분자는 친 글자, 양옆 공백은 뺀다
        Accepted("삿 11 4-6", 7, 11, 4, 6, label: "삿 11:4-6"),
        Accepted("삿 11 4~6", 7, 11, 4, 6, label: "삿 11:4~6"),
        Accepted("삿 11 4 ~ 6", 7, 11, 4, 6, label: "삿 11:4~6"),
        Accepted("삿 11 4~ 6", 7, 11, 4, 6, label: "삿 11:4~6"),
        Accepted("삿 11 4\u{FF5E}6", 7, 11, 4, 6, label: "삿 11:4\u{FF5E}6"),
        Accepted("시 119 1~50", 19, 119, 1, 50, label: "시 119:1~50"),
        // 끝에 「절」
        Accepted("삿 11 4절", 7, 11, 4, label: "삿 11:4"),
        Accepted("삿 11 4~6절", 7, 11, 4, 6, label: "삿 11:4~6"),
        Accepted("삿 11 4절~6절", 7, 11, 4, 6, label: "삿 11:4~6"),
        // 접힌 범위는 한 절
        Accepted("삿 11 4-4", 7, 11, 4, label: "삿 11:4"),
        // 숫자 앞 0은 읽은 숫자로
        Accepted("삿 11 04", 7, 11, 4, label: "삿 11:4"),
        // 앞 글 — 줄 처음·공백·문장부호 뒤만 된다. 지우는 글에 섞이지 않는다
        Accepted("앞글 삿2 4", 7, 2, 4, trigger: "삿2 4", label: "삿 2:4"),
        Accepted("(삿 11 4", 7, 11, 4, trigger: "삿 11 4", label: "삿 11:4"),
        Accepted("안녕요한 계시록 1 1", 66, 1, 1, trigger: "계시록 1 1", label: "계시록 1:1")
    ]

    @Test("받는 모양 — 책·장·절·끝 절·지울 글자 수·머리말 글", arguments: accepted)
    func accepts(_ expected: Accepted) throws {
        let match = try #require(BibleReferenceParser.matchSuffix(of: expected.tail))
        #expect(match.book == expected.book && match.chapter == expected.chapter)
        #expect(match.verse == expected.verse && match.endVerse == expected.endVerse)
        #expect(match.matchedLength == expected.trigger.count)
        #expect(expected.tail.hasSuffix(expected.trigger), "표 자체 확인")
        #expect(match.prefixLabel == expected.label)
        let name = try #require(BibleReferenceParser.fullName(ofBook: expected.book))
        let verses = expected.endVerse > expected.verse ? "\(expected.verse)-\(expected.endVerse)" : "\(expected.verse)"
        #expect(match.display == "\(name) \(expected.chapter):\(verses)")
    }

    @Test("받지 않는 모양", arguments: [
        "삿 11  4", "삿  11 4",            // 두 칸
        "삿 11,4", "삿 11, 4", "삿 11. 4",  // 쉼표·마침표
        "삿 11장 4",                        // 「절」을 마저 치면 지금 모양으로 된다
        "오늘말씀삿 11 4", "a삿 11 4", "3시 10 20", "5단 2 3", "3행 2 5", "2학 1 3",   // 앞 글자가 문자·숫자
        "A요한 계시록 1 1",
        "삿 11", "삿 11 ", "삿 11 4 ", "11 4", " 11 4", "삿11",   // 치는 도중·이름 없음
        "삿 0 4", "삿 11 0", "삿 11 0~3",
        "삿 11 6-4", "삿 11 6~4절",          // 역순
        "시 119 1~51",                      // 51절
        "삿 1111 4", "삿 11 4000", "전화 010 1234",
        "합 3 2 1", "로또 3 11 23",          // 숫자 셋
        "삿 11 4에", "삿 11 4절에", "수 3 4교",
        "삿\n11 4", "삿 11\n4",
        "삿 11 4~", "삿 11 ~6", "삿 11 4~~6", "삿 11 4절~6",
        "우유 2 3", "아이 3 4"                // 책 이름이 아님
    ])
    func rejects(tail: String) {
        #expect(BibleReferenceParser.matchSuffix(of: tail) == nil)
    }

    @Test("지금 되던 모양은 머리말 글이 없고(= 친 그대로), 두 모양만 보는 함수와 결과가 같다", arguments: [
        "창세기 1장 1절", "창 1:1", "롬12:3", "창1:1~13", "창세기 1장 1절~13절", "요한 계시록 1:1", "1창세기1:1", "a창 1:1"
    ])
    func markedFormsUnchanged(tail: String) throws {
        let match = try #require(BibleReferenceParser.matchSuffix(of: tail))
        #expect(match.prefixLabel == nil)
        #expect(BibleReferenceParser.matchMarkedSuffix(of: tail) == match)
    }

    @Test("두 모양만 보는 함수는 띄어 친 모양을 모른다 — 팩 가져오기 충돌 검사가 쓴다", arguments: accepted.map(\.tail))
    func markedOnlyIgnoresSpacedForm(tail: String) {
        #expect(BibleReferenceParser.matchMarkedSuffix(of: tail) == nil)
    }
}

@MainActor
@Suite("띄어 친 성경 구절 — 칩·머리말·삽입")
struct BibleSpacedReferenceSnippetTests {

    private let matcher = SnippetMatcher(bible: AnyVerseBible(), entries: [])

    @Test("머리말만 다르고 지울 글은 친 원문이다", arguments: BibleSpacedReferenceParserTests.accepted)
    func prefixDiffersFromTrigger(_ expected: BibleSpacedReferenceParserTests.Accepted) throws {
        let hit = try #require(matcher.suggestion(forTail: expected.tail))
        #expect(hit.trigger == expected.trigger)
        #expect(expected.tail.hasSuffix(hit.trigger))
        #expect(hit.prefix == "[\(expected.label)] ")
        #expect(hit.trigger != expected.label, "머리말 글을 지울 글로 쓰면 앞 글이 지워진다")
        #expect(hit.insertedText == "[\(expected.label)] " + hit.body)
    }

    @Test("지금 되던 모양의 머리말은 친 그대로", arguments: ["롬12:3", "삿 11장 4절", "삿 11:4", "요한 계시록 1:1~3"])
    func markedPrefixStaysVerbatim(tail: String) {
        #expect(matcher.suggestion(forTail: tail)?.prefix == "[\(tail)] ")
    }

    @Test("머리말을 끄면 본문만")
    func prefixOff() throws {
        let off = SnippetMatcher(bible: AnyVerseBible(), entries: [], biblePrefix: false)
        let hit = try #require(off.suggestion(forTail: "삿 11 4"))
        #expect(hit.prefix == nil && hit.insertedText == hit.body)
    }

    @Test("비밀번호 칸에서는 뜨지 않는다")
    func secure() {
        #expect(matcher.suggestion(forTail: "삿 11 4", isSecureTextEntry: true) == nil)
        #expect(matcher.suggestion(forTail: "삿 11 4", isSecureTextEntry: false) != nil)
    }

    @Test("치는 도중 칩이 바뀌는 흐름 — 한 글자씩", arguments: [
        ("시 119 105", [19: 119], 176, ["시 119 1": "시편 119:1", "시 119 10": "시편 119:10", "시 119 105": "시편 119:105"]),
        ("삿 11 400", [7: 11], 40, ["삿 11 4": "사사기 11:4", "삿 11 40": "사사기 11:40"])
    ])
    func typingFlow(typed: String, chapter: [Int: Int], verseCount: Int, chips: [String: String]) throws {
        let (book, number) = try #require(chapter.first)
        let bible = CountedBible(verseCounts: ["\(book):\(number)": verseCount])
        let matcher = SnippetMatcher(bible: bible, entries: [])
        for length in 1...typed.count {
            let tail = String(typed.prefix(length))
            #expect(matcher.suggestion(forTail: tail)?.title == chips[tail], "「\(tail)」")
        }
    }

    @Test("없는 절이면 칩이 없다 — 범위가 장 끝을 넘어도")
    func missingVerse() {
        let matcher = SnippetMatcher(bible: CountedBible(verseCounts: ["7:11": 40]), entries: [])
        #expect(matcher.suggestion(forTail: "삿 11 41") == nil)
        #expect(matcher.suggestion(forTail: "삿 11 39-41") == nil)
        #expect(matcher.suggestion(forTail: "삿 11 39-40") != nil)
    }

    // MARK: 앞 글자를 모르는 줄(꼬리 앞이 잘림) — 쌍점 모양과 같이 막지 않는다(2027-01-02 사장님 결정)

    @Test("꼬리가 잘렸어도 맨 앞에서 시작한 띄어 친 모양은 칩과 후보가 뜬다 — 잘리지 않았을 때와 같다",
          arguments: BibleSpacedReferenceParserTests.accepted)
    func truncatedTailStart(_ expected: BibleSpacedReferenceParserTests.Accepted) {
        let chip = matcher.suggestion(forTail: expected.tail, isSecureTextEntry: false, tailIsTruncated: true)
        let list = matcher.candidates(forTail: expected.tail, isSecureTextEntry: false, tailIsTruncated: true)
        #expect(chip?.trigger == expected.trigger)
        #expect(chip == matcher.suggestion(forTail: expected.tail, isSecureTextEntry: false, tailIsTruncated: false))
        #expect(!list.isEmpty)
    }

    @Test("꼬리가 잘렸어도 앞 글자를 아는 자리에서 문자나 숫자가 붙어 있으면 막는다",
          arguments: ["3시 10 20", "5단 2 3", "오늘말씀삿 11 4", "가삿 11 4"])
    func truncatedTailKnownPreviousStillBlocks(tail: String) {
        #expect(matcher.suggestion(forTail: tail, isSecureTextEntry: false, tailIsTruncated: true) == nil)
        #expect(matcher.candidates(forTail: tail, isSecureTextEntry: false, tailIsTruncated: true).isEmpty)
    }

    @Test("예전 두 모양은 꼬리가 잘려도 그대로 뜬다", arguments: ["삿 11:4", "삿 11장 4절", "삿11:4~6", "요한 계시록 1:1"])
    func truncatedTailKeepsMarkedForms(tail: String) {
        let whole = matcher.suggestion(forTail: tail, isSecureTextEntry: false, tailIsTruncated: false)
        #expect(whole?.trigger == tail)
        #expect(matcher.suggestion(forTail: tail, isSecureTextEntry: false, tailIsTruncated: true) == whole)
    }

    /// 조립 지점(`KeyboardViewController.updateSuggestionBar`)과 같은 부름
    private func chip(_ controller: InputController) -> SnippetSuggestion? {
        matcher.suggestion(forTail: controller.textTail, isSecureTextEntry: false, tailIsTruncated: controller.textTailIsTruncated)
    }

    /// 두벌식으로 「삿 11 4」를 친다(숫자는 기호 자판)
    private func typeReference(_ controller: InputController) {
        for key in ["t", "k", "t"] { controller.handle(.character(key)) }
        controller.handle(.space)
        controller.handle(.symbols)
        for event in [KeyEvent.character("1"), .character("1"), .space, .character("4")] { controller.handle(event) }
    }

    @Test("문맥을 못 읽는 호스트의 「오」 리턴 지우기 「삿 11 4」 — 알림 전에는 칩이 뜨고, 문서로 맞추면 「오삿 11 4」라 칩이 없다")
    func returnBackspaceThenReference() {
        let document = RecordingOutput()
        let controller = InputController(output: document)
        for key in ["d", "h"] { controller.handle(.character(key)) }
        controller.handle(.return)
        controller.handle(.backspace)
        typeReference(controller)
        #expect(document.text == "오삿 11 4")
        #expect(controller.textTail == "삿 11 4" && controller.textTailIsTruncated, "전제 — 키보드는 앞 글자를 모른다")
        // 앞 글자를 모른다는 까닭만으로는 막지 않는다 — 쌍점 모양과 같다(사장님이 알고 승인한 오판)
        #expect(chip(controller)?.trigger == "삿 11 4")
        // 호스트가 글 바뀜을 알려 꼬리가 문서로 다시 서면 앞 글자(「오」)를 알아 막는다
        controller.syncWithDocument(documentTail: document.text)
        #expect(chip(controller) == nil)
    }

    @Test("48자를 넘긴 뒤 「삿 11 4」까지 지워 온 줄 — 알림 전에는 칩이 뜨고, 문서로 맞추면 앞에 글이 붙어 있어 칩이 없다")
    func deletedBackFromLongLine() {
        let document = RecordingOutput()
        let controller = InputController(output: document)
        let front = "가나다라마"
        for key in ["r", "k", "s", "k", "e", "k", "f", "k", "a", "k"] { controller.handle(.character(key)) }
        controller.handle(.advance)   // 「마삿」이 「맛…」으로 붙지 않게 조합만 끝낸다
        typeReference(controller)
        for _ in 0..<42 { controller.handle(.character("1")) }
        #expect(document.text.count == 53, "전제 — 앞 다섯 글자가 꼬리에서 밀려났다")
        for _ in 0..<42 { controller.handle(.backspace) }
        #expect(document.text == front + "삿 11 4")
        #expect(controller.textTail == "삿 11 4" && controller.textTailIsTruncated, "전제 — 키보드는 앞 글자를 모른다")
        // 앞 글자를 모른다는 까닭만으로는 막지 않는다(사장님이 알고 승인한 오판 — 책 이름 바로 앞에서 잘린 드문 경우)
        #expect(chip(controller)?.trigger == "삿 11 4")
        controller.syncWithDocument(documentTail: document.text)
        #expect(chip(controller) == nil)
    }

    /// 빈 줄 바로 아래 줄에 글을 쳤다가 지우기로 그 글과 줄바꿈을 지워 빈 줄로 올라간 뒤 친다(SE2 재현의 가장 짧은 차례).
    /// 알림 없는 호스트 — `syncWithDocument`를 부르지 않는다(메모·사파리·글쇠 앱 칸이 그렇다).
    private func upToBlankLine(_ controller: InputController, front: [String]) {
        for key in front { controller.handle(.character(key)) }
        controller.handle(.return)
        controller.handle(.return)
        controller.handle(.symbols)
        for key in ["1", "2"] { controller.handle(.character(key)) }
        for _ in 0..<3 { controller.handle(.backspace) }
        controller.handle(.symbols)   // 한글 자판으로 돌아온다
    }

    @Test("지우기로 빈 줄에 올라간 뒤 「삿 11 4」 — 알림 없는 호스트에서도 칩이 뜬다",
          arguments: [(false, false), (true, false), (false, true), (true, true)])
    func blankLineAfterBackspace(returnKeyIsDefault: Bool, readsContext: Bool) {
        let document: TextOutput & AnyObject = readsContext ? ContextReadingOutput() : RecordingOutput()
        let controller = InputController(output: document)
        controller.returnKeyIsDefault = returnKeyIsDefault
        upToBlankLine(controller, front: ["r", "k", "s", "k", "e", "k"])   // 가나다
        typeReference(controller)
        #expect(Self.text(of: document) == "가나다\n삿 11 4")
        #expect(controller.textTail == "삿 11 4")
        #expect(chip(controller)?.trigger == "삿 11 4")
    }

    @Test("같은 차례에서 앞 글자를 아는 줄은 그대로 막는다 — 「3시 10 20」",
          arguments: [(false, false), (true, false), (false, true), (true, true)])
    func blankLineAfterBackspaceKnownPrevious(returnKeyIsDefault: Bool, readsContext: Bool) {
        let document: TextOutput & AnyObject = readsContext ? ContextReadingOutput() : RecordingOutput()
        let controller = InputController(output: document)
        controller.returnKeyIsDefault = returnKeyIsDefault
        upToBlankLine(controller, front: ["r", "k", "s", "k", "e", "k"])
        controller.handle(.symbols)
        controller.handle(.character("3"))
        controller.handle(.symbols)
        for key in ["t", "l"] { controller.handle(.character(key)) }   // 시
        controller.handle(.space)
        controller.handle(.symbols)
        for event in [KeyEvent.character("1"), .character("0"), .space, .character("2"), .character("0")] { controller.handle(event) }
        #expect(Self.text(of: document) == "가나다\n3시 10 20")
        #expect(chip(controller) == nil)
    }

    private static func text(of output: TextOutput) -> String {
        (output as? RecordingOutput)?.text ?? (output as? ContextReadingOutput)?.text ?? ""
    }

    @Test("새 줄에서 치면 뜬다 — 줄 처음은 아는 자리다")
    func newLineStillWorks() {
        let controller = InputController(output: RecordingOutput())
        for key in ["d", "h"] { controller.handle(.character(key)) }
        controller.handle(.return)
        typeReference(controller)
        #expect(!controller.textTailIsTruncated)
        #expect(chip(controller)?.trigger == "삿 11 4")
    }

    // MARK: 우선순위 — 그대로

    @Test("내 단축어가 먼저, 성경은 둘째 후보")
    func entryFirst() throws {
        let mine = SnippetEntry(trigger: "사 3 4", title: "내 문구", body: "내 본문")
        let matcher = SnippetMatcher(bible: AnyVerseBible(), entries: [mine])
        let chip = try #require(matcher.suggestion(forTail: "사 3 4"))
        #expect(chip.title == "내 문구" && chip.alternativeCount == 1)
        let titles = matcher.candidates(forTail: "사 3 4", isSecureTextEntry: false).map(\.suggestion.title)
        #expect(titles == ["내 문구", "이사야 3:4"])
    }

    @Test("번호 틀이 책 이름인 팩 — 틀이 먼저(공백을 무시해 11번), 그 번호가 없으면 성경")
    func templateFirst() throws {
        let template = PackTemplate(
            patterns: [TemplatePattern(prefix: "시편", suffix: "")], titleFormat: "시편 {n}편",
            items: [PackTemplateItem(n: 11, title: "", body: "팩 본문")])
        let matcher = SnippetMatcher(
            bible: AnyVerseBible(), entries: [],
            templates: PackTemplateMatcher(sources: [.init(id: "psalm", template: template)]))
        let titles = matcher.candidates(forTail: "시편 1 1", isSecureTextEntry: false).map(\.suggestion.title)
        #expect(titles == ["시편 11편", "시편 1:1"])
        #expect(matcher.suggestion(forTail: "시편 1 1")?.title == "시편 11편")
        #expect(matcher.suggestion(forTail: "시편 23 1")?.title == "시편 23:1")
    }

    // MARK: 삽입 — 앞 글을 지우지 않는다

    @Test("칩을 넣으면 친 글만 바뀐다 · 두 번 눌러도 한 번만", arguments: [
        ("앞글 삿2 4", "앞글 [삿 2:4] 본문 7/2/4"),
        ("앞글 삿 11 4", "앞글 [삿 11:4] 본문 7/11/4"),
        ("앞글 삿 11 4절", "앞글 [삿 11:4] 본문 7/11/4"),
        ("앞글 요한 계시록 1 1", "앞글 [요한 계시록 1:1] 본문 66/1/1"),
        ("앞글 삿 11 4 ~ 5", "앞글 [삿 11:4~5] 4 본문 7/11/4\n5 본문 7/11/5")
    ])
    func insertion(typed: String, expected: String) throws {
        let document = RecordingOutput()
        let controller = InputController(output: document)
        document.insertText(typed)
        controller.syncWithDocument(documentTail: typed)
        let chip = try #require(matcher.suggestion(forTail: controller.textTail))
        #expect(controller.insertSnippet(chip))
        #expect(document.text == expected)
        #expect(!controller.insertSnippet(chip), "퇴장 중인 칩을 또 눌러도 아무 일 없다")
        #expect(document.text == expected)
    }
}

/// 문맥은 읽어 주지만 키보드 자신의 편집에 알림(textDidChange)을 보내지 않는 호스트 — SE2의 메모·사파리 칸
@MainActor
private final class ContextReadingOutput: TextOutput {
    private(set) var text = ""
    func insertText(_ inserted: String) { text += inserted }
    func deleteBackward(_ count: Int) { text = String(text.dropLast(count)) }
    var documentContextBeforeInput: String? { text.isEmpty ? nil : text }
}
