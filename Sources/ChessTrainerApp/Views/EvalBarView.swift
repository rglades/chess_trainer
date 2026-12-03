import ChessTrainerCore
import SwiftUI

struct EvalBarView: View {
    let evaluation: EngineEvaluation
    let isFlipped: Bool

    var body: some View {
        GeometryReader { geometry in
            let height = max(geometry.size.height, 1)
            let whiteFrac = evaluation.whiteAdvantageFraction
            let whiteHeight = height * whiteFrac
            let blackHeight = height * (1.0 - whiteFrac)

            ZStack {
                VStack(spacing: 0) {
                    if isFlipped {
                        whiteBar(height: whiteHeight)
                        blackBar(height: blackHeight)
                    } else {
                        blackBar(height: blackHeight)
                        whiteBar(height: whiteHeight)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: whiteFrac)

                // Eval label placed on the advantaged side
                VStack {
                    if isWhiteAdvantaged == isFlipped {
                        evalLabel(isOnWhite: isWhiteAdvantaged)
                        Spacer()
                    } else {
                        Spacer()
                        evalLabel(isOnWhite: isWhiteAdvantaged)
                    }
                }
                .padding(.vertical, 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.primary.opacity(0.18), lineWidth: 1)
            )
        }
        .frame(width: 26)
    }

    private var isWhiteAdvantaged: Bool {
        evaluation.whiteAdvantageFraction >= 0.5
    }

    @ViewBuilder
    private func whiteBar(height: CGFloat) -> some View {
        Rectangle()
            .fill(Color(white: 0.94))
            .frame(height: height)
    }

    @ViewBuilder
    private func blackBar(height: CGFloat) -> some View {
        Rectangle()
            .fill(Color(white: 0.16))
            .frame(height: height)
    }

    @ViewBuilder
    private func evalLabel(isOnWhite: Bool) -> some View {
        Text(evaluation.shortDisplayString)
            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
            .foregroundStyle(isOnWhite ? Color(white: 0.12) : Color(white: 0.94))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}
