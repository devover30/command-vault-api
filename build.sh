#!/usr/bin/env bash
# build.sh — build the command-vault-api Docker image and package it as a tar
# Usage:
#   ./build.sh              # build + tar with defaults
#   ./build.sh --tag v1.2   # custom tag
#   ./build.sh --no-tar     # build only, skip tar
#   ./build.sh --load foo.tar  # skip build, just load a tar

set -euo pipefail

# ── Defaults ──────────────────────────────────────────────────────────────────
IMAGE="command-vault-api"
TAG="latest"
MAKE_TAR=true
LOAD_TAR=""

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'

log()     { echo -e "${CYAN}>>>${NC} $*"; }
success() { echo -e "${GREEN}✓${NC}  $*"; }
die()     { echo -e "${RED}ERROR:${NC} $*" >&2; exit 1; }

# ── Arg parsing ───────────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case $1 in
    --tag)    TAG="$2";      shift 2 ;;
    --image)  IMAGE="$2";   shift 2 ;;
    --no-tar) MAKE_TAR=false; shift ;;
    --load)   LOAD_TAR="$2"; shift 2 ;;
    -h|--help)
      echo -e "${BOLD}Usage:${NC} $0 [--tag TAG] [--image NAME] [--no-tar] [--load FILE]"
      exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

FULL="${IMAGE}:${TAG}"
TAR="${IMAGE}-${TAG}.tar"

# ── Load mode (skip build) ────────────────────────────────────────────────────
if [[ -n "$LOAD_TAR" ]]; then
  [[ -f "$LOAD_TAR" ]] || die "File not found: $LOAD_TAR"
  log "Loading $LOAD_TAR into Docker ..."
  docker load -i "$LOAD_TAR"
  success "Loaded successfully."
  exit 0
fi

# ── Pre-flight checks ─────────────────────────────────────────────────────────
command -v docker &>/dev/null || die "docker is not installed or not in PATH"
[[ -f Dockerfile ]]           || die "Dockerfile not found — run from the project root"

# ── Build ─────────────────────────────────────────────────────────────────────
log "Building image ${BOLD}${FULL}${NC} ..."
BUILD_START=$(date +%s)

docker build \
  --tag  "$FULL" \
  --label "build.date=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --label "build.tag=$TAG" \
  .

BUILD_END=$(date +%s)
ELAPSED=$(( BUILD_END - BUILD_START ))
success "Image built in ${ELAPSED}s  →  ${FULL}"

# Print image size
SIZE=$(docker image inspect "$FULL" --format='{{.Size}}' | awk '{printf "%.1f MB", $1/1024/1024}')
log "Image size: ${SIZE}"

# ── Package as tar ────────────────────────────────────────────────────────────
if [[ "$MAKE_TAR" == true ]]; then
  log "Saving image to ${BOLD}${TAR}${NC} ..."
  docker save -o "$TAR" "$FULL"

  TAR_SIZE=$(du -sh "$TAR" | cut -f1)
  success "Tar saved: ${TAR}  (${TAR_SIZE})"

  echo ""
  echo -e "${BOLD}Transfer & load on another machine:${NC}"
  echo -e "  scp ${TAR} user@host:/tmp/"
  echo -e "  docker load -i /tmp/${TAR}"
  echo -e "  docker compose up -d"
fi

echo ""
success "All done."
