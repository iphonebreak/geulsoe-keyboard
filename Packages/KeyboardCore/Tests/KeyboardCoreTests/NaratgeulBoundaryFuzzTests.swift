import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// **나랏글 보류 중 경계 무작위 시험**(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 4절 2단계 — 안드로이드 `NaratgeulBoundaryFuzzTest`를 옮겼다).
///
/// 키 생성은 `ThreeLayoutControllerGoldenTests`의 분포를 **복사**해(그 파일은 고정 기대값이라 고치지 않는다) 나랏글용으로 바꿨다 —
/// 획·쌍 가중, 보류를 세우는 키 묶음, 그리고 보류 글자(조합 밖에 떠 있는 자음)가 있을 때 경계 이벤트 비율을 올렸다:
/// 추천단어 완성 · 채움글 넣기 · 이모지 칩(지금 단어 바꾸기) · 키보드가 넣는 글 · 외부 커서 이동 · 한/영 · 기호 자판 · sync(nil) ·
/// 조합 확정 · 메아리 sync.
///
/// 키마다 단언: ① 꼬리 = 커서 앞 문서 끝 ② 보류 글자는 조합 중에만 있고 꼬리 끝에 있다
/// ③ 글자 키 하나의 연산 = 지우기 ≤ 1 · 넣기 ≤ 1, 지우기는 **직전 조합 글자 수 그대로**(확정된 글자를 지우지 않는다)
/// ④ 문서를 쓰지 않는 경계 전후 문서 동일 ⑤ 문서를 쓰는 경계는 「커서 앞 − 지운 글 + 넣은 글 + 커서 뒤」와 같다(보류 자음도 지금 단어에 든다).
///
/// iOS에는 조합 영역이 없다(지우고 다시 넣는다) — 안드로이드의 「조합 중 deleteBefore 0」·「페이지가 본 중간 상태」는
/// ③(직전 조합 글자 수만 지움 · 연산 2개 이하)으로 옮겼다. 외부 커서 이동은 조립 지점처럼 새 문맥으로 sync한다 — 새 커서 앞이
/// 우리 조합 글자로 끝나는 자리(우연 일치)면, 그 자리가 지금 치던 같은 줄의 앞쪽일 때 조합을 끊는다(v1.5.0 — `CursorMoveEchoTests`).
/// 다른 줄·반복 글 같은 자리는 메아리와 구별하지 못해 잇는다(알려진 한계). 시험은 실제로 옮긴 것을 알므로 끊은 수와 이은 수를 세고
/// 끊는 쪽을 실제로 밟았는지 본다. ⑥ 커서를 옮기지 않은 메아리 sync는 조합 여부를 바꾸지 않는다.
@MainActor
@Suite("나랏글 보류 중 경계 무작위")
struct NaratgeulBoundaryFuzzTests {

    enum Boundary: CaseIterable, CustomStringConvertible {
        case completeWord, insertSnippet, emojiChip, providedText
        case cursorMove, toggleLanguage, symbols, syncNil, commitComposition, echoSync

        var writesDocument: Bool {
            switch self {
            case .completeWord, .insertSnippet, .emojiChip, .providedText: true
            case .cursorMove, .toggleLanguage, .symbols, .syncNil, .commitComposition, .echoSync: false
            }
        }

        var description: String {
            switch self {
            case .completeWord: "완성"
            case .insertSnippet: "채움글"
            case .emojiChip: "이모지칩"
            case .providedText: "넣는글"
            case .cursorMove: "커서이동"
            case .toggleLanguage: "한영"
            case .symbols: "기호"
            case .syncNil: "sync(nil)"
            case .commitComposition: "확정"
            case .echoSync: "메아리"
            }
        }
    }

    static let seeds = 300
    static let steps = 150
    static let historyLimit = 8
    static let minPendingBoundariesPerSeed = 5
    static let intervals: [TimeInterval] = [0.05, 0.1, 0.2, 0.32, 0.5, 0.9, 0.9, 3.0, 13.0]
    static let completion = "단어"
    static let snippetBody = "본문"
    static let emoji = "🚗"
    static let provided = "붙임"

    /// 보류를 세우는 키 묶음 — 받침 뒤 겹받침 후보 자음(ㄴ+ㅅ·ㅇ, ㄹ+ㄱ·ㅁ·ㅅ·ㄴ·ㅇ, ㄱ+ㅅ, ㅂ+ㅅ), 쌍·획으로 바꾼 보류도(안드로이드와 같은 목록)
    static let pendingRecipes: [[String]] = [
        "ㅇ ㅏㅓ ㄴ ㅅ", "ㅇ ㅏㅓ ㄴ ㅇ", "ㄱ ㅏㅓ ㄹ ㄱ", "ㄴ 획 ㅏㅓ ㄹ ㅁ", "ㅇ ㅗㅜ ㄹ ㅅ", "ㅇ 획 ㅏㅓ ㄹ ㄴ", "ㅅ ㅣ ㄹ ㅇ",
        "ㄱ ㅏㅓ ㄱ ㅅ", "ㄱ ㅏㅓ ㅁ 획 ㅅ", "ㄴ ㅏㅓ ㄹ ㅅ 쌍", "ㅇ ㅏㅓ ㄴ ㅅ 획 획", "ㄴ ㅏㅓ ㄹ ㄱ 쌍",
    ].map { $0.split(separator: " ").map(String.init) }

    /// 글자 키 12개 + 획 4·쌍 3 더 + ㄴ·ㄹ·ㅁ·ㅅ·ㅇ 받침 자음 더 — 보류가 자주 서게(안드로이드와 같은 가중)
    static let letterDistribution: [String] = NaratgeulSource.letterKeys
        + Array(repeating: NaratgeulSource.keyStroke, count: 4)
        + Array(repeating: NaratgeulSource.keyDouble, count: 3)
        + ["ㄴ", "ㄹ", "ㅁ", "ㅅ", "ㅇ"]

    /// 한 시드의 실행 상태
    final class Clock {
        var now: TimeInterval = 0
    }

    @MainActor
    final class Run {
        let seed: Int
        let clock: Clock
        let document = CursorDocument()
        let source = NaratgeulSource()
        let controller: InputController
        var history: [String] = []
        var scheduled: [String] = []
        var pendingBoundaries = 0
        var letterKeys = 0
        var coincidentResets = 0
        var coincidentMisses = 0

        init(seed: Int) {
            self.seed = seed
            let clock = Clock()
            self.clock = clock
            controller = InputController(output: document, hangulSource: source, clock: { clock.now })
        }

        func remember(_ step: String) {
            history.append(step)
            if history.count > NaratgeulBoundaryFuzzTests.historyLimit { history.removeFirst() }
        }

        func context(_ step: Int) -> String { "시드 \(seed) 단계 \(step) — 최근 \(history)" }

        /// 문서 전체의 커서 앞
        var beforeCursor: String { document.textBeforeCursor(limit: Int.max) }
        var afterCursor: String { String(document.characters[document.cursor...]) }
        /// 지금 조합 글자 수 — 오토마타는 음절 하나만 조합하므로 1 + 보류 글자 수
        var composingLength: Int { controller.isComposing ? 1 + source.pendingText.count : 0 }

        func resync() {
            controller.syncWithDocument(documentTail: document.textBeforeCursor())
        }
    }

    static func boundary(_ run: Run, _ random: inout SplitMix64) -> Boundary {
        // 보류 중 경계가 드물지 않게 — 단어 바꾸기 셋(완성·채움글·이모지)을 앞 순위로
        let roll = random.int(below: 100)
        if !run.source.pendingText.isEmpty { run.pendingBoundaries += 1 }
        switch roll {
        case ..<16: return .completeWord
        case ..<32: return .insertSnippet
        case ..<44: return .emojiChip
        case ..<52: return .providedText
        case ..<62: return .cursorMove
        case ..<70: return .toggleLanguage
        case ..<78: return .symbols
        case ..<85: return .syncNil
        case ..<93: return .commitComposition
        default: return .echoSync
        }
    }

    /// 경계 하나 — 기대 문서를 돌려준다(거절이면 문서 그대로)
    static func apply(_ boundary: Boundary, _ run: Run, _ random: inout SplitMix64) -> String {
        let controller = run.controller
        let before = run.document.text
        let beforeCursor = run.beforeCursor
        let afterCursor = run.afterCursor
        // 단어 바꾸기는 커서 자리에서 일어난다(외부 커서 이동 뒤에는 문서 중간) — 「커서 앞 − 지운 글 + 넣은 글 + 커서 뒤」
        func replaced(_ removed: String, _ inserted: String) -> String {
            guard beforeCursor.hasSuffix(removed) else { return "<커서 앞이 지울 글 '\(removed)'로 끝나지 않는다>" }
            return String(beforeCursor.dropLast(removed.count)) + inserted + afterCursor
        }
        switch boundary {
        case .completeWord:
            let current = controller.currentWord
            return controller.completeWord(completion, expectingRun: current) ? replaced(current, completion) : before
        case .insertSnippet:
            let trigger = String(controller.textTail.suffix(1 + random.int(below: 2)))
            let suggestion = SnippetSuggestion(trigger: trigger, title: "제목", body: snippetBody)
            return controller.insertSnippet(suggestion) ? replaced(trigger, snippetBody) : before
        case .emojiChip:
            let current = controller.currentWord
            return controller.replaceCurrentWord(current, with: emoji) ? replaced(current, emoji) : before
        case .providedText:
            controller.insertProvidedText(provided)
            return replaced("", provided)
        case .cursorMove:
            let target = random.int(below: run.document.characters.count + 1)
            let composing = run.composingLength
            let composingText = String(beforeCursor.suffix(composing))
            let moved = target != run.document.cursor && composing > 0
            run.document.moveCursor(to: target)
            // 우연 일치(실제로 다른 자리 ∧ 조합 중 ∧ 새 커서 앞 문맥이 조합 글로 끝남) — 시험은 옮긴 것을 안다. 끊으면 고친 결함, 이으면 알려진 한계
            let coincident = moved && run.document.textBeforeCursor().hasSuffix(composingText)
            run.resync()
            if coincident {
                if controller.isComposing { run.coincidentMisses += 1 } else { run.coincidentResets += 1 }
            }
        case .toggleLanguage: controller.handle(.toggleLanguage)
        case .symbols: controller.handle(.symbols)
        case .syncNil: controller.syncWithDocument(documentTail: nil)
        case .commitComposition: controller.commitComposition()
        case .echoSync:
            // ⑥ 우리 편집의 메아리는 조합을 끊지 않는다 — 커서 이동 판정이 메아리를 잘못 버리면 여기서 걸린다
            let wasComposing = controller.isComposing
            run.resync()
            #expect(controller.isComposing == wasComposing, "시드 \(run.seed) 메아리 sync가 조합을 끊었다 (최근 \(run.history))")
        }
        return before
    }

    /// 글자 키 하나 — 영어·기호 자판에 있으면 한글로 돌아와서 친다(다른 자판 글자가 되지 않게)
    static func typeLetter(_ key: String, _ run: Run, step: Int) {
        let controller = run.controller
        for _ in 0..<3 where controller.mode != .hangul { controller.handle(.toggleLanguage) }
        #expect(controller.mode == .hangul, "\(run.context(step)): 한글 자판으로 돌아오지 못했다")
        let mark = run.document.operations.count
        let overDeletes = run.document.overDeletes
        let composingBefore = run.composingLength
        controller.handle(.character(key))
        run.letterKeys += 1
        let ops = run.document.operations[mark...]
        let deletes = ops.compactMap { if case .delete(let count) = $0 { count } else { nil } }
        let inserts = ops.filter { if case .insert = $0 { true } else { false } }.count
        let context = "\(run.context(step)) 키 \(key)"
        #expect(deletes.count <= 1 && inserts <= 1, "\(context): 글자 키 하나가 연산 \(Array(ops))을 냈다")
        #expect(deletes.allSatisfy { $0 == composingBefore }, "\(context): 직전 조합 \(composingBefore)자가 아닌 \(deletes)를 지웠다")
        #expect(run.document.overDeletes == overDeletes, "\(context): 글자 키가 문서 처음 너머를 지웠다")
    }

    /// 한 단계 — 원본 생성기의 분포에 나랏글 키·경계를 얹었다
    static func step(_ run: Run, _ random: inout SplitMix64, step: Int) {
        let controller = run.controller
        run.clock.now += random.pick(intervals)
        let pending = !run.source.pendingText.isEmpty
        let roll = random.int(below: 100)
        let mark = run.document.operations.count
        let documentBefore = run.document.text
        var letter: String?
        var boundary: Boundary?
        if pending && roll < 50 {
            // 보류 중이면 절반은 경계 — 「보류 + 경계」 조합을 자주 밟는다
            boundary = Self.boundary(run, &random)
        } else if !run.scheduled.isEmpty {
            // 묶음은 끝까지 친다(중간에 ⌫·공백이 끼면 보류가 서지 않는다)
            letter = run.scheduled.removeFirst()
        } else {
            switch roll {
            case ..<8: controller.handle(.backspace)
            case ..<12: controller.handle(.space)
            case ..<14: controller.handle(.return)
            case ..<16: controller.handle(.character(random.pick(["1", ".", ",", "😀"])))
            case ..<18: controller.handle(.shift)
            case ..<26: boundary = Self.boundary(run, &random)
            case ..<46:
                // 보류를 세우는 묶음 — 무작위 글자만으로는 보류가 드물다
                run.scheduled = random.pick(pendingRecipes)
                letter = run.scheduled.removeFirst()
            default: letter = random.pick(letterDistribution)
            }
        }
        if let letter { typeLetter(letter, run, step: step) }
        var expectedDocument: String?
        if let boundary {
            expectedDocument = apply(boundary, run, &random)
            if !boundary.writesDocument {
                #expect(run.document.text == documentBefore, "\(run.context(step)): 문서를 쓰지 않는 경계 \(boundary)가 문서를 바꿨다")
            }
        }
        if let letter {
            run.remember(letter)
        } else if let boundary {
            run.remember("\(boundary)" + (pending ? "(보류)" : ""))
        } else {
            run.remember("기타 \(run.document.operations.count - mark)연산")
        }
        let context = run.context(step)
        if let expectedDocument, let boundary {
            #expect(run.document.text == expectedDocument, "\(context): 경계 \(boundary) 뒤 문서")
        }
        #expect(run.document.textBeforeCursor().hasSuffix(controller.textTail),
                "\(context): 꼬리가 커서 앞 문서 끝과 어긋났다 — 이번 연산 \(Array(run.document.operations[mark...]))")
        if !run.source.pendingText.isEmpty {
            #expect(controller.isComposing, "\(context): 조합이 없는데 보류 글자가 남았다")
            #expect(controller.textTail.hasSuffix(run.source.pendingText), "\(context): 보류 글자가 꼬리 끝에 없다")
        }
    }

    @Test("보류 중 경계를 섞은 무작위 열에서 꼬리·연산·문서 불변식이 지켜진다")
    func boundaryInvariantsHold() {
        var pendingBoundaries = 0
        var letterKeys = 0
        var coincidentResets = 0
        var coincidentMisses = 0
        for seed in 1...Self.seeds {
            var random = SplitMix64(seed: UInt64(seed) &* 7919 &+ UInt64("NARATGEUL".count))
            let run = Run(seed: seed)
            for index in 0..<Self.steps { Self.step(run, &random, step: index) }
            pendingBoundaries += run.pendingBoundaries
            letterKeys += run.letterKeys
            coincidentResets += run.coincidentResets
            coincidentMisses += run.coincidentMisses
        }
        // 시험이 겨냥한 경로를 실제로 밟았는가 — 보류 중 경계가 시드당 평균 여러 번, 조합을 끊는 우연 일치 이동도 한 번 이상
        // (알려진 한계로 잇는 이동은 개수를 요구하지 않는다 — 한계 목록은 `InputController.isCursorMove` 주석)
        #expect(pendingBoundaries >= Self.seeds * Self.minPendingBoundariesPerSeed, "보류 중 경계 \(pendingBoundaries)번 — 너무 적다")
        #expect(letterKeys >= Self.seeds * Self.steps / 2, "글자 키 \(letterKeys)번")
        #expect(coincidentResets >= 1, "조합을 끊는 우연 일치 커서 이동 \(coincidentResets)번 — 그 경로를 밟지 않았다 (한계로 이은 이동 \(coincidentMisses)번)")
    }
}
