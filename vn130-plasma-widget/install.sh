#!/usr/bin/env bash
#
# Install VN130 Controller for the current user, replacing any existing copy,
# then restart Plasma so the new version is loaded.
#
# Usage: ./install.sh [--no-restart]

set -euo pipefail

readonly PACKAGE_ID="org.local.vn130connector"
readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly QML_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/plasmashell/qmlcache"

restart=true
for arg in "$@"; do
    case "$arg" in
        --no-restart) restart=false ;;
        -h | --help)
            sed -n '3,6p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown option: $arg (try --help)" >&2
            exit 1
            ;;
    esac
done

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

command -v kpackagetool6 >/dev/null 2>&1 \
    || fail "kpackagetool6 was not found. Install the KDE Plasma 6 tools (package: kpackage)."

version="$(grep -oP '"Version":\s*"\K[^"]+' "$SCRIPT_DIR/metadata.json" || echo unknown)"

# Remove the old copy entirely (rather than --upgrade) so files deleted from
# the source tree cannot linger in the installed package.
if kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -Fxq "$PACKAGE_ID"; then
    info "Removing the installed VN130 Controller…"
    kpackagetool6 --type Plasma/Applet --remove "$PACKAGE_ID" >/dev/null
fi

info "Installing VN130 Controller $version…"
kpackagetool6 --type Plasma/Applet --install "$SCRIPT_DIR" >/dev/null

# Plasma caches compiled QML; drop it so the new files are actually used.
if [[ -d "$QML_CACHE" ]]; then
    rm -rf -- "$QML_CACHE"
fi

if ! $restart; then
    info "Installed. Restart Plasma to load it: systemctl --user restart plasma-plasmashell"
    exit 0
fi

info "Restarting Plasma…"
if systemctl --user is-active --quiet plasma-plasmashell.service; then
    systemctl --user restart plasma-plasmashell.service
elif command -v kquitapp6 >/dev/null 2>&1 && command -v kstart >/dev/null 2>&1; then
    kquitapp6 plasmashell >/dev/null 2>&1 || true
    kstart plasmashell >/dev/null 2>&1
else
    info "Could not restart Plasma automatically; sign out and back in."
    exit 0
fi

cat <<'EOF'

Done. VN130 Controller is installed and Plasma has been restarted.

First install? Show it in the tray:
  Right-click the system tray → Configure System Tray… → Entries →
  VN130 Controller → Always shown.
EOF
