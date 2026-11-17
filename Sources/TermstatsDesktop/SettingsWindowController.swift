import AppKit
import DesktopCore

/// The settings window: plain AppKit, five tabs. Every control reads the store's CURRENT
/// settings and writes its one field through `store.update` - there is no "Apply" button and no
/// private copy that could later write a stale value back (the menu's Pause or a reload changing
/// a field while the window is open). The window observes the store and refreshes its controls.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let store: SettingsStore
    private var settings: Settings { store.current }
    private var window: NSWindow?
    private var tabView: NSTabView?
    /// Puts the current settings into every control.
    private var loaders: [() -> Void] = []
    /// Keeps the closure targets alive (controls hold their target weakly).
    private var targets: [ActionTarget] = []
    private var displaysStack: NSStackView?
    /// The display checkboxes' targets: replaced on every rebuild of that list.
    private var displayTargets: [ActionTarget] = []

    static let fontSizes: [Double] = [9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 24, 28, 32]
    static let intervals: [Double] = [0.5, 1, 2, 3, 5, 10, 15, 30, 60]

    init(store: SettingsStore) {
        self.store = store
        super.init()
        store.observe { [weak self] old, new, source in
            guard let self, self.window != nil else { return }
            // A click in the window already shows its own change; only the display list must
            // follow (deferred: the sender's target is replaced by the rebuild).
            if source == .window {
                for load in self.loaders { load() }   // dependent labels (percentages, sizes)
                if old.displayIDs != new.displayIDs { DispatchQueue.main.async { self.rebuildDisplays() } }
            } else {
                self.refresh()
            }
        }
    }

    // MARK: Showing

    func show(tab: Int?) {
        if window == nil { build() }
        refresh()
        if let tab, let tabView, tab >= 0, tab < tabView.numberOfTabViewItems { tabView.selectTabViewItem(at: tab) }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        if let window { WallpaperController.note("settings window \(window.windowNumber), tab \(tabView?.selectedTabViewItem.map { tabView?.indexOfTabViewItem($0) ?? -1 } ?? -1)") }
    }

    /// Debug (TSD_SNAPSHOT_DIR): the window's content as a PNG, rendered from its layer tree
    /// (works while the screen is locked; `cacheDisplay` drops the text of layer-drawn controls).
    func snapshot(to url: URL) {
        guard let view = window?.contentView else { return }
        view.wantsLayer = true
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let layer = view.layer else { return }
        let scale = window?.backingScaleFactor ?? 2
        let w = Int(view.bounds.width * scale), h = Int(view.bounds.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
        }
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        if view.isFlipped { ctx.translateBy(x: 0, y: view.bounds.height); ctx.scaleBy(x: 1, y: -1) }
        layer.render(in: ctx)
        guard let image = ctx.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        // The same window through AppKit's drawing path (draw(_:) into PDF): the tab strip's labels
        // come out here, `render(in:)` loses them.
        try? view.dataWithPDF(inside: view.bounds).write(to: url.deletingPathExtension().appendingPathExtension("pdf"))
        WallpaperController.note("snapshot \(url.lastPathComponent)")
    }

    /// The input device popup's loader (its list is read again each time).
    private var deviceLoader: (() -> Void)?

    /// The input device list changed: re-list the device popup only, and only when the window exists.
    func refreshDevicesIfOpen() {
        guard window != nil else { return }
        deviceLoader?()
    }

    /// Puts the store's current settings into every control.
    func refresh() {
        rebuildDisplays()
        for load in loaders { load() }
    }

    /// Writes one change through the store, applied to its current value.
    private func update(_ change: (inout Settings) -> Void) {
        store.update(from: .window, change)
    }

    // MARK: Building

    private func build() {
        let tabs = NSTabView()
        tabs.translatesAutoresizingMaskIntoConstraints = false
        for (key, content) in [(L10n.Key.tabViews, viewsTab()), (.tabAppearance, appearanceTab()),
                               (.tabPlacement, placementTab()), (.tabPerformance, performanceTab()),
                               (.tabAudio, audioTab())] {
            let item = NSTabViewItem()
            item.label = L10n.text(key)
            item.view = padded(content)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = L10n.text(.windowTitle)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let root = NSView()
        root.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            tabs.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            tabs.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            tabs.widthAnchor.constraint(greaterThanOrEqualToConstant: 520)
        ])
        window.contentView = root
        window.center()
        self.window = window
        tabView = tabs
    }

    private func padded(_ content: NSView) -> NSView {
        let container = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            content.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -16)
        ])
        return container
    }

    private func column(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        return stack
    }

    private func heading(_ key: L10n.Key) -> NSTextField {
        let label = NSTextField(labelWithString: L10n.text(key))
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return label
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.preferredMaxLayoutWidth = 460
        return label
    }

    /// A label left, a control right.
    private func row(_ key: L10n.Key, _ control: NSView, _ extra: NSView? = nil) -> NSStackView {
        let label = NSTextField(labelWithString: L10n.text(key) + ":")
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 190).isActive = true
        let stack = NSStackView(views: [label, control] + (extra.map { [$0] } ?? []))
        stack.orientation = .horizontal
        stack.spacing = 8
        return stack
    }

    private func target(_ action: @escaping (Any?) -> Void) -> ActionTarget {
        let t = ActionTarget(action)
        targets.append(t)
        return t
    }

    private func checkbox(_ key: L10n.Key, _ path: WritableKeyPath<Settings, Bool>, enabled: Bool = true) -> NSButton {
        let box = NSButton(checkboxWithTitle: L10n.text(key), target: nil, action: nil)
        let t = target { [weak self] sender in
            guard let button = sender as? NSButton else { return }
            self?.update { $0[keyPath: path] = button.state == .on }
        }
        box.target = t
        box.action = #selector(ActionTarget.fire(_:))
        box.isEnabled = enabled
        loaders.append { [weak self, weak box] in
            guard let self, let box else { return }
            box.state = self.settings[keyPath: path] ? .on : .off
        }
        return box
    }

    /// A slider with a value label; `continuous` false applies on release (rebuilds windows).
    private func slider(_ range: ClosedRange<Double>, continuous: Bool, enabled: Bool = true,
                        get: @escaping (Settings) -> Double, set: @escaping (inout Settings, Double) -> Void,
                        format: @escaping (Double) -> String) -> (NSSlider, NSTextField) {
        let slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: nil, action: nil)
        slider.isContinuous = continuous
        slider.isEnabled = enabled
        slider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let value = NSTextField(labelWithString: "")
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        value.widthAnchor.constraint(equalToConstant: 70).isActive = true
        let t = target { [weak self] sender in
            guard let slider = sender as? NSSlider else { return }
            self?.update { set(&$0, slider.doubleValue) }
        }
        slider.target = t
        slider.action = #selector(ActionTarget.fire(_:))
        loaders.append { [weak self, weak slider, weak value] in
            guard let self, let slider, let value else { return }
            let v = get(self.settings)
            slider.doubleValue = v
            value.stringValue = format(v)
        }
        return (slider, value)
    }

    /// A popup over `values` (titles from `title`); a stored value not in the list is added.
    /// `values` is read again on every refresh (the input devices come and go).
    private func popup<T: Equatable>(_ values: @autoclosure @escaping () -> [T], enabled: Bool = true, title: @escaping (T) -> String,
                                     get: @escaping (Settings) -> T, set: @escaping (inout Settings, T) -> Void) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.isEnabled = enabled
        var choices = values()
        let t = target { [weak self] sender in
            guard let button = sender as? NSPopUpButton else { return }
            let i = button.indexOfSelectedItem
            guard i >= 0, i < choices.count else { return }
            self?.update { set(&$0, choices[i]) }
        }
        button.target = t
        button.action = #selector(ActionTarget.fire(_:))
        loaders.append { [weak self, weak button] in
            guard let self, let button else { return }
            let current = get(self.settings)
            let now = values()
            choices = now.contains(current) ? now : now + [current]
            button.removeAllItems()
            button.addItems(withTitles: choices.map(title))
            button.selectItem(at: choices.firstIndex(of: current) ?? 0)
        }
        return button
    }

    private static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }

    // MARK: Tabs

    private func viewsTab() -> NSView {
        return column([
            heading(.sectionDashboard),
            checkbox(.viewCPU, \.cpu), checkbox(.viewMemory, \.memory), checkbox(.viewNetwork, \.network),
            checkbox(.viewDisk, \.disk), checkbox(.viewCharts, \.charts), checkbox(.viewProcesses, \.processes),
            heading(.sectionAudio),
            checkbox(.viewEqualizer, \.equalizer), checkbox(.viewBPM, \.bpm), checkbox(.viewLevel, \.level),
            note(L10n.text(.audioMicrophoneNote)),
            heading(.sectionHeaderFooter),
            checkbox(.showHeader, \.showHeader), checkbox(.showClock, \.showClock),
            checkbox(.showVersion, \.showVersion), checkbox(.showBrand, \.showBrand)
        ])
    }

    private func appearanceTab() -> NSView {
        let themes = CoreBridge.themes
        let theme = popup(themes, title: { $0 }, get: { $0.theme }, set: { $0.theme = $1 })
        let sizes: [Double?] = [nil] + Self.fontSizes.map { Optional($0) }
        let font = popup(sizes, title: { $0.map { "\(Self.trim($0)) pt" } ?? L10n.text(.fontSizeAuto) },
                         get: { $0.fontSize }, set: { $0.fontSize = $1 })
        let (bg, bgValue) = slider(0...1, continuous: true, get: { $0.backgroundOpacity },
                                   set: { $0.backgroundOpacity = ($1 * 100).rounded() / 100 }, format: Self.percent)
        let (fg, fgValue) = slider(0.2...1, continuous: true, get: { $0.contentOpacity },
                                   set: { $0.contentOpacity = ($1 * 100).rounded() / 100 }, format: Self.percent)
        return column([
            row(.theme, theme),
            row(.fontSize, font),
            row(.backgroundOpacity, bg, bgValue),
            row(.contentOpacity, fg, fgValue),
            checkbox(.compact, \.compact),
            checkbox(.noBorder, \.noBorder)
        ])
    }

    private func placementTab() -> NSView {
        let anchor = popup(Anchor.allCases, title: { L10n.anchorName($0) }, get: { $0.anchor }, set: { $0.anchor = $1 })
        let (inset, insetValue) = slider(0...200, continuous: false, get: { $0.inset },
                                         set: { $0.inset = $1.rounded() }, format: { "\(Int($0)) pt" })
        let (cols, colsValue) = slider(40...400, continuous: false, get: { Double($0.maxColumns) },
                                       set: { $0.maxColumns = Int($1.rounded()) }, format: { "\(Int($0))" })
        let (rows, rowsValue) = slider(8...150, continuous: false, get: { Double($0.maxRows) },
                                       set: { $0.maxRows = Int($1.rounded()) }, format: { "\(Int($0))" })
        let displays = column([])
        displays.spacing = 4
        displaysStack = displays
        return column([
            row(.anchor, anchor),
            row(.inset, inset, insetValue),
            row(.maxColumns, cols, colsValue),
            row(.maxRows, rows, rowsValue),
            heading(.displays),
            displays,
            note(L10n.text(.displaysNote))
        ])
    }

    /// One checkbox per connected display; rebuilt on every refresh (displays come and go).
    private func rebuildDisplays() {
        guard let stack = displaysStack else { return }
        for view in stack.arrangedSubviews { stack.removeArrangedSubview(view); view.removeFromSuperview() }
        displayTargets = []
        let connected = WallpaperController.connectedDisplays()
        let ids = connected.map(\.id)
        for display in connected {
            let box = NSButton(checkboxWithTitle: display.name, target: nil, action: nil)
            box.state = settings.displayIDs.isEmpty || settings.displayIDs.contains(display.id) ? .on : .off
            let t = ActionTarget { [weak self] sender in
                guard let self, let button = sender as? NSButton else { return }
                self.update { $0.displayIDs = Settings.displays($0.displayIDs, setting: display.id,
                                                                on: button.state == .on, connected: ids) }
                // The last checked display refuses to go (no change, so no observer call): show that.
                DispatchQueue.main.async { self.rebuildDisplays() }
            }
            displayTargets.append(t)
            box.target = t
            box.action = #selector(ActionTarget.fire(_:))
            stack.addArrangedSubview(box)
        }
    }

    private func performanceTab() -> NSView {
        let interval = popup(Self.intervals, title: { "\(Self.trim($0)) s" }, get: { $0.interval }, set: { $0.interval = $1 })
        let (fps, fpsValue) = slider(10...60, continuous: false, get: { Double($0.audioFPS) },
                                     set: { $0.audioFPS = Int($1.rounded()) }, format: { "\(Int($0))" })
        return column([
            row(.interval, interval),
            checkbox(.paused, \.paused),
            checkbox(.pauseOnBattery, \.pauseOnBattery),
            checkbox(.pauseWhenHidden, \.pauseWhenHidden),
            checkbox(.keepMemoryResident, \.keepMemoryResident),
            row(.audioFPS, fps, fpsValue)
        ])
    }

    /// The input device: "System default" first, then every input connected now (refreshed when
    /// the device list changes); a stored device that is not connected is listed by its uid.
    private func audioTab() -> NSView {
        var names: [String: String] = [:]
        func values() -> [String?] {
            let inputs = AudioDevices.inputs()
            for d in inputs { names[d.uid] = d.name }
            return [nil] + inputs.map { Optional($0.uid) }
        }
        let device = popup(values(), title: { uid in uid.map { names[$0] ?? $0 } ?? L10n.text(.inputDeviceDefault) },
                           get: { $0.inputDeviceUID }, set: { $0.inputDeviceUID = $1 })
        deviceLoader = loaders.last   // the popup's own loader, appended by popup()
        return column([
            row(.inputDevice, device),
            note(L10n.text(.audioMicrophoneNote))
        ])
    }

    /// 2.0 -> "2", 0.5 -> "0.5".
    private static func trim(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(v)
    }
}

/// An Objective-C target that runs a closure.
@MainActor
final class ActionTarget: NSObject {
    private let action: (Any?) -> Void
    init(_ action: @escaping (Any?) -> Void) { self.action = action }
    @objc func fire(_ sender: Any?) { action(sender) }
}
