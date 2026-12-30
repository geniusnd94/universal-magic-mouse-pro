import Cocoa
import CoreGraphics
import ApplicationServices

// MARK: - Liên kết các API hệ thống của macOS (CoreDock, SymbolicHotKey, IOHIDEvent & SkyLight)
@_silgen_name("CoreDockSendNotification")
func CoreDockSendNotification(_ notification: CFString, _ unknown: UnsafeMutableRawPointer?) -> Int32

@_silgen_name("CGSGetSymbolicHotKeyValue")
func CGSGetSymbolicHotKeyValue(
    _ hotKey: Int32,
    _ outKeyEquivalent: UnsafeMutablePointer<UInt16>?,
    _ outVirtualKeyCode: UnsafeMutablePointer<UInt16>?,
    _ outModifiers: UnsafeMutablePointer<UInt64>?
) -> Int32

@_silgen_name("CGSIsSymbolicHotKeyEnabled")
func CGSIsSymbolicHotKeyEnabled(_ hotKey: Int32) -> Bool

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> Int32

@_silgen_name("IOHIDEventCreateZoomToggleEvent")
func IOHIDEventCreateZoomToggleEvent(
    _ allocator: CFAllocator?,
    _ timeStamp: UInt64,
    _ options: UInt32
) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDEventCreateScaleEvent")
func IOHIDEventCreateScaleEvent(
    _ allocator: CFAllocator?,
    _ timeStamp: UInt64,
    _ scaleX: Float,
    _ scaleY: Float,
    _ scaleZ: Float,
    _ options: UInt32
) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDEventSetPhase")
func IOHIDEventSetPhase(_ event: CFTypeRef, _ phase: UInt16)

@_silgen_name("SLEventSetIOHIDEvent")
func SLEventSetIOHIDEvent(_ cgEvent: CGEvent, _ hidEvent: CFTypeRef)

enum SymbolicHotKey: Int32 {
    case missionControl = 32
    case appExpose = 33
    case showDesktop = 36
    case lookUp = 70
    case spaceLeft = 79
    case spaceRight = 81
    case launchpad = 160
}

enum SystemActions {
    static let syntheticEventMarker: Int64 = 0x4D363530 // "M650"
    private static var cachedDockPid: pid_t = 0

    // Tìm PID của tiến trình Dock.app để truyền trực tiếp sự kiện Fluid Gesture (type=30, hidType=23)
    private static func resolveDockPid() -> pid_t {
        if cachedDockPid > 0 && kill(cachedDockPid, 0) == 0 {
            return cachedDockPid
        }
        if let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            cachedDockPid = dockApp.processIdentifier
            return cachedDockPid
        }
        return 0
    }

    // Kiểm tra xem hành động có hỗ trợ Kéo Tương Tác Từng Millimet (Interactive Fluid Gesture) hay không
    // Lưu ý: Trên macOS 26 (Tahoe), Launchpad đã được thay bằng cửa sổ Apps (com.apple.launchpad.toggle)
    // và Show Desktop là chế độ bật/tắt 2 chiều, nên thực thi tức thời qua CoreDockSendNotification sẽ chuẩn xác 100%.
    static func isFluidGesture(_ action: GestureAction) -> Bool {
        switch action {
        case .spaceLeft, .spaceRight, .missionControl, .appExpose:
            return true
        default:
            return false
        }
    }

    // MARK: - Truyền sự kiện Kéo Màn Hình Lơ Lửng Từng Millimet (Interactive Fluid Swipe) trực tiếp tới Dock.app
    // Dựa trên cấu trúc DOCKGestures & DOCKGestureEvent của macOS:
    // - field 55 (type) = 30 (0x1e = kCGEventDockControl)
    // - field 110 (0x6e) = 23 (0x17 = kIOHIDEventTypeDockSwipe)
    // - field 132 (0x84) = phase (1: Began, 2: Changed, 4: Ended, 8: Canceled)
    // - field 123 (0x7b) = motion (1: Horizontal Space, 2: Vertical Expose, 3: Pinch Launchpad/Desktop)
    // - field 124 (0x7c) = progress (Double có dấu theo hướng cử chỉ)
    // - field 129 (0x81) = velocity (Double có dấu theo hướng cử chỉ)
    // - field 136 (0x88) = naturalDirection (1)
    // - field 115 (0x73) = swipeMask (8: SpaceRight, 4: SpaceLeft, 2: MissionControl, 1: AppExpose, 16: Launchpad, 32: ShowDesktop)
    static func postDockFluidSwipe(
        action: GestureAction,
        phase: Int64,
        progress: Double,
        velocity: Double,
        isCanceled: Bool = false
    ) {
        let motion: Int64
        let sign: Double
        let swipeMask: Int64

        switch action {
        case .spaceRight:
            // kDGSwipeLeftGesture (gestureType = 4) -> Chuyển sang Space bên Phải
            motion = 1
            sign = -1.0
            swipeMask = 8
        case .spaceLeft:
            // kDGSwipeRightGesture (gestureType = 3) -> Chuyển sang Space bên Trái
            motion = 1
            sign = 1.0
            swipeMask = 4
        case .missionControl:
            // kDGSwipeUpGesture (gestureType = 1) -> Mở Mission Control
            motion = 2
            sign = 1.0
            swipeMask = 2
        case .appExpose:
            // kDGSwipeDownGesture (gestureType = 2) -> Mở App Exposé
            motion = 2
            sign = -1.0
            swipeMask = 1
        case .launchpad:
            // kDGCollapseGesture (gestureType = 5) -> Mở Launchpad
            motion = 3
            sign = -1.0
            swipeMask = 16
        case .showDesktop:
            // kDGExpandGesture (gestureType = 6) -> Hiện Desktop
            motion = 3
            sign = 1.0
            swipeMask = 32
        default:
            return
        }

        guard let source = CGEventSource(stateID: .privateState),
              let ev = CGEvent(source: source),
              let typeField = CGEventField(rawValue: 55),
              let hidTypeField = CGEventField(rawValue: 110),
              let swipeMaskField = CGEventField(rawValue: 115),
              let motionField = CGEventField(rawValue: 123),
              let progressField = CGEventField(rawValue: 124),
              let velocityField = CGEventField(rawValue: 129),
              let phaseField = CGEventField(rawValue: 132),
              let directionField = CGEventField(rawValue: 136) else {
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let screenHeight = NSScreen.screens.first?.frame.height ?? 1080.0
        ev.location = CGPoint(x: mouseLoc.x, y: screenHeight - mouseLoc.y)

        // Đảm bảo progress luôn khác 0.0 để _gestureTypeForEvent: nhận diện đúng dấu hướng cử chỉ ở mọi phase
        let clampedProgress = max(0.002, min(1.0, abs(progress)))
        let signedProgress = sign * clampedProgress
        let signedVelocity = sign * velocity
        let effectivePhase: Int64 = isCanceled ? 8 : phase
        let effectiveMask: Int64 = isCanceled ? 0 : swipeMask

        ev.setIntegerValueField(typeField, value: 30)                  // 0x1e: kCGEventDockControl
        ev.setIntegerValueField(hidTypeField, value: 23)               // 0x17: kIOHIDEventTypeDockSwipe
        ev.setIntegerValueField(phaseField, value: effectivePhase)     // 1: Began, 2: Changed, 4: Ended, 8: Canceled
        ev.setIntegerValueField(motionField, value: motion)            // 1: Horizontal, 2: Vertical, 3: Pinch
        ev.setIntegerValueField(directionField, value: 1)              // _reversed = 0
        ev.setIntegerValueField(swipeMaskField, value: effectiveMask)  // _movedEnough flag
        ev.setDoubleValueField(progressField, value: signedProgress)   // Tiến độ kéo từng mm
        ev.setDoubleValueField(velocityField, value: signedVelocity)   // Vận tốc nhả chuột
        ev.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)

        let dockPid = resolveDockPid()
        if dockPid > 0 {
            ev.postToPid(dockPid)
        } else {
            ev.post(tap: .cghidEventTap)
        }
    }

    // Thực thi một cử chỉ tức thời (khi dùng Click đơn hoặc Cuộn chuột)
    static func perform(_ action: GestureAction) {
        switch action {
        case .none, .passthrough:
            break
        case .spaceRight:
            triggerSymbolicHotKey(.spaceRight, fallbackKeyCode: 124, fallbackFlags: [.maskControl, .maskSecondaryFn])
        case .spaceLeft:
            triggerSymbolicHotKey(.spaceLeft, fallbackKeyCode: 123, fallbackFlags: [.maskControl, .maskSecondaryFn])
        case .missionControl:
            let res = CoreDockSendNotification("com.apple.expose.awake" as CFString, nil)
            if res != 0 {
                triggerSymbolicHotKey(.missionControl, fallbackKeyCode: 126, fallbackFlags: [.maskControl, .maskSecondaryFn])
            }
        case .appExpose:
            let res = CoreDockSendNotification("com.apple.expose.front.awake" as CFString, nil)
            if res != 0 {
                triggerSymbolicHotKey(.appExpose, fallbackKeyCode: 125, fallbackFlags: [.maskControl, .maskSecondaryFn])
            }
        case .showDesktop:
            let res = CoreDockSendNotification("com.apple.showdesktop.awake" as CFString, nil)
            if res != 0 {
                triggerSymbolicHotKey(.showDesktop, fallbackKeyCode: 103, fallbackFlags: .maskSecondaryFn)
            }
        case .launchpad:
            let res = CoreDockSendNotification("com.apple.launchpad.toggle" as CFString, nil)
            if res != 0 {
                triggerSymbolicHotKey(.launchpad, fallbackKeyCode: 131, fallbackFlags: .maskSecondaryFn)
            }
        case .smartZoom:
            performSmartZoom()
        case .browserBack:
            sendKeyShortcut(keyCode: 33, flags: .maskCommand) // Cmd + [
        case .browserForward:
            sendKeyShortcut(keyCode: 30, flags: .maskCommand) // Cmd + ]
        case .lookUp:
            sendKeyShortcut(keyCode: 2, flags: [.maskCommand, .maskControl]) // Ctrl + Cmd + D
        case .newTab:
            sendKeyShortcut(keyCode: 17, flags: .maskCommand) // Cmd + T
        case .closeTab:
            sendKeyShortcut(keyCode: 13, flags: .maskCommand) // Cmd + W
        case .nextTab:
            sendKeyShortcut(keyCode: 48, flags: .maskControl) // Ctrl + Tab
        case .prevTab:
            sendKeyShortcut(keyCode: 48, flags: [.maskControl, .maskShift]) // Ctrl + Shift + Tab
        case .spotlight:
            sendKeyShortcut(keyCode: 49, flags: .maskCommand) // Cmd + Space
        case .screenshot:
            sendKeyShortcut(keyCode: 21, flags: [.maskCommand, .maskShift]) // Cmd + Shift + 4
        case .copy:
            sendKeyShortcut(keyCode: 8, flags: .maskCommand) // Cmd + C
        case .paste:
            sendKeyShortcut(keyCode: 9, flags: .maskCommand) // Cmd + V
        }
    }

    // MARK: - Kích hoạt Symbolic HotKey chuẩn xác (Chuyển Space Trái/Phải, Mission Control...)
    static func triggerSymbolicHotKey(
        _ hotKey: SymbolicHotKey,
        fallbackKeyCode: CGKeyCode,
        fallbackFlags: CGEventFlags
    ) {
        let wasEnabled = CGSIsSymbolicHotKeyEnabled(hotKey.rawValue)
        if !wasEnabled {
            _ = CGSSetSymbolicHotKeyEnabled(hotKey.rawValue, true)
        }

        var keyEquiv: UInt16 = 0
        var virtualKeyCode: UInt16 = 0
        var modifiers: UInt64 = 0
        let status = CGSGetSymbolicHotKeyValue(hotKey.rawValue, &keyEquiv, &virtualKeyCode, &modifiers)

        let keyCodeToUse: CGKeyCode
        var flagsToUse: CGEventFlags

        if status == 0 && virtualKeyCode != 0 && virtualKeyCode != 65535 {
            keyCodeToUse = CGKeyCode(virtualKeyCode)
            flagsToUse = CGEventFlags(rawValue: modifiers)
            if (123...126).contains(keyCodeToUse) {
                flagsToUse.insert(.maskSecondaryFn)
            }
        } else {
            keyCodeToUse = fallbackKeyCode
            flagsToUse = fallbackFlags
        }

        sendKeyShortcut(keyCode: keyCodeToUse, flags: flagsToUse)

        if !wasEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                _ = CGSSetSymbolicHotKeyEnabled(hotKey.rawValue, false)
            }
        }
    }

    // MARK: - Giả lập gõ đúp 1 ngón trên Magic Mouse (Smart Zoom với IOHIDEvent thật)
    static func performSmartZoom() {
        guard let source = CGEventSource(stateID: .privateState),
              let ev = CGEvent(source: source),
              let hidEvent = IOHIDEventCreateZoomToggleEvent(kCFAllocatorDefault, mach_absolute_time(), 0)?.takeRetainedValue(),
              let typeField = CGEventField(rawValue: 55),
              let hidTypeField = CGEventField(rawValue: 110) else {
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let screenHeight = NSScreen.main?.frame.height ?? 1080.0
        ev.location = CGPoint(x: mouseLoc.x, y: screenHeight - mouseLoc.y)

        IOHIDEventSetPhase(hidEvent, 1) // Phase Began/Instant
        ev.setIntegerValueField(typeField, value: 29)    // kCGEventGesture
        ev.setIntegerValueField(hidTypeField, value: 22) // kIOHIDEventTypeZoomToggle
        ev.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        SLEventSetIOHIDEvent(ev, hidEvent)

        ev.post(tap: .cghidEventTap)
    }

    // MARK: - Giả lập Pinch to Zoom mượt như Trackpad / Magic Mouse (với IOHIDEventCreateScaleEvent thật)
    static func performPinchZoom(deltaY: Double, phase: Int64) {
        let zoomAmount = Float(max(-0.25, min(0.25, deltaY * 0.018)))
        guard let source = CGEventSource(stateID: .privateState),
              let zoomEvent = CGEvent(source: source),
              let hidEvent = IOHIDEventCreateScaleEvent(kCFAllocatorDefault, mach_absolute_time(), zoomAmount, zoomAmount, 0, 0)?.takeRetainedValue(),
              let typeField = CGEventField(rawValue: 55),
              let hidTypeField = CGEventField(rawValue: 110),
              let zoomValField = CGEventField(rawValue: 113),
              let phaseField = CGEventField(rawValue: 132) else {
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let screenHeight = NSScreen.main?.frame.height ?? 1080.0
        zoomEvent.location = CGPoint(x: mouseLoc.x, y: screenHeight - mouseLoc.y)

        IOHIDEventSetPhase(hidEvent, UInt16(phase))
        zoomEvent.setIntegerValueField(typeField, value: 29)
        zoomEvent.setIntegerValueField(hidTypeField, value: 8)
        zoomEvent.setDoubleValueField(zoomValField, value: Double(zoomAmount))
        zoomEvent.setIntegerValueField(phaseField, value: phase)
        zoomEvent.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        SLEventSetIOHIDEvent(zoomEvent, hidEvent)

        zoomEvent.post(tap: .cghidEventTap)
    }

    // MARK: - Gửi tổ hợp phím tắt hệ thống (Bao gồm cả sự kiện nhấn giữ phím Modifier Control/Cmd)
    static func sendKeyShortcut(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .privateState) else { return }

        let needsControlKey = flags.contains(.maskControl)
        let needsCommandKey = flags.contains(.maskCommand)
        let needsShiftKey = flags.contains(.maskShift)

        if needsControlKey, let ctrlDown = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: true) {
            ctrlDown.type = .flagsChanged
            ctrlDown.flags = .maskControl
            ctrlDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            ctrlDown.post(tap: .cghidEventTap)
        }
        if needsCommandKey, let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: true) {
            cmdDown.type = .flagsChanged
            cmdDown.flags = flags
            cmdDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            cmdDown.post(tap: .cghidEventTap)
        }
        if needsShiftKey, let shiftDown = CGEvent(keyboardEventSource: source, virtualKey: 56, keyDown: true) {
            shiftDown.type = .flagsChanged
            shiftDown.flags = flags
            shiftDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            shiftDown.post(tap: .cghidEventTap)
        }

        if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
           let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            keyDown.flags = flags
            keyUp.flags = flags
            keyDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            keyUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }

        if needsShiftKey, let shiftUp = CGEvent(keyboardEventSource: source, virtualKey: 56, keyDown: false) {
            shiftUp.type = .flagsChanged
            shiftUp.flags = []
            shiftUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            shiftUp.post(tap: .cghidEventTap)
        }
        if needsCommandKey, let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: false) {
            cmdUp.type = .flagsChanged
            cmdUp.flags = []
            cmdUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            cmdUp.post(tap: .cghidEventTap)
        }
        if needsControlKey, let ctrlUp = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: false) {
            ctrlUp.type = .flagsChanged
            ctrlUp.flags = []
            ctrlUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            ctrlUp.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Gửi sự kiện Click chuột gốc (khi người dùng chọn Passthrough & chỉ Click đơn)
    static func postOriginalMouseClick(buttonNumber: Int64, location: CGPoint) {
        guard let source = CGEventSource(stateID: .privateState) else { return }

        let downType: CGEventType
        let upType: CGEventType
        let mouseBtn: CGMouseButton

        if buttonNumber == 1 {
            downType = .rightMouseDown
            upType = .rightMouseUp
            mouseBtn = .right
        } else {
            downType = .otherMouseDown
            upType = .otherMouseUp
            mouseBtn = CGMouseButton(rawValue: UInt32(buttonNumber)) ?? .center
        }

        guard let down = CGEvent(mouseEventSource: source, mouseType: downType, mouseCursorPosition: location, mouseButton: mouseBtn),
              let up = CGEvent(mouseEventSource: source, mouseType: upType, mouseCursorPosition: location, mouseButton: mouseBtn) else {
            return
        }
        down.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        up.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)

        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
