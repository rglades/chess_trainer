import ChessKit
import ChessTrainerCore
import SwiftUI

struct BoardView: View {
    let controller: GameController

    private let files = Square.File.allCases
    private let lightSquareColor = Color(red: 0.93, green: 0.93, blue: 0.84)
    private let darkSquareColor = Color(red: 0.46, green: 0.59, blue: 0.34)
    private let selectedHighlight = Color.yellow.opacity(0.55)
    private let lastMoveHighlight = Color.yellow.opacity(0.32)

    var body: some View {
        GeometryReader { geometry in
            let boardSize = min(geometry.size.width, geometry.size.height)
            let squareSize = boardSize / 8

            ZStack {
                VStack(spacing: 0) {
                    ForEach(displayedRanks, id: \.self) { rankNumber in
                        HStack(spacing: 0) {
                            ForEach(displayedFiles, id: \.self) { file in
                                let square = Square(file: file, rank: rankNumber)
                                squareView(square: square, size: squareSize, rankNumber: rankNumber, file: file)
                            }
                        }
                    }
                }
                .frame(width: boardSize, height: boardSize)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                )

                if controller.pendingPromotion != nil {
                    promotionOverlay(boardSize: boardSize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var displayedRanks: [Int] {
        controller.isFlipped ? Array(1...8) : Array((1...8).reversed())
    }

    private var displayedFiles: [Square.File] {
        controller.isFlipped ? Array(files.reversed()) : files
    }

    @ViewBuilder
    private func squareView(square: Square, size: CGFloat, rankNumber: Int, file: Square.File) -> some View {
        let isLight = (file.number + rankNumber) % 2 == 1
        let isSelected = controller.selectedSquare == square
        let isLastMove = controller.lastMove?.from == square || controller.lastMove?.to == square
        let isLegalDest = controller.legalDestinations.contains(square)
        let piece = controller.currentPosition.piece(at: square)
        let isKingInCheck = isKingChecked(piece: piece)

        ZStack {
            Rectangle()
                .fill(isLight ? lightSquareColor : darkSquareColor)

            if isLastMove {
                Rectangle().fill(lastMoveHighlight)
            }
            if isSelected {
                Rectangle().fill(selectedHighlight)
            }
            if isKingInCheck {
                RadialGradient(
                    colors: [Color.red.opacity(0.85), Color.red.opacity(0.0)],
                    center: .center,
                    startRadius: 2,
                    endRadius: size * 0.55
                )
            }

            if let piece {
                Text(pieceSymbol(for: piece))
                    .font(.system(size: size * 0.72))
                    .foregroundStyle(piece.color == .white ? Color.white : Color(white: 0.08))
                    .shadow(color: piece.color == .white ? .black.opacity(0.65) : .white.opacity(0.2), radius: 1, x: 0, y: 1)
            }

            if isLegalDest {
                if piece != nil {
                    Circle()
                        .stroke(Color.black.opacity(0.32), lineWidth: max(3, size * 0.09))
                        .padding(size * 0.08)
                } else {
                    Circle()
                        .fill(Color.black.opacity(0.24))
                        .frame(width: size * 0.30, height: size * 0.30)
                }
            }

            // Coordinate labels on bottom rank and left file
            coordinateOverlay(square: square, rankNumber: rankNumber, file: file, isLight: isLight, size: size)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture {
            controller.tapSquare(square)
        }
    }

    @ViewBuilder
    private func coordinateOverlay(square: Square, rankNumber: Int, file: Square.File, isLight: Bool, size: CGFloat) -> some View {
        let labelColor = isLight ? darkSquareColor : lightSquareColor
        let bottomRank = controller.isFlipped ? 8 : 1
        let leftFile: Square.File = controller.isFlipped ? .h : .a

        ZStack {
            if file == leftFile {
                VStack {
                    HStack {
                        Text("\(rankNumber)")
                            .font(.system(size: max(9, size * 0.17), weight: .semibold))
                            .foregroundStyle(labelColor)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(2)
            }
            if rankNumber == bottomRank {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(file.rawValue)
                            .font(.system(size: max(9, size * 0.17), weight: .semibold))
                            .foregroundStyle(labelColor)
                    }
                }
                .padding(2)
            }
        }
    }

    private func isKingChecked(piece: Piece?) -> Bool {
        guard let piece, piece.kind == .king else { return false }
        switch controller.board.state {
        case let .check(color), let .checkmate(color):
            return piece.color == color
        default:
            return false
        }
    }

    private func pieceSymbol(for piece: Piece) -> String {
        // Use filled glyph set for consistent crisp rendering across macOS & iOS.
        switch piece.kind {
        case .king: "♚"
        case .queen: "♛"
        case .rook: "♜"
        case .bishop: "♝"
        case .knight: "♞"
        case .pawn: "♟\u{FE0E}"
        }
    }

    @ViewBuilder
    private func promotionOverlay(boardSize: CGFloat) -> some View {
        let choices: [Piece.Kind] = [.queen, .rook, .bishop, .knight]
        ZStack {
            Color.black.opacity(0.45)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(spacing: 12) {
                Text("Promote Pawn")
                    .font(.headline)
                HStack(spacing: 12) {
                    ForEach(choices, id: \.self) { kind in
                        Button {
                            controller.completePromotion(with: kind)
                        } label: {
                            Text(pieceSymbol(for: Piece(kind, color: controller.playerColor, square: .a1)))
                                .font(.system(size: 36))
                                .frame(width: 52, height: 52)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Cancel", role: .cancel) {
                    controller.cancelPromotion()
                }
                .font(.caption)
            }
            .padding(18)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .frame(width: boardSize, height: boardSize)
    }
}

private extension Square {
    init(file: Square.File, rank: Int) {
        self.init("\(file.rawValue)\(rank)")
    }
}
