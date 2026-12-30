import Foundation
import Combine

// MARK: - Các hành động cử chỉ (Click & Kéo chuột)
enum GestureAction: String, CaseIterable, Codable, Identifiable {
    case none = "none"
    case passthrough = "passthrough"
    case spaceRight = "spaceRight"
    case spaceLeft = "spaceLeft"
    case missionControl = "missionControl"
    case appExpose = "appExpose"
    case showDesktop = "showDesktop"
    case launchpad = "launchpad"
    case smartZoom = "smartZoom"
    case browserBack = "browserBack"
    case browserForward = "browserForward"
    case lookUp = "lookUp"
    case newTab = "newTab"
    case closeTab = "closeTab"
    case nextTab = "nextTab"
    case prevTab = "prevTab"
    case spotlight = "spotlight"
    case screenshot = "screenshot"
    case copy = "copy"
    case paste = "paste"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Không làm gì (Tắt)"
        case .passthrough: return "Mặc định của nút chuột (Click gốc)"
        case .spaceRight: return "Chuyển sang Desktop bên phải (Space →)"
        case .spaceLeft: return "Chuyển sang Desktop bên trái (← Space)"
        case .missionControl: return "Mission Control (Xem mọi cửa sổ)"
        case .appExpose: return "App Exposé (Cửa sổ ứng dụng hiện tại)"
        case .showDesktop: return "Hiện Màn hình nền (Show Desktop)"
        case .launchpad: return "Mở Launchpad / Apps"
        case .smartZoom: return "Smart Zoom (Phóng to như gõ đúp Magic Mouse)"
        case .browserBack: return "Quay lại trang trước (Back ⌘[)"
        case .browserForward: return "Tiến tới trang sau (Forward ⌘])"
        case .lookUp: return "Tra từ / Xem nhanh (Look Up ⌃⌘D)"
        case .newTab: return "Mở Tab mới (⌘T)"
        case .closeTab: return "Đóng Tab hiện tại (⌘W)"
        case .nextTab: return "Chuyển sang Tab kế tiếp (⌃Tab)"
        case .prevTab: return "Chuyển về Tab trước đó (⌃⇧Tab)"
        case .spotlight: return "Mở tìm kiếm Spotlight (⌘Space)"
        case .screenshot: return "Chụp ảnh màn hình (⇧⌘4)"
        case .copy: return "Sao chép (⌘C)"
        case .paste: return "Dán (⌘V)"
        }
    }
}

// MARK: - Hành động khi Giữ nút + Lăn con lăn
enum WheelModifierAction: String, CaseIterable, Codable, Identifiable {
    case none = "none"
    case horizontalScroll = "horizontalScroll"
    case pinchZoom = "pinchZoom"
    case switchSpaces = "switchSpaces"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Cuộn dọc bình thường"
        case .horizontalScroll: return "Cuộn ngang (Horizontal Scroll như Magic Mouse)"
        case .pinchZoom: return "Phóng to / Thu nhỏ mượt (Pinch to Zoom)"
        case .switchSpaces: return "Lăn để chuyển Desktop (Trái / Phải)"
        }
    }
}

// MARK: - Cấu hình cho từng nút trên chuột
struct ButtonGestureMapping: Codable, Equatable {
    var enabled: Bool
    var singleClick: GestureAction
    var dragLeft: GestureAction
    var dragRight: GestureAction
    var dragUp: GestureAction
    var dragDown: GestureAction
    var holdAndScroll: WheelModifierAction
}

// MARK: - Hồ sơ cấu hình riêng cho từng loại chuột (Per-Mouse Profile)
struct MouseDeviceProfile: Codable, Equatable, Identifiable {
    var id: String // deviceID hoặc "default"
    var deviceName: String
    var sideBottomButton: ButtonGestureMapping
    var sideTopButton: ButtonGestureMapping
    var middleButton: ButtonGestureMapping
    var rightClickButton: ButtonGestureMapping
    var extraButton6: ButtonGestureMapping
    var dragThreshold: Double
    var allowContinuousDrag: Bool
    var smoothScrollEnabled: Bool
    var invertMouseScroll: Bool
    var scrollSpeedMultiplier: Double
    var scrollSmoothness: Double

    static func defaultProfile(id: String = "default", name: String = "Cấu hình Chuột Chung (Mọi loại chuột)") -> MouseDeviceProfile {
        return MouseDeviceProfile(
            id: id,
            deviceName: name,
            sideBottomButton: AppSettings.defaultSideBottomMapping(),
            sideTopButton: AppSettings.defaultSideTopMapping(),
            middleButton: AppSettings.defaultMiddleMapping(),
            rightClickButton: AppSettings.defaultRightClickMapping(),
            extraButton6: AppSettings.defaultExtraButtonMapping(),
            dragThreshold: 28.0,
            allowContinuousDrag: false,
            smoothScrollEnabled: true,
            invertMouseScroll: true,
            scrollSpeedMultiplier: 1.25,
            scrollSmoothness: 0.84
        )
    }
}

// MARK: - Toàn bộ cấu hình ứng dụng (Hỗ trợ Đa Chuột & Lưu tự động vào UserDefaults)
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let storageKey = "com.m650.magicmouse.settings.v5"
    private var isLoading = false

    @Published var masterEnabled: Bool = true { didSet { save() } }
    @Published var launchAtLogin: Bool = false {
        didSet {
            guard !isLoading else { return }
            updateLaunchAtLoginAgent(enabled: launchAtLogin)
            save()
        }
    }
    @Published var startHiddenInMenuBar: Bool = false { didSet { save() } }
    @Published var hideDockIconWhenClosed: Bool = false { didSet { save() } }

    // Danh sách hồ sơ cấu hình theo từng mã chuột (deviceID -> MouseDeviceProfile)
    @Published var profiles: [String: MouseDeviceProfile] = [:] { didSet { save() } }
    @Published var selectedProfileID: String = "default" {
        didSet {
            guard !isLoading else { return }
            applyProfileToPublishedProperties(profileID: selectedProfileID)
            save()
        }
    }

    // Các thuộc tính của hồ sơ chuột đang chọn (Binding trực tiếp lên UI)
    @Published var sideBottomButton: ButtonGestureMapping { didSet { syncCurrentProfileAndSave() } }
    @Published var sideTopButton: ButtonGestureMapping { didSet { syncCurrentProfileAndSave() } }
    @Published var middleButton: ButtonGestureMapping { didSet { syncCurrentProfileAndSave() } }
    @Published var rightClickButton: ButtonGestureMapping { didSet { syncCurrentProfileAndSave() } }
    @Published var extraButton6: ButtonGestureMapping { didSet { syncCurrentProfileAndSave() } }

    @Published var dragThreshold: Double = 28.0 { didSet { syncCurrentProfileAndSave() } }
    @Published var allowContinuousDrag: Bool = false { didSet { syncCurrentProfileAndSave() } }
    @Published var smoothScrollEnabled: Bool = true { didSet { syncCurrentProfileAndSave() } }
    @Published var invertMouseScroll: Bool = true { didSet { syncCurrentProfileAndSave() } }
    @Published var scrollSpeedMultiplier: Double = 1.25 { didSet { syncCurrentProfileAndSave() } }
    @Published var scrollSmoothness: Double = 0.84 { didSet { syncCurrentProfileAndSave() } }

    struct PersistedData: Codable {
        var masterEnabled: Bool
        var launchAtLogin: Bool
        var startHiddenInMenuBar: Bool
        var hideDockIconWhenClosed: Bool?
        var selectedProfileID: String
        var profiles: [String: MouseDeviceProfile]
    }

    private init() {
        self.sideBottomButton = Self.defaultSideBottomMapping()
        self.sideTopButton = Self.defaultSideTopMapping()
        self.middleButton = Self.defaultMiddleMapping()
        self.rightClickButton = Self.defaultRightClickMapping()
        self.extraButton6 = Self.defaultExtraButtonMapping()

        let defProfile = MouseDeviceProfile.defaultProfile()
        self.profiles = ["default": defProfile]
        load()
    }

    // MARK: - Bộ thiết lập mặc định thông minh, tách biệt từng nút KHÔNG bị trùng lặp
    static func defaultSideBottomMapping() -> ButtonGestureMapping {
        // Nút Hông Dưới (Button 4): Chuyên trị cử chỉ đa nhiệm Magic Mouse (Space Trái/Phải, Mission Control, App Exposé, Cuộn ngang)
        return ButtonGestureMapping(
            enabled: true,
            singleClick: .browserBack,
            dragLeft: .spaceRight,
            dragRight: .spaceLeft,
            dragUp: .missionControl,
            dragDown: .appExpose,
            holdAndScroll: .horizontalScroll
        )
    }

    static func defaultSideTopMapping() -> ButtonGestureMapping {
        // Nút Hông Trên (Button 5): Chuyên trị Phóng to (Smart Zoom / Pinch Zoom) & Quản lý Tab trình duyệt (Chuyển Tab, Mở/Đóng Tab)
        return ButtonGestureMapping(
            enabled: true,
            singleClick: .smartZoom,
            dragLeft: .prevTab,
            dragRight: .nextTab,
            dragUp: .newTab,
            dragDown: .closeTab,
            holdAndScroll: .pinchZoom
        )
    }

    static func defaultMiddleMapping() -> ButtonGestureMapping {
        // Nút Giữa (Con lăn): Click đơn giữ nguyên Middle Click, Kéo lên chụp màn hình, Kéo xuống Hiện Desktop, Kéo trái/phải mở Spotlight/Launchpad
        return ButtonGestureMapping(
            enabled: true,
            singleClick: .passthrough,
            dragLeft: .spotlight,
            dragRight: .launchpad,
            dragUp: .screenshot,
            dragDown: .showDesktop,
            holdAndScroll: .switchSpaces
        )
    }

    static func defaultRightClickMapping() -> ButtonGestureMapping {
        // Nút Chuột Phải: Click đơn vẫn mở Menu Chuột Phải bình thường 100%, Giữ + Kéo thực hiện cử chỉ Magic Mouse
        return ButtonGestureMapping(
            enabled: true,
            singleClick: .passthrough,
            dragLeft: .spaceRight,
            dragRight: .spaceLeft,
            dragUp: .missionControl,
            dragDown: .appExpose,
            holdAndScroll: .horizontalScroll
        )
    }

    static func defaultExtraButtonMapping() -> ButtonGestureMapping {
        // Nút Phụ #6 (Dành cho chuột Gaming / Đa năng như MX Master, Razer, G502...)
        return ButtonGestureMapping(
            enabled: true,
            singleClick: .lookUp,
            dragLeft: .copy,
            dragRight: .paste,
            dragUp: .missionControl,
            dragDown: .showDesktop,
            holdAndScroll: .pinchZoom
        )
    }

    // Tự động đồng bộ khi phát hiện chuột mới cắm vào máy Mac
    func syncWithConnectedMice(_ mice: [ConnectedMouseDevice]) {
        isLoading = true
        for mouse in mice {
            if profiles[mouse.id] == nil {
                var newProfile = MouseDeviceProfile.defaultProfile(id: mouse.id, name: mouse.displayName)
                // Nếu là chuột chỉ có 3 nút (không có nút hông), tự động bật cử chỉ kéo trên Chuột Phải cho chuột đó!
                if mouse.buttonCount <= 3 {
                    newProfile.rightClickButton.enabled = true
                }
                profiles[mouse.id] = newProfile
            } else {
                profiles[mouse.id]?.deviceName = mouse.displayName
            }
        }
        // Nếu đang ở "default" mà tìm thấy chuột thật đang kết nối, tự động chọn hồ sơ của chuột đó
        if selectedProfileID == "default", let firstMouse = mice.first {
            selectedProfileID = firstMouse.id
            isLoading = false
            applyProfileToPublishedProperties(profileID: firstMouse.id)
        } else {
            isLoading = false
        }
        save()
    }

    private func applyProfileToPublishedProperties(profileID: String) {
        guard let prof = profiles[profileID] ?? profiles["default"] else { return }
        isLoading = true
        sideBottomButton = prof.sideBottomButton
        sideTopButton = prof.sideTopButton
        middleButton = prof.middleButton
        rightClickButton = prof.rightClickButton
        extraButton6 = prof.extraButton6
        dragThreshold = prof.dragThreshold
        allowContinuousDrag = prof.allowContinuousDrag
        smoothScrollEnabled = prof.smoothScrollEnabled
        invertMouseScroll = prof.invertMouseScroll
        scrollSpeedMultiplier = prof.scrollSpeedMultiplier
        scrollSmoothness = prof.scrollSmoothness
        isLoading = false
    }

    private func syncCurrentProfileAndSave() {
        guard !isLoading else { return }
        let currentName = profiles[selectedProfileID]?.deviceName ?? "Cấu hình Chuột Chung"
        profiles[selectedProfileID] = MouseDeviceProfile(
            id: selectedProfileID,
            deviceName: currentName,
            sideBottomButton: sideBottomButton,
            sideTopButton: sideTopButton,
            middleButton: middleButton,
            rightClickButton: rightClickButton,
            extraButton6: extraButton6,
            dragThreshold: dragThreshold,
            allowContinuousDrag: allowContinuousDrag,
            smoothScrollEnabled: smoothScrollEnabled,
            invertMouseScroll: invertMouseScroll,
            scrollSpeedMultiplier: scrollSpeedMultiplier,
            scrollSmoothness: scrollSmoothness
        )
        save()
    }

    func resetToMagicMouseDefaults() {
        isLoading = true
        sideBottomButton = Self.defaultSideBottomMapping()
        sideTopButton = Self.defaultSideTopMapping()
        middleButton = Self.defaultMiddleMapping()
        rightClickButton = Self.defaultRightClickMapping()
        extraButton6 = Self.defaultExtraButtonMapping()
        dragThreshold = 28.0
        allowContinuousDrag = false
        smoothScrollEnabled = true
        invertMouseScroll = true
        scrollSpeedMultiplier = 1.25
        scrollSmoothness = 0.84
        isLoading = false
        syncCurrentProfileAndSave()
    }

    func swapNaturalDragDirection() {
        let oldBottomLeft = sideBottomButton.dragLeft
        sideBottomButton.dragLeft = sideBottomButton.dragRight
        sideBottomButton.dragRight = oldBottomLeft

        let oldTopLeft = sideTopButton.dragLeft
        sideTopButton.dragLeft = sideTopButton.dragRight
        sideTopButton.dragRight = oldTopLeft

        let oldMidLeft = middleButton.dragLeft
        middleButton.dragLeft = middleButton.dragRight
        middleButton.dragRight = oldMidLeft

        let oldRightLeft = rightClickButton.dragLeft
        rightClickButton.dragLeft = rightClickButton.dragRight
        rightClickButton.dragRight = oldRightLeft
    }

    func mapping(forButtonNumber buttonNumber: Int64) -> ButtonGestureMapping? {
        switch buttonNumber {
        case 1: return rightClickButton  // Nút Chuột Phải (Right Click)
        case 2: return middleButton      // Nút Giữa (Con lăn)
        case 3: return sideBottomButton  // Nút Hông Dưới (Button 4)
        case 4: return sideTopButton     // Nút Hông Trên (Button 5)
        default:
            if buttonNumber >= 5 {
                return extraButton6      // Nút Phụ #6 trở lên (DPI Shift / Gesture Button trên chuột khác)
            }
            return nil
        }
    }

    // MARK: - Cài đặt LaunchAgent tự động chạy ngầm khi bật máy Mac
    private var launchAgentURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/LaunchAgents/com.universal.magicmousepro.plist")
    }

    func updateLaunchAtLoginAgent(enabled: Bool) {
        let fm = FileManager.default
        let oldPlist = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/com.local.m650magicmouse.plist")
        try? fm.removeItem(at: oldPlist)

        if enabled {
            let appExecutable = Bundle.main.executablePath ?? "/Applications/Universal Magic Mouse Pro.app/Contents/MacOS/UniversalMagicMousePro"
            let plistContent = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>com.universal.magicmousepro</string>
                <key>ProgramArguments</key>
                <array>
                    <string>\(appExecutable)</string>
                    <string>--background</string>
                </array>
                <key>RunAtLoad</key>
                <true/>
                <key>KeepAlive</key>
                <false/>
            </dict>
            </plist>
            """
            let dir = launchAgentURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? plistContent.write(to: launchAgentURL, atomically: true, encoding: .utf8)
        } else {
            try? fm.removeItem(at: launchAgentURL)
        }
    }

    private func save() {
        guard !isLoading else { return }
        let data = PersistedData(
            masterEnabled: masterEnabled,
            launchAtLogin: launchAtLogin,
            startHiddenInMenuBar: startHiddenInMenuBar,
            hideDockIconWhenClosed: hideDockIconWhenClosed,
            selectedProfileID: selectedProfileID,
            profiles: profiles
        )
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let raw = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(PersistedData.self, from: raw) else {
            return
        }
        masterEnabled = decoded.masterEnabled
        launchAtLogin = decoded.launchAtLogin
        startHiddenInMenuBar = decoded.startHiddenInMenuBar
        hideDockIconWhenClosed = decoded.hideDockIconWhenClosed ?? false
        profiles = decoded.profiles
        if profiles["default"] == nil {
            profiles["default"] = MouseDeviceProfile.defaultProfile()
        }
        selectedProfileID = decoded.selectedProfileID
        applyProfileToPublishedProperties(profileID: selectedProfileID)
    }
}
