import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var engine = MouseEventEngine.shared
    @ObservedObject var hidManager = HIDDeviceManager.shared
    @State private var selectedTab: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            headerBanner
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 10)

            Divider()

            deviceSelectorBar
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Color.accentColor.opacity(0.05))

            Divider()

            Picker("", selection: $selectedTab) {
                Text("🖱️ Gán Cử Chỉ Theo Chuột").tag(0)
                Text("🌊 Cuộn Mượt & Con Lăn").tag(1)
                Text("⚙️ Chạy Ngầm & Thiết Bị").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if selectedTab == 0 {
                        gesturesTab
                    } else if selectedTab == 1 {
                        smoothScrollTab
                    } else {
                        systemAndDevicesTab
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }

            Divider()

            footerBar
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
        }
        .frame(minWidth: 720, idealWidth: 760, minHeight: 680, idealHeight: 720)
    }

    // MARK: - Header Banner
    private var headerBanner: some View {
        HStack(spacing: 14) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
            } else {
                Image(systemName: "magicmouse.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.accentColor)
                    .frame(width: 48, height: 48)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Universal Magic Mouse Pro")
                        .font(.title3.bold())

                    statusBadge
                }

                Text("Trang bị cử chỉ Magic Mouse chuyên nghiệp & Cuộn mượt 120Hz cho mọi dòng chuột rời trên macOS.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Toggle("Kích hoạt", isOn: $settings.masterEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }

    // MARK: - Thanh Nhận diện & Chọn Hồ sơ Chuột Đa Hãng (Per-Device Profile Bar)
    private var deviceSelectorBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "computermouse.fill")
                .foregroundColor(.accentColor)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                Text("Chuột đang cấu hình:")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                Picker("", selection: $settings.selectedProfileID) {
                    ForEach(hidManager.connectedMice) { mouse in
                        Text("🟢 \(mouse.displayName) (\(mouse.badgeText)) — Đang kết nối")
                            .tag(mouse.id)
                    }

                    // Hiển thị các hồ sơ đã lưu của chuột từng cắm trước đây nhưng hiện đang ngắt kết nối
                    ForEach(savedDisconnectedProfiles) { prof in
                        Text("⚪ \(prof.deviceName) (Đã lưu hồ sơ)")
                            .tag(prof.id)
                    }

                    Text("🌐 Cấu hình Chuột Chung (Mọi loại chuột khác)")
                        .tag("default")
                }
                .labelsHidden()
                .frame(maxWidth: 420)
            }

            Spacer()

            Button {
                hidManager.refreshDevices()
            } label: {
                Label("Quét lại chuột", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var savedDisconnectedProfiles: [MouseDeviceProfile] {
        let connectedIDs = Set(hidManager.connectedMice.map { $0.id })
        return settings.profiles.values
            .filter { $0.id != "default" && !connectedIDs.contains($0.id) }
            .sorted { $0.deviceName < $1.deviceName }
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(engine.isAccessibilityGranted && engine.isEventTapActive && settings.masterEnabled ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill((engine.isAccessibilityGranted && engine.isEventTapActive && settings.masterEnabled ? Color.green : Color.orange).opacity(0.15))
        )
    }

    private var statusText: String {
        if !settings.masterEnabled { return "Đang tạm dừng" }
        if !engine.isAccessibilityGranted { return "Chưa cấp quyền Trợ năng (Accessibility)" }
        if engine.isEventTapActive { return "Đang hoạt động ngầm" }
        return "Đang chờ kết nối"
    }

    // MARK: - Tab 1: Gán cử chỉ riêng biệt cho từng nút trên chuột đang chọn
    private var gesturesTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !engine.isAccessibilityGranted {
                permissionWarningCard
            }

            liveFeedbackStrip

            // 1. Nút Hông Dưới (Button 4)
            buttonConfigCard(
                title: "1. Nút Hông Dưới (Button 4 – Chuyên trị Đa nhiệm Magic Mouse)",
                subtitle: "Click đơn: Quay lại (Back) • Giữ + Kéo 4 hướng: Chuyển Desktop Trái/Phải, Mission Control, App Exposé • Giữ + Lăn: Cuộn ngang.",
                icon: "hand.point.up.left.fill",
                mapping: $settings.sideBottomButton
            )

            // 2. Nút Hông Trên (Button 5)
            buttonConfigCard(
                title: "2. Nút Hông Trên (Button 5 – Chuyên trị Zoom & Quản lý Tab)",
                subtitle: "Click đơn: Smart Zoom (như gõ đúp Magic Mouse) • Giữ + Kéo: Chuyển Tab Trái/Phải, Mở Tab mới (Lên), Đóng Tab (Xuống) • Giữ + Lăn: Pinch Zoom.",
                icon: "plus.magnifyingglass",
                mapping: $settings.sideTopButton
            )

            // 3. Nút Giữa (Con lăn)
            buttonConfigCard(
                title: "3. Nút Giữa (Button 3 – Nhấn con lăn SmartWheel)",
                subtitle: "Click đơn: Giữ nguyên Middle Click gốc • Giữ + Kéo: Mở Spotlight, Launchpad, Chụp màn hình (⇧⌘4), Hiện Desktop.",
                icon: "computermouse.fill",
                mapping: $settings.middleButton
            )

            // 4. Nút Chuột Phải (Dành cho chuột văn phòng 3 nút không có nút hông)
            buttonConfigCard(
                title: "4. Nút Chuột Phải (Right Click – Tuỳ chọn cho chuột không có nút hông)",
                subtitle: "Mặc định TẮT trên chuột 5 nút để tránh vướng. Bật lên nếu bạn dùng chuột 3 nút (Click phải đơn vẫn mở menu bình thường, Giữ + Kéo sẽ làm cử chỉ).",
                icon: "cursorarrow.click.2",
                mapping: $settings.rightClickButton
            )

            // 5. Nút Phụ #6 trở lên (Dành cho chuột nhiều nút như MX Master, Razer, G502...)
            buttonConfigCard(
                title: "5. Nút Phụ Mở Rộng (Button 6+ – Cho chuột đa năng / Gaming)",
                subtitle: "Tự động kích hoạt khi bạn dùng chuột có thêm nút phụ thứ 6 trở lên (Nút cái phụ, nút DPI Shift...).",
                icon: "sparkles.rectangle.stack.fill",
                mapping: $settings.extraButton6
            )

            // Độ nhạy kéo chuột
            GroupBox(label: Label("Độ nhạy & Chiều kéo cử chỉ", systemImage: "slider.horizontal.3").font(.headline)) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Khoảng cách kéo chuột để kích hoạt:")
                        Spacer()
                        Text("\(Int(settings.dragThreshold)) px")
                            .font(.system(.body, design: .monospaced).bold())
                            .foregroundColor(.accentColor)
                    }
                    Slider(value: $settings.dragThreshold, in: 15...85, step: 1)

                    HStack {
                        Toggle("Cho phép giữ nút và kéo tiếp để chuyển liên tục nhiều Desktop", isOn: $settings.allowContinuousDrag)
                        Spacer()
                        Button("⇄ Đảo chiều Kéo Trái / Phải") {
                            settings.swapNaturalDragDirection()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(8)
            }
        }
    }

    private var liveFeedbackStrip: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.path.ecg")
                .foregroundColor(.accentColor)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Thao tác vừa nhận diện: \(engine.lastDetectedInput)")
                    .font(.caption.weight(.semibold))
                Text("Hành động thực thi: \(engine.lastExecutedAction)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Thử Chuyển Space →") {
                SystemActions.perform(.spaceRight)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Thử Mission Control") {
                SystemActions.perform(.missionControl)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    private func buttonConfigCard(
        title: String,
        subtitle: String,
        icon: String,
        mapping: Binding<ButtonGestureMapping>
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(title, systemImage: icon)
                        .font(.headline)
                    Spacer()
                    Toggle("Bật nút này", isOn: mapping.enabled)
                        .toggleStyle(.switch)
                }

                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if mapping.wrappedValue.enabled {
                    Divider()

                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                        actionRow(label: "👆 Nhấn thả đơn (Click):", selection: mapping.singleClick)
                        actionRow(label: "⬅️ Giữ + Kéo sang Trái:", selection: mapping.dragLeft)
                        actionRow(label: "➡️ Giữ + Kéo sang Phải:", selection: mapping.dragRight)
                        actionRow(label: "⬆️ Giữ + Kéo Lên:", selection: mapping.dragUp)
                        actionRow(label: "⬇️ Giữ + Kéo Xuống:", selection: mapping.dragDown)

                        GridRow {
                            Text("🔄 Giữ + Lăn con lăn:")
                                .font(.subheadline.weight(.medium))
                                .frame(width: 175, alignment: .leading)

                            Picker("", selection: mapping.holdAndScroll) {
                                ForEach(WheelModifierAction.allCases) { item in
                                    Text(item.displayName).tag(item)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private func actionRow(label: String, selection: Binding<GestureAction>) -> some View {
        GridRow {
            Text(label)
                .font(.subheadline.weight(.medium))
                .frame(width: 175, alignment: .leading)

            Picker("", selection: selection) {
                ForEach(GestureAction.allCases) { action in
                    Text(action.displayName).tag(action)
                }
            }
            .labelsHidden()
        }
    }

    // MARK: - Tab 2: Cuộn Mượt & Con Lăn (Lưu riêng theo từng chuột)
    private var smoothScrollTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox(label: Label("Cuộn Mượt Quán Tính 120Hz (Magic Mouse Smooth Scroll)", systemImage: "scroll.fill").font(.headline)) {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Bật cuộn mượt quán tính 120Hz cho chuột đang chọn", isOn: $settings.smoothScrollEnabled)
                        .font(.subheadline.weight(.semibold))

                    Text("Biến từng nấc lăn cơ học của bánh xe chuột thành chuyển động lướt mượt có đà quán tính giống hệt bề mặt cảm ứng của Apple Magic Mouse.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Divider()

                    HStack {
                        Text("Tốc độ cuộn chuột:")
                        Spacer()
                        Text(String(format: "%.2fx", settings.scrollSpeedMultiplier))
                            .font(.system(.body, design: .monospaced).bold())
                            .foregroundColor(.accentColor)
                    }
                    Slider(value: $settings.scrollSpeedMultiplier, in: 0.5...3.0, step: 0.05)
                        .disabled(!settings.smoothScrollEnabled)

                    HStack {
                        Text("Độ mượt & Đà quán tính (Inertia):")
                        Spacer()
                        Text("\(Int((settings.scrollSmoothness - 0.70) / 0.22 * 100))%")
                            .font(.system(.body, design: .monospaced).bold())
                            .foregroundColor(.accentColor)
                    }
                    Slider(value: $settings.scrollSmoothness, in: 0.70...0.92, step: 0.01)
                        .disabled(!settings.smoothScrollEnabled)
                }
                .padding(10)
            }

            GroupBox(label: Label("Đảo Chiều Cuộn Độc Lập Với Trackpad", systemImage: "arrow.up.arrow.down.circle.fill").font(.headline)) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Đảo chiều cuộn riêng cho chuột rời (Không ảnh hưởng Trackpad MacBook)", isOn: $settings.invertMouseScroll)
                        .font(.subheadline.weight(.semibold))

                    Text("Giữ nguyên chiều vuốt tự nhiên (Natural Scrolling) trên Trackpad MacBook nhưng tự động đảo lại đúng chiều con lăn của chuột rời.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(10)
            }
        }
    }

    // MARK: - Tab 3: Chạy Ngầm, Danh sách Chuột Đa Hãng & Quyền Hệ Thống
    private var systemAndDevicesTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Chế độ chạy ngầm & tự khởi động
            GroupBox(label: Label("Chế Độ Chạy Ẩn & Thanh Menu / Thanh Dock", systemImage: "menubar.dock.rectangle").font(.headline)) {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Tự động chạy ngầm ngay khi bật máy Mac (Launch at Login)", isOn: $settings.launchAtLogin)
                        .font(.subheadline.weight(.semibold))

                    Toggle("Ẩn icon trên thanh Dock khi đóng cửa sổ (chỉ giữ lại biểu tượng 🖱️ trên thanh Menu)", isOn: $settings.hideDockIconWhenClosed)
                        .font(.subheadline)

                    Toggle("Mở máy là ẩn ngay vào Menu Bar (không hiện cửa sổ Cài đặt)", isOn: $settings.startHiddenInMenuBar)
                        .font(.subheadline)

                    Divider()

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.accentColor)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Cách gọi lại giao diện Cài đặt:")
                                .font(.subheadline.bold())
                            Text("• Bấm vào biểu tượng '🖱️ Mouse Pro' ở góc trên bên phải thanh Menu trên cùng màn hình.")
                                .font(.caption)
                            Text("• Hoặc bấm vào biểu tượng ứng dụng trên thanh Dock dưới đáy màn hình.")
                                .font(.caption)
                            Text("• Bấm nút Đỏ (X) để thu gọn cửa sổ — mọi cử chỉ chuột và cuộn mượt vẫn chạy ngầm 100%.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(10)
            }

            // 2. Danh sách các chuột phần cứng phát hiện được (IOHIDManager)
            GroupBox(label: Label("Các Thiết Bị Chuột Đang Kết Nối Vào Máy Mac", systemImage: "computermouse").font(.headline)) {
                VStack(alignment: .leading, spacing: 10) {
                    if hidManager.connectedMice.isEmpty {
                        Text("Hiện chưa phát hiện chuột rời nào (Hoặc chuột Bluetooth đang ở chế độ nghỉ tiết kiệm pin — hãy di chuyển chuột rồi bấm 'Quét lại chuột').")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(hidManager.connectedMice) { mouse in
                            HStack(spacing: 12) {
                                Image(systemName: "computermouse.fill")
                                    .font(.title2)
                                    .foregroundColor(.accentColor)
                                    .frame(width: 36, height: 36)
                                    .background(Color.accentColor.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mouse.displayName)
                                        .font(.subheadline.bold())
                                    Text("Kết nối: \(mouse.badgeText) • Mã phần cứng: \(String(format: "0x%04X:0x%04X", mouse.vendorID, mouse.productID))")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }

                                Spacer()

                                if settings.selectedProfileID == mouse.id {
                                    Text("Đang dùng hồ sơ này")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.green)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(Color.green.opacity(0.15)))
                                } else {
                                    Button("Chọn cấu hình riêng") {
                                        settings.selectedProfileID = mouse.id
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.06)))
                        }
                    }
                }
                .padding(10)
            }

            // 3. Quyền hệ thống & Bộ kiểm tra nút bấm
            permissionWarningCard
        }
    }

    private var permissionWarningCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Image(systemName: engine.isAccessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(engine.isAccessibilityGranted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(engine.isAccessibilityGranted
                             ? "Đã cấp quyền Trợ năng (Accessibility) – Mọi cử chỉ đã sẵn sàng!"
                             : "Bước bắt buộc: Cấp quyền Trợ năng (Accessibility) cho ứng dụng")
                            .font(.subheadline.bold())

                        Text(engine.isAccessibilityGranted
                             ? "Hệ thống đang lắng nghe sự kiện chuột ở chế độ thời gian thực với 0% độ trễ."
                             : "Trong cửa sổ Cài đặt Trợ năng (Accessibility), hãy gạt Bật công tắc của 'Universal Magic Mouse Pro'.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()
                }

                HStack(spacing: 12) {
                    Button("1. Hiện App trong Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                    .buttonStyle(.bordered)

                    Button("2. Mở Cài đặt Trợ năng (Accessibility)") {
                        engine.checkPermissionsAndStart(promptIfNeeded: true)
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("3. Kiểm tra lại trạng thái") {
                        engine.stopEventTap()
                        engine.checkPermissionsAndStart(promptIfNeeded: false)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(8)
        }
    }

    // MARK: - Footer Bar
    private var footerBar: some View {
        HStack {
            Button(role: .destructive) {
                settings.resetToMagicMouseDefaults()
            } label: {
                Label("Khôi phục mặc định tối ưu cho chuột này", systemImage: "arrow.counterclockwise")
            }

            Spacer()

            Button("Ẩn cửa sổ (Tiếp tục chạy ngầm)") {
                NSApp.keyWindow?.performClose(nil)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
