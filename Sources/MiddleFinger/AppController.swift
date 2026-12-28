import AppKit
import ServiceManagement
import SwiftUI
import os

let log = Logger(subsystem: "local.middlefinger", category: "app")

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let touchDevices = TouchDevices()
    private var rewriter = ClickRewriter()
    private var tap: CFMachPort?

    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let allowItem = NSMenuItem(title: "Allow Access…", action: #selector(showAccessWindow), keyEquivalent: "")
    private let iconMenu = NSMenu()
    private let trackpadItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
    private var accessWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMenuBar()
        touchDevices.onThreeFingerTap = { [weak self] in
            if self?.tap != nil, TrackpadClick.isTapActive { ClickRewriter.postMiddleClick() }
        }
        touchDevices.start()
        if !startEventTap() {
            log.notice("Waiting for access")
            Access.request()
            showAccessWindow()
        }
        // Runs for as long as the app does, because access can be taken away at any time.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.checkAccess() }
        RunLoop.main.add(timer, forMode: .common)
    }

    // MARK: Menu bar

    private func setUpMenuBar() {
        let menu = NSMenu()
        allowItem.target = self
        menu.addItem(statusLine)
        menu.addItem(allowItem)
        menu.addItem(.separator())
        trackpadItem.target = self
        menu.addItem(trackpadItem)
        loginItem.target = self
        menu.addItem(loginItem)
        for icon in MenuBarIcon.allCases {
            let item = NSMenuItem(title: icon.title, action: #selector(selectIcon), keyEquivalent: "")
            item.target = self
            item.image = icon.image
            item.representedObject = icon
            iconMenu.addItem(item)
        }
        let iconItem = NSMenuItem(title: "Icon", action: nil, keyEquivalent: "")
        iconItem.submenu = iconMenu
        menu.addItem(iconItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit MiddleFinger", action: #selector(NSApplication.terminate), keyEquivalent: "q"))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()
        updateTrackpadItem()
        updateLoginItem()
        updateMenuBar()
    }

    @objc private func selectIcon(_ item: NSMenuItem) {
        guard let icon = item.representedObject as? MenuBarIcon else { return }
        MenuBarIcon.selected = icon
        updateIcon()
    }

    private func updateIcon() {
        let selected = MenuBarIcon.selected
        statusItem.button?.image = selected.image
        for item in iconMenu.items {
            item.state = item.representedObject as? MenuBarIcon == selected ? .on : .off
        }
    }

    private func updateMenuBar() {
        let running = tap != nil
        statusLine.title = running ? "Three-finger click is on" : "Needs access to work"
        allowItem.isHidden = running
        statusItem.button?.appearsDisabled = !running
    }

    /// The user can also change these in System Settings, so check them each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        updateTrackpadItem()
        updateLoginItem()
    }

    private func updateTrackpadItem() {
        let blocked = TrackpadClick.isBlockedByThreeFingerDrag
        trackpadItem.title = blocked ? "Trackpad Click (off while three-finger drag is on)" : "Trackpad Click"
        trackpadItem.state = TrackpadClick.isActive ? .on : .off
        trackpadItem.action = blocked ? nil : #selector(toggleTrackpadClick)  // No action greys it out.
    }

    @objc private func toggleTrackpadClick() {
        TrackpadClick.isEnabled.toggle()
        touchDevices.rescan()
        updateTrackpadItem()
    }

    private func updateLoginItem() {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            log.error("Couldn't change Open at Login: \(error)")
            if service.status != .requiresApproval { NSApp.presentError(error) }
        }
        // The user turned it off in System Settings, and only they can turn it back on there.
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        updateLoginItem()
    }

    @objc private func showAccessWindow() {
        if accessWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: AccessView()))
            window.title = "MiddleFinger"
            window.styleMask = [.titled, .closable]
            window.level = .floating  // Keep the steps visible over System Settings.
            window.isReleasedWhenClosed = false
            window.center()
            accessWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        accessWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Event tap

    private func checkAccess() {
        if tap == nil {
            if startEventTap() { accessWindow?.close() }
        } else if !Access.isGranted {
            log.notice("Access was taken away")
            stopEventTap()
        }
    }

    private func startEventTap() -> Bool {
        guard Access.isGranted else { return false }
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: ClickRewriter.eventMask,
            callback: { _, type, event, refcon in
                Unmanaged<AppController>.fromOpaque(refcon!).takeUnretainedValue().handle(event, type: type)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else {
            log.error("Couldn't create the event tap")
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        log.info("Event tap running")
        updateMenuBar()
        return true
    }

    /// Without access, a tap left in place can block every click on the Mac.
    private func stopEventTap() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)  // Also removes it from the run loop.
        self.tap = nil
        releaseMiddleButton()
        updateMenuBar()
    }

    private func releaseMiddleButton() {
        guard let release = rewriter.interrupt() else { return }
        release.post(tap: .cgSessionEventTap)
        log.notice("Released an interrupted middle click")
    }

    private func handle(_ event: CGEvent, type: CGEventType) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            log.notice("Event tap disabled by the system")
            releaseMiddleButton()
            // Without access, leave it off for `checkAccess()` to remove.
            if let tap, Access.isGranted { CGEvent.tapEnable(tap: tap, enable: true) }
        } else {
            if type == .leftMouseDown || type == .rightMouseDown { touchDevices.cancelTaps() }
            rewriter.rewrite(event, type: type, fingers: touchDevices.fingers(includingTrackpads: TrackpadClick.isActive))
        }
    }
}
