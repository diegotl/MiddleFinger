import AppKit
import SwiftUI
import os

let log = Logger(subsystem: "local.middlefinger", category: "app")

final class AppController: NSObject, NSApplicationDelegate {
    private let mouse = MagicMouse()
    private var rewriter = ClickRewriter()
    private var tap: CFMachPort?

    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let allowItem = NSMenuItem(title: "Allow Access…", action: #selector(showAccessWindow), keyEquivalent: "")
    private let iconMenu = NSMenu()
    private var accessWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMenuBar()
        mouse.start()
        if startEventTap() { return }

        log.notice("Waiting for access")
        Access.request()
        showAccessWindow()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            guard let self, self.startEventTap() else { return }
            timer.invalidate()
            self.accessWindow?.close()
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    // MARK: Menu bar

    private func setUpMenuBar() {
        let menu = NSMenu()
        allowItem.target = self
        menu.addItem(statusLine)
        menu.addItem(allowItem)
        menu.addItem(.separator())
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
        menu.addItem(NSMenuItem(title: "Quit MiddleFinger", action: #selector(NSApplication.terminate), keyEquivalent: "q"))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = menu
        updateIcon()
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

    private func handle(_ event: CGEvent, type: CGEventType) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else {
            rewriter.rewrite(event, type: type, fingers: mouse.fingers)
        }
    }
}
