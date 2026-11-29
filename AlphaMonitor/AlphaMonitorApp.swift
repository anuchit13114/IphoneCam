import SwiftUI

@main
struct AlphaMonitorApp: App {
    @StateObject private var viewModel = MonitorViewModel()

    var body: some Scene {
        WindowGroup {
            MonitorView(viewModel: viewModel)
                .preferredColorScheme(.dark)
                .statusBar(hidden: true)
                .onAppear {
                    viewModel.startMonitoring()
                }
                .onDisappear {
                    viewModel.stopMonitoring()
                }
        }
    }
}
