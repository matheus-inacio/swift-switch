import AppKit

class AppSwitcherViewController: NSViewController {
    let viewModel: AppSwitcherViewModel
    
    // UI Elements
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: "No applications found")
    
    // Config
    private let itemHeight: CGFloat = 40
    private var rowViews: [WindowRowView] = []
    
    init(viewModel: AppSwitcherViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func loadView() {
        // Base View (Visual Effect)
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = .underWindowBackground
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.appearance = NSAppearance(named: .darkAqua)
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 12
        visualEffectView.layer?.masksToBounds = true
        
        let overlayLayer = CALayer()
        overlayLayer.backgroundColor = NSColor.black.withAlphaComponent(0.15).cgColor
        visualEffectView.layer?.addSublayer(overlayLayer)
        
        // Setup ScrollView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.verticalScrollElasticity = .allowed
        
        // Setup StackView
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 4
        stackView.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        
        scrollView.documentView = stackView
        stackView.translatesAutoresizingMaskIntoConstraints = false
        
        NSLayoutConstraint.activate([
            stackView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor)
        ])
        
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isBordered = false
        emptyLabel.isEditable = false
        emptyLabel.drawsBackground = false
        emptyLabel.isHidden = true
        
        visualEffectView.addSubview(scrollView)
        visualEffectView.addSubview(emptyLabel)
        
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -12),
            scrollView.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -12),
            
            emptyLabel.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: visualEffectView.centerYAnchor)
        ])
        
        // Ensure overlay matches size
        visualEffectView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: visualEffectView, queue: .main) { _ in
            overlayLayer.frame = visualEffectView.bounds
        }
        
        self.view = visualEffectView
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Bindings
        viewModel.onWindowsChanged = { [weak self] windows in
            self?.updateWindows(windows)
        }
        
        viewModel.onSelectedIndexChanged = { [weak self] index in
            self?.updateSelection(index)
        }
        
        // Initial state
        updateWindows(viewModel.windows)
        updateSelection(viewModel.selectedIndex)
    }
    
    private func updateWindows(_ windows: [WindowItem]) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.0
            context.allowsImplicitAnimation = false
            
            self.emptyLabel.isHidden = !windows.isEmpty
            self.scrollView.isHidden = windows.isEmpty
            
            // Instead of clearing everything, reuse or add/remove as needed
            let currentCount = self.rowViews.count
            let newCount = windows.count
            
            // Remove excess views
            if currentCount > newCount {
                for _ in newCount..<currentCount {
                    let rowToRemove = self.rowViews.removeLast()
                    rowToRemove.removeFromSuperview()
                }
            }
            
            for (index, item) in windows.enumerated() {
                let row: WindowRowView
                if index < currentCount {
                    // Reuse existing row
                    row = self.rowViews[index]
                    row.update(with: item)
                } else {
                    // Create new row
                    row = WindowRowView(item: item)
                    
                    // Add click gesture
                    let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(self.rowClicked(_:)))
                    row.addGestureRecognizer(clickGesture)
                    
                    self.stackView.addArrangedSubview(row)
                    
                    // Layout constraints for row
                    row.translatesAutoresizingMaskIntoConstraints = false
                    let widthConstraint = row.widthAnchor.constraint(equalTo: self.stackView.widthAnchor, constant: -8)
                    widthConstraint.priority = .defaultHigh
                    widthConstraint.isActive = true
                    row.heightAnchor.constraint(equalToConstant: self.itemHeight).isActive = true
                    
                    self.rowViews.append(row)
                }
                
                // Save index
                row.index = index
            }
            
            self.updateSelection(self.viewModel.selectedIndex)
            
            // Force synchronous layout without animation
            self.view.layoutSubtreeIfNeeded()
            
            // Tell window to resize if visible
            if let window = self.view.window as? AppSwitcherWindow, window.isVisible {
                window.updateSizeAndCenter()
            }
        }
    }
    
    private func updateSelection(_ index: Int) {
        for (i, row) in rowViews.enumerated() {
            row.setSelected(i == index)
        }
        
        if index >= 0 && index < rowViews.count {
            let row = rowViews[index]
            row.scrollToVisible(row.bounds)
        }
    }
    
    @objc private func rowClicked(_ gesture: NSClickGestureRecognizer) {
        guard let row = gesture.view as? WindowRowView else { return }
        viewModel.selectApp(at: row.index)
        viewModel.activateSelected()
    }
    
    func calculateDesiredSize() -> NSSize {
        let primaryScreen = NSScreen.screens.first ?? NSScreen.main ?? NSScreen()
        let maxHeight = primaryScreen.visibleFrame.height * 0.8
        let width = AppSwitcherWindow.calculateSwitcherWidth()
        
        let itemsCount = CGFloat(viewModel.windows.count)
        var desiredHeight: CGFloat = 24 // top and bottom padding (12 + 12)
        if itemsCount > 0 {
            // StackView edge insets (4 + 4) = 8
            // Each item is itemHeight
            // Spacing is 4
            desiredHeight += 8 + (itemsCount * itemHeight) + ((itemsCount - 1) * 4)
        } else {
            desiredHeight = 100 // Empty state
        }
        
        let finalHeight = min(desiredHeight, maxHeight)
        return NSSize(width: width, height: finalHeight)
    }
}


class WindowRowView: NSView {
    private let imageView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let selectionLayer = CALayer()
    
    private static let fallbackIcon = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns")
    
    var index: Int = 0
    
    init(item: WindowItem) {
        super.init(frame: .zero)
        
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        
        selectionLayer.cornerRadius = 8
        selectionLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor
        selectionLayer.isHidden = true
        self.layer?.addSublayer(selectionLayer)
        
        // Config
        imageView.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.isEditable = false
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.usesSingleLineMode = true
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        
        addSubview(imageView)
        addSubview(titleLabel)
        
        self.update(with: item)
        
        imageView.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 24),
            imageView.heightAnchor.constraint(equalToConstant: 24),
            
            titleLabel.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func layout() {
        super.layout()
        selectionLayer.frame = self.bounds
    }
    
    func setSelected(_ selected: Bool) {
        selectionLayer.isHidden = !selected
    }
    
    func update(with item: WindowItem) {
        // Evaluate Icon
        var finalImage: NSImage?
        var isSymbol = false
        
        if let icon = item.icon {
            finalImage = icon
        } else {
            finalImage = WindowRowView.fallbackIcon
        }
        
        if finalImage == nil {
            if #available(macOS 11.0, *) {
                finalImage = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
                isSymbol = true
            }
        }

        imageView.image = finalImage
        
        if #available(macOS 11.0, *) {
             if isSymbol {
                 imageView.contentTintColor = .secondaryLabelColor
             } else {
                 imageView.contentTintColor = nil
             }
        }
        
        // Evaluate Label Data
        if item.isWindowless {
            titleLabel.stringValue = "No windows"
            titleLabel.textColor = .secondaryLabelColor
            self.alphaValue = 0.5
        } else {
            titleLabel.stringValue = item.title.isEmpty ? item.appName : item.title
            titleLabel.textColor = .labelColor
            self.alphaValue = 1.0
        }
    }
}
