import AppKit
import SwiftUI

/// What the settings window can ask the app to do. The controller owns the
/// state; the window only shows it and reports changes.
@MainActor
protocol SettingsActions: AnyObject {
    func setClearAfter(seconds: Double)
    func setLaunchAtLogin(_ enabled: Bool)
    func setPasteGuard(_ enabled: Bool)
    func openAccessibilitySettings()
    func addAllowedApp(bundleID: String)
    func removeAllowedApps(_ bundleIDs: Set<String>)
    func resetAllowedApps()
}

@MainActor
final class SettingsModel: ObservableObject {
    struct AllowedApp: Identifiable {
        let id: String  // bundle id
        let name: String
        let icon: NSImage?
        var installed: Bool { icon != nil }
    }

    /// Timer choices, in seconds. A value set with `defaults write` is added to the list.
    static let clearAfterChoices: [Double] = [10, 30, 60, 120, 300]

    @Published var clearAfterSeconds: Double = 30
    @Published var launchAtLogin = false
    @Published var launchNeedsApproval = false
    @Published var launchError: String?
    @Published var pasteGuardOn = false
    @Published var pasteGuardWaiting = false
    @Published var allowedApps: [AllowedApp] = []

    weak var actions: SettingsActions?

    /// Looks up names and icons for the allowed bundle ids. Installed apps first, by name.
    func setAllowedApps(_ ids: [String]) {
        let workspace = NSWorkspace.shared
        allowedApps = ids.map { id in
            guard let url = workspace.urlForApplication(withBundleIdentifier: id) else {
                return AllowedApp(id: id, name: id, icon: nil)
            }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            return AllowedApp(id: id, name: name, icon: workspace.icon(forFile: url.path))
        }
        .sorted {
            if $0.installed != $1.installed { return $0.installed }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

// MARK: Window

@MainActor
final class SettingsWindowController {
    private let model: SettingsModel
    private var window: NSWindow?

    init(model: SettingsModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Dwindle Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        // Dwindle has no Dock icon, so bring it forward or the window opens behind others.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: Views

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TabView {
            GeneralSettings(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            AllowedAppsSettings(model: model)
                .tabItem { Label("Allowed Apps", systemImage: "checkmark.shield") }
        }
        .frame(width: 480, height: 400)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: SettingsModel

    private var choices: [Double] {
        let all = SettingsModel.clearAfterChoices
        return all.contains(model.clearAfterSeconds) ? all : (all + [model.clearAfterSeconds]).sorted()
    }

    var body: some View {
        Form {
            Section {
                Picker("Clear secrets after", selection: Binding(
                    get: { model.clearAfterSeconds },
                    set: { model.actions?.setClearAfter(seconds: $0) }
                )) {
                    ForEach(choices, id: \.self) { Text(Self.describe($0)).tag($0) }
                }
                Text("Applies to the next secret you copy.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Paste guard", isOn: Binding(
                    get: { model.pasteGuardOn },
                    set: { model.actions?.setPasteGuard($0) }
                ))
                Text("Holds ⌘V when a secret is on the clipboard and the app isn't on your allowed list. Needs the Accessibility permission.")
                    .font(.caption).foregroundStyle(.secondary)
                if model.pasteGuardWaiting {
                    HStack {
                        Label("Waiting for Accessibility permission", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Settings…") { model.actions?.openAccessibilitySettings() }
                    }
                }
            }

            Section {
                Toggle("Launch Dwindle at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.actions?.setLaunchAtLogin($0) }
                ))
                if model.launchNeedsApproval {
                    HStack {
                        Label("Approve Dwindle in Login Items", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Settings…") { LaunchAtLogin.openLoginItemsSettings() }
                    }
                }
                if let error = model.launchError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    static func describe(_ seconds: Double) -> String {
        if seconds >= 60, seconds.truncatingRemainder(dividingBy: 60) == 0 {
            let minutes = Int(seconds / 60)
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        return seconds == seconds.rounded() ? "\(Int(seconds)) seconds" : "\(seconds) seconds"
    }
}

private struct AllowedAppsSettings: View {
    @ObservedObject var model: SettingsModel
    @State private var selection = Set<String>()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The paste guard lets secrets into these apps without asking.")
                .font(.callout).foregroundStyle(.secondary)
            List(model.allowedApps, selection: $selection) { app in
                HStack(spacing: 8) {
                    if let icon = app.icon {
                        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "app.dashed").frame(width: 20, height: 20)
                            .foregroundStyle(.tertiary)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name)
                        Text(app.installed ? app.id : "Not installed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .opacity(app.installed ? 1 : 0.6)
                .accessibilityElement(children: .combine)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .onDeleteCommand { remove() }

            HStack(spacing: 6) {
                Button { addApp() } label: { Image(systemName: "plus") }
                    .help("Add an app")
                    .accessibilityLabel("Add an app")
                Button { remove() } label: { Image(systemName: "minus") }
                    .help("Remove the selected apps")
                    .accessibilityLabel("Remove the selected apps")
                    .disabled(selection.isEmpty)
                Spacer()
                Button("Reset to Defaults") {
                    selection.removeAll()
                    model.actions?.resetAllowedApps()
                }
            }
        }
        .padding()
    }

    private func remove() {
        guard !selection.isEmpty else { return }
        model.actions?.removeAllowedApps(selection)
        selection.removeAll()
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.title = "Add an Allowed App"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier {
                model.actions?.addAllowedApp(bundleID: id)
            }
        }
    }
}
