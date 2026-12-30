import Foundation

/// 풀어 쓴 한글 자모(NFD)를 **한글만** 완성형으로 묶는다(1.6.1).
///
/// 맥 파일 이름·일부 내보내기 도구는 한글을 첫가끝 자모(`U+1100~11FF`)로 풀어 쓴다. 채움글 찾기는 바이트로 견주어
/// 풀어 쓴 본문을 찾지 못했다(`docs/v1.6.0/release/verify-joined-space-search.md`). 키보드에서 바꾸면 메모리가 들어,
/// 저장하기 전 앱(가져오기·내 채움글 저장)에서 한 번 바꾼다.
///
/// - **자모가 없는 글은 한 바이트도 바꾸지 않는다** — 같은 `String`을 그대로 돌려준다.
/// - 유니코드 한글 묶기 규칙(첫소리 + 가운뎃소리 → 받침 없는 글자, 받침 없는 글자 + 끝소리 → 받침 있는 글자)**만** 쓴다.
///   이것이 NFC가 한글에 하는 일 전부다. 글 전체를 NFC로 바꾸지 않는다 — CJK 호환 한자(`U+F900~`)가 다른 한자로 바뀌고
///   다른 결합 문자도 묶이거나 순서가 바뀐다. 그런 글자는 자모와 섞여 있어도 그대로다.
/// - Foundation의 `precomposedStringWithCanonicalMapping`은 '가' + 끝소리 'ᆨ'을 묶지 않아(macOS 27 실측) 쓰지 않는다.
/// - 묶이지 않는 자모(천지인 아래아 `U+119E`·`U+11A2`, 옛한글, 확장 자모)는 NFC처럼 그대로 남는다.
enum HangulJamoComposer {

    static func compose(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: isConjoiningJamo) else { return text }
        var result = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            if let last = previous, let composed = compose(last, scalar) {
                result.removeLast()
                result.append(composed)
                previous = composed
            } else {
                result.append(scalar)
                previous = scalar
            }
        }
        return String(result)
    }

    /// 첫가끝 자모 — 기본(`U+1100~11FF`)·확장 A(`U+A960~A97F`)·확장 B(`U+D7B0~D7FF`)
    static func isConjoiningJamo(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF, 0xA960...0xA97F, 0xD7B0...0xD7FF: true
        default: false
        }
    }

    // 유니코드 표준 3.12절 한글 음절 묶기의 수
    private static let syllableBase: UInt32 = 0xAC00, leadingBase: UInt32 = 0x1100, vowelBase: UInt32 = 0x1161, trailingBase: UInt32 = 0x11A7
    private static let leadingCount: UInt32 = 19, vowelCount: UInt32 = 21, trailingCount: UInt32 = 28
    private static let syllableCount = leadingCount * vowelCount * trailingCount

    /// 두 글자를 한 글자로 묶을 수 있으면 그 글자
    private static func compose(_ first: Unicode.Scalar, _ second: Unicode.Scalar) -> Unicode.Scalar? {
        let (a, b) = (first.value, second.value)
        if (leadingBase..<leadingBase + leadingCount).contains(a), (vowelBase..<vowelBase + vowelCount).contains(b) {
            return Unicode.Scalar(syllableBase + ((a - leadingBase) * vowelCount + (b - vowelBase)) * trailingCount)
        }
        if (syllableBase..<syllableBase + syllableCount).contains(a), (a - syllableBase) % trailingCount == 0,
           (trailingBase + 1..<trailingBase + trailingCount).contains(b) {
            return Unicode.Scalar(a + (b - trailingBase))
        }
        return nil
    }
}
