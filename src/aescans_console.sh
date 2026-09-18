#!/bin/bash
# ================================================================================================
# aescans_console.sh - run an AESCANS test from the command line (no GUI)
# ------------------------------------------------------------------------------------------------
# Directory layout (override with environment variables):
#   AESCANS_HOME   base directory            default: $HOME/Sifos/AESCANS
#   AESCANS_SRC    aescans.tcl location      default: $AESCANS_HOME/src/aescans.tcl
#   AESCANS_DATA   default results path      default: $AESCANS_HOME/pvadata
#   PVA_SHELL      Sifos PVA TCL shell       default: $HOME/bin/PowerShell_TCL_5.sh
#
# usage:
#   aescans_console.sh <board|cable> -n <serial> [-a assembly#] [-j netport] [-p data_path] [-v]
#   aescans_console.sh -? | -h | --help      version + full argument help
#   aescans_console.sh --version
#
#   -n, --number <serial>    RCM / board / cable serial number (required)
#   -a, --assembly <apn>     assembly (part or cable) number
#   -j, --netport <Jxx>      board network port for file naming / results CSV
#   -p, --path <dir>         data output directory (default: $AESCANS_DATA)
#   -v, --verbose            per-step progress
#
# output : RESULT: PASS|FAIL and TEST_TIME: <n> s
# exit   : 0 = PASS, 1 = FAIL, 2 = usage/environment error   (bash standard)
#
# examples:
#   aescans_console.sh board -n 26020187165WH01 -a 820-000064-E -j J50 -v
#   aescans_console.sh cable -n CBL-840-000084-20260902-101500 -a 840-000084
#   aescans_console.sh board -n 26020187165WH01 -p /tmp/bench_trial
#   AESCANS_HOME=/opt/aescans aescans_console.sh board -n 26020187165WH01
#   aescans_console.sh --version
#   echo $?     # 0 on PASS, 1 on FAIL, 2 on usage/environment error
# ================================================================================================
set -o pipefail

AESCANS_HOME="${AESCANS_HOME:-$HOME/Sifos/AESCANS}"
AESCANS_SRC="${AESCANS_SRC:-$AESCANS_HOME/src/aescans.tcl}"
AESCANS_DATA="${AESCANS_DATA:-$AESCANS_HOME/pvadata}"
PVA_SHELL="${PVA_SHELL:-$HOME/bin/PowerShell_TCL_5.sh}"

if [ ! -x "$PVA_SHELL" ]; then echo "ERROR: PVA shell not found: $PVA_SHELL" >&2; exit 2; fi
if [ ! -f "$AESCANS_SRC" ]; then echo "ERROR: aescans.tcl not found: $AESCANS_SRC" >&2; exit 2; fi
if [ $# -lt 1 ]; then
    grep '^# usage' -A12 "$0" | sed 's/^# //'
    exit 2
fi

# clean stale tclshrc (same lesson as the desktop launcher)
rm -f "$HOME/.tclshrc"

# build the Tcl argv list, quoting each argument as a Tcl list element
# (-c makes the headless request explicit; aescans.tcl launches the GUI without it)
TCL_ARGS=" {-c}"
HAVE_PATH=0
for a in "$@"; do
    case "$a" in
        -p|--path) HAVE_PATH=1 ;;
    esac
    TCL_ARGS+=" {$a}"
done

# default data path when -p/--path not given (env-overridable via AESCANS_DATA)
if [ $HAVE_PATH -eq 0 ]; then
    TCL_ARGS+=" {-p} {$AESCANS_DATA}"
fi

# drive the PVA shell over stdin; console mode exits the shell with the test's exit code
"$PVA_SHELL" << EOF
set ::argv [list$TCL_ARGS]
source $AESCANS_SRC
EOF
rc=$?

exit $rc
