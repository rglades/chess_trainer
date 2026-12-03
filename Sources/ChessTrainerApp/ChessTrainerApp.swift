import ChessTrainerCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct ChessTrainerApp: App {
    @State private var controller = GameController()

    init() {
        #if os(macOS)
        NSApplication.shared.setActivationPolicy(.regular)
        #endif
    }

    var body: some Scene {
        WindowGroup("Chess Trainer") {
            ContentView(controller: controller)
                #if os(macOS)
                .frame(minWidth: 840, minHeight: 580)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                #endif
        }
    }
}
