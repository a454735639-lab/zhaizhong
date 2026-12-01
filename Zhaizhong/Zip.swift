import Compression
import Foundation

enum ZipError: LocalizedError {
    case notArchive
    case missingEntry(String)
    case inflateFailed

    var errorDescription: String? {
        switch self {
        case .notArchive: return "不是有效的 xlsx 文件（zip 结构损坏）"
        case .missingEntry(let n): return "xlsx 内缺少 \(n)"
        case .inflateFailed: return "解压失败"
        }
    }
}

/// 最小 ZIP 读取器：只支持 store(0) / deflate(8)，够读 xlsx。
struct ZipReader {
    private struct Entry {
        let method: Int
        let compSize: Int
        let uncompSize: Int
        let localOffset: Int
    }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]

    init(data: Data) throws {
        let b = [UInt8](data)
        bytes = b
        guard b.count > 22 else { throw ZipError.notArchive }

        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int {
            Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24
        }

        var eocd = -1
        let lower = max(0, b.count - 65558)
        var i = b.count - 22
        while i >= lower {
            if u32(i) == 0x0605_4B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notArchive }

        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        for _ in 0..<count {
            guard p + 46 <= b.count, u32(p) == 0x0201_4B50 else { break }
            let nameLen = u16(p + 28)
            let extraLen = u16(p + 30)
            let commentLen = u16(p + 32)
            guard p + 46 + nameLen <= b.count else { break }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            entries[name] = Entry(
                method: u16(p + 10),
                compSize: u32(p + 20),
                uncompSize: u32(p + 24),
                localOffset: u32(p + 42)
            )
            p += 46 + nameLen + extraLen + commentLen
        }
        guard !entries.isEmpty else { throw ZipError.notArchive }
    }

    var names: [String] { Array(entries.keys) }

    func data(for name: String) throws -> Data {
        guard let e = entries[name] else { throw ZipError.missingEntry(name) }
        let lo = e.localOffset
        guard lo + 30 <= bytes.count else { throw ZipError.notArchive }
        let nameLen = Int(bytes[lo + 26]) | Int(bytes[lo + 27]) << 8
        let extraLen = Int(bytes[lo + 28]) | Int(bytes[lo + 29]) << 8
        let start = lo + 30 + nameLen + extraLen
        let end = start + e.compSize
        guard start >= 0, end <= bytes.count, start <= end else { throw ZipError.notArchive }
        let payload = Array(bytes[start..<end])

        if e.method == 0 { return Data(payload) }
        guard e.method == 8 else { throw ZipError.inflateFailed }
        // Apple 的 COMPRESSION_ZLIB 对 zip 的 method 8 是 raw DEFLATE；部分写入器带 zlib 头，故兜底一次
        if let out = Self.inflate(payload, e.uncompSize) { return Data(out) }
        if payload.count > 2, let out = Self.inflate(Array(payload[2...]), e.uncompSize) {
            return Data(out)
        }
        throw ZipError.inflateFailed
    }

    /// 单个条目解压后的体积上限
    private static let maxEntrySize = 256 << 20

    /// raw DEFLATE 解压。除了读 xlsx，也供 `ZipWriter` 做「压完再解开比对」的自校验。
    static func inflate(_ src: [UInt8], _ size: Int) -> [UInt8]? {
        guard !src.isEmpty else { return [] }
        // size 来自文件中央目录，属不可信输入：以压缩体积为基准收口，
        // 声明值只在不超过压缩比上限时才被采信。意外损坏的文件仍走正常路径，
        // 只有体积声明明显失真时才在这里失败（返回 nil -> inflateFailed）。
        let ratioCap = max(1 << 16, src.count * 1024)
        var cap = min(max(size, 1 << 12), min(ratioCap, Self.maxEntrySize))
        for _ in 0..<12 {
            var out = [UInt8](repeating: 0, count: cap)
            let n = src.withUnsafeBufferPointer { s -> Int in
                out.withUnsafeMutableBufferPointer { d -> Int in
                    guard let sb = s.baseAddress, let db = d.baseAddress else { return 0 }
                    return compression_decode_buffer(db, cap, sb, src.count, nil, COMPRESSION_ZLIB)
                }
            }
            if n > 0 && n < cap { return Array(out[0..<n]) }
            if n == cap {
                if cap >= Self.maxEntrySize { return nil }
                cap = min(cap * 2, Self.maxEntrySize)
                continue
            }
            return nil
        }
        return nil
    }
}
