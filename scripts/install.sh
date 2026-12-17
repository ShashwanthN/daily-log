#!/bin/bash
# Installs Daily Log into /Applications.
#
# Usage:
#   ./scripts/install.sh                      # download latest GitHub Release
#   ./scripts/install.sh --dmg path/to/DMG    # install a local DMG (or ZIP or .app)
#   ./scripts/install.sh --version 1.1.0      # install a specific release version
#
# Options:
#   --unsigned      clear Gatekeeper quarantine without prompting (local/adhoc builds)
#   --no-open       do not launch Daily Log after installing
#
# Environment:
#   REPO            GitHub owner/repo for release downloads (default: ShashwanthN/daily-log)
#   VERSION         Release version override
#   INSTALL_DIR     Destination directory (default: /Applications)
set -euo pipefail

REPO="${REPO:-ShashwanthN/daily-log}"
VERSION="${VERSION:-}"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
ARTIFACT=""
UNSIGNED=0
OPEN_APP=1

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

Installs Daily Log.app into /Applications.

Options:
  --dmg <path>      Install from a local DMG (or ZIP or .app bundle)
  --version <ver>   Install a specific release version (default: latest)
  --unsigned        Clear Gatekeeper quarantine without prompting
  --no-open         Do not launch Daily Log after installing
  -h, --help        Show this help

Environment:
  REPO=${REPO}
  INSTALL_DIR=${INSTALL_DIR}
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dmg)
            [[ $# -ge 2 ]] || { echo "Missing path after --dmg" >&2; exit 2; }
            ARTIFACT="$2"
            shift 2
            ;;
        --dmg=*)
            ARTIFACT="${1#*=}"
            shift
            ;;
        --version)
            [[ $# -ge 2 ]] || { echo "Missing value after --version" >&2; exit 2; }
            VERSION="${2#v}"
            shift 2
            ;;
        --version=*)
            VERSION="${1#*=}"
            VERSION="${VERSION#v}"
            shift
            ;;
        --unsigned)
            UNSIGNED=1
            shift
            ;;
        --no-open)
            OPEN_APP=0
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/daily-log-install.XXXXXX")"
MOUNT_DIR=""
cleanup() {
    if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
        hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

verify_checksum() {
    local file="$1"
    local sum_file="${file}.sha256"
    if [[ ! -f "$sum_file" ]]; then
        return 0
    fi
    local expected actual
    expected="$(awk '{print $1; exit}' "$sum_file")"
    actual="$(shasum -a 256 "$file" | awk '{print $1}')"
    if [[ -n "$expected" && "$expected" != "$actual" ]]; then
        echo "Checksum mismatch for $(basename "$file")" >&2
        echo "  expected: $expected" >&2
        echo "  actual:   $actual" >&2
        exit 1
    fi
    echo "Verified SHA-256 checksum for $(basename "$file")"
}

if [[ -n "$ARTIFACT" ]]; then
    if [[ ! -e "$ARTIFACT" ]]; then
        echo "No such file or directory: $ARTIFACT" >&2
        exit 1
    fi
    echo "Installing from local artifact: $ARTIFACT"
else
    echo "Looking up latest Daily Log release in ${REPO}..."
    if [[ -z "$VERSION" ]]; then
        LATEST_JSON="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest")"
        TAG="$(printf '%s\n' "$LATEST_JSON" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)"
        if [[ -z "$TAG" ]]; then
            echo "Could not determine the latest release tag for ${REPO}." >&2
            exit 1
        fi
        VERSION="${TAG#v}"
    else
        TAG="v${VERSION}"
    fi

    DMG_NAME="Daily-Log-${VERSION}.dmg"
    ZIP_NAME="Daily-Log-${VERSION}-macOS.zip"
    DMG_URL="https://github.com/${REPO}/releases/download/${TAG}/${DMG_NAME}"
    ZIP_URL="https://github.com/${REPO}/releases/download/${TAG}/${ZIP_NAME}"

    echo "Downloading Daily Log ${VERSION}..."
    if curl -fL --retry 2 -o "$TMP_DIR/$DMG_NAME" "$DMG_URL" 2>/dev/null; then
        ARTIFACT="$TMP_DIR/$DMG_NAME"
        if curl -fsSL -o "${ARTIFACT}.sha256" "${DMG_URL}.sha256" 2>/dev/null; then
            verify_checksum "$ARTIFACT"
        fi
    elif curl -fL --retry 2 -o "$TMP_DIR/$ZIP_NAME" "$ZIP_URL" 2>/dev/null; then
        ARTIFACT="$TMP_DIR/$ZIP_NAME"
        if curl -fsSL -o "${ARTIFACT}.sha256" "${ZIP_URL}.sha256" 2>/dev/null; then
            verify_checksum "$ARTIFACT"
        fi
    else
        echo "Could not download Daily Log ${VERSION} from ${REPO}." >&2
        echo "Check https://github.com/${REPO}/releases for available assets." >&2
        exit 1
    fi
fi

APP_SRC=""
if [[ -d "$ARTIFACT" && "$ARTIFACT" == *.app ]]; then
    APP_SRC="$ARTIFACT"
elif [[ "$ARTIFACT" == *.dmg ]]; then
    MOUNT_DIR="$TMP_DIR/mnt"
    mkdir -p "$MOUNT_DIR"
    echo "Mounting $(basename "$ARTIFACT")..."
    hdiutil attach "$ARTIFACT" -nobrowse -readonly -noautoopen -mountpoint "$MOUNT_DIR" >/dev/null
    APP_SRC="$(find "$MOUNT_DIR" -maxdepth 1 -name '*.app' -print -quit)"
elif [[ "$ARTIFACT" == *.zip ]]; then
    mkdir -p "$TMP_DIR/extract"
    ditto -x -k "$ARTIFACT" "$TMP_DIR/extract"
    APP_SRC="$(find "$TMP_DIR/extract" -maxdepth 2 -name '*.app' -print -quit)"
else
    echo "Unsupported artifact type: $ARTIFACT (expected .dmg, .zip, or .app)" >&2
    exit 1
fi

if [[ -z "$APP_SRC" || ! -d "$APP_SRC" ]]; then
    echo "Could not find Daily Log.app in $ARTIFACT" >&2
    exit 1
fi

DEST="${INSTALL_DIR}/Daily Log.app"
echo "Installing Daily Log.app to ${INSTALL_DIR}..."
pkill -x "Daily Log" 2>/dev/null || true

if [[ -w "$INSTALL_DIR" ]]; then
    rm -rf "$DEST"
    ditto "$APP_SRC" "$DEST"
else
    echo "Administrator permission is needed to write to ${INSTALL_DIR}."
    sudo rm -rf "$DEST"
    sudo ditto "$APP_SRC" "$DEST"
    sudo chown -R "$(id -un):$(id -gn)" "$DEST"
fi

if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || true
    MOUNT_DIR=""
fi

# Clear Gatekeeper quarantine for unsigned/adhoc builds when requested or needed.
if [[ "$UNSIGNED" -eq 1 ]]; then
    xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
    echo "Cleared Gatekeeper quarantine (--unsigned)."
elif xattr -p com.apple.quarantine "$DEST" >/dev/null 2>&1; then
    if ! spctl --assess --type execute --verbose=2 "$DEST" >/dev/null 2>&1; then
        echo "Daily Log.app is not Developer ID signed and notarized, so Gatekeeper may block it."
        REPLY=""
        if [[ -r /dev/tty ]]; then
            printf "Remove the quarantine attribute so it can open? [y/N] "
            read -r REPLY < /dev/tty || REPLY=""
        fi
        case "$REPLY" in
            y|Y|yes|YES)
                xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
                echo "Cleared Gatekeeper quarantine."
                ;;
            *)
                echo "Quarantine left in place. To clear it later, run:"
                echo "  xattr -dr com.apple.quarantine \"$DEST\""
                ;;
        esac
    fi
fi

echo "Installed: $DEST"
if [[ "$OPEN_APP" -eq 1 ]]; then
    open "$DEST"
fi
