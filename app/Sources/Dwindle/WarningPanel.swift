import AppKit

/// The small panel shown near the cursor when a paste is held (PRD F5).
///
/// Non-activating, so the app being pasted into stays active. Keyboard first:
/// Return and Escape both cancel and clear, so muscle memory never leaks a
/// secret. Allow Once is Cmd+O and Always Allow is Cmd+A. Every button is
/// reachable with Tab and is announced by VoiceOver.
@MainActor
final class WarningPanel: NSPanel {
    enum Choice {
        case allowOnce
        case alwaysAllow
        case cancelAndClear
    }

    private var onChoice: ((Choice) -> Void)?

    init(patternLabel: String, appName: String, appIcon: NSImage?, onChoice: @escaping (Choice) -> Void) {
        self.onChoice = onChoice
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 150),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false

        let title = "Paste \(patternLabel) into \(appName)?"
        let message = NSTextField(wrappingLabelWithString:
            "A secret is on the clipboard and \(appName) isn't on your allowed list. Dwindle held this paste.")
        message.textColor = .secondaryLabelColor
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 1)
        heading.lineBreakMode = .byTruncatingMiddle

        let icon = NSImageView(image: appIcon ?? NSImage(systemSymbolName: "key.fill", accessibilityDescription: nil)!)
        icon.setAccessibilityElement(false)
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
        ])

        let cancel = Self.button("Cancel and Clear", key: "\r", modifiers: [], action: #selector(cancelAndClear))
        let always = Self.button("Always Allow in \(appName)", key: "a", modifiers: .command, action: #selector(alwaysAllow))
        let once = Self.button("Allow Once", key: "o", modifiers: .command, action: #selector(allowOnce))
        for button in [cancel, always, once] { button.target = self }
        cancel.setAccessibilityHelp("Discards this paste and clears the clipboard. Return or Escape.")
        always.setAccessibilityHelp("Pastes now and stops asking for \(appName). Command A.")
        once.setAccessibilityHelp("Pastes this once. Command O.")

        let buttons = NSStackView(views: [cancel, NSView(), always, once])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let text = NSStackView(views: [heading, message])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 4

        let top = NSStackView(views: [icon, text])
        top.orientation = .horizontal
        top.alignment = .top
        top.spacing = 12

        let column = NSStackView(views: [top, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 14
        column.edgeInsets = NSEdgeInsets(top: 20, left: 18, bottom: 16, right: 18)
        column.translatesAutoresizingMaskIntoConstraints = false
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            column.topAnchor.constraint(equalTo: background.topAnchor),
            column.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            column.widthAnchor.constraint(equalToConstant: 440),
            buttons.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -36),
        ])
        contentView = background
        defaultButtonCell = cancel.cell as? NSButtonCell
        initialFirstResponder = cancel

        setAccessibilityLabel(title)
        setAccessibilityRole(.window)
        setAccessibilitySubrole(.dialog)
    }

    private static func button(
        _ title: String, key: String, modifiers: NSEvent.ModifierFlags, action: Selector
    ) -> NSButton {
        let button = NSButton(title: title, target: nil, action: action)
        button.bezelStyle = .push
        button.keyEquivalent = key
        button.keyEquivalentModifierMask = modifiers
        return button
    }

    override var canBecomeKey: Bool { true }

    /// Shows the panel near the mouse, kept on screen, and gives it keyboard focus.
    func present() {
        layoutIfNeeded()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        var origin = NSPoint(x: mouse.x - frame.width / 2, y: mouse.y - frame.height - 16)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
            if origin.y < visible.minY + 8 { origin.y = mouse.y + 16 }
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - frame.height - 8)
        }
        setFrameOrigin(origin)
        makeKeyAndOrderFront(nil)
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: accessibilityLabel() ?? "", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    override func cancelOperation(_ sender: Any?) { choose(.cancelAndClear) }

    @objc private func cancelAndClear() { choose(.cancelAndClear) }
    @objc private func alwaysAllow() { choose(.alwaysAllow) }
    @objc private func allowOnce() { choose(.allowOnce) }

    private func choose(_ choice: Choice) {
        guard let onChoice else { return }
        self.onChoice = nil  // one answer per panel
        orderOut(nil)
        onChoice(choice)
    }
}
