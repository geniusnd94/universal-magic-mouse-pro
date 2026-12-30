import Cocoa
import CoreGraphics
import ApplicationServices
import Combine

final class MouseEventEngine: ObservableObject {
    static let shared = MouseEventEngine()

    @Published var isAccessibilityGranted: Bool = false
    @Published var isEventTapActive: Bool = false
    @Published var isLogiOptionsRunning: Bool = false
    @Published var lastDetectedInput: String = "Chưa có thao tác (Hãy thử giữ hoặc vuốt bất kỳ nút chuột nào)"
    @Published var lastExecutedAction: String = "—"

    fileprivate var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var cursorSampleTimer: Timer?

    // MARK: - Trạng thái Kéo Màn Hình Lơ Lửng Từng Millimet (Interactive Fluid Swipe Session)
    private enum DragAxis {
        case horizontal
        case vertical
    }

    private struct FluidDragSession {
        let buttonNumber: Int64
        let axis: DragAxis
        let action: GestureAction
        let directionSign: Double       // -1.0 (Trái/Lên) hoặc +1.0 (Phải/Xuống)
        let fullTravelPixels: Double    // Quãng đường chuột tương ứng 100% chuyển màn hình (~260px)
        var rawDisplacement: Double     // Độ lệch tích lũy theo trục (pixel)
        var currentProgress: Double     // 0.002 -> 1.0
        var recentVelocity: Double      // Vận tốc tức thời để hoàn tất/hủy mượt khi nhả nút
        var lastUpdateTime: TimeInterval
        var lastUIUpdateTime: TimeInterval
    }

    private var activeFluidSession: FluidDragSession?

    // Trạng thái giữ nút & kéo chuột trực tiếp
    private var activeButton: Int64?
    private var buttonDownTime: TimeInterval = 0
    private var buttonDownLocation: CGPoint = .zero
    private var preDownDelta: (dx: Double, dy: Double) = (0, 0)
    private var lastMoveLocation: CGPoint = .zero
    private var hasLastMoveLocation: Bool = false
    private var accumulatedDeltaX: Double = 0
    private var accumulatedDeltaY: Double = 0
    private var didTriggerDragOrWheelGesture: Bool = false
    private var isZoomingWithWheel: Bool = false
    private var lastSpaceSwitchTime: TimeInterval = 0

    // Bộ đệm lịch sử chuyển động con trỏ (Chỉ lưu khi con trỏ thực sự di chuyển >= 1px)
    private struct CursorSample {
        let timestamp: TimeInterval
        let location: CGPoint
    }
    private var cursorHistory: [CursorSample] = []

    // Trạng thái Cuộn mượt quán tính (Smooth Inertia Scroll)
    private var velocityY: Double = 0
    private var velocityX: Double = 0
    private var smoothScrollTimer: DispatchSourceTimer?
    private let scrollLock = NSLock()


    private init() {
        checkPermissionsAndStart(promptIfNeeded: false)
        startPermissionMonitor()
        startCursorSampler()
    }

    func checkPermissionsAndStart(promptIfNeeded: Bool) {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as NSString: promptIfNeeded]
        let trusted = AXIsProcessTrustedWithOptions(options)
        let logiRunning = NSWorkspace.shared.runningApplications.contains { app in
            let id = (app.bundleIdentifier ?? "").lowercased()
            let name = (app.localizedName ?? "").lowercased()
            return id.contains("com.logi") || id.contains("logitech") || name.contains("logi options") || name.contains("logitech")
        }

        DispatchQueue.main.async {
            self.isAccessibilityGranted = trusted
            self.isLogiOptionsRunning = logiRunning
        }
        if trusted {
            startEventTapIfNeeded()
        } else {
            stopEventTap()
        }
    }

    private func startPermissionMonitor() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let trusted = AXIsProcessTrusted()
            let logiRunning = NSWorkspace.shared.runningApplications.contains { app in
                let id = (app.bundleIdentifier ?? "").lowercased()
                let name = (app.localizedName ?? "").lowercased()
                return id.contains("com.logi") || id.contains("logitech") || name.contains("logi options") || name.contains("logitech")
            }

            if trusted != self.isAccessibilityGranted || logiRunning != self.isLogiOptionsRunning {
                self.isAccessibilityGranted = trusted
                self.isLogiOptionsRunning = logiRunning
            }
            if trusted && !self.isEventTapActive {
                self.startEventTapIfNeeded()
            } else if !trusted && self.isEventTapActive {
                self.stopEventTap()
            }
        }
    }

    func startEventTapIfNeeded() {
        guard eventTap == nil else { return }

        var eventMask: CGEventMask = 0
        eventMask |= (1 << CGEventType.otherMouseDown.rawValue)
        eventMask |= (1 << CGEventType.otherMouseUp.rawValue)
        eventMask |= (1 << CGEventType.otherMouseDragged.rawValue)
        eventMask |= (1 << CGEventType.rightMouseDown.rawValue)
        eventMask |= (1 << CGEventType.rightMouseUp.rawValue)
        eventMask |= (1 << CGEventType.rightMouseDragged.rawValue)
        eventMask |= (1 << CGEventType.mouseMoved.rawValue)
        eventMask |= (1 << CGEventType.scrollWheel.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { proxy, type, event, userInfo in
            guard let userInfo = userInfo else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<MouseEventEngine>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = engine.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            return engine.handleCGEvent(proxy: proxy, type: type, event: event)
        }

        let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        ) ?? CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        )

        guard let createdTap = tap else {
            DispatchQueue.main.async {
                self.isEventTapActive = false
            }
            return
        }

        eventTap = createdTap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
        if let source = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: createdTap, enable: true)

        DispatchQueue.main.async {
            self.isEventTapActive = true
        }
    }

    func stopEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        DispatchQueue.main.async {
            self.isEventTapActive = false
        }
    }

    // MARK: - Xử lý sự kiện Chuột & Con lăn
    private func handleCGEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if event.getIntegerValueField(.eventSourceUserData) == SystemActions.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }

        let settings = AppSettings.shared
        guard settings.masterEnabled else {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .otherMouseDown, .rightMouseDown:
            return handleButtonDown(event: event, type: type, settings: settings)
        case .otherMouseDragged, .rightMouseDragged, .mouseMoved:
            return handleMouseMoveOrDrag(event: event, settings: settings)
        case .otherMouseUp, .rightMouseUp:
            return handleButtonUp(event: event, type: type, settings: settings)
        case .scrollWheel:
            return handleScrollWheel(event: event, settings: settings)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func buttonDisplayName(_ buttonNumber: Int64) -> String {
        switch buttonNumber {
        case 1: return "Chuột Phải (Right Click)"
        case 2: return "Nút Giữa (Con lăn - Button 3)"
        case 3: return "Nút Hông Dưới (Button 4)"
        case 4: return "Nút Hông Trên (Button 5)"
        default: return "Nút Phụ #\(buttonNumber + 1)"
        }
    }

    private func currentTopDownMouseLocation() -> CGPoint {
        let loc = NSEvent.mouseLocation
        let screenHeight = NSScreen.screens.first?.frame.height ?? 1080.0
        return CGPoint(x: loc.x, y: screenHeight - loc.y)
    }

    private func startCursorSampler() {
        let timer = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.recordCursorLocation(self.currentTopDownMouseLocation())
        }
        RunLoop.main.add(timer, forMode: .common)
        cursorSampleTimer = timer
    }

    // CHỈ ghi nhận mẫu tọa độ khi chuột thực sự di chuyển >= 1.0px!
    // Nhờ đó khi chuột dừng lại trước khi bấm, khoảng cách thời gian (now - last.timestamp) phản ánh chính xác thời gian chuột đứng yên!
    private func recordCursorLocation(_ loc: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = cursorHistory.last {
            let dist = hypot(loc.x - last.location.x, loc.y - last.location.y)
            if dist < 1.0 {
                return
            }
        }
        cursorHistory.append(CursorSample(timestamp: now, location: loc))
        if cursorHistory.count > 120 {
            let cutoff = now - 0.8
            cursorHistory.removeAll { $0.timestamp < cutoff }
        }
    }

    // Tính độ dịch chuyển của cú vẩy chuột liên tục ngay sát thời điểm sự kiện DOWN (dành cho Nút Hông gửi sự kiện ở cuối cú kéo)
    private func computePreDownSwipeDelta(currentLocation: CGPoint, maxLookback: TimeInterval = 0.55) -> (dx: Double, dy: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        let cutoff = now - maxLookback
        let samples = cursorHistory.filter { $0.timestamp >= cutoff }
        guard let last = samples.last, let first = samples.first else {
            return (0, 0)
        }

        // Nếu con trỏ chuột đã ĐỨNG YÊN >= 0.14s trước khi bấm nút -> Người dùng đã dừng chuột để Click đơn hoặc chuẩn bị Giữ & Kéo mới!
        if (now - last.timestamp) > 0.14 {
            return (0, 0)
        }

        // Tìm điểm bắt đầu của cú vẩy chuột liên tục gần nhất (nếu trước đó có nhịp dừng > 0.11s thì cắt tại nhịp dừng đó)
        var strokeStart = first.location
        if samples.count >= 2 {
            for i in stride(from: samples.count - 1, through: 1, by: -1) {
                let dt = samples[i].timestamp - samples[i - 1].timestamp
                if dt > 0.11 {
                    strokeStart = samples[i].location
                    break
                }
            }
        }

        let dx = Double(currentLocation.x - strokeStart.x)
        let dy = Double(currentLocation.y - strokeStart.y)
        return (dx, dy)
    }

    // MARK: - Nhấn giữ nút chuột (Button Down)
    private func handleButtonDown(event: CGEvent, type: CGEventType, settings: AppSettings) -> Unmanaged<CGEvent>? {
        let buttonNumber: Int64 = (type == .rightMouseDown) ? 1 : event.getIntegerValueField(.mouseEventButtonNumber)
        let btnName = buttonDisplayName(buttonNumber)

        guard let mapping = settings.mapping(forButtonNumber: buttonNumber), mapping.enabled else {
            DispatchQueue.main.async {
            }
            return Unmanaged.passUnretained(event)
        }

        // Nếu có phiên Fluid Swipe cũ chưa đóng thì kết thúc gọn trước khi mở phiên mới
        if let oldSession = activeFluidSession {
            SystemActions.postDockFluidSwipe(
                action: oldSession.action,
                phase: 4,
                progress: max(oldSession.currentProgress, 0.25),
                velocity: 2.0,
                isCanceled: false
            )
            activeFluidSession = nil
        }

        let now = ProcessInfo.processInfo.systemUptime
        activeButton = buttonNumber
        buttonDownTime = now
        buttonDownLocation = event.location
        lastMoveLocation = event.location
        hasLastMoveLocation = true
        accumulatedDeltaX = 0
        accumulatedDeltaY = 0
        didTriggerDragOrWheelGesture = false
        isZoomingWithWheel = false

        preDownDelta = (buttonNumber >= 3) ? computePreDownSwipeDelta(currentLocation: event.location, maxLookback: 0.55) : (0, 0)

        DispatchQueue.main.async {
            self.lastDetectedInput = "Đang nhấn giữ: \(btnName)"
        }

        return nil
    }

    // MARK: - Kéo chuột trực tiếp theo từng Millimet (Interactive Fluid Drag & Live Drag)
    private func handleMouseMoveOrDrag(event: CGEvent, settings: AppSettings) -> Unmanaged<CGEvent>? {
        recordCursorLocation(event.location)

        var stepDX = event.getDoubleValueField(.mouseEventDeltaX)
        var stepDY = event.getDoubleValueField(.mouseEventDeltaY)
        if hasLastMoveLocation {
            let locDX = Double(event.location.x - lastMoveLocation.x)
            let locDY = Double(event.location.y - lastMoveLocation.y)
            if abs(locDX) > abs(stepDX) { stepDX = locDX }
            if abs(locDY) > abs(stepDY) { stepDY = locDY }
        }
        lastMoveLocation = event.location
        hasLastMoveLocation = true

        guard let currentBtn = activeButton,
              let mapping = settings.mapping(forButtonNumber: currentBtn),
              mapping.enabled else {
            return Unmanaged.passUnretained(event)
        }

        // Chuyển sự kiện Drag thành MouseMoved để ứng dụng bên dưới không hiện khung bôi đen hay menu phụ khi đang kéo
        if event.type == .otherMouseDragged || event.type == .rightMouseDragged {
            event.type = .mouseMoved
        }

        accumulatedDeltaX += stepDX
        accumulatedDeltaY += stepDY

        let directDX = Double(event.location.x - buttonDownLocation.x)
        let directDY = Double(event.location.y - buttonDownLocation.y)
        let effectiveDX = abs(accumulatedDeltaX) >= abs(directDX) ? accumulatedDeltaX : directDX
        let effectiveDY = abs(accumulatedDeltaY) >= abs(directDY) ? accumulatedDeltaY : directDY

        let now = ProcessInfo.processInfo.systemUptime

        // 1. NẾU ĐANG TRONG PHIÊN KÉO LƠ LỬNG TỪNG MILLIMET (Interactive Fluid Swipe Session):
        // Cập nhật vị trí màn hình theo từng pixel/mm của con trỏ chuột ngay lập tức!
        if var session = activeFluidSession {
            let stepAlongAxis = (session.axis == .horizontal) ? stepDX : stepDY
            session.rawDisplacement += (stepAlongAxis * session.directionSign)

            // Cho phép người dùng kéo tiến và kéo lùi lại mượt mà trong khoảng [0.002 .. 1.0]
            let rawFraction = session.rawDisplacement / session.fullTravelPixels
            let newProgress = max(0.002, min(1.0, rawFraction))

            let dt = max(0.002, now - session.lastUpdateTime)
            let instVelocity = ((stepAlongAxis * session.directionSign) / session.fullTravelPixels) / dt
            session.recentVelocity = (session.recentVelocity * 0.55) + (instVelocity * 0.45)
            session.currentProgress = newProgress
            session.lastUpdateTime = now

            SystemActions.postDockFluidSwipe(
                action: session.action,
                phase: 2, // Phase Changed: Giữ màn hình lơ lửng tại đúng vị trí newProgress!
                progress: newProgress,
                velocity: session.recentVelocity,
                isCanceled: false
            )

            if now - session.lastUIUpdateTime > 0.05 {
                session.lastUIUpdateTime = now
                let pct = Int((newProgress * 100.0).rounded())
                let btnName = buttonDisplayName(currentBtn)
                let actName = session.action.displayName
                DispatchQueue.main.async {
                    self.lastDetectedInput = "\(btnName) — Đang giữ màn hình lơ lửng (\(pct)%)"
                    self.lastExecutedAction = actName
                }
            }

            activeFluidSession = session
            return Unmanaged.passUnretained(event)
        }

        // 2. NẾU ĐÃ KÍCH HOẠT CỬ CHỈ PHÍM TẮT (không phải Fluid Gesture) VÀ KHÔNG BẬT CONTINUOUS DRAG:
        if didTriggerDragOrWheelGesture && !settings.allowContinuousDrag {
            return Unmanaged.passUnretained(event)
        }

        // 3. KIỂM TRA BẮT ĐẦU PHIÊN KÉO MỚI:
        let absX = abs(effectiveDX)
        let absY = abs(effectiveDY)

        let axis: DragAxis = (absX >= absY) ? .horizontal : .vertical
        let candidateAction: GestureAction
        let directionSign: Double

        if axis == .horizontal {
            if effectiveDX < 0 {
                candidateAction = mapping.dragLeft
                directionSign = -1.0
            } else {
                candidateAction = mapping.dragRight
                directionSign = 1.0
            }
        } else {
            if effectiveDY < 0 {
                candidateAction = mapping.dragUp
                directionSign = -1.0
            } else {
                candidateAction = mapping.dragDown
                directionSign = 1.0
            }
        }

        // Nếu hành động được gán là Cử chỉ Không gian / Mission Control / App Exposé (Fluid Gesture):
        // Bắt đầu khi nhích chuột >= 10px để màn hình bám dính theo tay ngay lập tức!
        if SystemActions.isFluidGesture(candidateAction) {
            let fluidStartDeadzone = 10.0
            guard max(absX, absY) >= fluidStartDeadzone else {
                return Unmanaged.passUnretained(event)
            }

            let fullTravel: Double = (axis == .horizontal) ? 260.0 : 200.0
            let initialDisp = (axis == .horizontal) ? absX : absY
            let initialProgress = max(0.015, min(1.0, initialDisp / fullTravel))

            let newSession = FluidDragSession(
                buttonNumber: currentBtn,
                axis: axis,
                action: candidateAction,
                directionSign: directionSign,
                fullTravelPixels: fullTravel,
                rawDisplacement: initialDisp,
                currentProgress: initialProgress,
                recentVelocity: 0.4,
                lastUpdateTime: now,
                lastUIUpdateTime: now
            )
            activeFluidSession = newSession
            didTriggerDragOrWheelGesture = true
            cursorHistory.removeAll()

            // Bắn Phase 1 (Began) + Phase 2 (Changed) tới Dock.app để bắt đầu kéo màn hình lơ lửng!
            SystemActions.postDockFluidSwipe(
                action: candidateAction,
                phase: 1,
                progress: 0.006,
                velocity: 0.3,
                isCanceled: false
            )
            SystemActions.postDockFluidSwipe(
                action: candidateAction,
                phase: 2,
                progress: initialProgress,
                velocity: 0.4,
                isCanceled: false
            )

            let pct = Int((initialProgress * 100.0).rounded())
            let btnName = buttonDisplayName(currentBtn)
            DispatchQueue.main.async {
                self.lastDetectedInput = "\(btnName) — Đang giữ màn hình lơ lửng (\(pct)%)"
                self.lastExecutedAction = candidateAction.displayName
            }

            return Unmanaged.passUnretained(event)
        }

        // 4. NẾU LÀ HÀNH ĐỘNG PHÍM TẮT THÔNG THƯỜNG (Chuyển Tab, Đóng/Mở Tab, Back/Forward, Chụp màn hình...):
        let threshold = max(12.0, settings.dragThreshold)
        guard max(absX, absY) >= threshold else {
            return Unmanaged.passUnretained(event)
        }

        triggerDirectionalGesture(
            dx: effectiveDX,
            dy: effectiveDY,
            buttonNumber: currentBtn,
            mapping: mapping,
            sourceNote: "liveDrag"
        )

        didTriggerDragOrWheelGesture = true
        accumulatedDeltaX = 0
        accumulatedDeltaY = 0
        buttonDownLocation = event.location
        cursorHistory.removeAll()

        return Unmanaged.passUnretained(event)
    }

    private func triggerDirectionalGesture(
        dx: Double,
        dy: Double,
        buttonNumber: Int64,
        mapping: ButtonGestureMapping,
        sourceNote: String
    ) {
        let absX = abs(dx)
        let absY = abs(dy)
        let chosenAction: GestureAction
        let directionLabel: String

        if absX > absY {
            if dx < 0 {
                chosenAction = mapping.dragLeft
                directionLabel = "Kéo sang Trái"
            } else {
                chosenAction = mapping.dragRight
                directionLabel = "Kéo sang Phải"
            }
        } else {
            if dy < 0 {
                chosenAction = mapping.dragUp
                directionLabel = "Kéo Lên"
            } else {
                chosenAction = mapping.dragDown
                directionLabel = "Kéo Xuống"
            }
        }

        let btnName = buttonDisplayName(buttonNumber)
        DispatchQueue.main.async {
            self.lastDetectedInput = "\(btnName) + \(directionLabel)"
            self.lastExecutedAction = chosenAction.displayName
        }

        SystemActions.perform(chosenAction)
    }

    // MARK: - Nhả nút chuột (Button Up)
    private func handleButtonUp(event: CGEvent, type: CGEventType, settings: AppSettings) -> Unmanaged<CGEvent>? {
        let buttonNumber: Int64 = (type == .rightMouseUp) ? 1 : event.getIntegerValueField(.mouseEventButtonNumber)

        guard let currentBtn = activeButton, currentBtn == buttonNumber else {
            return Unmanaged.passUnretained(event)
        }

        let heldDuration = ProcessInfo.processInfo.systemUptime - buttonDownTime
        let threshold = max(12.0, settings.dragThreshold)

        defer {
            if isZoomingWithWheel {
                SystemActions.performPinchZoom(deltaY: 0, phase: 4)
                isZoomingWithWheel = false
            }
            activeFluidSession = nil
            activeButton = nil
            accumulatedDeltaX = 0
            accumulatedDeltaY = 0
            didTriggerDragOrWheelGesture = false
        }

        guard let mapping = settings.mapping(forButtonNumber: buttonNumber), mapping.enabled else {
            return Unmanaged.passUnretained(event)
        }

        // 1. NẾU ĐANG TRONG PHIÊN KÉO MÀN HÌNH LƠ LỬNG (Interactive Fluid Swipe):
        if let session = activeFluidSession {
            // Đặc biệt: Nếu là Nút Hông (btn >= 3) mà phần cứng bắn DOWN+UP ở cuối cú vẩy (heldDuration < 0.25s, prog < 0.08)
            // nhưng có preDownDelta lớn trước DOWN -> Hủy preview nhỏ và thực thi ngay cử chỉ của cú vẩy preDownDelta!
            if buttonNumber >= 3 && heldDuration < 0.25 && session.currentProgress < 0.08 && max(abs(preDownDelta.dx), abs(preDownDelta.dy)) >= threshold {
                SystemActions.postDockFluidSwipe(
                    action: session.action,
                    phase: 8,
                    progress: 0.002,
                    velocity: 0,
                    isCanceled: true
                )
                triggerDirectionalGesture(
                    dx: preDownDelta.dx,
                    dy: preDownDelta.dy,
                    buttonNumber: buttonNumber,
                    mapping: mapping,
                    sourceNote: "sidePreSwipeOverride"
                )
                cursorHistory.removeAll()
                return nil
            }

            let shouldCancel = (session.currentProgress < 0.07) || (session.currentProgress < 0.35 && session.recentVelocity < -0.5)
            let btnName = buttonDisplayName(buttonNumber)

            if shouldCancel {
                SystemActions.postDockFluidSwipe(
                    action: session.action,
                    phase: 8, // Phase Canceled: Trả màn hình về vị trí ban đầu
                    progress: 0.002,
                    velocity: -1.8,
                    isCanceled: true
                )
                DispatchQueue.main.async {
                    self.lastDetectedInput = "\(btnName) — Đã thả chuột (Trả về màn hình cũ)"
                }
            } else {
                let finishVelocity = max(2.2, min(4.8, abs(session.recentVelocity) + 2.0))
                let finishProgress = max(session.currentProgress, 0.35)
                SystemActions.postDockFluidSwipe(
                    action: session.action,
                    phase: 4, // Phase Ended: Hoàn tất chuyển sang màn hình mới mượt mà
                    progress: finishProgress,
                    velocity: finishVelocity,
                    isCanceled: false
                )
                DispatchQueue.main.async {
                    self.lastDetectedInput = "\(btnName) — Đã thả chuột (Hoàn tất \(Int((session.currentProgress * 100).rounded()))%)"
                    self.lastExecutedAction = session.action.displayName
                }
            }
            return nil
        }

        if !didTriggerDragOrWheelGesture {
            // 2. Kiểm tra độ lệch giữa vị trí nhấn (DOWN) và vị trí nhả (UP)
            let postDownDX = Double(event.location.x - buttonDownLocation.x)
            let postDownDY = Double(event.location.y - buttonDownLocation.y)
            if max(abs(postDownDX), abs(postDownDY)) >= threshold {
                triggerDirectionalGesture(
                    dx: postDownDX,
                    dy: postDownDY,
                    buttonNumber: buttonNumber,
                    mapping: mapping,
                    sourceNote: "upDeltaDrag"
                )
                cursorHistory.removeAll()
                return nil
            }

            // 3. Đối với Nút Hông (btn >= 3):
            // Luôn kiểm tra preDownDelta (KHÔNG phụ thuộc isLogiOptionsRunning!) vì phần cứng M650 L hoặc thao tác vẩy nút hông
            // thường phát xung DOWN + UP ngay khi kết thúc cú kéo chuột!
            let preSwipeThreshold = max(24.0, threshold)
            if buttonNumber >= 3 && heldDuration < 1.50 && max(abs(preDownDelta.dx), abs(preDownDelta.dy)) >= preSwipeThreshold {
                triggerDirectionalGesture(
                    dx: preDownDelta.dx,
                    dy: preDownDelta.dy,
                    buttonNumber: buttonNumber,
                    mapping: mapping,
                    sourceNote: "sideSwipeDrag"
                )
                cursorHistory.removeAll()
                return nil
            }

            // 4. Nếu chuột thực sự đứng yên -> Thực thi Click đơn (Single Click)
            let clickAction = mapping.singleClick
            let btnName = buttonDisplayName(buttonNumber)

            DispatchQueue.main.async {
                self.lastDetectedInput = "Click đơn: \(btnName)"
                self.lastExecutedAction = clickAction.displayName
            }

            if clickAction == .passthrough {
                SystemActions.postOriginalMouseClick(buttonNumber: buttonNumber, location: event.location)
            } else {
                SystemActions.perform(clickAction)
            }
        }

        return nil
    }

    // MARK: - Xử lý Con Lăn (Hold + Scroll & Smooth Scroll Quán Tính)
    private func handleScrollWheel(event: CGEvent, settings: AppSettings) -> Unmanaged<CGEvent>? {
        let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        // Trackpad thật của MacBook luôn có scrollPhase != 0 hoặc momentumPhase != 0
        let isRealTrackpad = (scrollPhase != 0 || momentumPhase != 0)

        // 1. Nếu đang nhấn giữ nút phụ + lăn con lăn
        if let currentBtn = activeButton,
           let mapping = settings.mapping(forButtonNumber: currentBtn),
           mapping.enabled,
           mapping.holdAndScroll != .none {

            var rawDeltaY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            if rawDeltaY == 0 {
                rawDeltaY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1)) * 10.0
            }

            guard rawDeltaY != 0 else { return nil }
            didTriggerDragOrWheelGesture = true
            let btnName = buttonDisplayName(currentBtn)

            switch mapping.holdAndScroll {
            case .horizontalScroll:
                DispatchQueue.main.async {
                    self.lastDetectedInput = "\(btnName) + Lăn chuột"
                    self.lastExecutedAction = "Cuộn ngang (Horizontal Scroll)"
                }
                postSyntheticScroll(deltaX: rawDeltaY * 2.2, deltaY: 0)
                return nil

            case .pinchZoom:
                DispatchQueue.main.async {
                    self.lastDetectedInput = "\(btnName) + Lăn chuột"
                    self.lastExecutedAction = "Pinch to Zoom (Phóng to/Thu nhỏ)"
                }
                let phase: Int64 = isZoomingWithWheel ? 2 : 1
                isZoomingWithWheel = true
                SystemActions.performPinchZoom(deltaY: rawDeltaY, phase: phase)
                return nil

            case .switchSpaces:
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastSpaceSwitchTime > 0.35 {
                    lastSpaceSwitchTime = now
                    let action: GestureAction = rawDeltaY > 0 ? .spaceLeft : .spaceRight
                    DispatchQueue.main.async {
                        self.lastDetectedInput = "\(btnName) + Lăn chuột"
                        self.lastExecutedAction = action.displayName
                    }
                    SystemActions.perform(action)
                }
                return nil

            case .none:
                break
            }
        }

        // 2. Nếu sự kiện từ Trackpad MacBook: Giữ nguyên 100% không can thiệp!
        if isRealTrackpad {
            return Unmanaged.passUnretained(event)
        }

        // 3. Sự kiện từ con lăn chuột ngoài
        let lineDeltaY = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let lineDeltaX = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        var pointDeltaY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        var pointDeltaX = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)

        if pointDeltaY == 0 && lineDeltaY != 0 {
            pointDeltaY = Double(lineDeltaY) * 14.0
        }
        if pointDeltaX == 0 && lineDeltaX != 0 {
            pointDeltaX = Double(lineDeltaX) * 14.0
        }

        let invertSign: Double = settings.invertMouseScroll ? -1.0 : 1.0
        let speed = settings.scrollSpeedMultiplier

        if !settings.smoothScrollEnabled {
            if settings.invertMouseScroll {
                event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -lineDeltaY)
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -lineDeltaX)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -pointDeltaY)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: -pointDeltaX)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -pointDeltaY)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -pointDeltaX)
            }
            return Unmanaged.passUnretained(event)
        }

        // 4. Bộ máy Cuộn mượt quán tính (Smooth Inertia Scroll như Magic Mouse)
        let impulseY = pointDeltaY * invertSign * speed * 0.42
        let impulseX = pointDeltaX * invertSign * speed * 0.42

        enqueueSmoothScrollImpulse(dy: impulseY, dx: impulseX)
        return nil
    }

    // MARK: - Bộ tạo dao động Cuộn mượt 120Hz có quán tính (Inertia)
    private func enqueueSmoothScrollImpulse(dy: Double, dx: Double) {
        scrollLock.lock()
        if (dy > 0 && velocityY < 0) || (dy < 0 && velocityY > 0) {
            velocityY = dy
        } else {
            velocityY = min(max(velocityY + dy, -95.0), 95.0)
        }

        if (dx > 0 && velocityX < 0) || (dx < 0 && velocityX > 0) {
            velocityX = dx
        } else {
            velocityX = min(max(velocityX + dx, -95.0), 95.0)
        }

        let needsTimerStart = (smoothScrollTimer == nil)
        scrollLock.unlock()

        if needsTimerStart {
            startSmoothScrollLoop()
        }
    }

    private func startSmoothScrollLoop() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(8))

        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.scrollLock.lock()
            let friction = min(max(AppSettings.shared.scrollSmoothness, 0.70), 0.93)
            let stepY = self.velocityY * (1.0 - friction) * 2.3
            let stepX = self.velocityX * (1.0 - friction) * 2.3

            self.velocityY *= friction
            self.velocityX *= friction

            if abs(self.velocityY) < 0.18 && abs(self.velocityX) < 0.18 {
                self.velocityY = 0
                self.velocityX = 0
                self.smoothScrollTimer?.cancel()
                self.smoothScrollTimer = nil
                self.scrollLock.unlock()
                return
            }
            self.scrollLock.unlock()

            self.postSyntheticScroll(deltaX: stepX, deltaY: stepY)
        }

        scrollLock.lock()
        smoothScrollTimer = timer
        scrollLock.unlock()
        timer.resume()
    }

    private func postSyntheticScroll(deltaX: Double, deltaY: Double) {
        guard let scrollEvent = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(deltaY.rounded()),
            wheel2: Int32(deltaX.rounded()),
            wheel3: 0
        ) else { return }

        scrollEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        scrollEvent.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: deltaY)
        scrollEvent.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: deltaX)
        scrollEvent.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: deltaY)
        scrollEvent.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: deltaX)
        scrollEvent.setIntegerValueField(.eventSourceUserData, value: SystemActions.syntheticEventMarker)

        scrollEvent.post(tap: .cghidEventTap)
    }
}
