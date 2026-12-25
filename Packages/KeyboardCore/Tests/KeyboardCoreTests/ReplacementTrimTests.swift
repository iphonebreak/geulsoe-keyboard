import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// 겹치는 앞부분 남기기(v1.6.0, PDR `docs/v1.6.0/design-reviews/stale-field-guard.md` 3절·4-8절).
/// 시험 문자열만 다룬다(사용자 입력이 아니다).
@MainActor
@Suite("겹치는 앞부분 남기기")
struct ReplacementTrimTests {

    // MARK: - 계산

    @Test("모두 같으면 지우지도 넣지도 않는다")
    func identical() {
        #expect(ReplacementTrim.plan(deleting: "자동차", inserting: "자동차")
                == .init(deleteCount: 0, deletedSuffix: "", insertion: ""))
    }

    @Test("뒤에 덧붙는 낱말은 덧붙은 글자만 넣는다")
    func appendOnly() {
        #expect(ReplacementTrim.plan(deleting: "자동차", inserting: "자동차를")
                == .init(deleteCount: 0, deletedSuffix: "", insertion: "를"))
    }

    @Test("조합 중 끝 글자만 다르면 한 글자만 지운다")
    func composingTail() {
        #expect(ReplacementTrim.plan(deleting: "안녕핫", inserting: "안녕하세요")
                == .init(deleteCount: 1, deletedSuffix: "핫", insertion: "하세요"))
        #expect(ReplacementTrim.plan(deleting: "자동ㅊ", inserting: "자동차를")
                == .init(deleteCount: 1, deletedSuffix: "ㅊ", insertion: "차를"))
    }

    @Test("하나도 안 같으면 통째로 바꾼다")
    func nothingShared() {
        #expect(ReplacementTrim.plan(deleting: "자동차", inserting: "🚗 자동차")
                == .init(deleteCount: 3, deletedSuffix: "자동차", insertion: "🚗 자동차"))
    }

    @Test("이모지와 결합 글자는 글자째로 같을 때만 남긴다")
    func graphemeBoundary() {
        // 피부색이 붙으면 다른 글자다
        #expect(ReplacementTrim.plan(deleting: "좋아👍", inserting: "좋아👍🏽")
                == .init(deleteCount: 1, deletedSuffix: "👍", insertion: "👍🏽"))
        // 가족 이모지(ZWJ) 앞의 같은 사람 이모지는 남지 않는다
        #expect(ReplacementTrim.plan(deleting: "👨", inserting: "👨‍👩‍👧")
                == .init(deleteCount: 1, deletedSuffix: "👨", insertion: "👨‍👩‍👧"))
        // 국기 둘 — 앞 국기는 남는다
        #expect(ReplacementTrim.plan(deleting: "🇰🇷🇯🇵", inserting: "🇰🇷🇺🇸")
                == .init(deleteCount: 1, deletedSuffix: "🇯🇵", insertion: "🇺🇸"))
        // 결합 악센트
        #expect(ReplacementTrim.plan(deleting: "cafe", inserting: "café")
                == .init(deleteCount: 1, deletedSuffix: "e", insertion: "é"))
    }

    @Test("빈 글")
    func emptyStrings() {
        #expect(ReplacementTrim.plan(deleting: "", inserting: "") == .init(deleteCount: 0, deletedSuffix: "", insertion: ""))
        #expect(ReplacementTrim.plan(deleting: "", inserting: "를") == .init(deleteCount: 0, deletedSuffix: "", insertion: "를"))
        #expect(ReplacementTrim.plan(deleting: "를", inserting: "") == .init(deleteCount: 1, deletedSuffix: "를", insertion: ""))
    }

    // MARK: - 지울 글 미리 보기

    @Test("추천단어가 지울 글은 겹친 앞부분을 뺀 뒤의 글이다 — 보통 없다")
    func plannedWordDeletion() {
        let document = CursorDocument()
        let controller = InputController(output: document)
        for key in "wkehdck" { controller.handle(.character(String(key))) }   // 자동차
        #expect(controller.plannedDeletion(for: .word("자동차를", typedRun: "자동차")) == nil)
        #expect(controller.plannedDeletion(for: .word("자전거", typedRun: "자동차")) == "동차")
        #expect(controller.plannedDeletion(for: .emoji(sourceWord: "자동차", text: "🚗 자동차")) == "자동차")
        #expect(controller.plannedDeletion(for: .snippet(SnippetSuggestion(trigger: "동차", title: "t", body: "b"))) == "동차")
        // 꼬리에 없는 단축어·선택 영역이 있으면 거절될 치환이라 nil
        #expect(controller.plannedDeletion(for: .snippet(SnippetSuggestion(trigger: "없음", title: "t", body: "b"))) == nil)
        document.hasSelectedText = true
        #expect(controller.plannedDeletion(for: .word("자전거", typedRun: "자동차")) == nil)
    }

    @Test("조합 중인 끝 자음은 지울 글로 남는다")
    func plannedComposingDeletion() {
        let controller = InputController(output: CursorDocument())
        for key in "wkehdc" { controller.handle(.character(String(key))) }   // 자동ㅊ
        #expect(controller.plannedDeletion(for: .word("자동차를", typedRun: "자동ㅊ")) == "ㅊ")
    }

    @Test("추천단어 탭은 실제 출력에서 덧붙은 글자만 넣는다 — 앞 글을 깎지 않는다")
    func completeWordKeepsPrefix() {
        let document = TrimmingDocument()
        let controller = InputController(output: document)
        for key in "wkehdck" { controller.handle(.character(String(key))) }   // 자동차
        let before = document.base.operations.count
        #expect(controller.completeWord("자동차를", expectingRun: "자동차"))
        #expect(Array(document.base.operations.dropFirst(before)) == [.insert("를")])
        #expect(document.base.text == "자동차를")
    }

    @Test("영어 추천도 겹친 앞부분을 남긴다")
    func latinKeepsPrefix() {
        let document = TrimmingDocument()
        let controller = InputController(output: document, startsInHangul: false)
        for key in "hel" { controller.handle(.character(String(key))) }
        let before = document.base.operations.count
        #expect(controller.completeLatinWord("hello", expectingRun: "hel"))
        #expect(Array(document.base.operations.dropFirst(before)) == [.insert("lo")])
        #expect(document.base.text == "hello")
    }

    // MARK: - 무작위 키 900벌

    /// 같은 무작위 키를 '통째로 바꾸는 문서'와 '앞부분을 남기는 문서'에 넣어 마지막 글·커서·컨트롤러 상태가 같은지 본다
    @Test("무작위 키 900벌 — 통째로 바꾸기와 앞부분 남기기의 마지막 글과 커서가 같다")
    func randomEquivalence() {
        var replacements = 0
        for layout in ["DUBEOLSIK", "CHEONJIIN", "DANMOEUM"] {
            for seed in 1...300 {
                let full = Self.run(layout: layout, seed: seed, document: CursorDocument())
                let trimmed = TrimmingDocument()
                let kept = Self.run(layout: layout, seed: seed, document: trimmed)
                replacements += kept.replacements
                #expect(full.document.text == trimmed.base.text, "\(layout) 시드 \(seed) 글")
                #expect(full.document.cursor == trimmed.base.cursor, "\(layout) 시드 \(seed) 커서")
                #expect(full.state == kept.state, "\(layout) 시드 \(seed) 상태")
            }
        }
        #expect(replacements > 900, "추천단어 치환이 충분히 나와야 한다 — \(replacements)")
    }

    private static func keys(for layout: String) -> [String] {
        switch layout {
        case "CHEONJIIN": ["ㅣ", "ㆍ", "ㅡ", "ㄱ", "ㄴ", "ㄷ", "ㅂ", "ㅅ", "ㅈ", "ㅇ"]
        case "DANMOEUM": "ㅂㅈㄷㄱㅅㅁㄴㅇㄹㅎㅋㅌㅊㅍㅗㅐㅔㅓㅏㅣㅜㅡ".map(String.init)
        default: "qwertyuiopasdfghjklzxcvbnmQWERTOP".map(String.init)
        }
    }

    private static func source(for layout: String) -> JamoSource {
        switch layout {
        case "CHEONJIIN": CheonjiinSource()
        case "DANMOEUM": DanmoeumSource()
        default: DubeolsikSource()
        }
    }

    private static func run<Document: TextOutput>(layout: String, seed: Int, document: Document)
        -> (document: Document, state: String, replacements: Int) {
        var random = SplitMix64(seed: UInt64(seed) &* 104_729 &+ UInt64(layout.count))
        var now: TimeInterval = 0
        let controller = InputController(output: document, hangulSource: source(for: layout), clock: { now })
        var replacements = 0
        let suffixes = ["", "를", "는", "에서", "하세요", "가"]
        for _ in 0..<120 {
            now += random.pick([0.05, 0.2, 0.5, 0.9, 3.0])
            let roll = random.int(below: 100)
            switch roll {
            case ..<8: controller.handle(.backspace)
            case ..<13: controller.handle(.space)
            case ..<15: controller.handle(.return)
            case ..<17: controller.handle(.toggleLanguage)
            case ..<19: controller.handle(.shift)
            case ..<21: controller.syncWithDocument(documentTail: document.documentContextBeforeInput)
            case ..<35:
                // 추천단어 — 지금 단어(조합 포함)에 무엇을 덧붙이거나 앞을 바꾼 후보
                let word = controller.currentWord
                let candidate = random.int(below: 3) == 0 ? String(word.prefix(random.int(below: word.count + 1))) + "자전거"
                    : word + random.pick(suffixes)
                if controller.completeWord(candidate, expectingRun: word) { replacements += 1 }
            case ..<42:
                if let run = controller.currentLatinWord {
                    let candidate = random.int(below: 2) == 0 ? run + "ing" : String(run.prefix(1)) + "xyz"
                    if controller.completeLatinWord(candidate, expectingRun: run) { replacements += 1 }
                } else {
                    controller.handle(.character(random.pick(["a", "b", "e", "l", "o"])))
                }
            default: controller.handle(.character(random.pick(keys(for: layout))))
            }
        }
        let state = [controller.textTail, String(controller.isComposing), String(describing: controller.mode),
                     String(controller.documentRevision), controller.currentWord].joined(separator: "\u{1}")
        return (document, state, replacements)
    }
}

/// `CursorDocument`를 감싸 추천단어 치환만 실제 출력처럼 겹치는 앞부분을 남긴다(`CursorDocument`는 고정 기대값이 걸려 있어 고치지 않는다)
@MainActor
final class TrimmingDocument: TextOutput {
    let base = CursorDocument()

    var hasSelectedText: Bool { base.hasSelectedText }
    var documentContextBeforeInput: String? { base.documentContextBeforeInput }

    func insertText(_ text: String) { base.insertText(text) }
    func deleteBackward(_ count: Int) { base.deleteBackward(count) }

    func replaceBackward(_ deleted: String, with inserted: String) {
        let plan = ReplacementTrim.plan(deleting: deleted, inserting: inserted)
        if plan.deleteCount > 0 { base.deleteBackward(plan.deleteCount) }
        if !plan.insertion.isEmpty { base.insertText(plan.insertion) }
    }
}
