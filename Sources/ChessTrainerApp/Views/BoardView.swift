import ChessKit
import ChessTrainerCore
import SwiftUI

struct BoardView: View {
    let controller: GameController

    private let files = Square.File.allCases
    private let selectedHighlight = Color.yellow.opacity(0.55)
    private let lastMoveHighlight = Color.yellow.opacity(0.32)

    private var lightSquareColor: Color {
        let rgb = controller.appearance.boardTheme.lightColorRGB
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private var darkSquareColor: Color {
        let rgb = controller.appearance.boardTheme.darkColorRGB
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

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
                PieceGlyphView(piece: piece, style: controller.appearance.pieceStyle, size: size)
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

            coordinateOverlay(rankNumber: rankNumber, file: file, isLight: isLight, size: size)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("square_\(square.notation)")
        .accessibilityLabel(square.notation)
        .onTapGesture {
            controller.tapSquare(square)
        }
    }

    @ViewBuilder
    private func coordinateOverlay(rankNumber: Int, file: Square.File, isLight: Bool, size: CGFloat) -> some View {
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
                            PieceGlyphView(
                                piece: Piece(kind, color: controller.playerColor, square: .a1),
                                style: controller.appearance.pieceStyle,
                                size: 46
                            )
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

struct PieceGlyphView: View {
    let piece: Piece
    let style: PieceStyle
    let size: CGFloat

    var body: some View {
        switch style {
        case .classic:
            Text(filledSymbol)
                .font(.system(size: size * 0.72))
                .foregroundStyle(piece.color == .white ? Color.white : Color(white: 0.08))
                .shadow(color: piece.color == .white ? .black.opacity(0.65) : .white.opacity(0.2), radius: 1, x: 0, y: 1)

        case .outlined:
            Text(outlinedSymbol)
                .font(.system(size: size * 0.72))
                .foregroundStyle(Color(white: 0.10))
                .shadow(color: .white.opacity(0.4), radius: 0.5, x: 0, y: 0.5)

        case .modernBadge:
            ZStack {
                Circle()
                    .fill(piece.color == .white ? Color.white : Color(white: 0.14))
                    .overlay(
                        Circle().stroke(piece.color == .white ? Color.black.opacity(0.35) : Color.white.opacity(0.35), lineWidth: max(1.2, size * 0.03))
                    )
                    .padding(size * 0.12)
                Text(filledSymbol)
                    .font(.system(size: size * 0.50))
                    .foregroundStyle(piece.color == .white ? Color(white: 0.12) : Color.white)
            }

        case .minimalist:
            ZStack {
                Circle()
                    .fill(piece.color == .white ? Color.white.opacity(0.92) : Color(white: 0.12).opacity(0.92))
                    .overlay(
                        Circle().stroke(piece.color == .white ? Color.black.opacity(0.45) : Color.white.opacity(0.35), lineWidth: max(1.5, size * 0.035))
                    )
                    .padding(size * 0.14)
                Text(letterSymbol)
                    .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                    .foregroundStyle(piece.color == .white ? Color(white: 0.12) : Color.white)
            }
        }
    }

    private var filledSymbol: String {
        switch piece.kind {
        case .king: "♚"
        case .queen: "♛"
        case .rook: "♜"
        case .bishop: "♝"
        case .knight: "♞"
        case .pawn: "♟\u{FE0E}"
        }
    }

    private var outlinedSymbol: String {
        switch (piece.color, piece.kind) {
        case (.white, .king): "♔"
        case (.white, .queen): "♕"
        case (.white, .rook): "♖"
        case (.white, .bishop): "♗"
        case (.white, .knight): "♘"
        case (.white, .pawn): "♙"
        case (.black, _): filledSymbol
        }
    }

    private var letterSymbol: String {
        switch piece.kind {
        case .king: "K"
        case .queen: "Q"
        case .rook: "R"
        case .bishop: "B"
        case .knight: "N"
        case .pawn: "P"
        }
    }
}

private extension Square {
    init(file: Square.File, rank: Int) {
        self.init("\(file.rawValue)\(rank)")
    }
}
