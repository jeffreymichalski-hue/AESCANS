#!/bin/bash
# ================================================================================================
# aescans_console.sh - run AESCANS headless in the Sifos PVA TCL shell
# ------------------------------------------------------------------------------------------------
# usage:
#   aescans_console.sh board -n <serial> [-a <assembly>] [-j <netport>] [-p <path>] [-t <1|2>] [-d]
#   aescans_console.sh cable -n <serial> [-a <cable#>]                  [-p <path>] [-t <1|2>] [-d]
#   aescans_console.sh -v | --version | -h | -? | --help
#   aescans_console.sh -g | --gui        launch the Tk GUI (DEMO mode when no instrument)
#   -t | --test-port <1|2>               Sifos test port to use (default 1; also settable with the
#                                        AESCANS_TEST_PORT_NUM environment variable)
#
# output is quiet (result lines only) unless -d/--debug is given
#
# exit codes : 0 = PASS   1 = FAIL   2 = usage / environment error (incl. no live instrument)
#
# environment (persisted by aescans_setup.sh):
#   AESCANS_HOME  AESCANS_SRC  AESCANS_DATA  PVA_SHELL
#   PVA_IP        instrument address to connect before sourcing (default 192.168.221.105)
#
# How it works: Tcl's `source` takes no arguments, so ::argv is set first, then aescans.tcl is
# sourced, both piped on stdin into the PVA shell. The PVA shell startup reads ONE line from
# stdin at its "Connecting to <ip>, [Enter] to Continue" prompt - the leading blank line below
# answers that prompt. Without it the `set ::argv` line is swallowed and the GUI opens instead.
# ================================================================================================

AESCANS_HOME="${AESCANS_HOME:-$HOME/Sifos/AESCANS}"
AESCANS_SRC="${AESCANS_SRC:-$AESCANS_HOME/src/aescans.tcl}"
AESCANS_DATA="${AESCANS_DATA:-$AESCANS_HOME/pvadata}"
PVA_SHELL="${PVA_SHELL:-$HOME/bin/PowerShell_TCL_5.sh}"
PVA_IP="${PVA_IP:-192.168.221.105}"

if [ ! -f "$AESCANS_SRC" ]; then
    echo "ERROR: $AESCANS_SRC not found (set AESCANS_SRC or run aescans_setup.sh)" >&2
    exit 2
fi
if [ ! -x "$PVA_SHELL" ]; then
    echo "ERROR: PVA shell $PVA_SHELL not found or not executable (set PVA_SHELL)" >&2
    exit 2
fi
if [ $# -eq 0 ]; then
    echo "usage: $(basename "$0") board|cable -n <serial> [options] | -v | -h" >&2
    exit 2
fi

# ---- GUI passthrough : -g/--gui launches the Tk GUI (demo mode if no instrument) ----
GUI=0
for a in "$@"; do
    case "$a" in -g|--gui) GUI=1 ;; esac
done

# ---- build the Tcl argv list : -c forces console mode, default -p injected if not given ----
if [ $GUI -eq 1 ]; then
    ARGV_TCL="-g"
    prev=""
    for a in "$@"; do                                       # carry -t <port> into the GUI launch
        case "$prev" in -t|--test-port) ARGV_TCL="$ARGV_TCL {-t} {$a}" ;; esac
        prev="$a"
    done
else
    ARGV_TCL="-c"
    HAVE_P=0
    for a in "$@"; do
        case "$a" in -p|--path) HAVE_P=1 ;; esac
        ARGV_TCL="$ARGV_TCL {$a}"
    done
    case "$1" in
        -v|--version|-\?|-h|--help) ;;                       # info-only : no data path needed
        *) [ $HAVE_P -eq 0 ] && ARGV_TCL="$ARGV_TCL {-p} {$AESCANS_DATA}" ;;
    esac
fi

# ---- instrument connect : board/cable runs only. GUI and info-only invocations skip it, so
#      the GUI comes up in DEMO/SIMULATE mode when nothing is attached ----
CONNECT_CMDS=""
if [ $GUI -eq 0 ]; then
    case "$1" in
        -v|--version|-\?|-h|--help) ;;
        *) CONNECT_CMDS=$'psa_demo off\npsa '"$PVA_IP" ;;
    esac
fi

# ---- quiet unless -d/--debug : hide the Sifos shell banner and AESCANS startup chatter ----
# aescans.tcl prints AESCANS-CONSOLE-BEGIN once it has decided it is a quiet console run;
# everything before that line is Sifos shell startup noise and is dropped.
VERBOSE=$GUI                      # GUI prints no marker : never filter its output
for a in "$@"; do
    case "$a" in -d|--debug) VERBOSE=1 ;; esac
done

run_shell() {
    # a crashed Sifos shell can leave a stale ~/.tclshrc that blocks the next start
    rm -f "$HOME/.tclshrc"
    # blank first line answers the shell's [Enter] prompt (see header).
    # stderr: PowerShell_TCL_5.sh runs under dash and uses "trap ... SIGHUP" (bash-only name),
    # printing a harmless "trap: SIGHUP: bad trap". Sifos scripts can't be edited, so drop
    # that one line here; all other stderr passes through untouched.
    "$PVA_SHELL" 2> >(grep -v '^trap: SIGHUP: bad trap$' >&2) << EOF

$CONNECT_CMDS
set ::argv [list $ARGV_TCL]
source $AESCANS_SRC
EOF
}

if [ $VERBOSE -eq 1 ]; then
    run_shell
    rc=$?
else
    set -o pipefail
    run_shell | awk '/^AESCANS-CONSOLE-BEGIN$/ {seen=1; next} seen {print; fflush()}
                     END {if (!seen) print "ERROR: AESCANS did not start (run with -d for the shell output)" > "/dev/stderr"}'
    rc=$?
fi

# AESCANS exit codes 0/1/2 pass through (requires PowerShell_TCL_5.sh to propagate tclsh status)
exit $rc
