#!/bin/bash
# ================================================================================================
# aescans_setup.sh - one-time AESCANS environment setup
# ------------------------------------------------------------------------------------------------
# Persists the AESCANS environment variables so they survive restarts, for both interactive
# shells and desktop-launched applications:
#   AESCANS_HOME   base directory            default: $HOME/Sifos/AESCANS
#   AESCANS_SRC    aescans.tcl location      $AESCANS_HOME/src/aescans.tcl
#   AESCANS_DATA   default results path      $AESCANS_HOME/pvadata
#   PVA_SHELL      Sifos PVA TCL shell       $HOME/bin/PowerShell_TCL_5.sh
#
# usage:
#   ./aescans_setup.sh                 install with defaults
#   AESCANS_HOME=/opt/aescans ./aescans_setup.sh     install with a custom base
#   ./aescans_setup.sh --remove        uninstall (removes the managed blocks)
#
# Where it writes (idempotent - safe to re-run, replaces its own marked block only):
#   ~/.bashrc                : for terminal / SSH shells
#   ~/.config/environment.d/aescans.conf : for GNOME desktop-launched apps (systemd user env)
# ================================================================================================
set -e

AESCANS_HOME="${AESCANS_HOME:-$HOME/Sifos/AESCANS}"
AESCANS_SRC="${AESCANS_SRC:-$AESCANS_HOME/src/aescans.tcl}"
AESCANS_DATA="${AESCANS_DATA:-$AESCANS_HOME/pvadata}"
PVA_SHELL="${PVA_SHELL:-$HOME/bin/PowerShell_TCL_5.sh}"

BASHRC="$HOME/.bashrc"
ENVDIR="$HOME/.config/environment.d"
ENVFILE="$ENVDIR/aescans.conf"
MARK_BEGIN="# >>> AESCANS environment (managed by aescans_setup.sh) >>>"
MARK_END="# <<< AESCANS environment <<<"

remove_block() {
    # strip a previously installed block from ~/.bashrc
    if [ -f "$BASHRC" ] && grep -qF "$MARK_BEGIN" "$BASHRC"; then
        sed -i "\|$MARK_BEGIN|,\|$MARK_END|d" "$BASHRC"
    fi
}

if [ "$1" = "--remove" ]; then
    remove_block
    rm -f "$ENVFILE"
    echo "AESCANS environment removed from $BASHRC and $ENVFILE"
    echo "Open a new terminal (or log out/in) for it to take effect."
    exit 0
fi

# ---- sanity checks (warn, don't block - directories may be staged later) ----
[ -f "$AESCANS_SRC" ] || echo "WARNING: $AESCANS_SRC not found (install aescans.tcl there)"
[ -x "$PVA_SHELL" ]  || echo "WARNING: $PVA_SHELL not found or not executable"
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
case ":\$PATH:" in *":$AESCANS_HOME/src:"*) ;; *) export PATH="$AESCANS_HOME/src:\$PATH" ;; esac
$MARK_END
EOF

# ---- 2. systemd user environment : GNOME desktop launchers (the AESCANS icon) ----
mkdir -p "$ENVDIR"
cat > "$ENVFILE" << EOF
# AESCANS environment (managed by aescans_setup.sh)
AESCANS_HOME=$AESCANS_HOME
AESCANS_SRC=$AESCANS_SRC
AESCANS_DATA=$AESCANS_DATA
PVA_SHELL=$PVA_SHELL
EOF

echo "AESCANS environment installed:"
echo "  AESCANS_HOME = $AESCANS_HOME"
echo "  AESCANS_SRC  = $AESCANS_SRC"
echo "  AESCANS_DATA = $AESCANS_DATA"
echo "  PVA_SHELL    = $PVA_SHELL"
echo ""
echo "  written to : $BASHRC (terminals)"
echo "               $ENVFILE (desktop launchers)"
echo ""
echo "Takes effect in new terminals immediately (source ~/.bashrc for this one);"
echo "log out/in once for desktop-launched apps to pick it up."
