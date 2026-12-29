import Foundation

func socketAddress(_ path: String) -> sockaddr_un {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &a.sun_path) { raw in
        raw.copyBytes(from: path.utf8.prefix(raw.count - 1))
    }
    return a
}

func withSocketPointer<T>(_ a: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    withUnsafePointer(to: &a) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
}

let helperSocket = "/var/run/fanim.sock"

func sendHelper(_ command: String, path: String = helperSocket) -> Bool {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    defer { close(fd) }
    var timeout = timeval(tv_sec: 1, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    var address = socketAddress(path)
    guard withSocketPointer(&address, { connect(fd, $0, $1) }) == 0,
          send(fd, command, command.utf8.count, 0) > 0 else { return false }
    var buffer = [UInt8](repeating: 0, count: 8)
    let n = recv(fd, &buffer, buffer.count, 0)
    return n > 0 && String(decoding: buffer.prefix(n), as: UTF8.self) == "ok"
}
