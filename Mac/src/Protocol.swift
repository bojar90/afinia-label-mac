import Foundation

/// Network byte order throughout. The printer expects ZJS chunks with a
/// nested media table and one indexed raster. No captured jobs are needed.
enum L801Protocol {
    private static func word(_ n: Int) -> Data {
        var big = UInt32(truncatingIfNeeded: n).bigEndian
        return withUnsafeBytes(of: &big) { Data($0) }
    }

    private static func chunk(_ kind: Int, _ fields: [(Int, Int)], payload: Data = Data()) -> Data {
        var items = Data()
        for (key, value) in fields {
            items += word(12)
            items += word((key << 16) | 0x0100)
            items += word(value)
        }
        let size = 16 + items.count + payload.count
        var output = word(size) + word(kind) + word(fields.count)
        output += word((items.count << 16) | 0x5a5a)
        output += items
        output += payload
        return output
    }

    private static func tag(_ key: UInt8, _ content: Data) -> Data {
        Data([key]) + word(content.count) + content
    }

    private static func string(_ value: String) -> Data {
        Data(value.utf8) + Data([0])
    }

    private static func table(_ format: String, _ bytes: Data) -> Data {
        tag(20, Data([8])) + tag(21, string(format)) + tag(22, bytes)
    }

    // The mask repeats every three rows for each group of eight bytes.
    private static func mask() -> Data {
        var rows = Data()
        for i in 0..<12 {
            let stripe: UInt8 = [0xf0, 0xaa, 0xcc][i % 3]
            let active = i % 3 == (i < 6 ? 1 : 0)
            rows += Data([255, 255, stripe, stripe])
            rows += word(active ? -256 : 0)
        }
        return rows
    }

    static func header(media: Int, title: String, filename: String,
                       large: Bool, rgb: Data, dots: Data) -> Data {
        // Media metadata, color lookup and halftone screens.
        var tables = tag(11, Data([0])) + tag(12, Data(count: 8))
        tables += tag(13, string(filename))
        tables += tag(14, string(title))
        tables += tag(15, table("RGB17CMYK", rgb))
        tables += tag(16, table("HeightMajor", dots))
        var screen = tag(23, word(dots.count))
        screen += tag(24, word(0xdfdfffdf))
        screen += tag(25, word(0x1907e000))
        screen += tag(26, Data([8])) + tag(27, word(1))
        tables += tag(17, screen)
        var pattern = tag(28, mask()) + tag(29, word(0xcc33cc33))
        pattern += tag(30, word(7)) + tag(31, word(1))
        tables += tag(18, pattern)

        var profile = Data("BMT".utf8) + Data([2]) + Data(count: 12)
        profile += Data([1, 2, 1, 0, 0, 0, 1, 0])
        profile += tag(10, tables)

        // jobHeader applies the requested dimensions, copies and offsets
        // before use. Keep the two size families for existing profile caches.
        let width = large ? 3488 : 3168
        let height = large ? 11496 : 4724
        var header = Data("JZJZ".utf8)
        header += chunk(0, [(0x72, 1), (1, 0), (0x8504, 0), (0x850b, 0),
                             (0x8501, 0), (0x8503, 0), (0x8402, -1), (0x8407, 0), (0x8403, 1)])
        header += chunk(16, [], payload: profile)
        header += chunk(2, [(4, 1), (6, media), (10, 8), (11, large ? -4 : -2),
                            (3, large ? 512 : 519), (0x71, -4), (12, width), (13, height),
                            (8, 800), (9, 800), (5, 7)])
        header += chunk(13, [(0x6c, 0x0b0a09), (0x6e, 4), (12, width), (13, height),
                             (0x6f, 0x0803d80f)])
        return header
    }
}
