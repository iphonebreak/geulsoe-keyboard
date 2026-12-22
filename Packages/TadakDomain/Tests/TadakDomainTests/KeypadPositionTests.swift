import Foundation
import Testing
@testable import TadakDomain

// 자판 위치 (v1.5.0 W·P) — PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 5절·5-2절·10절.
// 설정 앱(App Group `KeyboardSettings`)과 키보드(전용 컨테이너)가 같은 값을 따로 쓴다 — 「마지막으로 고른 쪽이 이긴다」.

@Suite("자판 위치 — 값")
struct KeypadPositionValueTests {

    @Test("★ 저장 값(raw value)은 고정이다 — 끔은 옛 원시값 center 그대로, 가운데는 middle (14-2절)")
    func rawValuesAreStable() {
        #expect(KeypadPosition.full.rawValue == "center")
        #expect(KeypadPosition.left.rawValue == "left")
        #expect(KeypadPosition.right.rawValue == "right")
        #expect(KeypadPosition.middle.rawValue == "middle")
        #expect(KeypadPosition.allCases.count == 4)
    }

    @Test("★ 개정 전 저장분의 \"center\"는 끔으로 읽힌다 — 키보드 기억·거울")
    func legacyCenterMemoryReadsAsFull() throws {
        let json = #"{"seenRevision": 3, "position": "center"}"#
        let decoded = try JSONDecoder().decode(KeypadPositionMemory.self, from: Data(json.utf8))
        #expect(decoded == KeypadPositionMemory(seenRevision: 3, position: .full))
    }

    @Test("보이는 이름 — 끔·왼쪽·가운데·오른쪽, 폭은 좁게·보통·넓게")
    func displayNames() {
        #expect(KeypadPosition.full.displayName == "끔")
        #expect(KeypadPosition.left.displayName == "왼쪽")
        #expect(KeypadPosition.middle.displayName == "가운데")
        #expect(KeypadPosition.right.displayName == "오른쪽")
        #expect(KeypadWidthLevel.allCases.map(\.displayName) == ["좁게", "보통", "넓게"])
    }

    @Test("★ 툴바 순환(가운데 있는 화면) — 왼쪽 → 오른쪽 → 가운데 → 끔 → 왼쪽 (2026-12-22 개정, v1.6.0)")
    func cycledWithMiddle() {
        #expect(KeypadPosition.left.cycled(includesMiddle: true) == .right)
        #expect(KeypadPosition.right.cycled(includesMiddle: true) == .middle)
        #expect(KeypadPosition.middle.cycled(includesMiddle: true) == .full)
        #expect(KeypadPosition.full.cycled(includesMiddle: true) == .left)
    }

    @Test("★ 툴바 순환(가운데 없는 화면 — 아이폰 세로) — 왼쪽 → 오른쪽 → 끔 → 왼쪽, 저장된 가운데에서는 왼쪽 (2026-12-22 개정)")
    func cycledWithoutMiddle() {
        #expect(KeypadPosition.left.cycled(includesMiddle: false) == .right)
        #expect(KeypadPosition.right.cycled(includesMiddle: false) == .full)
        #expect(KeypadPosition.full.cycled(includesMiddle: false) == .left)
        // 아이폰에 저장돼 있던 가운데는 끔으로 보인다(`shown`) — 끔처럼 누르면 왼쪽
        #expect(KeypadPosition.middle.cycled(includesMiddle: false) == .left)
    }

    @Test("★ 순환에 끔이 들어 있다 — 가운데 있는 화면은 네 번, 없는 화면은 세 번 누르면 제자리 (2026-12-22, 옛 '끔으로 가지 않는다' 대체)")
    func cycleIncludesOff() {
        for start in KeypadPosition.allCases {
            var position = start
            var visited: [KeypadPosition] = []
            for _ in 0..<4 {
                position = position.cycled(includesMiddle: true)
                visited.append(position)
            }
            #expect(position == start)
            #expect(Set(visited) == Set(KeypadPosition.allCases), "네 위치를 한 번씩 지난다")
        }
        for start in [KeypadPosition.full, .left, .right] {
            var position = start
            var visited: [KeypadPosition] = []
            for _ in 0..<3 {
                position = position.cycled(includesMiddle: false)
                visited.append(position)
            }
            #expect(position == start)
            #expect(Set(visited) == [.full, .left, .right])
        }
        for start in KeypadPosition.allCases {
            #expect(start.cycled(includesMiddle: false) != .middle, "가운데 없는 화면은 가운데로 가지 않는다")
            #expect(start.cycled(includesMiddle: true) != start, "순환에 제자리가 없다")
            #expect(start.cycled(includesMiddle: false) != start || start == .middle, "순환에 제자리가 없다")
        }
    }

    @Test("★ 가운데 없는 화면에서 저장된 가운데는 끔으로 보인다 — 다른 값·가운데 있는 화면은 그대로 (2026-12-13)")
    func shownPosition() {
        #expect(KeypadPosition.middle.shown(includesMiddle: false) == .full)
        #expect(KeypadPosition.middle.shown(includesMiddle: true) == .middle)
        for position in [KeypadPosition.full, .left, .right] {
            #expect(position.shown(includesMiddle: false) == position)
            #expect(position.shown(includesMiddle: true) == position)
        }
    }

    @Test("★ 설정 앱 목록 — 가운데 있으면 끔·왼쪽·가운데·오른쪽, 없으면 끔·왼쪽·오른쪽 (2026-12-13)")
    func settingsChoices() {
        #expect(KeypadPosition.choices(includesMiddle: true) == [.full, .left, .middle, .right])
        #expect(KeypadPosition.choices(includesMiddle: false) == [.full, .left, .right])
        for includesMiddle in [true, false] {
            for position in KeypadPosition.allCases {
                #expect(KeypadPosition.choices(includesMiddle: includesMiddle)
                    .contains(position.shown(includesMiddle: includesMiddle)), "보이는 값은 늘 목록에 있다 — 체크가 사라지지 않는다")
            }
        }
    }

    @Test("★ 설정 앱의 가운데 판정 — 화면 짧은 변 600pt 이상만(아이패드·펼친 듀오), 일반 폰·접은 듀오는 없다 (2026-12-13 이어서)",
          arguments: [(320.0, false), (375, false), (402, false), (440, false), (466, false), (599.5, false),
                      (600, true), (669, true), (744, true), (820, true), (1032, true)])
    func settingsOffersMiddle(shortSide: Double, expected: Bool) {
        #expect(KeypadPosition.offersMiddle(screenShortSide: shortSide) == expected)
    }

    @Test("넓은 화면 기준은 600pt — 이 수는 여기 하나다(KeyboardCore 배치 규칙이 이 값을 쓴다)")
    func wideScreenMinimumWidth() {
        #expect(KeypadPosition.wideScreenMinimumWidth == 600)
    }

    @Test("키보드 기억은 번호와 위치를 왕복한다")
    func memoryRoundTrip() throws {
        let memory = KeypadPositionMemory(seenRevision: 7, position: .right)
        let decoded = try JSONDecoder().decode(KeypadPositionMemory.self, from: JSONEncoder().encode(memory))
        #expect(decoded == memory)
    }
}

@Suite("자판 위치 — 설정 필드")
struct KeypadPositionSettingTests {

    @Test("기본은 끔(꽉 채움)·번호 0")
    func defaults() {
        #expect(KeyboardSettings.default.keypadPosition == .full)
        #expect(KeyboardSettings.default.keypadPositionRevision == 0)
    }

    @Test("★ 새 필드 없는 옛 저장분 → 끔·0, 다른 설정은 그대로")
    func legacyDecodes() throws {
        let json = #"{"numberRowEnabled": true, "activeHangulLayout": "cheonjiin"}"#
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
        #expect(decoded.keypadPosition == .full)
        #expect(decoded.keypadPositionRevision == 0)
        #expect(decoded.numberRowEnabled == true)
        #expect(decoded.activeHangulLayout == .cheonjiin)
    }

    @Test("고른 위치와 번호는 저장·복원된다", arguments: KeypadPosition.allCases)
    func roundTrip(position: KeypadPosition) throws {
        var settings = KeyboardSettings.default
        settings.keypadPosition = position
        settings.keypadPositionRevision = 12
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.keypadPosition == position)
        #expect(decoded.keypadPositionRevision == 12)
        #expect(decoded == settings)
    }

    @Test("★ 모르는 위치 값(다음 버전 저장분)이 와도 설정 전체를 잃지 않는다 — 끔(꽉 채움)으로")
    func unknownPositionFallsBack() throws {
        let json = #"{"keypadPosition": "floating", "keypadPositionRevision": 3, "numberRowEnabled": true}"#
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
        #expect(decoded.keypadPosition == .full)
        #expect(decoded.keypadPositionRevision == 3)
        #expect(decoded.numberRowEnabled == true)
    }

    @Test("가운데(middle)는 설정에 저장·복원된다")
    func middleRoundTrip() throws {
        let json = #"{"keypadPosition": "middle", "keypadPositionRevision": 2}"#
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
        #expect(decoded.keypadPosition == .middle)
    }

    @Test("위치 값의 형이 틀려도(숫자) 설정 전체를 잃지 않는다")
    func wrongTypePositionFallsBack() throws {
        let json = #"{"keypadPosition": 1, "snippetsEnabled": false}"#
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
        #expect(decoded.keypadPosition == .full)
        #expect(decoded.snippetsEnabled == false)
    }

    @Test("★ 앱에서 고르면 번호가 오른다 — 같은 값을 다시 골라도 오른다")
    func choosingBumpsRevision() {
        let base = KeyboardSettings(keypadPosition: .left, keypadPositionRevision: 4)
        let other = base.withKeypadPositionChosen(.right)
        #expect(other.keypadPosition == .right)
        #expect(other.keypadPositionRevision == 5)
        let same = base.withKeypadPositionChosen(.left)
        #expect(same.keypadPosition == .left)
        #expect(same.keypadPositionRevision == 5, "같은 값 재선택도 번호를 올려야 키보드 값을 덮는다")
        #expect(base.keypadPositionRevision == 4, "원본은 그대로")
    }

    @Test("번호가 끝에 닿아도 멈추지 않는다 — 다른 번호면 앱 값이 이긴다")
    func choosingAtMaxRevisionStillChanges() {
        let base = KeyboardSettings(keypadPositionRevision: .max)
        let next = base.withKeypadPositionChosen(.left)
        #expect(next.keypadPositionRevision != base.keypadPositionRevision)
    }
}

@Suite("자판 위치 — 키보드 기억 판정 (5절)")
struct KeypadPositionResolverTests {

    @Test("저장분 없음 → 앱 값, 기억 = (앱 번호, 앱 값), 바뀜")
    func noStoredUsesApp() {
        let result = KeypadPositionResolver.resolve(appPosition: .left, appRevision: 3, stored: nil)
        #expect(result.position == .left)
        #expect(result.memory == KeypadPositionMemory(seenRevision: 3, position: .left))
        #expect(result.changed)
    }

    @Test("번호 같음 → 키보드에서 마지막으로 고른 값, 바뀌지 않음")
    func sameRevisionKeepsKeyboardChoice() {
        let stored = KeypadPositionMemory(seenRevision: 3, position: .right)
        let result = KeypadPositionResolver.resolve(appPosition: .left, appRevision: 3, stored: stored)
        #expect(result.position == .right)
        #expect(result.memory == stored)
        #expect(!result.changed)
    }

    @Test("★ 번호 다름 — 큼·작음 모두 앱 값이 이긴다(「≠」, 「>」 아님)", arguments: [2, 9])
    func differentRevisionUsesApp(storedRevision: Int) {
        let stored = KeypadPositionMemory(seenRevision: storedRevision, position: .right)
        let result = KeypadPositionResolver.resolve(appPosition: .full, appRevision: 5, stored: stored)
        #expect(result.position == .full)
        #expect(result.memory == KeypadPositionMemory(seenRevision: 5, position: .full))
        #expect(result.changed)
    }

    @Test("번호·위치가 앱과 같은 기억 — 바뀜 아님, 쓰기를 아낀다")
    func adoptingSameMemoryIsNotChange() {
        let stored = KeypadPositionMemory(seenRevision: 5, position: .full)
        let result = KeypadPositionResolver.resolve(appPosition: .full, appRevision: 5, stored: stored)
        #expect(!result.changed)
    }

    @Test("툴바 도구로 옮긴 뒤 앱에서 다시 고르면 앱 값이 이긴다")
    func appChoiceAfterKeyboardMoveWins() {
        var settings = KeyboardSettings(keypadPosition: .left, keypadPositionRevision: 1)
        // 키보드가 앱 값을 받아들이고, 툴바 도구로 오른쪽으로 옮겼다
        let adopted = KeypadPositionResolver.resolve(appPosition: settings.keypadPosition,
                                                     appRevision: settings.keypadPositionRevision, stored: nil).memory
        let moved = KeypadPositionResolver.choose(.right, appRevision: settings.keypadPositionRevision)
        #expect(adopted.position == .left)
        #expect(KeypadPositionResolver.resolve(appPosition: settings.keypadPosition,
                                               appRevision: settings.keypadPositionRevision, stored: moved).position == .right)
        // 앱에서 왼쪽을 다시 고른다(같은 값) — 번호만 오른다
        settings = settings.withKeypadPositionChosen(.left)
        let result = KeypadPositionResolver.resolve(appPosition: settings.keypadPosition,
                                                    appRevision: settings.keypadPositionRevision, stored: moved)
        #expect(result.position == .left)
        #expect(result.memory == KeypadPositionMemory(seenRevision: 2, position: .left))
        #expect(result.changed)
    }

    @Test("키보드에서 고른 기억 = (지금 앱 번호, 새 값)")
    func chooseRecordsAppRevision() {
        #expect(KeypadPositionResolver.choose(.full, appRevision: 8)
                == KeypadPositionMemory(seenRevision: 8, position: .full))
    }
}

@Suite("자판 위치 — 설정 앱 표시 (5-2절 거울)")
struct KeypadPositionDisplayTests {

    @Test("거울 없음 → 앱 값")
    func noMirrorShowsApp() {
        #expect(KeypadPositionResolver.displayed(appPosition: .right, appRevision: 2, mirror: nil) == .right)
    }

    @Test("거울 번호 같음 → 거울 값(키보드에서 옮긴 실제 값)")
    func sameRevisionShowsMirror() {
        let mirror = KeypadPositionMemory(seenRevision: 2, position: .left)
        #expect(KeypadPositionResolver.displayed(appPosition: .right, appRevision: 2, mirror: mirror) == .left)
    }

    @Test("거울 번호 다름(큼·작음) → 앱 값 — 앱에서 새로 고르면 거울이 저절로 낡는다", arguments: [1, 3])
    func differentRevisionShowsApp(mirrorRevision: Int) {
        let mirror = KeypadPositionMemory(seenRevision: mirrorRevision, position: .left)
        #expect(KeypadPositionResolver.displayed(appPosition: .full, appRevision: 2, mirror: mirror) == .full)
    }
}

@Suite("자판 위치 — 폭 단계 (14절 R4·R5)")
struct KeypadWidthLevelTests {

    @Test("저장 값은 고정 — narrow·standard·wide")
    func rawValues() {
        #expect(KeypadWidthLevel.allCases.map(\.rawValue) == ["narrow", "standard", "wide"])
    }

    @Test("기본은 보통")
    func defaultIsStandard() {
        #expect(KeyboardSettings.default.keypadWidthLevel == .standard)
    }

    @Test("새 필드 없는 옛 저장분 → 보통")
    func legacyDecodes() throws {
        let json = #"{"keypadPosition": "left"}"#
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
        #expect(decoded.keypadWidthLevel == .standard)
        #expect(decoded.keypadPosition == .left)
    }

    @Test("고른 단계는 저장·복원된다", arguments: KeypadWidthLevel.allCases)
    func roundTrip(level: KeypadWidthLevel) throws {
        var settings = KeyboardSettings.default
        settings.keypadWidthLevel = level
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.keypadWidthLevel == level)
        #expect(decoded == settings)
    }

    @Test("★ 모르는 단계 값이 와도 설정 전체를 잃지 않는다 — 보통으로")
    func unknownLevelFallsBack() throws {
        let json = #"{"keypadWidthLevel": "huge", "numberRowEnabled": true}"#
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: Data(json.utf8))
        #expect(decoded.keypadWidthLevel == .standard)
        #expect(decoded.numberRowEnabled == true)
    }
}

@Suite("설정 앱 화면 짧은 변 알림 — 읽개가 언제 무엇을 알리나 (2026-12-13 읽개 고침)")
struct ScreenShortSideReportTests {

    @Test("짧은 변은 너비·높이 중 작은 쪽 — 회전해도 같다")
    func shortSideIsMinimum() {
        #expect(ScreenShortSideReport.shortSide(width: 1032, height: 744) == 744)
        #expect(ScreenShortSideReport.shortSide(width: 744, height: 1032) == 744)
        #expect(ScreenShortSideReport.shortSide(width: 375, height: 667) == 375)
    }

    @Test("처음 화면을 알면 알린다")
    func firstKnownScreenReports() {
        var report = ScreenShortSideReport()
        #expect(report.next(screenWidth: 744, screenHeight: 1133) == 744)
        #expect(report.lastReported == 744)
    }

    @Test("★ 창에서 떨어져 화면을 모르면 알리지 않는다 — 다른 읽개가 알린 값을 지우지 않는다")
    func detachedNeverReports() {
        var report = ScreenShortSideReport()
        #expect(report.next(screenWidth: nil, screenHeight: nil) == nil, "처음부터 모르면 알릴 것 없음(초기값이 맡는다)")
        #expect(report.next(screenWidth: 744, screenHeight: 1133) == 744)
        #expect(report.next(screenWidth: nil, screenHeight: nil) == nil, "내비게이션 전환 뒤 창에서 떨어짐")
        #expect(report.lastReported == 744, "떨어져도 기억은 그대로")
        #expect(report.next(screenWidth: 744, screenHeight: 1133) == nil, "다시 붙어도 같은 화면이면 알리지 않는다")
    }

    @Test("같은 값은 다시 알리지 않고, 화면이 바뀌면(접기·펴기) 알린다")
    func reportsOnlyChanges() {
        var report = ScreenShortSideReport()
        #expect(report.next(screenWidth: 951, screenHeight: 669) == 669)
        #expect(report.next(screenWidth: 669, screenHeight: 951) == nil, "회전")
        #expect(report.next(screenWidth: 466, screenHeight: 678) == 466, "접음")
        #expect(report.next(screenWidth: nil, screenHeight: nil) == nil)
        #expect(report.next(screenWidth: 951, screenHeight: 669) == 669, "떨어져 있는 동안 펼침 — 다시 붙을 때 새 값을 알린다")
    }

    @Test("★ 줄·목록 두 읽개가 상태 하나를 함께 쓸 때 — 넓은 화면에서 목록을 열고 돌아와도 상태는 넓은 화면 값만 받는다")
    func twoReadersSharingState() {
        var state: Double?
        var row = ScreenShortSideReport()
        var list = ScreenShortSideReport()
        func apply(_ value: Double?) { if let value { state = value } }

        apply(row.next(screenWidth: 1032, screenHeight: 744))      // 줄이 창에 붙음
        apply(list.next(screenWidth: 1032, screenHeight: 744))     // 목록을 밀어 넣음(전환 시작)
        apply(row.next(screenWidth: nil, screenHeight: nil))       // 전환 끝: 줄이 창에서 떨어짐
        #expect(state == 744)
        #expect(KeypadPosition.offersMiddle(screenShortSide: state ?? 0))

        apply(row.next(screenWidth: 1032, screenHeight: 744))      // 돌아감: 줄이 다시 붙음
        apply(list.next(screenWidth: nil, screenHeight: nil))      // 목록이 떨어짐 — 순서가 바뀌어도 같다
        #expect(state == 744)
    }
}
