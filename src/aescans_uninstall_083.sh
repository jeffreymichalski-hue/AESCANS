#!/bin/bash
# ================================================================================================
# aescans_uninstall_083.sh - return a laptop to its pre-AESCANS state by reversing every step
#                            of aescans_install_0.83.sh (Sifos PSA/PVA stack, AESCANS launchers,
#                            instrument network profile, power settings, local Tcl/Tk/BWidget).
# ------------------------------------------------------------------------------------------------
# Run from the AESCANS repo (normally ~/Sifos/AESCANS/src):
#
#     ./aescans_uninstall_083.sh                 remove everything the installer added (safe set)
#     ./aescans_uninstall_083.sh --check         report what WOULD be removed, change nothing
#     ./aescans_uninstall_083.sh --purge-apt     also remove the apt packages the installer added
#     ./aescans_uninstall_083.sh --purge-data    also delete scan results ($REPO/pvadata)
#     ./aescans_uninstall_083.sh --purge-repo    also delete the git clone itself ($REPO)
#     ./aescans_uninstall_083.sh --all           = --purge-apt --purge-data --purge-repo
#     ./aescans_uninstall_083.sh --yes           no confirmation prompt
#
# What is removed by default (reverse of installer steps 14 -> 1):
#   14  sleep/suspend targets unmasked, GNOME idle-delay and screen lock reset to defaults
#   12  NetworkManager profile 'sifos-psa' deleted (ONLY that profile - any pre-existing profile
#       on the 192.168.221.x subnet, e.g. on AL-0427/AL-0495, is left alone and reported)
#   11  AESCANS environment + desktop launchers (aescans_setup.sh --remove, with a manual fallback)
#   10  (pva_meters.ui.tbc patch goes away with the Sifos stack)
#    9  /usr/lib64/libplpa.so.0 and /etc/ld.so.conf.d/sifos.conf removed, ldconfig re-run
#    8  Sifos stack: /usr/local/Sifos, ~/Sifos/PSA3000, the four ~/bin launchers, de-installer,
#       ~/chk.tcl, ~/tcl_version.txt, ~/.tclshrc
#    7  (nothing to undo - chmod on a file removed in 8)
#    6  /usr/local ownership/permissions restored to root:root 0755
#    5  /usr/local/lib/bwidget1.9.14 removed
#  4,3  Tcl/Tk 8.6.9 built into /usr/local removed (ONLY if a /usr/local/bin/tclsh8.6 exists -
#       a distro Tcl/Tk in /usr/bin is never touched here; see --purge-apt)
#    1  Sifos installer files removed from ~/bin (~/bin and ~/Sifos deleted only if left empty)
#
# What is NOT removed unless asked:
#   --purge-apt   expect tk8.6 tk8.6-dev tcl8.6-dev libx11-dev libxft-dev libxss-dev zlib1g-dev
#                 (never gnome-terminal, git, build-essential, xdg-user-dirs - too likely to be
#                 relied on by other things; apt autoremove is suggested, not run)
#   --purge-data  $REPO/pvadata (every scan result on this laptop - make sure SPINE has them)
#   --purge-repo  $REPO (the git clone, including this script and install_reports/)
#
# Report: $REPO/install_reports/uninstall_<host>_<date>.txt  (or $HOME if the repo is purged)
# ================================================================================================

UNINSTALLER_REV="0.83"
AESCANS_DESC="AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan"
AUTHOR_NAME="Jeff Michalski, Senior Robotics System Engineer, Apptronik"
AUTHOR_CONTACT="jeffreymichalski@apptronik.com   512-743-3271"

# ---- locations (must match aescans_install_0.83.sh) ----------------------------------------------
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${AESCANS_HOME:-$(cd "$HERE/.." && pwd)}"
SRC_DIR="$REPO/src"
DATA_DIR="${AESCANS_DATA:-$REPO/pvadata}"
USER="${USER:-$(id -un)}"
BIN_DIR="$HOME/bin"
PSA_INSTALLER="psa_installer_5.sh"
PSA_ARCHIVE="Sifos_PSA_Archive_5_4_06.tar"
SIFOS_ROOT="/usr/local/Sifos"
SIFOS_HOME_DIR="$HOME/Sifos/PSA3000"
SIFOS_BIN_FILES="PowerShell_TCL_5.sh PowerShell_WISH_5.sh PSA_Interactive_5.sh PVA_Interactive_5.sh psa_deinstaller_5.sh $PSA_INSTALLER $PSA_ARCHIVE"
SIFOS_HOME_FILES="$HOME/chk.tcl $HOME/tcl_version.txt $HOME/.tclshrc"
TCL_VER="8.6.9"
BWIDGET_VER="1.9.14"
APT_PURGE="expect tk8.6 tk8.6-dev tcl8.6-dev libx11-dev libxft-dev libxss-dev zlib1g-dev"
SIFOS_INSTRUMENT_IP="${SIFOS_INSTRUMENT_IP:-192.168.221.105}"
NM_PROFILE="sifos-psa"
LAUNCHER_IDS="pva-interactive pva-console aescans-v08x aescans-v072 aescans sifos-pva aescans-v0.84 aescans-v0.72"

# ---- options ------------------------------------------------------------------------------------
CHECK_ONLY=0; PURGE_APT=0; PURGE_DATA=0; PURGE_REPO=0; YES=0
for a in "$@"; do case "$a" in
    --check) CHECK_ONLY=1;; --purge-apt) PURGE_APT=1;; --purge-data) PURGE_DATA=1;;
    --purge-repo) PURGE_REPO=1;; --all) PURGE_APT=1; PURGE_DATA=1; PURGE_REPO=1;; --yes|-y) YES=1;;
    -h|--help) sed -n '2,45p' "$0"; exit 0;;
    *) echo "unknown option: $a (try --help)"; exit 2;;
esac; done

# ---- run state ----------------------------------------------------------------------------------
RUN_DIR="$(mktemp -d /tmp/aescans_uninstall.XXXXXX)"; LOG_FILE="$RUN_DIR/uninstall.log"; : > "$LOG_FILE"
if [ "$PURGE_REPO" = 1 ]; then REPORT_DIR="$HOME"; else REPORT_DIR="$REPO/install_reports"; fi
REPORT_FILE="$REPORT_DIR/uninstall_$(hostname)_$(date +%Y%m%d_%H%M%S).txt"
FAILS=0; WARNS=0; LINES=()
G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; N=$'\e[0m'

log() { echo "$(date +%H:%M:%S) $*" >> "$LOG_FILE"; }
run() { log "\$ $*"; [ "$CHECK_ONLY" = 1 ] && return 0; "$@" >> "$LOG_FILE" 2>&1; }
# step <n> <label> <chk-fn> <do-fn> [warn-only]
#   chk returns 0 when the item is ALREADY gone (nothing to do), 1 when something is present to remove.
step() {
    local n="$1" label="$2" chk="$3" do="$4" warn="${5:-0}" DETAIL="" st
    if "$chk"; then
        st="clean"; printf "  ${G}✔${N} %2d. %s  (%s)\n" "$n" "$label" "${DETAIL:-already gone}"
    elif [ "$CHECK_ONLY" = 1 ]; then
        st="present"; printf "  ${Y}●${N} %2d. %s  (would remove: %s)\n" "$n" "$label" "$DETAIL"
    else
        printf "  ●  %2d. %s ...\n" "$n" "$label"
        local found="$DETAIL"; DETAIL=""
        if "$do" && "$chk"; then
            st="removed"; printf "  ${G}✔${N} %2d. %s  (removed: %s)\n" "$n" "$label" "$found"
        elif [ "$warn" = 1 ]; then
            st="warn"; WARNS=$((WARNS+1)); printf "  ${Y}⚠${N} %2d. %s  (%s)\n" "$n" "$label" "${DETAIL:-still present: $found}"
        else
            st="fail"; FAILS=$((FAILS+1)); printf "  ${R}✘${N} %2d. %s  (%s)\n" "$n" "$label" "${DETAIL:-still present: $found}"
        fi
    fi
    LINES+=("[$st] $n. $label  ${DETAIL:-$found}")
}
need_sudo() { [ "$CHECK_ONLY" = 1 ] && return 0; sudo -v || { echo "sudo is required"; exit 2; }
              ( while true; do sudo -n true; sleep 50; done ) 2>/dev/null & SUDO_KEEPALIVE=$!; }
present() { local p; for p in "$@"; do [ -e "$p" ] && echo "$p"; done; }   # lists which of the paths exist

# =================================================================================================
#  STEPS (reverse order of the installer)
# =================================================================================================

# 14 --- sleep / lock -----------------------------------------------------------------------------------
chk_sleep() {
    local m; m=$(systemctl is-enabled sleep.target 2>/dev/null)
    [ "$m" != masked ] && [ "$(gsettings get org.gnome.desktop.session idle-delay 2>/dev/null)" != "uint32 0" ] \
        && { DETAIL="sleep.target $m, idle-delay default"; return 0; }
    DETAIL="sleep.target ${m:-?}, idle-delay $(gsettings get org.gnome.desktop.session idle-delay 2>/dev/null)"; return 1
}
do_sleep() {
    run sudo systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target
    run gsettings reset org.gnome.desktop.session idle-delay
    run gsettings reset org.gnome.desktop.screensaver lock-enabled
}

# 12 --- NetworkManager profile ------------------------------------------------------------------------
chk_ip() {
    command -v nmcli >/dev/null || { DETAIL="nmcli not available"; return 0; }
    if nmcli con show "$NM_PROFILE" >/dev/null 2>&1; then
        DETAIL="profile '$NM_PROFILE' $(nmcli -g ipv4.addresses con show "$NM_PROFILE" 2>/dev/null | tr -d '\n')"; return 1
    fi
    # report, but do not touch, other profiles on the instrument subnet
    local subnet n a other=""; subnet=$(echo "$SIFOS_INSTRUMENT_IP" | cut -d. -f1-3)
    for n in $(nmcli -g NAME con show 2>/dev/null); do
        a=$(nmcli -g ipv4.addresses con show "$n" 2>/dev/null)
        case "$a" in "$subnet".*) other="$other '$n'($a)";; esac
    done
    DETAIL="no '$NM_PROFILE' profile${other:+; left pre-existing:$other}"; return 0
}
do_ip() { run sudo nmcli con down "$NM_PROFILE"; run sudo nmcli con delete "$NM_PROFILE"; }

# 11 --- AESCANS environment + launchers ----------------------------------------------------------------
chk_aescans() {
    local f id p=""
    for id in $LAUNCHER_IDS; do
        p="$p"$'\n'"$(present "$HOME/.local/share/applications/$id.desktop" "$HOME/Desktop/$id.desktop")"; done
    p="$p"$'\n'"$(present "$HOME/.config/environment.d/aescans.conf")"
    grep -qF '>>> AESCANS environment' "$HOME/.bashrc" 2>/dev/null && p="$p ~/.bashrc-block"
    [ -z "$p" ] && { DETAIL="no launchers, environment.d or ~/.bashrc block"; return 0; }
    DETAIL="$(echo $p | tr '\n' ' ')"; return 1
}
do_aescans() {
    if [ -x "$SRC_DIR/aescans_setup.sh" ]; then
        run env AESCANS_HOME="$REPO" "$SRC_DIR/aescans_setup.sh" --remove
    fi
    # manual fallback / cleanup of anything setup --remove did not know about
    local id d
    for id in $LAUNCHER_IDS; do
        for d in "$HOME/.local/share/applications" "$HOME/Desktop" "$(xdg-user-dir DESKTOP 2>/dev/null)"; do
            [ -n "$d" ] && run rm -f "$d/$id.desktop"; done; done
    run rm -f "$HOME/.config/environment.d/aescans.conf"
    if grep -qF '>>> AESCANS environment' "$HOME/.bashrc" 2>/dev/null; then
        run sed -i '\|# >>> AESCANS environment (managed by aescans_setup.sh) >>>|,\|# <<< AESCANS environment <<<|d' "$HOME/.bashrc"
    fi
    command -v update-desktop-database >/dev/null 2>&1 && run update-desktop-database "$HOME/.local/share/applications"
    return 0
}

# 9 ---- libplpa.so.0 -----------------------------------------------------------------------------------
chk_plpa() {
    local p; p=$(present /usr/lib64/libplpa.so.0 /etc/ld.so.conf.d/sifos.conf)
    [ -z "$p" ] && { DETAIL="no libplpa.so.0 in /usr/lib64"; return 0; }
    DETAIL="$(echo $p | tr '\n' ' ')"; return 1
}
do_plpa() {
    run sudo rm -f /usr/lib64/libplpa.so.0 /etc/ld.so.conf.d/sifos.conf
    [ -d /usr/lib64 ] && [ -z "$(ls -A /usr/lib64 2>/dev/null)" ] && run sudo rmdir /usr/lib64
    run sudo ldconfig
}

# 8 ---- Sifos PSA/PVA stack ----------------------------------------------------------------------------
chk_sifos() {
    local f p=""; p="$(present "$SIFOS_ROOT" "$SIFOS_HOME_DIR" $SIFOS_HOME_FILES)"
    for f in $SIFOS_BIN_FILES; do p="$p"$'\n'"$(present "$BIN_DIR/$f")"; done
    [ -z "$p" ] && { DETAIL="no Sifos stack, launchers or rc files"; return 0; }
    DETAIL="$(echo $p | tr '\n' ' ')"; return 1
}
do_sifos() {
    local f
    [ -n "$SIFOS_ROOT" ] && [ "$SIFOS_ROOT" != "/" ] && run sudo rm -rf "$SIFOS_ROOT"
    [ -n "$SIFOS_HOME_DIR" ] && run rm -rf "$SIFOS_HOME_DIR"
    for f in $SIFOS_BIN_FILES; do run rm -f "$BIN_DIR/$f"; done
    run rm -f $SIFOS_HOME_FILES
    # the Sifos installer chmod 777'd these; remove only if nothing else lives there
    for f in "$HOME/Sifos" "$BIN_DIR"; do
        [ -d "$f" ] && [ -z "$(ls -A "$f" 2>/dev/null)" ] && run rmdir "$f"; done
    return 0
}

# 6 ---- /usr/local ownership ---------------------------------------------------------------------------
chk_perms() {
    local m; m=$(stat -c '%U:%G %a' /usr/local 2>/dev/null)
    [ "$m" = "root:root 755" ] && { DETAIL="/usr/local $m"; return 0; }
    DETAIL="/usr/local is $m (want root:root 755)"; return 1
}
do_perms() { run sudo chown root:root /usr/local; run sudo chmod 755 /usr/local; }

# 5 ---- BWidget --------------------------------------------------------------------------------------------
chk_bwidget() { [ -d "/usr/local/lib/bwidget${BWIDGET_VER}" ] && { DETAIL="/usr/local/lib/bwidget${BWIDGET_VER}"; return 1; }
                DETAIL="no /usr/local/lib/bwidget*"; return 0; }
do_bwidget()  { run sudo rm -rf "/usr/local/lib/bwidget${BWIDGET_VER}"; }

# 4,3 -- Tcl/Tk built into /usr/local -----------------------------------------------------------------------
# Only a source build (installer steps 3/4 on laptops with no distro Tcl) lands here. A distro
# Tcl/Tk in /usr/bin is left for --purge-apt, since other packages may depend on it.
LOCAL_TCLTK="/usr/local/bin/tclsh8.6 /usr/local/bin/wish8.6 /usr/local/bin/tclsh /usr/local/bin/wish
/usr/local/lib/libtcl8.6.so /usr/local/lib/libtk8.6.so /usr/local/lib/libtclstub8.6.a /usr/local/lib/libtkstub8.6.a
/usr/local/lib/tclConfig.sh /usr/local/lib/tkConfig.sh /usr/local/lib/tclooConfig.sh
/usr/local/lib/tcl8.6 /usr/local/lib/tk8.6 /usr/local/lib/tcl8 /usr/local/lib/tdbc1.1.0 /usr/local/lib/itcl4.1.1
/usr/local/lib/sqlite3.25.3 /usr/local/lib/thread2.8.4 /usr/local/lib/tdbcmysql1.1.0 /usr/local/lib/tdbcodbc1.1.0
/usr/local/lib/tdbcpostgres1.1.0 /usr/local/lib/tdbcsqlite3-1.1.0
/usr/local/lib/pkgconfig/tcl.pc /usr/local/lib/pkgconfig/tk.pc
/usr/local/include/tcl.h /usr/local/include/tclDecls.h /usr/local/include/tclPlatDecls.h /usr/local/include/tclOO.h
/usr/local/include/tclOODecls.h /usr/local/include/tclTomMath.h /usr/local/include/tclTomMathDecls.h
/usr/local/include/tk.h /usr/local/include/tkDecls.h /usr/local/include/tkPlatDecls.h /usr/local/include/tdbc.h
/usr/local/include/tdbcDecls.h /usr/local/include/tdbcInt.h /usr/local/include/itcl.h /usr/local/include/itclDecls.h
/usr/local/include/itcl2TclOO.h /usr/local/include/itclInt.h /usr/local/include/itclIntDecls.h /usr/local/include/itclMigrate2TclCore.h
/usr/local/include/itclTclIntStubsFcn.h /usr/local/include/mysqlStubs.h /usr/local/include/odbcStubs.h /usr/local/include/pqStubs.h
/usr/local/include/fakemysql.h /usr/local/include/fakepq.h /usr/local/include/fakesql.h /usr/local/include/tclThread.h"
chk_tcltk() {
    local p; p=$(present $LOCAL_TCLTK)
    [ -z "$p" ] && { DETAIL="no Tcl/Tk under /usr/local$(command -v tclsh8.6 >/dev/null && echo " (distro $(command -v tclsh8.6) untouched)")"; return 0; }
    DETAIL="$(echo "$p" | wc -l) Tcl/Tk $TCL_VER files under /usr/local"; return 1
}
do_tcltk() {
    run sudo rm -rf $LOCAL_TCLTK
    # Tcl/Tk man pages: every page in /usr/local/man that names Tcl or Tk
    run sudo bash -c 'grep -lE "^\.TH .*(Tcl|Tk|Ttk|Itcl|Tdbc)" /usr/local/man/man?/* 2>/dev/null | xargs -r rm -f'
    run sudo ldconfig
}

# 1 ---- staged installer files (covered by step 8's SIFOS_BIN_FILES) - kept as its own line for the report
chk_files() { local p; p=$(present "$BIN_DIR/$PSA_INSTALLER" "$BIN_DIR/$PSA_ARCHIVE"); [ -z "$p" ] && { DETAIL="~/bin clean"; return 0; }
              DETAIL="$(echo $p | tr '\n' ' ')"; return 1; }
do_files()  { run rm -f "$BIN_DIR/$PSA_INSTALLER" "$BIN_DIR/$PSA_ARCHIVE"; }

# opt --- apt packages -------------------------------------------------------------------------------------
chk_apt() { local p m=""; for p in $APT_PURGE; do dpkg -s "$p" >/dev/null 2>&1 && m="$m $p"; done
            [ -z "$m" ] && { DETAIL="none of: $APT_PURGE"; return 0; }; DETAIL="installed:$m"; return 1; }
do_apt()  { local p m=""; for p in $APT_PURGE; do dpkg -s "$p" >/dev/null 2>&1 && m="$m $p"; done
            [ -n "$m" ] && run sudo apt-get remove -y -qq $m; return 0; }

# opt --- scan data / repo -----------------------------------------------------------------------------------
chk_data() { [ -d "$DATA_DIR" ] && { DETAIL="$DATA_DIR ($(find "$DATA_DIR" -type f 2>/dev/null | wc -l) files)"; return 1; }; DETAIL="no $DATA_DIR"; return 0; }
do_data()  { [ -n "$DATA_DIR" ] && [ "$DATA_DIR" != "/" ] && [ "$DATA_DIR" != "$HOME" ] && run rm -rf "$DATA_DIR"; }
chk_repo() { [ -d "$REPO/.git" ] || [ -d "$REPO/src" ] && { DETAIL="$REPO"; return 1; }; DETAIL="no repo at $REPO"; return 0; }
do_repo()  {
    case "$REPO" in ""|/|"$HOME"|"$HOME/") DETAIL="refusing to delete $REPO"; return 1;; esac
    cd "$HOME" && run rm -rf "$REPO"
    [ -d "$HOME/Sifos" ] && [ -z "$(ls -A "$HOME/Sifos" 2>/dev/null)" ] && run rmdir "$HOME/Sifos"
    return 0
}

# =================================================================================================
#  MAIN
# =================================================================================================
echo ""
echo "$AESCANS_DESC"
echo "Uninstaller Rev $UNINSTALLER_REV   host $(hostname)   repo $REPO"
echo "$AUTHOR_NAME   $AUTHOR_CONTACT"
[ "$CHECK_ONLY" = 1 ] && echo "(--check: reporting only, nothing will be changed)"
[ "$PURGE_APT"  = 1 ] && echo "(--purge-apt : apt packages $APT_PURGE will be removed)"
[ "$PURGE_DATA" = 1 ] && echo "(--purge-data: scan results in $DATA_DIR will be DELETED)"
[ "$PURGE_REPO" = 1 ] && echo "(--purge-repo: the git clone $REPO will be DELETED - commit/push first!)"
echo ""
if [ "$CHECK_ONLY" = 0 ] && [ "$YES" = 0 ]; then
    read -rp "  This removes the Sifos stack and AESCANS from this laptop. Continue? [y/N] " ans
    case "$ans" in y|Y|yes|YES) ;; *) echo "  aborted"; exit 1;; esac
    echo ""
fi
need_sudo
mkdir -p "$REPORT_DIR" 2>/dev/null

step 14 "System sleep and screen lock restored to defaults"            chk_sleep   do_sleep   1
step 12 "NetworkManager profile '$NM_PROFILE' removed"                  chk_ip      do_ip
step 11 "AESCANS environment + desktop launchers removed"               chk_aescans do_aescans
step  9 "libplpa.so.0 removed from /usr/lib64"                          chk_plpa    do_plpa
step  8 "Sifos PSA/PVA stack removed (/usr/local/Sifos, ~/Sifos/PSA3000, ~/bin launchers)" chk_sifos do_sifos
step  6 "/usr/local ownership/permissions restored (root:root 755)"      chk_perms   do_perms
step  5 "BWidget $BWIDGET_VER removed from /usr/local/lib"              chk_bwidget do_bwidget
step  4 "Tcl/Tk $TCL_VER source build removed from /usr/local"          chk_tcltk   do_tcltk
step  1 "Sifos installer files removed from ~/bin"                       chk_files   do_files
[ "$PURGE_APT"  = 1 ] && step 2  "apt packages removed (--purge-apt)"   chk_apt     do_apt
[ "$PURGE_DATA" = 1 ] && step 15 "scan results deleted (--purge-data)"  chk_data    do_data
[ "$PURGE_REPO" = 1 ] && step 16 "git clone deleted (--purge-repo)"     chk_repo    do_repo

echo ""
if [ "$CHECK_ONLY" = 1 ]; then
    RESULT=CHECK; SUMMARY="nothing changed - re-run without --check to remove the items marked ●"
    printf "  CHECK COMPLETE - %s\n" "$SUMMARY"
elif [ "$FAILS" = 0 ]; then
    RESULT=PASS; SUMMARY="laptop restored${WARNS:+, $WARNS warning(s)}"
    printf "  ${G}UNINSTALL PASS${N} - %s\n" "$SUMMARY"
else
    RESULT=FAIL; SUMMARY="$FAILS step(s) still present, $WARNS warning(s) - see log"
    printf "  ${R}UNINSTALL FAIL${N} - %s\n" "$SUMMARY"
fi

if [ -d "$REPORT_DIR" ]; then
    { echo "$AESCANS_DESC - uninstaller $UNINSTALLER_REV - $(hostname) - $(date)"; echo "$AUTHOR_NAME  $AUTHOR_CONTACT"; echo
      printf '  %s\n' "${LINES[@]}"; echo; echo "UNINSTALL $RESULT - $SUMMARY"; echo; echo "log: $LOG_FILE"; } > "$REPORT_FILE"
    echo "  report : $REPORT_FILE"
fi
echo "  log    : $LOG_FILE"
if [ "$CHECK_ONLY" = 0 ]; then
    echo "  Log out/in (or reboot) so the desktop forgets the launchers and environment."
    [ "$PURGE_APT" = 1 ] && echo "  Run 'sudo apt autoremove' to drop packages that were only pulled in as dependencies."
    [ "$PURGE_APT" = 0 ] && echo "  apt packages (expect, tk8.6, build libs) were kept - add --purge-apt to remove them."
fi
[ -n "${SUDO_KEEPALIVE:-}" ] && kill "$SUDO_KEEPALIVE" 2>/dev/null
[ "$RESULT" != FAIL ]
