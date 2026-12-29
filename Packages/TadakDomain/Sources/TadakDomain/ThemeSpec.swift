import Foundation

/// 테마 하나의 정의. **데이터 주도** — 새 테마 추가는 번들 JSON에 항목을 더하는 일이지
/// 코드 변경이 아니다.
///
/// 모든 테마는 라이트/다크 팔레트를 쌍으로 가진다. 호스트 앱이 다크 모드면 `dark`,
/// 라이트 모드면 `light`가 자동 적용된다. "항상 어두운 테마"는 두 팔레트를 모두
/// 다크 계열로 정의하는 식으로 만든다 — 스위치가 아니라 데이터로 표현한다.
public struct ThemeSpec: Codable, Equatable, Sendable, Identifiable {

    public var id: String
    public var displayName: String
    public var light: Palette
    public var dark: Palette
    public var keyCornerRadius: Double

    /// iOS가 키보드 뒤에 그리는 판의 대표 색 — 듀오 시뮬레이터(iOS 27.1)에서 잰 값. 키보드는 칠하지 않고 비워 두며,
    /// 설정 앱의 그림이 그 자리를 보여 줄 때만 쓴다
    public static let systemPanelLight = "#E2E3E8"
    public static let systemPanelDark = "#222223"

    public init(id: String, displayName: String, light: Palette, dark: Palette, keyCornerRadius: Double = 8) {
        self.id = id
        self.displayName = displayName
        self.light = light
        self.dark = dark
        self.keyCornerRadius = keyCornerRadius
    }

    /// 팔레트 색은 `"#RRGGBB"` 또는 `"#RRGGBBAA"` hex 문자열.
    /// 파싱은 프레젠테이션 계층(KeyboardUI)의 몫이다 — 도메인은 문자열만 안다.
    public struct Palette: Codable, Equatable, Sendable {
        public var keyboardBackground: String
        public var characterKey: String
        public var functionKey: String
        public var keyText: String
        public var accent: String
        /// 배경을 칠하지 않을 때(키가 iOS 판 위에 바로 놓일 때)만 쓰는 문자 키 색 — 없으면 `characterKey`.
        /// 판에 묻히는 테마에만 적는다(`ThemeSystemPanelTests`가 알려 준다)
        public var characterKeyOnSystemPanel: String?
        /// 배경을 칠하지 않을 때만 쓰는 기능 키 색 — 없으면 `functionKey`
        public var functionKeyOnSystemPanel: String?
        /// 배경을 칠하지 않고 **iOS 판이 어두울 때** 문자 키 표면에만 쓰는 색 — 없으면 위의 값으로 물러난다.
        /// 어두운 판은 뒤 화면에 따라 `#222223`에서 `#6F6F6F`까지 밝아져 한 색으로 둔 회색 키는 어딘가에서 묻힌다.
        /// 그래서 회색 테마는 반투명 흰색(`#RRGGBBAA`)을 적는다. 칩·줄·확대 미리보기에는 쓰지 않는다
        public var characterKeyOnDarkPanel: String?
        /// 배경을 칠하지 않고 iOS 판이 어두울 때 기능 키 표면에만 쓰는 색
        public var functionKeyOnDarkPanel: String?

        public init(
            keyboardBackground: String, characterKey: String, functionKey: String, keyText: String, accent: String,
            characterKeyOnSystemPanel: String? = nil, functionKeyOnSystemPanel: String? = nil,
            characterKeyOnDarkPanel: String? = nil, functionKeyOnDarkPanel: String? = nil
        ) {
            self.keyboardBackground = keyboardBackground
            self.characterKey = characterKey
            self.functionKey = functionKey
            self.keyText = keyText
            self.accent = accent
            self.characterKeyOnSystemPanel = characterKeyOnSystemPanel
            self.functionKeyOnSystemPanel = functionKeyOnSystemPanel
            self.characterKeyOnDarkPanel = characterKeyOnDarkPanel
            self.functionKeyOnDarkPanel = functionKeyOnDarkPanel
        }

        /// 배경을 칠하지 않을 때 쓰는 팔레트 — 키 색 둘만 바뀐다. 키보드와 설정 앱의 그림(테마 카드, 모형 키보드)이 모두 이 하나를 쓴다.
        /// 칩·배지·판의 줄과 단추·확대 미리보기는 이 색 그대로, **키 표면은 `keySurfaces`**를 쓴다
        public var onSystemPanel: Palette {
            var palette = self
            palette.characterKey = characterKeyOnSystemPanel ?? characterKey
            palette.functionKey = functionKeyOnSystemPanel ?? functionKey
            return palette
        }

        /// 배경을 칠하지 않을 때 **키 표면**의 색(hex, 반투명일 수 있다).
        /// `onDarkPanel`은 화면 밝기로 정한다 — 이 팔레트가 다크인지로 정하면 다크로 고정하고 밝은 앱에서 쓸 때 흰 글자가 안 읽힌다
        public func keySurfaces(onDarkPanel: Bool) -> (character: String, function: String) {
            let palette = onSystemPanel
            guard onDarkPanel else { return (palette.characterKey, palette.functionKey) }
            return (characterKeyOnDarkPanel ?? palette.characterKey, functionKeyOnDarkPanel ?? palette.functionKey)
        }
    }
}
