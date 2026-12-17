import ChessKit
import ChessTrainerCore
import SwiftUI

struct BoardView: View {
    let controller: GameController
    var isEdgeToEdge: Bool = false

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
            let displayedBoard = controller.displayedBoard
            let displayedPosition = displayedBoard.position
            let activeOverlay = controller.activeBoardOverlay

            ZStack {
                VStack(spacing: 0) {
                    ForEach(displayedRanks, id: \.self) { rankNumber in
                        HStack(spacing: 0) {
                            ForEach(displayedFiles, id: \.self) { file in
                                let square = Square(file: file, rank: rankNumber)
                                squareView(
                                    square: square,
                                    size: squareSize,
                                    rankNumber: rankNumber,
                                    file: file,
                                    displayedBoard: displayedBoard,
                                    displayedPosition: displayedPosition,
                                    activeOverlay: activeOverlay
                                )
                            }
                        }
                    }
                }
                .frame(width: boardSize, height: boardSize)
                .overlay {
                    if let overlay = activeOverlay, !overlay.arrows.isEmpty {
                        hintArrowsOverlay(arrows: overlay.arrows, boardSize: boardSize, squareSize: squareSize)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: isEdgeToEdge ? 0 : 6))
                .overlay(
                    RoundedRectangle(cornerRadius: isEdgeToEdge ? 0 : 6)
                        .stroke(Color.primary.opacity(isEdgeToEdge ? 0 : 0.15), lineWidth: 1)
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
    private func squareView(
        square: Square,
        size: CGFloat,
        rankNumber: Int,
        file: Square.File,
        displayedBoard: Board,
        displayedPosition: Position,
        activeOverlay: HintBoardOverlay?
    ) -> some View {
        let isLight = (file.number + rankNumber) % 2 == 1
        let isSelected = !controller.isReviewingHistory && controller.selectedSquare == square
        let isLastMove = controller.displayedLastMove?.from == square || controller.displayedLastMove?.to == square
        let isLegalDest = !controller.isReviewingHistory && controller.legalDestinations.contains(square)
        let piece = displayedPosition.piece(at: square)
        let isKingInCheck = isKingChecked(piece: piece, in: displayedBoard)
        let overlayHighlight = activeOverlay?.highlights.first(where: { $0.square == square.notation })

        ZStack {
            Rectangle()
                .fill(isLight ? lightSquareColor : darkSquareColor)

            if isLastMove {
                Rectangle().fill(lastMoveHighlight)
            }
            if let overlayHighlight {
                hintSquareHighlightView(role: overlayHighlight.role, size: size)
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

    private func isKingChecked(piece: Piece?, in displayedBoard: Board) -> Bool {
        guard let piece, piece.kind == .king else { return false }
        switch displayedBoard.state {
        case let .check(color), let .checkmate(color):
            return piece.color == color
        default:
            return false
        }
    }

    @ViewBuilder
    private func hintSquareHighlightView(role: BoardSquareHighlight.Role, size: CGFloat) -> some View {
        let color: Color = switch role {
        case .focusPiece: .cyan
        case .imbalanceTarget: .orange
        case .threat: .red
        }
        ZStack {
            Rectangle()
                .fill(color.opacity(0.22))
            RoundedRectangle(cornerRadius: 4)
                .stroke(color.opacity(0.85), lineWidth: max(2.2, size * 0.065))
                .padding(size * 0.04)
        }
    }

    @ViewBuilder
    private func hintArrowsOverlay(arrows: [BoardArrowOverlay], boardSize: CGFloat, squareSize: CGFloat) -> some View {
        Canvas { context, _ in
            for arrow in arrows {
                guard let start = squareCenter(arrow.fromSquare, squareSize: squareSize),
                      let end = squareCenter(arrow.toSquare, squareSize: squareSize)
                else { continue }

                let color: Color = arrow.role == .primaryMove
                    ? Color.green.opacity(0.82)
                    : Color.cyan.opacity(0.62)
                let strokeWidth = max(4, squareSize * (arrow.role == .primaryMove ? 0.16 : 0.11))
                drawArrow(in: &context, from: start, to: end, color: color, strokeWidth: strokeWidth, squareSize: squareSize)
            }
        }
        .frame(width: boardSize, height: boardSize)
        .allowsHitTesting(false)
    }

    private func squareCenter(_ notation: String, squareSize: CGFloat) -> CGPoint? {
        let chars = Array(notation.lowercased())
        guard chars.count == 2,
              let fileASCII = chars[0].asciiValue,
              let rankASCII = chars[1].asciiValue,
              fileASCII >= Character("a").asciiValue!,
              fileASCII <= Character("h").asciiValue!,
              rankASCII >= Character("1").asciiValue!,
              rankASCII <= Character("8").asciiValue!
        else { return nil }

        let fileIdx = Int(fileASCII - Character("a").asciiValue!)
        let rankIdx = Int(rankASCII - Character("1").asciiValue!)
        let col = controller.isFlipped ? (7 - fileIdx) : fileIdx
        let row = controller.isFlipped ? rankIdx : (7 - rankIdx)
        return CGPoint(
            x: (CGFloat(col) + 0.5) * squareSize,
            y: (CGFloat(row) + 0.5) * squareSize
        )
    }

    private func drawArrow(
        in context: inout GraphicsContext,
        from start: CGPoint,
        to end: CGPoint,
        color: Color,
        strokeWidth: CGFloat,
        squareSize: CGFloat
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }

        let ux = dx / length
        let uy = dy / length
        let headLength = max(10, squareSize * 0.34)
        let headWidth = max(10, squareSize * 0.36)

        let shaftStart = CGPoint(x: start.x + ux * squareSize * 0.14, y: start.y + uy * squareSize * 0.14)
        let shaftEnd = CGPoint(x: end.x - ux * headLength * 0.72, y: end.y - uy * headLength * 0.72)

        var shaft = Path()
        shaft.move(to: shaftStart)
        shaft.addLine(to: shaftEnd)
        context.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))

        let tip = CGPoint(x: end.x - ux * squareSize * 0.06, y: end.y - uy * squareSize * 0.06)
        let baseCenter = CGPoint(x: tip.x - ux * headLength, y: tip.y - uy * headLength)
        let perpX = -uy
        let perpY = ux
        let leftWing = CGPoint(x: baseCenter.x + perpX * (headWidth / 2), y: baseCenter.y + perpY * (headWidth / 2))
        let rightWing = CGPoint(x: baseCenter.x - perpX * (headWidth / 2), y: baseCenter.y - perpY * (headWidth / 2))

        var head = Path()
        head.move(to: tip)
        head.addLine(to: leftWing)
        head.addLine(to: rightWing)
        head.closeSubpath()
        context.fill(head, with: .color(color))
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
                        .accessibilityIdentifier("promote_\(kind.description.lowercased())")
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

        case .ivoryAndEbony:
            Text(filledSymbol)
                .font(.system(size: size * 0.74))
                .foregroundStyle(
                    piece.color == .white
                        ? Color(red: 1.0, green: 0.96, blue: 0.87)
                        : Color(red: 0.14, green: 0.09, blue: 0.07)
                )
                .shadow(
                    color: piece.color == .white ? Color(red: 0.28, green: 0.18, blue: 0.10).opacity(0.75) : Color(red: 0.96, green: 0.89, blue: 0.76).opacity(0.35),
                    radius: 1.2,
                    x: 0,
                    y: 1
                )

        case .royalGold:
            Text(filledSymbol)
                .font(.system(size: size * 0.74))
                .foregroundStyle(
                    piece.color == .white
                        ? LinearGradient(
                            colors: [Color(red: 1.0, green: 0.91, blue: 0.56), Color(red: 0.84, green: 0.62, blue: 0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        : LinearGradient(
                            colors: [Color(red: 0.32, green: 0.35, blue: 0.42), Color(red: 0.10, green: 0.11, blue: 0.15)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                )
                .shadow(
                    color: piece.color == .white ? .black.opacity(0.75) : .white.opacity(0.35),
                    radius: 1.2,
                    x: 0,
                    y: 1
                )

        case .neonGlow:
            Text(filledSymbol)
                .font(.system(size: size * 0.74))
                .foregroundStyle(
                    piece.color == .white
                        ? Color(red: 0.36, green: 0.92, blue: 0.96)
                        : Color(red: 1.0, green: 0.34, blue: 0.56)
                )
                .shadow(
                    color: (piece.color == .white
                        ? Color(red: 0.20, green: 0.85, blue: 0.95)
                        : Color(red: 0.98, green: 0.20, blue: 0.48)
                    ).opacity(0.8),
                    radius: max(2.5, size * 0.08),
                    x: 0,
                    y: 0
                )

        case .woodenTokens:
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22)
                    .fill(
                        piece.color == .white
                            ? Color(red: 0.95, green: 0.86, blue: 0.70)
                            : Color(red: 0.31, green: 0.19, blue: 0.12)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.22)
                            .stroke(
                                piece.color == .white
                                    ? Color(red: 0.56, green: 0.39, blue: 0.22).opacity(0.7)
                                    : Color(red: 0.85, green: 0.70, blue: 0.50).opacity(0.55),
                                lineWidth: max(1.3, size * 0.032)
                            )
                    )
                    .padding(size * 0.12)
                    .shadow(color: .black.opacity(0.28), radius: 1.5, x: 0, y: 1)
                Text(filledSymbol)
                    .font(.system(size: size * 0.50))
                    .foregroundStyle(
                        piece.color == .white
                            ? Color(red: 0.24, green: 0.14, blue: 0.08)
                            : Color(red: 0.97, green: 0.89, blue: 0.74)
                    )
            }

        case .boldHighContrast:
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.26)
                    .fill(piece.color == .white ? Color.white : Color.black)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.26)
                            .stroke(piece.color == .white ? Color.black : Color.white, lineWidth: max(2, size * 0.05))
                    )
                    .padding(size * 0.11)
                Text(filledSymbol)
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(piece.color == .white ? Color.black : Color.white)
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
