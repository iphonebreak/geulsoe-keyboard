import Foundation

/// 자판 위치 판정 — 설정 앱과 키보드가 같은 값을 따로 쓴다, **마지막으로 고른 쪽이 이긴다**(PDR `wide-screen-keypad.md` 5절·5-2절).
///
/// 키보드는 App Group에 쓸 수 없고(전체 접근 필요) 설정 앱은 App Group에만 쓴다. 그래서
/// - 앱: `KeyboardSettings.keypadPosition` + `keypadPositionRevision`(고를 때마다 +1 — `withKeypadPositionChosen`)
/// - 키보드: 전용 컨테이너에 `KeypadPositionMemory`(본 앱 번호 + 위치)
///
/// 번호는 **「≠」로 본다(「>」 아님)** — 설정을 지우거나 되돌려 번호가 작아져도 앱 값이 이긴다.
/// 이모지 기록 초기화 토큰(`EmojiHistory.reconciled`)과 같은 방식이다.
/// 순수 함수라 `swift test`가 닿는다 — 키보드·앱은 결과만 쓴다.
public enum KeypadPositionResolver {

    /// 설정을 읽을 때(등장·설정 변경 알림) 키보드가 쓸 위치.
    ///
    /// - 저장분이 없거나 `seenRevision ≠ appRevision` → 앱 값, 기억 = (앱 번호, 앱 값)
    /// - 같으면 → 저장분 위치(키보드에서 마지막으로 고른 값)
    /// - Returns: `changed`는 기억이 저장분과 다른가 — 참일 때만 조립 지점이 저장한다(등장마다 다시 쓰지 않게)
    public static func resolve(
        appPosition: KeypadPosition,
        appRevision: Int,
        stored: KeypadPositionMemory?
    ) -> (position: KeypadPosition, memory: KeypadPositionMemory, changed: Bool) {
        if let stored, stored.seenRevision == appRevision {
            return (stored.position, stored, false)
        }
        let memory = KeypadPositionMemory(seenRevision: appRevision, position: appPosition)
        return (appPosition, memory, memory != stored)
    }

    /// 키보드가(툴바 「한 손 키보드」 도구) 고를 때의 기억 — 지금 앱 번호를 함께 적어야 다음 설정 읽기에서 이 값이 이긴다
    public static func choose(_ position: KeypadPosition, appRevision: Int) -> KeypadPositionMemory {
        KeypadPositionMemory(seenRevision: appRevision, position: position)
    }

    /// 설정 앱에 보일 위치(W5). 거울이 있고 번호가 지금 앱 번호와 같으면 거울(키보드에서 옮긴 실제 값), 아니면 앱 값.
    /// 앱에서 새로 고르면 번호가 올라 거울이 저절로 낡은 값이 된다.
    public static func displayed(
        appPosition: KeypadPosition,
        appRevision: Int,
        mirror: KeypadPositionMemory?
    ) -> KeypadPosition {
        guard let mirror, mirror.seenRevision == appRevision else { return appPosition }
        return mirror.position
    }
}

public extension KeyboardSettings {

    /// 설정 앱에서 자판 위치를 고른 복사본 — **같은 값을 다시 골라도 번호를 올린다**(PDR 5절).
    ///
    /// 화면에 보이는 값과 키보드 실제 값이 어긋난 채 같은 값을 눌러도 키보드가 따라오게 하려는 것이다.
    /// 그래서 설정 화면은 같은 값에 변경을 내지 않는 `Picker`가 아니라 버튼 셋으로 이 함수를 부른다.
    /// 규칙을 화면 `Binding`이 아니라 여기 두는 이유는 `setEmojiHistoryEnabled`와 같다 — `swift test`가 닿는다.
    /// 번호는 넘쳐도 멈추지 않는다(`&+`) — 판정이 「≠」라 달라지기만 하면 된다.
    func withKeypadPositionChosen(_ position: KeypadPosition) -> KeyboardSettings {
        var copy = self
        copy.keypadPosition = position
        copy.keypadPositionRevision = keypadPositionRevision &+ 1
        return copy
    }
}
