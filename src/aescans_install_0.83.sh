#!/bin/bash
# ================================================================================================
# aescans_install_0.83.sh - bring a fresh Ubuntu laptop from "git clone" to a working AESCANS
#                           station: Sifos PSA/PVA stack + AESCANS + instrument network.
#                           Offline: all sources/installers come from $REPO/sifos_install_files.
# ------------------------------------------------------------------------------------------------
# Run from the AESCANS repo (normally ~/Sifos/AESCANS):
#
#     git clone git@github.com:jeffreymichalski-hue/AESCANS.git ~/Sifos/AESCANS
#     cd ~/Sifos/AESCANS/src && ./aescans_install_0.83.sh
#
#     ./aescans_install_0.83.sh --check         report the state of every step, change nothing
#     ./aescans_install_0.83.sh --no-gui        console checklist only (no Tk window)
#     SIFOS_HOST_IP=192.168.221.140 SIFOS_NIC=enp130s0 ./aescans_install_0.83.sh
#
# Every step is idempotent: it is checked first and only performed when the check fails, so the
# script can be re-run after any failure and reports what is done / what is missing.
#
# Steps (the checklist):
#    1  Stage Sifos installer files into ~/bin   (psa_installer_5.sh, Sifos_PSA_Archive_5_4_06.tar)
#    2  apt prerequisites                        (build tools, X11 dev headers, expect, gnome-terminal)
#    3  Tcl 8.6.x >= 8.6.9 present (distro package accepted; 8.6.9 built from source only if absent)
#    4  Tk  8.6.x >= 8.6.9 present AND wish8.6 on PATH (distro tk8.6 if Tcl is distro; else built in /usr/local)
#    5  BWidget installed
#    6  /usr/local writable for the Sifos installer (owner-managed /usr/local/Sifos)
#    7  psa_installer_5.sh executable
#    8  Sifos PSA/PVA stack installed            (runs psa_installer_5.sh - interactive, in this terminal)
#    9  libplpa.so.0 present in /usr/lib64       (the step the Sifos installer always fails on Ubuntu)
#   10  pva_meters.ui.tbc patch applied to /usr/local/Sifos/PSA3000/PVA_Interactive
#   11  AESCANS environment + desktop launchers  (aescans_setup.sh)
#   12  Static IP on the instrument NIC          (NetworkManager profile "sifos-psa")
#   13  Instrument reachable                     (ping 192.168.221.105 - WARN only if cable not connected)
#   14  Sleep / screen lock disabled             (optional, WARN only)
#
# Files the script expects in the repo:
#   $REPO/src/aescans_setup.sh                            (+ aescans.tcl, aescans_console.sh, v0.72 set)
#   $REPO/sifos_install_files/psa_installer_5.sh
#   $REPO/sifos_install_files/Sifos_PSA_Archive_5_4_06.tar
#   $REPO/sifos_install_files/pva_meters.ui.tbc
#   $REPO/sifos_install_files/tcl8.6.9-src.tar.gz
#   $REPO/sifos_install_files/tk8.6.9-src.tar.gz
#   $REPO/sifos_install_files/bwidget-1.9.14.tar.gz
# No network access is needed - everything is installed from the repo.
# ================================================================================================

INSTALLER_REV="0.83"
AESCANS_DESC="AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan"
AUTHOR_NAME="Jeff Michalski, Senior Robotics System Engineer, Apptronik"
AUTHOR_CONTACT="jeffreymichalski@apptronik.com   512-743-3271"

# ---- locations ----------------------------------------------------------------------------------
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${AESCANS_HOME:-$(cd "$HERE/.." && pwd)}"
SRC_DIR="$REPO/src"
SIFOS_FILES="$REPO/sifos_install_files"
USER="${USER:-$(id -un)}"
BIN_DIR="$HOME/bin"                       # where the Sifos installer and its launchers live
PSA_INSTALLER="psa_installer_5.sh"
PSA_ARCHIVE="Sifos_PSA_Archive_5_4_06.tar"
SIFOS_ROOT="/usr/local/Sifos"
PVA_INTERACTIVE_DIR="$SIFOS_ROOT/PSA3000/PVA_Interactive"
PVA_PATCH="pva_meters.ui.tbc"
TCL_VER="8.6.9"        # version BUILT from the repo tarballs when nothing usable is installed
TCL_MIN="8.6.9"        # any installed 8.6.x >= this is accepted and the source build is skipped
BWIDGET_VER="1.9.14"
TCL_TGZ="tcl${TCL_VER}-src.tar.gz"
TK_TGZ="tk${TCL_VER}-src.tar.gz"
BWIDGET_TGZ="bwidget-${BWIDGET_VER}.tar.gz"
APT_RUNTIME="expect gnome-terminal git xdg-user-dirs"                          # always required
APT_BUILD="build-essential libx11-dev libxft-dev libxss-dev zlib1g-dev"       # only to build Tcl/Tk from source

# ---- instrument network -------------------------------------------------------------------------
SIFOS_INSTRUMENT_IP="${SIFOS_INSTRUMENT_IP:-192.168.221.105}"
SIFOS_HOST_IP="${SIFOS_HOST_IP:-}"        # e.g. 192.168.221.140 - prompted if empty
SIFOS_NIC="${SIFOS_NIC:-}"                # e.g. enp130s0        - auto-detected / prompted if empty
NM_PROFILE="sifos-psa"

# ---- run state ----------------------------------------------------------------------------------
CHECK_ONLY=0; USE_GUI=1
for a in "$@"; do case "$a" in --check) CHECK_ONLY=1;; --no-gui) USE_GUI=0;;
    -h|--help) sed -n '2,45p' "$0"; exit 0;; esac; done
[ -n "$DISPLAY" ] || USE_GUI=0

RUN_DIR="$(mktemp -d /tmp/aescans_install.XXXXXX)"
STATUS_FILE="$RUN_DIR/status"; LOG_FILE="$RUN_DIR/install.log"; GUI_TCL="$RUN_DIR/gui.tcl"
REPORT_DIR="$REPO/install_reports"; mkdir -p "$REPORT_DIR"
REPORT_FILE="$REPORT_DIR/install_$(hostname)_$(date +%Y%m%d_%H%M%S).txt"
: > "$STATUS_FILE"; : > "$LOG_FILE"
GUI_PID=""; FAILS=0; WARNS=0
BUILD_DIR="$RUN_DIR/build"; mkdir -p "$BUILD_DIR"

log()  { echo "$(date +%H:%M:%S) $*" >> "$LOG_FILE"; }
run()  { log "\$ $*"; "$@" >> "$LOG_FILE" 2>&1; }
G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; B=$'\e[34m'; N=$'\e[0m'

# ---- checklist plumbing -------------------------------------------------------------------------
STEP_LABELS=()
declare_step() { STEP_LABELS+=("$1"); }
set_state() {   # set_state <n> <pending|running|pass|fail|warn> [detail]
    local n="$1" st="$2" detail="${3:-}"
    # strip newlines and collapse whitespace so detail is safe as a Tcl label string
    detail=$(echo "$detail" | tr '\n' ' ' | tr -s ' ')
    # rewrite the line for step n in the status file (GUI polls this file)
    { grep -v "^$n|" "$STATUS_FILE"; echo "$n|$st|${STEP_LABELS[$((n-1))]}|$detail"; } | sort -n > "$STATUS_FILE.tmp"
    mv "$STATUS_FILE.tmp" "$STATUS_FILE"
    case "$st" in
        running) printf "  ${B}●${N} %2d. %s ...\n" "$n" "${STEP_LABELS[$((n-1))]}" ;;
        pass)    printf "  ${G}✔${N} %2d. %s%s\n" "$n" "${STEP_LABELS[$((n-1))]}" "${detail:+  ($detail)}" ;;
        warn)    printf "  ${Y}⚠${N} %2d. %s%s\n" "$n" "${STEP_LABELS[$((n-1))]}" "${detail:+  ($detail)}"; WARNS=$((WARNS+1)) ;;
        fail)    printf "  ${R}✘${N} %2d. %s%s\n" "$n" "${STEP_LABELS[$((n-1))]}" "${detail:+  ($detail)}"; FAILS=$((FAILS+1)) ;;
    esac
    log "step $n $st ${detail}"
}
final_state() { echo "FINAL|$1|$2" >> "$STATUS_FILE"; }

# Each step: step <n> <check-fn> <do-fn> [warn-only]
#   check-fn returns 0 when the step is already satisfied (may set DETAIL)
#   do-fn performs the step; the check is re-run afterwards to decide pass/fail
step() {
    local n="$1" chk="$2" act="$3" warnonly="${4:-0}"; DETAIL=""
    if $chk; then set_state "$n" pass "${DETAIL:-already done}"; return 0; fi
    if [ "$CHECK_ONLY" = 1 ]; then
        [ "$warnonly" = 1 ] && set_state "$n" warn "not done${DETAIL:+ - $DETAIL}" || set_state "$n" fail "not done${DETAIL:+ - $DETAIL}"
        return 1
    fi
    set_state "$n" running
    DETAIL=""; $act; local act_detail="$DETAIL"
    DETAIL=""
    if $chk; then set_state "$n" pass "${DETAIL:-done}"; return 0; fi
    DETAIL="${act_detail:-$DETAIL}"           # the do-fn's reason wins over the check's generic one
    [ "$warnonly" = 1 ] && set_state "$n" warn "${DETAIL:-not completed}" || set_state "$n" fail "${DETAIL:-failed - see $LOG_FILE}"
    return 1
}

# ---- Tk progress window (runs as a separate process, polls the status file) ---------------------
write_gui() {
cat > "$GUI_TCL" << 'TCL'
package require Tk
set statusFile [lindex $argv 0]; set logFile [lindex $argv 1]
set desc [lindex $argv 2]; set author [lindex $argv 3]; set contact [lindex $argv 4]; set rev [lindex $argv 5]
wm title . "AESCANS installer $rev"
wm geometry . 1180x560
wm minsize . 900 420
option add *Font {Helvetica 11}
frame .hdr -bg gray92 -padx 12 -pady 8
label .hdr.t -text $desc -font {Helvetica 14 bold} -bg gray92 -anchor w
label .hdr.r -text "Installer Rev $rev  -  [info hostname]" -bg gray92 -anchor w
label .hdr.a -text $author -bg gray92 -anchor w
label .hdr.c -text $contact -bg gray92 -anchor w
pack .hdr.t .hdr.r .hdr.a .hdr.c -fill x
pack .hdr -fill x
frame .list -padx 12 -pady 6; pack .list -fill x
grid columnconfigure .list 0 -minsize 34
grid columnconfigure .list 1 -minsize 640
grid columnconfigure .list 2 -weight 1
bind .list <Configure> {
    set w [expr {[winfo width .list] - 34 - 640 - 40}]
    if {$w > 100} { foreach c [winfo children .list] { if {[string match .list.d* $c]} { $c configure -wraplength $w } } }
}
label .final -text "Installing ..." -font {Helvetica 13 bold} -pady 8; pack .final -fill x
frame .btn; pack .btn -pady {0 10}
set showLog 0
proc toggleLog {} {
    global showLog
    set w [winfo width .]; set h [winfo height .]
    if {$showLog} { pack forget .log; .btn.det configure -text "Details \u25b8"; set showLog 0
                    wm geometry . ${w}x[expr {$h - 380}]
    } else { pack .log -fill both -expand 1 -padx 12 -pady {0 8} -before .btn; .btn.det configure -text "Details \u25be"; set showLog 1
             wm geometry . ${w}x[expr {$h + 380}] }
}
frame .log
text .log.t -height 24 -width 120 -font {Courier 9} -wrap none -yscrollcommand {.log.y set} -xscrollcommand {.log.x set}
scrollbar .log.y -command {.log.t yview}
scrollbar .log.x -orient horizontal -command {.log.t xview}
grid .log.t -row 0 -column 0 -sticky nsew; grid .log.y -row 0 -column 1 -sticky ns; grid .log.x -row 1 -column 0 -sticky ew
grid rowconfigure .log 0 -weight 1; grid columnconfigure .log 0 -weight 1
button .btn.det -text "Details \u25b8" -command toggleLog
button .btn.close -text Close -command exit -state disabled
pack .btn.det .btn.close -side left -padx 6
array set MARK {pending "○" running "●" pass "✔" fail "✘" warn "⚠"}
array set COLOR {pending gray50 running blue pass darkgreen fail red warn darkorange}
array set rows {}
set logPos 0
proc refresh {} {
    global statusFile logFile MARK COLOR rows logPos
    if {[file exists $statusFile]} {
        set f [open $statusFile]; set lines [split [read $f] \n]; close $f
        foreach l $lines {
            if {$l eq ""} continue
            set p [split $l |]
            set n [lindex $p 0]; set st [lindex $p 1]
            if {$n eq "FINAL"} {
                set txt [lindex $p 2]
                .final configure -text "INSTALLATION $st   $txt" \
                    -fg [expr {$st eq "PASS" ? "darkgreen" : "red"}]
                .btn.close configure -state normal
                continue
            }
            set lbl [lindex $p 2]; set det [lindex $p 3]
            if {![info exists rows($n)]} {
                # three aligned columns: mark | step label | detail (detail takes the remaining width)
                label .list.m$n -font {Helvetica 13 bold} -anchor center
                label .list.l$n -anchor w
                label .list.d$n -anchor w -fg gray40 -font {Helvetica 9} -justify left
                grid .list.m$n -row $n -column 0 -sticky w
                grid .list.l$n -row $n -column 1 -sticky w -padx {0 16}
                grid .list.d$n -row $n -column 2 -sticky ew
                set rows($n) 1
            }
            .list.m$n configure -text $MARK($st) -fg $COLOR($st)
            .list.l$n configure -text "$n. $lbl"
            .list.d$n configure -text $det
        }
    }
    if {[file exists $logFile]} {
        # append only what is new; follow the tail only while the view is already at the bottom
        set f [open $logFile]; seek $f $logPos; set txt [read $f]; set logPos [tell $f]; close $f
        if {$txt ne ""} {
            set atEnd [expr {[lindex [.log.t yview] 1] >= 0.999}]
            .log.t insert end $txt
            if {$atEnd} { .log.t see end }
        }
    }
    after 500 refresh
}
refresh
TCL
}
start_gui() {   # called once, after the Tcl/Tk/BWidget steps have all passed
    [ "$USE_GUI" = 1 ] || return 0
    local wish t d
    t=$(tclsh_bin) && d=$(dirname "$t")
    for wish in "$d/wish8.6" "$d/wish" /usr/local/bin/wish8.6 "$(command -v wish8.6)" "$(command -v wish)"; do
        [ -n "$wish" ] && [ -x "$wish" ] && break; wish=""
    done
    [ -n "$wish" ] || { echo "  ${Y}no wish found next to $t - continuing in console mode${N}"; return 0; }
    write_gui
    "$wish" "$GUI_TCL" "$STATUS_FILE" "$LOG_FILE" "$AESCANS_DESC" "$AUTHOR_NAME" "$AUTHOR_CONTACT" "$INSTALLER_REV" >> "$LOG_FILE" 2>&1 &
    GUI_PID=$!
    echo "  (Tk progress window opened)"
}

# ---- sudo: ask once, keep alive -----------------------------------------------------------------
need_sudo() {
    [ "$CHECK_ONLY" = 1 ] && return 0
    sudo -v || { echo "sudo is required"; exit 2; }
    ( while true; do sudo -n true; sleep 50; done ) 2>/dev/null &
    SUDO_KEEPALIVE=$!
}

# ---- helpers --------------------------------------------------------------------------------------
tarball() {   # tarball <filename> : sets TGZ to the repo copy after verifying it is a readable gzip tar
    local name="$1"; TGZ="$SIFOS_FILES/$1"
    [ -f "$TGZ" ] || { DETAIL="$TGZ missing from repo"; return 1; }
    gzip -t "$TGZ" 2>/dev/null && tar -tzf "$TGZ" >/dev/null 2>&1 || { DETAIL="$name is corrupt (gzip/tar check failed)"; return 1; }
}
# tclsh_bin: locate a plain tclsh binary (NEVER PowerShell_TCL_5.sh which launches the full Sifos stack)
tclsh_bin() {
    local c
    for c in /usr/local/bin/tclsh8.6 /usr/local/bin/tclsh               /usr/bin/tclsh8.6 /usr/bin/tclsh               "$(command -v tclsh8.6 2>/dev/null)" "$(command -v tclsh 2>/dev/null)"; do
        [ -n "$c" ] && [ -x "$c" ] || continue
        # reject anything that looks like the Sifos wrapper (contains PowerShell or PSA text)
        case "$c" in *PowerShell*|*psa*|*PSA*) continue;; esac
        # quick sanity: respond to puts $tcl_patchLevel within 3s, ignore stderr (Sifos banner)
        local v; v=$(echo 'puts $tcl_patchLevel; exit 0' | timeout 3 "$c" 2>/dev/null | head -1 | tr -d '\r')
        case "$v" in 8.*|9.*) echo "$c"; return 0;; esac
    done
    return 1
}
ver_ge() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$2" ]; }   # ver_ge A B : A >= B
tcl_version() { local t; t=$(tclsh_bin) || return 1; echo 'puts $tcl_patchLevel' | "$t" 2>/dev/null; }
# tcl_find_pkg <glob...> : first <dir>/pkgIndex.tcl whose <dir> matches one of the globs, searched on
# that tclsh's auto_path plus the usual lib dirs (Tcl brackets are command substitution - keep them out)
tcl_find_pkg() {
    local t; t=$(tclsh_bin) || return 1
    printf 'foreach d [concat $auto_path /usr/local/lib /usr/lib /usr/share/tcltk /usr/lib/tcltk] { foreach pat {%s} { foreach f [glob -nocomplain [file join $d $pat pkgIndex.tcl]] { puts [file normalize $f]; exit 0 } } }; exit 1\n' "$*" | "$t" 2>/dev/null
}

# =================================================================================================
#  STEP DEFINITIONS
# =================================================================================================

# 1 ---- Sifos installer files in ~/bin --------------------------------------------------------------
declare_step "Sifos installer files staged in ~/bin"
chk_files() {
    [ -f "$BIN_DIR/$PSA_INSTALLER" ] && [ -f "$BIN_DIR/$PSA_ARCHIVE" ] || { DETAIL="missing in $BIN_DIR"; return 1; }
    cmp -s "$SIFOS_FILES/$PSA_INSTALLER" "$BIN_DIR/$PSA_INSTALLER" && cmp -s "$SIFOS_FILES/$PSA_ARCHIVE" "$BIN_DIR/$PSA_ARCHIVE" \
        || { DETAIL="differ from repo copies"; return 1; }
}
do_files() {
    mkdir -p "$BIN_DIR"
    for f in "$PSA_INSTALLER" "$PSA_ARCHIVE"; do
        [ -f "$SIFOS_FILES/$f" ] || { DETAIL="$SIFOS_FILES/$f not in repo"; return 1; }
        run cp -f "$SIFOS_FILES/$f" "$BIN_DIR/"
    done
}

# 2 ---- apt prerequisites ------------------------------------------------------------------------------
declare_step "apt prerequisites (expect, gnome-terminal; build tools only if Tcl/Tk must be built)"
apt_needed() {   # runtime packages, plus the build set when any of Tcl / Tk / BWidget is not already usable
    local pk="$APT_RUNTIME"
    { chk_tcl && chk_tk; } >/dev/null 2>&1 || pk="$pk $APT_BUILD"
    echo "$pk"
}
chk_apt() {
    local missing="" p
    for p in $(apt_needed); do dpkg -s "$p" >/dev/null 2>&1 || missing="$missing $p"; done
    [ -z "$missing" ] || { DETAIL="missing:$missing"; return 1; }
    DETAIL="$(apt_needed | wc -w) packages present"
}
do_apt() { run sudo apt-get update -qq; run sudo apt-get install -y -qq $(apt_needed); }

# 3 ---- Tcl 8.6.9 ---------------------------------------------------------------------------------------
declare_step "Tcl 8.6 installed ($TCL_VER built from source if absent)"
chk_tcl() {
    local v t; t=$(tclsh_bin) || { DETAIL="no tclsh found"; return 1; }; v=$(tcl_version)
    case "$v" in
        8.6.*) ;;
        9.*)   DETAIL="found $t $v - Sifos tbcload supports 8.6 only"; return 1 ;;
        *)     DETAIL="found $t ${v:-?}, need 8.6.x"; return 1 ;;
    esac
    ver_ge "$v" "$TCL_MIN" || { DETAIL="$t $v is older than $TCL_MIN"; return 1; }
    [ "$v" = "$TCL_VER" ] && DETAIL="$t $v" || DETAIL="$t $v (>= $TCL_MIN; source build skipped)"
}
do_tcl() {
    tarball "$TCL_TGZ" || return 1; local tgz="$TGZ"
    run tar -xzf "$tgz" -C "$BUILD_DIR" && cd "$BUILD_DIR/tcl${TCL_VER}/unix" || return 1
    run ./configure --prefix=/usr/local --enable-threads --enable-shared && run make -j"$(nproc)" \
        && run sudo make install && run sudo ldconfig
    cd "$HERE"
}

# 4 ---- Tk 8.6.9 -----------------------------------------------------------------------------------------
declare_step "Tk 8.6 installed ($TCL_VER built from source if absent)"
tk_probe() {   # robust Tk detection: ask the tclsh itself. A "no display" error still proves Tk is installed.
    local t; t=$(tclsh_bin) || return 1
    printf 'if {[catch {package require Tk} r]} { if {[string match *display* $r]} { puts [lindex [package versions Tk] 0] } else { exit 1 } } else { puts $r }\nexit 0\n' \
        | "$t" 2>/dev/null | head -1 | tr -d '\r'
}
chk_tk() {
    local idx v t w; t=$(tclsh_bin) || { DETAIL="no tclsh found"; return 1; }
    idx=$(tcl_find_pkg 'tk8.6*') && v=$(grep -oE 'ifneeded Tk 8\.6\.[0-9]+' "$idx" | awk '{print $3}' | head -1)
    [ -n "$v" ] || { v=$(tk_probe); idx="$t"; }
    case "$v" in 8.6.*) ;; *) DETAIL="no Tk 8.6 package usable from $t"; return 1;; esac
    ver_ge "$v" "$TCL_MIN" || { DETAIL="Tk $v is older than $TCL_MIN"; return 1; }
    # the Sifos launchers (PVA_Interactive_5.sh etc.) exec the bare name wish8.6 - it must be on PATH
    w=$(command -v wish8.6 2>/dev/null) || { DETAIL="Tk $v present but wish8.6 not on PATH"; return 1; }
    [ "$v" = "$TCL_VER" ] && DETAIL="Tk $v, $w" || DETAIL="Tk $v, $w (>= $TCL_MIN; source build skipped)"
    return 0
}
do_tk() {
    local t rc; t=$(tclsh_bin)
    case "$t" in
        /usr/local/*)   # Tcl was built from source into /usr/local: build the matching Tk from the repo tarball
            tarball "$TK_TGZ" || return 1; local tgz="$TGZ"
            run tar -xzf "$tgz" -C "$BUILD_DIR" && cd "$BUILD_DIR/tk${TCL_VER}/unix" || return 1
            run ./configure --prefix=/usr/local --with-tcl=/usr/local/lib --enable-threads --enable-shared \
                && run make -j"$(nproc)" && run sudo make install && run sudo ldconfig
            rc=$?; cd "$HERE" ;;
        *)              # distro Tcl (e.g. 8.6.10): install the matching distro Tk instead of building 8.6.9
            run sudo apt-get install -y -qq tcl8.6-dev tk8.6 tk8.6-dev; rc=$? ;;
    esac
    # launchers need the bare name wish8.6; if only 'wish' was installed, provide it
    if ! command -v wish8.6 >/dev/null 2>&1 && command -v wish >/dev/null 2>&1; then
        run sudo ln -sf "$(command -v wish)" /usr/local/bin/wish8.6
    fi
    return $rc
}

# 5 ---- BWidget ------------------------------------------------------------------------------------------
declare_step "BWidget installed ($BWIDGET_VER from repo if absent)"
chk_bwidget() {
    local idx; idx=$(tcl_find_pkg 'bwidget*' 'BWidget*' 'Bwidget*') || { DETAIL="no BWidget package on tclsh auto_path"; return 1; }
    DETAIL="$(basename "$(dirname "$idx")") ($(dirname "$(dirname "$idx")"))"
}
do_bwidget() {
    tarball "$BWIDGET_TGZ" || return 1; local tgz="$TGZ"
    run tar -xzf "$tgz" -C "$BUILD_DIR" || return 1
    run sudo rm -rf "/usr/local/lib/bwidget${BWIDGET_VER}"
    run sudo cp -r "$BUILD_DIR/bwidget-${BWIDGET_VER}" "/usr/local/lib/bwidget${BWIDGET_VER}"
}

# 6 ---- /usr/local writable for the Sifos installer -------------------------------------------------------
declare_step "/usr/local/Sifos owned by $USER (installer can write without root)"
sifos_installed() { [ -d "$PVA_INTERACTIVE_DIR" ] && [ -f "$BIN_DIR/PowerShell_TCL_5.sh" ]; }
chk_perms() {
    # Sifos already installed -> permissions are whatever the working install has; leave them alone
    sifos_installed && { DETAIL="Sifos already installed - unchanged"; return 0; }
    [ -d "$SIFOS_ROOT" ] && [ -w "$SIFOS_ROOT" ] && [ -O "$SIFOS_ROOT" ] && [ -w /usr/local ] \
        && { DETAIL="$SIFOS_ROOT writable"; return 0; }
    DETAIL="not writable by $USER"; return 1
}
do_perms() {
    run sudo mkdir -p "$SIFOS_ROOT"
    run sudo chown -R "$USER:$USER" "$SIFOS_ROOT"
    run sudo chmod -R u+rwX,go+rX "$SIFOS_ROOT"
    run sudo chmod a+rwx /usr/local              # the installer also creates files/links directly under /usr/local
}

# 7 ---- installer executable ----------------------------------------------------------------------------------
declare_step "psa_installer_5.sh executable"
chk_instx() { [ -x "$BIN_DIR/$PSA_INSTALLER" ]; }
do_instx()  { run chmod +x "$BIN_DIR/$PSA_INSTALLER"; }

# 8 ---- run the Sifos installer ---------------------------------------------------------------------------------
declare_step "Sifos PSA/PVA stack installed (psa_installer_5.sh)"
chk_sifos() { [ -d "$PVA_INTERACTIVE_DIR" ] && [ -f "$BIN_DIR/PowerShell_TCL_5.sh" ] && [ -f "$BIN_DIR/PVA_Interactive_5.sh" ] \
              && { DETAIL="PSA3000 + launchers present"; return 0; }; DETAIL="PSA3000 or ~/bin launchers missing"; return 1; }
do_sifos() {
    echo ""
    echo "  ---- Sifos installer runs now in THIS terminal; answer its prompts. ----"
    echo "  (its usual failure copying libplpa.so.0 is expected and fixed by the next step)"
    echo ""
    rm -f "$HOME/.tclshrc"
    ( cd "$BIN_DIR" && PATH="/usr/local/bin:$PATH" ./"$PSA_INSTALLER" 2>&1 | tee -a "$LOG_FILE" ) || true
    chmod +x "$BIN_DIR"/*.sh 2>/dev/null || true
}

# 9 ---- libplpa.so.0 -----------------------------------------------------------------------------------------------
declare_step "libplpa.so.0 present in /usr/lib64 (manual copy the installer fails on)"
chk_plpa() { [ -f /usr/lib64/libplpa.so.0 ] || [ -f /usr/lib/libplpa.so.0 ]; }
do_plpa() {
    local src; src=$(find "$SIFOS_ROOT" "$BIN_DIR" "$SIFOS_FILES" -name 'libplpa.so.0*' 2>/dev/null | head -1)
    [ -n "$src" ] || { DETAIL="libplpa.so.0 not found under $SIFOS_ROOT, $BIN_DIR or $SIFOS_FILES"; return 1; }
    run sudo mkdir -p /usr/lib64 && run sudo cp -f "$src" /usr/lib64/libplpa.so.0 && run sudo ldconfig
}

# 10 --- pva_meters.ui.tbc patch ---------------------------------------------------------------------------------------
declare_step "pva_meters.ui.tbc patch applied to PVA_Interactive"
chk_patch() { cmp -s "$SIFOS_FILES/$PVA_PATCH" "$PVA_INTERACTIVE_DIR/$PVA_PATCH"; }
do_patch() {
    [ -f "$SIFOS_FILES/$PVA_PATCH" ] || { DETAIL="$SIFOS_FILES/$PVA_PATCH not in repo"; return 1; }
    [ -d "$PVA_INTERACTIVE_DIR" ]    || { DETAIL="$PVA_INTERACTIVE_DIR missing - Sifos install incomplete"; return 1; }
    [ -f "$PVA_INTERACTIVE_DIR/$PVA_PATCH" ] && run cp -f "$PVA_INTERACTIVE_DIR/$PVA_PATCH" "$PVA_INTERACTIVE_DIR/$PVA_PATCH.orig"
    run cp -f "$SIFOS_FILES/$PVA_PATCH" "$PVA_INTERACTIVE_DIR/$PVA_PATCH"
}

# 11 --- AESCANS setup ----------------------------------------------------------------------------------------------------
declare_step "AESCANS environment + 4 desktop launchers (aescans_setup.sh)"
chk_aescans() {
    local id; for id in pva-interactive pva-console aescans-v08x aescans-v072; do
        [ -f "$HOME/.local/share/applications/$id.desktop" ] || { DETAIL="launcher $id missing"; return 1; }; done
    [ -f "$HOME/.config/environment.d/aescans.conf" ] || { DETAIL="environment.d/aescans.conf missing"; return 1; }
    [ -x "$SRC_DIR/aescans_console.sh" ] || { DETAIL="aescans_console.sh missing"; return 1; }
    DETAIL="$("$SRC_DIR/aescans_console.sh" -v 2>/dev/null || echo "console -v failed")"
}
do_aescans() {
    run chmod +x "$SRC_DIR"/*.sh "$SRC_DIR"/*.exp
    run env AESCANS_HOME="$REPO" PVA_SHELL="$BIN_DIR/PowerShell_TCL_5.sh" "$SRC_DIR/aescans_setup.sh"
}

# 12 --- static IP ----------------------------------------------------------------------------------------------------------
declare_step "Static IP on instrument NIC (NetworkManager profile $NM_PROFILE)"
pick_network() {   # fills SIFOS_NIC / SIFOS_HOST_IP, prompting where needed
    if [ ! -t 0 ] && { [ -z "$SIFOS_NIC" ] || [ -z "$SIFOS_HOST_IP" ]; }; then
        DETAIL="no terminal to prompt - set SIFOS_NIC and SIFOS_HOST_IP in the environment"; return 1
    fi
    if [ -z "$SIFOS_NIC" ]; then
        local nics; nics=$(nmcli -t -f DEVICE,TYPE device 2>/dev/null | awk -F: '$2=="ethernet"{print $1}')
        if [ "$(echo "$nics" | grep -c .)" = 1 ]; then SIFOS_NIC="$nics"
        else
            echo "  wired NICs:"; nmcli -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null | grep -i ethernet | sed 's/^/    /'
            read -rp "  NIC connected to the Sifos instrument [${nics%%$'\n'*}]: " SIFOS_NIC
            SIFOS_NIC="${SIFOS_NIC:-${nics%%$'\n'*}}"
        fi
    fi
    if [ -z "$SIFOS_HOST_IP" ]; then
        local cur; cur=$(nmcli -g ipv4.addresses con show "$NM_PROFILE" 2>/dev/null)
        read -rp "  Static IP for this laptop on the instrument link (instrument is $SIFOS_INSTRUMENT_IP) [${cur:-192.168.221.100/24}]: " SIFOS_HOST_IP
        SIFOS_HOST_IP="${SIFOS_HOST_IP:-${cur:-192.168.221.100/24}}"
    fi
    case "$SIFOS_HOST_IP" in */*) ;; *) SIFOS_HOST_IP="$SIFOS_HOST_IP/24";; esac
}
instrument_subnet() { echo "$SIFOS_INSTRUMENT_IP" | cut -d. -f1-3; }
chk_ip() {
    command -v nmcli >/dev/null || { DETAIL="nmcli not available"; return 1; }
    local addr dev name subnet; subnet=$(instrument_subnet)
    # any existing manual profile already on the instrument subnet counts (AL-0427/AL-0495 pre-date this script)
    for name in $(nmcli -g NAME con show 2>/dev/null); do
        addr=$(nmcli -g ipv4.addresses con show "$name" 2>/dev/null)
        case "$addr" in "$subnet".*)
            dev=$(nmcli -g connection.interface-name con show "$name" 2>/dev/null)
            if [ -n "$SIFOS_HOST_IP" ] && [ "$addr" != "$SIFOS_HOST_IP" ]; then DETAIL="profile '$name' has $addr, want $SIFOS_HOST_IP"; return 1; fi
            DETAIL="profile '$name' $(echo "$dev" | tr -d '\n') $(echo "$addr" | tr -d '\n')"; return 0;;
        esac
    done
    DETAIL="no static $subnet.x profile"; return 1
}
do_ip() {
    pick_network || return 1
    local existing n; for n in $(nmcli -g NAME con show 2>/dev/null); do
        case "$(nmcli -g ipv4.addresses con show "$n" 2>/dev/null)" in "$(instrument_subnet)".*) existing="$n"; break;; esac; done
    [ -n "$existing" ] && NM_PROFILE="$existing"
    if nmcli con show "$NM_PROFILE" >/dev/null 2>&1; then
        run sudo nmcli con mod "$NM_PROFILE" connection.interface-name "$SIFOS_NIC" ipv4.method manual ipv4.addresses "$SIFOS_HOST_IP" ipv4.gateway "" ipv4.dns "" connection.autoconnect yes
    else
        run sudo nmcli con add type ethernet ifname "$SIFOS_NIC" con-name "$NM_PROFILE" ipv4.method manual ipv4.addresses "$SIFOS_HOST_IP" connection.autoconnect yes
    fi
    run sudo nmcli con up "$NM_PROFILE" || true
}

# 13 --- instrument reachable (warn only) -------------------------------------------------------------------------------------
declare_step "Sifos instrument reachable at $SIFOS_INSTRUMENT_IP (ping)"
chk_ping() { ping -c 2 -W 2 "$SIFOS_INSTRUMENT_IP" >/dev/null 2>&1 && { DETAIL="ping ok"; return 0; }
             DETAIL="no reply - instrument off / cable not connected?"; return 1; }
do_ping() { sleep 3; }   # give the link a moment after 'nmcli con up'; the re-check does the work

# 14 --- sleep / lock disabled (warn only) ---------------------------------------------------------------------------------------
declare_step "System sleep and screen lock disabled"
chk_sleep() { systemctl is-enabled sleep.target 2>/dev/null | grep -q masked \
              && [ "$(gsettings get org.gnome.desktop.session idle-delay 2>/dev/null)" = "uint32 0" ]; }
do_sleep() {
    run sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
    run gsettings set org.gnome.desktop.session idle-delay 0
    run gsettings set org.gnome.desktop.screensaver lock-enabled false
}

# =================================================================================================
#  MAIN
# =================================================================================================
echo ""
echo "$AESCANS_DESC"
echo "Installer Rev $INSTALLER_REV   host $(hostname)   repo $REPO"
echo "$AUTHOR_NAME   $AUTHOR_CONTACT"
[ "$CHECK_ONLY" = 1 ] && echo "(--check: reporting only, nothing will be changed)"
echo ""
for f in "$PSA_INSTALLER" "$PSA_ARCHIVE" "$PVA_PATCH" "$TCL_TGZ" "$TK_TGZ" "$BWIDGET_TGZ"; do
    [ -f "$SIFOS_FILES/$f" ] || echo "  ${Y}WARNING${N}: $SIFOS_FILES/$f missing - the step that needs it will fail"
done
need_sudo

step  1 chk_files   do_files
step  2 chk_apt     do_apt
TK_OK=1
step  3 chk_tcl     do_tcl     || TK_OK=0
step  4 chk_tk      do_tk      || TK_OK=0
step  5 chk_bwidget do_bwidget || TK_OK=0
if [ "$TK_OK" = 1 ]; then
    start_gui                                      # Tk toolchain proven - progress window from here on
else
    echo ""
    printf "  ${R}ERROR: Tcl/Tk/BWidget are not usable on this machine - the Sifos stack and AESCANS cannot run.${N}\n"
    echo "         Details are in the step lines above and in $LOG_FILE"
    echo "         (build output: configure/make errors; missing tarballs are listed in the WARNING lines at the top)"
    echo "         Continuing the remaining checks in console mode so the report is complete."
    echo ""
fi
step  6 chk_perms   do_perms
step  7 chk_instx   do_instx
step  8 chk_sifos   do_sifos
step  9 chk_plpa    do_plpa
step 10 chk_patch   do_patch
step 11 chk_aescans do_aescans
step 12 chk_ip      do_ip
step 13 chk_ping    do_ping     1
step 14 chk_sleep   do_sleep    1

echo ""
if [ "$FAILS" = 0 ]; then
    RESULT=PASS; SUMMARY="all required steps complete${WARNS:+, $WARNS warning(s)}"
    printf "  ${G}INSTALLATION PASS${N} - %s\n" "$SUMMARY"
else
    RESULT=FAIL; SUMMARY="$FAILS step(s) failed, $WARNS warning(s) - fix and re-run"
    printf "  ${R}INSTALLATION FAIL${N} - %s\n" "$SUMMARY"
fi
sleep 1          # give the Tk poller one extra cycle to catch the FINAL line
final_state "$RESULT" "$SUMMARY"
sleep 1          # and one more after writing it so the button enables before the script exits

{ echo "$AESCANS_DESC - installer $INSTALLER_REV - $(hostname) - $(date)"; echo "$AUTHOR_NAME  $AUTHOR_CONTACT"; echo
  awk -F'|' '$1!="FINAL"{printf "  [%-7s] %2d. %s  %s\n",$2,$1,$3,$4} $1=="FINAL"{printf "\nINSTALLATION %s - %s\n",$2,$3}' "$STATUS_FILE"
  echo; echo "log: $LOG_FILE"; } > "$REPORT_FILE"
echo "  report : $REPORT_FILE"
echo "  log    : $LOG_FILE"
[ "$CHECK_ONLY" = 1 ] || echo "  Log out/in once so the desktop launchers pick up the environment; run PowerShell_TCL_5.sh once by hand to persist the chassis/port config."
[ -n "${SUDO_KEEPALIVE:-}" ] && kill "$SUDO_KEEPALIVE" 2>/dev/null
[ -n "$GUI_PID" ] && { echo "  (close the progress window to finish)"; wait "$GUI_PID" 2>/dev/null; }
[ "$RESULT" = PASS ]
