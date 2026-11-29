import SwiftUI

// MARK: - Monitor Settings Sheet

struct MonitorSettingsSheet: View {
    @ObservedObject var viewModel: MonitorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                // Source Selection
                Section("แหล่งสัญญาณภาพ (Input Source)") {
                    ForEach(VideoSourceMode.allCases) { mode in
                        Button {
                            viewModel.switchSource(to: mode)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: mode.iconName)
                                    .foregroundStyle(.orange)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode.rawValue)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(mode.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if viewModel.sourceMode == mode {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                }

                // Focus Peaking
                Section("Focus Peaking (ช่วยเช็กโฟกัส)") {
                    Toggle("เปิด Focus Peaking", isOn: $viewModel.settings.focusPeakingEnabled)
                        .tint(.orange)

                    if viewModel.settings.focusPeakingEnabled {
                        Picker("สีเส้นโฟกัส", selection: $viewModel.settings.focusPeakingColor) {
                            ForEach(FocusPeakingColor.allCases) { color in
                                HStack {
                                    Circle()
                                        .fill(color.swiftUIColor)
                                        .frame(width: 10, height: 10)
                                    Text(color.rawValue)
                                }
                                .tag(color)
                            }
                        }
                        .pickerStyle(.segmented)

                        VStack(alignment: .leading) {
                            HStack {
                                Text("ความไวเส้นโฟกัส")
                                Spacer()
                                Text("\(Int(viewModel.settings.focusPeakingSensitivity * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $viewModel.settings.focusPeakingSensitivity, in: 0.15...1.0)
                                .tint(.orange)
                        }
                    }
                }

                // Exposure Tools
                Section("เครื่องมือวัดแสง (Exposure)") {
                    Toggle("Zebra Stripes (เตือนแสงโอเวอร์)", isOn: $viewModel.settings.zebraEnabled)
                        .tint(.orange)

                    if viewModel.settings.zebraEnabled {
                        Picker("ระดับ IRE", selection: $viewModel.settings.zebraThreshold) {
                            ForEach(ZebraThreshold.allCases) { level in
                                Text(level.label).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    Toggle("False Color (แผนที่สีวัดแสง IRE)", isOn: $viewModel.settings.falseColorEnabled)
                        .tint(.orange)

                    Toggle("Live Histogram (RGB / Luma)", isOn: $viewModel.settings.histogramEnabled)
                        .tint(.orange)
                }

                // Framing & Guides
                Section("เส้นไกด์และสัดส่วนภาพ (Framing)") {
                    Picker("เส้นตาราง (Grid)", selection: $viewModel.settings.gridMode) {
                        ForEach(GridOverlayMode.allCases) { grid in
                            Text(grid.rawValue).tag(grid)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("กรอบสัดส่วนภาพ (Aspect Mask)", selection: $viewModel.settings.aspectGuide) {
                        ForEach(AspectRatioGuide.allCases) { ratio in
                            Text(ratio.rawValue).tag(ratio)
                        }
                    }

                    if viewModel.settings.aspectGuide != .none {
                        VStack(alignment: .leading) {
                            HStack {
                                Text("ความเข้มขอบดำ")
                                Spacer()
                                Text("\(Int(viewModel.settings.aspectMaskOpacity * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $viewModel.settings.aspectMaskOpacity, in: 0.25...1.0)
                                .tint(.orange)
                        }
                    }

                    Toggle("Safe Area (90% / 80%)", isOn: $viewModel.settings.showSafeArea)
                        .tint(.orange)
                }

                // Display & Transform
                Section("การแสดงผลหน้าจอ (Display)") {
                    Toggle("กลับภาพซ้าย-ขวา (Mirror / Vlog)", isOn: $viewModel.settings.flipHorizontal)
                        .tint(.orange)
                    Toggle("กลับภาพบน-ล่าง (ติด Rig กลับหัว)", isOn: $viewModel.settings.flipVertical)
                        .tint(.orange)
                    Toggle("ภาพขาว-ดำ (Monochrome Focus)", isOn: $viewModel.settings.monochrome)
                        .tint(.orange)
                    Toggle("เร่งความสว่างหน้าจอสุด (Outdoor)", isOn: $viewModel.settings.brightnessBoost)
                        .tint(.orange)
                    Toggle("เปิดหน้าจอค้างไว้ตลอด (Keep Awake)", isOn: $viewModel.settings.keepScreenAwake)
                        .tint(.orange)
                }
            }
            .navigationTitle("ตั้งค่า Field Monitor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("เสร็จสิ้น") { dismiss() }
                        .bold()
                }
            }
        }
    }
}

// MARK: - Sony A7R III Setup Guide & PTP Diagnostics Sheet

struct SetupGuideAndLogSheet: View {
    @ObservedObject var viewModel: MonitorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: Int = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    Text("วิธีตั้งค่า A7R III").tag(0)
                    Text("Log เชื่อมต่อ (\(viewModel.logs.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == 0 {
                    setupGuideContent
                } else {
                    diagnosticsLogContent
                }
            }
            .navigationTitle("คู่มือและสถานะการเชื่อมต่อ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("ปิด") { dismiss() }
                }
            }
        }
    }

    private var setupGuideContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                guideCard(
                    badge: "วิธีที่ 1 (แนะนำสำหรับ iPhone & iPad)",
                    title: "ต่อตรงด้วยสาย USB-C เส้นเดียว (PC Remote / PTP)",
                    steps: [
                        "บนกล้อง Sony A7R III กด MENU → แท็บ Network 1 → [Ctrl w/ Smartphone] → ตั้งเป็น Off",
                        "กด MENU → แท็บ Setup 4 (รูปกระเป๋า หน้า 4) → [USB Connection] → เลือก PC Remote",
                        "กด MENU → แท็บ Setup 4 → [USB Power Supply] → แนะนำตั้งเป็น Off เพื่อไม่ให้กล้องดึงแบต iPhone เร็วเกินไป",
                        "ใช้สาย USB-C to USB-C แบบ Data Transfer (ไม่ใช้สายชาร์จอย่างเดียว) เสียบพอร์ต USB-C ของ A7R III เข้ากับ iPhone/iPad",
                        "เปิดกล้องและกดปุ่ม \"เชื่อมต่อใหม่\" ภาพ Live View และปุ่มชัตเตอร์/อัดวิดีโอจะพร้อมใช้งานทันที"
                    ]
                )

                guideCard(
                    badge: "วิธีที่ 2 (สำหรับ iPadOS 17+ ต้องการ 60fps ไร้ดีเลย์)",
                    title: "ต่อผ่านสาย Micro-HDMI + UVC Capture Card",
                    steps: [
                        "เนื่องจาก Sony A7R III ไม่รองรับ UVC ผ่าน USB-C โดยตรง หากต้องการภาพ Full HD 60fps คมชัดสูงสุด ให้ใช้สาย Micro-HDMI → HDMI Capture Card (USB-C)",
                        "บนกล้อง A7R III ตั้งค่า MENU → Setup 3 → [HDMI Settings] → [HDMI Info. Display] = Off (Clean HDMI)",
                        "เสียบ HDMI Capture Card เข้าพอร์ต USB-C ของ iPad และเลือกโหมด Auto หรือ HDMI Capture (UVC)"
                    ]
                )

                guideCard(
                    badge: "ข้อควรรู้",
                    title: "ความแตกต่างระหว่าง iPhone กับ iPad",
                    steps: [
                        "โหมด USB-C (PTP / PC Remote): ใช้งานได้ทั้ง iPhone และ iPad โดยไม่ต้องซื้อ Capture Card เพิ่ม (และกดชัตเตอร์/เริ่มอัดวิดีโอจากจอได้ด้วย)",
                        "โหมด HDMI Capture (UVC): รองรับเฉพาะ iPadOS 17 ขึ้นไป เนื่องจาก Apple ยังไม่เปิด API .external UVC บน iOS ของ iPhone"
                    ]
                )
            }
            .padding()
        }
    }

    private func guideCard(badge: String, title: String, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(badge)
                .font(.caption.bold())
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.15), in: Capsule())

            Text(title)
                .font(.headline)

            ForEach(Array(steps.enumerated()), id: \.offset) { idx, text in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(idx + 1).")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.orange)
                        .frame(width: 20, alignment: .leading)
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var diagnosticsLogContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text("สถานะ: \(viewModel.connectionState.label)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("เชื่อมต่อใหม่") {
                    viewModel.reconnectCurrentSource()
                }
                .font(.caption.bold())
                .buttonStyle(.bordered)
                .tint(.orange)

                Button("ล้าง Log") {
                    viewModel.clearLogs()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(viewModel.logs) { entry in
                            HStack(alignment: .top, spacing: 6) {
                                Text(entry.timeString)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(entry.level.rawValue)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(entry.level.color)
                                    .frame(width: 34, alignment: .leading)
                                Text(entry.message)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                            }
                            .id(entry.id)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                .background(Color.black.opacity(0.4))
                .onChange(of: viewModel.logs.count) { _ in
                    if let last = viewModel.logs.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }
}
