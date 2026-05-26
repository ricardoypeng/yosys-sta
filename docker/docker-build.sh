#!/usr/bin/env bash
set -euo pipefail

PROJ_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DOCKER_DIR="$PROJ_ROOT/docker"
IMAGE_NAME="${IMAGE_NAME:-yosys-sta}"

# ==== Check/create .env ====
if [ ! -f "$DOCKER_DIR/.env" ]; then
    cp "$DOCKER_DIR/.env.example" "$DOCKER_DIR/.env"
    echo "[docker-build] Created docker/.env from docker/.env.example"
    echo "[docker-build] =============================================="
    echo "[docker-build] Edit docker/.env to set your proxy (if needed)"
    echo "[docker-build] Then re-run: make docker"
    echo "[docker-build] =============================================="
    echo ""
    echo "Options:"
    echo "  1) Edit docker/.env now, then re-run make docker"
    echo "  2) Skip proxy and continue now (no proxy)"
    echo "  3) Abort"
    read -r -p "[docker-build] Choose [1/2/3]: " choice
    case "$choice" in
        2)
            echo "[docker-build] Continuing without proxy..."
            # Wipe proxy vars from .env so they don't interfere
            > "$DOCKER_DIR/.env"
            ;;
        3)  echo "[docker-build] Aborted."; rm -f "$DOCKER_DIR/.env"; exit 0 ;;
        *)  echo "[docker-build] Aborted. Edit docker/.env and re-run make docker."; exit 0 ;;
    esac
fi

# ==== Detect architecture ====
ARCH="$(uname -m)"
case "$ARCH" in
    x86_64|amd64)
        DOCKER_PLATFORM="linux/amd64"
        TARBALL_ARCH="x64"
        IMAGE_TAG="${IMAGE_NAME}:amd64"
        ;;
    aarch64|arm64)
        DOCKER_PLATFORM="linux/arm64"
        TARBALL_ARCH="arm64"
        IMAGE_TAG="${IMAGE_NAME}:arm64"
        ;;
    *)
        echo "ERROR: unsupported architecture: $ARCH" >&2
        exit 1
        ;;
esac

echo "[docker-build] Platform: $DOCKER_PLATFORM  Arch: $TARBALL_ARCH"

# ==== iEDA: always source compile; prompt is a reminder for x86_64 ====
IEDA_SOURCE_BUILD=true
if [ "$TARBALL_ARCH" = "x64" ]; then
    echo ""
    echo "[docker-build] =============================================="
    echo "[docker-build] Tip: You're on x86_64 — try 'make sta' natively!"
    echo "[docker-build] It's faster and avoids the Docker overhead."
    echo "[docker-build] =============================================="
    echo ""
    echo "[docker-build] Docker will source-compile iEDA (~15 min)."
    echo "[docker-build] Press Enter to continue, or Ctrl-C to abort."
    read -r -p "[docker-build] " _ignored
fi

# ==== Load proxy from .env ====
if [ -f "$DOCKER_DIR/.env" ] && [ -s "$DOCKER_DIR/.env" ]; then
    set -a
    source "$DOCKER_DIR/.env"
    set +a
fi

# ==== Find or download OSS-CAD-Suite tarball ====
TARBALL_PATTERN="oss-cad-suite-linux-${TARBALL_ARCH}-*.tgz"
TARBALL=""
OSS_CAD_DATE="${OSS_CAD_DATE:-}"

# Search docker/ first
TARBALL=$(ls "$DOCKER_DIR"/$TARBALL_PATTERN 2>/dev/null | head -1 || true)

if [ -n "$TARBALL" ] && [ -f "$TARBALL" ]; then
    echo "[docker-build] Found tarball: $TARBALL"
    # Extract date from filename for download fallback
    if [ -z "$OSS_CAD_DATE" ]; then
        OSS_CAD_DATE=$(basename "$TARBALL" | grep -oE '[0-9]{8}')
    fi
else
    TARBALL=""
    echo "[docker-build] Tarball not found in docker/, downloading..."
fi

if [ -z "$TARBALL" ]; then
    OSS_CAD_DATE="${OSS_CAD_DATE:-20260524}"
    TARBALL_NAME="oss-cad-suite-linux-${TARBALL_ARCH}-${OSS_CAD_DATE}.tgz"
    TARBALL="$DOCKER_DIR/$TARBALL_NAME"

    URLS=(
        "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/${OSS_CAD_DATE}/${TARBALL_NAME}"
        "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/${OSS_CAD_DATE:0:4}-${OSS_CAD_DATE:4:2}-${OSS_CAD_DATE:6:2}/${TARBALL_NAME}"
    )

    DOWNLOADED=false
    for url in "${URLS[@]}"; do
        echo "[docker-build] Trying: $url"
        if wget ${HTTP_PROXY:+-e use_proxy=on -e http_proxy="${HTTP_PROXY}" -e https_proxy="${HTTPS_PROXY}"} \
                -q --show-progress -O "$TARBALL" "$url" 2>&1; then
            DOWNLOADED=true
            break
        fi
        rm -f "$TARBALL"
    done

    if [ "$DOWNLOADED" = false ]; then
        echo "ERROR: Failed to download OSS-CAD-Suite tarball" >&2
        echo "  Set OSS_CAD_DATE=YYYYMMDD or place tarball in docker/" >&2
        exit 1
    fi
    echo "[docker-build] Downloaded to: $TARBALL"
fi

# ==== Create hard link in project root ====
rm -f "$PROJ_ROOT/oss-cad-suite.tgz"
ln -f "$TARBALL" "$PROJ_ROOT/oss-cad-suite.tgz"

# ==== Initialize iEDA submodule ====
if [ -d "$PROJ_ROOT/iEDA" ] && [ -n "$(ls -A "$PROJ_ROOT/iEDA" 2>/dev/null)" ]; then
    echo "[docker-build] iEDA submodule already exists, skipping git clone"
else
    echo "[docker-build] Initializing iEDA submodule..."
    git -C "$PROJ_ROOT" submodule update --init --recursive
fi

DOCKER_MIRROR="${DOCKER_MIRROR:-docker.io}"
APT_MIRROR="${APT_MIRROR:-}"

# ==== Docker build ====
echo "[docker-build] Building $IMAGE_TAG ($DOCKER_PLATFORM)..."
HTTP_PROXY="${HTTP_PROXY:-}" HTTPS_PROXY="${HTTPS_PROXY:-}" \
http_proxy="${http_proxy:-}" https_proxy="${https_proxy:-}" \
docker build \
    --platform "$DOCKER_PLATFORM" \
    --build-arg DOCKER_MIRROR="${DOCKER_MIRROR}" \
    --build-arg APT_MIRROR="${APT_MIRROR}" \
    --build-arg HTTP_PROXY="${HTTP_PROXY:-}" \
    --build-arg HTTPS_PROXY="${HTTPS_PROXY:-}" \
    --build-arg http_proxy="${http_proxy:-}" \
    --build-arg https_proxy="${https_proxy:-}" \
    -t "$IMAGE_TAG" \
    -f "$DOCKER_DIR/Dockerfile" \
    "$PROJ_ROOT"

# ==== Cleanup ====
rm -f "$PROJ_ROOT/oss-cad-suite.tgz"

# ==== Release BuildKit memory ====
# After build, BuildKit holds layer cache in RAM. By default it only runs GC
# periodically, so memory is not returned to the OS promptly.
# "docker builder prune" (without --all) triggers GC and removes only
# unreferenced cache — it is safe and will not affect other projects.
echo "[docker-build] BuildKit cache usage:"
docker buildx du --builder default 2>/dev/null || true

if [ "${DOCKER_NO_PRUNE:-0}" != "1" ]; then
    echo "[docker-build] Releasing BuildKit cache memory..."
    docker builder prune --force 2>/dev/null || true
    echo "[docker-build] Cache usage after prune:"
    docker buildx du --builder default 2>/dev/null || true
else
    echo "[docker-build] Skipping prune (DOCKER_NO_PRUNE=1)."
    echo "[docker-build] Run 'make docker-prune' later to release memory."
fi

echo "[docker-build] Done: $IMAGE_TAG"
echo "[docker-build] Verify: docker run --rm $IMAGE_TAG"
