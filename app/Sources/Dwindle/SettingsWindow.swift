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

    /// True from the first launch until Dwindle quits.
    @Published var showWelcome = false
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

    func show(page: SettingsPage = .general) {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model, page: page))
            // The content runs under the transparent title bar, so don't add space for it.
            hosting.safeAreaRegions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "Dwindle Settings"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 680, height: 460))
            window.center()
            self.window = window
        }
        // Dwindle has no Dock icon, so bring it forward or the window opens behind others.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: Pages

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, pasteGuard, allowedApps, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .pasteGuard: "Paste Guard"
        case .allowedApps: "Allowed Apps"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .pasteGuard: "hand.raised.fill"
        case .allowedApps: "checkmark.shield.fill"
        case .about: "info"
        }
    }

    var color: Color {
        switch self {
        case .general, .about: Color(nsColor: .systemGray)
        case .pasteGuard: Brand.ember
        case .allowedApps: Brand.rose
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var page: SettingsPage

    init(model: SettingsModel, page: SettingsPage = .general) {
        self.model = model
        _page = State(initialValue: page)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    IconTile(page: page, size: 26)
                    Text(page.title).font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 4)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 680, height: 460)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(.general)
            heading("Protection")
            row(.pasteGuard)
            row(.allowedApps)
            heading("Dwindle")
            row(.about)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 48)  // clear of the window's close button
        .frame(width: 190)
        .background(SidebarMaterial())
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.callout.weight(.medium)).foregroundStyle(.secondary)
            .padding(.leading, 8)
            .padding(.top, 16)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    /// A button rather than a `List` row: a list paints its selection in the
    /// system accent colour, which fights with the tiles.
    private func row(_ item: SettingsPage) -> some View {
        Button { page = item } label: {
            HStack(spacing: 8) {
                IconTile(page: item, size: 22)
                Text(item.title)
                Spacer(minLength: 0)
                if item == .pasteGuard, model.pasteGuardWaiting {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Needs permission")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                Color.primary.opacity(page == item ? 0.1 : 0),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(page == item ? .isSelected : [])
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .general: GeneralPage(model: model)
        case .pasteGuard: PasteGuardPage(model: model, showAllowedApps: { page = .allowedApps })
        case .allowedApps: AllowedAppsPage(model: model)
        case .about: AboutPage()
        }
    }
}

/// White symbol on a rounded, coloured tile.
private struct IconTile: View {
    let page: SettingsPage
    let size: CGFloat

    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A setting's name with a one-line explanation under it.
private struct SettingLabel: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Something macOS needs from the user, with the button that takes them there.
private struct PermissionRow: View {
    let text: String
    let action: () -> Void

    var body: some View {
        HStack {
            Label {
                Text(text)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Spacer()
            Button("Open System Settings…", action: action)
        }
    }
}

// MARK: General

private struct WelcomeRow: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Dwindle is running").font(.headline)
                Text("Look for \(Image(systemName: "doc.on.clipboard")) in the menu bar. If it's hidden, open Dwindle again to get back here.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct GeneralPage: View {
    @ObservedObject var model: SettingsModel

    private var choices: [Double] {
        let all = SettingsModel.clearAfterChoices
        return all.contains(model.clearAfterSeconds) ? all : (all + [model.clearAfterSeconds]).sorted()
    }

    var body: some View {
        Form {
            if model.showWelcome {
                Section { WelcomeRow() }
            }
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    SettingLabel(
                        title: "Clear secrets after",
                        detail: "Dwindle empties the clipboard when the time is up, unless you've copied something new.")
                    Picker("Clear secrets after", selection: Binding(
                        get: { model.clearAfterSeconds },
                        set: { model.actions?.setClearAfter(seconds: $0) }
                    )) {
                        ForEach(choices, id: \.self) { Text(Self.describe($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .tint(Brand.ember)
                    .labelsHidden()
                }
                .padding(.vertical, 2)
            } footer: {
                Text("A new time applies to the next secret you copy.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Toggle(isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.actions?.setLaunchAtLogin($0) }
                )) {
                    SettingLabel(title: "Launch at login", detail: "Start Dwindle when you log in to your Mac.")
                }
                .tint(Brand.ember)
                if model.launchNeedsApproval {
                    PermissionRow(text: "Approve Dwindle in Login Items") { LaunchAtLogin.openLoginItemsSettings() }
                }
                if let error = model.launchError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    static func describe(_ seconds: Double) -> String {
        if seconds >= 60, seconds.truncatingRemainder(dividingBy: 60) == 0 {
            return "\(Int(seconds / 60)) min"
        }
        return seconds == seconds.rounded() ? "\(Int(seconds)) s" : "\(seconds) s"
    }
}

// MARK: Paste guard

private struct PasteGuardPage: View {
    @ObservedObject var model: SettingsModel
    let showAllowedApps: () -> Void

    private var allowedCount: Int { model.allowedApps.filter(\.installed).count }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { model.pasteGuardOn },
                    set: { model.actions?.setPasteGuard($0) }
                )) {
                    SettingLabel(
                        title: "Hold risky pastes",
                        detail: "When a secret is on the clipboard, ⌘V waits for your OK in any app you haven't allowed.")
                }
                .tint(Brand.ember)
                if model.pasteGuardWaiting {
                    PermissionRow(text: "Needs the Accessibility permission") {
                        model.actions?.openAccessibilitySettings()
                    }
                }
                LabeledContent("Allowed apps") {
                    Button("\(allowedCount) on this Mac…", action: showAllowedApps)
                }
            }

            Section("When Dwindle asks") {
                shortcut("Cancel and clear the clipboard", "↩ or esc")
                shortcut("Allow once", "⌘O")
                shortcut("Always allow in that app", "⌘A")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        LabeledContent(title) { Text(keys).monospaced() }
    }
}

// MARK: Allowed apps

private struct AllowedAppsPage: View {
    @ObservedObject var model: SettingsModel
    @State private var selection = Set<String>()
    @State private var showMissing = false

    private var installed: [SettingsModel.AllowedApp] { model.allowedApps.filter(\.installed) }
    private var missing: [SettingsModel.AllowedApp] { model.allowedApps.filter { !$0.installed } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Secrets can be pasted into these apps without asking.")
                .font(.callout).foregroundStyle(.secondary)

            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(installed) { row($0) }
                    if showMissing, !missing.isEmpty {
                        Section("Not on this Mac") { ForEach(missing) { row($0) } }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .onDeleteCommand { remove() }
                .overlay {
                    if installed.isEmpty, !showMissing {
                        Text("No allowed apps on this Mac").foregroundStyle(.secondary)
                    }
                }

                Divider()
                HStack(spacing: 2) {
                    barButton("plus", help: "Add an app", action: addApp)
                    barButton("minus", help: "Remove the selected apps", action: remove)
                        .disabled(selection.isEmpty)
                    Spacer()
                    if !missing.isEmpty {
                        Toggle("Show \(missing.count) not on this Mac", isOn: $showMissing)
                            .toggleStyle(.checkbox)
                            .tint(Brand.ember)
                            .font(.callout)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor))
            }

            Button("Reset to Defaults") {
                selection.removeAll()
                model.actions?.resetAllowedApps()
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .onChange(of: showMissing) {
            // Don't let − remove apps that are no longer visible.
            if !showMissing { selection.subtract(missing.map(\.id)) }
        }
    }

    private func row(_ app: SettingsModel.AllowedApp) -> some View {
        HStack(spacing: 10) {
            if let icon = app.icon {
                Image(nsImage: icon).resizable().frame(width: 26, height: 26)
            } else {
                Image(systemName: "app.dashed").font(.title3).frame(width: 26, height: 26)
                    .foregroundStyle(.tertiary)
            }
            Text(app.name).foregroundStyle(app.installed ? .primary : .secondary)
        }
        .padding(.vertical, 2)
        .help(app.id)
        .accessibilityElement(children: .combine)
        .tag(app.id)
    }

    private func barButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 24, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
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

// MARK: About

private struct AboutPage: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dwindle").font(.title.weight(.semibold))
                    Text("Version \(version)").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Form {
                Section("Privacy") {
                    Label("Clipboard contents stay in memory", systemImage: "memorychip")
                    Label("No network access, accounts or analytics", systemImage: "network.slash")
                    Label("Logs name the kind of secret, never the secret", systemImage: "text.page")
                }
                Section {
                    LabeledContent("Licence", value: "GPL 3.0 or later")
                    LabeledContent("Source code") {
                        // Opens in the user's browser; Dwindle itself makes no connections.
                        Link("github.com/ayaans16/dwindle", destination: URL(string: "https://github.com/ayaans16/dwindle")!)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
    }
}
