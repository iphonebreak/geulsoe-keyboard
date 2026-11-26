import Foundation
import TadakDomain

/// 번들 `words.tdw`(FrequencyWords ko_50k 파생, 데이터 CC-BY-SA-4.0)의 추천단어 사전.
///
/// 자모 키 바이트 순으로 정렬된 인덱스를 이진 탐색해 접두 일치 범위를 찾고,
/// 범위를 순회하며 빈도 상위 후보를 고른다. 파일은 mmap(`.mappedIfSafe`) — 조회가 닿는
/// 페이지만 물리 메모리에 올라온다. 포맷·생성: `tools/convert_words.py`
/// (헤더 16B + 엔트리 16B×N + 자모/단어 UTF-8 블롭).
public struct BundledWordDictionary: WordDictionary {

    private static let headerSize = 16
    private static let entrySize = 16
    /// 짧은 접두(예: 첫 음절)의 범위 폭주 방지 상한. mmap 순차 읽기라 이 상한까지도 μs 급.
    private static let scanLimit = 8000

    private let data: Data?
    private let wordCount: Int
    private let blobStart: Int

    /// - Parameter bundle: nil이면 패키지 리소스 번들 (테스트에서만 바꾼다)
    public init(bundle: Bundle? = nil) {
        self.init(url: (bundle ?? .module).url(forResource: "words", withExtension: "tdw"))
    }

    /// 다른 번들 사전(B5 C9 — 영어 `words-en`). 포맷은 같다 — 조회는 키 바이트 접두라 ASCII 소문자 키에도 그대로 동작한다
    /// (`candidates(jamoPrefix:)`의 이름은 한글 자모 키에서 왔지만 뜻은 「키 접두」다)
    public init(resource: String, bundle: Bundle? = nil) {
        self.init(url: (bundle ?? .module).url(forResource: resource, withExtension: "tdw"))
    }

    /// 테스트 주입용. 파일이 없거나 형식이 깨졌으면 모든 조회가 빈 배열인 빈 사전이 된다.
    init(url: URL?) {
        guard let url,
              let mapped = try? Data(contentsOf: url, options: .mappedIfSafe),
              mapped.count >= Self.headerSize,
              mapped.prefix(4).elementsEqual("TDWD".utf8)
        else {
            data = nil
            wordCount = 0
            blobStart = 0
            return
        }
        let version = mapped.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
        }
        let count = Int(mapped.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self))
        })
        let start = Int(mapped.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self))
        })
        guard version == 1, count > 0,
              start == Self.headerSize + count * Self.entrySize,
              mapped.count >= start
        else {
            data = nil
            wordCount = 0
            blobStart = 0
            return
        }
        data = mapped
        wordCount = count
        blobStart = start
    }

    public func candidates(jamoPrefix: String, limit: Int) -> [WordCandidate] {
        guard let data, limit > 0, !jamoPrefix.isEmpty else { return [] }
        let prefix = Array(jamoPrefix.utf8)
        let count = wordCount
        let blobStart = blobStart
        let total = data.count

        return data.withUnsafeBytes { raw -> [WordCandidate] in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self)
            else { return [] }
            func u16(_ offset: Int) -> Int {
                Int(UInt16(base[offset]) | UInt16(base[offset + 1]) << 8)
            }
            func u32(_ offset: Int) -> Int {
                Int(UInt32(base[offset]) | UInt32(base[offset + 1]) << 8
                    | UInt32(base[offset + 2]) << 16 | UInt32(base[offset + 3]) << 24)
            }
            func jamo(_ index: Int) -> (start: Int, length: Int) {
                let entry = Self.headerSize + index * Self.entrySize
                return (blobStart + u32(entry), u16(entry + 4))
            }
            /// 엔트리의 자모 키가 접두보다 사전순으로 앞서는가 (lower bound 판정)
            func isLess(_ index: Int) -> Bool {
                let (start, length) = jamo(index)
                guard start + length <= total else { return false }
                var i = 0
                while i < length && i < prefix.count {
                    if base[start + i] != prefix[i] { return base[start + i] < prefix[i] }
                    i += 1
                }
                return length < prefix.count
            }
            func hasPrefix(_ index: Int) -> Bool {
                let (start, length) = jamo(index)
                guard length >= prefix.count, start + length <= total else { return false }
                for i in 0..<prefix.count where base[start + i] != prefix[i] { return false }
                return true
            }

            var low = 0
            var high = count
            while low < high {
                let mid = (low + high) / 2
                if isLess(mid) { low = mid + 1 } else { high = mid }
            }

            // 접두 일치 범위를 순회하며 빈도 상위 limit개 선별
            var best: [(frequency: Int, index: Int)] = []
            var index = low
            var scanned = 0
            while index < count, scanned < Self.scanLimit, hasPrefix(index) {
                let frequency = u32(Self.headerSize + index * Self.entrySize + 12)
                if best.count < limit {
                    best.append((frequency, index))
                    best.sort { $0.frequency > $1.frequency }
                } else if frequency > best[best.count - 1].frequency {
                    best[best.count - 1] = (frequency, index)
                    best.sort { $0.frequency > $1.frequency }
                }
                index += 1
                scanned += 1
            }

            return best.compactMap { item in
                let entry = Self.headerSize + item.index * Self.entrySize
                let start = blobStart + u32(entry + 8)
                let length = u16(entry + 6)
                guard start + length <= total,
                      let word = String(bytes: raw[start..<(start + length)], encoding: .utf8)
                else { return nil }
                return WordCandidate(word: word, frequency: UInt32(item.frequency))
            }
        }
    }

    /// 키가 정확히 같은 항목이 있나(v1.5.0 영어 학습 「사전에 없는 단어만」) — 키 정렬 배열의 이분 탐색, 바이트 비교.
    /// `candidates`와 달리 빈도 상한·`scanLimit`에 걸리지 않는다(접두가 같은 더 잦은 단어가 많아도 정확히 답한다)
    /// 항목이 하나도 없다 — 파일이 없거나 머리말이 깨져 읽지 못했다(영어 학습은 이때 배우지 않는다)
    public var isEmpty: Bool { data == nil || wordCount == 0 }

    public func containsKey(_ key: String) -> Bool {
        guard let data, !key.isEmpty else { return false }
        let target = Array(key.utf8)
        let count = wordCount
        let blobStart = blobStart
        let total = data.count
        return data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            /// -1 = 엔트리 키 < 찾는 키, 0 = 같음, 1 = 큼
            func compare(_ index: Int) -> Int {
                let entry = Self.headerSize + index * Self.entrySize
                let start = blobStart + Int(UInt32(base[entry]) | UInt32(base[entry + 1]) << 8
                                            | UInt32(base[entry + 2]) << 16 | UInt32(base[entry + 3]) << 24)
                let length = Int(UInt16(base[entry + 4]) | UInt16(base[entry + 5]) << 8)
                guard start + length <= total else { return 1 }
                var i = 0
                while i < length && i < target.count {
                    if base[start + i] != target[i] { return base[start + i] < target[i] ? -1 : 1 }
                    i += 1
                }
                return length == target.count ? 0 : (length < target.count ? -1 : 1)
            }
            var low = 0
            var high = count
            while low < high {
                let mid = (low + high) / 2
                switch compare(mid) {
                case 0: return true
                case -1: low = mid + 1
                default: high = mid
                }
            }
            return false
        }
    }
}

/// App Group을 통한 사용자 학습 단어 저장소.
///
/// 키보드가 App Group에 쓰는 데이터 중 하나다 — 쓰기는 Full Access가 있어야 지속되며,
/// 권한이 없으면 조용히 무시된다 (`UserDefaults`는 실패를 보고하지 않아 반환값이
/// 지속을 보장하지 못한다). 그 경우 학습은 세션 메모리에만 남는다. 읽기는 권한 무관.
/// **영어 학습(v1.5.0)은 같은 모양의 둘째 키**(`english(suiteName:)`)다 — 한글과 상한·초기화를 섞지 않는다.
public struct AppGroupUserWordRepository: UserWordRepository {

    static let hangulKey = "keyboard.userWords"
    static let englishKey = "keyboard.userWords.en"
    private let suiteName: String
    private let storageKey: String

    public init(suiteName: String = AppGroupSettingsRepository.appGroupIdentifier) {
        self.init(suiteName: suiteName, storageKey: Self.hangulKey)
    }

    private init(suiteName: String, storageKey: String) {
        self.suiteName = suiteName
        self.storageKey = storageKey
    }

    /// 영어 학습 단어(v1.5.0) — 키는 소문자 조회 키, 상한은 엔진이 쥔다(한글과 따로 400)
    public static func english(
        suiteName: String = AppGroupSettingsRepository.appGroupIdentifier
    ) -> AppGroupUserWordRepository {
        AppGroupUserWordRepository(suiteName: suiteName, storageKey: englishKey)
    }

    public func load() -> [String: Int] {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: storageKey),
              let counts = try? JSONDecoder().decode([String: Int].self, from: data)
        else {
            return [:]
        }
        return counts
    }

    @discardableResult
    public func save(_ counts: [String: Int]) -> Bool {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(counts) else { return false }
        defaults.set(data, forKey: storageKey)
        return true
    }
}
