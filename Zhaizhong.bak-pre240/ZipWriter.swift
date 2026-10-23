import Foundation

/// 最小 ZIP 写入器：全部 store(0)，xlsx 合法且 Excel/Numbers 可打开。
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

    mutating func add(_ name: String, _ text: String) {
        let nameBytes = [UInt8](name.utf8)
        let payload = [UInt8](text.utf8)
        let crc = Self.crc32(payload)
        let offset = out.count

        out += Self.le32(0x0403_4B50)
        out += Self.le16(20)
        out += Self.le16(0)
        out += Self.le16(0)          // store
        out += Self.le16(0)
        out += Self.le16(0)
        out += Self.le32(Int(crc))
        out += Self.le32(payload.count)
        out += Self.le32(payload.count)
        out += Self.le16(nameBytes.count)
        out += Self.le16(0)
        out += nameBytes
        out += payload

        central += Self.le32(0x0201_4B50)
        central += Self.le16(20)
        central += Self.le16(20)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le16(0)
        central += Self.le32(Int(crc))
        central += Self.le32(payload.count)
        central += Self.le32(payload.count)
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
