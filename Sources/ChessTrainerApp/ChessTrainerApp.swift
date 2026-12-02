import ChessTrainerCore
import SwiftUI

@main
struct ChessTrainerApp: App {
    @State private var controller = GameController()

    var body: some Scene {
        WindowGroup("Chess Trainer") {
            ContentView(controller: controller)
                #if os(macOS)
                .frame(minWidth: 840, minHeight: 580)
                #endif
        }
    }
}
