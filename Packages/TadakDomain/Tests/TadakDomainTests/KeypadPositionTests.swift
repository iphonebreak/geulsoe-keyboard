import Foundation
import Testing
@testable import TadakDomain

// 자판 위치 (v1.5.0 W·P) — PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 5절·5-2절·10절.
// 설정 앱(App Group `KeyboardSettings`)과 키보드(전용 컨테이너)가 같은 값을 따로 쓴다 — 「마지막으로 고른 쪽이 이긴다」.

@Suite("자판 위치 — 값")
struct KeypadPositionValueTests {

    @Test("반대쪽 — 왼쪽↔오른쪽, 끔·가운데는 제자리")
    func opposite() {
        #expect(KeypadPosition.left.opposite == .right)
        #expect(KeypadPosition.right.opposite == .left)
        #expect(KeypadPosition.full.opposite == .full)
        #expect(KeypadPosition.middle.opposite == .middle)
    }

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

    @Test("툴바 순환 — 왼쪽 → 오른쪽 → 가운데 → 왼쪽, 끔에서는 왼쪽 (14절 R1)")
    func cycled() {
        #expect(KeypadPosition.left.cycled == .right)
        #expect(KeypadPosition.right.cycled == .middle)
        #expect(KeypadPosition.middle.cycled == .left)
        #expect(KeypadPosition.full.cycled == .left)
    }

    @Test("순환은 끔으로 가지 않는다 — 세 번 누르면 제자리")
    func cycleNeverTurnsOff() {
        for start in [KeypadPosition.left, .right, .middle] {
            #expect(start.cycled.cycled.cycled == start)
            #expect(start.cycled != .full)
        }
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

    @Test("버튼으로 옮긴 뒤 앱에서 다시 고르면 앱 값이 이긴다")
    func appChoiceAfterButtonWins() {
        var settings = KeyboardSettings(keypadPosition: .left, keypadPositionRevision: 1)
        // 키보드가 앱 값을 받아들이고, 빈자리 버튼으로 오른쪽으로 옮겼다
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

    @Test("빈자리 버튼 기억 = (지금 앱 번호, 새 값)")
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
