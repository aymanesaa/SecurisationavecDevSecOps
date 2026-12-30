#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rm -f "$ROOT/security-test-secret.txt"
rm -f "$ROOT/src/main/java/com/devsecops/demo/VulnerableCommand.java"
if [[ -d "$ROOT/src/main/java/com/devsecops/demo" ]] && \
   [[ -z "$(find "$ROOT/src/main/java/com/devsecops/demo" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
  rmdir "$ROOT/src/main/java/com/devsecops/demo"
fi

echo "Fixtures de démonstration supprimées."
echo "Les rapports de scan dans reports/ et les images Docker ne sont pas supprimés."
echo "Pour retirer manuellement l'image vulnérable téléchargée : docker image rm python:3.8.0-slim-buster"
