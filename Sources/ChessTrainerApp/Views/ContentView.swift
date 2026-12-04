import ChessTrainerCore
import SwiftUI

struct ContentView: View {
    let controller: GameController
    @State private var showSettings = false
    @State private var showNewGame = false

    var body: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width >= 700

            Group {
                if isWide {
                    HStack(spacing: 20) {
                        BoardView(controller: controller)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        MoveHistoryView(
                            controller: controller,
                            showSettings: $showSettings,
                            showNewGame: $showNewGame,
                            isWideLayout: true
                        )
                            .frame(width: 310)
                    }
                } else {
                    VStack(spacing: 16) {
                        BoardView(controller: controller)
                            .frame(maxWidth: .infinity)

                        MoveHistoryView(
                            controller: controller,
                            showSettings: $showSettings,
                            showNewGame: $showNewGame,
                            isWideLayout: false
                        )
                            .frame(maxHeight: .infinity)
                    }
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(controller: controller)
        }
        .sheet(isPresented: $showNewGame) {
            NewGameView(controller: controller)
        }
    }
}
