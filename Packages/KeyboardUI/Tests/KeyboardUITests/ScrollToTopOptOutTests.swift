import Foundation
import Testing

/// 키보드 안의 **모든** 스크롤 뷰가 '맨 위로' 장치를 끄는지 지킨다(`ScrollToTopOptOut`).
///
/// 하나라도 빠지면 시스템이 키보드 창 위쪽에 탭 인식기를 다시 붙여, 툴바 맨 위를 한 번 누른 뒤로 위쪽 버튼이 모두 안 눌린다.
/// UIKit 쪽은 macOS 시험이 컴파일하지 않으므로 **소스**를 읽는다 — 새 스크롤 뷰를 더하며 수식어를 빠뜨리면 여기서 실패한다.
struct ScrollToTopOptOutTests {

    private static let modifier = ".optsOutOfScrollToTop()"

    private static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// 키보드가 그리는 화면이 있는 곳 — KeyboardUI와 조립 지점
    private static func keyboardSources() throws -> [(name: String, code: String)] {
        let folders = [packageRoot.appendingPathComponent("Sources/KeyboardUI"),
                       packageRoot.appendingPathComponent("../../Keyboard").standardizedFileURL]
        return try folders.flatMap { folder in
            try FileManager.default.subpathsOfDirectory(atPath: folder.path)
                .filter { $0.hasSuffix(".swift") }
                .map { path in
                    let text = try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
                    return (path, withoutLineComments(text))
                }
        }
    }

    private static func withoutLineComments(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? String(line) }
            .joined(separator: "\n")
    }

    /// `ScrollView`를 만드는 자리마다 내용 클로저(중괄호 안)를 잘라 낸다. `ScrollViewReader`는 스크롤 뷰가 아니라 뺀다
    private static func scrollContents(in code: String) -> [String] {
        code.matches(of: /\bScrollView\s*(?:\([^{}]*\))?\s*\{/).map { block(in: code, from: $0.range.upperBound) }
    }

    /// 여는 중괄호 바로 뒤부터 짝이 맞는 닫는 중괄호 앞까지
    private static func block(in code: String, from start: String.Index) -> String {
        var depth = 1
        let body = code[start...].prefix { character in
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            return depth > 0
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `opening`(여는 중괄호로 끝나는 글)이 여는 묶음의 속
    private static func block(opening: String, in code: String) throws -> String {
        block(in: code, from: try #require(code.range(of: opening), "\(opening)").upperBound)
    }

    @Test("스크롤 뷰마다 내용의 맨 끝에 '맨 위로' 끄기가 걸려 있다")
    func everyScrollViewOptsOut() throws {
        var found = 0
        // 채움글 찾기·구절 찾기의 긴 목록은 스크롤 뷰가 이 부품 안에 하나 있다
        let longList = try #require(try Self.keyboardSources().first { $0.name == "LongRowList.swift" })
        #expect(Self.scrollContents(in: longList.code).count == 1)
        for (name, code) in try Self.keyboardSources() {
            let contents = Self.scrollContents(in: code)
            // 위 식이 못 읽는 모양으로 만들면(내용을 인자로 넘기기 등) 조용히 지나치지 않고 여기서 걸린다
            #expect(contents.count == code.matches(of: /\bScrollView\b/).count, "\(name)")
            #expect(contents.allSatisfy { $0.hasSuffix(Self.modifier) }, "\(name)")
            #expect(contents.count == code.components(separatedBy: Self.modifier).count - 1, "\(name)")
            found += contents.count
        }
        #expect(found >= 8)
    }

    /// iOS 쪽 코드는 macOS 시험이 컴파일하지 않아 돌려 볼 수 없다 — 끄는 줄과, 거기까지 이어지는 줄을 소스로 본다
    @Test("수식어가 iOS에서 끄는 뷰를 넣고, 그 뷰가 창에 붙을 때 '맨 위로'를 끈다")
    func optOutTurnsScrollToTopOff() throws {
        let (_, code) = try #require(try Self.keyboardSources().first { $0.name == "ScrollToTopOptOut.swift" })

        let modifier = try Self.block(opening: "func optsOutOfScrollToTop() -> some View {", in: code)
        let iOSBranch = try #require(modifier.components(separatedBy: "#else").first)
        #expect(iOSBranch.hasPrefix("#if os(iOS)"))
        #expect(try Self.block(opening: "background {", in: iOSBranch).hasPrefix("ScrollToTopOptOut()"))
        #expect(code.contains("func makeUIView(context: Context) -> ScrollToTopOptOutView { ScrollToTopOptOutView() }"))

        // 창에 붙을 때가 꼭 필요한 쪽이다 — 부모에 붙을 때만 보면 스크롤 뷰가 아직 위에 없을 수 있다
        let movedToWindow = try Self.block(opening: "override func didMoveToWindow() {", in: code)
        #expect(movedToWindow.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                == ["super.didMoveToWindow()", "turnOff()"])

        let turnOff = try Self.block(opening: "private func turnOff() {", in: code)
        #expect(try Self.block(opening: "if let scrollView = view as? UIScrollView {", in: turnOff)
            .hasPrefix("scrollView.scrollsToTop = false"))
        #expect(code.components(separatedBy: "scrollsToTop =").count == 2, "값을 정하는 줄은 하나뿐이다")
    }

    @Test("속에 스크롤 뷰가 든 다른 화면 요소는 쓰지 않는다 — 수식어를 걸 자리가 없다")
    func noHiddenScrollViews() throws {
        for (name, code) in try Self.keyboardSources() {
            #expect(code.matches(of: /\b(?:List|Form|TextEditor)\s*[({]/).isEmpty, "\(name)")
            // UIKit은 만들거나(`(`) 물려받을 때(`: `)만 본다 — `as? UIScrollView`처럼 찾기만 하는 것은 괜찮다
            #expect(code.matches(of: /\b(?:UIScrollView|UITableView|UICollectionView|UITextView)\(|: (?:UIScrollView|UITableView|UICollectionView|UITextView)\b/).isEmpty, "\(name)")
        }
    }
}
