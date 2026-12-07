#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
UNITY="${UNITY_EDITOR:-}"
if [[ -z "$UNITY" ]]; then
  UNITY="$(ls -d "$HOME"/Unity/Hub/Editor/*/Editor/Unity 2>/dev/null | sort | tail -n 1 || true)"
fi
if [[ -z "$UNITY" || ! -x "$UNITY" ]]; then
  echo "Unity editörü bulunamadı."
  echo "Unity Hub ile Unity 6 kur, sonra:"
  echo "  UNITY_EDITOR=/yol/Unity $ROOT/build_player.sh"
  exit 1
fi
"$UNITY" \
  -batchmode -nographics -quit -accept-apiupdate \
  -buildTarget Linux64 \
  -projectPath "$ROOT/GhostRoom" \
  -executeMethod GhostRoomBuild.BuildHost \
  -logFile -
echo "Linux oynatıcı: $ROOT/build/linux/GhostRoom.x86_64"
