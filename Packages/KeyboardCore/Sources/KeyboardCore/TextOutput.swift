/// 문서에 쓰는 최소 인터페이스.
///
/// `UITextDocumentProxy`를 이 뒤에 숨겨 `KeyboardCore`가 UIKit을 모르게 한다.
/// 테스트에서는 기록형 fake로 대체해 delete/insert 시퀀스를 그대로 검증한다.
///
/// 키 이벤트는 메인 스레드에서만 발생하므로 MainActor 격리다.
@MainActor
public protocol TextOutput: AnyObject {
    func insertText(_ text: String)
    func deleteBackward(_ count: Int)
    /// 호스트 문서에 선택 영역이 있나(K4 — `ReplacementGate.allowsReplacement`). **유무만** 낸다 — 선택한 글자는 넘기지 않는다.
    /// 쓰기는 아니지만 치환(지우고 넣기)이 안전한지가 이 값에 달려 있어 쓰기 인터페이스 옆에 둔다. 기본은 없음(시험 fake)
    var hasSelectedText: Bool { get }
    /// 커서 앞 문맥(`UITextDocumentProxy.documentContextBeforeInput`) — **관찰 전용 읽기 둘**: B2-C(⏎⌫ 뒤 첫 칩 복원)가 ⏎ 직전·직후,
    /// ⌫ 직전·직후에 읽고, ⌫ 길게 누르기 단어 단계가 닻·단어 박자마다 읽는다(PDR `backspace-word-acceleration.md` 3-3).
    /// 둘 다 **메모리에서 비교만** 한다 — 로그·파일·네트워크로 내보내지 않는다(보안 규칙).
    /// secure 입력란이거나 모르면 nil. nil은 「빈 문서」의 증거가 아니다(PDR `return-backspace-context.md`). 기본은 nil(시험 fake)
    var documentContextBeforeInput: String? { get }
    /// 커서 앞의 `deleted`를 `inserted`로 바꾼다(v1.6.0, PDR `stale-field-guard.md` 3절) — 추천단어·영어 추천이 쓴다.
    /// 기본 구현은 지금과 같은 「`deleted` 글자 수만큼 지우고 `inserted`를 통째로 넣기」다(시험 문서·고정 기대값이 그대로다).
    /// 실제 출력(`ProxyTextOutput`)은 겹치는 앞부분을 남기고(`ReplacementTrim`) 다른 뒷부분만 지우고 넣는다.
    /// 두 글은 메모리에서 견주기만 한다 — 로그·파일·네트워크로 내보내지 않는다(보안 규칙)
    func replaceBackward(_ deleted: String, with inserted: String)
}

public extension TextOutput {
    var hasSelectedText: Bool { false }
    var documentContextBeforeInput: String? { nil }

    func replaceBackward(_ deleted: String, with inserted: String) {
        deleteBackward(deleted.count)
        insertText(inserted)
    }
}
