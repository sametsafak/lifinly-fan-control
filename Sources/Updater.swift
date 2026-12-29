// Updates from GitHub releases. Only installs an app signed by the same Developer ID and newer than this one.
import AppKit
import Security

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Status { case idle, checking, current, available, installing, failed }
    @Published private(set) var status = Status.idle
    /// Version of the newer release, if any.
    @Published private(set) var latest: String?
    /// Last time GitHub answered, kept across launches.
    @Published private(set) var lastCheck = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date {
        didSet { UserDefaults.standard.set(lastCheck, forKey: "lastUpdateCheck") }
    }
    @Published var automatic = UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "autoUpdate"); if automatic { Task { await check() } } }
    }
    /// False while the user is looking at the app, so it isn't restarted under them.
    var canRestart: () -> Bool = { true }
    /// Shows the bubble under the menu bar icon: a waiting update, or one just installed.
    var announce: (_ updated: Bool) -> Void = { _ in }
    private var announced: String?

    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    private let release = URL(string: "https://api.github.com/repos/sametsafak/lifinly-fan-control/releases/latest")!
    private let page = URL(string: "https://github.com/sametsafak/lifinly-fan-control/releases/latest")!
    private var download: URL?
    private var checked = Date.distantPast
    private var timer: Timer?

    func start() {
        // Before the first check, which sets lastCheck.
        let updated = isUpdated()
        ask()
        if updated { announce(true) }
        // Checks every 6 hours; a found update waits until a restart wouldn't interrupt anything.
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.automatic else { return }
                if Date().timeIntervalSince(self.checked) > 6 * 3600 { Task { await self.check() } }
                else if self.status == .available, self.canRestart() { Task { await self.install() } }
            }
        }
        timer?.tolerance = 60
        if automatic { Task { await check() } }
    }

    /// The window or panel was closed: install a waiting update right away.
    func closed() {
        Task {
            // The panel closes just before the window opens from it.
            try? await Task.sleep(for: .seconds(1))
            if automatic, status == .available, canRestart() { await install() }
        }
    }

    /// True on the first launch of a newer version.
    private func isUpdated() -> Bool {
        // 1.1.3 didn't remember its version, but it did save the last check time.
        let previous = UserDefaults.standard.string(forKey: "lastVersion") ?? (lastCheck == nil ? nil : "0")
        UserDefaults.standard.set(version, forKey: "lastVersion")
        return previous.map { version.compare($0, options: .numeric) == .orderedDescending } ?? false
    }

    /// Asked once; automatic is the default answer.
    private func ask() {
        guard UserDefaults.standard.object(forKey: "autoUpdate") == nil else { return }
        let alert = NSAlert()
        alert.messageText = L("Otomatik güncelleme açılsın mı?", "Turn on automatic updates?")
        alert.informativeText = L("Yeni sürüm çıkınca arka planda indirilir, kurulur ve uygulama yeniden açılır. Ayarlar'dan değiştirebilirsin.",
                                  "New versions are downloaded and installed in the background, then the app reopens. You can change this in Settings.")
        alert.addButton(withTitle: L("Aç", "Turn on"))
        alert.addButton(withTitle: L("Hayır", "No"))
        NSApp.activate(ignoringOtherApps: true)
        automatic = alert.runModal() == .alertFirstButtonReturn
    }

    func check() async {
        guard status != .checking, status != .installing else { return }
        status = .checking
        checked = Date()
        struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let tag_name: String
            let assets: [Asset]
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: release)
            let found = try JSONDecoder().decode(Release.self, from: data)
            let tag = String(found.tag_name.drop { $0 == "v" })
            lastCheck = Date()
            guard isNewer(tag), let asset = found.assets.first(where: { $0.name == "Fan-Control.zip" }) else {
                latest = nil
                status = .current
                return
            }
            latest = tag
            download = asset.browser_download_url
            status = .available
            if automatic, canRestart() { await install() }
            else if announced != tag { announced = tag; announce(false) }
        } catch {
            status = .failed
        }
    }

    /// Downloads, verifies, swaps the app bundle and relaunches.
    /// `manual`: the user pressed the button, so restart even though they're looking at the app.
    func install(manual: Bool = false) async {
        guard let download, status != .installing else { return }
        let app = Bundle.main.bundleURL
        let fm = FileManager.default
        status = .installing
        var work: URL?
        defer { if let work { try? fm.removeItem(at: work) } }
        do {
            // Same volume as the app, so the swap is a rename.
            let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            work = dir
            let (file, _) = try await URLSession.shared.download(from: download)
            let zip = dir.appendingPathComponent("update.zip")
            try fm.moveItem(at: file, to: zip)
            try await run("/usr/bin/ditto", "-x", "-k", zip.path, dir.path)
            let new = dir.appendingPathComponent("Lifinly Fan Control.app")
            guard isTrusted(new),
                  let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist")),
                  let v = info["CFBundleShortVersionString"] as? String, isNewer(v) else { throw CocoaError(.fileReadCorruptFile) }
            // The user may have opened the window while it was downloading.
            if !manual, automatic, !canRestart() { status = .available; return }
            _ = try fm.replaceItemAt(app, withItemAt: new)
            relaunch(app)
        } catch {
            status = .failed
            // Not writable (or run from a disk image): leave it to the user.
            if !fm.isWritableFile(atPath: app.deletingLastPathComponent().path) { NSWorkspace.shared.open(page) }
        }
    }

    private func isNewer(_ other: String) -> Bool { other.compare(version, options: .numeric) == .orderedDescending }

    private func isTrusted(_ app: URL) -> Bool {
        let rule = "anchor apple generic and identifier \"local.fanim\" and certificate leaf[subject.OU] = \"8XN4WVY2ZY\""
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private func run(_ tool: String, _ arguments: String...) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.terminationHandler = {
                if $0.terminationStatus == 0 { done.resume() } else { done.resume(throwing: CocoaError(.fileReadCorruptFile)) }
            }
            do { try process.run() } catch { done.resume(throwing: error) }
        }
    }

    /// A shell waits for this process to exit, then opens the new app.
    private func relaunch(_ app: URL) {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.2; done; open \"$1\"", "\(getpid())", app.path]
        try? shell.run()
        NSApp.terminate(nil)
    }
}
