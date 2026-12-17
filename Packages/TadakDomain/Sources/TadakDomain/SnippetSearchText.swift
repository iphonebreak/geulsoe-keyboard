/// 채움글 찾기 도구의 화면·VoiceOver 문구 **한 곳**(PDR `docs/v1.6.0/design-reviews/snippet-search-tool.md` 4-4·4-5절, `BibleSearchText` 선례).
/// 도구 이름은 `ToolbarTool.snippetSearch.displayName`, 닫기 막대의 읽는 말은 `BibleSearchText.backToKeyboardLabel`(다른 판과 같다).
public enum SnippetSearchText {

    // MARK: 안내 판

    /// 낱말은 있는데 걸린 것이 없다
    public static func notFoundLines(query: String) -> [String] { ["찾은 채움글이 없어요", "찾는 말: \(query)"] }
    /// 채움글 사용이 꺼져 있다
    public static let featureOffLines = ["채움글이 꺼져 있어요", "글쇠 앱 툴바 탭의 채움글에서 켜 주세요"]
    /// 채움글은 켜졌는데 넣을 글이 하나도 없다
    public static let emptyLines = ["채움글이 없어요", "글쇠 앱 툴바 탭의 채움글에서 추가해 주세요"]
    /// 안내 판이 열릴 때 읽는 문장
    public static func spokenNotice(_ lines: [String]) -> String { lines.joined(separator: ", ") }
    public static let back = "돌아가기"

    // MARK: 고르기 줄

    public static let allName = "전체"
    public static let titlesName = "단축어, 제목"
    public static let bodiesName = "내용"
    public static func chip(name: String, count: Int) -> String { "\(name)(\(count))" }
    /// 줄 맨 앞의 찾은 말
    public static func quoted(_ query: String) -> String { "'\(query)'" }
    public static let resultsFilterLabel = "찾은 곳 고르기"
    public static let browseFilterLabel = "묶음 고르기"
    public static let filterHint = "위아래로 쓸어서 바꿔요"
    /// 고르기 값·판이 열릴 때의 알림 — 「사랑, 357개」
    public static func spokenCount(name: String, count: Int) -> String { "\(name), \(count)개" }

    /// 다시 찾기 칩 — 「'죄인'으로 찾기(82)」
    public static func narrowChip(word: String, count: Int) -> String { "\(quoted(word))\(particle(after: word)) 찾기(\(count))" }
    public static func narrowSpoken(word: String, count: Int) -> String { "\(word)\(particle(after: word)) 찾기, \(count)개" }

    /// 받침이 없거나 ㄹ이면 '로', 있으면 '으로'. 한글 음절로 끝나지 않으면 읽는 법을 몰라 '(으)로'
    private static func particle(after word: String) -> String {
        guard let last = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else { return "(으)로" }
        let finalConsonant = (last.value - 0xAC00) % 28
        let rieul: UInt32 = 8
        return finalConsonant == 0 || finalConsonant == rieul ? "로" : "으로"
    }

    // MARK: 줄

    /// 번호형 이름표 — 「찬송가 239」
    public static func numberBadge(origin: String, number: Int) -> String { "\(origin) \(number)" }
    /// 훑어보기 이름표 — 다음에는 바로 칠 수 있게 첫 단축어를 보인다
    public static func triggerBadge(_ trigger: String) -> String { "단축어 \(trigger)" }
    /// 단축어에서 걸렸는데 제목에는 그 말이 없을 때의 둘째 줄 앞부분
    public static let triggerLinePrefix = "단축어: "
    public static func rowLabel(title: String, badge: String?) -> String {
        ["채움글 \(title)", badge, "붙여넣기"].compactMap { $0 }.joined(separator: ", ")
    }
}
