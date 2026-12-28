import AppKit
import ServiceManagement
import SwiftUI
import os

@main
struct WhatsNextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra(isInserted: menuBarInsertion) {
            CalendarMenuBarMenu()
        } label: {
            CalendarMenuBarLabel()
        }
    }

    /// Reads the stored visibility flag so the scene only updates when visibility flips.
    private var menuBarInsertion: Binding<Bool> {
        let visible = AppModel.shared.showsMenuBarItem
        return Binding(
            get: { visible },
            set: { _ in }
        )
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppModel.shared.showSettings()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let fixedWidth: CGFloat = 400
    private static let minResizableHeight: CGFloat = 340
    private static let initialHeightCap: CGFloat = 560

    private var window: NSWindow?
    /// Until the user drags the window, its height follows the content (e.g. calendars loading).
    private var userResized = false

    func show() {
        AppModel.shared.store.refreshAccess()
        NSApp.activate()
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }

        userResized = false
        let hosting = NSHostingController(
            rootView: SettingsView { [weak self] naturalHeight in
                self?.updateVerticalBounds(naturalHeight: naturalHeight)
            })
        hosting.sizingOptions = []

        let window = CloseableWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.fixedWidth, height: 440),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.title = "What's Next Settings"
        // SwiftUI resets the window's size limits when its hosting controller owns the content.
        let container = NSViewController()
        container.view = NSView()
        container.addChild(hosting)
        hosting.view.autoresizingMask = [.width, .height]
        container.view.addSubview(hosting.view)
        window.contentViewController = container
        window.isReleasedWhenClosed = false
        window.delegate = self

        applyBounds(to: window, minContentHeight: Self.minResizableHeight, maxContentHeight: Self.initialHeightCap)
        window.setContentSize(NSSize(width: Self.fixedWidth, height: 440))
        window.center()
        window.makeKeyAndOrderFront(nil)
        // Otherwise the time field opens with its hour selected.
        window.makeFirstResponder(nil)
        self.window = window
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let clampedHeight = max(sender.minSize.height, min(sender.maxSize.height, frameSize.height))
        return NSSize(width: Self.fixedWidth, height: clampedHeight)
    }

    func windowWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSWindow, closing === window {
            window = nil
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        userResized = true
    }

    /// Locks width at `fixedWidth` and caps vertical growth at the exact height needed to show all
    /// calendars so dragging taller never creates dead space below the last calendar.
    private func updateVerticalBounds(naturalHeight: CGFloat) {
        guard let window, naturalHeight.isFinite, naturalHeight > 120 else { return }
        let screenCap = (window.screen?.visibleFrame.height ?? 900) - 80
        let maxHeight = min(ceil(naturalHeight), max(Self.minResizableHeight, floor(screenCap)))
        let minHeight = min(maxHeight, Self.minResizableHeight)

        applyBounds(to: window, minContentHeight: minHeight, maxContentHeight: maxHeight)

        let currentHeight = window.contentRect(forFrameRect: window.frame).height
        let targetHeight: CGFloat =
            if !userResized {
                min(maxHeight, Self.initialHeightCap)
            } else if currentHeight > maxHeight + 1 {
                maxHeight
            } else if currentHeight < minHeight - 1 {
                minHeight
            } else {
                currentHeight
            }

        let needsResize =
            abs(currentHeight - targetHeight) > 1
            || abs(window.frame.width - Self.fixedWidth) > 1
        guard needsResize else { return }

        let oldFrame = window.frame
        let newSize = window.frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: Self.fixedWidth, height: targetHeight)
        ).size
        let newOriginY = oldFrame.maxY - newSize.height
        window.setFrame(
            NSRect(origin: NSPoint(x: oldFrame.origin.x, y: newOriginY), size: newSize),
            display: true)
    }

    private func applyBounds(to window: NSWindow, minContentHeight: CGFloat, maxContentHeight: CGFloat) {
        let minContent = NSSize(width: Self.fixedWidth, height: minContentHeight)
        let maxContent = NSSize(width: Self.fixedWidth, height: maxContentHeight)
        window.contentMinSize = minContent
        window.contentMaxSize = maxContent
        window.minSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: minContent)).size
        window.maxSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: maxContent)).size
    }
}

/// Supports ⌘W and ⌘Q in an LSUIElement menu bar app without a main menu bar.
private final class CloseableWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w":
            close()
            return true
        case "q":
            NSApp.terminate(nil)
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }
}

enum LaunchAtLogin {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.okbytes.whats-next",
        category: "LaunchAtLogin")

    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static var isEnabled: Bool {
        status == .enabled
    }

    static func set(_ enabled: Bool) throws -> SMAppService.Status {
        let current = SMAppService.mainApp.status
        do {
            if enabled {
                if current == .requiresApproval {
                    return current
                }
                if current != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if current == .enabled || current == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            logger.error("Launch-at-login change failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
        return SMAppService.mainApp.status
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
