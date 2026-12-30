#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCANNER="$ROOT/scripts/security-scan.sh"
SECRET_FIXTURE="$ROOT/security-test-secret.txt"
JAVA_FIXTURE="$ROOT/src/main/java/com/devsecops/demo/VulnerableCommand.java"

prepare_gitleaks() {
  # Construire le marqueur en mémoire pour que le scanner ne le trouve pas dans ce script.
  local fake_prefix='DEMO_FAKE_SECRET_' half='0123456789ABCDEF'
  local fake_secret="${fake_prefix}${half}${half}"
  printf '# Faux secret de démonstration, sans valeur exploitable.\napi.token=%s\n' \
    "$fake_secret" > "$SECRET_FIXTURE"
  echo "Fixture GitLeaks créée : $SECRET_FIXTURE (ne pas committer)."
  echo "Lancer le pipeline Jenkins maintenant : GitLeaks doit échouer avant Docker Publish."
}

prepare_semgrep() {
  mkdir -p "$(dirname "$JAVA_FIXTURE")"
  cat > "$JAVA_FIXTURE" <<'EOF'
package com.devsecops.demo;

/** Fichier volontairement vulnérable, généré uniquement pour la démonstration. */
public class VulnerableCommand {
    public void run(String userInput) throws Exception {
        Runtime.getRuntime().exec(userInput); // Semgrep doit bloquer cette pratique.
    }
}
EOF
  echo "Fixture Semgrep créée : $JAVA_FIXTURE (ne pas committer)."
  echo "Lancer le pipeline Jenkins maintenant : Semgrep doit échouer avant Docker Publish."
}

require_scan_backend() {
  local tool="$1"
  if ! command -v "$tool" >/dev/null 2>&1 && ! command -v docker >/dev/null 2>&1; then
    echo "Erreur : installez $tool ou Docker pour lancer son image de scanner." >&2
    exit 127
  fi
}

expect_block() {
  local label="$1"; shift
  set +e
  "$@"
  local status=$?
  set -e
  if [[ $status -eq 0 ]]; then
    echo "ÉCHEC du test : $label n'a pas bloqué le scan." >&2
    exit 1
  fi
  echo "Résultat attendu confirmé : $label a bloqué le scan (code $status)."
}

case "${1:-}" in
  prepare-gitleaks) prepare_gitleaks ;;
  test-gitleaks)
    require_scan_backend gitleaks
    [[ -f "$SECRET_FIXTURE" ]] || prepare_gitleaks
    expect_block "GitLeaks" bash "$SCANNER" gitleaks
    grep -q '"RuleID": "demo-fake-secret"' "$ROOT/reports/gitleaks-dir.json" || {
      echo "GitLeaks a échoué sans signaler la règle de démonstration attendue." >&2; exit 1;
    }
    ;;
  prepare-semgrep) prepare_semgrep ;;
  test-semgrep)
    require_scan_backend semgrep
    [[ -f "$JAVA_FIXTURE" ]] || prepare_semgrep
    expect_block "Semgrep" bash "$SCANNER" semgrep
    grep -q 'semgrep.java-dangerous-runtime-exec' "$ROOT/reports/semgrep.json" || {
      echo "Semgrep a échoué sans signaler la règle de démonstration attendue." >&2; exit 1;
    }
    ;;
  test-trivy)
    command -v docker >/dev/null 2>&1 || { echo "Erreur : Docker est requis pour tirer l'image de démonstration." >&2; exit 127; }
    image="${2:-python:3.8.0-slim-buster}"
    docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"
    expect_block "Trivy sur l'image de démonstration $image" bash "$SCANNER" trivy "$image"
    grep -Eq '"Severity"[[:space:]]*:[[:space:]]*"(HIGH|CRITICAL)"' "$ROOT/reports/trivy-image.json" || {
      echo "Trivy a échoué sans CVE HIGH/CRITICAL dans le rapport." >&2; exit 1;
    }
    ;; 
  *)
    echo "Usage: $0 {prepare-gitleaks|test-gitleaks|prepare-semgrep|test-semgrep|test-trivy [image]}" >&2
    exit 2
    ;;
esac
