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
                    let boardSide = min(geometry.size.width, geometry.size.height * 0.56)
                    VStack(spacing: 6) {
                        BoardView(controller: controller, isEdgeToEdge: true)
                            .frame(width: boardSide, height: boardSide)

                        MoveHistoryView(
                            controller: controller,
                            showSettings: $showSettings,
                            showNewGame: $showNewGame,
                            isWideLayout: false
                        )
                            .padding(.horizontal, 12)
                            .padding(.bottom, 6)
                            .frame(maxHeight: .infinity)
                    }
                    .padding(.top, 2)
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
