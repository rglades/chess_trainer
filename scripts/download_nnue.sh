#!/usr/bin/env bash
set -euo pipefail

DEST_DIR="$(cd "$(dirname "$0")/.." && pwd)/Sources/ChessTrainerCore/Resources/NNUE"
mkdir -p "$DEST_DIR"

echo "==> Downloading Stockfish 17 NNUE networks into $DEST_DIR..."
curl -fsSL https://tests.stockfishchess.org/api/nn/nn-1111cefa1111.nnue -o "$DEST_DIR/nn-1111cefa1111.nnue"
curl -fsSL https://tests.stockfishchess.org/api/nn/nn-37f18f62d772.nnue -o "$DEST_DIR/nn-37f18f62d772.nnue"
echo "==> Done."
ls -lh "$DEST_DIR"/*.nnue
