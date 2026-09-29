#!/bin/bash
# ================================================================================================
# aescans_setup.sh - one-time AESCANS environment + desktop launcher setup
# ------------------------------------------------------------------------------------------------
# 1. Persists the AESCANS environment variables so they survive restarts, for both interactive
#    shells and desktop-launched applications:
#      AESCANS_HOME   base directory            default: $HOME/Sifos/AESCANS
#      AESCANS_SRC    aescans.tcl location      $AESCANS_HOME/src/aescans.tcl
#      AESCANS_DATA   default results path      $AESCANS_HOME/pvadata
#      PVA_SHELL      Sifos PVA TCL shell       $HOME/bin/PowerShell_TCL_5.sh
#
# 2. Creates desktop icons (app-menu entries + icons on the Desktop):
#      PVA Interactive   ~/bin/PVA_Interactive_5.sh        Sifos graphical panel
#      PVA Console       ~/bin/PowerShell_TCL_5.sh         PVA Tcl shell (= $PVA_SHELL)
#      AESCANS v0.8x     src/aescans_console.sh -g         current aescans.tcl; label shows its real
#                                                          rev (read from AESCANS_SCRIPT_REV)
#      AESCANS v0.72     src/AESCANS_072.sh                legacy release, launched by its own
#                                                          expect-based wrapper (pre-dates -g/argv)
#
# Everything AESCANS-related lives in ONE directory, $AESCANS_HOME/src :
#      aescans.tcl  aescans_console.sh  aescans_setup.sh  aescans_install.sh
#      board_test_criteria.tcl  cable_test_criteria.tcl
#      AESCANS_0.72_aescans.tcl  AESCANS_072.sh  AESCANS_072.exp        (the v0.72 set)
# Icons come from $AESCANS_HOME/images (aescans_icon_v08x_256.png, aescans_icon_v072_256.png).
#
# usage:
#   ./aescans_setup.sh                 install with defaults
#   AESCANS_HOME=/opt/aescans ./aescans_setup.sh     install with a custom base
#   ./aescans_setup.sh --remove        uninstall (removes the managed blocks and launchers)
#
# Where it writes (idempotent - safe to re-run, replaces only its own marked blocks/files):
#   ~/.bashrc                              : for terminal / SSH shells
#   ~/.config/environment.d/aescans.conf   : for GNOME desktop-launched apps (systemd user env)
#   ~/.local/share/applications/           : launcher entries (app menu / search)
#   ~/Desktop/                             : desktop icons (marked trusted so they launch on click)
# ================================================================================================
set -e

AESCANS_HOME="${AESCANS_HOME:-$HOME/Sifos/AESCANS}"
AESCANS_SRC="${AESCANS_SRC:-$AESCANS_HOME/src/aescans.tcl}"
AESCANS_DATA="${AESCANS_DATA:-$AESCANS_HOME/pvadata}"
PVA_SHELL="${PVA_SHELL:-$HOME/bin/PowerShell_TCL_5.sh}"

SRCDIR="$AESCANS_HOME/src"
IMAGES_DIR="${IMAGES_DIR:-$AESCANS_HOME/images}"

# ---- desktop launcher targets (all AESCANS files in src/) ----
PVA_INTERACTIVE="${PVA_INTERACTIVE:-$HOME/bin/PVA_Interactive_5.sh}"
PVA_CONSOLE="${PVA_CONSOLE:-$PVA_SHELL}"
AESCANS_LAUNCHER="$SRCDIR/aescans_console.sh"          # current release, GUI mode
AESCANS_072_TCL="$SRCDIR/AESCANS_0.72_aescans.tcl"
AESCANS_072_LAUNCHER="$SRCDIR/AESCANS_072.sh"
AESCANS_072_EXP="$SRCDIR/AESCANS_072.exp"

# ---- icons ----
AESCANS_08X_ICON="$IMAGES_DIR/aescans_icon_v08x_256.png"
AESCANS_072_ICON="$IMAGES_DIR/aescans_icon_v072_256.png"
PVA_ICON="${PVA_ICON:-$HOME/Sifos/PSA3000/pva_icon.png}"       # converted from the Sifos .ico
[ -f "$PVA_ICON" ] || PVA_ICON="$IMAGES_DIR/pva3002.png"        # else the PVA-3002 photo

BASHRC="$HOME/.bashrc"
ENVDIR="$HOME/.config/environment.d"
ENVFILE="$ENVDIR/aescans.conf"
APPDIR="$HOME/.local/share/applications"
DESKDIR="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
[ -n "$DESKDIR" ] || DESKDIR="$HOME/Desktop"
MARK_BEGIN="# >>> AESCANS environment (managed by aescans_setup.sh) >>>"
MARK_END="# <<< AESCANS environment <<<"

# launcher ids (file stems) - also used by --remove
LAUNCHER_IDS="pva-interactive pva-console aescans-v08x aescans-v072"
# superseded launchers: hand-built ones from earlier setups, and the ids the first setup
# version used (aescans-v0.84 / aescans-v0.72) before the labels became rev-driven
LEGACY_IDS="aescans sifos-pva aescans-v0.84 aescans-v0.72"

remove_block() {
    # strip a previously installed block from ~/.bashrc
    if [ -f "$BASHRC" ] && grep -qF "$MARK_BEGIN" "$BASHRC"; then
        sed -i "\|$MARK_BEGIN|,\|$MARK_END|d" "$BASHRC"
    fi
}

remove_launchers() {
    local id
    for id in $LAUNCHER_IDS $LEGACY_IDS; do
        rm -f "$APPDIR/$id.desktop" "$DESKDIR/$id.desktop"
    done
}

if [ "$1" = "--remove" ]; then
    remove_block
    rm -f "$ENVFILE"
    remove_launchers
    echo "AESCANS environment removed from $BASHRC and $ENVFILE"
    echo "Desktop launchers removed from $APPDIR and $DESKDIR"
    echo "Open a new terminal (or log out/in) for it to take effect."
    exit 0
fi

# ---- sanity checks (warn, don't block - files may be staged later) ----
[ -f "$AESCANS_SRC" ]          || echo "WARNING: $AESCANS_SRC not found (install aescans.tcl there)"
[ -x "$PVA_SHELL" ]            || echo "WARNING: $PVA_SHELL not found or not executable"
[ -x "$AESCANS_LAUNCHER" ]     || echo "WARNING: $AESCANS_LAUNCHER not found or not executable (chmod +x it)"
[ -x "$PVA_INTERACTIVE" ]      || echo "WARNING: $PVA_INTERACTIVE not found (set PVA_INTERACTIVE=/path and re-run)"
[ -f "$AESCANS_072_TCL" ]      || echo "WARNING: $AESCANS_072_TCL not found (stage the v0.72 tcl there)"
[ -x "$AESCANS_072_LAUNCHER" ] || echo "WARNING: $AESCANS_072_LAUNCHER not found or not executable (chmod +x it)"
[ -x "$AESCANS_072_EXP" ]      || echo "WARNING: $AESCANS_072_EXP not found or not executable (chmod +x it)"
command -v expect >/dev/null 2>&1         || echo "WARNING: 'expect' not installed - the AESCANS_072 launcher needs it (sudo apt install -y expect)"
command -v gnome-terminal >/dev/null 2>&1  || echo "WARNING: gnome-terminal not installed - AESCANS_072.sh needs it (sudo apt install -y gnome-terminal)"
for f in "$AESCANS_LAUNCHER" "$AESCANS_072_LAUNCHER" "$AESCANS_072_EXP"; do
    # downloads sometimes arrive with Windows line endings; a \r on the shebang breaks execve
    if [ -f "$f" ] && grep -q $'\r' "$f"; then
        sed -i 's/\r$//' "$f" && echo "NOTE: stripped Windows line endings from $f"
    fi
done
[ -f "$PVA_ICON" ]             || echo "WARNING: no PVA icon found (pva_icon.png or images/pva3002.png) - theme icon is used"
[ -f "$AESCANS_08X_ICON" ]     || echo "WARNING: $AESCANS_08X_ICON not found - theme icon is used"
[ -f "$AESCANS_072_ICON" ]     || echo "WARNING: $AESCANS_072_ICON not found - theme icon is used"
mkdir -p "$AESCANS_DATA"

# ---- 1. ~/.bashrc block : interactive terminals and SSH sessions ----
remove_block
cat >> "$BASHRC" << EOF
$MARK_BEGIN
export AESCANS_HOME="$AESCANS_HOME"
export AESCANS_SRC="$AESCANS_SRC"
export AESCANS_DATA="$AESCANS_DATA"
export PVA_SHELL="$PVA_SHELL"
# AESCANS scripts live in the src directory
case ":\$PATH:" in *":$SRCDIR:"*) ;; *) export PATH="$SRCDIR:\$PATH" ;; esac
$MARK_END
EOF

# ---- 2. systemd user environment : GNOME desktop launchers ----
mkdir -p "$ENVDIR"
cat > "$ENVFILE" << EOF
# AESCANS environment (managed by aescans_setup.sh)
AESCANS_HOME=$AESCANS_HOME
AESCANS_SRC=$AESCANS_SRC
AESCANS_DATA=$AESCANS_DATA
PVA_SHELL=$PVA_SHELL
EOF

# ---- 3. desktop launchers ----
# tcl_rev <file> : the release number from 'set AESCANS_SCRIPT_REV x.yz' (or '?' if unreadable)
tcl_rev() {
    local r
    r=$(grep -m1 '^set AESCANS_SCRIPT_REV' "$1" 2>/dev/null | awk '{print $3}' | tr -d '\r')
    echo "${r:-?}"
}
REV_08X=$(tcl_rev "$AESCANS_SRC")
REV_072=$(tcl_rev "$AESCANS_072_TCL")

# a launcher script that opens its own gnome-terminal must NOT also get Terminal=true
# (that gives a second, instantly-closing window); detect from its contents
term_flag() {
    if [ -f "$1" ] && grep -q 'gnome-terminal\|x-terminal-emulator' "$1"; then echo false; else echo true; fi
}

pick_icon() { if [ -f "$1" ]; then echo "$1"; else echo "$2"; fi; }

# make_launcher <id> <Name> <Comment> <Exec line> <Icon> <Terminal true|false>
make_launcher() {
    local id="$1" name="$2" comment="$3" execline="$4" icon="$5" term="$6"
    local f="$APPDIR/$id.desktop"
    mkdir -p "$APPDIR"
    cat > "$f" << EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=$name
Comment=$comment
Exec=$execline
Icon=$icon
Terminal=$term
Categories=Development;Electronics;
X-AESCANS-Managed=true
EOF
    chmod +x "$f"
    if [ -d "$DESKDIR" ]; then
        cp -f "$f" "$DESKDIR/$id.desktop"
        chmod +x "$DESKDIR/$id.desktop"
        # GNOME: mark trusted so the icon launches on double-click instead of showing "untrusted"
        gio set "$DESKDIR/$id.desktop" metadata::trusted true 2>/dev/null || true
    fi
}

# drop the hand-built launchers from earlier setups so only the managed set remains
for id in $LEGACY_IDS; do rm -f "$APPDIR/$id.desktop" "$DESKDIR/$id.desktop"; done

# A stale ~/.tclshrc left by a crashed shell has blocked these launchers before - clear it first.
make_launcher "pva-interactive" "PVA Interactive" \
    "Sifos PVA-3002 graphical panel" \
    "bash -c \"rm -f $HOME/.tclshrc; exec $PVA_INTERACTIVE\"" \
    "$(pick_icon "$PVA_ICON" applications-electronics)" false

make_launcher "pva-console" "PVA Console" \
    "Sifos PVA Tcl console shell (PowerShell_TCL)" \
    "bash -c \"rm -f $HOME/.tclshrc; exec $PVA_CONSOLE\"" \
    "$(pick_icon "$PVA_ICON" utilities-terminal)" true

# current release: the console wrapper in GUI mode (demo mode when no instrument); it clears
# ~/.tclshrc itself and resolves AESCANS_SRC from environment.d
make_launcher "aescans-v08x" "AESCANS v$REV_08X" \
    "Apptronik EtherCAT Sifos Cable And Network Scan - release $REV_08X" \
    "$AESCANS_LAUNCHER -g" \
    "$(pick_icon "$AESCANS_08X_ICON" applications-engineering)" true

# v0.72 pre-dates console mode / argv handling, so it is launched by its own wrapper
# (AESCANS_072.sh -> AESCANS_072.exp -> PVA shell, auto-sources AESCANS_0.72_aescans.tcl)
make_launcher "aescans-v072" "AESCANS v$REV_072" \
    "Apptronik EtherCAT Sifos Cable And Network Scan - release $REV_072 (legacy)" \
    "$AESCANS_072_LAUNCHER" \
    "$(pick_icon "$AESCANS_072_ICON" applications-engineering)" "$(term_flag "$AESCANS_072_LAUNCHER")"

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPDIR" 2>/dev/null || true
# GNOME caches desktop-icon thumbnails; touch forces a re-read after an icon change
touch "$DESKDIR"/*.desktop 2>/dev/null || true

echo "AESCANS environment installed:"
echo "  AESCANS_HOME = $AESCANS_HOME"
echo "  AESCANS_SRC  = $AESCANS_SRC"
echo "  AESCANS_DATA = $AESCANS_DATA"
echo "  PVA_SHELL    = $PVA_SHELL"
echo ""
echo "  written to : $BASHRC (terminals)"
echo "               $ENVFILE (desktop launchers)"
echo ""
echo "Desktop launchers created (app menu: $APPDIR, icons: $DESKDIR):"
echo "  PVA Interactive   -> $PVA_INTERACTIVE"
echo "  PVA Console       -> $PVA_CONSOLE"
echo "  AESCANS v$REV_08X     -> $AESCANS_LAUNCHER -g   ($AESCANS_SRC)"
echo "  AESCANS v$REV_072     -> $AESCANS_072_LAUNCHER   ($AESCANS_072_TCL)"
echo ""
echo "Takes effect in new terminals immediately (source ~/.bashrc for this one);"
echo "log out/in once for desktop-launched apps to pick it up."
echo "If an icon shows a 'not trusted' badge: right-click it > Allow Launching."
