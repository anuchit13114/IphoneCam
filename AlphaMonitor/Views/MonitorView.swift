import SwiftUI

struct MonitorView: View {
    @ObservedObject var viewModel: MonitorViewModel

    @State private var showSettingsSheet = false
    @State private var showGuideSheet = false
    @State private var lastGestureScale: CGFloat = 1.0
    @State private var lastDragOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Main Live View Canvas (with Pinch-to-Zoom & Drag-to-Pan)
            liveCanvas

            // HUD Overlay (toggled with single tap)
            if viewModel.showHUD {
                VStack(spacing: 0) {
                    topTelemetryBar
                        .padding(.horizontal, 14)
                        .padding(.top, 10)

                    Spacer()

                    // Corner Widgets: Histogram + False Color Legend + Zoom Reset
                    HStack(alignment: .bottom) {
                        if viewModel.settings.histogramEnabled && viewModel.currentFrame != nil {
                            HistogramHUDView(data: viewModel.histogram)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 8) {
                            if viewModel.zoomScale > 1.01 {
                                Button {
                                    viewModel.resetZoom()
                                    lastDragOffset = .zero
                                } label: {
                                    Label(
                                        String(format: "%.1f× รีเซ็ตซูม", viewModel.zoomScale),
                                        systemImage: "arrow.down.right.and.arrow.up.left"
                                    )
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(.ultraThinMaterial, in: Capsule())
                                }
                            }

                            if viewModel.settings.falseColorEnabled {
                                FalseColorLegendBar()
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                    bottomToolbar
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showSettingsSheet) {
            MonitorSettingsSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $showGuideSheet) {
            SetupGuideAndLogSheet(viewModel: viewModel)
        }
    }

    // MARK: - Live Video Canvas

    private var liveCanvas: some View {
        ZStack {
            if let cgImage = viewModel.currentFrame {
                let imgSize = CGSize(width: cgImage.width, height: cgImage.height)

                Image(decorative: cgImage, scale: 1.0, orientation: .up)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .overlay(
                        FrameGuidesOverlay(settings: viewModel.settings, imageSize: imgSize)
                    )
                    .scaleEffect(viewModel.zoomScale)
                    .offset(viewModel.panOffset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(magnificationGesture)
                    .simultaneousGesture(panGesture)
                    .onTapGesture(count: 2) {
                        if viewModel.zoomScale > 1.05 {
                            viewModel.resetZoom()
                            lastDragOffset = .zero
                        } else {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                viewModel.zoomScale = 2.0
                            }
                        }
                    }
                    .onTapGesture(count: 1) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            viewModel.showHUD.toggle()
                        }
                    }
            } else {
                standbyPlaceholder
            }
        }
    }

    // MARK: - Standby / Waiting Screen

    private var standbyPlaceholder: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.14))
                    .frame(width: 82, height: 82)
                Image(systemName: "camera.aperture")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.orange)
            }

            VStack(spacing: 6) {
                Text("AlphaMonitor — Sony A7R III")
                    .font(.title3.bold())
                    .foregroundStyle(.white)

                HStack(spacing: 8) {
                    Circle()
                        .fill(viewModel.connectionState.badgeColor)
                        .frame(width: 8, height: 8)
                    Text(viewModel.connectionState.label)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("เช็กลิสต์ก่อนเสียบสาย USB-C:")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                Text("1. บนกล้อง A7R III ตั้งค่า MENU → Setup 4 → USB Connection = PC Remote")
                Text("2. ปิด Ctrl w/ Smartphone = Off และใช้สาย USB-C แบบ Data Transfer")
                Text("3. หรือบน iPadOS 17+ เสียบผ่าน Micro-HDMI + Capture Card (UVC)")
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.72))
            .padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
            )
            .frame(maxWidth: 480)

            HStack(spacing: 12) {
                Button {
                    viewModel.reconnectCurrentSource()
                } label: {
                    Label("ค้นหากล้องใหม่", systemImage: "arrow.clockwise")
                        .font(.subheadline.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Button {
                    viewModel.switchSource(to: .demo)
                } label: {
                    Label("ทดสอบ Demo Feed", systemImage: "sparkles.tv")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.white)

                Button {
                    showGuideSheet = true
                } label: {
                    Label("คู่มือ / Log", systemImage: "doc.text.magnifyingglass")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .tint(.gray)
            }
        }
        .padding(24)
    }

    // MARK: - Top Telemetry HUD Bar

    private var topTelemetryBar: some View {
        HStack(spacing: 10) {
            // Connection Pill
            HStack(spacing: 7) {
                Circle()
                    .fill(viewModel.connectionState.badgeColor)
                    .frame(width: 8, height: 8)
                Text(viewModel.telemetry.deviceName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(viewModel.telemetry.transportLabel)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.18), in: Capsule())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.70), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))

            // Live Metrics
            if viewModel.currentFrame != nil {
                HStack(spacing: 10) {
                    Text(viewModel.telemetry.resolutionLabel)
                    Text(String(format: "%.0f FPS", viewModel.telemetry.fps))
                        .foregroundStyle(viewModel.telemetry.fps >= 20 ? .green : .yellow)
                    Text("\(viewModel.telemetry.latencyMs)ms")
                        .foregroundStyle(.white.opacity(0.75))
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.70), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
            }

            if viewModel.telemetry.isRecording {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text("REC")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundStyle(.red)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.18), in: Capsule())
                .overlay(Capsule().stroke(Color.red.opacity(0.6), lineWidth: 1))
            }

            Spacer()

            // Quick Source Menu
            Menu {
                ForEach(VideoSourceMode.allCases) { mode in
                    Button {
                        viewModel.switchSource(to: mode)
                    } label: {
                        Label(mode.rawValue, systemImage: viewModel.sourceMode == mode ? "checkmark" : mode.iconName)
                    }
                }
                Divider()
                Button {
                    viewModel.reconnectCurrentSource()
                } label: {
                    Label("เชื่อมต่อใหม่", systemImage: "arrow.clockwise")
                }
            } label: {
                Label(viewModel.sourceMode.rawValue, systemImage: "cable.connector")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.70), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
            }
            .foregroundStyle(.white)

            // Guide / Diagnostics Button
            Button {
                showGuideSheet = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.black.opacity(0.70), in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
            }
        }
    }

    // MARK: - Bottom Cinema Tool Dock & Remote Camera Controls

    private var bottomToolbar: some View {
        HStack(spacing: 10) {
            // Scrollable Monitor Assist Tools
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    toolToggleButton(
                        title: "Peaking",
                        icon: "scope",
                        isActive: viewModel.settings.focusPeakingEnabled
                    ) {
                        viewModel.settings.focusPeakingEnabled.toggle()
                    }

                    toolToggleButton(
                        title: "Zebra \(viewModel.settings.zebraThreshold.label)",
                        icon: "sun.max.trianglebadge.exclamationmark",
                        isActive: viewModel.settings.zebraEnabled
                    ) {
                        viewModel.settings.zebraEnabled.toggle()
                    }

                    toolToggleButton(
                        title: "False Color",
                        icon: "paintpalette",
                        isActive: viewModel.settings.falseColorEnabled
                    ) {
                        viewModel.settings.falseColorEnabled.toggle()
                    }

                    toolToggleButton(
                        title: "Hist",
                        icon: "chart.bar.xaxis",
                        isActive: viewModel.settings.histogramEnabled
                    ) {
                        viewModel.settings.histogramEnabled.toggle()
                    }

                    toolToggleButton(
                        title: "Grid",
                        icon: "grid",
                        isActive: viewModel.settings.gridMode != .off
                    ) {
                        let all = GridOverlayMode.allCases
                        if let idx = all.firstIndex(of: viewModel.settings.gridMode) {
                            viewModel.settings.gridMode = all[(idx + 1) % all.count]
                        }
                    }

                    toolToggleButton(
                        title: "Mirror",
                        icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                        isActive: viewModel.settings.flipHorizontal
                    ) {
                        viewModel.settings.flipHorizontal.toggle()
                    }

                    toolToggleButton(
                        title: "Max Bright",
                        icon: "sun.max.fill",
                        isActive: viewModel.settings.brightnessBoost
                    ) {
                        viewModel.settings.brightnessBoost.toggle()
                    }

                    toolToggleButton(
                        title: "ตั้งค่า",
                        icon: "slider.horizontal.3",
                        isActive: false
                    ) {
                        showSettingsSheet = true
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.15), lineWidth: 0.8))

            // Remote Camera Control Cluster (Active in Sony USB-C PTP / Demo Mode)
            if viewModel.telemetry.supportsRemoteControl {
                HStack(spacing: 8) {
                    Button {
                        viewModel.triggerHalfPressAF()
                    } label: {
                        Text("AF")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.white.opacity(0.14), in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                    }

                    Button {
                        viewModel.triggerShutterCapture()
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 2.5)
                                .frame(width: 44, height: 44)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 34, height: 34)
                        }
                    }

                    Button {
                        viewModel.toggleMovieRecord()
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(Color.white.opacity(0.85), lineWidth: 2)
                                .frame(width: 44, height: 44)
                            if viewModel.telemetry.isRecording {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.red)
                                    .frame(width: 18, height: 18)
                            } else {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 28, height: 28)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.72), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
            }
        }
    }

    private func toolToggleButton(
        title: String,
        icon: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? .black : .white)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                isActive ? Color.orange : Color.white.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 9)
            )
        }
    }

    // MARK: - Gestures (Pinch Zoom & Pan for Focus Check)

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let delta = value / lastGestureScale
                lastGestureScale = value
                viewModel.zoomScale = min(max(viewModel.zoomScale * delta, 1.0), 4.0)
            }
            .onEnded { _ in
                lastGestureScale = 1.0
                if viewModel.zoomScale <= 1.05 {
                    viewModel.resetZoom()
                    lastDragOffset = .zero
                }
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard viewModel.zoomScale > 1.05 else { return }
                viewModel.panOffset = CGSize(
                    width: lastDragOffset.width + value.translation.width,
                    height: lastDragOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                if viewModel.zoomScale > 1.05 {
                    lastDragOffset = viewModel.panOffset
                } else {
                    lastDragOffset = .zero
                }
            }
    }
}
