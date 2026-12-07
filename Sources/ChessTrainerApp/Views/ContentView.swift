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
                    .padding(16)
                } else {
                    VStack(spacing: 10) {
                        BoardView(controller: controller)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 2)

                        MoveHistoryView(
                            controller: controller,
                            showSettings: $showSettings,
                            showNewGame: $showNewGame,
                            isWideLayout: false
                        )
                            .padding(.horizontal, 14)
                            .padding(.bottom, 8)
                            .frame(maxHeight: .infinity)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(controller: controller)
        }
        .sheet(isPresented: $showNewGame) {
            NewGameView(controller: controller)
        }
    }
}
