import Testing
import TadakDomain
import KeyboardCore
@testable import KeyboardUI

/// 나랏글 키캡 — VoiceOver 이름과 확대 미리보기 대상(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 1-5절).
///
/// 미리보기 규칙은 「기능 면이면 없음」에서 「(문자 면 ∨ 글자 이벤트) ∧ 스페이스 아님」으로 넓혔다 — 획추가·쌍자음이 기능 면이면서
/// 글자 이벤트를 내는 첫 키라서다. 기존 자판에는 그런 키가 없어 대상이 옛 규칙과 같아야 한다(아래 전수 시험이 지킨다).
@Suite("나랏글 키캡 — 낭독 이름과 미리보기")
struct NaratgeulKeyCapTests {

    private var keys: [LayoutDefinition.Key] { LayoutDefinition.naratgeul.rows.flatMap { $0 } }

    private func key(_ id: String) throws -> LayoutDefinition.Key {
        try #require(keys.first { $0.id == id }, "키 \(id)가 없다")
    }

    @Test("두 글자 모음은 「아, 어」·「오, 우」, 쉼표는 「쉼표」, 획추가·쌍자음·자모는 라벨 그대로", arguments: [
        ("ng-ㅏㅓ", "아, 어"),
        ("ng-ㅗㅜ", "오, 우"),
        ("ng-comma", "쉼표"),
        ("ng-획", "획추가"),
        ("ng-쌍", "쌍자음"),
        ("ng-ㄱ", "ㄱ"),
        ("ng-ㅡ", "ㅡ"),
    ])
    func spokenNames(id: String, name: String) throws {
        let key = try key(id)
        #expect(KeyCapAccessibility.name(for: key, label: key.label) == name)
    }

    @Test("기능 키 이름은 다른 자판과 같다 — 지우기·스페이스·리턴·기호·다음 키보드·한영 전환")
    func functionKeyNames() throws {
        let expected = ["backspace": "지우기", "space": "스페이스", "return": "리턴", "symbols": "기호",
                        "globe": "다음 키보드", "language": "한영 전환"]
        for (id, name) in expected {
            let key = try key(id)
            #expect(KeyCapAccessibility.name(for: key, label: key.label) == name, "\(id)")
        }
    }

    @Test("힌트·대체 동작이 없다")
    func noHintNoAction() {
        for key in keys {
            #expect(KeyCapAccessibility.hint(for: key) == nil, "\(key.id) 힌트")
            #expect(KeyCapAccessibility.alternateAction(for: key) == nil, "\(key.id) 대체 동작")
        }
    }

    @Test("다른 자판의 같은 글자 키는 이름이 바뀌지 않는다 — 이름표는 나랏글 키 id로만 찾는다")
    func otherLayoutsUnchanged() {
        for layout in [LayoutDefinition.dubeolsik, .cheonjiin, .danmoeum, .qwerty, .symbols] {
            for key in layout.rows.flatMap({ $0 }) {
                guard case .character = key.event else { continue }
                #expect(KeyCapAccessibility.name(for: key, label: key.label) == key.label, "\(key.id)")
            }
        }
    }

    @Test("미리보기 대상 — 글자 키 12개(획추가·쌍자음 포함) + 쉼표, 스페이스·⌫·⏎·기호·지구본·한영은 아님")
    func naratgeulPreviewTargets() {
        let previewable = Set(keys.filter(KeyCapPreviewRule.isPreviewable).map(\.id))
        #expect(previewable == [
            "ng-ㄱ", "ng-ㄴ", "ng-ㅏㅓ", "ng-ㄹ", "ng-ㅁ", "ng-ㅗㅜ", "ng-ㅅ", "ng-ㅇ", "ng-ㅣ",
            "ng-획", "ng-ㅡ", "ng-쌍", "ng-comma",
        ])
        let globeless = LayoutDefinition.naratgeul.removingGlobe().rows.flatMap { $0 }
        #expect(globeless.filter(KeyCapPreviewRule.isPreviewable).count == 13, "지구본을 빼도 대상은 같다")
    }

    /// 옛 규칙 — `!key.isFunctionKey && key.event != .space`(1.4.0까지 `KeyCapView` 안에 있던 식)
    private func oldRule(_ key: LayoutDefinition.Key) -> Bool { !key.isFunctionKey && key.event != .space }

    @Test("기존 자판 전부 — 미리보기 대상이 옛 규칙과 같다(모드·자판·숫자 줄·지구본·합치기·문장부호·길게 누르기·돌아갈 언어 전 조합)")
    func existingLayoutsKeepPreviewTargets() {
        let modes: [InputMode] = [.hangul, .english, .symbols, .symbolsAlternate]
            + (0..<LayoutDefinition.keypadPageCount).map { InputMode.keypadPad(page: $0) }
            + [.numberPad(.plain), .numberPad(.decimal), .numberPad(.phone)]
        let punctuations: [PunctuationKeySpec] = [.standard, .email, .url, .twitter]
        var checked = 0
        var mismatches: [String] = []
        for mode in modes {
            for hangul in HangulLayout.allCases where hangul != .naratgeul {   // 나랏글은 위 시험이 따로 본다
                for numberRow in [false, true] {
                    for globe in [true, false] {
                        for merge in [false, true] {
                            for punctuation in punctuations {
                                for longPress in [false, true] {
                                    for letterMode in [InputMode.hangul, .english] {
                                        let layout = LayoutDefinition.layout(
                                            for: mode, hangulLayout: hangul, numberRow: numberRow, inputModeSwitchKey: globe,
                                            punctuation: punctuation, longPressSymbols: longPress, letterMode: letterMode,
                                            mergesGlobeIntoLanguageKey: merge)
                                        for key in layout.rows.flatMap({ $0 }) {
                                            checked += 1
                                            if KeyCapPreviewRule.isPreviewable(key) != oldRule(key) {
                                                mismatches.append("\(mode) \(hangul) \(key.id)")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(checked > 100_000, "전수 범위가 너무 좁다 — \(checked)키")
        #expect(mismatches.isEmpty, "옛 규칙과 다른 키 \(mismatches.count)개: \(mismatches.prefix(5))")
    }
}
