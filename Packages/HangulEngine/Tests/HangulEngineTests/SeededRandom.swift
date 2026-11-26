/// 시드 고정 난수 — SplitMix64. 표준 라이브러리 `random(in:using:)`의 알고리즘은 Swift 버전마다 바뀔 수 있어 쓰지 않는다.
/// 고르기는 나머지 연산 하나로만 한다(KeyboardCore 시험의 `SplitMix64`와 같은 식 — 시험 대상이 달라 복제했다).
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< bound
    mutating func int(below bound: Int) -> Int {
        precondition(bound > 0)
        return Int(next() % UInt64(bound))
    }

    mutating func pick<T>(_ items: [T]) -> T {
        items[int(below: items.count)]
    }
}
