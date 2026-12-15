// M0 spike. Polls NSPasteboard.general.changeCount and, on each change, prints:
// that a copy happened, the pasteboard type identifiers, whether the
// org.nspasteboard.ConcealedType marker is present, and the frontmost app's
// bundle id. It never prints, logs or stores pasteboard contents.
//
// --probe-read: also calls string(forType:) on non-concealed copies to see
// whether macOS gates programmatic reads. Only "nil"/"text" and the elapsed
// time are printed; the string is dropped immediately.
//
// --log-file <path>: also append each line to <path> right away. Output sent
// through `open --stdout` can arrive minutes late. Lines hold metadata only.

import AppKit

let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

let logFile: FileHandle? = {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: "--log-file"), i + 1 < args.count else { return nil }
    let path = args[i + 1]
    if !FileManager.default.fileExists(atPath: path) {
        FileManager.default.createFile(atPath: path, contents: nil)
    }
    let handle = FileHandle(forWritingAtPath: path)
    handle?.seekToEndOfFile()
    return handle
}()

func log(_ message: String) {
    let stamp = ISO8601DateFormatter.string(
        from: Date(), timeZone: .current, formatOptions: [.withFullTime, .withFractionalSeconds])
    let line = "[\(stamp)] \(message)"
    print(line)
    fflush(stdout)
    logFile?.write(Data((line + "\n").utf8))
}

@available(macOS 15.4, *)
func describe(_ behavior: NSPasteboard.AccessBehavior) -> String {
    switch behavior {
    case .default: return "default"
    case .ask: return "ask"
    case .alwaysAllow: return "alwaysAllow"
    case .alwaysDeny: return "alwaysDeny"
    @unknown default: return "unknown(\(behavior.rawValue))"
    }
}

func accessBehaviorDescription(_ pasteboard: NSPasteboard) -> String {
    if #available(macOS 15.4, *) {
        return describe(pasteboard.accessBehavior)
    }
    return "n/a (pre-15.4)"
}

@MainActor
final class SpikeController: NSObject {
    private let pasteboard = NSPasteboard.general
    private let probeRead: Bool
    private var lastChangeCount: Int
    private var timer: Timer?
    private var statusItem: NSStatusItem?

    init(probeRead: Bool) {
        self.probeRead = probeRead
        self.lastChangeCount = NSPasteboard.general.changeCount
        super.init()
    }

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(
            systemSymbolName: "doc.on.clipboard", accessibilityDescription: "dwindle spike")
        let menu = NSMenu()
        menu.addItem(
            withTitle: "Quit dwindle spike", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        let os = ProcessInfo.processInfo.operatingSystemVersionString
        log(
            "started macOS=\(os) bundle=\(Bundle.main.bundleIdentifier ?? "none") "
                + "changeCount=\(lastChangeCount) accessBehavior=\(accessBehaviorDescription(pasteboard)) "
                + "probeRead=\(probeRead)")

        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        let types = pasteboard.types ?? []
        let concealed = types.contains(concealedType)
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        log(
            "copy changeCount=\(count) concealed=\(concealed) frontmost=\(frontmost) "
                + "accessBehavior=\(accessBehaviorDescription(pasteboard)) "
                + "types=\(types.map(\.rawValue))")

        if probeRead && !concealed {
            probe()
        }
    }

    private func probe() {
        let start = DispatchTime.now()
        let gotText = pasteboard.string(forType: .string) != nil  // value discarded here
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
        log(
            "probe string(forType:) -> \(gotText ? "text" : "nil") in \(String(format: "%.1f", ms)) ms "
                + "accessBehavior=\(accessBehaviorDescription(pasteboard))")
    }
}

let probeRead = CommandLine.arguments.contains("--probe-read")
    || UserDefaults.standard.bool(forKey: "ProbeRead")

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
let controller = SpikeController(probeRead: probeRead)
controller.start()
app.run()
