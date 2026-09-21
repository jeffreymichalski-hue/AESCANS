#!/bin/bash
# ================================================================================================
# aescans_install.sh - install / update AESCANS on a Sifos workstation (AL-0427, AL-0495, ...)
# ------------------------------------------------------------------------------------------------
# Run from the directory holding the AESCANS files (normally ~/Sifos/AESCANS/src, or wherever
# they were copied / pulled to). Idempotent - safe to re-run after every new revision.
#
#   cd ~/Sifos/AESCANS/src && ./aescans_install.sh
#   bash ~/Downloads/aescans_install.sh          # installs from ~/Downloads into ~/Sifos/AESCANS
#
# What it does:
#   1. copies aescans.tcl, aescans_console.sh, aescans_setup.sh, aescans_install.sh into
#      $AESCANS_HOME/src (skipped when already running from there) and sets execute bits
#   2. runs aescans_setup.sh  (env vars in ~/.bashrc + ~/.config/environment.d, PATH)
#   3. writes aescans.desktop (Exec = aescans_console.sh -g, Terminal=true) to
#      ~/.local/share/applications and ~/Desktop; retires any old ~/bin/AESCANS.sh launcher
#   4. verifies with aescans_console.sh -v
# ================================================================================================
set -e

AESCANS_HOME="${AESCANS_HOME:-$HOME/Sifos/AESCANS}"
SRC_DIR="$AESCANS_HOME/src"
IMG_DIR="$AESCANS_HOME/images"
PVA_SHELL="${PVA_SHELL:-$HOME/bin/PowerShell_TCL_5.sh}"
FILES="aescans.tcl aescans_console.sh aescans_setup.sh aescans_install.sh"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "AESCANS install : source $HERE  ->  $SRC_DIR"

# ---- 0. preflight ----
[ -x "$PVA_SHELL" ] || { echo "ERROR: Sifos PVA shell not found: $PVA_SHELL (install the Sifos stack first)"; exit 2; }
for f in aescans.tcl aescans_console.sh aescans_setup.sh; do
    [ -f "$HERE/$f" ] || { echo "ERROR: $f missing in $HERE"; exit 2; }
done

# ---- 1. stage files ----
mkdir -p "$SRC_DIR" "$HOME/.local/share/applications"
if [ "$HERE" != "$SRC_DIR" ]; then
    for f in $FILES; do
        [ -f "$HERE/$f" ] && cp "$HERE/$f" "$SRC_DIR/"
    done
fi
chmod +x "$SRC_DIR"/aescans_console.sh "$SRC_DIR"/aescans_setup.sh "$SRC_DIR"/aescans_install.sh 2>/dev/null || true
REV=$(grep -m1 "set AESCANS_SCRIPT_REV" "$SRC_DIR/aescans.tcl" | tr -d '\r' | awk '{print $3}')
echo "  staged aescans.tcl Rev $REV + scripts"

# ---- 2. environment ----
AESCANS_HOME="$AESCANS_HOME" PVA_SHELL="$PVA_SHELL" "$SRC_DIR/aescans_setup.sh" | sed 's/^/  /'

# ---- 3. desktop entry : runs the console wrapper in GUI mode inside a terminal window ----
ICON="$IMG_DIR/aescans_icon_256.png"
[ -f "$ICON" ] || { ICON="utilities-terminal"; echo "  WARNING: $IMG_DIR/aescans_icon_256.png not found - using a stock icon"; }
DESKTOP="$HOME/.local/share/applications/aescans.desktop"
cat > "$DESKTOP" << EOF
[Desktop Entry]
Type=Application
Name=AESCANS
Comment=Apptronik EtherCAT Sifos Cable And Network Scan (Rev $REV)
Exec=$SRC_DIR/aescans_console.sh -g
Icon=$ICON
Terminal=true
Categories=Utility;Development;
EOF
if [ -d "$HOME/Desktop" ]; then
    cp "$DESKTOP" "$HOME/Desktop/aescans.desktop"
    chmod +x "$HOME/Desktop/aescans.desktop"
    gio set "$HOME/Desktop/aescans.desktop" metadata::trusted true 2>/dev/null || true
fi
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
for old in "$HOME/bin/AESCANS.sh" "$HOME/bin/AESCANS_auto.exp"; do
    [ -f "$old" ] && mv -f "$old" "$old.retired" && echo "  retired $old -> $old.retired"
done
echo "  wrote aescans.desktop (applications menu + Desktop)"

# ---- 4. verify ----
echo ""
echo -n "  verify : "
if OUT=$("$SRC_DIR/aescans_console.sh" -v 2>/dev/null); then
    echo "$OUT"
else
    echo "FAILED - run: $SRC_DIR/aescans_console.sh -v -d"
    exit 1
fi
echo ""
echo "Done. Open a new terminal (or 'source ~/.bashrc') for PATH; log out/in once for the icon"
echo "to pick up the environment. Right-click the Desktop icon -> Allow Launching if GNOME asks."
