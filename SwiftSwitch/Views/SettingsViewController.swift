import AppKit

class SettingsViewController: NSViewController {
    let viewModel: SettingsViewModel
    
    // UI Elements
    private let shortcutPopUp = NSPopUpButton()
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let showMenuBarCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let quitButton = NSButton(title: "Quit SwiftSwitch", target: nil, action: nil)
    
    init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 450, height: 260))
        self.view = view
        
        // --- Helper Functions ---
        func createLabel(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.alignment = .right
            label.font = .systemFont(ofSize: 13)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(equalToConstant: 100).isActive = true
            return label
        }
        
        func createSeparator() -> NSView {
            let separator = NSBox()
            separator.boxType = .separator
            separator.translatesAutoresizingMaskIntoConstraints = false
            return separator
        }
        
        // --- Setup Controls ---
        launchAtLoginCheckbox.title = "Launch at Login"
        launchAtLoginCheckbox.state = viewModel.launchAtLogin ? .on : .off
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(launchAtLoginToggled(_:))
        
        showMenuBarCheckbox.title = "Show Menu Bar Icon"
        showMenuBarCheckbox.state = viewModel.showMenuBarIcon ? .on : .off
        showMenuBarCheckbox.target = self
        showMenuBarCheckbox.action = #selector(showMenuBarToggled(_:))
        
        shortcutPopUp.removeAllItems()
        for modifier in ModifierKey.allCases {
            let item = NSMenuItem(title: modifier.name, action: nil, keyEquivalent: "")
            item.tag = modifier.rawValue
            shortcutPopUp.menu?.addItem(item)
        }
        shortcutPopUp.selectItem(withTag: viewModel.shortcutModifier.rawValue)
        shortcutPopUp.target = self
        shortcutPopUp.action = #selector(shortcutChanged(_:))
        
        let buttonTitle = "  Quit SwiftSwitch"
        let powerImage = NSImage(systemSymbolName: "power", accessibilityDescription: "Quit")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(scale: .medium))

        if let tintedImage = powerImage?.copy() as? NSImage {
            tintedImage.lockFocus()
            NSColor.systemRed.set()
            let imageRect = NSRect(origin: .zero, size: tintedImage.size)
            imageRect.fill(using: .sourceAtop)
            tintedImage.unlockFocus()
            tintedImage.isTemplate = false
            quitButton.image = tintedImage
        } else {
            quitButton.image = powerImage
        }
        quitButton.imagePosition = .imageLeft
        
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.systemRed,
            .font: NSFont.systemFont(ofSize: 13),
            .paragraphStyle: paragraphStyle
        ]
        
        quitButton.attributedTitle = NSAttributedString(string: buttonTitle, attributes: attributes)
        
        quitButton.bezelStyle = .rounded
        quitButton.target = self
        quitButton.action = #selector(quitClicked(_:))
        
        // --- Layout Rows ---
        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 16
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        
        view.addSubview(mainStack)
        
        let startupRow = NSStackView(views: [createLabel("Startup:"), launchAtLoginCheckbox])
        startupRow.orientation = .horizontal
        startupRow.alignment = .centerY
        startupRow.spacing = 16
        
        let sep1 = createSeparator()
        
        let appearanceRow = NSStackView(views: [createLabel("Appearance:"), showMenuBarCheckbox])
        appearanceRow.orientation = .horizontal
        appearanceRow.alignment = .centerY
        appearanceRow.spacing = 16
        
        let sep2 = createSeparator()
        
        let modifierLabel = createLabel("Modifier Key:")
        let modifierRow = NSStackView(views: [modifierLabel, shortcutPopUp])
        modifierRow.orientation = .horizontal
        modifierRow.alignment = .centerY
        modifierRow.spacing = 16
        
        let hintLabel = NSTextField(labelWithString: "Use Tab to navigate forward and Shift to navigate backward.")
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.cell?.wraps = true
        hintLabel.maximumNumberOfLines = 2
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.widthAnchor.constraint(equalToConstant: 250).isActive = true
        
        let hintRow = NSStackView(views: [createLabel(""), hintLabel])
        hintRow.orientation = .horizontal
        hintRow.alignment = .top
        hintRow.spacing = 16
        
        let quitRow = NSStackView(views: [createLabel(""), quitButton])
        quitRow.orientation = .horizontal
        quitRow.alignment = .centerY
        quitRow.spacing = 16
        
        // --- Assemble Stack ---
        mainStack.addArrangedSubview(startupRow)
        mainStack.addArrangedSubview(sep1)
        mainStack.addArrangedSubview(appearanceRow)
        mainStack.addArrangedSubview(sep2)
        mainStack.addArrangedSubview(modifierRow)
        
        mainStack.setCustomSpacing(6, after: modifierRow) // closer hint text
        mainStack.addArrangedSubview(hintRow)
        
        mainStack.setCustomSpacing(24, after: hintRow) // further quit button
        mainStack.addArrangedSubview(quitRow)
        
        sep1.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
        sep2.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
        
        NSLayoutConstraint.activate([
            mainStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            mainStack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            mainStack.widthAnchor.constraint(equalToConstant: 380)
        ])
    }
    
    @objc private func shortcutChanged(_ sender: NSPopUpButton) {
        if let selectedItem = sender.selectedItem,
           let modifier = ModifierKey(rawValue: selectedItem.tag) {
            viewModel.updateShortcutModifier(modifier)
        }
    }
    
    @objc private func launchAtLoginToggled(_ sender: NSButton) {
        viewModel.toggleLaunchAtLogin()
    }
    
    @objc private func showMenuBarToggled(_ sender: NSButton) {
        viewModel.toggleMenuBarVisibility()
    }
    
    @objc private func quitClicked(_ sender: NSButton) {
        NSApplication.shared.terminate(nil)
    }
}
