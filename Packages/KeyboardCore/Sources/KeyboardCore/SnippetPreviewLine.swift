/// 채움글 본문 한 줄 미리보기 — 툴바 칩·후보 판 줄·채움글 찾기 줄이 같은 식을 쓴다(v1.6.0에 KeyboardUI `SnippetChipTitle`에서 옮김)
public enum SnippetPreviewLine {

    /// 본문에서 글자가 있는 첫 줄 — 빈 줄과 공백뿐인 줄은 건너뛴다. 엑셀에서 온 본문은 줄바꿈이 CRLF(한 글자)라 `"\n"`으로 나누지 않는다
    public static func firstLine(of body: String) -> String {
        guard let first = body.firstIndex(where: { !$0.isWhitespace }) else { return "" }
        let start = body[..<first].lastIndex(where: \.isNewline).map { body.index(after: $0) } ?? body.startIndex
        return String(body[start...].prefix { !$0.isNewline })
    }
}
