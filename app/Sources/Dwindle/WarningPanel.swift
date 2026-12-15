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
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 150),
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
        let heading = NSTextField(wrappingLabelWithString: title)
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        let message = NSTextField(wrappingLabelWithString:
            "\(appName) isn't on your allowed list, so Dwindle held this paste.")
        message.textColor = .secondaryLabelColor
        for label in [heading, message] {
            label.isSelectable = false
            // Without a wrapping width the text runs past the panel's edge.
            label.preferredMaxLayoutWidth = Self.width - 2 * Self.margin - Self.iconSize - Self.iconGap
        }

        let icon = NSImageView(image: appIcon ?? NSImage(systemSymbolName: "key.fill", accessibilityDescription: nil)!)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)

        let cancel = Self.button("Cancel and Clear", hint: "↩", key: "\r", modifiers: [], action: #selector(cancelAndClear))
        let always = Self.button("Always Allow", hint: "⌘A", key: "a", modifiers: .command, action: #selector(alwaysAllow))
        let once = Self.button("Allow Once", hint: "⌘O", key: "o", modifiers: .command, action: #selector(allowOnce))
        for button in [cancel, always, once] { button.target = self }
        cancel.bezelColor = Brand.emberNS
        always.toolTip = "Paste, and stop asking in \(appName)"
        once.toolTip = "Paste this time only"
        always.setAccessibilityLabel("Always Allow in \(appName)")
        cancel.setAccessibilityHelp("Discards this paste and clears the clipboard. Return or Escape.")
        always.setAccessibilityHelp("Pastes now and stops asking for \(appName). Command A.")
        once.setAccessibilityHelp("Pastes this once. Command O.")

        let text = NSStackView(views: [heading, message])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3

        // The safe choice gets its own full-width row; the two that paste share the next.
        let allow = NSStackView(views: [once, always])
        allow.distribution = .fillEqually
        allow.spacing = 8

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        for view in [icon, text, cancel, allow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        let margin = Self.margin
        NSLayoutConstraint.activate([
            background.widthAnchor.constraint(equalToConstant: Self.width),

            icon.topAnchor.constraint(equalTo: background.topAnchor, constant: margin),
            icon.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: margin),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSize),

            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Self.iconGap),
            text.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -margin),
            text.topAnchor.constraint(greaterThanOrEqualTo: background.topAnchor, constant: margin),
            text.centerYAnchor.constraint(greaterThanOrEqualTo: icon.centerYAnchor),

            cancel.topAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: 16),
            cancel.topAnchor.constraint(equalTo: text.bottomAnchor, constant: 16).withPriority(.defaultHigh),
            cancel.topAnchor.constraint(greaterThanOrEqualTo: text.bottomAnchor, constant: 16),
            cancel.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: margin),
            cancel.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -margin),

            allow.topAnchor.constraint(equalTo: cancel.bottomAnchor, constant: 8),
            allow.leadingAnchor.constraint(equalTo: cancel.leadingAnchor),
            allow.trailingAnchor.constraint(equalTo: cancel.trailingAnchor),
            allow.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -margin),
        ])
        contentView = background
        setContentSize(background.fittingSize)
        defaultButtonCell = cancel.cell as? NSButtonCell
        initialFirstResponder = cancel

        setAccessibilityLabel(title)
        setAccessibilityRole(.window)
        setAccessibilitySubrole(.dialog)
    }

    private static let width: CGFloat = 380
    private static let margin: CGFloat = 18
    private static let iconSize: CGFloat = 44
    private static let iconGap: CGFloat = 12

    /// A large button whose shortcut is shown after its title.
    private static func button(
        _ title: String, hint: String, key: String, modifiers: NSEvent.ModifierFlags, action: Selector
    ) -> NSButton {
        let button = NSButton(title: title, target: nil, action: action)
        button.bezelStyle = .push
        button.controlSize = .large
        button.keyEquivalent = key
        button.keyEquivalentModifierMask = modifiers
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let isDefault = key == "\r"
        let color: NSColor = isDefault ? .white : .controlTextColor
        let label = NSMutableAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
        label.append(NSAttributedString(string: "  \(hint)", attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            // A named colour, because withAlphaComponent would fix it to one appearance.
            .foregroundColor: isDefault ? NSColor.white.withAlphaComponent(0.8) : .secondaryLabelColor,
        ]))
        button.attributedTitle = label
        button.setAccessibilityLabel(title)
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

private extension NSLayoutConstraint {
    func withPriority(_ priority: NSLayoutConstraint.Priority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
