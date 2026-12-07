// Stacker: a small menu bar app that arranges open windows into rows or columns.
// Portrait screens default to three windows stacked top to bottom;
// landscape screens default to three side-by-side columns.

import Cocoa
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Layouts

enum Axis { case vertical, horizontal }   // vertical = rows stacked top to bottom

struct Layout {
    let title: String
    let axis: Axis
    let fractions: [CGFloat]                // share of the screen for each window, in order
}

let layouts: [Layout] = [
    Layout(title: "Three equal rows",            axis: .vertical,   fractions: [1/3, 1/3, 1/3]),
    Layout(title: "Two equal rows",              axis: .vertical,   fractions: [1/2, 1/2]),
    Layout(title: "Half on top, two quarters",   axis: .vertical,   fractions: [1/2, 1/4, 1/4]),
    Layout(title: "Three equal columns",         axis: .horizontal, fractions: [1/3, 1/3, 1/3]),
    Layout(title: "Wide center, narrow sides",   axis: .horizontal, fractions: [1/4, 1/2, 1/4]),
    Layout(title: "Two-thirds and one-third",    axis: .horizontal, fractions: [2/3, 1/3]),
]

let thirds: [CGFloat] = [1/3, 1/3, 1/3]
let hotKeyNote = Notification.Name("StackerHotKey")

// MARK: - Accessibility helpers

func axAttr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

func axFrame(_ w: AXUIElement) -> CGRect? {
    guard let pv = axAttr(w, kAXPositionAttribute), let sv = axAttr(w, kAXSizeAttribute),
          CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p)
    AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

func setFrame(_ w: AXUIElement, _ r: CGRect) {
    var p = r.origin, s = r.size
    guard let pv = AXValueCreate(.cgPoint, &p), let sv = AXValueCreate(.cgSize, &s) else { return }
    // Move, resize, then move again: some apps clamp the size against the old position.
    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv)
    AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, sv)
    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv)
}

func isTileable(_ w: AXUIElement) -> Bool {
    if let sub = axAttr(w, kAXSubroleAttribute) as? String, sub != kAXStandardWindowSubrole { return false }
    if (axAttr(w, kAXMinimizedAttribute) as? Bool) == true { return false }
    if (axAttr(w, "AXFullScreen") as? Bool) == true { return false }
    return true
}

func axWindows(pid: pid_t) -> [AXUIElement] {
    let app = AXUIElementCreateApplication(pid)
    return (axAttr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
}

func nearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 &&
    abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
}

struct Win { let ax: AXUIElement; let frame: CGRect }

/// Normal, visible windows on the current desktop, frontmost first.
func visibleWindows() -> [Win] {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [[String: Any]] else { return [] }
    let me = ProcessInfo.processInfo.processIdentifier
    var cache: [pid_t: [AXUIElement]] = [:]
    var used: [pid_t: Set<Int>] = [:]
    var out: [Win] = []
    for info in list {
        guard (info[kCGWindowLayer as String] as? Int) == 0,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != me,
              let bd = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: bd as CFDictionary),
              bounds.width >= 80, bounds.height >= 60 else { continue }
        if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0 { continue }
        if cache[pid] == nil { cache[pid] = axWindows(pid: pid) }
        for (i, w) in cache[pid]!.enumerated() where !(used[pid]?.contains(i) ?? false) {
            guard let f = axFrame(w), nearlyEqual(f, bounds), isTileable(w) else { continue }
            used[pid, default: []].insert(i)
            out.append(Win(ax: w, frame: f))
            break
        }
    }
    return out
}

// MARK: - Screen geometry (Accessibility uses a top-left origin; AppKit uses bottom-left)

func toAX(_ r: NSRect) -> CGRect {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? r.maxY
    return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
}

func screenFor(_ r: CGRect) -> NSScreen? {
    var best: NSScreen?
    var bestArea: CGFloat = 0
    for s in NSScreen.screens {
        let i = toAX(s.frame).intersection(r)
        let area = i.isNull ? 0 : i.width * i.height
        if area > bestArea { bestArea = area; best = s }
    }
    return best
}

func isPortrait(_ s: NSScreen) -> Bool { s.frame.height > s.frame.width }

func slots(in r: CGRect, fractions: [CGFloat], axis: Axis, gap: CGFloat) -> [CGRect] {
    let length = (axis == .vertical ? r.height : r.width) - gap * CGFloat(fractions.count + 1)
    var offset = gap
    var out: [CGRect] = []
    for (i, f) in fractions.enumerated() {
        // The last slot takes whatever is left so rounding never leaves a sliver.
        let len = i == fractions.count - 1
            ? (axis == .vertical ? r.height : r.width) - offset - gap
            : (length * f).rounded()
        if axis == .vertical {
            out.append(CGRect(x: r.minX + gap, y: r.minY + offset, width: r.width - 2 * gap, height: len))
        } else {
            out.append(CGRect(x: r.minX + offset, y: r.minY + gap, width: len, height: r.height - 2 * gap))
        }
        offset += len + gap
    }
    return out
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var lastApp: NSRunningApplication?

    var gap: CGFloat { UserDefaults.standard.bool(forKey: "gaps") ? 8 : 0 }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "rectangle.split.1x2", accessibilityDescription: "Stacker") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "▤"
            }
        }
        menu.delegate = self
        statusItem.menu = menu

        lastApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(hotKeyPressed(_:)), name: hotKeyNote, object: nil)
        installHotKeys()
        _ = hasAccess(prompt: true)
    }

    // MARK: Permission

    func hasAccess(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    @objc func openAccessibility() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    // MARK: Targets

    @objc func appActivated(_ n: Notification) {
        if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastApp = app
        }
    }

    func focusedWindow() -> AXUIElement? {
        var app = NSWorkspace.shared.frontmostApplication
        if app?.processIdentifier == ProcessInfo.processInfo.processIdentifier { app = lastApp }
        guard let pid = app?.processIdentifier,
              let v = axAttr(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
              CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    /// The screen with the focused window, else the one under the mouse.
    func targetScreen() -> NSScreen? {
        if let w = focusedWindow(), let f = axFrame(w), let s = screenFor(f) { return s }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    }

    // MARK: Actions

    func arrange(fractions: [CGFloat], axis: Axis, on screen: NSScreen) {
        let rects = slots(in: toAX(screen.visibleFrame), fractions: fractions, axis: axis, gap: gap)
        let picked = visibleWindows().enumerated()
            .filter { NSScreen.screens.count == 1 || screenFor($0.element.frame) == screen }
            .prefix(rects.count)
        // Keep windows in their current top-to-bottom (or left-to-right) order so that
        // re-applying a layout doesn't shuffle them. Ties go to the frontmost window.
        let ordered = picked.sorted { a, b in
            let ka = axis == .vertical ? a.element.frame.midY : a.element.frame.midX
            let kb = axis == .vertical ? b.element.frame.midY : b.element.frame.midX
            return abs(ka - kb) > 20 ? ka < kb : a.offset < b.offset
        }
        for (w, r) in zip(ordered, rects) { setFrame(w.element.ax, r) }
    }

    func autoAxis(_ s: NSScreen) -> Axis { isPortrait(s) ? .vertical : .horizontal }

    @objc func arrangeAuto() {
        guard hasAccess(prompt: true), let s = targetScreen() else { return }
        arrange(fractions: thirds, axis: autoAxis(s), on: s)
    }

    @objc func arrangeAllScreens() {
        guard hasAccess(prompt: true) else { return }
        for s in NSScreen.screens { arrange(fractions: thirds, axis: autoAxis(s), on: s) }
    }

    @objc func applyLayout(_ sender: NSMenuItem) {
        guard hasAccess(prompt: true), let s = targetScreen() else { return }
        let l = layouts[sender.tag]
        arrange(fractions: l.fractions, axis: l.axis, on: s)
    }

    func moveFocused(toThird i: Int) {
        guard hasAccess(prompt: true), let w = focusedWindow(), let f = axFrame(w),
              let s = screenFor(f) ?? NSScreen.main else { return }
        let rects = slots(in: toAX(s.visibleFrame), fractions: thirds, axis: autoAxis(s), gap: gap)
        setFrame(w, rects[i])
    }

    @objc func moveToThird(_ sender: NSMenuItem) { moveFocused(toThird: sender.tag) }

    @objc func toggleGaps() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "gaps"), forKey: "gaps")
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSSound.beep()
        }
    }

    // MARK: Hot keys: Control-Option-0 arranges, Control-Option-1/2/3 move the focused window

    func installHotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: hotKeyNote, object: nil, userInfo: ["id": id])
            }
            return noErr
        }, 1, &spec, nil, nil)

        let mods = UInt32(controlKey | optionKey)
        let keys: [(UInt32, Int)] = [(0, kVK_ANSI_0), (1, kVK_ANSI_1), (2, kVK_ANSI_2), (3, kVK_ANSI_3)]
        for (id, code) in keys {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), mods, EventHotKeyID(signature: OSType(0x53544B52), id: id),
                                GetApplicationEventTarget(), 0, &ref)
        }
    }

    @objc func hotKeyPressed(_ n: Notification) {
        guard let id = n.userInfo?["id"] as? UInt32 else { return }
        if id == 0 { arrangeAuto() } else { moveFocused(toThird: Int(id) - 1) }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let portrait = targetScreen().map(isPortrait) ?? true

        if !hasAccess(prompt: false) {
            add("⚠️ Grant Accessibility access…", #selector(openAccessibility))
            menu.addItem(.separator())
        }

        add(portrait ? "Stack 3 windows top to bottom" : "Place 3 windows side by side",
            #selector(arrangeAuto), key: "0")
        if NSScreen.screens.count > 1 { add("Arrange every screen", #selector(arrangeAllScreens)) }

        menu.addItem(.separator())
        header("Vertical (portrait)")
        for (i, l) in layouts.enumerated() where l.axis == .vertical { add(l.title, #selector(applyLayout(_:)), tag: i) }
        header("Horizontal (landscape)")
        for (i, l) in layouts.enumerated() where l.axis == .horizontal { add(l.title, #selector(applyLayout(_:)), tag: i) }

        menu.addItem(.separator())
        header("Move focused window to")
        let names = portrait ? ["Top", "Middle", "Bottom"] : ["Left", "Center", "Right"]
        for i in 0..<3 { add("\(names[i]) third", #selector(moveToThird(_:)), key: "\(i + 1)", tag: i) }

        menu.addItem(.separator())
        add("Gaps between windows", #selector(toggleGaps)).state =
            UserDefaults.standard.bool(forKey: "gaps") ? .on : .off
        add("Launch at login", #selector(toggleLogin)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Stacker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @discardableResult
    func add(_ title: String, _ action: Selector, key: String = "", tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { item.keyEquivalentModifierMask = [.control, .option] }
        item.target = self
        item.tag = tag
        menu.addItem(item)
        return item
    }

    func header(_ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
