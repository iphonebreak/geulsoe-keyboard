import XCTest

/// 실기 시험의 **공통 시작 단계 — 글쇠를 한글 자판으로 맞춘다** (v1.6.0).
///
/// 글쇠는 마지막으로 한영 키로 고른 언어로 뜬다(`docs/v1.6.0/design-reviews/last-language.md`). 그래서 앞선 시험이나 사람이
/// 영어로 바꿔 두었으면 「글쇠는 한글로 뜬다」에 기대는 시험이 엉뚱한 글자를 친다. 글쇠를 올린 **직후** 한 번 부른다.
///
/// 한영 키의 접근성 이름은 언어와 무관하게 늘 「한영 전환」이라 **글자 키**를 본다 — 영어 자판에만 `q`(시프트면 `Q`)가 있다.
/// 두벌식·천지인·단모음·나랏글 어느 것이든 맞다. 글자 자판이 아니면(숫자 패드·기호) 아무것도 하지 않는다.
///
/// ★ 한영 키를 누르면 그 등장의 일반 붙여넣기 칩이 내려간다 — 칩을 보는 시험(`PasteChipCaptureTests`·`PasteProbeTests`)은
/// 언어에 기대지 않으므로 부르지 않는다.
extension XCTestCase {

    /// - Parameter tapLanguageKey: 한영 키를 누르는 법 — 시험마다 키를 치는 길(요소·좌표)이 달라 부르는 쪽이 준다
    /// - Returns: 영어여서 한글로 바꿨으면 참
    /// - Throws: 한영 키를 눌렀는데도 영어 자판이 남아 있으면 — 이어 가면 원인이 다른 곳의 실패로 보인다
    @discardableResult
    func startInHangul(keyboard: XCUIApplication, tapLanguageKey: () -> Void) throws -> Bool {
        guard keyboard.exists else { return false }
        let englishKey = keyboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'q' OR label == 'Q'")).firstMatch
        guard englishKey.exists else { return false }
        tapLanguageKey()
        let deadline = Date().addingTimeInterval(3)
        while englishKey.exists, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        guard !englishKey.exists else { throw HangulStartError.stillEnglish }
        return true
    }
}

enum HangulStartError: LocalizedError {
    case stillEnglish

    var errorDescription: String? {
        "시작 단계 실패 — 글쇠가 영어 자판으로 떠서 한영 키를 눌렀는데 한글 자판으로 바뀌지 않았다"
    }
}
