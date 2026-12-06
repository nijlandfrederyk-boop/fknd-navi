import Foundation
import zlib

enum GzipDecoder {
    enum Failure: Error {
        case invalid
        case zlib(Int32)
    }

    static func decompress(_ input: Data) throws -> Data {
        if let first = input.first, first == UInt8(ascii: "<") {
            return input
        }
        guard input.count > 2 else { throw Failure.invalid }

        var stream = z_stream()
        let code = inflateInit2_(&stream, 47, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard code == Z_OK else { throw Failure.zlib(code) }
        defer { inflateEnd(&stream) }

        return try input.withUnsafeBytes { raw in
            guard let address = raw.bindMemory(to: UInt8.self).baseAddress else { throw Failure.invalid }
            stream.next_in = UnsafeMutablePointer(mutating: address)
            stream.avail_in = uInt(input.count)
            var output = Data()
            let chunk = 65_536
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
            defer { buffer.deallocate() }
            while true {
                stream.next_out = buffer
                stream.avail_out = uInt(chunk)
                let status = inflate(&stream, Z_NO_FLUSH)
                let count = chunk - Int(stream.avail_out)
                if count > 0 {
                    output.append(buffer, count: count)
                }
                if status == Z_STREAM_END { return output }
                if status != Z_OK { throw Failure.zlib(status) }
            }
        }
    }
}
