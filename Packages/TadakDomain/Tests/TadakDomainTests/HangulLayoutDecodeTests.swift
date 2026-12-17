import Foundation
import Testing
@testable import TadakDomain

/// 자판 저장값 디코드 방어(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 3-4절, 결정 D3).
///
/// 예전에는 `activeHangulLayout`·`enabledHangulLayouts`에 모르는 값이 있으면 디코딩이 throw했고, 조립 지점의 `try?`가
/// **설정 전체를 기본값으로** 돌렸다(채움글·도구 순서·테마 등 전부). 나랏글을 고른 사용자가 진입점을 뺀 판으로 업데이트되면
/// 이 길을 탄다. 이제 모르는 값이면 **그 필드만** 기본값이고, 배열은 모르는 원소만 버린다.
/// 「모르는 값」 시험은 앞으로도 생기지 않을 `sebeolsik` 등으로 한다(나랏글은 진입점 단계부터 아는 값이다 — 아래 마지막 시험).
@Suite("자판 저장값 — 모르는 값에도 설정이 살아남는다")
struct HangulLayoutDecodeTests {

    /// 기본값과 다른 값을 고루 넣은 설정 — 모르는 자판 값 하나 때문에 이것들이 날아가지 않아야 한다
    private static let customized: KeyboardSettings = {
        var settings = KeyboardSettings.default
        settings.enabledHangulLayouts = [.dubeolsik, .cheonjiin]
        settings.activeHangulLayout = .cheonjiin
        settings.keyboardHeightScale = 1.1
        settings.cheonjiinTimeout = 1.2
        settings.showsKeyPreview = false
        settings.numberRowEnabled = true
        settings.snippetsEnabled = false
        settings.disabledSnippetPacks = ["greetings"]
        settings.toolOrder = [.clipboard, .emoji, .bibleSearch, .snippetSearch, .oneHanded, .cursorLeft, .cursorRight, .dismiss]
        settings.disabledTools = [.clipboard]
        settings.hapticEnabled = true
        settings.hapticIntensity = 0.4
        settings.appearance = .dark
        settings.selectedThemeID = "forest"
        return settings
    }()

    /// 저장 JSON의 한 키만 바꿔 다시 읽는다(앱이 쓴 JSON에 다른 판의 값이 들어 있는 상황)
    private func decode(_ settings: KeyboardSettings, replacing key: String, with value: Any) throws -> KeyboardSettings {
        let data = try JSONEncoder().encode(settings)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object[key] = value
        return try JSONDecoder().decode(KeyboardSettings.self, from: JSONSerialization.data(withJSONObject: object))
    }

    @Test("모르는 활성 자판 값은 그 필드만 두벌식이 되고 나머지 설정은 그대로다", arguments: ["sebeolsik", "", "DUBEOLSIK"])
    func unknownActiveLayout(stored: String) throws {
        let decoded = try decode(Self.customized, replacing: "activeHangulLayout", with: stored)
        var expected = Self.customized
        expected.activeHangulLayout = .dubeolsik
        #expect(decoded == expected)
    }

    @Test("켜 둔 자판 목록은 모르는 원소만 버리고 순서를 지킨다")
    func unknownEnabledElements() throws {
        let decoded = try decode(Self.customized, replacing: "enabledHangulLayouts",
                                 with: ["danmoeum", "sebeolsik", "cheonjiin", "dubeolsik"])
        var expected = Self.customized
        expected.enabledHangulLayouts = [.danmoeum, .cheonjiin, .dubeolsik]
        #expect(decoded == expected)
    }

    @Test("목록의 원소가 전부 모르는 값이면 빈 목록 — 다른 설정은 그대로")
    func allUnknownEnabledElements() throws {
        let decoded = try decode(Self.customized, replacing: "enabledHangulLayouts", with: ["sebeolsik"])
        var expected = Self.customized
        expected.enabledHangulLayouts = []
        #expect(decoded == expected)
    }

    @Test("모양이 틀린 값(숫자·문자열 하나)도 그 필드만 기본값이다")
    func malformedValues() throws {
        let active = try decode(Self.customized, replacing: "activeHangulLayout", with: 3)
        var expectedActive = Self.customized
        expectedActive.activeHangulLayout = KeyboardSettings.default.activeHangulLayout
        #expect(active == expectedActive)

        let enabled = try decode(Self.customized, replacing: "enabledHangulLayouts", with: "cheonjiin")
        var expectedEnabled = Self.customized
        expectedEnabled.enabledHangulLayouts = KeyboardSettings.default.enabledHangulLayouts
        #expect(enabled == expectedEnabled)

        let mixed = try decode(Self.customized, replacing: "enabledHangulLayouts", with: ["cheonjiin", 7])
        #expect(mixed == expectedEnabled, "원소 타입이 틀리면 목록 전체를 기본값으로")
    }

    @Test("모든 자판 값이 왕복한다 — 저장 문자열은 원시값 그대로", arguments: HangulLayout.allCases)
    func roundTrip(layout: HangulLayout) throws {
        var settings = Self.customized
        settings.activeHangulLayout = layout
        settings.enabledHangulLayouts = HangulLayout.allCases
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(KeyboardSettings.self, from: data) == settings)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["activeHangulLayout"] as? String == layout.rawValue)
        #expect(object["enabledHangulLayouts"] as? [String] == HangulLayout.allCases.map(\.rawValue))
    }

    @Test("키가 없는 옛 저장분은 기본값 — 예전 동작 그대로")
    func missingKeys() throws {
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data("{}".utf8))
        #expect(decoded.activeHangulLayout == .dubeolsik)
        #expect(decoded.enabledHangulLayouts == [.dubeolsik])
    }

    @Test("나랏글은 아는 값 — 원시값 naratgeul로 저장하고 그대로 읽는다, 이름은 '나랏글'")
    func naratgeulRoundTrip() throws {
        #expect(HangulLayout.naratgeul.rawValue == "naratgeul")
        #expect(HangulLayout.naratgeul.displayName == "나랏글")
        #expect(HangulLayout.allCases.last == .naratgeul, "설정 화면 고르기 칸의 마지막")
        var settings = Self.customized
        settings.activeHangulLayout = .naratgeul
        settings.enabledHangulLayouts = [.naratgeul, .dubeolsik]
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}
