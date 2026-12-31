import AppKit

final class PermissionWindowController: NSWindowController {
    private var grantAction: (() -> Void)?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 230),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Switcher Setup"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(grantAction: @escaping () -> Void) {
        self.grantAction = grantAction
        guard window?.isVisible != true else { return }
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
    }

    private func buildContent() {
        guard let content = window?.contentView else { return }

        let icon = NSImageView(image: NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 42, weight: .medium)

        let title = NSTextField(labelWithString: "Allow Accessibility Access")
        title.font = .systemFont(ofSize: 20, weight: .semibold)

        let explanation = NSTextField(wrappingLabelWithString: "Switcher needs Accessibility permission to intercept Cmd+Tab, list application windows, and activate the window you choose. Until permission is granted, the normal macOS switcher remains unchanged.")
        explanation.textColor = .secondaryLabelColor

        let grant = NSButton(title: "Open Privacy & Security", target: self, action: #selector(grantClicked))
        grant.bezelStyle = .rounded
        grant.keyEquivalent = "\r"

        let textStack = NSStackView(views: [title, explanation, grant])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 12
        textStack.setCustomSpacing(18, after: explanation)

        let stack = NSStackView(views: [icon, textStack])
        stack.orientation = .horizontal
        stack.alignment = .top
        stack.spacing = 22
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 30),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -24),
            icon.widthAnchor.constraint(equalToConstant: 54),
            icon.heightAnchor.constraint(equalToConstant: 54),
            explanation.widthAnchor.constraint(equalToConstant: 360),
        ])
    }

    @objc private func grantClicked() {
        grantAction?()
    }
}
