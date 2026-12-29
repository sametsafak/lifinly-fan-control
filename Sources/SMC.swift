import IOKit
import Foundation

/// Talks to AppleSMC through a raw 80-byte struct.
final class SMC {
    private var conn: io_connect_t = 0
    /// A key's size and type never change, so they aren't queried on every read.
    private var infos: [String: (size: UInt32, type: UInt32)] = [:]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        defer { IOObjectRelease(service) }
        guard service != 0, IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }

    // Offsets: key 0, size 28, type 32, result 40, command 42, data32 44, bytes 48
    private func call(_ input: [UInt8]) -> [UInt8]? {
        var output = [UInt8](repeating: 0, count: 80)
        var size = 80
        let status = IOConnectCallStructMethod(conn, 2, input, 80, &output, &size)
        return status == kIOReturnSuccess && output[40] == 0 ? output : nil
    }

    private func request(_ key: UInt32, _ command: UInt8, size: UInt32 = 0, data32: UInt32 = 0) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 80)
        b.withUnsafeMutableBytes {
            $0.storeBytes(of: key, toByteOffset: 0, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: 28, as: UInt32.self)
            $0.storeBytes(of: data32, toByteOffset: 44, as: UInt32.self)
        }
        b[42] = command
        return b
    }

    private func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    private func info(_ key: String) -> (size: UInt32, type: UInt32)? {
        if let known = infos[key] { return known }
        guard let o = call(request(code(key), 9)) else { return nil }
        let new = o.withUnsafeBytes { ($0.load(fromByteOffset: 28, as: UInt32.self), $0.load(fromByteOffset: 32, as: UInt32.self)) }
        infos[key] = new
        return new
    }

    func read(_ key: String) -> Double? {
        guard let i = info(key), i.size <= 32, let o = call(request(code(key), 5, size: i.size)) else { return nil }
        let bytes = o[48..<48 + Int(i.size)]
        if i.type == code("flt ") {
            return Double(Array(bytes).withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        }
        return bytes.reduce(0) { $0 * 256 + Double($1) }
    }

    /// Writing only works as root.
    @discardableResult
    func write(_ key: String, _ value: Double) -> Bool {
        guard let i = info(key), i.size <= 32 else { return false }
        var b = request(code(key), 6, size: i.size)
        if i.type == code("flt ") {
            withUnsafeBytes(of: Float(value)) { b.replaceSubrange(48..<52, with: $0) }
        } else {
            b[48] = UInt8(value)
        }
        return call(b) != nil
    }

    func keys() -> [String] {
        (0..<UInt32(read("#KEY") ?? 0)).compactMap { index in
            guard let o = call(request(0, 8, data32: index)) else { return nil }
            let k = o.withUnsafeBytes { $0.load(as: UInt32.self) }
            return String(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: k >> $0) }, encoding: .ascii)
        }
    }

    var fanCount: Int { Int(read("FNum") ?? 0) }
}
