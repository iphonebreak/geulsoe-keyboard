import Foundation
import Testing
@testable import HangulEngine

/// 나랏글 소스 보류안의 경계 — 정적 검사와 계수(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 4절 1단계, 안드로이드 `NaratgeulBoundaryTest`).
///
/// (가) 오토마타는 바뀌지 않았다 — 파일 해시는 `AutomatonInvariantTests`가 고정하고, 여기서는 공개 연산 목록을 고정한다.
/// (나) `onContext`·`pendingBackspaceEndsComposition`·`coalescesKeyOutput`을 구현한 제품 코드는 `NaratgeulSource` 하나뿐이다.
/// (다) 나랏글 전용 이벤트(되돌리기·보류·무동작)는 나랏글 소스 밖에서 만들어지지 않는다 — 소스 검사 + 세 자판 무작위 계수 0.
@Suite("나랏글 경계")
struct NaratgeulBoundaryTests {

    /// 저장소 루트 — 이 파일에서 다섯 단계 위(`Packages/HangulEngine/Tests/HangulEngineTests/이 파일`)
    static let repoRoot: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url
    }()

    /// 제품 코드 Swift 파일 — `App/`·`Keyboard/`·`Packages/*/Sources/`(시험·빌드 산출물 제외)
    static func productionSources() -> [URL] {
        let fileManager = FileManager.default
        var roots = [repoRoot.appendingPathComponent("App"), repoRoot.appendingPathComponent("Keyboard")]
        let packages = repoRoot.appendingPathComponent("Packages")
        if let names = try? fileManager.contentsOfDirectory(atPath: packages.path) {
            roots += names.sorted().map { packages.appendingPathComponent($0).appendingPathComponent("Sources") }
        }
        var files: [URL] = []
        for root in roots {
            guard let walker = fileManager.enumerator(at: root, includingPropertiesForKeys: nil,
                                                      options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker where url.pathExtension == "swift" && !url.path.contains("/.build/") {
                files.append(url)
            }
        }
        return files
    }

    static func read(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    @Test("(가) 오토마타 공개 연산 목록이 그대로다")
    func automatonPublicMembersAreUnchanged() {
        let file = Self.repoRoot.appendingPathComponent("Packages/HangulEngine/Sources/HangulEngine/HangulAutomaton.swift")
        let text = Self.read(file)
        let regex = try! NSRegularExpression(pattern: #"^\s*public\s+(?:mutating\s+)?(?:func|var|init|struct)\s*(\w*)"#,
                                             options: .anchorsMatchLines)
        let names = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match -> String in
            let range = Range(match.range(at: 1), in: text)!
            let name = String(text[range])
            return name.isEmpty ? "init" : name
        }
        #expect(names == ["HangulAutomaton", "init", "composingText", "isComposing", "input", "replaceLast",
                          "backspace", "commit", "reset",
                          "AutomatonOutput", "committed", "composing", "deletesBackward", "init"])
    }

    @Test("(나) 문맥 받기·보류 ⌫ 조합 종료·한 키 접기를 구현한 소스는 나랏글 하나다")
    func onlyNaratgeulImplementsNewMembers() {
        let sources = Self.productionSources()
        #expect(sources.count > 100, "제품 코드를 못 찾았다 — \(sources.count)개")
        // 정의와 기본 구현(JamoSource.swift)은 뺀다
        let implementers = { (pattern: String) -> [String] in
            sources.filter { $0.lastPathComponent != "JamoSource.swift" && Self.matches(pattern, in: Self.read($0)) }
                .map(\.lastPathComponent).sorted()
        }
        #expect(implementers(#"func\s+onContext\s*\("#) == ["NaratgeulSource.swift"])
        #expect(implementers(#"var\s+pendingBackspaceEndsComposition\s*:"#) == ["NaratgeulSource.swift"])
        #expect(implementers(#"var\s+coalescesKeyOutput\s*:"#) == ["NaratgeulSource.swift"])
    }

    @Test("(다) 나랏글 전용 이벤트를 만드는 제품 코드는 나랏글 소스뿐이다(정의·소비 자리 제외)")
    func onlyNaratgeulProducesNewEvents() {
        let sources = Self.productionSources()
        // `.ignored`는 다른 열거형(⌫ 반복 결과 등)에도 있어 JamoEvent로 쓰인 꼴만 센다
        let newEvents = #"\.(revertLastJamo|holdChanged)\b|JamoEvent\.ignored\b|\[\s*\.ignored\s*\]"#
        // 정의(JamoSource.swift)와 소비(컨트롤러 — 이벤트를 받아 처리할 뿐 만들지 않는다)는 뺀다
        let allowed: Set<String> = ["NaratgeulSource.swift", "JamoSource.swift", "InputController.swift"]
        let offenders = sources.filter { !allowed.contains($0.lastPathComponent) && Self.matches(newEvents, in: Self.read($0)) }
            .map(\.lastPathComponent)
        #expect(offenders.isEmpty, "\(offenders)")
        // 소비 자리는 받기만 한다 — `[.holdChanged]`처럼 만들어 내보내지 않는다
        let controller = sources.filter { $0.lastPathComponent == "InputController.swift" }
        #expect(controller.count == 1)
        for file in controller {
            #expect(!Self.matches(#"\[\s*\.(revertLastJamo|holdChanged|ignored)"#, in: Self.read(file)), "컨트롤러가 나랏글 이벤트를 만든다")
        }
    }

    @Test("(다) 세 자판 무작위 각 2만 키에서 나랏글 전용 이벤트 0회")
    func otherLayoutsNeverEmitNewEvents() {
        let layouts: [(make: () -> JamoSource, keys: [String])] = [
            ({ DubeolsikSource() }, "qwertyuiopasdfghjklzxcvbnmQWERTOP".map(String.init)),
            ({ CheonjiinSource() }, ["ㅣ", "ㆍ", "ㅡ", "ㄱ", "ㄴ", "ㄷ", "ㅂ", "ㅅ", "ㅈ", "ㅇ"]),
            ({ DanmoeumSource() }, "ㅂㅈㄷㄱㅅㅁㄴㅇㄹㅎㅋㅌㅊㅍㅗㅐㅔㅓㅏㅣㅜㅡ".map(String.init)),
        ]
        let intervals: [TimeInterval] = [0.05, 0.2, 0.5, 0.9, 3.0]
        for (make, keys) in layouts {
            let source = make()
            var automaton = HangulAutomaton()
            var random = SeededRandom(seed: 7)
            var now: TimeInterval = 0
            var counted = 0
            var events = 0
            for _ in 0..<20_000 {
                now += random.pick(intervals)
                // 키 외에 확정·⌫ — ⌫는 오토마타 자모 삭제 + 리셋(컨트롤러와 같은 자리)
                switch random.int(below: 10) {
                case 0:
                    _ = automaton.commit()
                    source.reset()
                case 1:
                    _ = automaton.backspace()
                    source.reset()
                default:
                    source.onContext(JamoContext.of(automaton.composingText))
                    for event in source.accept(key: random.pick(keys), at: now) {
                        events += 1
                        switch event {
                        case .emit(let jamo): _ = automaton.input(jamo)
                        case .replaceLast(let jamo): _ = automaton.replaceLast(jamo)
                        case .pendingChanged: break
                        case .revertLastJamo, .holdChanged, .ignored: counted += 1
                        }
                    }
                }
            }
            #expect(counted == 0, "\(source.identifier)가 나랏글 전용 이벤트를 냈다")
            #expect(events > 10_000, "\(source.identifier) 이벤트 \(events)개 — 키가 자모로 들어가지 않았다")
        }
    }
}
