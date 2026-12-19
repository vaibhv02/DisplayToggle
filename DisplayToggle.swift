// DisplayToggle — personal menu bar app to disable/enable external displays without unplugging.
// Uses the private SkyLight call SLSConfigureDisplayEnabled (falls back to CGSConfigureDisplayEnabled).
import AppKit
import Carbon.HIToolbox
import CoreGraphics
import ServiceManagement

// MARK: - Display control

typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

struct SavedDisplay: Codable, Equatable {
    var id: CGDirectDisplayID
    var vendor: UInt32
    var model: UInt32
    var name: String
}

final class DisplayController {
    private let configureEnabled: ConfigureEnabledFn?
    private let defaultsKey = "disabledDisplays"

    init() {
        var fn: ConfigureEnabledFn?
        outer: for path in ["/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
                            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"] {
            guard let h = dlopen(path, RTLD_LAZY) else { continue }
            for name in ["SLSConfigureDisplayEnabled", "CGSConfigureDisplayEnabled"] {
                if let sym = dlsym(h, name) { fn = unsafeBitCast(sym, to: ConfigureEnabledFn.self); break outer }
            }
        }
        configureEnabled = fn
    }

    var isAvailable: Bool { configureEnabled != nil }

    /// Displays we turned off and still need to bring back.
    var disabled: [SavedDisplay] {
        get {
            guard let data = UserDefaults.standard.data(forKey: defaultsKey),
                  let list = try? JSONDecoder().decode([SavedDisplay].self, from: data) else { return [] }
            return list
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: defaultsKey) }
    }

    func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    func activeDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    func externalDisplays() -> [CGDirectDisplayID] {
        onlineDisplays().filter { CGDisplayIsBuiltin($0) == 0 }
    }

    func name(of id: CGDirectDisplayID) -> String {
        for screen in NSScreen.screens {
            if let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
               n.uint32Value == id {
                return screen.localizedName
            }
        }
        return String(format: "Display %u (0x%x)", id, CGDisplayModelNumber(id))
    }

    /// Drop saved entries for displays that are back online (e.g. replugged or re-enabled elsewhere).
    func pruneDisabled() {
        let online = Set(onlineDisplays())
        let kept = disabled.filter { !online.contains($0.id) }
        if kept != disabled { disabled = kept }
    }

    @discardableResult
    func disable(_ id: CGDirectDisplayID) -> String? {
        if CGDisplayIsBuiltin(id) != 0 { return "Refusing to disable the built-in display." }
        if activeDisplays().filter({ $0 != id }).isEmpty { return "Refusing to disable the last active display." }
        let entry = SavedDisplay(id: id, vendor: CGDisplayVendorNumber(id),
                                 model: CGDisplayModelNumber(id), name: name(of: id))
        if let err = apply(id, enabled: false) { return err }
        var list = disabled.filter { $0.id != id }
        list.append(entry)
        disabled = list
        return nil
    }

    @discardableResult
    func enable(_ saved: SavedDisplay) -> String? {
        if let err = apply(saved.id, enabled: true) { return err }
        disabled = disabled.filter { $0.id != saved.id }
        return nil
    }

    private func apply(_ id: CGDirectDisplayID, enabled: Bool) -> String? {
        guard let fn = configureEnabled else { return "Private display API not found on this macOS version." }
        for option in [CGConfigureOption.permanently, .forSession] {
            var cfg: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&cfg) == .success else { return "Could not begin display configuration." }
            let err = fn(cfg, id, enabled)
            if err != .success {
                CGCancelDisplayConfiguration(cfg)
                return "macOS rejected the change (error \(err.rawValue))."
            }
            if CGCompleteDisplayConfiguration(cfg, option) == .success { return nil }
        }
        return "macOS could not complete the display change."
    }
}

// MARK: - Global hotkey (⌃⌥⌘D) via Carbon — no Accessibility permission needed

final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static var action: (() -> Void)?

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x4454_4F47), id: 1) // 'DTOG'
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = DisplayController()
    var statusItem: NSStatusItem!
    var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_D),
                        modifiers: UInt32(controlKey | optionKey | cmdKey)) { [weak self] in self?.toggleDefault() }

        let callback: CGDisplayReconfigurationCallBack = { _, flags, userInfo in
            guard !flags.contains(.beginConfigurationFlag), let userInfo else { return }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { delegate.refresh() }
        }
        CGDisplayRegisterReconfigurationCallback(callback, Unmanaged.passUnretained(self).toOpaque())
        refresh()
    }

    func refresh() {
        controller.pruneDisabled()
        let anyOff = !controller.disabled.isEmpty
        if let button = statusItem.button {
            let symbol = anyOff ? "display.trianglebadge.exclamationmark" : "display.2"
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "DisplayToggle")
                ?? NSImage(systemSymbolName: "display", accessibilityDescription: "DisplayToggle")
        }
        statusItem.menu = buildMenu()
    }

    func buildMenu() -> NSMenu {
        let menu = NSMenu()
        if !controller.isAvailable {
            menu.addItem(withTitle: "Display API unavailable on this macOS", action: nil, keyEquivalent: "")
        }
        for saved in controller.disabled {
            let item = NSMenuItem(title: "Enable “\(saved.name)”", action: #selector(enableItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = saved.id
            menu.addItem(item)
        }
        for id in controller.externalDisplays() {
            let item = NSMenuItem(title: "Disable “\(controller.name(of: id))”", action: #selector(disableItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            menu.addItem(item)
        }
        if controller.disabled.isEmpty && controller.externalDisplays().isEmpty {
            menu.addItem(withTitle: "No external displays connected", action: nil, keyEquivalent: "")
        }
        menu.addItem(withTitle: "Shortcut: ⌃⌥⌘D toggles", action: nil, keyEquivalent: "")
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let quit = NSMenuItem(title: "Quit DisplayToggle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        return menu
    }

    /// Hotkey: re-enable anything we turned off; otherwise turn off the first external display.
    func toggleDefault() {
        if let saved = controller.disabled.last {
            report(controller.enable(saved))
        } else if let id = controller.externalDisplays().first {
            report(controller.disable(id))
        } else {
            NSSound.beep()
        }
        refresh()
    }

    @objc func disableItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? CGDirectDisplayID else { return }
        report(controller.disable(id))
        refresh()
    }

    @objc func enableItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? CGDirectDisplayID,
              let saved = controller.disabled.first(where: { $0.id == id }) else { return }
        report(controller.enable(saved))
        refresh()
    }

    @objc func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            report("Launch at Login failed: \(error.localizedDescription)")
        }
        refresh()
    }

    func report(_ error: String?) {
        guard let error else { return }
        NSSound.beep()
        let alert = NSAlert()
        alert.messageText = "DisplayToggle"
        alert.informativeText = error + "\n\nIf a display stays off, unplug and replug its cable."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
