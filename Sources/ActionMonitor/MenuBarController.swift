import ActionMonitorCore
import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = MonitorModel()
    private let login = LoginItemModel()
    private let popover = NSPopover()
    private var item: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        if let button = item.button {
            let icon = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "ActionMonitor")
            icon?.isTemplate = true
            button.image = icon
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.toolTip = "ActionMonitor"
            button.setAccessibilityLabel("ActionMonitor")
            button.target = self
            button.action = #selector(click(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseDown])
        }
        popover.behavior = .transient
        popover.delegate = self
        model.onTitleChange = { [weak self] style, title in self?.updateTitle(style, title) }
        updateTitle(model.style, model.style.title(frame: nil))
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        model.start()
    }

    private func updateTitle(_ style: MenuBarStyle, _ title: String) {
        guard let item, let button = item.button else { return }
        if button.title != title { button.title = title }
        button.imagePosition = style == .icon ? .imageOnly : .imageLeading
        if style == .icon {
            item.length = NSStatusItem.squareLength
        } else {
            let exemplar: String
            switch style {
            case .cpu, .memory: exemplar = "100%"
            case .temperature: exemplar = "100°"
            case .power: exemplar = "100.0 W"
            case .temperatureAndCPU: exemplar = "100° · 100%"
            case .icon: return
            }
            let width = (exemplar as NSString).size(withAttributes: [.font: button.font!]).width
            item.length = ceil(width) + (button.image?.size.width ?? 18) + 15
        }
    }

    @objc private func click(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseDown || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let language = model.language
            let menu = NSMenu()
            menu.addItem(popover.isShown ? actionItem(language.text(.closePanel), #selector(closePanel))
                                         : actionItem(language.text(.openPanel), #selector(openPanel)))
            menu.addItem(.separator())
            let styles = NSMenu()
            let parent = NSMenuItem(title: language.text(.menuStyle), action: nil, keyEquivalent: "")
            parent.submenu = styles
            menu.addItem(parent)
            for style in MenuBarStyle.allCases {
                let option = actionItem(language.text(style.labelKey), #selector(selectStyle(_:)))
                option.representedObject = style.rawValue
                option.state = model.style == style ? .on : .off
                styles.addItem(option)
            }
            menu.addItem(.separator())
            menu.addItem(actionItem(language.text(.quitApp), #selector(quit)))
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 3), in: button)
        } else if popover.isShown { closePanel() }
        else { openPanel() }
    }

    private func actionItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let option = NSMenuItem(title: title, action: action, keyEquivalent: "")
        option.target = self
        return option
    }

    @objc private func selectStyle(_ item: NSMenuItem) {
        if let raw = item.representedObject as? String, let style = MenuBarStyle(rawValue: raw) { model.style = style }
    }

    @objc private func closePanel() { popover.performClose(nil) }

    @objc private func openPanel() {
        guard !popover.isShown, let button = item?.button else { return }
        if popover.contentViewController == nil {
            let host = NSHostingController(rootView: MonitorPanel(model: model, login: login))
            host.sizingOptions = [.preferredContentSize]
            popover.contentViewController = host
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverWillShow(_ notification: Notification) { model.setPanelOpen(true) }
    func popoverDidClose(_ notification: Notification) { model.setPanelOpen(false) }
    func applicationDidBecomeActive(_ notification: Notification) { if model.showingSettings { login.refresh() } }
    @objc private func willSleep() { model.setAsleep(true) }
    @objc private func didWake() { model.setAsleep(false) }
    @objc private func quit() { NSApp.terminate(nil) }
}
