import TadakDomain

/// 빈자리 버튼 한 개 — 무엇을 하는 버튼인가(v1.5.0, PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 4-3절·14-8절).
public enum KeypadSideButton: Hashable, Sendable {
    /// 지금 버튼 — 한 번 누르면 끔(꽉 채움), 두 번 누르면 반대쪽(`KeypadPositionTapGate.release`가 가른다)
    case turnOffOrOpposite
    /// 바로 가는 버튼 — 누르면 기다리지 않고 그 위치로(`KeypadPositionTapGate.releaseDirect`). 가운데·왼쪽·오른쪽
    case moveTo(KeypadPosition)
}

/// 빈자리마다 어떤 버튼을 둘지 — **한 함수**(2026-12-11 사장님 결정, PDR 14-8절).
///
/// | 그리는 모습 | 빈자리 | 버튼(위에서 아래로) |
/// |---|---|---|
/// | 넓은 화면 왼쪽·오른쪽 | 키패드 반대쪽 하나 | 가운데 버튼, 지금 버튼 |
/// | 넓은 화면 가운데 | 왼쪽·오른쪽 둘 | 왼쪽 빈자리 = 왼쪽 버튼, 오른쪽 빈자리 = 오른쪽 버튼 |
/// | 아이폰 세로 왼쪽·오른쪽 | 키패드 반대쪽 하나 | 지금 버튼(1.5.0 처음 그대로) |
/// | 꽉 채움(끔·아이폰 세로 가운데·한쪽을 못 쓰는 화면) | 없음 | 없음 |
///
/// **빈자리 폭이 44pt(버튼 터치 영역)보다 좁으면 버튼을 두지 않는다.** 한쪽은 배치 규칙이 빈자리 44pt를 늘 남겨 이 경우가 없고,
/// 가운데는 빈자리가 둘로 나뉘어 생긴다 — 넓은 화면 넓게(560)에서 뷰 폭 600~647pt일 때뿐이다(키패드 = min(560, 뷰 폭 − 44), 한쪽 = (뷰 폭 − 키패드) / 2 — 뷰 폭 639면 39.5pt).
/// 버튼이 키패드나 화면 밖으로 넘치지 않게 하고, 44pt 아래로 줄인 버튼을 새로 만들지 않는다(배치 규칙 `minimumEmptyWidth`와 같은 기준).
/// 그때는 툴바 「한 손 키보드」 도구나 설정 앱으로 옮긴다.
public enum KeypadSideButtonLayout {

    /// 빈자리가 키패드의 어느 쪽에 있는가
    public enum Area: Equatable, Sendable {
        case left
        case right
    }

    /// 버튼 터치 영역(pt) — HIG 최소. 빈자리가 이보다 좁으면 버튼을 두지 않는다
    public static let buttonSize: Double = KeypadPlacementRule.minimumEmptyWidth
    /// 폭 비교 여유(pt) — 빈자리가 정확히 44pt인데(아이폰 SE 375 '넓게', 넓은 화면 뷰 폭 648 가운데) 배치 폭이 43.999…로 와도 버튼을 둔다.
    /// 빈자리 폭은 0.5pt 단위로 생기므로(키패드 폭 정수, 가운데는 둘로 나눔) 0.5보다 작게 둔다 — 43.5pt(뷰 폭 647 가운데)는 여전히 두지 않는다
    static let widthTolerance: Double = 0.25

    /// 이 폭의 빈자리에 버튼(44pt)이 들어가나 — 부동소수 오차만 봐준다
    public static func fitsButton(areaWidth: Double) -> Bool {
        areaWidth >= buttonSize - widthTolerance
    }

    /// 이 배치에서 빈자리가 생기는 쪽 — 왼쪽 붙임이면 오른쪽, 오른쪽 붙임이면 왼쪽, 가운데(작은 키패드)면 양쪽
    public static func areas(for placement: KeypadPlacement) -> [Area] {
        guard placement.isCompact else { return [] }
        switch placement.position {
        case .left: return [.right]
        case .right: return [.left]
        case .middle: return [.left, .right]
        case .full: return []
        }
    }

    /// 한 빈자리에 둘 버튼(위에서 아래로). `areaWidth`는 그 빈자리의 실제 폭(pt)
    public static func buttons(for placement: KeypadPlacement, area: Area, areaWidth: Double) -> [KeypadSideButton] {
        guard areas(for: placement).contains(area), fitsButton(areaWidth: areaWidth) else { return [] }
        switch placement.position {
        case .left, .right:
            return placement.kind == .wideScreen ? [.moveTo(.middle), .turnOffOrOpposite] : [.turnOffOrOpposite]
        case .middle:
            // 가운데는 넓은 화면에서만 작은 키패드다(아이폰 세로 가운데는 꽉 채움 — `areas`가 빈자리를 내지 않는다)
            return [.moveTo(area == .left ? .left : .right)]
        case .full:
            return []
        }
    }
}
