import Cocoa
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateOlderInstances()
        _ = HIDDeviceManager.shared
        setupMenuBar()

        let launchedInBackground = CommandLine.arguments.contains("--background") || AppSettings.shared.startHiddenInMenuBar
        if launchedInBackground && AppSettings.shared.hideDockIconWhenClosed {
            NSApp.setActivationPolicy(.accessory)
        } else {
            openSettingsWindow()
        }

        MouseEventEngine.shared.checkPermissionsAndStart(promptIfNeeded: !launchedInBackground)

        AppSettings.shared.$masterEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        MouseEventEngine.shared.$isAccessibilityGranted
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        HIDDeviceManager.shared.$connectedMice
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)
    }

    private func terminateOlderInstances() {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let bundleIDs = ["com.universal.magicmousepro", "com.local.m650magicmouse"]
        for bid in bundleIDs {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            for app in running where app.processIdentifier != currentPID {
                app.terminate()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if settingsWindow == nil || !settingsWindow!.isVisible {
            openSettingsWindow()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // Khi đóng cửa sổ cài đặt (nút Đỏ X), ứng dụng KHÔNG tắt mà vẫn chạy ngầm
    func windowWillClose(_ notification: Notification) {
        if AppSettings.shared.hideDockIconWhenClosed {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: "Universal Magic Mouse Pro")
            button.title = " Mouse Pro"
            button.imagePosition = .imageLeading
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let settings = AppSettings.shared
        let engine = MouseEventEngine.shared
        let mice = HIDDeviceManager.shared.connectedMice

        // 1. Mục đầu tiên luôn là Mở Cài Đặt (nổi bật, bấm là mở cửa sổ ngay lập tức)
        let openSettingsItem = NSMenuItem(
            title: "⚙️ Mở Cài Đặt & Gán Nút Chuột...",
            action: #selector(openSettingsWindow),
            keyEquivalent: ","
        )
        openSettingsItem.target = self
        menu.addItem(openSettingsItem)

        menu.addItem(.separator())

        // 2. Trạng thái hoạt động
        let activeMouseName = mice.first?.displayName ?? "Chuột rời"
        let statusTitle = engine.isAccessibilityGranted
            ? (settings.masterEnabled ? "🟢 Đang hoạt động (\(activeMouseName))" : "⏸️ Đang tạm dừng cử chỉ")
            : "⚠️ Cần cấp quyền Trợ năng (Accessibility)"

        let statusMenuItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        if !mice.isEmpty {
            menu.addItem(.separator())
            let headerItem = NSMenuItem(title: "Chuột đang kết nối:", action: nil, keyEquivalent: "")
            headerItem.isEnabled = false
            menu.addItem(headerItem)

            for mouse in mice {
                let item = NSMenuItem(
                    title: "  • \(mouse.displayName) (\(mouse.badgeText))",
                    action: #selector(selectMouseProfile(_:)),
                    keyEquivalent: ""
                )
                item.representedObject = mouse.id
                item.state = (settings.selectedProfileID == mouse.id) ? .on : .off
                item.target = self
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let toggleMaster = NSMenuItem(
            title: settings.masterEnabled ? "Tắt cử chỉ Magic Mouse" : "Bật cử chỉ Magic Mouse",
            action: #selector(toggleMasterEnabled),
            keyEquivalent: "e"
        )
        toggleMaster.target = self
        menu.addItem(toggleMaster)

        let toggleSmooth = NSMenuItem(
            title: "Cuộn mượt quán tính 120Hz (Smooth Scroll)",
            action: #selector(toggleSmoothScroll),
            keyEquivalent: ""
        )
        toggleSmooth.state = settings.smoothScrollEnabled ? .on : .off
        toggleSmooth.target = self
        menu.addItem(toggleSmooth)

        let toggleInvert = NSMenuItem(
            title: "Đảo chiều cuộn riêng cho chuột",
            action: #selector(toggleInvertScroll),
            keyEquivalent: ""
        )
        toggleInvert.state = settings.invertMouseScroll ? .on : .off
        toggleInvert.target = self
        menu.addItem(toggleInvert)

        let toggleLogin = NSMenuItem(
            title: "Tự khởi động cùng máy Mac",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        toggleLogin.state = settings.launchAtLogin ? .on : .off
        toggleLogin.target = self
        menu.addItem(toggleLogin)

        menu.addItem(.separator())

        let resetItem = NSMenuItem(
            title: "Khôi phục mặc định tối ưu",
            action: #selector(resetDefaults),
            keyEquivalent: ""
        )
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Thoát hoàn toàn",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func selectMouseProfile(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            AppSettings.shared.selectedProfileID = id
            rebuildMenu()
        }
    }

    @objc private func toggleMasterEnabled() {
        AppSettings.shared.masterEnabled.toggle()
        rebuildMenu()
    }

    @objc private func toggleSmoothScroll() {
        AppSettings.shared.smoothScrollEnabled.toggle()
        rebuildMenu()
    }

    @objc private func toggleInvertScroll() {
        AppSettings.shared.invertMouseScroll.toggle()
        rebuildMenu()
    }

    @objc private func toggleLaunchAtLogin() {
        AppSettings.shared.launchAtLogin.toggle()
        rebuildMenu()
    }

    @objc private func resetDefaults() {
        AppSettings.shared.resetToMagicMouseDefaults()
        rebuildMenu()
    }

    @objc func openSettingsWindow() {
        NSApp.setActivationPolicy(.regular)
        if settingsWindow == nil {
            let contentView = SettingsView()
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 720),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Universal Magic Mouse Pro – Quản lý Đa Chuột & Cử Chỉ"
            window.center()
            window.delegate = self
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView: contentView)
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }

        guard let window = settingsWindow else { return }
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.setIsVisible(true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func quitApp() {
        MouseEventEngine.shared.stopEventTap()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
