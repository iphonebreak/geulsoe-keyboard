import Foundation
import Testing
import TadakDomain
@testable import KeyboardCore

// v1.5.0 영어 단어 학습 — 거름망·막는 칸·두 번 확정·확정 지점(PDR `english-word-suggestions.md` 「1.5.0 개정」 B·C·G).
// 규칙은 안드로이드 글쇠 `docs/decisions/english-learning.md` 3·4절과 같다. 사전은 가짜다(번들 정확 조회는 TadakData 시험).

private struct LearningDictionary: WordDictionary {
    let entries: [(key: String, word: String, frequency: UInt32)] = [
        ("hello", "hello", 900), ("help", "help", 950), ("kube", "kube", 10), ("gym", "gym", 400), ("world", "world", 600)
    ]
    func candidates(jamoPrefix: String, limit: Int) -> [WordCandidate] {
        entries.filter { $0.key.hasPrefix(jamoPrefix) }.sorted { $0.frequency > $1.frequency }.prefix(limit)
            .map { WordCandidate(word: $0.word, frequency: $0.frequency) }
    }
    func containsKey(_ key: String) -> Bool { entries.contains { $0.key == key } }
    var isEmpty: Bool { entries.isEmpty }
}

/// 번들 사전을 읽지 못한 상태(파일 없음·깨짐)
private struct EmptyDictionary: WordDictionary {
    var isEmpty: Bool { true }
    func candidates(jamoPrefix: String, limit: Int) -> [WordCandidate] { [] }
    func containsKey(_ key: String) -> Bool { false }
}

private final class MemoryWordRepository: UserWordRepository, @unchecked Sendable {
    var stored: [String: Int]
    private(set) var saveCount = 0
    init(stored: [String: Int] = [:]) { self.stored = stored }
    func load() -> [String: Int] { stored }
    func save(_ counts: [String: Int]) -> Bool {
        saveCount += 1
        stored = counts
        return true
    }
}

// MARK: - 모양 거름망

@Suite("1.5.0 영어 학습 — 모양 거름망")
struct EnglishLearningFilterTests {

    @Test("배우는 run과 학습 키", arguments: [
        ("kubectl", "kubectl"), ("Kubectl", "kubectl"), ("gym", "gym"), ("myth", "myth"),
        ("rock'n'roll", "rock'n'roll"), ("'twas'", "twas"), ("don\u{2019}tcha", "don'tcha"),
        ("abcdefghijklmnopqrst", "abcdefghijklmnopqrst")
    ] as [(String, String)])
    func learns(row: (run: String, key: String)) {
        #expect(EnglishLearningFilter.learningKey(forRun: row.run) == row.key, "\(row.run)")
    }

    @Test("배우지 않는 run", arguments: [
        "ab", "a", "NASA", "ABC", "McKay", "iPhone", "GitHub", "userId", "xkcd", "hmm", "brrr",
        "abcdefghijklmnopqrstu", "'''", "", "caf\u{E9}"
    ])
    func rejects(run: String) {
        #expect(EnglishLearningFilter.learningKey(forRun: run) == nil, "\(run.debugDescription)")
    }
}

// MARK: - 막는 칸

@Suite("1.5.0 학습 막는 칸 — textContentType 원시값")
struct LearningFieldGateTests {

    /// 원시값은 맥 카탈리스트(iOS 18 SDK)에서 `UITextContentType.*.rawValue`를 찍어 확인했다(2026-11-26) — 애플 철자 `honorifix`도 그대로다
    @Test("막는 칸", arguments: [
        "username", "password", "new-password", "one-time-code", "email", "url",
        "name", "honorifix-prefix", "given-name", "additional-name", "family-name", "honorifix-suffix", "nickname",
        "street-address", "address-line1", "address-line2", "address-level1", "address-level2", "address-level1+2",
        "address-level3", "country-name", "postal-code", "location", "tel",
        "cc-number", "cc-name", "cc-given-name", "cc-additional-name", "cc-family-name", "cc-csc",
        "cc-exp", "cc-exp-month", "cc-exp-year", "cc-type"
    ])
    func blocks(contentType: String) {
        #expect(LearningFieldGate.allowsLearning(textContentType: contentType, isEmailOrURLField: false) == false, "\(contentType)")
    }

    @Test("막지 않는 칸", arguments: [nil, "", "organization", "organization-title", "bday", "date-time", "flight-number"] as [String?])
    func allows(contentType: String?) {
        #expect(LearningFieldGate.allowsLearning(textContentType: contentType, isEmailOrURLField: false), "\(String(describing: contentType))")
    }
}

// MARK: - 엔진 — 두 번 확정해야 저장

@MainActor
@Suite("1.5.0 영어 학습 — 엔진")
struct EnglishLearningEngineTests {

    private func engine(_ repository: MemoryWordRepository = MemoryWordRepository(), limit: Int = 400) -> SuggestionEngine {
        SuggestionEngine.english(dictionary: LearningDictionary(), userWordRepository: repository, userWordLimit: limit)
    }

    @Test("1회 확정은 메모리에만 — 저장도 후보도 없다")
    func firstObservationStaysInMemory() {
        let repository = MemoryWordRepository()
        let engine = engine(repository)
        engine.learnLatin(run: "kubectl")
        #expect(repository.saveCount == 0)
        #expect(repository.stored.isEmpty)
        #expect(engine.suggestions(forWord: "kub") == ["kube"])
    }

    @Test("2회째에 횟수 2로 처음 저장, 3회째 3 — 후보는 사전보다 앞")
    func secondObservationPersists() {
        let repository = MemoryWordRepository()
        let engine = engine(repository)
        engine.learnLatin(run: "kubectl")
        engine.learnLatin(run: "Kubectl")
        #expect(repository.stored == ["kubectl": 2])
        #expect(engine.suggestions(forWord: "kub") == ["kubectl", "kube"])
        #expect(engine.suggestions(forWord: "Kub") == ["Kubectl", "Kube"], "입력 모양을 따른다")
        engine.learnLatin(run: "kubectl")
        #expect(repository.stored == ["kubectl": 3])
    }

    @Test("사전에 있는 단어·거름망에 걸린 단어는 세지 않는다")
    func dictionaryAndShapeExcluded() {
        let repository = MemoryWordRepository()
        let engine = engine(repository)
        for _ in 0..<3 {
            engine.learnLatin(run: "hello")
            engine.learnLatin(run: "Hello")
            engine.learnLatin(run: "iPhone")
            engine.learnLatin(run: "ab")
        }
        #expect(repository.saveCount == 0)
    }

    @Test("저장된 단어 자신은 후보에서 뺀다(자기 자신 제외)")
    func selfExcluded() {
        let engine = engine(MemoryWordRepository(stored: ["kubectl": 2, "kubelet": 5]))
        #expect(engine.suggestions(forWord: "kubectl") == [])
        #expect(engine.suggestions(forWord: "kube") == ["kubelet", "kubectl"], "횟수 내림차순, 자기 자신(kube 사전)은 뺀다")
    }

    @Test("메모리 관측 비우기 — 막는 칸에서 1회 + 다른 칸에서 1회 = 저장 0")
    func discardPending() {
        let repository = MemoryWordRepository()
        let engine = engine(repository)
        engine.learnLatin(run: "kubectl")
        engine.discardPendingObservations()
        engine.learnLatin(run: "kubectl")
        #expect(repository.saveCount == 0)
    }

    @Test("메모리 관측 상한 200 — 넘으면 가장 오래된 것부터 버린다")
    func pendingLimit() {
        let repository = MemoryWordRepository()
        let engine = engine(repository)
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        let words: [String] = (0..<201).map { (index: Int) -> String in
            "zeta" + String(letters[index / 26]) + String(letters[index % 26])
        }
        #expect(Set(words).count == 201)
        for word in words { engine.learnLatin(run: word) }
        engine.learnLatin(run: words[0])
        #expect(repository.saveCount == 0, "가장 오래된 관측은 버려져 다시 1회째다")
        engine.learnLatin(run: words[200])
        #expect(repository.stored == [words[200]: 2])
    }

    @Test("상한 — 횟수가 가장 적은 것부터 버린다. 새 단어가 가장 적으면 새 단어가 빠진다(한글·안드로이드와 같은 규칙)")
    func storedLimitEvictsLowest() {
        let repository = MemoryWordRepository(stored: ["kubelet": 9, "zebra": 3])
        let engine = engine(repository, limit: 2)
        engine.learnLatin(run: "kubectl")
        engine.learnLatin(run: "kubectl")
        #expect(repository.stored == ["kubelet": 9, "zebra": 3])
    }

    @Test("상한 — 횟수가 같으면 새 단어 말고 옛 단어를, 옛 단어끼리는 키 순으로 버린다(저장 형식이 들어온 순서를 모른다)")
    func storedLimitTieKeepsNewWord() {
        let repository = MemoryWordRepository(stored: ["kubelet": 9, "zebra": 2, "yodel": 2])
        let engine = engine(repository, limit: 3)
        engine.learnLatin(run: "kubectl")
        engine.learnLatin(run: "kubectl")
        #expect(repository.stored == ["kubelet": 9, "zebra": 2, "kubectl": 2])
    }

    @Test("사전을 읽지 못했으면 배우지 않는다 — 막혀야 할 때 열리지 않게")
    func emptyDictionaryLearnsNothing() {
        let repository = MemoryWordRepository()
        let engine = SuggestionEngine.english(dictionary: EmptyDictionary(), userWordRepository: repository)
        for _ in 0..<3 { engine.learnLatin(run: "hello") }
        #expect(repository.stored.isEmpty)
        #expect(!engine.isLatinLearningCandidate(run: "hello"))
    }

    @Test("배울 후보인가 — 거름망과 사전을 먼저 본다(조립 지점이 그 뒤에만 초기화 토큰을 읽는다)")
    func learningCandidate() {
        let engine = engine()
        #expect(engine.isLatinLearningCandidate(run: "kubectl"))
        #expect(engine.isLatinLearningCandidate(run: "Kubectl"))
        #expect(!engine.isLatinLearningCandidate(run: "hello"))
        #expect(!engine.isLatinLearningCandidate(run: "NASA"))
        #expect(!engine.isLatinLearningCandidate(run: "ab"))
        let hangul = SuggestionEngine(dictionary: LearningDictionary(), userWordRepository: nil)
        #expect(!hangul.isLatinLearningCandidate(run: "kubectl"))
    }

    @Test("한글 learn(word:)은 영어 엔진에서 여전히 아무 것도 하지 않는다")
    func hangulLearnIsNoOp() {
        let repository = MemoryWordRepository()
        let engine = engine(repository)
        for _ in 0..<3 { engine.learn(word: "kubectl") }
        #expect(repository.saveCount == 0)
    }

    @Test("한글 엔진의 learnLatin은 아무 것도 하지 않는다")
    func hangulEngineIgnoresLatin() {
        let repository = MemoryWordRepository()
        let hangul = SuggestionEngine(dictionary: LearningDictionary(), userWordRepository: repository)
        for _ in 0..<3 { hangul.learnLatin(run: "kubectl") }
        #expect(repository.saveCount == 0)
    }
}

// MARK: - InputController — 확정 지점

@MainActor
@Suite("1.5.0 영어 학습 — 확정 지점")
struct EnglishLearningCommitTests {

    private func english() -> (RecordingOutput, InputController, Box) {
        let output = RecordingOutput()
        let controller = InputController(output: output, startsInHangul: false)
        let box = Box()
        controller.onLatinWordCommitted = { box.latin.append($0) }
        controller.onWordCommitted = { box.hangul.append($0) }
        return (output, controller, box)
    }

    final class Box {
        var latin: [String] = []
        var hangul: [String] = []
    }

    private func type(_ text: String, _ controller: InputController) {
        for character in text {
            controller.handle(character == " " ? .space : .character(String(character)))
        }
    }

    @Test("스페이스로 확정 — 원본 run 그대로")
    func spaceCommits() {
        let (_, controller, box) = english()
        type("say Kubectl ", controller)
        #expect(box.latin == ["say", "Kubectl"])
        #expect(box.hangul.isEmpty)
    }

    @Test("리턴 — 기본 리턴만 확정, 제출형(검색·이동·보내기)은 0")
    func returnKinds() {
        let (_, controller, box) = english()
        controller.returnKeyIsDefault = false
        type("kubectl", controller)
        controller.handle(.return)
        #expect(box.latin.isEmpty)
        controller.returnKeyIsDefault = true
        type("kubelet", controller)
        controller.handle(.return)
        #expect(box.latin == ["kubelet"])
    }

    @Test("영어 후보 탭 뒤 첫 스페이스는 0")
    func candidateTap() {
        let (_, controller, box) = english()
        type("hel", controller)
        #expect(controller.completeLatinWord("hello", expectingRun: "hel"))
        controller.handle(.space)
        #expect(box.latin.isEmpty)
    }

    @Test("붙여넣기 뒤 첫 구분자까지 0 — 이어 친 글자도")
    func pastedText() {
        let (_, controller, box) = english()
        controller.insertProvidedText("kube")
        type("ctl ", controller)
        #expect(box.latin.isEmpty)
        type("next ", controller)
        #expect(box.latin == ["next"])
    }

    @Test("문서에서 세운 꼬리 끝 영어 run — 첫 공백 0, 다음 단어는 1")
    func syncedTail() {
        let (_, controller, box) = english()
        controller.syncWithDocument(documentTail: "hi kubectl")
        controller.handle(.space)
        #expect(box.latin.isEmpty)
        type("next ", controller)
        #expect(box.latin == ["next"])
    }

    @Test("문서 꼬리가 공백으로 끝나면 막지 않는다")
    func syncedTailEndingWithSpace() {
        let (_, controller, box) = english()
        controller.syncWithDocument(documentTail: "hi ")
        type("kubectl ", controller)
        #expect(box.latin == ["kubectl"])
    }

    @Test("한글 동작 불변 — 바깥 영어 run 뒤에 친 한글 단어는 한글 학습 1")
    func hangulAfterSyncedLatin() {
        let output = RecordingOutput()
        let controller = InputController(output: output)
        var hangul: [String] = []
        var latin: [String] = []
        controller.onWordCommitted = { hangul.append($0) }
        controller.onLatinWordCommitted = { latin.append($0) }
        controller.syncWithDocument(documentTail: "abc")
        for key in ["r", "k", "s", "k"] { controller.handle(.character(key)) }
        controller.handle(.space)
        #expect(hangul == ["가나"])
        #expect(latin.isEmpty)
    }

    @Test("한글 run이 끝에 있으면 영어 콜백 없음")
    func hangulTailHasNoLatin() {
        let output = RecordingOutput()
        let controller = InputController(output: output)
        var latin: [String] = []
        controller.onLatinWordCommitted = { latin.append($0) }
        for key in ["r", "k", "s", "k"] { controller.handle(.character(key)) }
        controller.handle(.space)
        #expect(latin.isEmpty)
    }
}

// MARK: - 공백 지우기·메아리 (리뷰 반영 2026-11-26)

@MainActor
@Suite("1.5.0 학습 — 공백 ⌫ 공백 · 호스트 메아리")
struct LearningSeparatorUndoTests {

    final class Box {
        var latin: [String] = []
        var hangul: [String] = []
    }

    private func controller(hangul: Bool = false) -> (RecordingOutput, InputController, Box) {
        let output = RecordingOutput()
        let controller = InputController(output: output, startsInHangul: hangul)
        let box = Box()
        controller.onLatinWordCommitted = { box.latin.append($0) }
        controller.onWordCommitted = { box.hangul.append($0) }
        return (output, controller, box)
    }

    private func type(_ text: String, _ controller: InputController, echo output: RecordingOutput? = nil) {
        for character in text {
            switch character {
            case " ": controller.handle(.space)
            case "⌫": controller.handle(.backspace)
            default: controller.handle(.character(String(character)))
            }
            if let output { controller.syncWithDocument(documentTail: output.text) }
        }
    }

    @Test("직접 친 단어 — 공백 ⌫ 공백은 한 번만 확정한다(두 번 확정 규칙이 한 번 치기로 깨지지 않게)")
    func typedWordCountsOnce() {
        let (_, controller, box) = controller()
        type("kubectl ⌫ ", controller)
        #expect(box.latin == ["kubectl"])
    }

    @Test("붙여넣은 단어 — 공백 ⌫ 공백으로 막음이 풀리지 않는다")
    func pastedWordStaysBlocked() {
        let (_, controller, box) = controller()
        controller.insertProvidedText("kubeadmin")
        type(" ⌫ ", controller)
        #expect(box.latin.isEmpty)
    }

    @Test("문서에서 세운 바깥 단어도 같다")
    func syncedWordStaysBlocked() {
        let (_, controller, box) = controller()
        controller.syncWithDocument(documentTail: "hi kubeadmin")
        type(" ⌫ ", controller)
        #expect(box.latin.isEmpty)
    }

    @Test("공백을 지우고 글자를 이어 치면 바뀐 단어로 확정한다")
    func editedWordCommitsAgain() {
        let (_, controller, box) = controller()
        type("kubectl ⌫s ", controller)
        #expect(box.latin == ["kubectl", "kubectls"])
    }

    @Test("한글도 같다 — 붙여넣은 단어는 공백 ⌫ 공백으로 학습되지 않고, 친 단어는 한 번만")
    func hangulSameRule() {
        let (_, pasted, pastedBox) = controller(hangul: true)
        pasted.insertProvidedText("비밀단어")
        type(" ⌫ ", pasted)
        #expect(pastedBox.hangul.isEmpty)
        let (_, typed, typedBox) = controller(hangul: true)
        type("rksk ⌫ ", typed)   // 두벌식 「가나」
        #expect(typedBox.hangul == ["가나"])
    }

    @Test("문서를 안 바꾸는 키(시프트)가 끼어도 되살리고, 글자를 치고 지운 뒤면 되살리지 않는다")
    func memoryLivesWhileDocumentUnchanged() {
        let (_, shifted, shiftedBox) = controller()
        type("kubectl ", shifted)
        shifted.handle(.shift)
        shifted.handle(.shift)
        type("⌫ ", shifted)
        #expect(shiftedBox.latin == ["kubectl"])
        // 글자를 치고 지우면 문서 변경 번호가 바뀐다 — 사용자가 다시 확정한 것으로 본다(두 번째 관측)
        let (_, edited, editedBox) = controller()
        type("kubectl x⌫⌫ ", edited)
        #expect(editedBox.latin == ["kubectl", "kubectl"])
    }

    @Test("메아리 — 글자마다 같은 문맥을 보내는 호스트에서도 배운다")
    func echoEveryKey() {
        let (output, controller, box) = controller()
        type("kubectl ", controller, echo: output)
        #expect(box.latin == ["kubectl"])
    }

    @Test("⌫ 메아리 호스트 — 철자를 고친 단어도 배운다")
    func backspaceEcho() {
        let (output, controller, box) = controller()
        type("kubectx", controller)
        controller.handle(.backspace)
        controller.syncWithDocument(documentTail: output.text)
        type("l ", controller)
        #expect(box.latin == ["kubectl"])
    }

    @Test("메아리는 막음을 풀지도 새로 걸지도 않는다 — 붙여넣기·후보 탭 뒤 막음이 그대로")
    func echoKeepsFlags() {
        let (output, pasted, pastedBox) = controller()
        pasted.insertProvidedText("kube")
        type("ctl ", pasted, echo: output)
        #expect(pastedBox.latin.isEmpty)
        let (tapOutput, tapped, tappedBox) = controller()
        type("kub", tapped)
        #expect(tapped.completeLatinWord("kubectl", expectingRun: "kub"))
        tapped.syncWithDocument(documentTail: tapOutput.text)
        tapped.handle(.space)
        #expect(tappedBox.latin.isEmpty)
    }

    @Test("메아리가 아닌 문맥(꼬리와 다름)은 여전히 막는다")
    func nonEchoStillBlocks() {
        let (_, controller, box) = controller()
        type("ab", controller)
        controller.syncWithDocument(documentTail: "zz kubectl")
        controller.handle(.space)
        #expect(box.latin.isEmpty)
    }
}

@Suite("1.5.0 영어 학습 — 입력란 게이트")
struct EnglishLearningGateTests {

    private static let plain = EnglishFieldTraits.default

    @Test("일반 칸 ∧ 설정 켬이면 배운다")
    func plainField() {
        #expect(EnglishLearningGate.allows(field: Self.plain, textContentType: nil, settingEnabled: true))
    }

    @Test("한글 학습도 이메일·URL 칸(키보드 종류)에서는 막는다 — 처리방침 문구와 같게(사장님 결정: 이메일·URL 칸은 한글·영어 모두)")
    func hangulEmailOrURLField() {
        #expect(!LearningFieldGate.allowsLearning(textContentType: nil, isEmailOrURLField: true))
        #expect(LearningFieldGate.allowsLearning(textContentType: nil, isEmailOrURLField: false))
        #expect(!LearningFieldGate.allowsLearning(textContentType: "name", isEmailOrURLField: false))
    }

    @Test("설정 끔·막는 칸·영어 추천을 끄는 칸이면 0")
    func blocked() {
        #expect(!EnglishLearningGate.allows(field: Self.plain, textContentType: nil, settingEnabled: false))
        #expect(!EnglishLearningGate.allows(field: Self.plain, textContentType: "username", settingEnabled: true))
        let traits: [EnglishFieldTraits] = [
            EnglishFieldTraits(isEmailOrURL: true, isASCIICapable: false, isSecure: false, autocorrectionDisabled: false),
            EnglishFieldTraits(isEmailOrURL: false, isASCIICapable: true, isSecure: false, autocorrectionDisabled: false),
            EnglishFieldTraits(isEmailOrURL: false, isASCIICapable: false, isSecure: true, autocorrectionDisabled: false),
            EnglishFieldTraits(isEmailOrURL: false, isASCIICapable: false, isSecure: false, autocorrectionDisabled: true)
        ]
        for field in traits {
            #expect(!EnglishLearningGate.allows(field: field, textContentType: nil, settingEnabled: true), "\(field)")
        }
    }
}
