import Testing
import TadakDomain
@testable import KeyboardCore

// 빈자리마다 어떤 버튼을 둘지 — 넓은 화면 한쪽 = 가운데 버튼 + 지금 버튼, 넓은 화면 가운데 = 양쪽 왼쪽·오른쪽 버튼,
// 아이폰은 지금 그대로(2026-12-11 사장님 결정). PDR `wide-screen-keypad.md` 14-8절.

@Suite("자판 위치 — 빈자리 버튼 배치 (14-8절)")
struct KeypadSideButtonLayoutTests {

    private func wide(_ position: KeypadPosition, _ width: Double = 393) -> KeypadPlacement {
        KeypadPlacement(position: position, kind: .wideScreen, keypadWidth: width)
    }

    @Test("★ 넓은 화면 한쪽 — 키패드 반대쪽 빈자리에 가운데 버튼(위) + 지금 버튼(아래)")
    func wideScreenSideHasMiddleAndCurrent() {
        #expect(KeypadSideButtonLayout.areas(for: wide(.left)) == [.right])
        #expect(KeypadSideButtonLayout.areas(for: wide(.right)) == [.left])
        #expect(KeypadSideButtonLayout.buttons(for: wide(.left), area: .right, areaWidth: 787)
                == [.moveTo(.middle), .turnOffOrOpposite])
        #expect(KeypadSideButtonLayout.buttons(for: wide(.right), area: .left, areaWidth: 787)
                == [.moveTo(.middle), .turnOffOrOpposite])
        #expect(KeypadSideButtonLayout.buttons(for: wide(.left), area: .left, areaWidth: 787).isEmpty,
                "키패드가 붙은 쪽에는 빈자리가 없다")
    }

    @Test("★ 넓은 화면 가운데 — 왼쪽 빈자리 = 왼쪽 버튼, 오른쪽 빈자리 = 오른쪽 버튼")
    func wideScreenMiddleHasBothSides() {
        let placement = wide(.middle)
        #expect(KeypadSideButtonLayout.areas(for: placement) == [.left, .right])
        #expect(KeypadSideButtonLayout.buttons(for: placement, area: .left, areaWidth: 393.5) == [.moveTo(.left)])
        #expect(KeypadSideButtonLayout.buttons(for: placement, area: .right, areaWidth: 393.5) == [.moveTo(.right)])
    }

    @Test("★ 아이폰 세로 한쪽 — 지금 버튼 하나뿐, 가운데 버튼 없음", arguments: [KeypadPosition.left, .right])
    func phonePortraitKeepsSingleButton(position: KeypadPosition) {
        let placement = KeypadPlacement(position: position, kind: .phonePortrait, keypadWidth: 320)
        let area: KeypadSideButtonLayout.Area = position == .left ? .right : .left
        #expect(KeypadSideButtonLayout.areas(for: placement) == [area])
        #expect(KeypadSideButtonLayout.buttons(for: placement, area: area, areaWidth: 82) == [.turnOffOrOpposite])
    }

    @Test("★ 꽉 채움(끔·아이폰 세로 가운데·한쪽을 못 쓰는 화면) — 빈자리도 버튼도 없다")
    func fullHasNoArea() {
        let cases = [
            KeypadPlacement(position: .full, kind: .wideScreen, keypadWidth: nil),
            KeypadPlacement(position: .middle, kind: .phonePortrait, keypadWidth: nil),
            KeypadPlacement(position: .full, kind: .full, keypadWidth: nil)
        ]
        for placement in cases {
            #expect(KeypadSideButtonLayout.areas(for: placement).isEmpty)
            #expect(KeypadSideButtonLayout.buttons(for: placement, area: .left, areaWidth: 500).isEmpty)
            #expect(KeypadSideButtonLayout.buttons(for: placement, area: .right, areaWidth: 500).isEmpty)
        }
    }

    @Test("★ 빈자리가 44pt보다 좁으면 버튼을 두지 않는다 — 넓은 화면 넓게(560) 가운데, 뷰 폭 639 → 한쪽 39.5")
    func narrowAreaDrawsNoButton() throws {
        let placement = KeypadPlacementRule.placement(stored: .middle, widthLevel: .wide, screenShortSide: 1024, viewWidth: 639)
        let keypadWidth = try #require(placement.keypadWidth)
        let areaWidth = (639 - keypadWidth) / 2
        #expect(keypadWidth == 560)
        #expect(areaWidth == 39.5)
        #expect(KeypadSideButtonLayout.buttons(for: placement, area: .left, areaWidth: areaWidth).isEmpty)
        #expect(KeypadSideButtonLayout.buttons(for: placement, area: .right, areaWidth: areaWidth).isEmpty)
        #expect(KeypadSideButtonLayout.buttons(for: placement, area: .left, areaWidth: 44) == [.moveTo(.left)], "44pt면 둔다")
    }

    @Test("★ 빈자리가 정확히 44pt인데 배치 폭이 부동소수 오차로 조금 모자라게 와도 버튼을 그린다 — 44 미만(43.5·39.5·22)은 그리지 않는다")
    func exactly44ToleratesFloatingError() throws {
        // 아이폰 SE 375pt 세로 '넓게' — 키패드 = min(360, 375 − 44) = 331, 빈자리 정확히 44
        let phone = KeypadPlacementRule.placement(stored: .left, widthLevel: .wide, screenShortSide: 375, viewWidth: 375)
        let phoneKeypad = try #require(phone.keypadWidth)
        #expect(375 - phoneKeypad == 44)
        // 넓은 화면 '넓게' 가운데, 뷰 폭 648 — 키패드 560, 양쪽 정확히 44
        let wide = KeypadPlacementRule.placement(stored: .middle, widthLevel: .wide, screenShortSide: 1024, viewWidth: 648)
        let wideKeypad = try #require(wide.keypadWidth)
        #expect((648 - wideKeypad) / 2 == 44)

        for areaWidth in [44.0, 44.0.nextDown, 43.999_999, 44 - 1e-9] {
            #expect(KeypadSideButtonLayout.buttons(for: phone, area: .right, areaWidth: areaWidth) == [.turnOffOrOpposite],
                    "\(areaWidth)")
            #expect(KeypadSideButtonLayout.buttons(for: wide, area: .left, areaWidth: areaWidth) == [.moveTo(.left)], "\(areaWidth)")
            #expect(KeypadSideButtonLayout.buttons(for: wide, area: .right, areaWidth: areaWidth) == [.moveTo(.right)], "\(areaWidth)")
        }
        for areaWidth in [43.5, 39.5, 22.0] {
            #expect(KeypadSideButtonLayout.buttons(for: wide, area: .left, areaWidth: areaWidth).isEmpty, "\(areaWidth)")
            #expect(KeypadSideButtonLayout.buttons(for: wide, area: .right, areaWidth: areaWidth).isEmpty, "\(areaWidth)")
            #expect(KeypadSideButtonLayout.buttons(for: phone, area: .right, areaWidth: areaWidth).isEmpty, "\(areaWidth)")
        }
    }

    @Test("가운데 빈자리가 44pt 아래로 떨어지는 경우는 넓게(560) ∧ 뷰 폭 648 미만뿐이다 — 좁게·보통은 뷰 폭 600에서도 넉넉하다")
    func onlyWideLevelCanBeNarrow() {
        for level in KeypadWidthLevel.allCases {
            for viewWidth in stride(from: 600.0, through: 1400, by: 1) {
                let placement = KeypadPlacementRule.placement(stored: .middle, widthLevel: level,
                                                              screenShortSide: 1024, viewWidth: viewWidth)
                guard let keypadWidth = placement.keypadWidth else { continue }
                let narrow = !KeypadSideButtonLayout.fitsButton(areaWidth: (viewWidth - keypadWidth) / 2)
                #expect(narrow == (level == .wide && viewWidth < 648), "\(level) \(viewWidth)")
            }
        }
    }

    @Test("한쪽 빈자리는 배치 규칙이 44pt를 늘 남긴다 — 넓은 화면·아이폰 세로 모두")
    func sideAreaAlwaysFitsButton() {
        for level in KeypadWidthLevel.allCases {
            for viewWidth in stride(from: 600.0, through: 1400, by: 1) {
                let placement = KeypadPlacementRule.placement(stored: .left, widthLevel: level,
                                                              screenShortSide: 1024, viewWidth: viewWidth)
                guard let keypadWidth = placement.keypadWidth else { continue }
                #expect(viewWidth - keypadWidth >= KeypadSideButtonLayout.buttonSize)
            }
        }
    }
}
