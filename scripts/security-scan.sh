#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPORTS="$ROOT/reports"
GITLEAKS_IMAGE="${GITLEAKS_IMAGE:-zricethezav/gitleaks:v8.30.1}"
SEMGREP_IMAGE="${SEMGREP_IMAGE:-semgrep/semgrep:1.190.0}"
TRIVY_IMAGE="${TRIVY_IMAGE:-aquasec/trivy:0.77.0}"
mkdir -p "$REPORTS"

# Docker Desktop + Git Bash expects a Windows-style bind source; WSL/Linux use POSIX paths.
DOCKER_ROOT="$ROOT"
if command -v cygpath >/dev/null 2>&1; then
  DOCKER_ROOT="$(cygpath -m "$ROOT")"
fi

docker_run() {
  MSYS_NO_PATHCONV=1 docker run "$@"
}

usage() {
  echo "Usage: $0 {all|gitleaks|semgrep|trivy} [image]"
  echo "  image: image Docker à scanner pour le mode trivy (défaut: devsecops-app:local)"
  echo "Si un binaire scanner est absent, Docker utilise son image officielle épinglée."
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || { echo "Erreur : outil requis introuvable : $1" >&2; exit 127; }
}

require_docker() {
  require_command docker
  docker info >/dev/null 2>&1 || { echo "Erreur : Docker Engine n'est pas accessible." >&2; exit 1; }
}

scan_gitleaks() {
  mkdir -p "$REPORTS"
  if command -v gitleaks >/dev/null 2>&1; then
    gitleaks version
    echo "[GitLeaks] Scan des fichiers présents (répertoire de travail)"
    gitleaks dir "$ROOT" --config "$ROOT/.gitleaks.toml" \
      --report-format json --report-path "$REPORTS/gitleaks-dir.json" --redact
    echo "[GitLeaks] Scan de l'historique Git"
    gitleaks git "$ROOT" --config "$ROOT/.gitleaks.toml" \
      --report-format json --report-path "$REPORTS/gitleaks-git.json" --redact
  else
    require_docker
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" -w /repo \
      "$GITLEAKS_IMAGE" version
    echo "[GitLeaks] Mode conteneur : scan des fichiers présents et de l'historique Git"
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" -w /repo \
      "$GITLEAKS_IMAGE" dir /repo --config /repo/.gitleaks.toml \
      --report-format json --report-path /repo/reports/gitleaks-dir.json --redact
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" -w /repo \
      "$GITLEAKS_IMAGE" git /repo --config /repo/.gitleaks.toml \
      --report-format json --report-path /repo/reports/gitleaks-git.json --redact
  fi
}

scan_semgrep() {
  mkdir -p "$REPORTS"
  if command -v semgrep >/dev/null 2>&1; then
    semgrep --version
    semgrep scan --config p/java --config "$ROOT/.semgrep/rules.yaml" --no-git-ignore \
      --severity ERROR --error --json --output "$REPORTS/semgrep.json" \
      "$ROOT/src/main/java"
  else
    require_docker
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" -w /repo \
      "$SEMGREP_IMAGE" semgrep --version
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" -w /repo \
      "$SEMGREP_IMAGE" semgrep scan --config p/java --config /repo/.semgrep/rules.yaml \
      --no-git-ignore --severity ERROR --error --json \
      --output /repo/reports/semgrep.json /repo/src/main/java
  fi
}

scan_trivy() {
  local image="${1:-devsecops-app:local}"
  mkdir -p "$REPORTS"
  local archive="$REPORTS/.trivy-image-to-scan.tar"
  local scan_status table_status

  if command -v trivy >/dev/null 2>&1; then
    trivy --version
    set +e
    trivy image --severity HIGH,CRITICAL --format json \
      --output "$REPORTS/trivy-image.json" --exit-code 1 "$image"
    scan_status=$?
    trivy image --severity HIGH,CRITICAL --format table \
      --output "$REPORTS/trivy-image.txt" "$image"
    table_status=$?
    set -e
  else
    require_docker
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" \
      --mount type=volume,source=devsecops-trivy-cache,target=/root/.cache/trivy \
      -w /repo "$TRIVY_IMAGE" version
    docker save --output "$archive" "$image"
    set +e
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" \
      --mount type=volume,source=devsecops-trivy-cache,target=/root/.cache/trivy \
      -w /repo "$TRIVY_IMAGE" image --input /repo/reports/.trivy-image-to-scan.tar \
      --severity HIGH,CRITICAL --format json --output /repo/reports/trivy-image.json --exit-code 1
    scan_status=$?
    docker_run --rm --mount "type=bind,source=$DOCKER_ROOT,target=/repo" \
      --mount type=volume,source=devsecops-trivy-cache,target=/root/.cache/trivy \
      -w /repo "$TRIVY_IMAGE" image --input /repo/reports/.trivy-image-to-scan.tar \
      --severity HIGH,CRITICAL --format table --output /repo/reports/trivy-image.txt
    table_status=$?
    set -e
    rm -f "$archive"
  fi

  if [[ -f "$REPORTS/trivy-image.txt" ]]; then
    cat "$REPORTS/trivy-image.txt"
  fi
  if [[ $scan_status -ne 0 ]]; then
    return "$scan_status"
  fi
  return "$table_status"
}

case "${1:-}" in
  all) scan_gitleaks; scan_semgrep; scan_trivy "${2:-devsecops-app:local}" ;;
  gitleaks) scan_gitleaks ;;
  semgrep) scan_semgrep ;;
  trivy) scan_trivy "${2:-devsecops-app:local}" ;;
  *) usage >&2; exit 2 ;;
esac
