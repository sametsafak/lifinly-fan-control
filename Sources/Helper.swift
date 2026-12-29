// Small root helper: only sets the fan speed.
// Returns the fans to macOS if the app sends nothing for 10 seconds.
import Foundation

nonisolated(unsafe) var stop: sig_atomic_t = 0

@main
struct Helper {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3, let owner = uid_t(args[2]), let smc = SMC() else { exit(64) }
        let path = args[1]
        let fans = smc.fanCount
        var manual = false
        var last = Date()

        func auto() -> Bool {
            var ok = true
            for i in 0..<fans where !smc.write("F\(i)Md", 0) { ok = false }
            if ok { manual = false }
            return ok
        }

        func set(_ percent: Double) -> Bool {
            guard percent >= 0, percent <= 100 else { return false }
            manual = true
            for i in 0..<fans {
                guard let lo = smc.read("F\(i)Mn"), let hi = smc.read("F\(i)Mx"), hi > lo,
                      smc.write("F\(i)Md", 1),
                      smc.write("F\(i)Tg", lo + (hi - lo) * percent / 100) else { return false }
            }
            return fans > 0
        }

        signal(SIGTERM) { _ in stop = 1 }
        signal(SIGINT) { _ in stop = 1 }
        signal(SIGPIPE, SIG_IGN)
        _ = auto()

        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        unlink(path)
        var address = socketAddress(path)
        let bound = withSocketPointer(&address) { bind(server, $0, $1) }
        guard bound == 0, chown(path, owner, gid_t.max) == 0 || getuid() != 0,
              chmod(path, 0o600) == 0, listen(server, 4) == 0 else { exit(1) }

        while stop == 0 {
            var p = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
            if poll(&p, 1, 1000) > 0 {
                let client = accept(server, nil, nil)
                if client >= 0 {
                    var timeout = timeval(tv_sec: 1, tv_usec: 0)
                    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                    var uid: uid_t = 0, gid: gid_t = 0
                    var buffer = [UInt8](repeating: 0, count: 64)
                    if getpeereid(client, &uid, &gid) == 0, uid == owner {
                        let n = recv(client, &buffer, buffer.count, 0)
                        let words = String(decoding: buffer.prefix(max(n, 0)), as: UTF8.self)
                            .split(whereSeparator: \.isWhitespace)
                        var ok = false
                        if words.first == "auto" { ok = auto() }
                        if words.count == 2, words[0] == "set", let v = Double(words[1]) {
                            ok = set(v)
                            last = Date()
                        }
                        let reply = ok ? "ok" : "err"
                        _ = send(client, reply, reply.utf8.count, 0)
                    }
                    close(client)
                }
            }
            if manual && Date().timeIntervalSince(last) > 10 { _ = auto() }
        }
        _ = auto()
        unlink(path)
    }
}
