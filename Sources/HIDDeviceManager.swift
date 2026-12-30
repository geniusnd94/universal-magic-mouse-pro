import Foundation
import IOKit
import IOKit.hid
import Combine

// MARK: - Thông tin một thiết bị chuột phần cứng kết nối vào máy Mac
struct ConnectedMouseDevice: Identifiable, Hashable, Codable {
    var id: String                  // Mã định danh duy nhất: "VID:PID:Product"
    var vendorID: Int
    var productID: Int
    var vendorName: String
    var productName: String
    var transport: String           // Bluetooth, USB, Receiver...
    var buttonCount: Int            // Số lượng nút phần cứng phát hiện được

    var displayName: String {
        if productName.lowercased().contains(vendorName.lowercased()) || vendorName.isEmpty {
            return productName
        }
        return "\(vendorName) \(productName)"
    }

    var badgeText: String {
        let trans = transport.isEmpty ? "HID" : transport
        return "\(trans) • \(max(buttonCount, 3)) nút"
    }
}

// MARK: - Bộ quản lý & nhận diện chuột đa hãng thời gian thực qua IOHIDManager
final class HIDDeviceManager: ObservableObject {
    static let shared = HIDDeviceManager()

    @Published var connectedMice: [ConnectedMouseDevice] = []
    @Published var lastActiveMouseID: String? = nil

    private var hidManager: IOHIDManager?
    private var scanTimer: Timer?

    private init() {
        setupHIDManager()
        refreshDevices()
        // Quét định kỳ mỗi 3 giây để phát hiện chuột Bluetooth/USB vừa kết nối hoặc ngắt kết nối
        scanTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshDevices()
        }
    }

    private func setupHIDManager() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matchingDict: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Mouse
        ]
        IOHIDManagerSetDeviceMatching(manager, matchingDict as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.hidManager = manager
    }

    func refreshDevices() {
        guard let manager = hidManager,
              let devSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return
        }

        var found: [String: ConnectedMouseDevice] = [:]

        for dev in devSet {
            let product = (IOHIDDeviceGetProperty(dev, kIOHIDProductKey as CFString) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let manufacturer = (IOHIDDeviceGetProperty(dev, kIOHIDManufacturerKey as CFString) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let transport = (IOHIDDeviceGetProperty(dev, kIOHIDTransportKey as CFString) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let vid = (IOHIDDeviceGetProperty(dev, kIOHIDVendorIDKey as CFString) as? Int) ?? 0
            let pid = (IOHIDDeviceGetProperty(dev, kIOHIDProductIDKey as CFString) as? Int) ?? 0

            // Bỏ qua Trackpad tích hợp của MacBook (Apple Internal Trackpad) để danh sách chỉ hiển thị chuột rời
            let lowerProd = product.lowercased()
            if lowerProd.contains("internal") || lowerProd.contains("trackpad") || product.isEmpty {
                continue
            }

            // Đếm số nút bấm hỗ trợ trên chuột qua IOHIDElement
            var buttonCount = 5
            if let elements = IOHIDDeviceCopyMatchingElements(dev, nil, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] {
                var maxButtonUsage: UInt32 = 0
                for el in elements {
                    let usagePage = IOHIDElementGetUsagePage(el)
                    let usage = IOHIDElementGetUsage(el)
                    if usagePage == kHIDPage_Button && usage <= 16 {
                        if usage > maxButtonUsage {
                            maxButtonUsage = usage
                        }
                    }
                }
                if maxButtonUsage >= 3 {
                    buttonCount = Int(maxButtonUsage)
                }
            }

            let resolvedVendor = Self.resolveVendorName(vendorID: vid, rawManufacturer: manufacturer, productName: product)
            let deviceID = "\(String(format: "%04X", vid)):\(String(format: "%04X", pid)):\(product)"

            let mouse = ConnectedMouseDevice(
                id: deviceID,
                vendorID: vid,
                productID: pid,
                vendorName: resolvedVendor,
                productName: product,
                transport: transport,
                buttonCount: buttonCount
            )
            found[deviceID] = mouse
        }

        let sortedList = found.values.sorted { $0.displayName < $1.displayName }

        DispatchQueue.main.async {
            if self.connectedMice != sortedList {
                self.connectedMice = sortedList
                AppSettings.shared.syncWithConnectedMice(sortedList)
            }
        }
    }

    static func resolveVendorName(vendorID: Int, rawManufacturer: String, productName: String) -> String {
        if !rawManufacturer.isEmpty { return rawManufacturer }
        switch vendorID {
        case 0x046D: return "Logitech"
        case 0x1532: return "Razer"
        case 0x045E: return "Microsoft"
        case 0x05AC: return "Apple"
        case 0x1038: return "SteelSeries"
        case 0x0B05: return "ASUS ROG"
        case 0x1B1C: return "Corsair"
        case 0x248A, 0x3554: return "Pulsar / Keychron"
        default:
            if productName.uppercased().contains("M650") || productName.uppercased().contains("MX") || productName.uppercased().contains("LOGI") {
                return "Logitech"
            }
            return ""
        }
    }
}
