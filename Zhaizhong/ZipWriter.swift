import Compression
import Foundation

/// 最小 ZIP 写入器。
///
/// 每个条目先试 deflate(8)，失败或压缩后反而更大时退化为 store(0)。
/// 压缩结果会用自家读端（`ZipReader.inflate`）回解一次再比对原始字节：
/// 只有往返一致才采用 deflate —— 万一某代系统上压缩器行为与预期不符，
/// 这里会自动落回 store，绝不会产出「结构合法但 Excel 打不开」的坏包。
struct ZipWriter {
    private var out: [UInt8] = []
    private var central: [UInt8] = []
    private var count = 0

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
            return c
        }
    }()

    private static func crc32(_ b: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for x in b { c = crcTable[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    private static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    private static func le32(_ v: Int) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    /// raw DEFLATE 压缩（与 `ZipReader` 读 method 8 用的是同一个算法）
    private static func deflate(_ src: [UInt8]) -> [UInt8]? {
        guard !src.isEmpty else { return nil }
        // deflate 最坏情况略大于输入，留出余量后仍不够就当失败（退化 store）
        let cap = src.count + src.count / 8 + 1024
        var dst = [UInt8](repeating: 0, count: cap)
        let n = src.withUnsafeBufferPointer { s -> Int in
            dst.withUnsafeMutableBufferPointer { d -> Int in
                guard let sb = s.baseAddress, let db = d.baseAddress else { return 0 }
                return compression_encode_buffer(db, cap, sb, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n > 0, n < cap else { return nil }
        return Array(dst[0..<n])
    }

    mutating func add(_ name: String, _ text: String) {
        let nameBytes = [UInt8](name.utf8)
        let raw = [UInt8](text.utf8)
        let crc = Self.crc32(raw)
        let offset = out.count

        var method = 0
        var payload = raw
        if let z = Self.deflate(raw), z.count < raw.count,
           let back = ZipReader.inflate(z, raw.count), back == raw {
            method = 8
            payload = z
        }

        out += Self.le32(0x0403_4B50)
        out += Self.le16(20)
        out += Self.le16(0)
        out += Self.le16(method)
        out += Self.le16(0)
        out += Self.le16(0)
        out += Self.le32(Int(crc))
        out += Self.le32(payload.count)   // 压缩后大小
        out += Self.le32(raw.count)       // 原始大小
        out += Self.le16(nameBytes.count)
        out += Self.le16(0)
        out += nameBytes
        out += payload

        central += Self.le32(0x0201_4B50)
        central += Self.le16(20)
        central += Self.le16(20)
        central += Self.le16(0)
        central += Self.le16(method)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le32(Int(crc))
        central += Self.le32(payload.count)
        central += Self.le32(raw.count)
        central += Self.le16(nameBytes.count)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le32(0)
        central += Self.le32(offset)
        central += nameBytes
        count += 1
    }

    func finish() -> Data {
        var end: [UInt8] = []
        let cdStart = out.count
        end += Self.le32(0x0605_4B50)
        end += Self.le16(0)
        end += Self.le16(0)
        end += Self.le16(count)
        end += Self.le16(count)
        end += Self.le32(central.count)
        end += Self.le32(cdStart)
        end += Self.le16(0)
        return Data(out + central + end)
    }
}
