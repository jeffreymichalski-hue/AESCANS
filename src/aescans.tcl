# Copyright Apptronik 2026
# AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan
# Apptronik Apollo 2 EtherCAT Physical Layer Test Automation
# ------------------------------------------------------------------------------------------------
# Description: Tk wizard for EtherCAT physical-layer testing with the Sifos PVA-3002 :
#              - Board test    : forced 100BASE-TX link cycles + SNR / PSD / Rx Power (pairs 2 & 3)
#              - Cable test    : autoneg link cycles vs Gbps switch + SNR / PSD / Echo / Crosstalk /
#                                Skew / Rx Power on all pairs
#              - Custom test   : user-selected test set with editable limits, run once / N times /
#                                continuous ("S" key stop), one CSV row per iteration
#              PSD dip detection uses least-squares linear detrending (dip_fit_margin_db gate).
#              DEMO MODE banner is shown on every page when PVA_DEMO is active at the shell.
#              Results output to RFC-4180 .csv files (per-run folders for custom tests) with a
#              Results viewer, per-iteration Summary, and PSD Plot viewer.
#
# Version:     see AESCANS_SCRIPT_REV below (single source of truth, shown on every page)
# Tested on:   Ubuntu Linux 24.04 LTS (workstations AL-0427 / AL-0495)
# Shell:       Sifos PSA/PVA Interactive TCL shell (tclsh-based ; Tk loaded by this script)
# Language:    TCL/Tk 8.6.9 + Ttk (BWidget installed with the Sifos stack ; not required here)
# Instrument:  Sifos PVA-3002 PhyVerification Analyzer @ 192.168.221.105 (static, enp129s0/enp130s0)
# Original     Rev 0.17 JCM 8/2026 AESCANS for Apptronik Apollo 2 on Ubuntu Linux
#------------------------------------------------------------------------------------------------

# -----------------------------------------------------------------------------------------------
# Load Tk for the GUI. The Sifos PSA/PVA TCL shell is tclsh-based and does not preload Tk.
# ttk is used by the progress bar.
# -----------------------------------------------------------------------------------------------
# Tk_Init parses ::argv for X11 options and accepts unique prefixes : "-c" becomes
# "-colormap" and swallows the next word as its value, which segfaults the Sifos-bundled
# Tk when AESCANS is launched via aescans_console.sh. Hide argv while Tk loads, then restore.
set aescans_argv_saved [expr {[info exists ::argv] ? $::argv : {}}]
set ::argv {} ; set ::argc 0
if { [catch {package require Tk} tk_err] } {
    puts "FATAL: Unable to load Tk package required for the AESCANS GUI: $tk_err"
    puts "       Verify Tk is installed for this TCL (e.g. apt install tk8.6) and try again."
    exit
}
catch {package require Ttk}
# hide the default root window; AESCANS uses its own toplevels
catch {wm withdraw .}
set ::argv $aescans_argv_saved ; set ::argc [llength $::argv]
unset aescans_argv_saved

# ---- early console / quiet detection ------------------------------------------------------
# Console runs (aescans_console.sh) are quiet unless -d/--debug : startup DEBUG/INFO chatter
# is suppressed so SPINE sees only the result lines. GUI launches are unaffected.
# AESCANS-CONSOLE-BEGIN is a marker the wrapper uses to strip the Sifos shell banner.
global AESCANS_QUIET
set AESCANS_QUIET 0
if {[llength $::argv]} {
    set aescans_early_console [expr {"-c" in $::argv || "--console" in $::argv || \
        [lindex $::argv 0] in {board cable custom -v --version -? -h --help}}]
    set aescans_early_verbose [expr {"-d" in $::argv || "--debug" in $::argv}]
    if {$aescans_early_console && !$aescans_early_verbose} { set AESCANS_QUIET 1 }
    unset aescans_early_console aescans_early_verbose
}
# aescans_out : informational output honouring quiet mode (results/errors use plain puts)
proc aescans_out { s } {
    global AESCANS_QUIET
    if {!$AESCANS_QUIET} { puts $s }
}
if {$AESCANS_QUIET} { puts "AESCANS-CONSOLE-BEGIN" ; flush stdout }
aescans_out "Running AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan"


# -----------------------------------------------------------------------------------------------
# Sifos instrument calibration check (added 10/2026, no rev change) - runs HERE, immediately
# after Tk loads and before anything else (instrument probe, ping, first page).
# PVA calibration data lives on the PC that performed it (~/Sifos/PSA3000/Cal), so a freshly
# installed PC has none and calibrated measurements such as PSD fail with "command error".
#   mode gui     : dialog - Yes exits AESCANS so the user can calibrate, No continues anyway
#   mode console : prints ERROR lines; caller exits 2 (console runs need a live, calibrated PVA)
# Returns 1 when calibration is present (or the user chose to continue), 0 when AESCANS must stop.
# -----------------------------------------------------------------------------------------------
global SIFOS_CAL_DIR
set SIFOS_CAL_DIR [file join $::env(HOME) Sifos PSA3000 Cal]
proc aescans_cal_log { s } {   ;# puts_log/aescans_out are defined later in the script
    if {[llength [info procs aescans_out]]} { aescans_out $s } else { puts $s }
}
proc aescans_check_calibration { mode } {
    global SIFOS_CAL_DIR
    set isdir   [file isdirectory $SIFOS_CAL_DIR]
    set present [expr {$isdir && [llength [glob -nocomplain -directory $SIFOS_CAL_DIR *]] > 0}]
    if {$present} {
        aescans_cal_log "INFO: Sifos calibration data found : $SIFOS_CAL_DIR"
        return 1
    }
    set why [expr {$isdir ? "directory is empty" : "directory does not exist"}]
    aescans_cal_log "WARNING: Sifos calibration data NOT found : $SIFOS_CAL_DIR ($why)"
    set steps [join {
        "1. Exit AESCANS."
        "2. Launch PVA Interactive (desktop icon, or ~/bin/PVA_Interactive_5.sh)."
        "3. Run the instrument calibration from the Calibrations tab, following the"
        "   calibration procedure in your Sifos PVA instruction manual."
        "4. Relaunch AESCANS."} "\n"]
    if {$mode eq "console"} {
        puts "ERROR: Sifos PVA calibration data not found on this PC : $SIFOS_CAL_DIR ($why)"
        puts "ERROR: calibration is stored on the PC that performed it - a newly installed PC has none"
        foreach s [split $steps "\n"] { puts "ERROR:   $s" }
        return 0
    }
    set answer [tk_messageBox -type yesno -default yes -icon warning \
        -title "AESCANS - Sifos Calibration Missing" \
        -message "Sifos PVA-3002 calibration data was not found on this PC." \
        -detail "Expected location : $SIFOS_CAL_DIR ($why)\n\nThe PVA calibration is stored on the PC that performed it, so a newly installed PC has none. Without it, real-instrument measurements such as PSD fail with 'command error'.\n\n$steps\n\nExit AESCANS now to run the calibration?\n(No = continue anyway - calibrated tests will FAIL)"]
    if {$answer eq "yes"} {
        aescans_cal_log "INFO: user chose to exit AESCANS to run the Sifos calibration"
        return 0
    }
    aescans_cal_log "WARNING: continuing without Sifos calibration data - calibrated tests will fail"
    return 1
}

# launch-time calibration check: GUI dialog, or ERROR + exit 2 for console runs (skipped for -v/-h)
set aescans_cal_mode gui
if {[info exists ::argv] && [llength $::argv]} {
    foreach aescans_a $::argv {
        if {$aescans_a in {-v --version -? -h --help}} { set aescans_cal_mode skip }
    }
    if {$aescans_cal_mode ne "skip" && ("-c" in $::argv || "--console" in $::argv || \
        [lindex $::argv 0] in {board cable custom})} { set aescans_cal_mode console }
}
if {$aescans_cal_mode ne "skip" && ![aescans_check_calibration $aescans_cal_mode]} {
    if {$aescans_cal_mode eq "console"} { exit 2 }
    puts "AESCANS exited. Run the Sifos calibration in PVA Interactive, then source the script again."
    return
}
unset aescans_cal_mode


global DEBUG_LOG_FILE_ENABLE
set DEBUG_LOG_FILE_ENABLE 0 
global PVADATA_DIR
set PVADATA_DIR /home/apptronik/Sifos/AESCANS/pvadata
global PVASCRIPTS_DIR
set PVASCRIPTS_DIR /home/apptronik/Sifos/AESCANS/src
global AESCANS_IMAGES_DIR
set AESCANS_IMAGES_DIR /home/apptronik/Sifos/AESCANS/images

# SIMULATE: 1 = no DUTs; prefill fields, skip pings/relink, fake VeriPHY.
#           0 = real hardware run.
global SIMULATE
# SIMULATE is auto-detected after AESCANS_TEST_PORT is defined below :
#   Sifos live       -> SIMULATE 0 (real instrument test engine)
#   Sifos DEMO mode  -> SIMULATE 1 (simulated test engine)
# Set AESCANS_SIMULATE_OVERRIDE to 0 or 1 to force; leave "" for auto-detect.
set SIMULATE 0
global AESCANS_SIMULATE_OVERRIDE
set AESCANS_SIMULATE_OVERRIDE ""
# AESCANS_SIM_FORCE_FAIL: 0 = alternate PASS/FAIL per run (FAIL runs: 1-3 random steps fail)
#                         1 = every run FAILs (1-3 random steps)
#                         2 = every run FAILs with ALL measurement steps failing
#                         3 = demo cycle : PASS -> low failures (1-3) -> ALL failures -> repeat
global AESCANS_SIM_FORCE_FAIL
set AESCANS_SIM_FORCE_FAIL 3

# Instrument test port for real (SIMULATE 0) board testing
# Sifos test port selection : AESCANS runs on Sifos Test Port 1 ("1,1", default) or
# Test Port 2 ("1,2") - use Port 2 when Port 1 is damaged. Priority, highest first:
#     1. -t / --test-port <1|2>  on the command line (aescans_console.sh -t 2 ...)
#     2. AESCANS_TEST_PORT_NUM=<1|2> environment variable (export it in ~/.bashrc to make a
#        workstation permanent on Port 2)
#     3. the port last chosen in the GUI, remembered in ~/.aescans_test_port
#     4. default 1
# The GUI also offers a Test Port selector on the STEP 2 page, which overrides the above.
global AESCANS_TEST_PORT AESCANS_PORT_NUM aescans_port_arg_err
set AESCANS_TEST_PORT "1,1"
set AESCANS_PORT_NUM 1
set aescans_port_arg_err ""

proc aescans_set_test_port { n } {
    global AESCANS_TEST_PORT AESCANS_PORT_NUM
    if {$n ne "1" && $n ne "2"} { return 0 }
    set AESCANS_PORT_NUM $n
    set AESCANS_TEST_PORT "1,$n"
    return 1
}

# The GUI selection is remembered in ~/.aescans_test_port, so launching from the desktop icon
# comes up on the last port chosen (no environment variable needed). An environment variable
# or -t overrides it.
proc aescans_test_port_file {} {
    if {![info exists ::env(HOME)]} { return "" }
    return [file join $::env(HOME) .aescans_test_port]
}
proc aescans_save_test_port {} {
    global AESCANS_PORT_NUM
    set f [aescans_test_port_file]
    if {$f ne ""} { catch {set fh [open $f w] ; puts $fh $AESCANS_PORT_NUM ; close $fh} }
}
if {![info exists ::env(AESCANS_TEST_PORT_NUM)] || [string trim $::env(AESCANS_TEST_PORT_NUM)] eq ""} {
    set aescans_pf [aescans_test_port_file]
    if {$aescans_pf ne "" && [file readable $aescans_pf]} {
        catch {set fh [open $aescans_pf r] ; set aescans_pv [string trim [read $fh]] ; close $fh ; aescans_set_test_port $aescans_pv}
    }
}
if {[info exists ::env(AESCANS_TEST_PORT_NUM)] && [string trim $::env(AESCANS_TEST_PORT_NUM)] ne ""} {
    if {![aescans_set_test_port [string trim $::env(AESCANS_TEST_PORT_NUM)]]} {
        set aescans_port_arg_err "invalid AESCANS_TEST_PORT_NUM '$::env(AESCANS_TEST_PORT_NUM)' (must be 1 or 2)"
    }
}
# -t/--test-port scanned here, before the instrument probe below, so the probe talks to the
# selected port (a dead Port 1 would otherwise make the probe fail and force SIMULATE)
if {[info exists ::argv]} {
    for {set aescans_i 0} {$aescans_i < [llength $::argv]} {incr aescans_i} {
        if {[lindex $::argv $aescans_i] in {-t --test-port}} {
            set aescans_tv [lindex $::argv [expr {$aescans_i + 1}]]
            if {[aescans_set_test_port $aescans_tv]} {
                set aescans_port_arg_err ""
            } else {
                set aescans_port_arg_err "invalid test port '$aescans_tv' for -t/--test-port (must be 1 or 2)"
            }
        }
    }
}

# Board test PASS criteria : embedded defaults, overridden by board_test_criteria.tcl if present
global AESCANS_BOARD_CRITERIA
set AESCANS_BOARD_CRITERIA {
    link_test { cycles 10 speed_mbps 100 duplex full gap_ms 100 link_timeout_sec 5 max_link_time_ms 2500 max_avg_link_ms 2500 }
    snr       { pairs {2 3} avg 1 min_snr_db 30 }
    psd       { pairs {2 3} start_mhz 1 stop_mhz 100 avg 8 min_psd_db -5 near_min_margin_db 5 near_min_freq_mhz 85 dip_recovery_db 0.5 dip_fit_margin_db 0.5 }
    rx_power  { pairs {2 3} min_rx_db -5 }
}
# external criteria file overrides the embedded defaults when present (silent either way)
catch {source [file join $PVASCRIPTS_DIR board_test_criteria.tcl]}

# Cable test PASS criteria : embedded defaults, overridden by cable_test_criteria.tcl if present
global AESCANS_CABLE_CRITERIA
set AESCANS_CABLE_CRITERIA {
    link_test { cycles 10 gap_ms 100 link_timeout_sec 10 expected_speed 1000 max_link_time_ms 5000 max_avg_link_ms 5000 }
    snr       { pairs {1 2 3 4} avg 1 min_snr_db 30 }
    psd       { pairs {1 2 3 4} start_mhz 1 stop_mhz 100 avg 8 min_psd_db -5 near_min_margin_db 5 near_min_freq_mhz 85 dip_recovery_db 0.5 dip_fit_margin_db 0.5 }
    echo      { pairs {1 2 3 4} avg 1 max_echo_db -22 }
    xtalk     { pair_groups {12 13 14 23 24 34} avg 1 max_xtalk_db -35 }
    skew      { pairs {1 2 3 4} max_skew_ns 8 }
    rx_power  { pairs {1 2 3 4} min_rx_db -5 }
}
catch {source [file join $PVASCRIPTS_DIR cable_test_criteria.tcl]}

# PVA_DEMO running at the TCL shell puts every page into DEMO MODE (orange banner)
global AESCANS_DEMO_MODE
set AESCANS_DEMO_MODE 0

# ---- SIMULATE auto-detect : probe the instrument ----
# Demo mode answers every pva_* command with "Not Supported by PSA Test Blades!";
# a live instrument returns real link-monitor status. No connection at all also means
# real testing is impossible, so simulation is used with a warning.
# manual demo-banner override : set to 1/0 before sourcing to force the banner state
global AESCANS_DEMO_OVERRIDE
if {![info exists AESCANS_DEMO_OVERRIDE]} { set AESCANS_DEMO_OVERRIDE "" }

# unique test (run) number : file-backed monotonic counter shared by ALL test types.
# Every real run (board / cable / custom) gets the next number ; simulated runs get "SIM".
# The number appears on the STEP 4 pages, in the Results viewer, and in every CSV.
global AESCANS_RUN_COUNTER_FILE aescans_run_number
set AESCANS_RUN_COUNTER_FILE [file join $PVADATA_DIR "aescans_run_counter.txt"]
set aescans_run_number "SIM"
proc aescans_next_run_number {} {
    global AESCANS_RUN_COUNTER_FILE
    set n 0
    catch {
        set fh [open $AESCANS_RUN_COUNTER_FILE r]
        set n [string trim [read $fh]]
        close $fh
    }
    if {![string is integer -strict $n]} { set n 0 }
    incr n
    if {[catch {
        file mkdir [file dirname $AESCANS_RUN_COUNTER_FILE]
        set fh [open $AESCANS_RUN_COUNTER_FILE w]
        puts $fh $n
        close $fh
    } werr]} {
        puts "WARNING: run counter not writable ($werr) - using timestamp run number"
        set n [clock seconds]
    }
    return $n
}

# probe the instrument and set SIMULATE + AESCANS_DEMO_MODE. Called at source time AND at
# every STEP 1 display, so reconnecting the instrument mid-session (psa <ip>) is picked up
# without re-sourcing - a run is only real when the instrument answers at that moment.
proc aescans_probe_instrument {} {
    global SIMULATE AESCANS_DEMO_MODE AESCANS_SIMULATE_OVERRIDE AESCANS_DEMO_OVERRIDE
    global AESCANS_TEST_PORT
    set rc [catch {pva_link_mon $AESCANS_TEST_PORT stat} probe]
    aescans_out "INFO: instrument probe on test port $AESCANS_TEST_PORT (rc=$rc) : $probe"
    # demo markers can arrive as a RESULT or as an ERROR message, from the PVA demo layer
    # ("Not Supported by PSA Test Blades") or a PSA-DEMO shell (replies carrying DEMO)
    set uc [string toupper $probe]
    set demo [expr {[string first "DEMO" $uc] >= 0 || \
                    [string first "NOT SUPPORTED BY PSA TEST BLADES" $uc] >= 0}]
    set AESCANS_DEMO_MODE 0
    if {$AESCANS_SIMULATE_OVERRIDE ne ""} {
        set SIMULATE $AESCANS_SIMULATE_OVERRIDE
        aescans_out "INFO: SIMULATE forced to $SIMULATE by AESCANS_SIMULATE_OVERRIDE"
        if {$demo} { set AESCANS_DEMO_MODE 1 }
    } elseif {$demo} {
        set SIMULATE 1
        set AESCANS_DEMO_MODE 1
        aescans_out "INFO: Sifos shell is in DEMO mode - SIMULATE 1 (exit, pva_demo OFF + psa <ip> for real tests)"
    } elseif {$rc} {
        set SIMULATE 1
        aescans_out "WARNING: instrument probe failed - SIMULATE 1 (connect with : psa <ip>)"
    } else {
        set SIMULATE 0
        aescans_out "INFO: Sifos live instrument detected - SIMULATE 0 (real test engines active)"
    }
    if {$AESCANS_DEMO_OVERRIDE ne ""} {
        set AESCANS_DEMO_MODE $AESCANS_DEMO_OVERRIDE
        aescans_out "INFO: DEMO MODE banner forced to $AESCANS_DEMO_MODE by AESCANS_DEMO_OVERRIDE"
    }
    aescans_out "INFO: SIMULATE = $SIMULATE   AESCANS_DEMO_MODE = $AESCANS_DEMO_MODE"
}
aescans_probe_instrument
global systemTime

if {$DEBUG_LOG_FILE_ENABLE} {
    set filename_datetime [clock format $systemTime -format %Y%m%d_%H%M]
    set filename_debuglog [concat "$PVADATA_DIR/" $filename_datetime "_MAT3B_sifos_debug.log"]
    regsub -all { } $filename_debuglog {} filename_debuglog

    global log
    set log [ open $filename_debuglog a+ ]
    puts "Debug Execution Log File : $filename_debuglog"
} 

# -----------------------------------------------------------------------------------------------
# Name : puts_log 
# Description : writes output to log or console (if the file is "")
# Parmmeters : log file : name the log file to write 
# Returns : none
# -----------------------------------------------------------------------------------------------
proc puts_log { log_str } {
    global DEBUG_LOG_FILE_ENABLE
    global log

    if {$DEBUG_LOG_FILE_ENABLE==1} {
        puts $log $log_str
        flush $log
    } else {
        aescans_out $log_str
    }    
}    

puts_log ""

# -----------------------------------------------------------------------------------------------
puts_log "DEBUG: close_log{...}"
# -----------------------------------------------------------------------------------------------
# Name : close_log  
# Description : closes the log file if it is open 
# Parmmeters : none
# Returns : none
# -----------------------------------------------------------------------------------------------
proc close_log {} {
    global DEBUG_LOG_FILE_ENABLE
    global log

    if {$DEBUG_LOG_FILE_ENABLE==1} {
        close $log 
    }
}    

# -----------------------------------------------------------------------------------------------
puts_log "DEBUG: Constant definitions ..."
# -----------------------------------------------------------------------------------------------
# CONSTANTS
# -----------------------------------------------------------------------------------------------

# This script revision 
global UHPASS_SCRIPT_REV 
set UHPASS_SCRIPT_REV 0.34-RC1

#Schema (version) number of the data output generation format 
global UHPASS_DATA_SCHEMA 
set UHPASS_DATA_SCHEMA 2

# -----------------------------------------------------------------------------------------------
# AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan : script parameters
# -----------------------------------------------------------------------------------------------
# AESCANS script revision
global AESCANS_SCRIPT_REV
set AESCANS_SCRIPT_REV 0.83

# Number of link/re-link repetitions at EACH speed x master/slave x MDI/MDI-X configuration
# (Phase 1 repetitive link test). 100% of links must succeed or the link test FAILS and
# the Phase 2 measurement test is not run.
global LINKS_PER_CONFIG
set LINKS_PER_CONFIG 10

# Dwell time between link cycles in seconds (Phase 1 repetitive link test)
global DWELL_TIME_SEC
set DWELL_TIME_SEC 2

# Device Under Test types
global DUT_TYPE_BOARD
set DUT_TYPE_BOARD      "System Board"
global DUT_TYPE_CABLE
set DUT_TYPE_CABLE      "System Cable"
global DUT_TYPE_CUSTOM
set DUT_TYPE_CUSTOM     "Custom Test"

# STEP 1 system component barcodes (scanned once at startup)
global aescans_sys_employee   ; set aescans_sys_employee ""
global aescans_sys_robot      ; set aescans_sys_robot ""
global aescans_sys_rcm        ; set aescans_sys_rcm ""
global aescans_sys_head       ; set aescans_sys_head ""
global aescans_sys_left_arm   ; set aescans_sys_left_arm ""
global aescans_sys_right_arm  ; set aescans_sys_right_arm ""
global aescans_sys_left_leg   ; set aescans_sys_left_leg ""
global aescans_sys_right_leg  ; set aescans_sys_right_leg ""
global aescans_sys_left_foot  ; set aescans_sys_left_foot ""
global aescans_sys_right_foot ; set aescans_sys_right_foot ""

# Custom Test configuration defaults (STEP 2 custom page)
global aescans_cust_include_link ; set aescans_cust_include_link 1
global aescans_cust_speed        ; set aescans_cust_speed auto
global aescans_cust_duplex       ; set aescans_cust_duplex auto
global aescans_cust_polarity     ; set aescans_cust_polarity auto
global aescans_cust_gig          ; set aescans_cust_gig auto
global aescans_cust_cycles       ; set aescans_cust_cycles 10
global aescans_cust_snr          ; set aescans_cust_snr 1
global aescans_cust_psd          ; set aescans_cust_psd 1
global aescans_cust_echo         ; set aescans_cust_echo 0
global aescans_cust_xtalk        ; set aescans_cust_xtalk 0
global aescans_cust_power        ; set aescans_cust_power 1
global aescans_cust_skew         ; set aescans_cust_skew 0
global aescans_cust_avg          ; set aescans_cust_avg 8
global aescans_cust_runmode      ; set aescans_cust_runmode once
global aescans_cust_runtimes     ; set aescans_cust_runtimes 10
global aescans_cust_test_name    ; set aescans_cust_test_name ""
global aescans_cust_test_desc    ; set aescans_cust_test_desc ""
global aescans_cust_test_num     ; set aescans_cust_test_num 1
global aescans_cust_replace_ok   ; set aescans_cust_replace_ok 0
# Custom test editable limits (STEP 2 entries) : defaults match cable criteria
global aescans_cust_lim_snr      ; set aescans_cust_lim_snr 30
global aescans_cust_lim_psd      ; set aescans_cust_lim_psd -5
global aescans_cust_lim_echo     ; set aescans_cust_lim_echo -22
global aescans_cust_lim_xtalk    ; set aescans_cust_lim_xtalk -35
global aescans_cust_lim_rx       ; set aescans_cust_lim_rx -5
global aescans_cust_lim_skew     ; set aescans_cust_lim_skew 8
global aescans_cust_lim_linkms   ; set aescans_cust_lim_linkms 5000
global aescans_cust_stop         ; set aescans_cust_stop 0
global aescans_cu_live_speed     ; set aescans_cu_live_speed ""
# custom PSD per-iteration file naming + last-run context for the Results / PSD Plot viewers
global aescans_cu_psd_prefix     ; set aescans_cu_psd_prefix ""
global aescans_cu_last_run_dir   ; set aescans_cu_last_run_dir ""
global aescans_cu_last_tn        ; set aescans_cu_last_tn ""
global aescans_network_port     ; set aescans_network_port ""

# Selected DUT type (set by aescans_dut_select_dialog)
global aescans_dut_type
set aescans_dut_type ""

# DUT identity collected on the context-sensitive STEP 2 pages
global aescans_part_number
set aescans_part_number ""
global aescans_serial_number
set aescans_serial_number ""
global aescans_board_type
set aescans_board_type "NONE"
global aescans_cable_type
set aescans_cable_type "NONE"
global aescans_cable_id
set aescans_cable_id ""
global aescans_cable_number
set aescans_cable_number ""
global aescans_cable_scan
set aescans_cable_scan ""

# Screen size dimension of the AESCANS entry (DUT select) dialog in (pixels)
global AESCANS_ENTRY_DIALOG_GEOMETRY
set AESCANS_ENTRY_DIALOG_GEOMETRY "900x760+5+5"

# The number  of Veriphy test retries if SIFOS throws an exception during test execution
global TEST_RUN_ENABLE
set TEST_RUN_ENABLE 1

# The number of Phy Relink reties if a physical link is not established  
global MAX_TEST_RETRIES 
set MAX_TEST_RETRIES 5

# Timeout for testing 
global TIMEOUT_TEST 
set TIMEOUT_TEST 10

# Connection link speed
global LINK_SPEED
set LINK_SPEED 100

# Prints to console a message when relink retries are required (0 - disabled, 1 enabled)
global MAX_RELINK_RETRIES 
set MAX_RELINK_RETRIES 4

# Timeout for relinking 
global TIMEOUT_RELINK 
set TIMEOUT_RELINK 5

# Controls debug log information to the console
global PUTS_RETRIES_ENABLE
set PUTS_RETRIES_ENABLE 0 

global PING_COUNT
set PING_COUNT 10

# Time for each tick on the progressbar in (ms)
global PROGRESSBAR_INCREMENT_TIME
set PROGRESSBAR_INCREMENT_TIME 1200

# Time for to all Sifos instrument to change connection mode (ms)
global SIFOS_MODE_RECONNECT_TIME
set SIFOS_MODE_RECONNECT_TIME  2000 

# Screen size dimension of the Main Test Information Dialog in (pixels)
global SIFOS_TEST_INFO_DIALOG_GEOMETRY
set SIFOS_TEST_INFO_DIALOG_GEOMETRY "1070x845+5+5"

# Screen Size dimension of the Progressbar Dialog
global PROGRESSBAR_DIALOG_GEOMETRY
set PROGRESSBAR_DIALOG_GEOMETRY "715x400+15+15"

# Sifos instrument default IP address
global SIFOS_INSTRUMENT_IP_ADDRESS 
set SIFOS_INSTRUMENT_IP_ADDRESS "192.168.221.105"

# Uhnder radar default IP Address (IP Address for part Sku 0)
global UHNDER_ORBEA_DEFAULT_IP_ADDRESS
set UHNDER_ORBEA_DEFAULT_IP_ADDRESS 192.168.97.1

# Uhnder Orbea Quill Radar IP address prefix
global UHNDER_ORBEA_IP_ADDRESS_BASE
set UHNDER_ORBEA_IP_ADDRESS_BASE 169.254.0.

# Uhnder Orbea Quill Radar IP address base (IP Addresses: Sku 1: 169.254.0.60, Sku 2: 169.254.0.61, Sku 3: 169.254.0.62)
global UHNDER_ORBEA_IP_ADDRESS_START_ADDR 
set UHNDER_ORBEA_IP_ADDRESS_START_ADDR 60

# ------------------------------------------------------------------------------------------
puts_log "DEBUG: Error codes ..." 
# -----------------------------------------------------------------------------------------------
# ERROR CODES 
# -----------------------------------------------------------------------------------------------
global RET_OK 
set RET_OK                                   0 

global RET_ERR
set RET_ERR                                 -1

global SIFOS_EXISTS_ERR
set SIFOS_EXIST_ERR                          -2
 
global SIFOS_PING_ERR
set SIFOS_PING_ERR                           -3

global RADAR_1_PING_ERR
set RADAR_1_PING_ERR                         -4

global RADAR_2_PING_ERR
set RADAR_2_PING_ERR                         -5

global RADAR_1_MAC_ERR
set RADAR_1_MAC_ERR                         -6

global RADAR_2_MAC_ERR
set RADAR_2_MAC_ERR                         -7

global RADARS_REVERSED_ERR
set RADARS_REVERSED_ERR                      -8

global RADAR_1_SERIAL_NUMBER_ERR
set RADAR_1_SERIAL_NUMBER_ERR                 -9

global RADAR_2_SERIAL_NUMBER_ERR
set RADAR_2_SERIAL_NUMBER_ERR                 -10

global RADAR_1_PART_NUMBER_ERR
set RADAR_1_PART_NUMBER_ERR                   -11

global RADAR_2_PART_NUMBER_ERR
set RADAR_2_PART_NUMBER_ERR                   -12

global RADAR_1_MAC_ADDRESS_ERR
set RADAR_1_MAC_ADDRESS_ERR                   -13

global RADAR_2_MAC_ADDRESS_ERR
set RADAR_2_MAC_ADDRESS_ERR                  -14

global RADAR_1_PHY_ERR
set RADAR_1_PHY_ERR                         -15

global RADAR_2_PHY_ERR
set RADAR_2_PHY_ERR                         -16

global RELINK_MODE_ERR                  
set RELINK_MODE_ERR                         -17      

global VERIPHY_TEST_ERR                  
set VERIPHY_TEST_ERR                        -18

global VERIPHY_TIMEOUT_ERR                  
set VERIPHY_TIMEOUT_ERR                      -19
                  
global VERIPHY_REPORT_PARSE_ERR                  
set VERIPHY_REPORT_PARSE_ERR                  -20                  

global FOXLINK_STARTUP_SCRIPT_ERR 
set FOXLINK_STARTUP_SCRIPT_ERR                -21

global FOXLINK_TEST_START_SCRIPT_ERR 
set FOXLINK_TEST_START_SCRIPT_ERR              -22

global FOXLINK_TEST_END_SCRIPT_ERR 
set FOXLINK_TEST_END_SCRIPT_ERR               -23

global RESULT_FILE_CREATE_ERR                
set RESULT_FILE_CREATE_ERR                    -24                   

global RESULT_FILE_LOCKED_ERR                
set RESULT_FILE_LOCKED_ERR                    -25                   

global RESULT_FILE_WRITE_ERR                
set RESULT_FILE_WRITE_ERR                     -26                   

global LOG_FILE_CREATE_ERR                
set LOG_FILE_CREATE_ERR                      -27                   

global LOG_FILE_LOCKED_ERR                
set LOG_FILE_LOCKED_ERR                      -28                   

global LOG_FILE_WRITE_ERR                
set LOG_FILE_WRITE_ERR                       -29                  

global RELINK_MODE_ERR                
set RELINK_MODE_ERR                         -30                  

global PING_TIMEOUT_ERR                                   
set PING_TIMEOUT_ERR                        -100

global PING_UNREACHABLE_ERR                  
set PING_UNREACHABLE_ERR                     -101


# -----------------------------------------------------------------------------------------------
puts_log "DEBUG: Error messages ..."
# -----------------------------------------------------------------------------------------------
# ERROR MESSAGES
# -----------------------------------------------------------------------------------------------
global NORMAL_ERROR
set NORMAL_ERROR                             "MAT3B SIFOS TEST STATION ERROR!"

global FATAL_ERROR
set FATAL_ERROR                              "MAT3B SIFOS TEST STATION FATAL ERROR!"

global WARNING
set WARNING                                 "MAT3B SIFOS TEST STATION WARNING"

global SIFOS_EXISTS_ERR_MSG
set SIFOS_EXIST_ERR_MSG                      "Sifos Instrument not communicating!\n\nCheck Sifos Demo Mode not Checked\nCheck Sifos Ethernet Cable\nCheck Computer Ethernet Cable\nCheck Sifos Power\nCheck Ethernet Switch Power\nCheck TCP/IP Address and Ranges"

global SIFOS_UNKNOWN_PING_ERR_MSG
set SIFOS_UNKNOWN_PING_ERR_MSG                 "Sifos Instrument Unknown Ping Error!\n\nCheck Sifos Ethernet Cable\nCheck Computer Ethernet Cable\nCheck Sifos Power\nCheck Ethernet Switch Power\nCheck TCP/IP Address and Ranges"

global SIFOS_PING_TIMEOUT_ERR_MSG
set SIFOS_PING_TIMEOUT_ERR_MSG                "Sifos Instrument Unknown Ping Error!\n\nCheck Sifos Ethernet Cable\nCheck Computer Ethernet Cable\nCheck Sifos Power\nCheck Ethernet Switch Power\nCheck TCP/IP Address and Ranges"

global RADAR_1_PING_ERR_MSG
set RADAR_1_PING_ERR_MSG                     "Radar 1 Ping Error!\n\nCheck Radar Ethernet Cable\nCheck Computer Ethernet Cable\nCheck Radar Power\nCheck Ethernet Switch Power\n\nThe Radar may not be working!"

global RADAR_2_PING_ERR_MSG
set RADAR_2_PING_ERR_MSG                     "Radar 2 Ping Error!\n\nCheck Radar Ethernet Cable\nCheck Computer Ethernet Cable\nCheck Radar Power\nCheck Ethernet Switch Power\n\nThe Radar may not be working!"

global RADAR_1_MAC_ERR_MSG
set RADAR_1_MAC_ERR_MSG                      "Radar 1 MAC Address(ID) Error!\n\nRadar Ethernet Mac Address did not match the barcode label\n\nRadar configuration or 2D barcode label may not be correct!"

global RADAR_2_MAC_ERR_MSG
set RADAR_2_MAC_ERR_MSG                      "Radar 2 MAC Address(ID) Error!\n\nRadar Ethernet Mac Address did not match the barcode label\n\nRadar configuration or 2D barcode label may not be correct!"

global RADARS_REVERSED_ERR_MSG
set RADARS_REVERSED_ERR_MSG                   "Radar 1 & 2 Reversal Error!\n\nRadar Ethernet Mac Address did switched\n\nReverse Radars!"

global RADAR_1_SERIAL_NUMBER_ERR_MSG            
set RADAR_1_SERIAL_NUMBER_ERR_MSG              "Radar 1 Serial Number Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!"  

global RADAR_2_SERIAL_NUMBER_ERR_MSG            
set RADAR_2_SERIAL_NUMBER_ERR_MSG              "Radar 2 Serial Number Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!"  

global RADAR_1_PART_NUMBER_ERR_MSG            
set RADAR_1_PART_NUMBER_ERR_MSG               "Radar 1 Part Number Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!\nCheck the Sku (last number)"  

global RADAR_2_PART_NUMBER_ERR_MSG            
set RADAR_2_PART_NUMBER_ERR_MSG              "Radar 2 Part Number Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!\nCheck the Sku (last number)"  

global RADAR_1_MAC_ADDRESS_ERR_MSG            
set RADAR_1_MAC_ADDRESS_ERR_MSG               "Radar 1 MAC Address Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!"  

global RADAR_2_MAC_ADDRESS_ERR_MSG            
set RADAR_2_MAC_ADDRESS_ERR_MSG               "Radar 2 MAC Address Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!"

global RADAR_1_PHY_ERR_MSG            
set RADAR_1_PHY_ERR_MSG                      "Radar 1 Phy Part Number Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!"  

global RADAR_2_PHY_ERR_MSG            
set RADAR_2_PHY_ERR_MSG                      "Radar 2 Phy Part Number Invalid Error!\n\nTry to re-barcode scan\nLabel could be wrong!"

global SIFOS_THRU_MODE_ERR_MSG
set SIFOS_THRU_MODE_ERR_MSG                   "Sifos Instrument Through Mode Link Error!\n\nCheck Sifos Ethernet Cables\nCheck Sifos power\nCheck Ethernet Switch Cables\nCheck Ethernet Switch Power"

global SIFOS_PHY_MODE_ERR_MSG
set SIFOS_PHY_MODE_ERR_MSG                   "Sifos Instrument Phy Mode Link Error!\n\nCheck Sifos Ethernet Cables\nCheck Sifos power\nCheck Ethernet Switch Cables\nCheck Ethernet Switch Power"

global VERIPHY_ERR_MSG               
set VERIPHY_ERR_MSG                         "Veriphy Test Error!\n\nSifos Veriphy Test Error!\nResults of the Test are not logged!\nRerun test!\n\nIf the error repeats contact Uhnder support!"  

global VERIPHY_TIMEOUT_ERR_MSG               
set VERIPHY_TIMEOUT_ERR_MSG                  "Veriphy Test Error!\n\nSifos Veriphy Test Error!\nResults of the Test are not logged!\nRerun test!\n\nIf the error repeats contact Uhnder support!"  

global VERIPHY_REPORT_PARSE_ERR_MSG               
set VERIPHY_REPORT_PARSE_ERR_MSG              "Veriphy Report Parsing Error!\n\Sifos Veriphy Report Parse Error!\nResults of the Test are not logged!\nRerun test!\n\nIf the error repeats contact Uhnder support!"  

global FOXLINK_STARTUP_SCRIPT_ERR_MSG
set FOXLINK_STARTUP_SCRIPT_ERR_MSG            "Foxlink Factory Link Startup Transaction Error!\n\Communcations or Script Error!\nCheck the Foxlink Network Connection!\nCheck the Foxlink Configuration File\n\nIf the error repeats check Foxlink server\nThen contact Uhnder support!"  

global FOXLINK_TEST_START_SCRIPT_ERR_MSG
set FOXLINK_TEST_START_SCRIPT_ERR_MSG          "Foxlink Factory Link Test Start Transaction Error!\n\Communcations or Script Error!\nCheck the Foxlink Network Connection!\nCheck the Foxlink Configuration File\n\nIf the error repeats check Foxlink server\nThen contact Uhnder support!"  

global FOXLINK_TEST_END_SCRIPT_ERR_MSG
set FOXLINK_TEST_END_SCRIPT_ERR_MSG            "Foxlink Factory Link Test End Transaction Error!\n\Communcations or Script Error!\nCheck the Foxlink Network Connection!\nCheck the Foxlink Configuration File\n\nIf the error repeats check Foxlink server\nThen contact Uhnder support!"  

global RESULT_FILE_CREATE_ERR_MSG              
set RESULT_FILE_CREATE_ERR_MSG                "Sifos Result File Create Error!\n\nCheck for disk space\nCheck if File Exists!\n\nIf the error repeats contact Uhnder support!"

global RESULT_FILE_LOCKED_ERR_MSG              
set RESULT_FILE_LOCKED_ERR_MSG                "Sifos Result File Locked Error!\n\nSifos Result File is Open!\nClose the file!\nIf the error re-occurs then reboot\n\nif error repeats contact Uhnder support!"

global RESULT_FILE_WRITE_ERR_MSG              
set RESULT_FILE_WRITE_ERR_MSG                "Sifos Result File Write Error!\n\nSifos Test Result Not Saved!\nClose the file!\nIf the error re-occures then reboot\n\nif error repeats contact Uhnder support!"

global LOG_FILE_CREATE_ERR_MSG              
set LOG_FILE_CREATE_ERR_MSG                  "Debug Log File Create Error!\n\nCheck for disk space\nCheck if File Exists!\n\nIf the error repeats contact Uhnder support!"

global LOG_FILE_LOCKED_ERR_MSG              
set LOG_FILE_LOCKED_ERR_MSG                  "Debug Log File Locked Error!\n\nSifos Result File is Open!\nClose the file!\nIf the error re-occurs then reboot\n\nif error repeats contact Uhnder support!"

global LOG_FILE_WRITE_ERR_MSG              
set LOG_FILE_WRITE_ERR_MSG                   "Debug Log File Write Error!\n\nClose the file!\nIf the error re-occures then reboot\n\nif error repeats contact Uhnder support!"

global RELINK_MODE_ERR_MSG
set RELINK_MODE_ERR_MSG                     "Sifos Relink Mode Error!\n\nCheck Radar Ethernet Cable\nCheck Computer Ethernet Cable\nCheck Radar Power\nCheck Ethernet Switch Power\n\nThe Radar may not be working!"


# ------------+-----------------------------------------------------------------------------------
puts_log "DEBUG: Global variables ..."
# -----------------------------------------------------------------------------------------------
# Global variables
# -----------------------------------------------------------------------------------------------
global port1
set port1 1,1

global port2
set port2 1,2

global veriphy_test_speed
set veriphy_test_speed "100"

global phyid
set phyid "KSZ9131RNX"

global progress_value
set progress_value 0

global progress_bar_enable
set progress_bar_enable 0

global radar_1_result
set radar_1_result "NA" 

global radar_1_result_serial_number 
set radar_1_result_serial_number -1

global radar_2_result
set radar_2_result "NA" 

global radar_2_result_serial_number 
set radar_2_result_serial_number -1

global valid_sifos_test_results
set valid_sifos_test_results { OK GOOD MARGINAL FAIL }

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: uniqkey{} Procedure"
#----------------------------------------------------------------------------------------------
# Name : uniqkey 
# Description : generate a unique data record key
# Parmmeters : none
# Returns : none
# -----------------------------------------------------------------------------------------------
proc sim_veriphy_report {} {
    set L [list]
    lappend L "VeriPHY Report (SIMULATED - no DUT)"
    lappend L "Port 1,1 1,2"
    lappend L "--------------------------------"
    lappend L "Link GOOD GOOD"
    lappend L "Link Success Rate GOOD GOOD"
    lappend L "Link Stability 100 100"
    lappend L "Pair 2 SNR 35.2 35.2"
    lappend L "-- tx --"
    lappend L "Tx GOOD GOOD"
    lappend L "Pair 2 Vpk-pk 2.1 2.1"
    lappend L "Pair 2 PSD 50KHz -50.3 -50.3"
    lappend L "Pair 2 PSD 62.5MHz -62.5 -62.5"
    lappend L "-- rx --"
    lappend L "Rx GOOD GOOD"
    lappend L "Rx Integrity Rate 100 100"
    lappend L "Total Test Time 5"
    return [join $L "\n"]
}

proc uniqkey { } {
     set key   [ expr { pow(2,31) + [ clock clicks ] } ]
     set key   [ string range $key end-8 end-3 ]
     set key   [ clock seconds ]$key
     return $key
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: isdecimal{...} Procedure"
#----------------------------------------------------------------------------------------------
# Name : isdecimal 
# Description : Check to see if values is a decimal number
# Parmmeters : value
# Returns : value if decimal
#         : "" if not a number 
# -----------------------------------------------------------------------------------------------
proc isdecimal { value } {
    # recognizes all numbers with a mantissa, since only decimal representations are allowed.
    set value [string trim $value]
    if {
    [expr {
        [string is double -strict $value]
        && (
            ![string is entier $value]
            ||
            ![regexp {^\s*[+-]*?0[bBoOxX]?} $value]
        )}]
    } {
        return 1
    }

    # account for 0-padded decimal integers
    regsub {^([+-])*0*([^[:space:]]*)$} $value {\1\2} value
    if {[string is double $value]} {
        return 1
    } else {
        return 0
    }   
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: sleep{...} Procedure"
# -----------------------------------------------------------------------------------------------
# Name : sleep 
# Description : waits for specified # milisecond (not precise in TCL)
# Parmmeters : ms - number of miliseconds to waits
# Returns : none
# -----------------------------------------------------------------------------------------------
proc sleep { ms } {
     set uniq [ uniqkey ]
     set ::__sleep__tmp__$uniq 0
     after $ms set ::__sleep__tmp__$uniq 1
     vwait ::__sleep__tmp__$uniq
     unset ::__sleep__tmp__$uniq
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: relink_port{...} Procedure"
# -----------------------------------------------------------------------------------------------
# Name : relink_port 
# Description : PHY Relink the SIFOS and DUT Ethernet ports
# Parmmeters : aport      : Sifos Slot and Port 
#            : atimeout    : number time to try relink before giving up (2s per try)
#            : aspeed : connection link speed (100Mbps 1000Mbps)
# Returns : none (TODO JCM Add return code)
# -----------------------------------------------------------------------------------------------
 proc relink_port { aport atimeout } {
    global MAX_RELINK_RETRIES
    global PUTS_RETRIES_ENABLE
    
    # relink port
    puts_log "relink port ..."
    
    # Block comment to remove Catch Exception Handler for DEBUG
    # ----------------------------------------------------------        
    set relink_complete 0
    set relink_retry 1  

    # JCM commented out because pva speed returns a link state and in "through" mode 
    # pva_speed $aport $aspeed duplex full arm
 
    puts_log "DEBUG: Link Procedure While Section"
 
    while {$relink_complete == 0} {  
        if { [catch {
    # ----------------------------------------------------------        

            set relink_results [pva_relink $aport]
            set relink_complete 1
            set link_state ""
            while {$link_state!="LINKED"} {
                sleep 2000
                incr sleep_count
                if {$sleep_count>$atimeout} {
                    # TODO JCM Add return code
                    puts_log "relink timeout"
                    return
                } else {
                    set link_state [pva_get_link_state]     
                }
            }

        # Block comment to remove Catch Exception Handler for DEBUG
        # ----------------------------------------------------------        
        } err ] } {
            if {$PUTS_RETRIES_ENABLE==1} {
                puts_log "relink test failure: $relink_retry"
            }   
            if {$relink_retry > $MAX_RELINK_RETRIES} {
                puts_log "Max Retries: $MAX_RELINK_RETRIES Executed: Ending test!  Not complete!"
                return
            } else {
                if {$PUTS_RETRIES_ENABLE==1} {
                    puts_log "relink test retrying ..."
                }       
                incr relink_retry
            }   
        }   
    }   
    # ----------------------------------------------------------        
        
    # get relink state   
    set link_state [pva_get_link_state] 
    set link_speed [pva_get_link_speed]
    set link_gig_mode [pva_get_gig_state]
    if {$link_speed == 1000} {
        puts_log "Achieved link state: $link_state, link speed: $link_speed link, link_gig_mode: $link_gig_mode" 
    } else {
        puts_log "Achieved link state: $link_state, link speed: $link_speed link"  
    }
    # TODO JCM add time relink code     
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: set_relink_mode{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : set_relink_port_mode 
# Description : Configure the SIFOS instrument for through (thru) port communications with the Radar 
# Parameters : aport      : Sifos Slot and Port 
#            : atimeout    : number time to try relink before giving up (2s per try)
#            : aspeed : connection link speed (100Mbps 1000Mbps)
#            : amode  : "phy" for testing, "through" for radar communications     
# Returns    : -30 RELINK_PORT_ERR     
#            : 0   RET_OK            
# -----------------------------------------------------------------------------------------------
proc set_relink_mode {aport atimeout aspeed amode} {
    global RET_OK
    global RELINK_MODE_ERR
    global MAX_RELINK_RETRIES
    global SIMULATE
    if {$SIMULATE} { return $RET_OK }

    # Block comment to remove Catch Exception Handler for DEBUG
    # ----------------------------------------------------------        
    set relink_complete 0
    set sleep_count 0
    set retry 0 

    if { [catch {
        pva_connect $aport phy           
        set link_state [pva_speed $aport $aspeed]
        if { $link_state eq LINKED } {
            set relink_complete 1
        }  

        while {$relink_complete == 0} {
            set link_state [pva_get_link_state] 
            if { $link_state eq LINKED } {
                set relink_complete 1
            }  
            incr retry
            if {$retry eq $MAX_RELINK_RETRIES} {
                puts_log "DEBUG: Maximum Retries: $retry used Set Relink Mode!"
                set answer [tk_messageBox -type retrycancel -default retry -icon error -title $NORMAL_ERROR -detail $RELINK_MODE_ERR_MSG -message "Error Number: $RELINK_MODE_ERR"]
                switch -- $answer {   
                    retry { 
                        return     
                    }
                    cancel {
                        close_log
                        exit      
                    }
                }    
            }    
        }   
    
        if { $amode eq through } {
            pva_connect $aport through
            sleep $SIFOS_MODE_RECONNECT_TIME        
        }
    } err] } {
        puts_log "DEBUG: EXCEPTION_Set_Relink_mode{...} exception occurred on attempt: $retry"
        incr retry
        if {$retry eq $MAX_RELINK_RETRIES} {
            puts_log "DEBUG: Maximum Retries: $retry used Set Relink Mode!"
            set answer [tk_messageBox -type retrycancel -default retry -icon error -title $NORMAL_ERROR -detail $RELINK_MODE_ERR_MSG -message "Error Number: $RELINK_MODE_ERR"]
            switch -- $answer {   
                retry { 
                    return $RELINK_MODE_ERR
                }
                cancel {
                    close_log
                    exit      
                }
            }    
        }    
    }
    puts_log "INFO: Sifos Achieved $aport Link State: $link_state at Link speed: $aspeed in $amode mode"
    return $RET_OK
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: ping_test{ ... } procedure"
# -----------------------------------------------------------------------------------------------
# Name : ping_test 
# Description : Ping the SIFOS instrument or the Radar 
# Parmmeters  : ip_address - Ethernet address to ping   
# Returns     : -1 ping unknown established
#             : -100 PING TIMEOUT_ERR   
#             : -101 PING UNREACHABLE ERROR 
#             : 0 for ping success            
# -----------------------------------------------------------------------------------------------
proc ping_test {ip_address} {
    global PING_COUNT 
    global RET_OK
    global PING_TIMEOUT_ERR
    global PING_UNREACHABLE_ERR
    global RET_ERR
    global SIMULATE
    if {$SIMULATE} { return $RET_OK }

    puts_log "INFO: Performing ping test... $ip_address"
    
    if { [catch {
        set ping_response [exec ping -c $PING_COUNT $ip_address]
    } err] } {   
        puts_log "DEBUG: Unknown Ping Exception Occurred!"
        puts_log ""
        return $RET_ERR
    }    
  
    set line_number 0 
    set lines [split $ping_response "\n"]
    
    # Linux iputils ping: reachable if any reply line is seen;
    # unreachable on 100% loss or explicit 'Unreachable' text.
    set reachable 0
    foreach line $lines {
        incr line_number
        if { [string first "bytes from" $line] != -1 } {
            set reachable 1
        }
        if { [string first "100% packet loss" $line] != -1 } {
            return $PING_UNREACHABLE_ERR
        }
        if { [string first "Unreachable" $line] != -1 } {
            return $PING_UNREACHABLE_ERR
        }
    }
    if { $reachable } {
        return $RET_OK
    }
    return $PING_TIMEOUT_ERR
}
#----------------------------------------------------------------------------------------------
puts_log "DEBUG: reset_test{} procedure"
# -----------------------------------------------------------------------------------------------
# Name : reset_test
# Description : Reset the test 
# Returns : none 
# -----------------------------------------------------------------------------------------------
proc reset_test {} {
    # reset the radar information 
    set ::radar_1_serial_number ""
    set ::radar_1_phy_part_number ""
    set ::radar_1_mac_address ""
    set ::radar_1_item_number "" 
    set ::radar_2_serial_number ""
    set ::radar_2_phy_part_number ""
    set ::radar_2_mac_address ""
    set ::radar_2_item_number ""
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_system_scan_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_system_scan_dialog
# Description : STEP 1 startup page - scan the relevant system component barcodes for the
#               robot under service. Shown once at AESCANS launch; "Test Next DUT" returns
#               to STEP 2 (test type selection), not here. All fields are optional - scan
#               whichever components are relevant to the session.
# Parmmeters : none (values stored in aescans_sys_* globals and logged on Next)
# Returns : 0 = Exit | 1 = Next
# -----------------------------------------------------------------------------------------------
proc aescans_system_scan_dialog {} {
    global AESCANS_SCRIPT_REV AESCANS_IMAGES_DIR aescans_next
    global aescans_sys_employee aescans_sys_robot aescans_sys_rcm aescans_sys_head
    global aescans_sys_left_arm aescans_sys_right_arm
    global aescans_sys_left_leg aescans_sys_right_leg aescans_sys_left_foot aescans_sys_right_foot

    set w [toplevel .[clock seconds]]
    wm geometry $w "1060x760+30+20"
    wm title $w "AESCANS - System Component Barcodes"

    catch {font delete w.yfont1} ; font create w.yfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.yfont2} ; font create w.yfont2 -family Verdana -size 12
    catch {font delete w.yfont2b} ; font create w.yfont2b -family Verdana -size 12 -weight bold
    catch {font delete w.yfont3} ; font create w.yfont3 -family Verdana -size 10

    frame $w.f0 -bg gray94
    place $w.f0 -x 0 -y 0 -relwidth 1 -relheight 1

    label $w.hdr -text "STEP 1. Scan System Component Barcodes" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.yfont1
    grid $w.hdr -row 0 -column 0 -columnspan 4 -sticky news -padx 12 -pady 6

    # scanner image, if available
    if {![catch {image create photo w.yimg1 -file [file join $AESCANS_IMAGES_DIR scanner.png]}]} {
        label $w.scanpic -image w.yimg1 -bg gray94
        grid $w.scanpic -row 1 -column 0 -rowspan 8 -padx {24 8} -pady 4 -sticky n
    }

    label $w.note -text "Scan the barcodes relevant to this session (leave others blank)" -bg gray94 -font w.yfont3 -fg gray40
    grid $w.note -row 1 -column 1 -columnspan 3 -sticky w -pady {0 6}

    set fields {
        {employee   "Employee # (optional) :" aescans_sys_employee}
        {robot      "Robot Barcode :"       aescans_sys_robot}
        {rcm        "RCM Barcode :"         aescans_sys_rcm}
        {head       "Head Barcode :"        aescans_sys_head}
        {left_arm   "Left Arm Barcode :"    aescans_sys_left_arm}
        {right_arm  "Right Arm Barcode :"   aescans_sys_right_arm}
        {left_leg   "Left Leg Barcode :"    aescans_sys_left_leg}
        {right_leg  "Right Leg Barcode :"   aescans_sys_right_leg}
        {left_foot  "Left Foot Barcode :"   aescans_sys_left_foot}
        {right_foot "Right Foot Barcode :"  aescans_sys_right_foot}
    }
    set r 2
    foreach f $fields {
        set tag [lindex $f 0] ; set lbl [lindex $f 1] ; set var [lindex $f 2]
        label $w.l_$tag -text $lbl -bg gray94 -anchor e -font w.yfont2
        entry $w.e_$tag -textvar $var -bg lightyellow -relief sunken -borderwidth 2 -font w.yfont2 -width 34
        grid $w.l_$tag -row $r -column 1 -sticky e -padx 8 -pady 5
        grid $w.e_$tag -row $r -column 2 -sticky w -pady 5
        incr r
    }

    # format examples, grayed
    label $w.ex_employee -text "(ex. 2625855)" -bg gray94 -fg gray55 -font w.yfont3
    label $w.ex_robot    -text "(ex. A2-088)"  -bg gray94 -fg gray55 -font w.yfont3
    grid $w.ex_employee -row 2 -column 3 -sticky w -padx 8
    grid $w.ex_robot    -row 3 -column 3 -sticky w -padx 8

    # validation : employee optional but 7 digits when present ; robot must start A#-###
    proc aescans_sys_validate { w } {
        global aescans_sys_employee aescans_sys_robot
        if {![winfo exists $w.next]} { return }
        set ok 1
        set e [string trim $aescans_sys_employee]
        if {$e ne "" && ![regexp {^\d{7}$} $e]} {
            $w.e_employee configure -bg "#FFD6D6" ; set ok 0
        } else {
            $w.e_employee configure -bg lightyellow
        }
        set rb [string trim $aescans_sys_robot]
        if {$rb ne "" && ![regexp {^A\d-\d{3}} $rb]} {
            $w.e_robot configure -bg "#FFD6D6" ; set ok 0
        } else {
            $w.e_robot configure -bg lightyellow
        }
        $w.next configure -state [expr {$ok ? "normal" : "disabled"}]
    }
    bind $w.e_employee <KeyRelease> [list aescans_sys_validate $w]
    bind $w.e_robot    <KeyRelease> [list aescans_sys_validate $w]

    # nav : first screen - no Back
    frame $w.btnrow -bg gray94
    grid $w.btnrow -row $r -column 0 -columnspan 4 -sticky sew -pady 14
    button $w.exit -text "Exit"    -command {set aescans_next 0} -height 1 -width 9 -font w.yfont2
    button $w.next -text "Next  >" -command {set aescans_next 1} -height 1 -width 9 -font w.yfont2
    grid $w.exit -in $w.btnrow -row 0 -column 1
    grid $w.next -in $w.btnrow -row 0 -column 2 -sticky e -padx 40
    grid columnconfigure $w.btnrow 0 -weight 1 -uniform y
    grid columnconfigure $w.btnrow 1 -weight 1 -uniform y
    grid columnconfigure $w.btnrow 2 -weight 1 -uniform y
    grid rowconfigure $w $r -weight 1

    incr r
    label $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.yfont3
    grid $w.rev -row $r -column 0 -columnspan 4 -pady 4 -sticky s

    # scanner sends Enter after each code : advance focus to the next empty field
    for {set i 0} {$i < [llength $fields]} {incr i} {
        set tag [lindex [lindex $fields $i] 0]
        if {$i < [llength $fields] - 1} {
            set ntag [lindex [lindex $fields [expr {$i+1}]] 0]
            bind $w.e_$tag <Return> [list focus $w.e_$ntag]
        } else {
            bind $w.e_$tag <Return> [list focus $w.next]
        }
    }

    aescans_sys_validate $w
    wm protocol $w WM_DELETE_WINDOW {set aescans_next 0}
    focus -force $w.e_employee

    set aescans_next 0
    vwait aescans_next
    set rc $aescans_next

    font delete w.yfont1 ; font delete w.yfont2 ; font delete w.yfont2b ; font delete w.yfont3
    catch {image delete w.yimg1}
    destroy $w
    if {$rc == 1} {
        puts_log "INFO: system scan : employee=$aescans_sys_employee robot=$aescans_sys_robot rcm=$aescans_sys_rcm head=$aescans_sys_head"
        puts_log "INFO: system scan : l_arm=$aescans_sys_left_arm r_arm=$aescans_sys_right_arm l_leg=$aescans_sys_left_leg r_leg=$aescans_sys_right_leg l_foot=$aescans_sys_left_foot r_foot=$aescans_sys_right_foot"
    }
    return $rc
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_dut_select_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_dut_select_dialog
# Description : AESCANS entry page. Presents the AESCANS (Apptronik EtherCAT Sifos Cable And Network Scan) title page with
#               Apptronik / Sifos branding, the Apollo A2 robot, the PVA-3002 instrument, and a
#               Device Under Test (DUT) type selection. The Next button advances to the DUT
#               scan/info page.
#               Images expected in: $AESCANS_IMAGES_DIR/
#                   apptronik_logo.png, sifos_logo.png, apollo_a2.png, pva3002.png, test_running.png,
#                   barcode_printer.png
# Parmmeters : none
# Returns : selected DUT type string via global aescans_dut_type
#           (one of DUT_TYPE_BOARD | DUT_TYPE_CABLE | DUT_TYPE_CUSTOM)
# -----------------------------------------------------------------------------------------------
proc aescans_dut_select_dialog {} {
    global AESCANS_SCRIPT_REV
    global AESCANS_IMAGES_DIR
    global AESCANS_ENTRY_DIALOG_GEOMETRY
    global PVASCRIPTS_DIR
    global DUT_TYPE_BOARD
    global DUT_TYPE_CABLE
    global DUT_TYPE_CUSTOM
    global aescans_dut_type
    global aescans_next
    global AESCANS_PORT_NUM aescans_test_port_sel

    # re-probe on every STEP 1 display : picks up instrument reconnects mid-session
    aescans_probe_instrument

    set w [toplevel .[clock seconds]]
    wm geometry $w $AESCANS_ENTRY_DIALOG_GEOMETRY
    wm title $w "Apptronik AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan"

    # fonts
    catch {font delete w.sfont0}; font create w.sfont0 -family Verdana -size 16 -weight bold
    catch {font delete w.sfont1}; font create w.sfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.sfont2}; font create w.sfont2 -family Verdana -size 15 -weight bold
    catch {font delete w.sfont3}; font create w.sfont3 -family Verdana -size 9

    # images
    catch {image delete w.simg0}; image create photo w.simg0 -file "$AESCANS_IMAGES_DIR/apptronik_logo.png"
    catch {image delete w.simg1}; image create photo w.simg1 -file "$AESCANS_IMAGES_DIR/sifos_logo.png"
    catch {image delete w.simg2}; image create photo w.simg2 -file "$AESCANS_IMAGES_DIR/apollo_a2.png"
    catch {image delete w.simg3}; image create photo w.simg3 -file "$AESCANS_IMAGES_DIR/pva3002.png"

    frame $w.f0 -bg gray94

    # ---- banner : title (left) | Apptronik logo (right) ----
    label $w.banner_apptronik -image w.simg0 -bg white
    label $w.banner_title_1   -text "EtherCAT Sifos Cable And Network Scan" -bg gray94 -font w.sfont0
    label $w.banner_title_2   -text "( A E S C A N S )"                 -bg gray94 -font w.sfont1
    # Sifos logo lives above the PVA-3002 picture (see pictures section)
    label $w.banner_sifos     -image w.simg1 -bg gray94

    label $w.spacer0 -text " " -bg gray94 -height 1 -font w.sfont3

    # ---- pictures : Apollo A2 | PVA-3002 ----
    label $w.pic_apollo  -image w.simg2 -bg gray94
    # PVA-3002 picture enlarged 2x (no caption)
    catch {image delete w.simg3big}
    image create photo w.simg3big
    w.simg3big copy w.simg3 -zoom 2 2
    label $w.pic_pva     -image w.simg3big -bg gray94

    label $w.spacer1 -text " " -bg gray94 -height 1 -font w.sfont3

    # ---- DUT type selection ----
    label $w.dut_prompt -text "STEP 2. Select Network Phy Test Type" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.sfont1

    radiobutton $w.rb1 -text $DUT_TYPE_BOARD  -variable aescans_dut_type -value $DUT_TYPE_BOARD  -bg gray94 -font w.sfont2
    radiobutton $w.rb2 -text $DUT_TYPE_CABLE  -variable aescans_dut_type -value $DUT_TYPE_CABLE  -bg gray94 -font w.sfont2
    radiobutton $w.rb3 -text $DUT_TYPE_CUSTOM -variable aescans_dut_type -value $DUT_TYPE_CUSTOM -bg gray94 -font w.sfont2

    # default selection
    set aescans_dut_type $DUT_TYPE_BOARD

    # ---- Sifos test port selector : use Port 2 when Test Port 1 is damaged ----
    set aescans_test_port_sel $AESCANS_PORT_NUM
    frame $w.portfr -bg gray94
    label $w.portfr.lbl -text "Sifos Test Port :" -bg gray94 -font w.sfont2
    radiobutton $w.portfr.p1 -text "Port 1" -variable aescans_test_port_sel -value 1 -bg gray94 -font w.sfont2 \
        -command {aescans_set_test_port $aescans_test_port_sel ; aescans_save_test_port}
    radiobutton $w.portfr.p2 -text "Port 2" -variable aescans_test_port_sel -value 2 -bg gray94 -font w.sfont2 \
        -command {aescans_set_test_port $aescans_test_port_sel ; aescans_save_test_port}
    pack $w.portfr.lbl $w.portfr.p1 $w.portfr.p2 -side left -padx 10

    # ---- footer : script rev + Next button at the bottom ----
    label  $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.sfont3
    button $w.exit -text "Exit" -command {set aescans_next -1} -height 1 -width 7 -font w.sfont2
    button $w.next -text "Next  >" -command {set aescans_next 1} -height 1 -width 9 -font w.sfont2

    # ---- layout ----
    grid $w.f0 -row 0 -column 0 -rowspan 13 -columnspan 4 -sticky news

    grid $w.banner_apptronik -row 0 -column 0 -rowspan 2 -padx 12 -pady 10 -sticky w
    grid $w.banner_title_1   -row 0 -column 1 -columnspan 3 -pady 4 -sticky s
    grid $w.banner_title_2   -row 1 -column 1 -columnspan 3 -sticky n
    aescans_demo_banner_grid $w 2 4

    grid $w.spacer0 -row 2 -column 0 -columnspan 4 -sticky news

    grid $w.pic_apollo     -row 3 -column 0 -columnspan 2 -rowspan 2 -padx 20
    grid $w.banner_sifos   -row 3 -column 2 -columnspan 2 -padx 20 -pady 2 -sticky n
    grid $w.pic_pva        -row 4 -column 2 -columnspan 2 -padx 20 -sticky n

    grid $w.spacer1 -row 5 -column 0 -columnspan 4 -sticky news

    grid $w.dut_prompt -row 6 -column 0 -columnspan 4 -sticky news -padx 16
    grid $w.rb1 -row 7 -column 0 -columnspan 4
    grid $w.rb2 -row 8 -column 0 -columnspan 4
    grid $w.rb3 -row 9 -column 0 -columnspan 4

    grid $w.portfr -row 10 -column 0 -columnspan 4 -pady 6

    grid $w.exit -row 11 -column 1 -padx 4 -pady 6 -sticky s
    grid $w.next -row 11 -column 2 -columnspan 2 -pady 6 -sticky s
    grid $w.rev  -row 12 -column 0 -columnspan 4 -pady 4 -sticky s

    grid columnconfigure $w 0 -weight 1
    grid columnconfigure $w 1 -weight 1
    grid columnconfigure $w 2 -weight 1
    grid columnconfigure $w 3 -weight 1
    grid rowconfigure $w 11 -weight 1

    focus -force $w.next
    bind $w <Return> "$w.next invoke"
    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}

    # Dialog completion
    set aescans_next 0
    vwait aescans_next

    # destruct fonts and images
    font delete w.sfont0
    font delete w.sfont1
    font delete w.sfont2
    font delete w.sfont3

    image delete w.simg0
    image delete w.simg1
    image delete w.simg2
    image delete w.simg3

    destroy $w

    if {$aescans_next == -1} {
        set aescans_dut_type ""
        puts_log "INFO: AESCANS exited from the DUT select page"
        return 0
    }

    # apply the selected test port and re-probe the instrument on THAT port, so SIMULATE and
    # the DEMO banner on the following pages reflect the port that will actually be used
    aescans_set_test_port $aescans_test_port_sel
    aescans_save_test_port
    puts_log "INFO: AESCANS Sifos test port : Port $AESCANS_PORT_NUM ($::AESCANS_TEST_PORT)"
    aescans_probe_instrument

    puts_log "INFO: AESCANS DUT type selected : $aescans_dut_type"
    return 1
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_board_info_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_board_info_dialog
# Description : STEP 2 page for System Board tests. Boards carry 2D barcodes with part number
#               and serial number. The user either scans the barcode (populates both fields) or
#               hand-types both fields. NEXT stays disabled until both fields are non-blank.
#               Barcode parse: scanner acts as keyboard into the Scan field; on Enter the
#               scanned string is split on the first separator (comma, semicolon, space or tab)
#               into part number + serial number. ADJUST parse to the actual label format.
# Returns : 1 = Next (aescans_part_number / aescans_serial_number set), 0 = Exit
# -----------------------------------------------------------------------------------------------
# EtherCAT board catalog : {pcba_apn  label(with joints)}
global AESCANS_BOARD_TYPES
# part number first, ascending by part number (per A2 Board List 8-19-2026)
set AESCANS_BOARD_TYPES {
    {820-000064-E "820-000064-E  Splitter Digital"}
    {820-000070-J "820-000070-J  Axon 6.2 Medium Power"}
    {820-000072-H "820-000072-H  Body Hydra Beta"}
    {820-000075-E "820-000075-E  Head Hydra Beta"}
    {820-000078-J "820-000078-J  Axon 6.2 High Power"}
    {820-000080-H "820-000080-H  Axon 6.2 Low Power"}
    {820-000091-E "820-000091-E  Splitter Breakout 2 Pelvis"}
    {820-000111-A "820-000111-A  PMU 2.3 Beta"}
    {820-000112-C "820-000112-C  Wrist & Neck Controller A2"}
}

# "Other" free-form DUT names : sanitize to a token safe for serials, CSV, and filenames
#   spaces -> underscore, strip anything outside [A-Za-z0-9_-], cap at 24 chars
proc aescans_sanitize_other_name { name } {
    set s [string trim $name]
    set s [string map {" " "_"} $s]
    regsub -all {[^A-Za-z0-9_-]} $s "" s
    return [string range $s 0 23]
}

# "Other" board radio : part number comes from the user-typed name. dofocus is 1 only
# on radio click - the KeyRelease path must NEVER move focus (steals it mid-typing).
proc aescans_board_select_other { w {dofocus 0} } {
    global aescans_part_number aescans_board_other_name
    if {![info exists aescans_board_other_name]} { set aescans_board_other_name "" }
    set code [aescans_sanitize_other_name $aescans_board_other_name]
    if {$code eq ""} { set code OTHER }
    set aescans_part_number $code
    aescans_board_validate $w
    if {$dofocus} {
        if {[string trim $aescans_board_other_name] eq ""} {
            focus $w.othrow.ent
        } else {
            focus $w.sn_ent
        }
    }
}

proc aescans_board_select { w apn } {
    global aescans_part_number
    set aescans_part_number $apn
    aescans_board_validate $w
    focus $w.sn_ent
}

# Board identity format validation. Reference barcode: 820-000064-E:26020187165WH01
#   Part Number   : NNN-NNNNNN with optional -REV suffix (e.g. 820-000064-E, 820-000078)
#   Serial Number : 8-24 alphanumeric characters       (e.g. 26020187165WH01)
proc aescans_valid_board_pn { pn } {
    set pn [string trim $pn]
    if {[regexp {^\d{3}-\d{6}(-[A-Za-z0-9]{1,3})?$} $pn]} { return 1 }
    # free-form "Other" board names : sanitized letters/digits/underscore/dash, 2-24 chars
    if {[regexp {^[A-Za-z0-9][A-Za-z0-9_-]{1,23}$} $pn]} { return 1 }
    return 0
}
proc aescans_valid_board_sn { sn } {
    return [regexp {^[A-Za-z0-9]{8,24}$} [string trim $sn]]
}
proc aescans_board_validate { w } {
    global aescans_part_number aescans_serial_number
    # guard : page may be mid-construction or already torn down
    if {![winfo exists $w.pn_ent] || ![winfo exists $w.sn_ent] || ![winfo exists $w.next]} { return }
    set pn_ok [aescans_valid_board_pn $aescans_part_number]
    set sn_ok [aescans_valid_board_sn $aescans_serial_number]
    # entry background feedback : white = valid/empty, pink = invalid content
    if {[string trim $aescans_part_number] eq "" || $pn_ok} {
        $w.pn_ent configure -bg white
    } else {
        $w.pn_ent configure -bg "#FFD6D6"
    }
    if {[string trim $aescans_serial_number] eq "" || $sn_ok} {
        $w.sn_ent configure -bg white
    } else {
        $w.sn_ent configure -bg "#FFD6D6"
    }
    if {$pn_ok && $sn_ok} {
        $w.next configure -state normal
    } else {
        $w.next configure -state disabled
    }
}

proc aescans_board_scan_parse { w } {
    global aescans_board_scan aescans_part_number aescans_serial_number
    set scan [string trim $aescans_board_scan]
    if {$scan eq ""} { return }
    # Production board 2D barcode format:  <part-number>:<serial-number>
    #   e.g.  820-000064-E:26020187165WH01
    if {[regexp {^([^:]+):(.+)$} $scan -> pn sn]} {
        set aescans_part_number   [string trim $pn]
        set aescans_serial_number [string trim $sn]
    } elseif {[regexp {^([^,;\s]+)[,;\s]+(.+)$} $scan -> pn sn]} {
        # fallback: comma / semicolon / whitespace delimited
        set aescans_part_number   [string trim $pn]
        set aescans_serial_number [string trim $sn]
    } else {
        # single token - treat as serial number only
        set aescans_serial_number $scan
    }
    aescans_board_validate $w
}

proc aescans_board_info_dialog {} {
    global AESCANS_SCRIPT_REV
    global aescans_next
    global aescans_board_scan aescans_part_number aescans_serial_number

    global AESCANS_IMAGES_DIR

    set w [toplevel .[clock seconds]]
    wm geometry $w "1060x900+30+10"
    wm title $w "AESCANS - System Board Test Info"

    catch {font delete w.bfont1}; font create w.bfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.bfont2}; font create w.bfont2 -family Verdana -size 12
    catch {font delete w.bfont3}; font create w.bfont3 -family Verdana -size 9

    # images : boards photo (top), scanner + 2D barcode (scan row); missing files degrade to blanks
    foreach {img fname sub} {w.bimg0 apollo_a2_boards_wide.png 1 w.bimg1 scanner.png 2 w.bimg2 barcode_2d.png 2 w.bimg3 barcode_printer.png 4} {
        catch {image delete $img}
        catch {image delete ${img}_raw}
        if {[catch {image create photo ${img}_raw -file "$AESCANS_IMAGES_DIR/$fname"}]} {
            image create photo $img
            puts_log "WARNING: board page image missing: $AESCANS_IMAGES_DIR/$fname"
        } else {
            image create photo $img
            $img copy ${img}_raw -subsample $sub $sub
            image delete ${img}_raw
        }
    }

    frame $w.f0 -bg gray94

    global AESCANS_BOARD_TYPES

    label $w.hdr -text "STEP 3. System Board Info" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.bfont1

    # boards photo at top of page
    label $w.boards_pic -image w.bimg0 -bg gray94

    # ---- section A : select board type (user hand-types the Serial Number) ----
    label $w.sec_a -text "Select EtherCAT Board Type (then hand-type the Serial Number)" -bg gray88 -anchor w -padx 8 -font w.bfont2

    # ---- section B : scan barcode ----
    label $w.sec_b -text "OR Scan 2D Barcode (populates Part Number and Serial Number below)" -bg gray88 -anchor w -padx 8 -font w.bfont2
    label $w.scan_img -image w.bimg1 -bg gray94
    label $w.bc_img   -image w.bimg2 -bg gray94
    entry $w.scan_ent -textvar aescans_board_scan -bg lightyellow -relief sunken -borderwidth 2 -font w.bfont2 -width 28

    label $w.pn_lbl -text "Part Number :"   -bg gray94 -anchor e -font w.bfont2
    entry $w.pn_ent -textvar aescans_part_number -bg white -relief sunken -borderwidth 2 -font w.bfont2 -width 36
    label $w.sn_lbl -text "Serial Number :" -bg gray94 -anchor e -font w.bfont2
    entry $w.sn_ent -textvar aescans_serial_number -bg white -relief sunken -borderwidth 2 -font w.bfont2 -width 36
    label $w.np_lbl -text "Network_Port :" -bg gray94 -anchor e -font w.bfont2
    entry $w.np_ent -textvar aescans_network_port -bg white -relief sunken -borderwidth 2 -font w.bfont2 -width 4 \
        -validate key -validatecommand {expr {[string length %P] <= 4}}

    label  $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.bfont3
    # nav button container MUST be created before the buttons: Tk stacks later-created
    # siblings on top, and a frame created after the buttons obscures them when they
    # are gridded -in it.
    frame $w.btnrow -bg gray94
    button $w.exit -text "Exit"    -command {set aescans_next -1} -height 1 -width 7 -font w.bfont2
    button $w.back -text "< Back"  -command {set aescans_next 2}  -height 1 -width 8 -font w.bfont2
    button $w.next -text "Next  >" -command {set aescans_next 1}  -height 1 -width 9 -font w.bfont2 -state disabled

    grid $w.f0 -row 0 -column 0 -rowspan 40 -columnspan 4 -sticky news

    grid $w.hdr        -row 0 -column 0 -columnspan 4 -sticky news -padx 12 -pady 6
    set dmrow [aescans_demo_banner_grid $w 1 4]
    grid $w.boards_pic -row [expr {1 + $dmrow}] -column 0 -columnspan 4 -pady 2

    grid $w.sec_a      -row [expr {2 + $dmrow}] -column 0 -columnspan 4 -sticky news -padx 12 -pady 4
    set r [expr {3 + $dmrow}] ; set c 0 ; set i 0
    foreach entry $AESCANS_BOARD_TYPES {
        set apn [lindex $entry 0] ; set lbl [lindex $entry 1]
        radiobutton $w.rbb$i -text $lbl -variable aescans_board_type -value "$apn|$i" \
            -bg gray94 -anchor w -font w.bfont3 -command [list aescans_board_select $w $apn]
        grid $w.rbb$i -row $r -column $c -columnspan 2 -sticky w -padx 20
        incr i
        if {$c == 0} { set c 2 } else { set c 0 ; incr r }
    }
    incr r

    # ---- "Other" : free-form board name typed by the user ----
    if {![info exists aescans_board_other_name]} { set aescans_board_other_name "" }
    frame $w.othrow -bg gray94
    radiobutton $w.othrow.rb -text "Other :" -variable aescans_board_type -value "OTHER|other" \
        -bg gray94 -anchor w -font w.bfont2 -command [list aescans_board_select_other $w 1]
    entry $w.othrow.ent -textvar aescans_board_other_name -bg lightyellow -relief sunken \
        -borderwidth 2 -font w.bfont2 -width 28
    pack $w.othrow.rb  -side left -padx {20 4}
    pack $w.othrow.ent -side left -padx 4
    grid $w.othrow -row $r -column 0 -columnspan 4 -sticky w
    # typing the name auto-selects Other and updates the Part Number live (never moves focus)
    bind $w.othrow.ent <KeyRelease> {
        if {$aescans_board_type ne "OTHER|other"} { set aescans_board_type "OTHER|other" }
        aescans_board_select_other [winfo toplevel %W]
    }
    incr r

    grid $w.sec_b      -row $r -column 0 -columnspan 4 -sticky news -padx 12 -pady {16 4}
    incr r
    grid $w.scan_img   -row $r -column 0 -padx 8 -pady 4 -sticky e
    grid $w.bc_img     -row $r -column 1 -padx 4 -pady 4 -sticky w
    grid $w.scan_ent   -row $r -column 2 -sticky w -padx 4
    # barcode label printer + print button, right of the scan entry
    frame $w.printfr -bg gray94
    label $w.printfr.pic -image w.bimg3 -bg gray94
    button $w.printfr.btn -text "Print Barcode" -command aescans_print_board_barcode -height 1 -width 13 -font w.bfont3
    grid $w.printfr.pic -row 0 -column 0
    grid $w.printfr.btn -row 1 -column 0 -pady 4
    grid $w.printfr    -row $r -column 3 -sticky w -padx 8 -pady 4
    incr r

    # spacer rows between board list and entry fields
    label $w.spc1 -text " " -bg gray94 -font w.bfont3
    grid $w.spc1 -row $r -column 0 -columnspan 4 -sticky news
    incr r
    label $w.spc2 -text " " -bg gray94 -font w.bfont3
    grid $w.spc2 -row $r -column 0 -columnspan 4 -sticky news
    incr r

    grid $w.pn_lbl    -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.pn_ent    -row $r -column 1 -columnspan 3 -sticky w -pady 6
    incr r
    grid $w.sn_lbl    -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.sn_ent    -row $r -column 1 -columnspan 3 -sticky w -pady 6
    incr r
    grid $w.np_lbl    -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.np_ent    -row $r -column 1 -sticky w -pady 6
    incr r

    # nav buttons in their own row-frame : Back left, Exit centered, Next right,
    # independent of the catalog grid's uneven column widths
    grid $w.btnrow -row $r -column 0 -columnspan 4 -sticky sew -pady 6
    grid $w.back -in $w.btnrow -row 0 -column 0 -sticky w -padx 40
    grid $w.exit -in $w.btnrow -row 0 -column 1
    grid $w.next -in $w.btnrow -row 0 -column 2 -sticky e -padx 40
    # buttons were created before btnrow; raise above the frame or it obscures them
    raise $w.back $w.btnrow ; raise $w.exit $w.btnrow ; raise $w.next $w.btnrow
    grid columnconfigure $w.btnrow 0 -weight 1 -uniform b
    grid columnconfigure $w.btnrow 1 -weight 1 -uniform b
    grid columnconfigure $w.btnrow 2 -weight 1 -uniform b
    grid rowconfigure $w $r -weight 1
    incr r
    grid $w.rev  -row $r -column 0 -columnspan 4 -pady 4 -sticky s

    grid columnconfigure $w 0 -weight 1
    grid columnconfigure $w 1 -weight 1
    grid columnconfigure $w 2 -weight 1
    grid columnconfigure $w 3 -weight 1

    # fresh page : no board type pre-selected. NOTE: must not be "" - empty string matches the
    # radiobutton default -tristatevalue and renders every radio in tristate (looks selected).
    set aescans_board_type "NONE"

    # scanner sends Enter after the code; FocusOut covers scanners with no CR suffix
    bind $w.scan_ent <Return>   [list aescans_board_scan_parse $w]
    bind $w.scan_ent <FocusOut> [list aescans_board_scan_parse $w]
    # manual typing enables Next once both fields hold format-valid values
    bind $w.pn_ent <KeyRelease> [list aescans_board_validate $w]
    bind $w.sn_ent <KeyRelease> [list aescans_board_validate $w]
    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}

    set aescans_board_scan ""
    focus -force $w.scan_ent
    aescans_board_validate $w

    set aescans_next 0
    vwait aescans_next

    font delete w.bfont1 ; font delete w.bfont2 ; font delete w.bfont3
    catch {image delete w.bimg0} ; catch {image delete w.bimg1} ; catch {image delete w.bimg2} ; catch {image delete w.bimg3}
    destroy $w

    if {$aescans_next == -1} { return 0 }
    if {$aescans_next == 2}  { return 2 }
    puts_log "INFO: AESCANS board PN=$aescans_part_number SN=$aescans_serial_number"
    return 1
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_cable_select_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_cable_select_dialog
# Description : STEP 2 page for System Cable tests. Cables carry no barcode, so an AESCANS
#               cable ID is generated from the selected cable type + timestamp. The generated
#               ID is displayed and stored in aescans_cable_id.
# Returns : 1 = Next (aescans_cable_type / aescans_cable_id set), 0 = Exit
# -----------------------------------------------------------------------------------------------
# Cable catalog : {value  code  label}
# value = stored in aescans_cable_type; code = used in generated test serial; label = radio text
global AESCANS_CABLE_TYPES
set AESCANS_CABLE_TYPES {
    {"Main Robot PC Cable (DSub15 to RJ45)"      PC-DS15   "Main Robot PC Cable (DSub15 to RJ45)"}
    {"Main Robot PC Cable (RJ45 to RJ45)"        PC-RJ45   "Main Robot PC Cable (RJ45 to RJ45)"}
    {"Main Real Time Computer (DSub15 to RJ45)"  RTC-DS15  "Main Real Time Computer (DSub15 to RJ45)"}
    {"DSubPwr Splitter Male Cable"               SPL-M     "DSubPwr Splitter Male Cable"}
    {"DSubPwr Splitter Female Cable"             SPL-F     "DSubPwr Splitter Female Cable"}
    {"Axon Network Cable"                        AXON      "Axon Network Cable"}
    {"Sifos Cat 6e Cal Cable"                    CAL-CAT6E "Sifos Cat 6e Cal Cable"}
}

# EtherCAT harness catalog by cable number : {apn  code  label(with joint detail)}
global AESCANS_CABLE_NUMBERS
# EtherCAT cable catalog per A2 Cable List 08-19-2026 : {apn  code  label}
set AESCANS_CABLE_NUMBERS {
    {810-000405 810-000405 "810-000405 Splitter>AxonMP RB430 Pelvis R-Hip"}
    {810-000406 810-000406 "810-000406 Splitter>AxonMP RB430 Pelvis L-Hip"}
    {810-000464 810-000464 "810-000464 RTC PC ECAT: PMU > RTC PC"}
    {810-000476 810-000476 "810-000476 Pelvis Spl > Arm Spl, L Arm"}
    {810-000477 810-000477 "810-000477 Pelvis Spl > Arm Spl, R Arm"}
    {810-000478 810-000478 "810-000478 Wrist Ctrl > Axon LP, L Arm A"}
    {810-000479 810-000479 "810-000479 Wrist Ctrl > Axon LP, L Arm B"}
    {810-000480 810-000480 "810-000480 Wrist Ctrl > Axon LP, R Arm B"}
    {810-000481 810-000481 "810-000481 Wrist Ctrl > Axon LP, R Arm A"}
    {810-000482 810-000482 "810-000482 Splitter > Wrist Ctrl, L Arm"}
    {810-000483 810-000483 "810-000483 Splitter > Wrist Ctrl Mini, R Arm"}
    {810-000511 810-000511 "810-000511 Wrist Ctrl > Axon LP, Neck L1"}
    {810-000512 810-000512 "810-000512 Wrist Ctrl > Axon LP, Neck L2"}
    {810-000513 810-000513 "810-000513 RCM > Wrist Ctrl, Head"}
    {810-000516 810-000516 "810-000516 RCM > Pelvis Splitter"}
    {810-000517 810-000517 "810-000517 Pelvis Spl > Leg Spl, Right"}
    {810-000518 810-000518 "810-000518 Pelvis Spl > Leg Spl, Left"}
    {840-000038 840-000038 "840-000038 Head Hydra Beta 190MM"}
    {840-000056 840-000056 "840-000056 Axon 6.2 HP 305MM"}
    {840-000057 840-000057 "840-000057 Axon 6.2 HP 229MM"}
    {840-000078 840-000078 "840-000078 Spl>Axon6.2MP L Leg 880MM"}
    {840-000079 840-000079 "840-000079 Spl>Axon6.2MP R Leg 880MM"}
    {840-000080 840-000080 "840-000080 Spl>Axon6.2MP L Leg 622MM"}
    {840-000081 840-000081 "840-000081 Spl>Axon6.2MP R Leg 622MM"}
    {840-000082 840-000082 "840-000082 Spl>Axon6.2MP L Leg 481MM"}
    {840-000083 840-000083 "840-000083 Spl>Axon6.2MP R Leg 880MM"}
    {840-000084 840-000084 "840-000084 Spl>Axon6.2MP L Leg 1032MM"}
    {840-000085 840-000085 "840-000085 Spl>Axon6.2MP R Leg 1032MM"}
    {840-000086 840-000086 "840-000086 Spl>Axon6.2MP L Leg 476MM"}
    {840-000087 840-000087 "840-000087 Spl>Axon6.2MP R Leg 476MM"}
    {840-000088 840-000088 "840-000088 Wrist>Axon6.2MP Head 480MM"}
    {840-000091 840-000091 "840-000091 Spl>Axon6.2MP Torso Yaw 410MM"}
    {840-000092 840-000092 "840-000092 Spl>Axon6.2MP Torso_L1 190MM"}
    {840-000093 840-000093 "840-000093 Spl>Axon6.2MP Torso_L2 190MM"}
    {840-000094 840-000094 "840-000094 Spl>AxonMP L Arm 205MM"}
    {840-000095 840-000095 "840-000095 Spl>AxonMP R Arm 205MM"}
    {840-000096 840-000096 "840-000096 Spl>AxonMP L Arm 370MM"}
    {840-000097 840-000097 "840-000097 Spl>AxonMP R Arm 370MM"}
    {840-000098 840-000098 "840-000098 Spl>AxonMP L Arm 250MM"}
    {840-000099 840-000099 "840-000099 Spl>AxonMP R Arm 250MM"}
    {840-000100 840-000100 "840-000100 Spl>AxonMP L Arm 465MM"}
    {840-000101 840-000101 "840-000101 Spl>AxonMP R Arm 465MM"}
    {840-000102 840-000102 "840-000102 Spl>AxonMP L Arm 460MM"}
    {840-000103 840-000103 "840-000103 Spl>AxonMP R Arm 460MM"}
}

# -----------------------------------------------------------------------------------------------
# Name : aescans_print_barcode
# Description : print a label for the generated Cable Serial Number. Label printer integration
#               (Brady M510) is the next build - for now logs the request and confirms on screen.
# Parmmeters : none (uses aescans_cable_id)
# Returns : none
# -----------------------------------------------------------------------------------------------
# -----------------------------------------------------------------------------------------------
# Name : aescans_print_board_barcode
# Description : print the board identity 2D barcode label PN:SN (e.g. 820-000064-E:26020187165WH01).
#               Label printer integration (Brady M510) is the next build - logs and confirms.
# Parmmeters : none (uses aescans_part_number / aescans_serial_number)
# Returns : none
# -----------------------------------------------------------------------------------------------
proc aescans_print_board_barcode {} {
    global aescans_part_number aescans_serial_number
    if {![aescans_valid_board_pn $aescans_part_number] || ![aescans_valid_board_sn $aescans_serial_number]} {
        tk_messageBox -type ok -icon warning -title "Print Barcode" \
            -message "No valid Part Number / Serial Number to print." \
            -detail "Select a board type and enter the Serial Number, or scan the 2D barcode first."
        return
    }
    set code "[string trim $aescans_part_number]:[string trim $aescans_serial_number]"
    puts_log "INFO: Print barcode request : $code"
    tk_messageBox -type ok -icon info -title "Print Barcode" \
        -message "Label sent to printer (integration: next build)" \
        -detail "Board barcode: $code"
}

proc aescans_print_barcode {} {
    global aescans_cable_id
    if {![aescans_valid_cable_sn $aescans_cable_id]} {
        tk_messageBox -type ok -icon warning -title "Print Barcode" \
            -message "No valid Cable Serial Number to print." \
            -detail "Select a cable type / number or scan a barcode first."
        return
    }
    puts_log "INFO: Print barcode request : $aescans_cable_id"
    tk_messageBox -type ok -icon info -title "Print Barcode" \
        -message "Label sent to printer (integration: next build)" \
        -detail "Cable Serial Number: $aescans_cable_id"
}

proc aescans_cable_gen_id {} {
    global aescans_cable_type aescans_cable_id aescans_cable_number
    global AESCANS_CABLE_TYPES AESCANS_CABLE_NUMBERS
    global aescans_cable_other_name
    if {![info exists aescans_cable_other_name]} { set aescans_cable_other_name "" }
    if {$aescans_cable_type eq "OTHER"} {
        set code [aescans_sanitize_other_name $aescans_cable_other_name]
        if {$code eq ""} { set code OTHER }
        set aescans_cable_number $code
        set aescans_cable_id "CBL-${code}-[clock format [clock seconds] -format %Y%m%d-%H%M%S]"
        global aescans_cable_win
        if {[info exists aescans_cable_win] && $aescans_cable_win ne "" && [winfo exists $aescans_cable_win]} {
            aescans_cable_validate $aescans_cable_win
        }
        return
    }
    set code UNKNOWN
    foreach entry [concat $AESCANS_CABLE_TYPES $AESCANS_CABLE_NUMBERS] {
        if {[lindex $entry 0] eq $aescans_cable_type} { set code [lindex $entry 1] ; break }
    }
    # selection from the cable-number list also populates the Cable Number field
    foreach entry $AESCANS_CABLE_NUMBERS {
        if {[lindex $entry 0] eq $aescans_cable_type} {
            set aescans_cable_number $aescans_cable_type
            break
        }
    }
    set aescans_cable_id "CBL-${code}-[clock format [clock seconds] -format %Y%m%d-%H%M%S]"
    # re-validate the Next gate whenever the identity regenerates
    global aescans_cable_win
    if {[info exists aescans_cable_win] && $aescans_cable_win ne "" && [winfo exists $aescans_cable_win]} {
        aescans_cable_validate $aescans_cable_win
    }
}

# Cable identity format validation.
#   Cable Number : harness APN NNN-NNNNNN with optional -REV suffix (e.g. 810-000352)
#                  or a cable type code (e.g. PC-DS15, CAL-CAT6E)
#   Cable Serial : generated CBL-<code>-YYYYMMDD-HHMMSS, code must be known
proc aescans_valid_cable_number { num } {
    set num [string trim $num]
    if {[regexp {^\d{3}-\d{6}(-[A-Za-z0-9]{1,3})?$} $num]} { return 1 }
    if {[regexp {^[A-Z]{2,10}(-[A-Z0-9]{1,6})?$} $num]} { return 1 }
    # free-form "Other" cable names : sanitized letters/digits/underscore/dash, 2-24 chars
    if {[regexp {^[A-Za-z0-9][A-Za-z0-9_-]{1,23}$} $num]} { return 1 }
    return 0
}
proc aescans_valid_cable_sn { sn } {
    set sn [string trim $sn]
    if {[string match "*UNKNOWN*" $sn]} { return 0 }
    # CBL-<code>-YYYYMMDD-HHMMSS where <code> is a harness APN or cable type code
    #   e.g. CBL-840-000045-20260813-163022 , CBL-PC-DS15-20260813-163022
    if {![regexp {^CBL-(.+)-(\d{8})-(\d{6})$} $sn -> code date time]} { return 0 }
    if {![aescans_valid_cable_number $code]} { return 0 }
    # timestamp plausibility : month 01-12, day 01-31, hour 00-23, min/sec 00-59
    scan [string range $date 4 5] %d mm ; scan [string range $date 6 7] %d dd
    scan [string range $time 0 1] %d hh ; scan [string range $time 2 3] %d mi
    scan [string range $time 4 5] %d ss
    if {$mm < 1 || $mm > 12 || $dd < 1 || $dd > 31} { return 0 }
    if {$hh > 23 || $mi > 59 || $ss > 59} { return 0 }
    return 1
}
proc aescans_cable_validate { w } {
    global aescans_cable_number aescans_cable_id
    # guard : page may be mid-construction or already torn down
    if {![winfo exists $w.num_ent] || ![winfo exists $w.id_val] || ![winfo exists $w.next]} { return }
    set num_ok [aescans_valid_cable_number $aescans_cable_number]
    set sn_ok  [aescans_valid_cable_sn $aescans_cable_id]
    if {[string trim $aescans_cable_number] eq "" || $num_ok} {
        $w.num_ent configure -bg white
    } else {
        $w.num_ent configure -bg "#FFD6D6"
    }
    if {[string trim $aescans_cable_id] eq "" || $sn_ok} {
        $w.id_val configure -bg lightyellow
    } else {
        $w.id_val configure -bg "#FFD6D6"
    }
    if {$num_ok && $sn_ok} {
        $w.next configure -state normal
    } else {
        $w.next configure -state disabled
    }
}

proc aescans_cable_select_dialog {} {
    global AESCANS_SCRIPT_REV
    global aescans_next
    global aescans_cable_type aescans_cable_id aescans_cable_number aescans_cable_scan
    global AESCANS_CABLE_TYPES AESCANS_CABLE_NUMBERS

    set w [toplevel .[clock seconds]]
    global aescans_cable_win
    set aescans_cable_win $w
    wm geometry $w "1060x980+30+5"
    wm title $w "AESCANS - System Cable Test Info"

    catch {font delete w.cfont1}; font create w.cfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.cfont2}; font create w.cfont2 -family Verdana -size 12
    catch {font delete w.cfont2s}; font create w.cfont2s -family Verdana -size 10
    catch {font delete w.cfont3}; font create w.cfont3 -family Verdana -size 9

    frame $w.f0 -bg gray94
    grid $w.f0 -row 0 -column 0 -rowspan 40 -columnspan 4 -sticky news

    label $w.hdr -text "STEP 3. Select System Cable" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.cfont1
    grid $w.hdr -row 0 -column 0 -columnspan 4 -sticky news -padx 12 -pady 6
    set dmrow [aescans_demo_banner_grid $w 1 4]

    # ---- section A : select by cable number (EtherCAT cable catalog, 3 columns) ----
    label $w.sec_b -text "Select by Cable Number (EtherCAT cable catalog)" -bg gray88 -anchor w -padx 8 -font w.cfont2
    grid $w.sec_b -row [expr {1 + $dmrow}] -column 0 -columnspan 4 -sticky news -padx 12 -pady 4
    set r [expr {2 + $dmrow}]
    set r0 $r ; set i 0
    # 3 columns : 44-entry catalog fits the page height
    set third [expr {([llength $AESCANS_CABLE_NUMBERS] + 2) / 3}]
    foreach entry $AESCANS_CABLE_NUMBERS {
        set val [lindex $entry 0] ; set lbl [lindex $entry 2]
        radiobutton $w.rbn$i -text $lbl -variable aescans_cable_type -value $val \
            -bg gray94 -anchor w -font w.cfont2s -command aescans_cable_gen_id
        set rr [expr {$r0 + ($i % $third)}]
        set cc [expr {$i / $third}]
        grid $w.rbn$i -row $rr -column $cc -sticky w -padx 6
        incr i
    }
    set r [expr {$r0 + $third}]

    # ---- "Other" : free-form cable name typed by the user ----
    if {![info exists aescans_cable_other_name]} { set aescans_cable_other_name "" }
    frame $w.othrow -bg gray94
    radiobutton $w.othrow.rb -text "Other :" -variable aescans_cable_type -value OTHER \
        -bg gray94 -anchor w -font w.cfont2s -command aescans_cable_gen_id
    entry $w.othrow.ent -textvar aescans_cable_other_name -bg lightyellow -relief sunken \
        -borderwidth 2 -font w.cfont2s -width 28
    pack $w.othrow.rb  -side left -padx {6 4}
    pack $w.othrow.ent -side left -padx 4
    grid $w.othrow -row $r -column 0 -columnspan 2 -sticky w -padx 6 -pady {6 0}
    # typing the name auto-selects Other and regenerates Cable Number + Serial live
    bind $w.othrow.ent <KeyRelease> {
        if {$aescans_cable_type ne "OTHER"} { set aescans_cable_type OTHER }
        aescans_cable_gen_id
    }
    incr r

    # ---- section C : scan cable barcode (consistent with board page) ----
    label $w.sec_c -text "OR Scan Cable Barcode (populates Cable Number below)" -bg gray88 -anchor w -padx 8 -font w.cfont2
    grid $w.sec_c -row $r -column 0 -columnspan 4 -sticky news -padx 12 -pady {16 4}
    incr r
    global AESCANS_IMAGES_DIR
    catch {image delete w.cimg1} ; catch {image delete w.cimg1_raw}
    catch {image delete w.cimg2} ; catch {image delete w.cimg2_raw}
    catch {image delete w.cimg3} ; catch {image delete w.cimg3_raw}
    foreach {img fname sub} {w.cimg1 scanner.png 2 w.cimg2 barcode_2d.png 2 w.cimg3 barcode_printer.png 4} {
        if {[catch {image create photo ${img}_raw -file "$AESCANS_IMAGES_DIR/$fname"}]} {
            image create photo $img
            puts_log "WARNING: cable page image missing: $AESCANS_IMAGES_DIR/$fname"
        } else {
            image create photo $img
            $img copy ${img}_raw -subsample $sub $sub
            image delete ${img}_raw
        }
    }
    # scan row subframe : layout independent of the radio-catalog grid columns
    frame $w.scanrow -bg gray94
    label $w.scanrow.scan_img -image w.cimg1 -bg gray94
    label $w.scanrow.bc_img   -image w.cimg2 -bg gray94
    entry $w.scan_ent -textvar aescans_cable_scan -bg lightyellow -relief sunken -borderwidth 2 -font w.cfont2 -width 28
    frame $w.scanrow.printfr -bg gray94
    label $w.scanrow.printfr.pic -image w.cimg3 -bg gray94
    button $w.scanrow.printfr.btn -text "Print Barcode" -command aescans_print_barcode -height 1 -width 13 -font w.cfont2s
    grid $w.scanrow.printfr.pic -row 0 -column 0
    grid $w.scanrow.printfr.btn -row 1 -column 0 -pady 4
    pack $w.scanrow.scan_img -in $w.scanrow -side left -padx {20 4}
    pack $w.scanrow.bc_img   -in $w.scanrow -side left -padx 4
    pack $w.scan_ent         -in $w.scanrow -side left -padx 10
    pack $w.scanrow.printfr  -in $w.scanrow -side left -padx 14
    grid $w.scanrow -row $r -column 0 -columnspan 4 -sticky w -pady 4
    bind $w.scan_ent <Return> {
        set aescans_cable_number [string trim $aescans_cable_scan]
        aescans_cable_gen_id
    }
    incr r

    # spacer rows below the barcode scan section
    label $w.cspc1 -text " " -bg gray94 -font w.cfont3
    grid $w.cspc1 -row $r -column 0 -columnspan 4 -sticky news
    incr r
    label $w.cspc2 -text " " -bg gray94 -font w.cfont3
    grid $w.cspc2 -row $r -column 0 -columnspan 4 -sticky news
    incr r

    # ---- cable number (hand-entered unit #) + generated test serial ----
    label $w.num_lbl -text "Cable Number :" -bg gray94 -anchor e -font w.cfont2
    entry $w.num_ent -textvar aescans_cable_number -bg white -relief sunken -borderwidth 2 -font w.cfont2 -width 30
    grid $w.num_lbl -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.num_ent -row $r -column 1 -columnspan 3 -sticky w -pady 6
    # manual cable-number typing revalidates (bind MUST follow widget creation)
    bind $w.num_ent <KeyRelease> [list aescans_cable_validate $w]
    incr r

    label $w.id_lbl -text "Cable Serial Number :" -bg gray94 -anchor e -font w.cfont2
    label $w.id_val -textvar aescans_cable_id -bg lightyellow -relief sunken -borderwidth 2 -font w.cfont2 -width 30
    grid $w.id_lbl -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.id_val -row $r -column 1 -columnspan 3 -sticky w -pady 6
    incr r

    label  $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.cfont3
    # nav button container MUST be created before the buttons (see board page note)
    frame $w.btnrow -bg gray94
    button $w.exit -text "Exit"    -command {set aescans_next -1} -height 1 -width 7 -font w.cfont2
    button $w.back -text "< Back"  -command {set aescans_next 2}  -height 1 -width 8 -font w.cfont2
    button $w.next -text "Next  >" -command {set aescans_next 1}  -height 1 -width 9 -font w.cfont2 -state disabled

    # nav buttons in their own row-frame : Back left, Exit centered, Next right,
    # independent of the catalog grid's uneven column widths
    grid $w.btnrow -row $r -column 0 -columnspan 4 -sticky sew -pady 6
    grid $w.back -in $w.btnrow -row 0 -column 0 -sticky w -padx 40
    grid $w.exit -in $w.btnrow -row 0 -column 1
    grid $w.next -in $w.btnrow -row 0 -column 2 -sticky e -padx 40
    # buttons were created before btnrow; raise above the frame or it obscures them
    raise $w.back $w.btnrow ; raise $w.exit $w.btnrow ; raise $w.next $w.btnrow
    grid columnconfigure $w.btnrow 0 -weight 1 -uniform b
    grid columnconfigure $w.btnrow 1 -weight 1 -uniform b
    grid columnconfigure $w.btnrow 2 -weight 1 -uniform b
    grid rowconfigure $w $r -weight 1
    incr r
    grid $w.rev  -row $r -column 0 -columnspan 4 -pady 4 -sticky s

    grid columnconfigure $w 0 -weight 1
    grid columnconfigure $w 1 -weight 1
    grid columnconfigure $w 2 -weight 1
    grid columnconfigure $w 3 -weight 1

    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}

    # fresh page : no cable pre-selected. NOTE: must not be "" - empty string matches the
    # radiobutton default -tristatevalue and renders every radio in tristate (looks selected).
    set aescans_cable_type "NONE"
    set aescans_cable_number ""
    set aescans_cable_id ""
    aescans_cable_validate $w
    focus -force $w.next
    bind $w <Return> "$w.next invoke"

    set aescans_next 0
    vwait aescans_next

    set aescans_cable_win ""
    font delete w.cfont1 ; font delete w.cfont2 ; font delete w.cfont2s ; font delete w.cfont3
    catch {image delete w.cimg1} ; catch {image delete w.cimg2} ; catch {image delete w.cimg3}
    destroy $w

    if {$aescans_next == -1} { return 0 }
    if {$aescans_next == 2}  { return 2 }
    puts_log "INFO: AESCANS cable sel=$aescans_cable_type number=$aescans_cable_number test_sn=$aescans_cable_id"
    return 1
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_demo_banner procedures"
# ------------------------------------------------------------------------------------------
# DEMO MODE banner : prominent orange full-width strip below each page title. Shown on
# every screen when PVA_DEMO is running at the TCL shell (detected by the startup probe).
# Declaring demo mode on-screen removes the need for the blink-verification step (3b).
# ------------------------------------------------------------------------------------------
proc aescans_demo_banner_text {} {
    global AESCANS_DEMO_MODE SIMULATE
    if {[info exists AESCANS_DEMO_MODE] && $AESCANS_DEMO_MODE} { return "D E M O   M O D E" }
    if {[info exists SIMULATE] && $SIMULATE} { return "S I M U L A T E   -   N O   I N S T R U M E N T" }
    return ""
}
proc aescans_demo_banner_grid { w row ncols } {
    set txt [aescans_demo_banner_text]
    if {$txt eq ""} { return 0 }
    catch {font create aescans_demo_font -family Verdana -size 18 -weight bold}
    label $w.demobanner -text $txt -bg "#E8720C" -fg white \
        -font aescans_demo_font -height 1 -relief ridge -borderwidth 2
    grid $w.demobanner -row $row -column 0 -columnspan $ncols -sticky ew -padx 8 -pady 2
    return 1
}
proc aescans_demo_banner_pack { w } {
    set txt [aescans_demo_banner_text]
    if {$txt eq ""} { return }
    catch {font create aescans_demo_font -family Verdana -size 18 -weight bold}
    label $w.demobanner -text $txt -bg "#E8720C" -fg white \
        -font aescans_demo_font -relief ridge -borderwidth 2 -pady 4
    pack $w.demobanner -fill x -padx 8 -pady 2
}

puts_log "DEBUG: aescans_setup_verify_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_setup_verify_dialog
# Description : STEP 3 test setup verification page. Shows the physical setup diagram for the
#               selected DUT type and asks the user to verify link lights before testing.
#               mode = board : PVA powered, Sifos computer on, board powered, golden cable to
#                              Test Port 1, Port 1 LINK light LIT
#               mode = cable : TP-Link TL-SG108 port 4 <-> golden <-> DUT cable <-> golden <->
#                              Sifos Test Port 1; both link lights LIT
# Returns : 1 = RUN TEST, 2 = Back, 0 = Exit
# -----------------------------------------------------------------------------------------------
proc aescans_setup_verify_dialog { mode } {
    global AESCANS_SCRIPT_REV AESCANS_IMAGES_DIR
    global aescans_next SIFOS_INSTRUMENT_IP_ADDRESS AESCANS_PORT_NUM

    # the setup pictures show Test Port 1 ; tell the operator when Port 2 is selected
    set portnote ""
    if {$AESCANS_PORT_NUM ne "1"} {
        set portnote "\nTEST PORT $AESCANS_PORT_NUM SELECTED : use Sifos Test Port $AESCANS_PORT_NUM wherever the picture shows Test Port 1."
    }

    if {$mode eq "board"} {
        set pic board_test_setup.png
        set title "AESCANS - Board Test Setup"
        set verify "Power the DUT board from a 48V bench-top power supply with the CURRENT LIMIT set to 0.5 A.\nAfter RUN TEST the Test Port $AESCANS_PORT_NUM light blinks with test traffic. No blink : check Sifos power ;\nif the orange DEMO MODE banner is shown, exit, then reconnect with : pva_demo OFF + psa $SIFOS_INSTRUMENT_IP_ADDRESS$portnote"
    } else {
        set pic cable_test_setup.png
        set title "AESCANS - Cable Test Setup"
        set verify "Connect the cable under test : Sifos Test Port $AESCANS_PORT_NUM <-> TP-Link Gbps switch Port 4 (no power supply required).\nAfter RUN TEST the Test Port $AESCANS_PORT_NUM light blinks with test traffic. No blink : check Sifos power ;\nif the orange DEMO MODE banner is shown, exit, then reconnect with : pva_demo OFF + psa $SIFOS_INSTRUMENT_IP_ADDRESS$portnote"
    }

    set w [toplevel .[clock seconds]]
    wm geometry $w "1060x800+30+10"
    wm title $w $title

    catch {font delete w.sfont1}; font create w.sfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.sfont2}; font create w.sfont2 -family Verdana -size 12
    catch {font delete w.sfont3}; font create w.sfont3 -family Verdana -size 9

    catch {image delete w.simg_setup}
    if {[catch {image create photo w.simg_setup -file "$AESCANS_IMAGES_DIR/$pic"}]} {
        image create photo w.simg_setup
        puts_log "WARNING: setup image missing: $AESCANS_IMAGES_DIR/$pic"
    }

    frame $w.f0 -bg gray94
    grid $w.f0 -row 0 -column 0 -rowspan 9 -columnspan 4 -sticky news

    label $w.hdr -text "STEP 4. Test Setup Verification" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.sfont1
    grid $w.hdr -row 0 -column 0 -columnspan 4 -sticky news -padx 12 -pady 6
    set dmrow [aescans_demo_banner_grid $w 1 4]

    label $w.pic -image w.simg_setup -bg white -relief sunken -borderwidth 1
    grid $w.pic -row [expr {1 + $dmrow}] -column 0 -columnspan 4 -padx 16 -pady 6

    label $w.verify -text $verify -bg "#E0F7E0" -relief ridge -borderwidth 1 -padx 10 -pady 8 -font w.sfont2 -wraplength 960
    grid $w.verify -row [expr {2 + $dmrow}] -column 0 -columnspan 4 -padx 16 -pady 8 -sticky news

    button $w.exit -text "Exit"      -command {set aescans_next -1} -height 1 -width 7  -font w.sfont2
    button $w.back -text "< Back"    -command {set aescans_next 2}  -height 1 -width 8  -font w.sfont2
    button $w.run  -text "RUN TEST"  -command {set aescans_next 1}  -height 2 -width 12 -font w.sfont1 -bg "#6FC58B" -activebackground "#8FDCA8"

    grid $w.back -row [expr {6 + $dmrow}] -column 0 -pady 6 -sticky s
    grid $w.exit -row [expr {6 + $dmrow}] -column 1 -columnspan 2 -pady 6 -sticky s
    grid $w.run  -row [expr {6 + $dmrow}] -column 3 -pady 6 -sticky se -padx 24
    grid rowconfigure $w [expr {6 + $dmrow}] -weight 1
    label $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.sfont3
    grid $w.rev -row [expr {7 + $dmrow}] -column 0 -columnspan 4 -pady 4 -sticky s

    grid columnconfigure $w 0 -weight 1
    grid columnconfigure $w 1 -weight 1
    grid columnconfigure $w 2 -weight 1
    grid columnconfigure $w 3 -weight 1

    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}
    focus -force $w.run
    bind $w <Return> "$w.run invoke"

    set aescans_next 0
    vwait aescans_next

    font delete w.sfont1 ; font delete w.sfont2 ; font delete w.sfont3
    catch {image delete w.simg_setup}
    destroy $w

    if {$aescans_next == -1} { return 0 }
    if {$aescans_next == 2}  { return 2 }
    puts_log "INFO: AESCANS STEP 3 setup verified ($mode) - RUN TEST"
    return 1
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: sifos_test_info_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : sifos_test_info_dialog 
# Description : presents a dialog to scan the sifo production test information the from bar codes and start the test
# Parmmeters : dialog_title_string - Dialog title
#              TBD document params
# Returns :      TBD document returns 
# -----------------------------------------------------------------------------------------------
proc sifos_test_info_dialog { dialog_title_string radar_1_serial_number radar_1_item_number radar_1_mac_address radar_1_phy_part_number \
                                           radar_2_serial_number radar_2_item_number radar_2_mac_address radar_2_phy_part_number \
                                           radar_1_result radar_1_result_serial_number \
                                           radar_2_result radar_2_result_serial_number } {
    global UHPASS_SCRIPT_REV
    global SIFOS_TEST_INFO_DIALOG_GEOMETRY
    global PVASCRIPTS_DIR

    # Window and Frame Setup
    set w [toplevel .[clock seconds]]
    
    wm resizable $w 0 0                     
    wm geometry  $w $SIFOS_TEST_INFO_DIALOG_GEOMETRY 
    wm title $w "Uhnder MAT3B Ethernet Production Test Info"
    
    frame  $w.f0 -bg gray80 -relief sunken 

    focus -force $w

    # JCM TBD    add Uhnder icon here  wm iconbitmap $wm "<enter bitmap location>"0

    # Create fonts and images   
    catch {font delete w.font0}; font create w.font0 -family Helvetica -size 36 -weight bold 
    catch {font delete w.font1}; font create w.font1 -family Helvetica -size 24 -weight normal 
    catch {font delete w.font2}; font create w.font2 -family Helvetica -size 11 -weight normal 
    catch {font delete w.font3}; font create w.font3 -family Helvetica -size 3    -weight normal 

    # load dialog images; missing files degrade to empty placeholders instead of
    # killing dialog construction (legacy Uhnder assets are not shipped with AESCANS)
    foreach {img fname} {w.img0 2d_scanner_and_barcode.png w.img1 uhnder_logo_1000_scale_6_25.png \
                         w.img2 Pass.png w.img3 Fail.png w.img4 link_test.png w.img5 start.png} {
        catch {image delete $img}
        if {[catch {image create photo $img -file "$PVASCRIPTS_DIR/$fname"}]} {
            image create photo $img
            puts_log "WARNING: dialog image missing: $PVASCRIPTS_DIR/$fname (blank placeholder used)"
        }
    }

    # widget declarations 
    label  $w.l0_0 -text " "                                -bg gray94      -height 1 -font w.font3
    label  $w.l0_2 -text "STEP 1. Scan Radar 1"             -bg gray94  -height 1 -font w.font1
    label  $w.10_3 -image w.img0 
    label  $w.l0_5 -text " "                                -bg gray94  -height 1 -font w.font3
    
    label  $w.l1 -text "Radar 1 : Serial Number "           -bg gray80  -height 1 -padx 8           -font w.font2 
    entry  $w.e1 -textvar $radar_1_serial_number            -bg white   -relief sunken -borderwidth 2   -font w.font2 -takefocus 1
    label  $w.l2 -text "Radar 1 : Item Number   "           -bg gray80  -height 1                       -font w.font2 
    entry  $w.e2 -textvar $radar_1_item_number              -bg white   -relief sunken -borderwidth 2   -font w.font2 
    label  $w.l3 -text "Radar 1 : Mac Address   "           -bg gray80   -height 1                  -font w.font2 
    entry  $w.e3 -textvar $radar_1_mac_address              -bg white   -relief sunken -borderwidth 2       -font w.font2 
    label  $w.l4 -text "Radar 1 : Phy Type      "           -bg gray80  -height 1                       -font w.font2 
    entry  $w.e4 -textvar $radar_1_phy_part_number          -bg white   -relief sunken -borderwidth 2       -font w.font2 

    label  $w.l5_0 -text " "                                -bg gray94  -height 1 -font w.font3
    label  $w.l5_2 -text "STEP 2. Scan Radar 2"             -bg gray94  -height 1 -font w.font1
    label  $w.15_3 -image w.img0 
    label  $w.l5_5 -text " "                                -bg gray94  -height 1 -font w.font3

    label  $w.l6 -text "Radar 2 : Serial Number "           -bg gray80  -height 1 -padx 8               -font w.font2 
    entry  $w.e6 -textvar $radar_2_serial_number                -bg white    -relief sunken -borderwidth 2  -font w.font2 
    label  $w.l7 -text "Radar 2 : Item Number   "               -bg gray80   -height 1                      -font w.font2 
    entry  $w.e7 -textvar $radar_2_item_number              -bg white    -relief sunken -borderwidth 2  -font w.font2 
    label  $w.l8 -text "Radar 2 : Mac Address   "           -bg gray80   -height 1                  -font w.font2 
    entry  $w.e8 -textvar $radar_2_mac_address              -bg white    -relief sunken -borderwidth 2  -font w.font2 
    label  $w.l9 -text "Radar 2 : Phy Type      "           -bg gray80   -height 1                      -font w.font2 
    entry  $w.e9 -textvar $radar_2_phy_part_number          -bg white    -relief sunken -borderwidth 2  -font w.font2 

    label  $w.l10_0 -text " "                               -bg gray94  -height 1 -font w.font3
    label  $w.l10_2 -text "STEP 3. Click Start"             -bg gray94  -height 3 -font w.font1
    label  $w.l10_3 -text " "                               -bg gray94  -height 1 -font w.font3

    button $w.b1  -text "START" -font w.font1               -command {set done 1}   -height 2 -width 12 -borderwidth 2 
    
    # results conditions and layout
    if { $radar_1_result ne "NA" } {        
        label  $w.l11_0  -text " "                          -bg gray20  -height 1 
        label  $w.l11_1  -text " "                              -bg gray94  -height 1    -font w.font3
        label  $w.l11_2  -text " Radar 1 Result "               -bg gray80  -height 1 -relief ridge -borderwidth 1 -font w.font1
        label  $w.l11_3  -image w.img1 
        label  $w.l11_4  -text " Radar 2 Result "               -bg gray80  -height 1 -relief ridge -borderwidth 1 -font w.font1                                    -bg gray80  -height 1 
        label  $w.l11_5  -text "Serial Number"                  -bg gray94  -height 1 -font w.font2
        label  $w.l11_6  -text "MAT3B Version:"                     -bg gray94  -height 1 -font w.font2
        label  $w.l11_7  -text "Serial Number"                  -bg gray94  -height 1 -font w.font2
        label  $w.l11_8  -text $radar_1_result_serial_number        -bg gray94  -height 1 -font w.font2
        label  $w.l11_9  -text "$UHPASS_SCRIPT_REV"                 -bg gray94  -height 1 -font w.font2
        label  $w.l11_10 -text $radar_2_result_serial_number        -bg gray94  -height 1 -font w.font2
        
        # select the result 1 image for PASS/FAIL
        if { $radar_1_result eq "PASS" } { 
            label  $w.l11_11  -image w.img2 
        } else {
            label  $w.l11_11  -image w.img3 
        }
        
        label  $w.l11_12  -image w.img4 
        
        # select the result 2 image for PASS/FAIL
        if { $radar_2_result eq "PASS" } { 
            label  $w.l11_13  -image w.img2
        } else {    
            label  $w.l11_13  -image w.img3
        }   
    }
    
    #bind . <Return> "w.b1 invoke"  JCM TODO attempt to get button to respond to Enter
    
    grid $w.f0                  -sticky news    -columnspan 8 -rowspan 16 

    grid $w.l0_0                    -sticky news -columnspan 8 
    grid $w.l0_2    $w.10_3         -sticky news -columnspan 2 
    grid $w.l0_5                    -sticky news -columnspan 8 

    grid $w.l1 $w.l2 $w.l3 $w.l4    -sticky news    
    grid $w.e1 $w.e2 $w.e3 $w.e4    -sticky news        

    grid $w.l5_0                    -sticky news -columnspan 8 
    grid $w.l5_2 $w.15_3            -sticky news -columnspan 2 
    grid $w.l5_5                    -sticky news -columnspan 8 
    
    grid $w.l6 $w.l7 $w.l8 $w.l9    -sticky news    
    grid $w.e6 $w.e7 $w.e8 $w.e9    -sticky news    
    
    grid $w.l10_0               -sticky news -columnspan 8 
    grid $w.l10_2 $w.b1         -sticky news -columnspan 2  
    grid $w.l10_3               -sticky news -columnspan 8  

    if { $radar_1_result ne "NA" } {        
        
        grid $w.l11_0                   -sticky news -columnspan 8
        grid $w.l11_1                   -sticky news -columnspan 8
        grid $w.l11_2 $w.l11_3 $w.l11_4 -sticky news -columnspan 1 
        grid $w.l11_5 $w.l11_6 $w.l11_7 -sticky news -columnspan 1 
        grid $w.l11_8 $w.l11_9 $w.l11_10 -sticky news -columnspan 1 
        grid $w.l11_11 $w.l11_12 $w.l11_13 -sticky news -columnspan 1 
    }
    
    # set window focus on edit 1 for the barcode scan
    focus -force $w.e1
    
    # Dialog completion     
    vwait done  

    # destruct fonts and images 
    font delete w.font0
    font delete w.font1
    font delete w.font2
    font delete w.font3
    
    image delete w.img0
    image delete w.img1
    image delete w.img2
    image delete w.img3
    image delete w.img4
    image delete w.img5

    destroy $w
    set ::$radar_1_serial_number
    set ::$radar_1_phy_part_number
    set ::$radar_1_mac_address
    set ::$radar_1_item_number
    set ::$radar_2_serial_number
    set ::$radar_2_phy_part_number
    set ::$radar_2_mac_address
    set ::$radar_2_item_number
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: sifos_test_progress_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : sifos_test_progress_dialog 
# Description : presents a dialog to scan the sifo production test information the from bar codes and start the test
# Parmmeters : dialog_title_string - Dialog title
#              TBD document paramsr
# Returns :      TBD document returns 
# -----------------------------------------------------------------------------------------------
proc sifos_test_progress_dialog { dialog_title_string} {
    global UHPASS_SCRIPT_REV
    global PROGRESSBAR_DIALOG_GEOMETRY 
    global PVASCRIPTS_DIR
    
    set w2 [toplevel .[clock seconds]]
    
    wm resizable $w2 0 0                    
    wm geometry  $w2 $PROGRESSBAR_DIALOG_GEOMETRY
    wm title $w2 "Uhnder MAT3B Ethernet Production Test Progress"
    
    frame  $w2.f0 -bg gray80 -relief sunken 

    focus -force $w2
    
    catch {image delete w2.img0}; image create photo w2.img0 -file "$PVASCRIPTS_DIR/test_running.png"  
    catch {image delete w2.img1}; image create photo w2.img1 -file "$PVASCRIPTS_DIR/uhnder_logo_1000_scale_6_25.png"   
    catch {font delete w2.font1}; font create w2.font1 -family Helvetica -size 14 -weight normal 

    label  $w2.l0_1 -text " "                               -bg gray94  -height 1 
    label  $w2.l0_2 -image w2.img1 
    label  $w2.l0_3  -text "MAT3B Version:"                  -bg gray94  -height 1 -font w.font2
    label  $w2.l0_4  -text "$UHPASS_SCRIPT_REV"              -bg gray94  -height 1 -font w.font2
    label  $w2.l0_5 -text " "                               -bg gray94  -height 1 
    label  $w2.l0_6 -image w2.img0
    label  $w2.l0_7 -text " "                               -bg gray94  -height 1
    ttk::progressbar $w2.p1 -orient horizontal -length 100 -mode determinate -variable progress_value
    label  $w2.l0_8 -text " "                               -bg gray94  -height 1
    
    grid $w2.f0                                         -sticky news  
    grid $w2.l0_1                                       -sticky news 
    grid $w2.l0_2                                       -sticky news 
    grid $w2.l0_3                                       -sticky news 
    grid $w2.l0_4                                       -sticky news 
    grid $w2.l0_5                                       -sticky news 
    grid $w2.l0_6                                       -sticky news 
    grid $w2.l0_7                                       -sticky news 
    grid $w2.p1                                         -sticky news           
    grid $w2.l0_8                                       -sticky news                 

    font delete w2.font1
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: update_test_progress{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : update_test_progress 
# Description : procedure to update the test progress bar 
# Parmmeters  : None
# Returns   : None 
# -----------------------------------------------------------------------------------------------
proc update_test_progress {} {
    global progress_value
    global PROGRESSBAR_INCREMENT_TIME

    puts_log "DEBUG: Sifos Update Progress Check Debug Section"

    if {$progress_value ne 100} {
        incr progress_value
        puts_log "Progress: $progress_value" 
        after $PROGRESSBAR_INCREMENT_TIME update_test_progress
    }
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: board test engine (real instrument) procedures"
# ================================================================================================
# STEP 4 REAL BOARD TEST ENGINE (SIMULATE 0)
# ------------------------------------------------------------------------------------------------
# Command handling derived from Sharpa_Ethernet_Connect_Test_v1.tcl (validated on hardware).
# PASS criteria come from AESCANS_BOARD_CRITERIA (board_test_criteria.tcl, sourced at startup).
# Each aescans_bt_* step proc returns a dict:
#     status PASS|FAIL|ABORT   fails {{measurement value criteria} ...}
# Measured data accumulates in the global dict aescans_bt_data for the results CSV.
# ================================================================================================

# results-dict accessor : NA when a measurement never ran (shared by board and cable stores)
proc _bt { key } { global aescans_bt_data
    return [expr {[dict exists $aescans_bt_data $key] ? [dict get $aescans_bt_data $key] : "NA"}] }

# RFC-4180 CSV escaping : quote any field containing comma / quote / newline
# (the test port "1,1" was splitting into two columns and shifting the row)
proc aescans_csv_field { v } {
    if {[regexp {[",\n]} $v]} {
        set v [string map [list \" \"\"] $v]
        return "\"$v\""
    }
    return $v
}
proc aescans_csv_join { lst } {
    set out {}
    foreach v $lst { lappend out [aescans_csv_field $v] }
    return [join $out ","]
}
proc aescans_ts_file {} { return [clock format [clock seconds] -format "%Y-%m-%d_%H-%M-%S"] }
proc aescans_ts_row  {} { return [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"] }

# elapsed-time ticker : call inside per-pair / per-cycle loops so the Elapsed display
# does not freeze during long instrument measurements
proc aescans_rt_elapsed { w } {
    global aescans_rt_t_start AESCANS_CONSOLE
    if {[info exists AESCANS_CONSOLE] && $AESCANS_CONSOLE} { update ; return }
    if {[info exists aescans_rt_t_start] && [winfo exists $w.prog.elapsed]} {
        $w.prog.elapsed configure -text "Elapsed: [expr {[clock seconds] - $aescans_rt_t_start}] s"
    }
    update
}

# event-processing sleep : keeps the Abort button live during hardware waits
proc aescans_bt_msleep { ms } {
    set ::aescans_bt_tick 0
    after $ms {set ::aescans_bt_tick 1}
    vwait ::aescans_bt_tick
}

# parse pva_link_mon multi-token reply by keyword (never by position)
proc aescans_bt_parse_link_stat { raw } {
    set d [dict create state UNKNOWN speed NA polarity NA duplex NA gig_mode NA]
    foreach tok $raw {
        switch -exact -- $tok {
            LINKED - UNLINKED - DISCONNECTED { dict set d state $tok }
            10 - 100 - 1000                  { if {[dict get $d speed] eq "NA"} { dict set d speed $tok } }
            MDI - MDI-X                      { dict set d polarity $tok }
            FULL - HALF                      { dict set d duplex $tok }
            MASTER - SLAVE                   { dict set d gig_mode $tok }
        }
    }
    return $d
}

# parse pva_rx_pwr multi-line reply -> dict status p1..p4 avg (NA when absent)
proc aescans_bt_parse_rx_power { raw } {
    set d [dict create status UNKNOWN p1 NA p2 NA p3 NA p4 NA avg NA]
    if {[regexp {Status:\s*(\S+)} $raw -> st]} { dict set d status $st }
    foreach {key pat} {p1 Rx_Power_1 p2 Rx_Power_2 p3 Rx_Power_3 p4 Rx_Power_4 avg Rx_Power_Avg} {
        if {[regexp "${pat}:\\s*(-?\\d+\\.?\\d*)" $raw -> v]} { dict set d $key $v }
    }
    return $d
}

# restore full auto-negotiation. pva_reset unsupported on this blade firmware -> pva_speed auto
proc aescans_bt_phy_reset { port } {
    if {![catch {pva_reset $port} rslt] && [string first "Not Supported" $rslt] < 0} { return $rslt }
    if {![catch {pva_speed $port auto} rslt]} { return $rslt }
    puts_log "WARNING: could not restore auto-negotiation ($rslt)"
    return "SKIPPED"
}

# force a fixed speed/duplex, with fallback syntax chain
proc aescans_bt_set_speed { port speed duplex } {
    if {![catch {pva_speed $port $speed $duplex} rslt] && [string first "Not Supported" $rslt] < 0} { return $rslt }
    if {![catch {pva_speed $port $speed duplex $duplex} rslt] && [string first "Not Supported" $rslt] < 0} { return $rslt }
    if {![catch {pva_speed $port $speed} rslt]} {
        puts_log "WARNING: duplex keyword rejected - fixed speed only ($rslt)"
        return $rslt
    }
    error "pva_speed failed: $rslt"
}

# ---- Step : instrument connection check (also traps demo mode) ----
proc aescans_bt_conncheck { w } {
    global AESCANS_TEST_PORT aescans_bt_data
    if {[catch {pva_link_mon $AESCANS_TEST_PORT stat} raw]} {
        return [dict create status FAIL fails [list [list "PVA probe response" "command error: $raw" "instrument responds"]]]
    }
    if {[string first "Not Supported by PSA Test Blades" $raw] >= 0} {
        return [dict create status FAIL fails [list [list "PVA probe response" "DEMO MODE reply" "pva_demo OFF + psa connect required"]]]
    }
    dict set aescans_bt_data conncheck OK
    puts_log "INFO: BT conncheck OK : $raw"
    return [dict create status PASS fails {}]
}

# ---- Step : link test - N cycles at fixed speed/duplex, gap between links, timed ----
proc aescans_bt_link_test { w } {
    global AESCANS_TEST_PORT AESCANS_BOARD_CRITERIA aescans_bt_data aescans_test_abort
    set c [dict get $AESCANS_BOARD_CRITERIA link_test]
    set cycles  [dict get $c cycles]
    set speed   [dict get $c speed_mbps]
    set duplex  [dict get $c duplex]
    set gap     [dict get $c gap_ms]
    set tmo     [dict get $c link_timeout_sec]
    set max_t   [dict get $c max_link_time_ms]
    set max_avg [dict get $c max_avg_link_ms]

    if {[catch {aescans_bt_set_speed $AESCANS_TEST_PORT $speed $duplex} err]} {
        return [dict create status FAIL fails [list [list "speed config" $err "pva_speed $speed $duplex accepted"]]]
    }

    set times {}
    set passcnt 0
    for {set i 1} {$i <= $cycles} {incr i} {
        if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
        set t0 [clock milliseconds]
        catch {pva_relink $AESCANS_TEST_PORT} rl
        set linked [expr {[string first LINKED $rl] >= 0 && [string first UNLINKED $rl] < 0}]
        # poll link monitor until deadline if relink reply did not confirm
        set deadline [expr {$t0 + $tmo*1000}]
        while {!$linked && [clock milliseconds] < $deadline} {
            if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
            catch {pva_link_mon $AESCANS_TEST_PORT stat} raw
            set st [aescans_bt_parse_link_stat $raw]
            if {[dict get $st state] eq "LINKED"} { set linked 1 ; break }
            aescans_bt_msleep 20
        }
        set el [expr {[clock milliseconds] - $t0}]
        if {$linked} {
            incr passcnt
            lappend times $el
            puts_log [format "INFO: BT link %2d/%d PASS %4d ms" $i $cycles $el]
        } else {
            lappend times FAIL
            puts_log [format "INFO: BT link %2d/%d FAIL (no link in %d s)" $i $cycles $tmo]
        }
        aescans_bt_msleep $gap
        aescans_rt_elapsed $w
    }

    # stats over successful links
    set sum 0 ; set n 0 ; set tmax 0
    foreach t $times {
        if {$t ne "FAIL"} {
            set sum [expr {$sum + $t}] ; incr n
            if {$t > $tmax} { set tmax $t }
        }
    }
    set avg [expr {$n > 0 ? double($sum)/$n : -1}]
    set avg_s [expr {$n > 0 ? [format "%.1f" $avg] : "NA"}]

    dict set aescans_bt_data link_times $times
    dict set aescans_bt_data link_pass $passcnt
    dict set aescans_bt_data link_avg_ms $avg_s
    dict set aescans_bt_data link_max_ms $tmax
    dict set aescans_bt_data link_speed_cfg $speed
    dict set aescans_bt_data link_duplex_cfg $duplex

    set fails {}
    if {$passcnt < $cycles} {
        lappend fails [list "links achieved" "$passcnt/$cycles" "all $cycles links achieved"]
    }
    if {$n > 0 && $tmax >= $max_t} {
        lappend fails [list "worst link time" "$tmax ms" "< $max_t ms"]
    }
    if {$n > 0 && $avg >= $max_avg} {
        lappend fails [list "average link time" "$avg_s ms" "< $max_avg ms"]
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : SNR on configured pairs (link config must match live speed) ----
proc aescans_bt_snr { w } {
    global AESCANS_TEST_PORT AESCANS_BOARD_CRITERIA aescans_bt_data
    set c [dict get $AESCANS_BOARD_CRITERIA snr]
    set speed [dict get $AESCANS_BOARD_CRITERIA link_test speed_mbps]
    set min_db [dict get $c min_snr_db]
    set avg    [dict get $c avg]
    set fails {}
    foreach p [dict get $c pairs] {
        if {[catch {pva_snr $AESCANS_TEST_PORT pair $p link $speed avg $avg stat} raw]} {
            dict set aescans_bt_data snr_p$p NA
            lappend fails [list "SNR pair $p" "command error" "> $min_db dB"]
            continue
        }
        set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
        if {[llength $vals] == 0} {
            dict set aescans_bt_data snr_p$p NA
            lappend fails [list "SNR pair $p" "no data" "> $min_db dB"]
            continue
        }
        set snr [lindex $vals end]
        dict set aescans_bt_data snr_p$p $snr
        puts_log "INFO: BT SNR pair $p : $snr dB"
        if {$snr <= $min_db} {
            lappend fails [list "SNR pair $p" "$snr dB" "> $min_db dB"]
        }
        aescans_rt_elapsed $w
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : PSD sweep on configured pairs + per-pair CSV + curve criteria ----
proc aescans_bt_psd { w } {
    global AESCANS_TEST_PORT AESCANS_BOARD_CRITERIA aescans_bt_data PVADATA_DIR
    global aescans_serial_number aescans_network_port
    set c [dict get $AESCANS_BOARD_CRITERIA psd]
    set speed  [dict get $AESCANS_BOARD_CRITERIA link_test speed_mbps]
    set start  [dict get $c start_mhz]
    set stop   [dict get $c stop_mhz]
    set avg    [dict get $c avg]
    set min_db [dict get $c min_psd_db]
    set margin [dict get $c near_min_margin_db]
    set nfreq  [dict get $c near_min_freq_mhz]
    set serial [string trim $aescans_serial_number]
    set netport [string trim $aescans_network_port]
    if {$netport ne ""} { set serial "${serial}_${netport}" }
    set ts [aescans_ts_file]
    set fails {}

    foreach p [dict get $c pairs] {
        if {[catch {pva_psd $AESCANS_TEST_PORT pair $p link $speed start $start stop $stop avg $avg stat} raw]} {
            dict set aescans_bt_data psd_min_p$p NA
            dict set aescans_bt_data psd_file_p$p NA
            lappend fails [list "PSD pair $p" "command error" "sweep $start-$stop MHz measured"]
            continue
        }
        # anchor on the PSD: {...} block - leading slot/pair numbers poison naive parsing
        if {![regexp {PSD:\s*\{([^\}]*)\}} $raw -> blk]} {
            dict set aescans_bt_data psd_min_p$p NA
            dict set aescans_bt_data psd_file_p$p NA
            lappend fails [list "PSD pair $p" "no PSD data block" "33-point sweep returned"]
            continue
        }
        set freqs {} ; set amps {}
        foreach {f a} $blk {
            if {$a eq ""} { break }
            lappend freqs $f ; lappend amps $a
        }
        set npts [llength $amps]
        if {$npts == 0} {
            dict set aescans_bt_data psd_min_p$p NA
            dict set aescans_bt_data psd_file_p$p NA
            lappend fails [list "PSD pair $p" "0 points parsed" "33-point sweep returned"]
            continue
        }

        # ---- per-pair CSV : <ts>_pva_psd_board_<serial>_pair_<p>.csv ----
        set fname "${ts}_pva_psd_board_${serial}_pair_${p}.csv"
        set fpath [file join $PVADATA_DIR $fname]
        if {[catch {
            set fh [open $fpath w]
            puts $fh "freq_mhz,psd_db"
            foreach f $freqs a $amps { puts $fh "$f,$a" }
            close $fh
        } werr]} {
            lappend fails [list "PSD pair $p CSV" "write error: $werr" "file written to pvadata"]
            set fname NA
        } else {
            puts_log "INFO: BT PSD pair $p data written : $fpath ($npts points)"
        }
        dict set aescans_bt_data psd_file_p$p $fname

        # ---- criteria ----
        # global minimum + its frequency
        set vmin [lindex $amps 0] ; set fmin [lindex $freqs 0]
        set vmax [lindex $amps 0] ; set imax 0
        for {set i 0} {$i < $npts} {incr i} {
            set a [lindex $amps $i]
            if {$a < $vmin} { set vmin $a ; set fmin [lindex $freqs $i] }
            if {$a > $vmax} { set vmax $a ; set imax $i }
        }
        dict set aescans_bt_data psd_min_p$p $vmin
        dict set aescans_bt_data psd_min_freq_p$p $fmin
        puts_log "INFO: BT PSD pair $p : min $vmin dB @ $fmin MHz, peak $vmax dB @ idx $imax"

        # minimum PSD threshold (parameterized min_psd_db)
        if {$vmin <= $min_db} {
            lappend fails [list "PSD pair $p minimum" "$vmin dB @ $fmin MHz" "> $min_db dB"]
        }
        # no near-minimum values at or below near_min_freq_mhz (parameterized margin + freq) :
        #  1) the curve minimum itself must sit above near_min_freq_mhz (roll-off at high end)
        #  2) margin sweep applies only when the curve swings more than the margin, otherwise
        #     every point is trivially "near" the minimum and the test is meaningless
        # dip detection : a LOCAL minimum at or below near_min_freq_mhz where the curve both
        # falls in and RECOVERS out by more than dip_recovery_db is a genuine notch (resonance
        # or mismatch) and FAILS - independent of total curve swing. A flat noise-floor
        # minimum does not recover, so measurement ripple does not trigger this.
        set dipthr 0.5
        if {[dict exists $c dip_recovery_db]} { set dipthr [dict get $c dip_recovery_db] }
        # linear least-squares fit over the sweep detrends the cable's natural insertion-
        # loss tilt : a candidate local minimum must sit more than dip_fit_margin_db BELOW
        # the fit line before the drop/recover depth test runs. Without this, the global
        # prior/later max search reads normal wideband tilt + end-of-band ripple as a
        # 90 MHz-wide "dip" (real notches are narrow and fall well below the trend line).
        set fitmargin 0.5
        if {[dict exists $c dip_fit_margin_db]} { set fitmargin [dict get $c dip_fit_margin_db] }
        set sx 0.0 ; set sy 0.0 ; set sxx 0.0 ; set sxy 0.0
        for {set k 0} {$k < $npts} {incr k} {
            set xf [lindex $freqs $k] ; set ya [lindex $amps $k]
            set sx  [expr {$sx  + $xf}]       ; set sy  [expr {$sy  + $ya}]
            set sxx [expr {$sxx + $xf * $xf}] ; set sxy [expr {$sxy + $xf * $ya}]
        }
        set fden [expr {$npts * $sxx - $sx * $sx}]
        if {$fden != 0} {
            set fslope [expr {($npts * $sxy - $sx * $sy) / $fden}]
        } else {
            set fslope 0.0
        }
        set ficept [expr {($sy - $fslope * $sx) / $npts}]
        puts_log [format "INFO: PSD pair %s linear fit : %.3f %+.5f*f dB (fit margin %.2f dB)" $p $ficept $fslope $fitmargin]
        for {set i 1} {$i < ($npts - 1)} {incr i} {
            set fi [lindex $freqs $i] ; set ai [lindex $amps $i]
            if {$fi > $nfreq} { break }
            if {$ai > [lindex $amps [expr {$i-1}]] || $ai > [lindex $amps [expr {$i+1}]]} { continue }
            # fit-line gate : skip unless the point is fitmargin below the detrended line
            set fresid [expr {$ai - ($ficept + $fslope * $fi)}]
            if {$fresid > -$fitmargin} { continue }
            set prior_max $ai ; set later_max $ai
            for {set k 0} {$k < $i} {incr k} {
                if {[lindex $amps $k] > $prior_max} { set prior_max [lindex $amps $k] }
            }
            for {set k [expr {$i+1}]} {$k < $npts} {incr k} {
                if {[lindex $amps $k] > $later_max} { set later_max [lindex $amps $k] }
            }
            set drop [expr {$prior_max - $ai}]
            set recv [expr {$later_max - $ai}]
            set depth [expr {$drop < $recv ? $drop : $recv}]
            if {$depth > $dipthr} {
                lappend fails [list "PSD pair $p dip" [format "%.1f dB @ %.0f MHz (depth %.1f dB)" $ai $fi $depth] "no dip > $dipthr dB and > $fitmargin dB below fit at <= $nfreq MHz"]
                break
            }
        }
        # low-Q notch gates (active only when the criteria file defines the keys) : a broad,
        # shallow notch merges into the roll-off and never recovers by dip_recovery_db, so the
        # drop/recover test above misses it (Nov 13 2026, A2107LARM j50 pair 2 : 1.3 dB in,
        # 0.4 dB out, PASS with a live EtherCAT fault on the board).
        #  1) chord sag (dip_chord_sag_db) : excess loss below the straight line from the first
        #     to the last sweep point, at any frequency <= near_min_freq_mhz. A healthy roll-off
        #     accelerates with frequency and sits ON or ABOVE that chord; a notch of any Q sits
        #     below it. The chord is anchored on the band edges, so a notch cannot drag it the
        #     way a wide notch drags the least-squares fit used above.
        #  2) sustained recovery (dip_sustained_db / dip_sustained_pts) : after the curve minimum
        #     (when it lies <= near_min_freq_mhz) the curve stays at least dip_sustained_db above
        #     the minimum for dip_sustained_pts consecutive points. Measurement ripple is one
        #     point wide; the far side of a notch is many.
        if {[dict exists $c dip_chord_sag_db] && $npts >= 3} {
            set sagthr [dict get $c dip_chord_sag_db]
            set f0 [lindex $freqs 0] ; set a0 [lindex $amps 0]
            set f1 [lindex $freqs end] ; set a1 [lindex $amps end]
            set worst 0.0 ; set worst_f $f0
            if {$f1 != $f0} {
                for {set i 1} {$i < ($npts - 1)} {incr i} {
                    set fi [lindex $freqs $i]
                    if {$fi > $nfreq} { break }
                    set chord [expr {$a0 + ($a1 - $a0) * ($fi - $f0) / ($f1 - $f0)}]
                    set sag [expr {[lindex $amps $i] - $chord}]
                    if {$sag < $worst} { set worst $sag ; set worst_f $fi }
                }
            }
            puts_log [format "INFO: PSD pair %s chord sag : %.2f dB @ %.0f MHz (limit -%.2f dB)" $p $worst $worst_f $sagthr]
            if {$worst < -$sagthr} {
                lappend fails [list "PSD pair $p chord sag" [format "%.2f dB below chord @ %.0f MHz" [expr {-$worst}] $worst_f] "no more than $sagthr dB below the first-to-last point line at <= $nfreq MHz"]
            }
        }
        if {[dict exists $c dip_sustained_db] && $fmin <= $nfreq} {
            set susthr [dict get $c dip_sustained_db]
            set suspts 5
            if {[dict exists $c dip_sustained_pts]} { set suspts [dict get $c dip_sustained_pts] }
            set imin 0
            for {set i 0} {$i < $npts} {incr i} {
                if {[lindex $amps $i] == $vmin} { set imin $i ; break }
            }
            set run 0 ; set best 0
            for {set i [expr {$imin + 1}]} {$i < $npts} {incr i} {
                if {([lindex $amps $i] - $vmin) >= ($susthr - 0.005)} {   ;# 0.1 dB data: -0.9 - -1.2 = 0.29999 in binary
                    incr run
                    if {$run > $best} { set best $run }
                } else {
                    set run 0
                }
            }
            puts_log [format "INFO: PSD pair %s sustained recovery : %d consecutive points >= %.2f dB above the %.1f dB minimum (limit %d)" $p $best $susthr $vmin $suspts]
            if {$best >= $suspts} {
                lappend fails [list "PSD pair $p recovery after minimum" [format "%.1f dB @ %.0f MHz, then >= %.2f dB higher for %d points" $vmin $fmin $susthr $best] "a minimum at <= $nfreq MHz must not recover (low-Q notch)"]
            }
        }
        # position-of-minimum rules apply only when the curve has a real drop : when the
        # total swing is within the margin the curve is flat and the min location is noise
        if {($vmax - $vmin) > $margin} {
            if {$fmin <= $nfreq} {
                lappend fails [list "PSD pair $p minimum location" "$vmin dB @ $fmin MHz" "minimum above $nfreq MHz"]
            }
            set bad_f {}
            for {set i 0} {$i < $npts} {incr i} {
                set a [lindex $amps $i] ; set f [lindex $freqs $i]
                if {$f <= $nfreq && $a <= ($vmin + $margin)} { lappend bad_f $f }
            }
            if {[llength $bad_f]} {
                lappend fails [list "PSD pair $p near-minimum" "within $margin dB of min at [lindex $bad_f 0] MHz" "none at <= $nfreq MHz"]
            }
        }
        # NOTE: no curve-shape requirement. The curve does not need to rise or roll off -
        # the criteria are purely: minimum > min_psd_db, and no drop to a near-minimum at
        # frequencies at or below near_min_freq_mhz (the bandwidth roll-off frequency).
        aescans_rt_elapsed $w
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : Rx Power on configured pairs ----
# At 100BaseTX the PVA receives on a single pair; toggle polarity MDI/MDI-X to land on
# each of pairs 2 and 3, relink, measure, and take whichever Rx_Power_N the reply carries.
proc aescans_bt_rxpwr { w } {
    global AESCANS_TEST_PORT AESCANS_BOARD_CRITERIA aescans_bt_data aescans_test_abort
    set c [dict get $AESCANS_BOARD_CRITERIA rx_power]
    set min_db [dict get $c min_rx_db]
    set want [dict get $c pairs]
    set got [dict create]
    set fails {}

    set tmo [dict get $AESCANS_BOARD_CRITERIA link_test link_timeout_sec]
    foreach pol {mdi mdi-x} {
        if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
        catch {pva_polarity $AESCANS_TEST_PORT $pol} perr
        puts_log "DEBUG: BT rx_pwr polarity $pol reply : $perr"
        catch {pva_relink $AESCANS_TEST_PORT} rl
        # poll until LINKED at the new polarity - a fixed sleep can read UNLINKED and lose the pair
        set linked 0
        set deadline [expr {[clock milliseconds] + $tmo*1000}]
        while {[clock milliseconds] < $deadline} {
            if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
            catch {pva_link_mon $AESCANS_TEST_PORT stat} lm
            if {[dict get [aescans_bt_parse_link_stat $lm] state] eq "LINKED"} { set linked 1 ; break }
            aescans_bt_msleep 50
        }
        if {!$linked} {
            puts_log "WARNING: BT rx_pwr no link at polarity $pol within $tmo s"
            continue
        }
        aescans_bt_msleep 150
        if {[catch {pva_rx_pwr $AESCANS_TEST_PORT stat} raw]} {
            puts_log "WARNING: BT rx_pwr command error at polarity $pol : $raw"
            continue
        }
        puts_log "DEBUG: BT rx_pwr raw at polarity $pol : $raw"
        set d [aescans_bt_parse_rx_power $raw]
        foreach p $want {
            set v [dict get $d p$p]
            if {$v ne "NA" && ![dict exists $got $p]} {
                dict set got $p $v
                puts_log "INFO: BT Rx power pair $p ($pol) : $v dB"
            }
        }
        aescans_rt_elapsed $w
    }
    catch {pva_polarity $AESCANS_TEST_PORT auto}

    foreach p $want {
        if {[dict exists $got $p]} {
            set v [dict get $got $p]
            dict set aescans_bt_data rx_p$p $v
            if {$v <= $min_db} {
                lappend fails [list "Rx power pair $p" "$v dB" "> $min_db dB"]
            }
        } else {
            dict set aescans_bt_data rx_p$p NA
            lappend fails [list "Rx power pair $p" "no measurement" "> $min_db dB"]
        }
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : evaluate + store the results CSV ----
# <ts>_pva_sifos_board_<serial>_<PASS|FAIL>.csv  in PVADATA_DIR (../pvadata)
# Columns follow the Boards tab of EtherCAT_Sifos_Tests_Result_Spreadsheet.xlsx (flattened).
proc aescans_bt_store { w } {
    global aescans_bt_data aescans_bt_fail_count PVADATA_DIR AESCANS_TEST_PORT
    global aescans_part_number aescans_serial_number aescans_network_port AESCANS_BOARD_CRITERIA
    set serial [string trim $aescans_serial_number]
    set netport [string trim $aescans_network_port]
    set overall [expr {$aescans_bt_fail_count == 0 ? "PASS" : "FAIL"}]
    set ts [aescans_ts_file]
    if {$netport ne ""} {
        set fname "${ts}_pva_sifos_board_${serial}_${netport}_${overall}.csv"
    } else {
        set fname "${ts}_pva_sifos_board_${serial}_${overall}.csv"
    }
    set fpath [file join $PVADATA_DIR $fname]

    set lc [dict get $AESCANS_BOARD_CRITERIA link_test]
    set cycles [dict get $lc cycles]

    # column D = board network port ; instrument slot / port split to eliminate the "1,1" comma
    set hdr [list record_ts test_number part_number serial_number network_port instrument_slot instrument_port \
        link_speed_cfg duplex_cfg links_attempted links_passed]
    for {set i 1} {$i <= $cycles} {incr i} { lappend hdr "link_time_${i}_ms" }
    lappend hdr avg_link_time_ms max_link_time_ms snr_pair2_db snr_pair3_db \
        psd_min_pair2_db psd_min_freq_pair2_mhz psd_file_pair2 \
        psd_min_pair3_db psd_min_freq_pair3_mhz psd_file_pair3 \
        rx_pwr_pair2_db rx_pwr_pair3_db fail_count overall_result

    set inst_slot [lindex [split $AESCANS_TEST_PORT ","] 0]
    set inst_port [lindex [split $AESCANS_TEST_PORT ","] 1]
    set row [list [aescans_ts_row] [_bt test_number] [string trim $aescans_part_number] [string trim $aescans_serial_number] \
        $netport $inst_slot $inst_port [_bt link_speed_cfg] [_bt link_duplex_cfg] \
        $cycles [_bt link_pass]]
    set times [_bt link_times]
    for {set i 0} {$i < $cycles} {incr i} {
        lappend row [expr {$times ne "NA" && $i < [llength $times] ? [lindex $times $i] : "NA"}]
    }
    lappend row [_bt link_avg_ms] [_bt link_max_ms] [_bt snr_p2] [_bt snr_p3] \
        [_bt psd_min_p2] [_bt psd_min_freq_p2] [_bt psd_file_p2] \
        [_bt psd_min_p3] [_bt psd_min_freq_p3] [_bt psd_file_p3] \
        [_bt rx_p2] [_bt rx_p3] $aescans_bt_fail_count $overall

    if {[catch {
        file mkdir $PVADATA_DIR
        set fh [open $fpath w]
        puts $fh [aescans_csv_join $hdr]
        puts $fh [aescans_csv_join $row]
        close $fh
    } werr]} {
        return [dict create status FAIL fails [list [list "results CSV" "write error: $werr" "file written to pvadata"]]]
    }
    puts_log "INFO: BT results written : $fpath ($overall)"
    dict set aescans_bt_data results_file $fname
    return [dict create status PASS fails {}]
}

# split one CSV line honoring RFC-4180 quoting (our writer quotes fields like "1,1")
proc aescans_csv_split { line } {
    set out {}
    set field ""
    set inq 0
    set n [string length $line]
    for {set i 0} {$i < $n} {incr i} {
        set ch [string index $line $i]
        if {$inq} {
            if {$ch eq "\""} {
                if {[string index $line [expr {$i+1}]] eq "\""} { append field "\"" ; incr i } else { set inq 0 }
            } else { append field $ch }
        } else {
            if {$ch eq "\""} { set inq 1 } elseif {$ch eq ","} { lappend out $field ; set field "" } else { append field $ch }
        }
    }
    lappend out $field
    return $out
}

# -----------------------------------------------------------------------------------------------
# Name : aescans_show_psd_plot
# Description : plot the PSD curves from the last test run on a Tk canvas, with the PASS
#               criteria drawn in : min PSD threshold (red dashed) and the near-minimum
#               frequency bound (green dotted). Reads the per-pair CSVs recorded in
#               aescans_bt_data (psd_file_pN) from the pvadata directory.
# Parmmeters : none
# Returns : none
# -----------------------------------------------------------------------------------------------
proc aescans_show_psd_plot { {iter ""} } {
    global aescans_bt_data PVADATA_DIR AESCANS_CABLE_CRITERIA
    global aescans_cu_last_run_dir aescans_cu_last_tn
    set pcolors [dict create 1 "#1B62A8" 2 "#E08A1E" 3 "#1E8A3C" 4 "#C22020"]
    # collect the per-pair CSVs : iteration files (custom) or last-run files (board/cable)
    set curves {}
    if {$iter ne "" && [info exists aescans_cu_last_run_dir] && $aescans_cu_last_run_dir ne ""} {
        foreach p {1 2 3 4} {
            set fp [file join $aescans_cu_last_run_dir "${aescans_cu_last_tn}_Test-${iter}_Pair_${p}.csv"]
            if {[file exists $fp]} { lappend curves [list $p $fp] }
        }
    } else {
        foreach p {1 2 3 4} {
            if {[info exists aescans_bt_data] && [dict exists $aescans_bt_data psd_file_p$p]} {
                set fn [dict get $aescans_bt_data psd_file_p$p]
                if {$fn ne "NA"} {
                    set fp [file join $PVADATA_DIR $fn]
                    if {[file exists $fp]} { lappend curves [list $p $fp] }
                }
            }
        }
    }
    if {![llength $curves]} {
        if {$iter ne ""} {
            tk_messageBox -type ok -icon info -title "PSD Plot" \
                -message "No PSD data files for iteration $iter." \
                -detail "PSD sweep files are stored per iteration only when PSD is selected in the custom test."
        } else {
            tk_messageBox -type ok -icon info -title "PSD Plot" \
                -message "No PSD data files from the last run." \
                -detail "Run a board or cable test first (simulation runs do not store PSD data)."
        }
        return
    }
    # criteria lines (board and cable currently share these values)
    set min_db [dict get $AESCANS_CABLE_CRITERIA psd min_psd_db]
    set nfreq  [dict get $AESCANS_CABLE_CRITERIA psd near_min_freq_mhz]

    # read all curves, find data extents
    set data {}
    set ymin $min_db ; set ymax 0.0
    foreach cv $curves {
        set p [lindex $cv 0] ; set fp [lindex $cv 1]
        set pts {}
        if {[catch {
            set fh [open $fp r]
            gets $fh ;# header
            while {[gets $fh line] >= 0} {
                set parts [split $line ","]
                if {[llength $parts] == 2} {
                    lappend pts [lindex $parts 0] [lindex $parts 1]
                    set a [lindex $parts 1]
                    if {$a < $ymin} { set ymin $a }
                    if {$a > $ymax} { set ymax $a }
                }
            }
            close $fh
        } rerr]} { continue }
        if {[llength $pts]} { lappend data [list $p $pts] }
    }
    set ymin [expr {floor($ymin) - 1}]
    set ymax [expr {ceil($ymax) + 1}]

    set pw .aescans_psdplot
    catch {destroy $pw}
    toplevel $pw
    if {$iter ne ""} {
        wm title $pw "PSD Plot - iteration $iter - pairs [join [lmap c $curves {lindex $c 0}] {, }]"
    } else {
        wm title $pw "PSD Plot - pairs [join [lmap c $curves {lindex $c 0}] {, }]"
    }
    wm geometry $pw "860x600+100+60"
    catch {font delete pfont1}; font create pfont1 -family Verdana -size 10
    catch {font delete pfont2}; font create pfont2 -family Verdana -size 12 -weight bold

    set CW 840 ; set CH 520
    set ML 60 ; set MR 20 ; set MT 30 ; set MB 45
    canvas $pw.c -width $CW -height $CH -bg white
    pack $pw.c -padx 8 -pady 6
    set x0 $ML ; set x1 [expr {$CW - $MR}]
    set y0 [expr {$CH - $MB}] ; set y1 $MT
    set fmax 100.0
    proc _px { f x0 x1 fmax } { return [expr {$x0 + ($x1-$x0) * $f / $fmax}] }
    proc _py { a y0 y1 ymin ymax } { return [expr {$y0 - ($y0-$y1) * ($a - $ymin) / ($ymax - $ymin)}] }

    # grid + axes
    for {set f 0} {$f <= 100} {incr f 10} {
        set X [_px $f $x0 $x1 $fmax]
        $pw.c create line $X $y0 $X $y1 -fill gray88
        $pw.c create text $X [expr {$y0+14}] -text $f -font pfont1
    }
    for {set a [expr {int($ymin)}]} {$a <= $ymax} {incr a} {
        set Y [_py $a $y0 $y1 $ymin $ymax]
        $pw.c create line $x0 $Y $x1 $Y -fill gray88
        $pw.c create text [expr {$x0-22}] $Y -text $a -font pfont1
    }
    $pw.c create rectangle $x0 $y1 $x1 $y0 -outline gray40
    $pw.c create text [expr {($x0+$x1)/2}] [expr {$y0+32}] -text "Frequency (MHz)" -font pfont1
    $pw.c create text 16 [expr {($y0+$y1)/2}] -text "PSD\n(dB)" -font pfont1 -justify center

    # criteria : min PSD (red dashed) + near-min frequency bound (green dotted)
    set Ymin [_py $min_db $y0 $y1 $ymin $ymax]
    $pw.c create line $x0 $Ymin $x1 $Ymin -fill "#C22020" -dash {8 4} -width 2
    $pw.c create text [expr {$x0+90}] [expr {$Ymin-9}] -text "min PSD > $min_db dB" -fill "#C22020" -font pfont1
    set Xnf [_px $nfreq $x0 $x1 $fmax]
    $pw.c create line $Xnf $y0 $Xnf $y1 -fill "#1E8A3C" -dash {2 4} -width 2
    $pw.c create text [expr {$Xnf-2}] [expr {$y1+10}] -text "$nfreq MHz" -fill "#1E8A3C" -font pfont1 -anchor e

    # curves + legend
    set ly $y1
    foreach d $data {
        set p [lindex $d 0] ; set pts [lindex $d 1]
        set col [dict get $pcolors $p]
        set coords {}
        set vmin 999 ; set fmin 0
        foreach {f a} $pts {
            lappend coords [_px $f $x0 $x1 $fmax] [_py $a $y0 $y1 $ymin $ymax]
            if {$a < $vmin} { set vmin $a ; set fmin $f }
        }
        $pw.c create line $coords -fill $col -width 2
        foreach {f a} $pts {
            set X [_px $f $x0 $x1 $fmax] ; set Y [_py $a $y0 $y1 $ymin $ymax]
            $pw.c create oval [expr {$X-2}] [expr {$Y-2}] [expr {$X+2}] [expr {$Y+2}] -fill $col -outline $col
        }
        $pw.c create text [expr {$x1-150}] [expr {$ly+12}] -anchor w -font pfont1 -fill $col \
            -text "Pair $p   min $vmin dB @ [format %.0f $fmin] MHz"
        incr ly 16
    }

    button $pw.close -text "Close" -command [list destroy $pw] -height 1 -width 10 -font pfont2
    pack $pw.close -pady 6
}

# -----------------------------------------------------------------------------------------------
# Name : aescans_show_results
# Description : report viewer for the stored pva_sifos results CSV. Uses the file written by
#               the just-finished run when available, otherwise the newest pva_sifos CSV in
#               pvadata. Shows field : value pairs (transposed - the row is 30+ columns wide).
# Parmmeters : none
# Returns : none
# -----------------------------------------------------------------------------------------------
# ---- render one result row (idx : 0-based) into the viewer text panel ----
proc aescans_results_render { rw hdr rows idx } {
    if {$idx < 0 || $idx >= [llength $rows]} { return }
    set row [lindex $rows $idx]
    $rw.body.t configure -state normal
    $rw.body.t delete 1.0 end
    foreach h $hdr v $row {
        if {$h eq ""} { continue }
        $rw.body.t insert end [format "%-26s : %s\n" $h $v]
    }
    $rw.body.t tag configure passline -font rfont1 -foreground "#1E8A3C"
    $rw.body.t tag configure failline -font rfont1 -foreground "#C22020"
    foreach key {overall_result iteration_result} {
        set kidx [lsearch -exact $hdr $key]
        if {$kidx < 0} { continue }
        set res [lindex $row $kidx]
        set pos [$rw.body.t search $key 1.0 end]
        if {$pos ne ""} {
            $rw.body.t tag add [expr {$res eq "PASS" ? "passline" : "failline"}] \
                "$pos linestart" "$pos lineend"
        }
    }
    $rw.body.t configure -state disabled
}

# ---- iteration spinbox callback : render the dialed iteration's row ----
proc aescans_results_show_iter { rw hdr rows } {
    if {![winfo exists $rw.btns.itspin]} { return }
    set it [$rw.btns.itspin get]
    if {![string is integer -strict $it] || $it < 1 || $it > [llength $rows]} { return }
    aescans_results_render $rw $hdr $rows [expr {$it - 1}]
}

# ---- PSD Plot from the viewer : custom plots the dialed iteration ----
proc aescans_results_plot { rw is_custom } {
    if {$is_custom && [winfo exists $rw.btns.itspin]} {
        set it [$rw.btns.itspin get]
        if {[string is integer -strict $it] && $it >= 1} {
            aescans_show_psd_plot $it
            return
        }
    }
    aescans_show_psd_plot
}

# ---- Summary Results (custom) : PASS / FAIL per iteration ----
proc aescans_cu_show_summary { hdr rows } {
    set iidx [lsearch -exact $hdr iteration]
    set ridx [lsearch -exact $hdr iteration_result]
    set fidx [lsearch -exact $hdr fail_count]
    set tidx [lsearch -exact $hdr failed_tests]
    set sw .aescans_cusummary
    catch {destroy $sw}
    toplevel $sw
    wm title $sw "Summary Results - per iteration"
    wm geometry $sw "560x600+140+80"
    catch {font delete sfnt1}; font create sfnt1 -family Courier -size 12
    catch {font delete sfnt2}; font create sfnt2 -family Verdana -size 12 -weight bold
    set np 0 ; set nf 0 ; set na 0
    foreach r $rows {
        set res [lindex $r $ridx]
        if {$res eq "PASS"} { incr np } elseif {$res eq "FAIL"} { incr nf } else { incr na }
    }
    set hd "Iterations: [llength $rows]    PASS: $np    FAIL: $nf"
    if {$na > 0} { append hd "    ABORTED: $na" }
    label $sw.hd -text $hd -font sfnt2 -bg gray88 -relief ridge -borderwidth 1 -pady 6
    pack $sw.hd -fill x -padx 8 -pady 6
    aescans_demo_banner_pack $sw
    frame $sw.body
    pack $sw.body -fill both -expand 1 -padx 8
    text $sw.body.t -font sfnt1 -wrap none -yscrollcommand [list $sw.body.sb set]
    scrollbar $sw.body.sb -orient vertical -command [list $sw.body.t yview]
    pack $sw.body.sb -side right -fill y
    pack $sw.body.t  -side left  -fill both -expand 1
    $sw.body.t tag configure pass -foreground "#1E8A3C"
    $sw.body.t tag configure fail -foreground "#C22020"
    $sw.body.t tag configure abrt -foreground "#C46A10"
    foreach r $rows {
        set it [lindex $r $iidx] ; set res [lindex $r $ridx]
        if {$res eq "PASS"} { set tg pass } elseif {$res eq "FAIL"} { set tg fail } else { set tg abrt }
        if {$tidx >= 0} {
            # which test TYPES failed (SNR PSD ...) - pairs intentionally not listed
            set ft [lindex $r $tidx]
            if {$res eq "PASS" || $ft eq "-" || $ft eq ""} {
                $sw.body.t insert end [format "Iteration %-6s : %s\n" $it $res] $tg
            } else {
                $sw.body.t insert end [format "Iteration %-6s : %-8s %s\n" $it $res $ft] $tg
            }
        } else {
            set fc [lindex $r $fidx]
            $sw.body.t insert end [format "Iteration %-6s : %-8s    fails: %s\n" $it $res $fc] $tg
        }
    }
    $sw.body.t configure -state disabled
    button $sw.close -text "Close" -command [list destroy $sw] -height 1 -width 10 -font sfnt2
    pack $sw.close -pady 8
}

proc aescans_show_results {} {
    global aescans_bt_data PVADATA_DIR
    set fpath ""
    if {[info exists aescans_bt_data] && [dict exists $aescans_bt_data results_file]} {
        set fpath [file join $PVADATA_DIR [dict get $aescans_bt_data results_file]]
    }
    if {$fpath eq "" || ![file exists $fpath]} {
        set candidates [lsort [glob -nocomplain -directory $PVADATA_DIR *_pva_sifos_*.csv]]
        if {[llength $candidates]} { set fpath [lindex $candidates end] }
    }
    if {$fpath eq "" || ![file exists $fpath]} {
        tk_messageBox -type ok -icon info -title "Test Results" \
            -message "No stored test results found." \
            -detail "No *_pva_sifos_*.csv files in $PVADATA_DIR (simulation runs do not store results)."
        return
    }
    if {[catch {
        set fh [open $fpath r]
        set hdr_line [gets $fh]
        set rows {}
        while {[gets $fh line] >= 0} {
            if {[string trim $line] ne ""} { lappend rows [aescans_csv_split $line] }
        }
        close $fh
    } err]} {
        tk_messageBox -type ok -icon warning -title "Test Results" -message "Cannot read results file." -detail $err
        return
    }
    set hdr [aescans_csv_split $hdr_line]
    if {![llength $rows]} {
        tk_messageBox -type ok -icon info -title "Test Results" \
            -message "Results file contains no data rows." -detail [file tail $fpath]
        return
    }
    # custom results carry one row per iteration
    set is_custom [expr {[lsearch -exact $hdr iteration] >= 0}]
    # PSD selected? any psd column holding real data (not N/A / ERR) anywhere in the run
    set psd_any 0
    foreach p {1 2 3 4} {
        set cidx [lsearch -exact $hdr "psd_min_pair${p}_db"]
        if {$cidx < 0} { continue }
        foreach r $rows {
            set v [lindex $r $cidx]
            if {$v ni {N/A NA ERR ""}} { set psd_any 1 ; break }
        }
        if {$psd_any} { break }
    }

    set rw .aescans_results
    catch {destroy $rw}
    toplevel $rw
    wm title $rw "Test Results - [file tail $fpath]"
    wm geometry $rw "980x640+60+40"
    catch {font delete rfont1}; font create rfont1 -family Courier -size 11
    catch {font delete rfont2}; font create rfont2 -family Verdana -size 12 -weight bold
    label $rw.title -text "[file tail $fpath]" -font rfont2 -bg gray88 -relief ridge -borderwidth 1 -pady 6
    pack $rw.title -fill x -padx 8 -pady 6
    aescans_demo_banner_pack $rw
    frame $rw.body
    pack $rw.body -fill both -expand 1 -padx 8
    text $rw.body.t -font rfont1 -wrap none \
        -yscrollcommand [list $rw.body.sb set] -xscrollcommand [list $rw.body.sbx set]
    scrollbar $rw.body.sb  -orient vertical   -command [list $rw.body.t yview]
    scrollbar $rw.body.sbx -orient horizontal -command [list $rw.body.t xview]
    pack $rw.body.sb  -side right  -fill y
    pack $rw.body.sbx -side bottom -fill x
    pack $rw.body.t   -side left   -fill both -expand 1

    frame $rw.btns
    pack $rw.btns -pady 8
    if {$is_custom} {
        # iteration selector : drives both the displayed row and the PSD Plot
        label $rw.btns.itlbl -text "Iteration :" -font rfont2
        spinbox $rw.btns.itspin -from 1 -to [llength $rows] -increment 1 -width 6 \
            -font rfont2 -justify center \
            -command [list aescans_results_show_iter $rw $hdr $rows]
        bind $rw.btns.itspin <KeyRelease> [list aescans_results_show_iter $rw $hdr $rows]
        pack $rw.btns.itlbl  -side left -padx {12 4}
        pack $rw.btns.itspin -side left -padx {0 16}
        button $rw.btns.sum -text "Summary Results" -height 1 -width 16 -font rfont2 \
            -command [list aescans_cu_show_summary $hdr $rows]
        pack $rw.btns.sum -side left -padx 12
    }
    button $rw.btns.plot -text "PSD Plot" -height 1 -width 12 -font rfont2 \
        -command [list aescans_results_plot $rw $is_custom]
    button $rw.btns.close -text "Close" -command [list destroy $rw] -height 1 -width 10 -font rfont2
    pack $rw.btns.plot -side left -padx 12
    pack $rw.btns.close -side left -padx 12

    if {$is_custom} {
        # PSD Plot grayed when PSD was not part of the custom test
        if {!$psd_any} { $rw.btns.plot configure -state disabled }
        # open on the most recent iteration
        $rw.btns.itspin set [llength $rows]
        aescans_results_render $rw $hdr $rows [expr {[llength $rows] - 1}]
    } else {
        aescans_results_render $rw $hdr $rows 0
    }
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: cable test engine (real instrument) procedures"
# ================================================================================================
# STEP 4 REAL CABLE TEST ENGINE (SIMULATE 0)
# ------------------------------------------------------------------------------------------------
# Link partner : Gbps Ethernet switch. All link cycles auto-negotiate and are expected to land
# at 1000BaseT (expected_speed criteria). Signal measurements run at 1000BaseT on all 4 pairs.
# Echo / Crosstalk require the stored port calibrations (pva_show_cal <chassis-ip> to verify).
# PASS criteria come from AESCANS_CABLE_CRITERIA (cable_test_criteria.tcl).
# Shares helpers, aescans_bt_data and the Results viewer with the board engine.
# ================================================================================================

# ---- Step : link test - N auto-negotiated cycles, record speed + time per cycle ----
proc aescans_ct_link_test { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data aescans_test_abort
    set c [dict get $AESCANS_CABLE_CRITERIA link_test]
    set cycles  [dict get $c cycles]
    set gap     [dict get $c gap_ms]
    set tmo     [dict get $c link_timeout_sec]
    set exp_spd [dict get $c expected_speed]
    set max_t   [dict get $c max_link_time_ms]
    set max_avg [dict get $c max_avg_link_ms]

    # full auto-negotiation (pva_reset falls back to pva_speed auto)
    aescans_bt_phy_reset $AESCANS_TEST_PORT

    set times {}
    set speeds {}
    set passcnt 0
    set wrong_speed 0
    for {set i 1} {$i <= $cycles} {incr i} {
        if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
        set t0 [clock milliseconds]
        catch {pva_relink $AESCANS_TEST_PORT} rl
        set linked [expr {[string first LINKED $rl] >= 0 && [string first UNLINKED $rl] < 0}]
        set spd NA
        set deadline [expr {$t0 + $tmo*1000}]
        while {[clock milliseconds] < $deadline} {
            if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
            catch {pva_link_mon $AESCANS_TEST_PORT stat} raw
            set st [aescans_bt_parse_link_stat $raw]
            if {[dict get $st state] eq "LINKED"} {
                set linked 1
                set spd [dict get $st speed]
                break
            }
            aescans_bt_msleep 20
        }
        set el [expr {[clock milliseconds] - $t0}]
        if {$linked} {
            incr passcnt
            lappend times $el
            lappend speeds $spd
            if {$exp_spd ne "any" && $spd ne $exp_spd} { incr wrong_speed }
            puts_log [format "INFO: CT link %2d/%d PASS speed=%-4s %4d ms" $i $cycles $spd $el]
        } else {
            lappend times FAIL
            lappend speeds FAIL
            puts_log [format "INFO: CT link %2d/%d FAIL (no link in %d s)" $i $cycles $tmo]
        }
        aescans_bt_msleep $gap
        aescans_rt_elapsed $w
    }

    set sum 0 ; set n 0 ; set tmax 0
    foreach t $times {
        if {$t ne "FAIL"} {
            set sum [expr {$sum + $t}] ; incr n
            if {$t > $tmax} { set tmax $t }
        }
    }
    set avg [expr {$n > 0 ? double($sum)/$n : -1}]
    set avg_s [expr {$n > 0 ? [format "%.1f" $avg] : "NA"}]

    dict set aescans_bt_data link_times $times
    dict set aescans_bt_data link_speeds $speeds
    dict set aescans_bt_data link_pass $passcnt
    dict set aescans_bt_data link_avg_ms $avg_s
    dict set aescans_bt_data link_max_ms $tmax
    dict set aescans_bt_data link_speed_cfg auto
    dict set aescans_bt_data link_duplex_cfg auto

    set fails {}
    if {$passcnt < $cycles} {
        lappend fails [list "links achieved" "$passcnt/$cycles" "all $cycles links achieved"]
    }
    if {$wrong_speed > 0} {
        lappend fails [list "negotiated speed" "$wrong_speed link(s) not at $exp_spd" "all links at ${exp_spd}BaseT"]
    }
    if {$n > 0 && $tmax >= $max_t} {
        lappend fails [list "worst link time" "$tmax ms" "< $max_t ms"]
    }
    if {$n > 0 && $avg >= $max_avg} {
        lappend fails [list "average link time" "$avg_s ms" "< $max_avg ms"]
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : SNR on all pairs at 1000BaseT ----
proc aescans_ct_snr { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data
    set c [dict get $AESCANS_CABLE_CRITERIA snr]
    set speed [dict get $AESCANS_CABLE_CRITERIA link_test expected_speed]
    set min_db [dict get $c min_snr_db]
    set avg    [dict get $c avg]
    set fails {}
    foreach p [dict get $c pairs] {
        if {[catch {pva_snr $AESCANS_TEST_PORT pair $p link $speed avg $avg stat} raw]} {
            dict set aescans_bt_data snr_p$p NA
            lappend fails [list "SNR pair $p" "command error" "> $min_db dB"]
            continue
        }
        set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
        if {[llength $vals] == 0} {
            dict set aescans_bt_data snr_p$p NA
            lappend fails [list "SNR pair $p" "no data" "> $min_db dB"]
            continue
        }
        set snr [lindex $vals end]
        dict set aescans_bt_data snr_p$p $snr
        puts_log "INFO: CT SNR pair $p : $snr dB"
        if {$snr <= $min_db} {
            lappend fails [list "SNR pair $p" "$snr dB" "> $min_db dB"]
        }
        aescans_rt_elapsed $w
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : PSD sweep on all pairs at 1000BaseT + per-pair CSV ----
proc aescans_ct_psd { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data PVADATA_DIR
    global aescans_cable_id
    set c [dict get $AESCANS_CABLE_CRITERIA psd]
    set speed  [dict get $AESCANS_CABLE_CRITERIA link_test expected_speed]
    set start  [dict get $c start_mhz]
    set stop   [dict get $c stop_mhz]
    set avg    [dict get $c avg]
    set min_db [dict get $c min_psd_db]
    set margin [dict get $c near_min_margin_db]
    set nfreq  [dict get $c near_min_freq_mhz]
    set serial [string trim $aescans_cable_id]
    set ts [aescans_ts_file]
    set fails {}

    foreach p [dict get $c pairs] {
        if {[catch {pva_psd $AESCANS_TEST_PORT pair $p link $speed start $start stop $stop avg $avg stat} raw]} {
            dict set aescans_bt_data psd_min_p$p NA
            dict set aescans_bt_data psd_file_p$p NA
            lappend fails [list "PSD pair $p" "command error" "sweep $start-$stop MHz measured"]
            continue
        }
        if {![regexp {PSD:\s*\{([^\}]*)\}} $raw -> blk]} {
            dict set aescans_bt_data psd_min_p$p NA
            dict set aescans_bt_data psd_file_p$p NA
            lappend fails [list "PSD pair $p" "no PSD data block" "33-point sweep returned"]
            continue
        }
        set freqs {} ; set amps {}
        foreach {f a} $blk {
            if {$a eq ""} { break }
            lappend freqs $f ; lappend amps $a
        }
        set npts [llength $amps]
        if {$npts == 0} {
            dict set aescans_bt_data psd_min_p$p NA
            dict set aescans_bt_data psd_file_p$p NA
            lappend fails [list "PSD pair $p" "0 points parsed" "33-point sweep returned"]
            continue
        }

        global aescans_cu_psd_prefix
        if {[info exists aescans_cu_psd_prefix] && $aescans_cu_psd_prefix ne ""} {
            # custom test : <Test_Name>_Test-<iteration>_Pair_<p>.csv
            set fname "${aescans_cu_psd_prefix}_Pair_${p}.csv"
        } else {
            set fname "${ts}_pva_psd_cable_${serial}_pair_${p}.csv"
        }
        set fpath [file join $PVADATA_DIR $fname]
        puts_log "DEBUG: CT PSD pair $p writing $fpath"
        if {[catch {
            file mkdir $PVADATA_DIR
            set fh [open $fpath w]
            puts $fh "freq_mhz,psd_db"
            foreach f $freqs a $amps { puts $fh "$f,$a" }
            close $fh
        } werr]} {
            lappend fails [list "PSD pair $p CSV" "write error: $werr" "file written to pvadata"]
            set fname NA
        } else {
            puts_log "INFO: CT PSD pair $p data written : $fpath ($npts points)"
        }
        dict set aescans_bt_data psd_file_p$p $fname

        set vmin [lindex $amps 0] ; set fmin [lindex $freqs 0]
        set vmax [lindex $amps 0]
        for {set i 0} {$i < $npts} {incr i} {
            set a [lindex $amps $i]
            if {$a < $vmin} { set vmin $a ; set fmin [lindex $freqs $i] }
            if {$a > $vmax} { set vmax $a }
        }
        dict set aescans_bt_data psd_min_p$p $vmin
        dict set aescans_bt_data psd_min_freq_p$p $fmin
        puts_log "INFO: CT PSD pair $p : min $vmin dB @ $fmin MHz"

        if {$vmin <= $min_db} {
            lappend fails [list "PSD pair $p minimum" "$vmin dB @ $fmin MHz" "> $min_db dB"]
        }
        # dip detection : a LOCAL minimum at or below near_min_freq_mhz where the curve both
        # falls in and RECOVERS out by more than dip_recovery_db is a genuine notch (resonance
        # or mismatch) and FAILS - independent of total curve swing. A flat noise-floor
        # minimum does not recover, so measurement ripple does not trigger this.
        set dipthr 0.5
        if {[dict exists $c dip_recovery_db]} { set dipthr [dict get $c dip_recovery_db] }
        # linear least-squares fit over the sweep detrends the cable's natural insertion-
        # loss tilt : a candidate local minimum must sit more than dip_fit_margin_db BELOW
        # the fit line before the drop/recover depth test runs. Without this, the global
        # prior/later max search reads normal wideband tilt + end-of-band ripple as a
        # 90 MHz-wide "dip" (real notches are narrow and fall well below the trend line).
        set fitmargin 0.5
        if {[dict exists $c dip_fit_margin_db]} { set fitmargin [dict get $c dip_fit_margin_db] }
        set sx 0.0 ; set sy 0.0 ; set sxx 0.0 ; set sxy 0.0
        for {set k 0} {$k < $npts} {incr k} {
            set xf [lindex $freqs $k] ; set ya [lindex $amps $k]
            set sx  [expr {$sx  + $xf}]       ; set sy  [expr {$sy  + $ya}]
            set sxx [expr {$sxx + $xf * $xf}] ; set sxy [expr {$sxy + $xf * $ya}]
        }
        set fden [expr {$npts * $sxx - $sx * $sx}]
        if {$fden != 0} {
            set fslope [expr {($npts * $sxy - $sx * $sy) / $fden}]
        } else {
            set fslope 0.0
        }
        set ficept [expr {($sy - $fslope * $sx) / $npts}]
        puts_log [format "INFO: PSD pair %s linear fit : %.3f %+.5f*f dB (fit margin %.2f dB)" $p $ficept $fslope $fitmargin]
        for {set i 1} {$i < ($npts - 1)} {incr i} {
            set fi [lindex $freqs $i] ; set ai [lindex $amps $i]
            if {$fi > $nfreq} { break }
            if {$ai > [lindex $amps [expr {$i-1}]] || $ai > [lindex $amps [expr {$i+1}]]} { continue }
            # fit-line gate : skip unless the point is fitmargin below the detrended line
            set fresid [expr {$ai - ($ficept + $fslope * $fi)}]
            if {$fresid > -$fitmargin} { continue }
            set prior_max $ai ; set later_max $ai
            for {set k 0} {$k < $i} {incr k} {
                if {[lindex $amps $k] > $prior_max} { set prior_max [lindex $amps $k] }
            }
            for {set k [expr {$i+1}]} {$k < $npts} {incr k} {
                if {[lindex $amps $k] > $later_max} { set later_max [lindex $amps $k] }
            }
            set drop [expr {$prior_max - $ai}]
            set recv [expr {$later_max - $ai}]
            set depth [expr {$drop < $recv ? $drop : $recv}]
            if {$depth > $dipthr} {
                lappend fails [list "PSD pair $p dip" [format "%.1f dB @ %.0f MHz (depth %.1f dB)" $ai $fi $depth] "no dip > $dipthr dB and > $fitmargin dB below fit at <= $nfreq MHz"]
                break
            }
        }
        # low-Q notch gates (active only when the criteria file defines the keys) : a broad,
        # shallow notch merges into the roll-off and never recovers by dip_recovery_db, so the
        # drop/recover test above misses it (Nov 13 2026, A2107LARM j50 pair 2 : 1.3 dB in,
        # 0.4 dB out, PASS with a live EtherCAT fault on the board).
        #  1) chord sag (dip_chord_sag_db) : excess loss below the straight line from the first
        #     to the last sweep point, at any frequency <= near_min_freq_mhz. A healthy roll-off
        #     accelerates with frequency and sits ON or ABOVE that chord; a notch of any Q sits
        #     below it. The chord is anchored on the band edges, so a notch cannot drag it the
        #     way a wide notch drags the least-squares fit used above.
        #  2) sustained recovery (dip_sustained_db / dip_sustained_pts) : after the curve minimum
        #     (when it lies <= near_min_freq_mhz) the curve stays at least dip_sustained_db above
        #     the minimum for dip_sustained_pts consecutive points. Measurement ripple is one
        #     point wide; the far side of a notch is many.
        if {[dict exists $c dip_chord_sag_db] && $npts >= 3} {
            set sagthr [dict get $c dip_chord_sag_db]
            set f0 [lindex $freqs 0] ; set a0 [lindex $amps 0]
            set f1 [lindex $freqs end] ; set a1 [lindex $amps end]
            set worst 0.0 ; set worst_f $f0
            if {$f1 != $f0} {
                for {set i 1} {$i < ($npts - 1)} {incr i} {
                    set fi [lindex $freqs $i]
                    if {$fi > $nfreq} { break }
                    set chord [expr {$a0 + ($a1 - $a0) * ($fi - $f0) / ($f1 - $f0)}]
                    set sag [expr {[lindex $amps $i] - $chord}]
                    if {$sag < $worst} { set worst $sag ; set worst_f $fi }
                }
            }
            puts_log [format "INFO: PSD pair %s chord sag : %.2f dB @ %.0f MHz (limit -%.2f dB)" $p $worst $worst_f $sagthr]
            if {$worst < -$sagthr} {
                lappend fails [list "PSD pair $p chord sag" [format "%.2f dB below chord @ %.0f MHz" [expr {-$worst}] $worst_f] "no more than $sagthr dB below the first-to-last point line at <= $nfreq MHz"]
            }
        }
        if {[dict exists $c dip_sustained_db] && $fmin <= $nfreq} {
            set susthr [dict get $c dip_sustained_db]
            set suspts 5
            if {[dict exists $c dip_sustained_pts]} { set suspts [dict get $c dip_sustained_pts] }
            set imin 0
            for {set i 0} {$i < $npts} {incr i} {
                if {[lindex $amps $i] == $vmin} { set imin $i ; break }
            }
            set run 0 ; set best 0
            for {set i [expr {$imin + 1}]} {$i < $npts} {incr i} {
                if {([lindex $amps $i] - $vmin) >= ($susthr - 0.005)} {   ;# 0.1 dB data: -0.9 - -1.2 = 0.29999 in binary
                    incr run
                    if {$run > $best} { set best $run }
                } else {
                    set run 0
                }
            }
            puts_log [format "INFO: PSD pair %s sustained recovery : %d consecutive points >= %.2f dB above the %.1f dB minimum (limit %d)" $p $best $susthr $vmin $suspts]
            if {$best >= $suspts} {
                lappend fails [list "PSD pair $p recovery after minimum" [format "%.1f dB @ %.0f MHz, then >= %.2f dB higher for %d points" $vmin $fmin $susthr $best] "a minimum at <= $nfreq MHz must not recover (low-Q notch)"]
            }
        }
        # position-of-minimum rules apply only when the curve has a real drop : when the
        # total swing is within the margin the curve is flat and the min location is noise
        if {($vmax - $vmin) > $margin} {
            if {$fmin <= $nfreq} {
                lappend fails [list "PSD pair $p minimum location" "$vmin dB @ $fmin MHz" "minimum above $nfreq MHz"]
            }
            set bad_f {}
            for {set i 0} {$i < $npts} {incr i} {
                set a [lindex $amps $i] ; set f [lindex $freqs $i]
                if {$f <= $nfreq && $a <= ($vmin + $margin)} { lappend bad_f $f }
            }
            if {[llength $bad_f]} {
                lappend fails [list "PSD pair $p near-minimum" "within $margin dB of min at [lindex $bad_f 0] MHz" "none at <= $nfreq MHz"]
            }
        }
        aescans_rt_elapsed $w
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : Echo (return loss) on all pairs - 1000BaseT only, requires stored echo cal ----
proc aescans_ct_echo { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data
    set c [dict get $AESCANS_CABLE_CRITERIA echo]
    set max_db [dict get $c max_echo_db]
    set avg    [dict get $c avg]
    set fails {}
    foreach p [dict get $c pairs] {
        if {[catch {pva_echo $AESCANS_TEST_PORT pair $p avg $avg stat} raw]} {
            dict set aescans_bt_data echo_p$p NA
            lappend fails [list "Echo pair $p" "command error: $raw" "< $max_db dB"]
            continue
        }
        set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
        if {[llength $vals] == 0} {
            dict set aescans_bt_data echo_p$p NA
            lappend fails [list "Echo pair $p" "no data" "< $max_db dB"]
            continue
        }
        set echo [lindex $vals end]
        dict set aescans_bt_data echo_p$p $echo
        puts_log "INFO: CT Echo pair $p : $echo dB"
        if {$echo >= $max_db} {
            lappend fails [list "Echo pair $p" "$echo dB" "< $max_db dB"]
        }
        aescans_rt_elapsed $w
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : Crosstalk - TIA pair groups per pva_xtalk usage ----
# pva_xtalk <slot,port> pairs <pgrp> avg <n> stat ; pgrp = 12|13|14|23|24|34
proc aescans_ct_xtalk { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data aescans_test_abort
    set c [dict get $AESCANS_CABLE_CRITERIA xtalk]
    set max_db [dict get $c max_xtalk_db]
    set avg    [dict get $c avg]
    set fails {}
    foreach g [dict get $c pair_groups] {
        if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
        if {[catch {pva_xtalk $AESCANS_TEST_PORT pairs $g avg $avg stat} raw]} {
            dict set aescans_bt_data xtalk_pg$g NA
            lappend fails [list "Crosstalk pairs $g" "command error: $raw" "< $max_db dB"]
            continue
        }
        puts_log "DEBUG: CT xtalk pairs $g raw : $raw"
        set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
        if {[llength $vals] == 0} {
            dict set aescans_bt_data xtalk_pg$g NA
            lappend fails [list "Crosstalk pairs $g" "no data" "< $max_db dB"]
            continue
        }
        set xt [lindex $vals end]
        dict set aescans_bt_data xtalk_pg$g $xt
        puts_log "INFO: CT Crosstalk pairs $g : $xt dB"
        if {$xt >= $max_db} {
            lappend fails [list "Crosstalk pairs $g" "$xt dB" "< $max_db dB"]
        }
        aescans_rt_elapsed $w
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : Pair Skew - per PVA-3000 Reference Manual p.81 ----
# pva_skew <port> stat -> READY + Pair_1_Skew..Pair_4_Skew | LINK_DROP | UNLINKED | DISCONNECTED
# Immediate triggered, no configuration. 1000BaseT only. Values are relative : one pair reads 0.
proc aescans_ct_skew { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data
    set c [dict get $AESCANS_CABLE_CRITERIA skew]
    set max_ns [dict get $c max_skew_ns]
    if {[catch {pva_skew $AESCANS_TEST_PORT stat} raw]} {
        set fails {}
        foreach p [dict get $c pairs] {
            dict set aescans_bt_data skew_p$p NA
            lappend fails [list "Skew pair $p" "command error: $raw" "<= $max_ns ns"]
        }
        return [dict create status FAIL fails $fails]
    }
    puts_log "DEBUG: CT skew raw : $raw"
    foreach bad {LINK_DROP UNLINKED DISCONNECTED} {
        if {[string first $bad $raw] >= 0} {
            set fails {}
            foreach p [dict get $c pairs] {
                dict set aescans_bt_data skew_p$p NA
                lappend fails [list "Skew pair $p" $bad "1000BaseT link + <= $max_ns ns"]
            }
            return [dict create status FAIL fails $fails]
        }
    }
    set fails {}
    foreach p [dict get $c pairs] {
        set v NA
        # labeled per-pair value : Pair_N_Skew: x   (positional last-4 numerics as fallback)
        if {[regexp "Pair\[_ \]?${p}\[_ \]?Skew\\s*\[:=\]?\\s*(-?\\d+\\.?\\d*)" $raw -> sv]} {
            set v $sv
        } else {
            set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
            if {[llength $vals] >= 4} {
                set v [lindex $vals end-[expr {4 - $p}]]
            }
        }
        dict set aescans_bt_data skew_p$p $v
        if {$v eq "NA"} {
            lappend fails [list "Skew pair $p" "no measurement" "<= $max_ns ns"]
        } else {
            puts_log "INFO: CT Skew pair $p : $v ns"
            if {$v > $max_ns} {
                lappend fails [list "Skew pair $p" "$v ns" "<= $max_ns ns"]
            }
        }
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : Rx Power - single call at 1000BaseT returns all 4 pairs ----
proc aescans_ct_rxpwr { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_bt_data
    set c [dict get $AESCANS_CABLE_CRITERIA rx_power]
    set min_db [dict get $c min_rx_db]
    set fails {}
    if {[catch {pva_rx_pwr $AESCANS_TEST_PORT stat} raw]} {
        foreach p [dict get $c pairs] {
            dict set aescans_bt_data rx_p$p NA
            lappend fails [list "Rx power pair $p" "command error" "> $min_db dB"]
        }
        return [dict create status FAIL fails $fails]
    }
    puts_log "DEBUG: CT rx_pwr raw : $raw"
    set d [aescans_bt_parse_rx_power $raw]
    set speed [dict get $AESCANS_CABLE_CRITERIA link_test expected_speed]
    if {$speed eq "100"} {
        # 100 BASE-T receives on ONE pair only (2 or 3, direction-dependent), so a single
        # valid reading above the limit is a PASS ; FAIL only when BOTH pairs are dead or
        # below the limit. The non-receiving pair reports N/A (expected - not an error).
        set good 0 ; set seen {}
        foreach p [dict get $c pairs] {
            set v [dict get $d p$p]
            dict set aescans_bt_data rx_p$p $v
            lappend seen [list $p $v]
            if {$v ne "NA" && $v > $min_db} {
                incr good
                puts_log "INFO: CT Rx power pair $p : $v dB"
            }
        }
        if {$good == 0} {
            foreach s $seen {
                set p [lindex $s 0] ; set v [lindex $s 1]
                if {$v eq "NA"} { set v "no measurement" } else { set v "$v dB" }
                lappend fails [list "Rx power pair $p" $v "> $min_db dB on at least one pair"]
            }
        } else {
            # mark the non-receiving pair(s) as expected-N/A for the CSV
            foreach s $seen {
                set p [lindex $s 0] ; set v [lindex $s 1]
                if {$v eq "NA"} { dict set aescans_bt_data rx_p$p "N/A" }
            }
        }
        return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
    }
    foreach p [dict get $c pairs] {
        set v [dict get $d p$p]
        dict set aescans_bt_data rx_p$p $v
        if {$v eq "NA"} {
            lappend fails [list "Rx power pair $p" "no measurement" "> $min_db dB"]
        } else {
            puts_log "INFO: CT Rx power pair $p : $v dB"
            if {$v <= $min_db} {
                lappend fails [list "Rx power pair $p" "$v dB" "> $min_db dB"]
            }
        }
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- Step : evaluate + store the cable results CSV ----
# <ts>_pva_sifos_cable_<serial>_<PASS|FAIL>.csv in PVADATA_DIR
proc aescans_ct_store { w } {
    global aescans_bt_data aescans_bt_fail_count PVADATA_DIR AESCANS_TEST_PORT
    global aescans_cable_number aescans_cable_id AESCANS_CABLE_CRITERIA
    set serial [string trim $aescans_cable_id]
    set overall [expr {$aescans_bt_fail_count == 0 ? "PASS" : "FAIL"}]
    set ts [aescans_ts_file]
    set fname "${ts}_pva_sifos_cable_${serial}_${overall}.csv"
    set fpath [file join $PVADATA_DIR $fname]
    puts_log "DEBUG: CT store writing $fpath"

    set cycles [dict get $AESCANS_CABLE_CRITERIA link_test cycles]

    set hdr [list record_ts test_number cable_number cable_serial test_port link_speed_cfg links_attempted links_passed]
    for {set i 1} {$i <= $cycles} {incr i} { lappend hdr "link_speed_${i}" }
    for {set i 1} {$i <= $cycles} {incr i} { lappend hdr "link_time_${i}_ms" }
    lappend hdr avg_link_time_ms max_link_time_ms
    foreach p {1 2 3 4} { lappend hdr "snr_pair${p}_db" }
    foreach p {1 2 3 4} { lappend hdr "psd_min_pair${p}_db" "psd_min_freq_pair${p}_mhz" "psd_file_pair${p}" }
    foreach p {1 2 3 4} { lappend hdr "echo_pair${p}_db" }
    foreach g {12 13 14 23 24 34} { lappend hdr "xtalk_pairs${g}_db" }
    foreach p {1 2 3 4} { lappend hdr "rx_pwr_pair${p}_db" }
    foreach p {1 2 3 4} { lappend hdr "skew_pair${p}_ns" }
    lappend hdr fail_count overall_result

    set row [list [aescans_ts_row] [_bt test_number] [string trim $aescans_cable_number] $serial \
        $AESCANS_TEST_PORT [_bt link_speed_cfg] $cycles [_bt link_pass]]
    set speeds [_bt link_speeds]
    for {set i 0} {$i < $cycles} {incr i} {
        lappend row [expr {$speeds ne "NA" && $i < [llength $speeds] ? [lindex $speeds $i] : "NA"}]
    }
    set times [_bt link_times]
    for {set i 0} {$i < $cycles} {incr i} {
        lappend row [expr {$times ne "NA" && $i < [llength $times] ? [lindex $times $i] : "NA"}]
    }
    lappend row [_bt link_avg_ms] [_bt link_max_ms]
    foreach p {1 2 3 4} { lappend row [_bt snr_p$p] }
    foreach p {1 2 3 4} { lappend row [_bt psd_min_p$p] [_bt psd_min_freq_p$p] [_bt psd_file_p$p] }
    foreach p {1 2 3 4} { lappend row [_bt echo_p$p] }
    foreach g {12 13 14 23 24 34} { lappend row [_bt xtalk_pg$g] }
    foreach p {1 2 3 4} { lappend row [_bt rx_p$p] }
    foreach p {1 2 3 4} { lappend row [_bt skew_p$p] }
    lappend row $aescans_bt_fail_count $overall

    if {[catch {
        file mkdir $PVADATA_DIR
        set fh [open $fpath w]
        puts $fh [aescans_csv_join $hdr]
        puts $fh [aescans_csv_join $row]
        close $fh
    } werr]} {
        return [dict create status FAIL fails [list [list "results CSV" "write error: $werr" "file written to pvadata"]]]
    }
    puts_log "INFO: CT results written : $fpath ($overall)"
    dict set aescans_bt_data results_file $fname
    return [dict create status PASS fails {}]
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: custom test engine procedures"
# ================================================================================================
# CUSTOM TEST REAL ENGINE : reuses the proven ct_* / bt_* measurement procs by building an
# AESCANS_CABLE_CRITERIA-shaped dict from the STEP 2 selections and editable limits, then
# swapping it in for the run (saved/restored by the STEP 4 iteration engine).
# ================================================================================================

# ---- steps list from STEP 2 selections : {label est-seconds engine-proc} ----
proc aescans_cu_build_steps {} {
    global aescans_cust_include_link aescans_cust_cycles aescans_cust_speed
    global aescans_cust_snr aescans_cust_psd aescans_cust_echo
    global aescans_cust_xtalk aescans_cust_power aescans_cust_skew
    set steps {}
    lappend steps [list "Instrument connection check" 2 aescans_bt_conncheck]
    if {$aescans_cust_include_link} {
        lappend steps [list "Link test - $aescans_cust_cycles cycles" [expr {2 * $aescans_cust_cycles}] aescans_cu_link_test]
    } else {
        lappend steps [list "Establish link for measurements" 5 aescans_cu_linkup]
    }
    if {$aescans_cust_speed eq "100"} { set pd "pairs 2 & 3" } else { set pd "pairs 1-4" }
    if {$aescans_cust_snr}   { lappend steps [list "SNR - $pd" 6 aescans_ct_snr] }
    if {$aescans_cust_psd}   { lappend steps [list "PSD - $pd (1-100 MHz)" 10 aescans_ct_psd] }
    if {$aescans_cust_echo}  { lappend steps [list "Echo - pairs 1-4" 6 aescans_cu_echo] }
    if {$aescans_cust_xtalk} { lappend steps [list "Crosstalk - cross pairs 1-4" 6 aescans_cu_xtalk] }
    if {$aescans_cust_power} { lappend steps [list "Rx Power - $pd" 3 aescans_ct_rxpwr] }
    if {$aescans_cust_skew}  { lappend steps [list "Skew - pairs 1-4" 4 aescans_cu_skew] }
    return $steps
}

# ---- criteria dict from selections + limits (AESCANS_CABLE_CRITERIA shape) ----
proc aescans_cu_build_criteria {} {
    global aescans_cust_speed aescans_cust_cycles aescans_cust_avg
    global aescans_cust_lim_snr aescans_cust_lim_psd aescans_cust_lim_echo
    global aescans_cust_lim_xtalk aescans_cust_lim_rx aescans_cust_lim_skew aescans_cust_lim_linkms
    set spd $aescans_cust_speed
    # auto : any negotiated speed passes the link test ; meters later use the LIVE speed
    if {$spd eq "auto"} { set exp_spd any } else { set exp_spd $spd }
    if {$spd eq "100"} { set pairs {2 3} } else { set pairs {1 2 3 4} }
    set avg $aescans_cust_avg
    # PVA firmware minimum for PSD averaging is 8
    if {$avg < 8} { set psd_avg 8 } else { set psd_avg $avg }
    set c [dict create]
    dict set c link_test [dict create cycles $aescans_cust_cycles gap_ms 100 link_timeout_sec 10 \
        expected_speed $exp_spd max_link_time_ms $aescans_cust_lim_linkms max_avg_link_ms $aescans_cust_lim_linkms]
    dict set c snr [dict create pairs $pairs avg $avg min_snr_db $aescans_cust_lim_snr]
    dict set c psd [dict create pairs $pairs start_mhz 1 stop_mhz 100 avg $psd_avg \
        min_psd_db $aescans_cust_lim_psd near_min_margin_db 5 near_min_freq_mhz 85 \
        dip_recovery_db 0.5 dip_fit_margin_db 0.5]
    dict set c echo [dict create pairs {1 2 3 4} avg $avg max_echo_db $aescans_cust_lim_echo]
    dict set c xtalk [dict create pair_groups {12 13 14 23 24 34} avg $avg max_xtalk_db $aescans_cust_lim_xtalk]
    dict set c skew [dict create pairs {1 2 3 4} max_skew_ns $aescans_cust_lim_skew]
    dict set c rx_power [dict create pairs $pairs min_rx_db $aescans_cust_lim_rx]
    return $c
}

# ---- link test : auto -> ct engine (autoneg relink) ; forced -> bt engine (pva_speed) ----
# Polarity / Gigabit Timing selections are recorded in the CSV but not enforced (PVA auto).
# speed pass/fail doctrine :
#   Auto        : PASS at any negotiated speed (100 or 1000)
#   forced 1000 : FAIL if no link or negotiation is not 1000 BASE-T
#   forced 100  : FAIL if no link or negotiation is not 100 BASE-T
# The LIVE negotiated speed is captured and applied to the meter configuration
# (SNR link config must match the live speed ; 100 BASE-T restricts pairs to 2 & 3).
proc aescans_cu_read_live_speed {} {
    global AESCANS_TEST_PORT
    catch {pva_link_mon $AESCANS_TEST_PORT stat} raw
    set st [aescans_bt_parse_link_stat $raw]
    if {[dict get $st state] eq "LINKED"} { return [dict get $st speed] }
    return ""
}
proc aescans_cu_apply_live_speed { live } {
    global aescans_cu_live_speed AESCANS_CABLE_CRITERIA aescans_cust_speed
    set aescans_cu_live_speed $live
    if {$live eq ""} { return }
    # meters must be configured for the live link speed
    dict set AESCANS_CABLE_CRITERIA link_test expected_speed $live
    if {$aescans_cust_speed eq "auto"} {
        if {$live eq "100"} { set pairs {2 3} } else { set pairs {1 2 3 4} }
        dict set AESCANS_CABLE_CRITERIA snr pairs $pairs
        dict set AESCANS_CABLE_CRITERIA psd pairs $pairs
        dict set AESCANS_CABLE_CRITERIA rx_power pairs $pairs
    }
    puts_log "INFO: CU live link speed $live BASE-T applied to meter configuration"
}
proc aescans_cu_link_test { w } {
    global aescans_cust_speed aescans_cust_duplex aescans_cust_cycles aescans_cust_lim_linkms
    global AESCANS_BOARD_CRITERIA aescans_bt_data
    if {$aescans_cust_speed eq "auto"} {
        set res [aescans_ct_link_test $w]
        # live speed = last successful negotiation of the cycle set
        set live ""
        if {[dict exists $aescans_bt_data link_speeds]} {
            foreach s [dict get $aescans_bt_data link_speeds] {
                if {$s ne "FAIL" && $s ne "NA"} { set live $s }
            }
        }
        if {$live eq ""} { set live [aescans_cu_read_live_speed] }
        aescans_cu_apply_live_speed $live
        return $res
    }
    if {$aescans_cust_duplex eq "auto"} { set dpx full } else { set dpx $aescans_cust_duplex }
    set save $AESCANS_BOARD_CRITERIA
    dict set AESCANS_BOARD_CRITERIA link_test [dict create cycles $aescans_cust_cycles \
        speed_mbps $aescans_cust_speed duplex $dpx gap_ms 100 link_timeout_sec 5 \
        max_link_time_ms $aescans_cust_lim_linkms max_avg_link_ms $aescans_cust_lim_linkms]
    set rc [catch {aescans_bt_link_test $w} res]
    set AESCANS_BOARD_CRITERIA $save
    if {$rc} { return [dict create status FAIL fails [list [list "link test" "engine error: $res" "step completes"]]] }
    # forced speed : verify the LIVE negotiation actually matches the forced speed
    set live [aescans_cu_read_live_speed]
    aescans_cu_apply_live_speed $live
    set fails [dict get $res fails]
    if {$live eq ""} {
        lappend fails [list "negotiated speed" "no live link" "link at $aescans_cust_speed BASE-T"]
    } elseif {$live ne $aescans_cust_speed} {
        lappend fails [list "negotiated speed" "$live BASE-T" "link at $aescans_cust_speed BASE-T (forced)"]
    }
    return [dict create status [expr {[llength $fails] ? "FAIL" : "PASS"}] fails $fails]
}

# ---- single link establishment when Link Tests not included : meters need a live link ----
proc aescans_cu_linkup { w } {
    global AESCANS_TEST_PORT AESCANS_CABLE_CRITERIA aescans_test_abort aescans_bt_data
    global aescans_cust_speed aescans_cust_duplex
    if {$aescans_cust_speed eq "auto"} {
        aescans_bt_phy_reset $AESCANS_TEST_PORT
    } else {
        if {$aescans_cust_duplex eq "auto"} { set dpx full } else { set dpx $aescans_cust_duplex }
        aescans_bt_set_speed $AESCANS_TEST_PORT $aescans_cust_speed $dpx
    }
    set tmo [dict get $AESCANS_CABLE_CRITERIA link_test link_timeout_sec]
    set deadline [expr {[clock milliseconds] + $tmo * 1000}]
    set linked 0 ; set spd NA
    while {[clock milliseconds] < $deadline} {
        if {$aescans_test_abort} { return [dict create status ABORT fails {}] }
        catch {pva_link_mon $AESCANS_TEST_PORT stat} raw
        set st [aescans_bt_parse_link_stat $raw]
        if {[dict get $st state] eq "LINKED"} {
            set linked 1 ; set spd [dict get $st speed] ; break
        }
        aescans_bt_msleep 50
        aescans_rt_elapsed $w
    }
    dict set aescans_bt_data link_speed_cfg $aescans_cust_speed
    dict set aescans_bt_data link_duplex_cfg $aescans_cust_duplex
    dict set aescans_bt_data linkup_speed $spd
    if {!$linked} {
        aescans_cu_apply_live_speed ""
        return [dict create status FAIL fails [list [list "measurement link" "no link in $tmo s" "link established"]]]
    }
    aescans_cu_apply_live_speed $spd
    if {$aescans_cust_speed ne "auto" && $spd ne $aescans_cust_speed} {
        return [dict create status FAIL fails [list \
            [list "negotiated speed" "$spd BASE-T" "link at $aescans_cust_speed BASE-T (forced)"]]]
    }
    puts_log "INFO: CU link up at $spd for measurements"
    return [dict create status PASS fails {}]
}

# ---- 1000-only meters guarded against a live 100 BASE-T link (auto-negotiated down) ----
proc aescans_cu_gig_guard { eng name w } {
    global aescans_cu_live_speed
    if {$aescans_cu_live_speed eq "100"} {
        return [dict create status FAIL fails [list \
            [list $name "not available at 100 BASE-T link" "1000 BASE-T link required"]]]
    }
    return [$eng $w]
}
proc aescans_cu_echo  { w } { return [aescans_cu_gig_guard aescans_ct_echo  "Echo"      $w] }
proc aescans_cu_xtalk { w } { return [aescans_cu_gig_guard aescans_ct_xtalk "Crosstalk" $w] }
proc aescans_cu_skew  { w } { return [aescans_cu_gig_guard aescans_ct_skew  "Skew"      $w] }

# ---- CSV : fixed wide 1000BaseT-format header, one row per iteration ----
# fill doctrine : measured value | "N/A" = test not selected or pair not measured at
# 100BaseTX | "ERR" = measurement attempted but no data returned
proc aescans_cu_csv_header {} {
    set hdr [list record_ts run_number iteration test_name test_number test_port \
        speed_cfg speed_negotiated duplex_cfg polarity_cfg gig_cfg \
        links_attempted links_passed avg_link_time_ms max_link_time_ms]
    foreach p {1 2 3 4} { lappend hdr "snr_pair${p}_db" }
    foreach p {1 2 3 4} { lappend hdr "psd_min_pair${p}_db" "psd_min_freq_pair${p}_mhz" }
    foreach p {1 2 3 4} { lappend hdr "echo_pair${p}_db" }
    foreach g {12 13 14 23 24 34} { lappend hdr "xtalk_pairs${g}_db" }
    foreach p {1 2 3 4} { lappend hdr "rx_pwr_pair${p}_db" }
    foreach p {1 2 3 4} { lappend hdr "skew_pair${p}_ns" }
    lappend hdr failed_tests fail_count iteration_result
    return $hdr
}
proc _cu { sel attempted key } {
    global aescans_bt_data
    if {!$sel || !$attempted} { return "N/A" }
    if {![dict exists $aescans_bt_data $key]} { return "ERR" }
    set v [dict get $aescans_bt_data $key]
    if {$v eq "N/A"} { return "N/A" }
    if {$v eq "NA" || $v eq ""} { return "ERR" }
    return $v
}
proc aescans_cu_csv_row { it itres nfails ftypes } {
    global aescans_run_number
    global aescans_cust_include_link aescans_cust_cycles aescans_cust_speed aescans_cust_duplex
    global aescans_cust_polarity aescans_cust_gig
    global aescans_cust_snr aescans_cust_psd aescans_cust_echo aescans_cust_xtalk
    global aescans_cust_power aescans_cust_skew
    global aescans_cust_test_name aescans_cust_test_num AESCANS_TEST_PORT
    global aescans_cu_live_speed
    # N/A doctrine : pairs 1 & 4 and 1000-only meters are "not measured" whenever the
    # link is 100 BASE-T - whether forced OR live-negotiated down at Auto
    set p100 [expr {$aescans_cust_speed eq "100" || $aescans_cu_live_speed eq "100"}]
    if {$aescans_cu_live_speed eq ""} { set spd_neg none } else { set spd_neg $aescans_cu_live_speed }
    set row [list [aescans_ts_row] $aescans_run_number $it [aescans_custinfo_sanitize $aescans_cust_test_name] \
        $aescans_cust_test_num $AESCANS_TEST_PORT \
        $aescans_cust_speed $spd_neg $aescans_cust_duplex $aescans_cust_polarity $aescans_cust_gig]
    if {$aescans_cust_include_link} {
        lappend row $aescans_cust_cycles [_cu 1 1 link_pass] [_cu 1 1 link_avg_ms] [_cu 1 1 link_max_ms]
    } else {
        lappend row N/A N/A N/A N/A
    }
    foreach p {1 2 3 4} {
        set att [expr {!$p100 || $p == 2 || $p == 3}]
        lappend row [_cu $aescans_cust_snr $att snr_p$p]
    }
    foreach p {1 2 3 4} {
        set att [expr {!$p100 || $p == 2 || $p == 3}]
        lappend row [_cu $aescans_cust_psd $att psd_min_p$p] [_cu $aescans_cust_psd $att psd_min_freq_p$p]
    }
    foreach p {1 2 3 4} { lappend row [_cu $aescans_cust_echo [expr {!$p100}] echo_p$p] }
    foreach g {12 13 14 23 24 34} { lappend row [_cu $aescans_cust_xtalk [expr {!$p100}] xtalk_pg$g] }
    foreach p {1 2 3 4} {
        set att [expr {!$p100 || $p == 2 || $p == 3}]
        lappend row [_cu $aescans_cust_power $att rx_p$p]
    }
    foreach p {1 2 3 4} { lappend row [_cu $aescans_cust_skew [expr {!$p100}] skew_p$p] }
    if {[llength $ftypes]} { set ft [join $ftypes " "] } else { set ft "-" }
    lappend row $ft $nfails $itres
    return $row
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_custom_config_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_custom_config_dialog
# Description : STEP 2 page for the Custom Test DUT type. Three sections laid out to match the
#               board / cable STEP 2 group-box style :
#                 1. Link Tests   - include checkbox + compact Link Speed / Duplex / Polarity /
#                                   Gigabit Timing radio groups + Link Cycles spinbox
#                 2. Signal Tests - meter-type checkboxes (SNR PSD Echo Xtalk Power Skew).
#                                   Signal tests always run on all pairs : 100BaseTX = pairs 2&3,
#                                   1000BaseT = pairs 1-4. Measurements spinbox steps by 8 (8-64).
#                 3. Run Mode     - Run Once | Run N Times (spinbox) | Run Continuous (until Stop)
#               Next is gated : link tests included OR at least one signal test selected.
# Parmmeters : none (selections stored in aescans_cust_* globals)
# Returns : 0 = Exit | 1 = Next | 2 = Back
# -----------------------------------------------------------------------------------------------
proc aescans_custom_config_dialog {} {
    global AESCANS_SCRIPT_REV AESCANS_IMAGES_DIR
    global aescans_next
    global aescans_cust_include_link aescans_cust_speed aescans_cust_duplex
    global aescans_cust_polarity aescans_cust_gig aescans_cust_cycles
    global aescans_cust_snr aescans_cust_psd aescans_cust_echo
    global aescans_cust_xtalk aescans_cust_power aescans_cust_skew
    global aescans_cust_avg aescans_cust_runmode aescans_cust_runtimes

    set w [toplevel .[clock seconds]]
    wm geometry $w "1060x980+30+5"
    wm title $w "AESCANS - Custom Test Configuration"

    catch {font delete w.ufont1} ; font create w.ufont1 -family Verdana -size 14 -weight bold
    catch {font delete w.ufont2} ; font create w.ufont2 -family Verdana -size 12
    catch {font delete w.ufont2b} ; font create w.ufont2b -family Verdana -size 12 -weight bold
    catch {font delete w.ufont3} ; font create w.ufont3 -family Verdana -size 10

    frame $w.f0 -bg gray94
    place $w.f0 -x 0 -y 0 -relwidth 1 -relheight 1

    set r 0
    label $w.hdr -text "STEP 3. Custom Test Configuration" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.ufont1
    grid $w.hdr -row $r -column 0 -columnspan 6 -sticky news -padx 12 -pady 6
    incr r
    if {![aescans_demo_banner_grid $w $r 6]} { incr r -1 }
    incr r

    # ================= Section 1 : Link Tests =================
    label $w.s1 -text " Link Tests" -bg gray84 -anchor w -height 1 -font w.ufont2b
    grid $w.s1 -row $r -column 0 -columnspan 6 -sticky news -padx 12 -pady 4
    incr r

    checkbutton $w.inc_link -text "Include Link Tests" -variable aescans_cust_include_link \
        -bg gray94 -font w.ufont2b -command aescans_custom_validate_holder
    grid $w.inc_link -row $r -column 0 -columnspan 2 -sticky w -padx 24 -pady 2
    label $w.cyc_lbl -text "Link Cycles :" -bg gray94 -font w.ufont2
    spinbox $w.cyc_spin -from 1 -to 1000 -increment 1 -textvariable aescans_cust_cycles \
        -width 6 -font w.ufont2 -justify center
    grid $w.cyc_lbl  -row $r -column 3 -sticky e -pady 2
    grid $w.cyc_spin -row $r -column 4 -sticky w -padx 6 -pady 2
    frame $w.lnkms -bg gray94
    label $w.lnkms.lbl -text "Max Link ms :" -bg gray94 -font w.ufont2
    entry $w.lnkms.ent -textvar aescans_cust_lim_linkms -width 7 -font w.ufont2 -justify center \
        -relief sunken -borderwidth 2 -bg white
    bind $w.lnkms.ent <KeyRelease> aescans_custom_validate_holder
    pack $w.lnkms.lbl -side left
    pack $w.lnkms.ent -side left -padx 4
    grid $w.lnkms -row $r -column 5 -sticky w -padx 6 -pady 2
    incr r

    # compact radio sub-groups side by side (matches Sifos Link Config panel, condensed)
    set groups {
        {spd "Link Speed"     aescans_cust_speed    {{Auto auto} {"1000 BASE-T" 1000} {"100 BASE-T" 100}}}
        {dpx "Link Duplex"    aescans_cust_duplex   {{Auto auto} {"Full Duplex" full} {"Half Duplex" half}}}
        {pol "Link Polarity"  aescans_cust_polarity {{Auto auto} {MDI-X mdi-x} {MDI mdi}}}
        {gig "Gigabit Timing" aescans_cust_gig      {{Auto auto} {Master master} {Slave slave}}}
    }
    set col 0
    foreach g $groups {
        set tag [lindex $g 0] ; set title [lindex $g 1] ; set var [lindex $g 2]
        frame $w.g$tag -bg gray94 -relief groove -borderwidth 2
        label $w.g$tag.t -text $title -bg gray94 -fg "#1B62A8" -font w.ufont2b
        grid $w.g$tag.t -row 0 -column 0 -sticky w -padx 6 -pady 2
        set rr 1
        foreach opt [lindex $g 3] {
            set txt [lindex $opt 0] ; set val [lindex $opt 1]
            radiobutton $w.g$tag.r$rr -text $txt -variable $var -value $val -bg gray94 -font w.ufont2
            grid $w.g$tag.r$rr -row $rr -column 0 -sticky w -padx 10
            incr rr
        }
        grid $w.g$tag -row $r -column $col -sticky nw -padx 12 -pady 4
        incr col
    }
    incr r

    # ================= Section 2 : Signal Tests =================
    label $w.s2 -text " Signal Tests    (always all pairs : 100 BASE-T = pairs 2 & 3, 1000 BASE-T = pairs 1-4)" \
        -bg gray84 -anchor w -height 1 -font w.ufont2b
    grid $w.s2 -row $r -column 0 -columnspan 6 -sticky news -padx 12 -pady 4
    incr r

    frame $w.sig -bg gray94 -relief groove -borderwidth 2
    label $w.sig.t -text "Meter Type" -bg gray94 -fg "#1B62A8" -font w.ufont2b
    grid $w.sig.t -row 0 -column 0 -columnspan 9 -sticky w -padx 6 -pady 2
    set sigs {
        {snr   SNR   aescans_cust_snr   aescans_cust_lim_snr   "min dB"}
        {psd   PSD   aescans_cust_psd   aescans_cust_lim_psd   "min dB"}
        {echo  Echo  aescans_cust_echo  aescans_cust_lim_echo  "max dB"}
        {xtalk Xtalk aescans_cust_xtalk aescans_cust_lim_xtalk "max dB"}
        {power Power aescans_cust_power aescans_cust_lim_rx    "min dB"}
        {skew  Skew  aescans_cust_skew  aescans_cust_lim_skew  "max ns"}
    }
    set i 0
    foreach s $sigs {
        set tag [lindex $s 0] ; set txt [lindex $s 1] ; set var [lindex $s 2]
        set lvar [lindex $s 3] ; set lunit [lindex $s 4]
        checkbutton $w.sig.c$tag -text $txt -variable $var -bg gray94 -font w.ufont2 \
            -command aescans_custom_validate_holder
        entry $w.sig.l$tag -textvar $lvar -width 6 -font w.ufont2 -justify center \
            -relief sunken -borderwidth 2 -bg white
        label $w.sig.u$tag -text $lunit -bg gray94 -font w.ufont3 -fg gray40
        bind $w.sig.l$tag <KeyRelease> aescans_custom_validate_holder
        set srr [expr {1 + $i/3}] ; set scc [expr {3 * ($i % 3)}]
        grid $w.sig.c$tag -row $srr -column $scc -sticky w -padx {14 2} -pady 1
        grid $w.sig.l$tag -row $srr -column [expr {$scc+1}] -sticky w -pady 1
        grid $w.sig.u$tag -row $srr -column [expr {$scc+2}] -sticky w -padx {2 10} -pady 1
        incr i
    }
    grid $w.sig -row $r -column 0 -columnspan 6 -sticky nw -padx 12 -pady 4
    incr r

    frame $w.msr -bg gray94 -relief groove -borderwidth 2
    label $w.msr.t -text "Measurements" -bg gray94 -fg "#1B62A8" -font w.ufont2b
    grid $w.msr.t -row 0 -column 0 -columnspan 2 -sticky w -padx 6 -pady 2
    label $w.msr.l -text "Measurements per test :" -bg gray94 -font w.ufont2
    spinbox $w.msr.spin -values {1 8 16 32 64} -textvariable aescans_cust_avg \
        -width 6 -font w.ufont2 -justify center
    grid $w.msr.l    -row 1 -column 0 -sticky w -padx 10 -pady 4
    grid $w.msr.spin -row 1 -column 1 -sticky w -padx 6 -pady 4
    label $w.msr.n -text "(1, 8, 16, 32, 64)" -bg gray94 -font w.ufont3 -fg gray40
    grid $w.msr.n -row 2 -column 0 -columnspan 2 -sticky w -padx 10
    grid $w.msr -row $r -column 0 -columnspan 3 -sticky nw -padx 12 -pady 4
    incr r

    # ================= Section 3 : Run Mode =================
    label $w.s3 -text " Run Mode" -bg gray84 -anchor w -height 1 -font w.ufont2b
    grid $w.s3 -row $r -column 0 -columnspan 6 -sticky news -padx 12 -pady 4
    incr r

    frame $w.run -bg gray94 -relief groove -borderwidth 2
    radiobutton $w.run.once -text "Run Once" -variable aescans_cust_runmode -value once -bg gray94 -font w.ufont2
    grid $w.run.once -row 0 -column 0 -sticky w -padx 12 -pady 2
    radiobutton $w.run.times -text "Run" -variable aescans_cust_runmode -value times -bg gray94 -font w.ufont2
    spinbox $w.run.tspin -from 1 -to 10000 -increment 1 -textvariable aescans_cust_runtimes \
        -width 6 -font w.ufont2 -justify center
    label $w.run.tlbl -text "Times" -bg gray94 -font w.ufont2
    grid $w.run.times -row 1 -column 0 -sticky w -padx 12 -pady 2
    grid $w.run.tspin -row 1 -column 1 -sticky w -padx 4
    grid $w.run.tlbl  -row 1 -column 2 -sticky w -padx 4
    radiobutton $w.run.cont -text {Run Continuous  (until "S" Stop key is depressed)} -variable aescans_cust_runmode -value cont -bg gray94 -font w.ufont2
    grid $w.run.cont -row 2 -column 0 -columnspan 3 -sticky w -padx 12 -pady 2
    grid $w.run -row $r -column 0 -columnspan 4 -sticky nw -padx 12 -pady 4
    incr r

    # ================= navigation =================
    button $w.back -text "<  Back" -command {set aescans_next 2} -height 1 -width 9 -font w.ufont2
    button $w.exit -text "Exit"    -command {set aescans_next 0} -height 1 -width 9 -font w.ufont2
    button $w.next -text "Next  >" -command {set aescans_next 1} -height 1 -width 9 -font w.ufont2
    grid $w.back -row $r -column 0 -pady 18 -padx 24 -sticky w
    grid $w.exit -row $r -column 2 -pady 18 -sticky s
    grid $w.next -row $r -column 5 -pady 18 -padx 24 -sticky e
    grid columnconfigure $w 2 -weight 1

    label $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.ufont3
    grid $w.rev -row [expr {$r+1}] -column 0 -columnspan 6 -pady 4 -sticky s

    # 100BaseTX cannot run the 1000BaseT-only meters : gray out Echo / Xtalk / Skew
    proc aescans_custom_speed_apply { w } {
        global aescans_cust_speed aescans_cust_echo aescans_cust_xtalk aescans_cust_skew
        if {![winfo exists $w.sig.cecho]} { return }
        if {$aescans_cust_speed eq "100"} {
            foreach tag {echo xtalk skew} {
                $w.sig.c$tag configure -state disabled
                catch {$w.sig.l$tag configure -state disabled}
            }
            set aescans_cust_echo 0 ; set aescans_cust_xtalk 0 ; set aescans_cust_skew 0
            # Gigabit Timing has no meaning at 100BaseTX
            foreach rr {1 2 3} { $w.ggig.r$rr configure -state disabled }
            $w.ggig.t configure -fg gray60
            set aescans_cust_gig auto
        } else {
            foreach tag {echo xtalk skew} {
                $w.sig.c$tag configure -state normal
                catch {$w.sig.l$tag configure -state normal}
            }
            foreach rr {1 2 3} { $w.ggig.r$rr configure -state normal }
            $w.ggig.t configure -fg "#1B62A8"
        }
        aescans_custom_validate_holder
    }
    proc aescans_custom_speed_holder {} {
        global aescans_custom_win
        if {[info exists aescans_custom_win] && [winfo exists $aescans_custom_win]} {
            aescans_custom_speed_apply $aescans_custom_win
        }
    }
    foreach rr {1 2 3} { $w.gspd.r$rr configure -command aescans_custom_speed_holder }

    # Next gating : link tests included OR at least one signal test selected
    proc aescans_custom_validate { w } {
        global aescans_cust_include_link aescans_cust_snr aescans_cust_psd aescans_cust_echo
        global aescans_cust_xtalk aescans_cust_power aescans_cust_skew
        if {![winfo exists $w.next]} { return }
        set any [expr {$aescans_cust_include_link || $aescans_cust_snr || $aescans_cust_psd || \
                       $aescans_cust_echo || $aescans_cust_xtalk || $aescans_cust_power || $aescans_cust_skew}]
        # limit entries must be numeric : pink feedback, Next gated
        set lim_ok 1
        foreach pair [list \
            [list aescans_cust_lim_snr    $w.sig.lsnr] \
            [list aescans_cust_lim_psd    $w.sig.lpsd] \
            [list aescans_cust_lim_echo   $w.sig.lecho] \
            [list aescans_cust_lim_xtalk  $w.sig.lxtalk] \
            [list aescans_cust_lim_rx     $w.sig.lpower] \
            [list aescans_cust_lim_skew   $w.sig.lskew] \
            [list aescans_cust_lim_linkms $w.lnkms.ent]] {
            set lv [lindex $pair 0] ; set le [lindex $pair 1]
            global $lv
            set v [string trim [set $lv]]
            set vok [regexp {^-?\d+\.?\d*$} $v]
            if {!$vok} { set lim_ok 0 }
            if {[winfo exists $le]} {
                catch {$le configure -bg [expr {$vok ? "white" : "#FFD6D6"}]}
            }
        }
        $w.next configure -state [expr {($any && $lim_ok) ? "normal" : "disabled"}]
    }
    proc aescans_custom_validate_holder {} {
        global aescans_custom_win
        if {[info exists aescans_custom_win] && [winfo exists $aescans_custom_win]} {
            aescans_custom_validate $aescans_custom_win
        }
    }
    global aescans_custom_win
    set aescans_custom_win $w
    aescans_custom_speed_apply $w
    aescans_custom_validate $w

    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}
    focus -force $w.next
    bind $w <Return> "$w.next invoke"

    set aescans_next 0
    vwait aescans_next

    set aescans_custom_win ""
    font delete w.ufont1 ; font delete w.ufont2 ; font delete w.ufont2b ; font delete w.ufont3
    set rc $aescans_next
    destroy $w
    if {$rc == -1} { return 0 }
    puts_log "INFO: custom config : link=$aescans_cust_include_link speed=$aescans_cust_speed duplex=$aescans_cust_duplex polarity=$aescans_cust_polarity gig=$aescans_cust_gig cycles=$aescans_cust_cycles"
    puts_log "INFO: custom config : snr=$aescans_cust_snr psd=$aescans_cust_psd echo=$aescans_cust_echo xtalk=$aescans_cust_xtalk power=$aescans_cust_power skew=$aescans_cust_skew avg=$aescans_cust_avg run=$aescans_cust_runmode times=$aescans_cust_runtimes"
    return $rc
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_custom_info_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_custom_info_dialog
# Description : STEP 3 page for the Custom Test DUT type - test identification. Collects Test
#               Name, Test Description and Test Number. Result files are named
#                   <date_timestamp>_Sifos_<TestName>_<TestNumber>.csv       (in pvadata)
#               The Test Number auto-increments by one after each completed run of the same
#               test name ; renaming the test resets the number to 1. pvadata (including the
#               per-run custom_* subfolders) is scanned for the (sanitized) Test Name to
#               build the duplicate list. If the operator dials a number that already exists, the
#               "Confirm file replacement" checkbox activates (grayed + unchecked otherwise)
#               and Next stays disabled until it is checked.
# Parmmeters : none (stored in aescans_cust_test_* globals)
# Returns : 0 = Exit | 1 = Next | 2 = Back
# -----------------------------------------------------------------------------------------------
proc aescans_custinfo_sanitize { name } {
    # filename-safe test name : non-alphanumerics collapse to single underscores
    set s [string trim $name]
    regsub -all {[^A-Za-z0-9]+} $s "_" s
    return [string trim $s "_"]
}

proc aescans_custinfo_taken { name } {
    # list of test numbers already used for this (sanitized) test name in pvadata
    global PVADATA_DIR
    set san [aescans_custinfo_sanitize $name]
    if {$san eq ""} { return {} }
    set nums {}
    # engine writes <ts>_pva_sifos_custom_<name>_<num>.csv inside custom_<name>_<ts>/ subfolders
    foreach f [concat \
        [glob -nocomplain -directory $PVADATA_DIR "*_pva_sifos_custom_${san}_*.csv"] \
        [glob -nocomplain -directory [file join $PVADATA_DIR "custom_*"] "*_pva_sifos_custom_${san}_*.csv"]] {
        if {[regexp {_(\d+)\.csv$} [file tail $f] -> n]} {
            lappend nums [scan $n %d]
        }
    }
    return [lsort -integer -unique $nums]
}

proc aescans_custinfo_refresh { w what } {
    # what = name : recompute highest for the new name and preset number to highest+1
    # what = num  : duplicate-check the dialed number only
    global aescans_cust_test_name aescans_cust_test_num aescans_cust_replace_ok
    if {![winfo exists $w.gi.num_spin]} { return }
    set taken [aescans_custinfo_taken $aescans_cust_test_name]
    if {$what eq "name"} {
        # renaming the test resets the number to 1 ; auto-increment happens per completed run.
        # If 1 already exists for the reused name the duplicate machinery below guides the
        # operator (existing-numbers list + replacement confirm).
        set aescans_cust_test_num 1
    }
    set num [string trim $aescans_cust_test_num]
    set dup [expr {[string is integer -strict $num] && [lsearch -integer $taken $num] >= 0}]
    if {$dup} {
        $w.gi.repl configure -state normal
        $w.gi.dupwarn configure -text "Test number $num already exists for this name" -fg "#C22020"
    } else {
        set aescans_cust_replace_ok 0
        $w.gi.repl configure -state disabled
        if {[llength $taken]} {
            $w.gi.dupwarn configure -text "Existing test numbers : [join $taken {, }]" -fg gray40
        } else {
            $w.gi.dupwarn configure -text "No existing results for this test name" -fg gray40
        }
    }
    # Next gating : non-blank name + valid number + (no duplicate OR replacement confirmed)
    global aescans_cust_replace_ok
    set name_ok [expr {[aescans_custinfo_sanitize $aescans_cust_test_name] ne ""}]
    set num_ok  [expr {[string is integer -strict $num] && $num >= 1}]
    set ok [expr {$name_ok && $num_ok && (!$dup || $aescans_cust_replace_ok)}]
    $w.next configure -state [expr {$ok ? "normal" : "disabled"}]
}

proc aescans_custinfo_refresh_holder { what } {
    global aescans_custinfo_win
    if {[info exists aescans_custinfo_win] && [winfo exists $aescans_custinfo_win]} {
        aescans_custinfo_refresh $aescans_custinfo_win $what
    }
}

proc aescans_custom_info_dialog {} {
    global AESCANS_SCRIPT_REV PVADATA_DIR aescans_next
    global aescans_cust_test_name aescans_cust_test_desc aescans_cust_test_num aescans_cust_replace_ok

    set w [toplevel .[clock seconds]]
    wm geometry $w "1060x700+30+20"
    wm title $w "AESCANS - Custom Test Information"

    catch {font delete w.ifont1} ; font create w.ifont1 -family Verdana -size 14 -weight bold
    catch {font delete w.ifont2} ; font create w.ifont2 -family Verdana -size 12
    catch {font delete w.ifont2b} ; font create w.ifont2b -family Verdana -size 12 -weight bold
    catch {font delete w.ifont3} ; font create w.ifont3 -family Verdana -size 10

    frame $w.f0 -bg gray94
    place $w.f0 -x 0 -y 0 -relwidth 1 -relheight 1

    set r 0
    label $w.hdr -text "STEP 4. Custom Test Information" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.ifont1
    grid $w.hdr -row $r -column 0 -columnspan 4 -sticky news -padx 12 -pady 6
    incr r
    if {![aescans_demo_banner_grid $w $r 4]} { incr r -1 }
    incr r

    frame $w.gi -bg gray94 -relief groove -borderwidth 2
    grid $w.gi -row $r -column 0 -columnspan 4 -sticky new -padx 12 -pady 8
    label $w.gi.t -text "Test Information" -bg gray94 -fg "#1B62A8" -font w.ifont2b
    grid $w.gi.t -row 0 -column 0 -columnspan 3 -sticky w -padx 8 -pady 4

    label $w.gi.name_lbl -text "Test Name :" -bg gray94 -font w.ifont2
    entry $w.gi.name_ent -textvariable aescans_cust_test_name -bg white -relief sunken -borderwidth 2 -font w.ifont2 -width 24
    grid $w.gi.name_lbl -row 1 -column 0 -sticky e -padx 8 -pady 6
    grid $w.gi.name_ent -row 1 -column 1 -columnspan 2 -sticky w -pady 6

    label $w.gi.desc_lbl -text "Test Description :" -bg gray94 -font w.ifont2
    entry $w.gi.desc_ent -textvariable aescans_cust_test_desc -bg white -relief sunken -borderwidth 2 -font w.ifont2 -width 70
    grid $w.gi.desc_lbl -row 2 -column 0 -sticky e -padx 8 -pady 6
    grid $w.gi.desc_ent -row 2 -column 1 -columnspan 2 -sticky w -pady 6

    label $w.gi.num_lbl -text "Test Number :" -bg gray94 -font w.ifont2
    spinbox $w.gi.num_spin -from 1 -to 99999 -increment 1 -textvariable aescans_cust_test_num \
        -width 8 -font w.ifont2 -justify center -command {aescans_custinfo_refresh_holder num}
    grid $w.gi.num_lbl  -row 3 -column 0 -sticky e -padx 8 -pady 6
    grid $w.gi.num_spin -row 3 -column 1 -sticky w -pady 6

    checkbutton $w.gi.repl -text "Confirm file replacement" -variable aescans_cust_replace_ok \
        -bg gray94 -font w.ifont2 -state disabled -command {aescans_custinfo_refresh_holder num}
    grid $w.gi.repl -row 3 -column 2 -sticky w -padx 20

    label $w.gi.dupwarn -text "" -bg gray94 -font w.ifont3 -fg gray40 -anchor w
    grid $w.gi.dupwarn -row 4 -column 1 -columnspan 2 -sticky w -pady 2

    label $w.gi.fn -text "Result file : <date_timestamp>_Sifos_<TestName>_<TestNumber>.csv   (in pvadata)" \
        -bg gray94 -font w.ifont3 -fg gray40 -anchor w
    grid $w.gi.fn -row 5 -column 0 -columnspan 3 -sticky w -padx 8 -pady 6
    incr r

    # navigation
    button $w.back -text "<  Back" -command {set aescans_next 2} -height 1 -width 9 -font w.ifont2
    button $w.exit -text "Exit"    -command {set aescans_next 0} -height 1 -width 9 -font w.ifont2
    button $w.next -text "Next  >" -command {set aescans_next 1} -height 1 -width 9 -font w.ifont2
    grid $w.back -row $r -column 0 -pady 24 -padx 24 -sticky sw
    grid $w.exit -row $r -column 1 -pady 24 -sticky s
    grid $w.next -row $r -column 3 -pady 24 -padx 24 -sticky se
    grid rowconfigure $w $r -weight 1
    grid columnconfigure $w 1 -weight 1

    label $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.ifont3
    grid $w.rev -row [expr {$r+1}] -column 0 -columnspan 4 -pady 4 -sticky s

    global aescans_custinfo_win
    set aescans_custinfo_win $w
    bind $w.gi.name_ent <KeyRelease> {aescans_custinfo_refresh_holder name}
    bind $w.gi.num_spin <KeyRelease> {aescans_custinfo_refresh_holder num}
    # preset the number for the current name on page open
    aescans_custinfo_refresh $w name

    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}
    focus -force $w.gi.name_ent

    set aescans_next 0
    vwait aescans_next

    set aescans_custinfo_win ""
    font delete w.ifont1 ; font delete w.ifont2 ; font delete w.ifont2b ; font delete w.ifont3
    set rc $aescans_next
    destroy $w
    if {$rc == -1} { return 0 }
    if {$rc == 1} {
        puts_log "INFO: custom test info : name=[aescans_custinfo_sanitize $aescans_cust_test_name] num=$aescans_cust_test_num replace=$aescans_cust_replace_ok desc=$aescans_cust_test_desc"
    }
    return $rc
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: aescans_test_progress_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_test_progress_dialog
# Description : STEP 4 test progress splash + PASS/FAIL result page (Uhnder MAT3B test screen
#               heritage). Common screen code for board and cable tests; the step list that is
#               run and the PASS/FAIL criteria are selected by mode. Shows a step-by-step status
#               list, an overall progress bar and elapsed time while the test runs, then
#               automatically transitions to a PASS (green) / FAIL (red) / ABORTED (orange)
#               result screen in the same window when testing completes. On FAIL the result
#               screen reports which step failed, the measured value and the pass criteria.
#               The window is created once and reused (contents rebuilt per run).
#               SIMULATION : real Sifos test engine integration is the next build. Each step
#               sleeps its catalog time (total ~30 s) using event-driven ticks so the Abort
#               button stays live. Results alternate PASS / FAIL per run and on FAIL runs a
#               randomly selected measurement step fails with its catalog fail value.
#               AESCANS_SIM_FORCE_FAIL 1 forces every run to FAIL.
#               Images expected in: $AESCANS_IMAGES_DIR/
#                   apptronik_logo.png, test_running.png
# Parmmeters : mode = board | cable | custom
# Returns : NEXT = Test Next DUT pressed (return to STEP 2)
#           EXIT = Exit pressed (terminate AESCANS)
# -----------------------------------------------------------------------------------------------
proc aescans_test_progress_dialog { mode } {
    global AESCANS_SCRIPT_REV AESCANS_IMAGES_DIR
    global AESCANS_SIM_FORCE_FAIL aescans_sim_run_count
    global SIMULATE aescans_bt_data aescans_bt_fail_count AESCANS_TEST_PORT
    global aescans_part_number aescans_serial_number
    global aescans_cable_number aescans_cable_id
    global aescans_test_abort aescans_test_done
    global AESCANS_CABLE_CRITERIA PVADATA_DIR aescans_cust_stop
    global aescans_cu_psd_prefix aescans_cu_last_run_dir aescans_cu_last_tn
    global aescans_cust_test_name aescans_cust_test_num
    global aescans_cust_include_link aescans_cust_speed aescans_cust_duplex
    global aescans_cust_polarity aescans_cust_gig aescans_cust_cycles
    global aescans_cust_snr aescans_cust_psd aescans_cust_echo
    global aescans_cust_xtalk aescans_cust_power aescans_cust_skew
    global aescans_cust_avg aescans_cust_runmode aescans_cust_runtimes

    # ---- per-mode test step catalog ----
    # entry : {step-label sim-seconds measurement-name pass-criteria pass-value fail-value}
    set real_mode 0
    # fresh results dict EVERY run : a simulated run must never display the previous real
    # run's results_file / PSD files (stale-report bug). Applies to ALL modes incl. sim.
    set aescans_bt_data [dict create]
    global aescans_run_number
    if {!$SIMULATE} {
        set aescans_run_number [aescans_next_run_number]
    } else {
        set aescans_run_number "SIM"
    }
    dict set aescans_bt_data test_number $aescans_run_number
    puts_log "INFO: STEP5 run number : $aescans_run_number ($mode)"
    if {$mode eq "board"} {
        set test_title "AESCANS - Board Test"
        set dut_line "Test # $aescans_run_number      Part Number: $aescans_part_number      Serial Number: $aescans_serial_number"
        if {!$SIMULATE} {
            # REAL instrument test : step = {label est-seconds engine-proc}
            set real_mode 1
            set steps {
                {"Instrument connection check" 2 aescans_bt_conncheck}
                {"Link test - 10 cycles @ 100 Mbps Full Duplex" 15 aescans_bt_link_test}
                {"SNR - pairs 2 & 3" 4 aescans_bt_snr}
                {"PSD - pairs 2 & 3 (1-100 MHz)" 8 aescans_bt_psd}
                {"Rx Power - pairs 2 & 3" 6 aescans_bt_rxpwr}
                {"Evaluate & store results" 2 aescans_bt_store}
            }
        } else {
        set steps {
            {"Instrument connection check" 2 "PVA probe response" "response OK" "OK" "no response"}
            {"Link test - autonegotiation" 5 "links passed" "25/25 links at 1000BaseT" "25/25" "22/25"}
            {"SNR - pairs 1-4" 5 "SNR worst pair" ">= 25.0 dB" "33.5 dB" "19.2 dB"}
            {"Echo - pairs 1-4" 5 "Echo worst pair" ">= 20.0 dB" "27.4 dB" "14.8 dB"}
            {"PSD - pairs 1-4" 5 "PSD delta at 50 MHz vs golden" "within +/- 3.0 dB" "+0.8 dB" "-5.6 dB"}
            {"Rx Power - pairs 1-4" 4 "Rx power worst pair" ">= -4.0 dB" "-1.5 dB" "-6.3 dB"}
            {"Evaluate results - board criteria" 4 "criteria summary" "all steps PASS" "all PASS" "step FAIL"}
        }
        }
    } elseif {$mode eq "cable"} {
        set test_title "AESCANS - Cable Test"
        set dut_line "Test # $aescans_run_number      Cable Number: $aescans_cable_number      Cable Serial: $aescans_cable_id"
        if {!$SIMULATE} {
            # REAL instrument test : auto-negotiated links against the Gbps switch
            set real_mode 1
            set steps {
                {"Instrument connection check" 2 aescans_bt_conncheck}
                {"Link test - 10 auto-negotiated cycles" 30 aescans_ct_link_test}
                {"SNR - pairs 1-4" 6 aescans_ct_snr}
                {"PSD - pairs 1-4 (1-100 MHz)" 10 aescans_ct_psd}
                {"Echo - pairs 1-4" 6 aescans_ct_echo}
                {"Crosstalk - cross pairs 1-4" 6 aescans_ct_xtalk}
                {"Rx Power - pairs 1-4" 3 aescans_ct_rxpwr}
                {"Skew - pairs 1-4" 4 aescans_ct_skew}
                {"Evaluate & store results" 2 aescans_ct_store}
            }
        } else {
        set steps {
            {"Instrument connection check" 2 "PVA probe response" "response OK" "OK" "no response"}
            {"Forced link - 1000BaseT" 4 "link result" "LINKED at 1000BaseT" "LINKED" "UNLINKED"}
            {"Forced link - 100BaseTX" 3 "link result" "LINKED at 100BaseTX" "LINKED" "UNLINKED"}
            {"SNR - pairs 1-4" 4 "SNR worst pair" ">= 25.0 dB" "34.1 dB" "18.7 dB"}
            {"Echo - pairs 1-4" 4 "Echo worst pair" ">= 20.0 dB" "26.9 dB" "13.5 dB"}
            {"PSD - pairs 1-4" 4 "PSD delta at 50 MHz vs golden" "within +/- 3.0 dB" "-0.4 dB" "+4.9 dB"}
            {"Crosstalk - pair combinations" 3 "NEXT worst combination" ">= 30.0 dB" "38.2 dB" "24.6 dB"}
            {"Rx Power - pairs 1-4" 3 "Rx power worst pair" ">= -4.0 dB" "-1.8 dB" "-5.9 dB"}
            {"Evaluate results - cable criteria" 3 "criteria summary" "all steps PASS" "all PASS" "step FAIL"}
        }
        }
    } else {
        set test_title "AESCANS - Custom Test"
        set cu_tn [aescans_custinfo_sanitize $aescans_cust_test_name]
        if {$cu_tn eq ""} { set cu_tn custom }
        set cu_runtxt $aescans_cust_runmode
        if {$aescans_cust_runmode eq "times"} { set cu_runtxt "$aescans_cust_runtimes times" }
        set dut_line "Test # $aescans_run_number      Custom Test: $cu_tn  #$aescans_cust_test_num      Speed: $aescans_cust_speed      Run: $cu_runtxt"
        if {!$SIMULATE} {
            # REAL instrument custom engine : steps from the STEP 2 selections
            set real_mode 1
            set steps [aescans_cu_build_steps]
        } else {
        set steps {
            {"Instrument connection check" 2 "PVA probe response" "response OK" "OK" "no response"}
            {"Custom measurement set" 8 "measurement set" "all selected measurements PASS" "all PASS" "measurement FAIL"}
            {"Evaluate results" 2 "criteria summary" "all steps PASS" "all PASS" "step FAIL"}
        }
        }
    }
    set nsteps [llength $steps]

    # ---- SIMULATION result plan : alternate PASS / FAIL, random failing step on FAIL runs ----
    # (skipped entirely in real mode)
    if {!$real_mode} {
    if {![info exists aescans_sim_run_count]} { set aescans_sim_run_count 0 }
    incr aescans_sim_run_count
    set sim_fail 0
    set sim_all 0
    if {$AESCANS_SIM_FORCE_FAIL == 3} {
        # demo cycle by run number : 1=PASS, 2=low failures, 3=ALL failures, 4=PASS, ...
        set phase [expr {$aescans_sim_run_count % 3}]
        if {$phase == 2} { set sim_fail 1 }
        if {$phase == 0} { set sim_fail 1 ; set sim_all 1 }
    } elseif {$AESCANS_SIM_FORCE_FAIL == 2} {
        set sim_fail 1 ; set sim_all 1
    } elseif {$AESCANS_SIM_FORCE_FAIL == 1} {
        set sim_fail 1
    } else {
        set sim_fail [expr {($aescans_sim_run_count % 2) == 0}]
    }
    set fail_idx_list {}
    if {$sim_fail && $sim_all} {
        # ALL measurement steps fail : every step except connection check (0) and evaluate (last)
        for {set idx 1} {$idx <= ($nsteps - 2)} {incr idx} { lappend fail_idx_list $idx }
    } elseif {$sim_fail} {
        # 1-3 random distinct measurement steps : skip connection check (0) and evaluate (last)
        set nfail [expr {1 + int(rand() * 3)}]
        if {$nfail > ($nsteps - 2)} { set nfail [expr {$nsteps - 2}] }
        while {[llength $fail_idx_list] < $nfail} {
            set idx [expr {1 + int(rand() * ($nsteps - 2))}]
            if {[lsearch -integer $fail_idx_list $idx] < 0} { lappend fail_idx_list $idx }
        }
        set fail_idx_list [lsort -integer $fail_idx_list]
    }
    puts_log "INFO: STEP5 ($mode) sim run $aescans_sim_run_count plan=[expr {$sim_fail ? "FAIL steps ($fail_idx_list)" : "PASS"}]"
    }

    # ---- window : created once, contents rebuilt per run ----
    set w .aescans_test
    if {![winfo exists $w]} {
        toplevel $w
        wm geometry $w "1060x700+30+20"
    } else {
        foreach child [winfo children $w] { destroy $child }
        wm deiconify $w
    }
    wm title $w $test_title

    catch {font delete tfont1}; font create tfont1 -family Verdana -size 14 -weight bold
    catch {font delete tfont2}; font create tfont2 -family Verdana -size 12
    catch {font delete tfont2b}; font create tfont2b -family Verdana -size 12 -weight bold
    catch {font delete tfont3}; font create tfont3 -family Verdana -size 9
    catch {font delete tfontbig}; font create tfontbig -family Verdana -size 48 -weight bold
    catch {font delete tfontmed}; font create tfontmed -family Verdana -size 28 -weight bold
    catch {font delete tfontsm};  font create tfontsm  -family Verdana -size 10
    catch {font delete tfontsmb}; font create tfontsmb -family Verdana -size 10 -weight bold

    catch {image delete timg_logo}
    if {[catch {image create photo timg_logo -file "$AESCANS_IMAGES_DIR/apptronik_logo.png"}]} {
        image create photo timg_logo
        puts_log "WARNING: image missing: $AESCANS_IMAGES_DIR/apptronik_logo.png"
    }
    catch {image delete timg_running}
    if {[catch {image create photo timg_running -file "$AESCANS_IMAGES_DIR/test_running.png"}]} {
        image create photo timg_running
        puts_log "WARNING: image missing: $AESCANS_IMAGES_DIR/test_running.png"
    }

    frame $w.f0 -bg gray94
    place $w.f0 -x 0 -y 0 -relwidth 1 -relheight 1

    # ---- progress frame ----
    frame $w.prog -bg gray94
    place $w.prog -x 0 -y 0 -relwidth 1 -relheight 1

    # Test Running banner : full size, centered across the page
    label $w.prog.banner -image timg_running -bg gray94
    grid $w.prog.banner -row 0 -column 0 -columnspan 3 -pady 6

    label $w.prog.hdr -text "STEP 5. $test_title    Rev: $AESCANS_SCRIPT_REV" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font tfont1
    grid $w.prog.hdr -row 1 -column 0 -columnspan 3 -sticky news -padx 12 -pady 4
    set dmrow [aescans_demo_banner_grid $w.prog 2 3]

    label $w.prog.dut -text $dut_line -bg "#E0F7E0" -relief ridge -borderwidth 1 -padx 10 -pady 6 -font tfont2
    grid $w.prog.dut -row [expr {2 + $dmrow}] -column 0 -columnspan 3 -sticky news -padx 12 -pady 4

    # step status list
    frame $w.prog.steps -bg gray94
    grid $w.prog.steps -row [expr {3 + $dmrow}] -column 0 -columnspan 3 -sticky w -padx 30 -pady 6
    for {set i 0} {$i < $nsteps} {incr i} {
        set lbl [lindex [lindex $steps $i] 0]
        label $w.prog.steps.n$i -text "[expr {$i+1}]. $lbl" -bg gray94 -anchor w -font tfont2
        label $w.prog.steps.s$i -text "PENDING" -bg gray94 -fg gray40 -anchor w -width 10 -font tfont2b
        grid $w.prog.steps.n$i -row $i -column 0 -sticky w -pady 1
        grid $w.prog.steps.s$i -row $i -column 1 -sticky w -pady 1 -padx 30
    }

    # overall progress bar + status + elapsed
    if {[catch {ttk::progressbar $w.prog.bar -orient horizontal -length 700 -maximum 100 -mode determinate}]} {
        # ttk unavailable fallback : canvas bar
        canvas $w.prog.bar -width 700 -height 22 -bg white -relief sunken -borderwidth 1
        $w.prog.bar create rectangle 0 0 0 22 -fill "#5AA7EC" -outline "" -tags fill
        proc aescans_bar_set { c pct } { $c coords fill 0 0 [expr {int(7.0*$pct)}] 22 }
    } else {
        proc aescans_bar_set { c pct } { $c configure -value $pct }
    }
    grid $w.prog.bar -row [expr {4 + $dmrow}] -column 0 -columnspan 3 -padx 30 -pady 8 -sticky w

    label $w.prog.status -text "Starting..." -bg gray94 -anchor w -font tfont2b -fg "#1B62A8"
    grid $w.prog.status -row [expr {5 + $dmrow}] -column 0 -columnspan 3 -sticky w -padx 30
    label $w.prog.elapsed -text "Elapsed: 0 s" -bg gray94 -anchor w -font tfont2
    grid $w.prog.elapsed -row [expr {6 + $dmrow}] -column 0 -sticky sw -padx 30 -pady 14

    button $w.prog.abort -text "ABORT" -command {set aescans_test_abort 1} -height 2 -width 12 -font tfont1 -bg "#E85555" -activebackground "#F08080"
    grid $w.prog.abort -row [expr {6 + $dmrow}] -column 2 -pady 14 -padx 24 -sticky se
    grid rowconfigure $w.prog [expr {6 + $dmrow}] -weight 1
    grid columnconfigure $w.prog 1 -weight 1

    label $w.prog.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font tfont3
    grid $w.prog.rev -row [expr {7 + $dmrow}] -column 0 -columnspan 3 -pady 4 -sticky s

    update

    # ---- test engine ----
    set aescans_test_abort 0
    set total_secs 0
    foreach s $steps { incr total_secs [lindex $s 1] }
    set done_secs 0
    set t_start [clock seconds]
    set overall PASS
    set fail_list {}

    if {$real_mode && $mode eq "custom"} {
        # ================= REAL custom iteration engine (SIMULATE 0) =================
        # run mode : once = 1 iteration | times = N iterations | cont = until "S" key.
        # "S" stops AFTER the current iteration completes (its CSV row is already flushed);
        # the ABORT button remains the immediate mid-step kill.
        set cu_iters 1
        if {$aescans_cust_runmode eq "times"} { set cu_iters $aescans_cust_runtimes }
        if {$aescans_cust_runmode eq "cont"}  { set cu_iters -1 }
        set aescans_cust_stop 0
        bind $w <KeyPress-s> {set aescans_cust_stop 1}
        bind $w <KeyPress-S> {set aescans_cust_stop 1}
        focus -force $w
        label $w.prog.iter -text "Iteration 1" -bg gray94 -font tfont2b -fg "#1B62A8"
        grid $w.prog.iter -row [expr {6 + $dmrow}] -column 1 -sticky s -pady 14

        set aescans_bt_fail_count 0
        global aescans_rt_t_start
        set aescans_rt_t_start $t_start

        # per-run criteria / output-dir / cable-id swap (restored after the loop)
        set cu_crit_save $AESCANS_CABLE_CRITERIA
        set AESCANS_CABLE_CRITERIA [aescans_cu_build_criteria]
        set cu_dir_save $PVADATA_DIR
        set cu_id_save $aescans_cable_id
        set cu_ts [aescans_ts_file]
        set cu_tn2 [aescans_custinfo_sanitize $aescans_cust_test_name]
        if {$cu_tn2 eq ""} { set cu_tn2 custom }
        set cu_sub "custom_${cu_tn2}_${cu_ts}"
        set PVADATA_DIR [file join $cu_dir_save $cu_sub]
        set cu_fname "${cu_ts}_pva_sifos_custom_${cu_tn2}_${aescans_cust_test_num}.csv"
        set cu_fpath [file join $PVADATA_DIR $cu_fname]
        set cu_fh ""
        if {[catch {
            file mkdir $PVADATA_DIR
            set cu_fh [open $cu_fpath w]
            puts $cu_fh [aescans_csv_join [aescans_cu_csv_header]]
            flush $cu_fh
        } werr]} {
            lappend fail_list [list "0. results CSV" "results CSV" "open error: $werr" "CSV created"]
            set overall FAIL
            set cu_iters 0
            set cu_fh ""
        }

        set cu_pass 0 ; set cu_fail 0 ; set it 0
        while {($cu_iters == -1 || $it < $cu_iters) && !$aescans_test_abort && !$aescans_cust_stop} {
            incr it
            set aescans_bt_data [dict create]
            dict set aescans_bt_data test_number $aescans_run_number
            set aescans_cable_id "CUST-${cu_tn2}-it${it}"
            set aescans_cu_psd_prefix "${cu_tn2}_Test-${it}"
            # keep keyboard focus on this window so "S"/"s" always reaches the stop binding
            catch {focus -force $w}
            set it_overall PASS
            set it_failed [list]
            set it_fail0 [llength $fail_list]
            if {$cu_iters == -1} { set ihint "   -   press S to stop" } else { set ihint "" }
            $w.prog.iter configure -text "Iteration $it   (PASS $cu_pass / FAIL $cu_fail)$ihint"
            for {set i 0} {$i < $nsteps} {incr i} {
                $w.prog.steps.s$i configure -text "PENDING" -fg gray40
            }
            aescans_bar_set $w.prog.bar 0
            update
            for {set i 0} {$i < $nsteps} {incr i} {
                if {$aescans_test_abort} { break }
                set entry [lindex $steps $i]
                set lbl [lindex $entry 0]
                set eng [lindex $entry 2]
                $w.prog.steps.s$i configure -text "RUNNING" -fg "#1B62A8"
                $w.prog.status configure -text "Iteration $it - Step [expr {$i+1}]/$nsteps : $lbl"
                puts_log "INFO: STEP5 CUSTOM it$it step [expr {$i+1}]/$nsteps : $lbl"
                update
                if {[catch {$eng $w} res]} {
                    set res [dict create status FAIL fails [list [list $lbl "engine error: $res" "step completes"]]]
                }
                set st [dict get $res status]
                if {$st eq "ABORT"} {
                    $w.prog.steps.s$i configure -text "ABORTED" -fg "#C46A10"
                    set aescans_test_abort 1
                    break
                }
                foreach f [dict get $res fails] {
                    lappend fail_list [list "it$it : [expr {$i+1}]. $lbl" [lindex $f 0] [lindex $f 1] [lindex $f 2]]
                    puts_log "INFO: STEP5 CUSTOM it$it FAIL : [lindex $f 0] = [lindex $f 1] (criteria: [lindex $f 2])"
                }
                set aescans_bt_fail_count [llength $fail_list]
                if {$st eq "FAIL"} {
                    $w.prog.steps.s$i configure -text "FAIL" -fg "#C22020"
                    set it_overall FAIL
                    # record the failed test TYPE (not the pairs) for the Summary / CSV
                    switch -glob -- $lbl {
                        "Instrument*" { set cu_tok CONN }
                        "Link test*"  { set cu_tok LINK }
                        "Establish*"  { set cu_tok LINK }
                        "SNR*"        { set cu_tok SNR }
                        "PSD*"        { set cu_tok PSD }
                        "Echo*"       { set cu_tok ECHO }
                        "Crosstalk*"  { set cu_tok XTALK }
                        "Rx Power*"   { set cu_tok RX_PWR }
                        "Skew*"       { set cu_tok SKEW }
                        default       { set cu_tok OTHER }
                    }
                    if {[lsearch -exact $it_failed $cu_tok] < 0} { lappend it_failed $cu_tok }
                } else {
                    $w.prog.steps.s$i configure -text "DONE" -fg "#1E8A3C"
                }
                aescans_bar_set $w.prog.bar [expr {100.0 * ($i+1) / $nsteps}]
                $w.prog.elapsed configure -text "Elapsed: [expr {[clock seconds] - $t_start}] s"
                update
            }
            if {$aescans_test_abort && $it_overall ne "FAIL"} { set it_overall ABORTED }
            if {$it_overall eq "FAIL"} {
                incr cu_fail
                set overall FAIL
            } elseif {$it_overall eq "PASS"} {
                incr cu_pass
            }
            set it_nf [expr {[llength $fail_list] - $it_fail0}]
            if {$cu_fh ne ""} {
                catch {
                    puts $cu_fh [aescans_csv_join [aescans_cu_csv_row $it $it_overall $it_nf $it_failed]]
                    flush $cu_fh
                }
            }
            puts_log "INFO: STEP5 CUSTOM it$it result=$it_overall fails=$it_nf"
        }
        if {$cu_fh ne ""} {
            catch {close $cu_fh}
            puts_log "INFO: CUSTOM results written : $cu_fpath (rows: $it)"
        }
        # retain last-run context for the Results viewer / PSD Plot iteration selector
        set aescans_cu_last_run_dir $PVADATA_DIR
        set aescans_cu_last_tn $cu_tn2
        set aescans_cu_psd_prefix ""
        set AESCANS_CABLE_CRITERIA $cu_crit_save
        set PVADATA_DIR $cu_dir_save
        set aescans_cable_id $cu_id_save
        catch {aescans_bt_phy_reset $AESCANS_TEST_PORT}
        # Results button + result screen context
        dict set aescans_bt_data results_file [file join $cu_sub $cu_fname]
        if {$aescans_cust_stop} { puts_log "INFO: STEP5 CUSTOM stopped by S key after iteration $it" }
        set dut_line "$dut_line\nIterations: $it run    PASS: $cu_pass    FAIL: $cu_fail    Results: $cu_fname"
    } elseif {$real_mode} {
        # ================= REAL instrument engine (SIMULATE 0) =================
        set aescans_bt_data [dict create]
        set aescans_bt_fail_count 0
        global aescans_rt_t_start
        set aescans_rt_t_start $t_start
        for {set i 0} {$i < $nsteps} {incr i} {
            if {$aescans_test_abort} { break }
            set entry [lindex $steps $i]
            set lbl  [lindex $entry 0]
            set eng  [lindex $entry 2]
            $w.prog.steps.s$i configure -text "RUNNING" -fg "#1B62A8"
            $w.prog.status configure -text "Step [expr {$i+1}]/$nsteps : $lbl"
            puts_log "INFO: STEP5 REAL ($mode) step [expr {$i+1}]/$nsteps : $lbl"
            update
            if {[catch {$eng $w} res]} {
                set res [dict create status FAIL fails [list [list $lbl "engine error: $res" "step completes"]]]
            }
            set st [dict get $res status]
            if {$st eq "ABORT"} {
                $w.prog.steps.s$i configure -text "ABORTED" -fg "#C46A10"
                set aescans_test_abort 1
                break
            }
            foreach f [dict get $res fails] {
                lappend fail_list [list "[expr {$i+1}]. $lbl" [lindex $f 0] [lindex $f 1] [lindex $f 2]]
                puts_log "INFO: STEP5 REAL FAIL : [lindex $f 0] = [lindex $f 1] (criteria: [lindex $f 2])"
            }
            set aescans_bt_fail_count [llength $fail_list]
            if {$st eq "FAIL"} {
                $w.prog.steps.s$i configure -text "FAIL" -fg "#C22020"
                set overall FAIL
            } else {
                $w.prog.steps.s$i configure -text "DONE" -fg "#1E8A3C"
            }
            aescans_bar_set $w.prog.bar [expr {100.0 * ($i+1) / $nsteps}]
            $w.prog.elapsed configure -text "Elapsed: [expr {[clock seconds] - $t_start}] s"
            update
        }
        catch {aescans_bt_phy_reset $AESCANS_TEST_PORT}
    } else {
    for {set i 0} {$i < $nsteps} {incr i} {
        if {$aescans_test_abort} { break }
        set entry [lindex $steps $i]
        set lbl      [lindex $entry 0]
        set secs     [lindex $entry 1]
        set meas     [lindex $entry 2]
        set criteria [lindex $entry 3]
        set pval     [lindex $entry 4]
        set fval     [lindex $entry 5]
        $w.prog.steps.s$i configure -text "RUNNING" -fg "#1B62A8"
        $w.prog.status configure -text "Step [expr {$i+1}]/$nsteps : $lbl"
        puts_log "INFO: STEP5 ($mode) step [expr {$i+1}]/$nsteps : $lbl"
        update
        set ticks [expr {$secs * 10}]
        for {set t 0} {$t < $ticks} {incr t} {
            if {$aescans_test_abort} { break }
            set ::aescans_tick 0
            after 100 {set ::aescans_tick 1}
            vwait ::aescans_tick
            set pct [expr {100.0 * ($done_secs + ($t+1)/10.0) / $total_secs}]
            aescans_bar_set $w.prog.bar $pct
            $w.prog.elapsed configure -text "Elapsed: [expr {[clock seconds] - $t_start}] s"
        }
        if {$aescans_test_abort} {
            $w.prog.steps.s$i configure -text "ABORTED" -fg "#C46A10"
            break
        }
        incr done_secs $secs
        # SIMULATION PASS/FAIL : planned failing step reports its catalog fail value;
        # evaluate step (last) fails whenever any earlier step failed
        if {$sim_fail && [lsearch -integer $fail_idx_list $i] >= 0} {
            $w.prog.steps.s$i configure -text "FAIL" -fg "#C22020"
            set overall FAIL
            lappend fail_list [list "[expr {$i+1}]. $lbl" $meas $fval $criteria]
            puts_log "INFO: STEP5 ($mode) FAIL at step [expr {$i+1}] : $meas = $fval (criteria: $criteria)"
        } elseif {$overall eq "FAIL" && $i == ($nsteps-1)} {
            $w.prog.steps.s$i configure -text "FAIL" -fg "#C22020"
        } else {
            $w.prog.steps.s$i configure -text "DONE" -fg "#1E8A3C"
        }
        update
    }
    }
    if {$aescans_test_abort} { set overall ABORTED }
    set elapsed [expr {[clock seconds] - $t_start}]
    puts_log "INFO: STEP5 ($mode) result=$overall elapsed=${elapsed}s"

    # ---- auto-transition : result screen in the same window ----
    place forget $w.prog

    if {$overall eq "PASS"} {
        set rbg "#6FC58B" ; set rtxt PASS
    } elseif {$overall eq "FAIL"} {
        set rbg "#E85555" ; set rtxt FAIL
    } else {
        set rbg "#F2A03D" ; set rtxt ABORTED
    }

    frame $w.result -bg $rbg
    place $w.result -x 0 -y 0 -relwidth 1 -relheight 1

    label $w.result.logo -image timg_logo -bg $rbg
    grid $w.result.logo -row 0 -column 0 -padx 16 -pady 8 -sticky w
    label $w.result.hdr -text "$test_title - Result" -bg $rbg -font tfont1
    grid $w.result.hdr -row 0 -column 1 -columnspan 2 -pady 8

    # ---- result template select (common : board and cable) ----
    #      >= 5 failed tests -> compact All-Test-Fail template ; < 5 -> standard template
    set nfails [llength $fail_list]
    if {$nfails >= 5} {
        set f_big tfontmed ; set big_pady 4
        set f_row tfontsm  ; set f_rowb tfontsmb ; set row_pady 1 ; set panel_padx 50
    } else {
        set f_big tfontbig ; set big_pady 16
        set f_row tfont2   ; set f_rowb tfont2b  ; set row_pady 2 ; set panel_padx 80
    }
    label $w.result.big -text $rtxt -bg $rbg -fg white -font $f_big -height 1
    set dmrow2 [expr {[winfo exists $w.result.demobanner] ? 1 : 0}]
    if {!$dmrow2} { set dmrow2 [aescans_demo_banner_grid $w.result 1 3] }
    grid $w.result.big -row [expr {1 + $dmrow2}] -column 0 -columnspan 3 -pady $big_pady -sticky news

    label $w.result.dut -text $dut_line -bg $rbg -font tfont2b
    grid $w.result.dut -row [expr {2 + $dmrow2}] -column 0 -columnspan 3 -pady 4
    label $w.result.el -text "Test time: ${elapsed} s      Result: $rtxt" -bg $rbg -font tfont2
    grid $w.result.el -row [expr {3 + $dmrow2}] -column 0 -columnspan 3 -pady 4

    # ---- FAIL detail panel : lists ALL failed tests (step, measured value, pass criteria) ----
    if {$overall eq "FAIL"} {
        frame $w.result.fd -bg white -relief ridge -borderwidth 2
        grid $w.result.fd -row [expr {4 + $dmrow2}] -column 0 -columnspan 3 -pady 8 -padx $panel_padx -sticky news
        if {$nfails == ($nsteps - 2)} {
            set fd_title "FAILURE DETAIL : ALL $nfails TESTS FAILED"
        } else {
            set fd_title "FAILURE DETAIL : $nfails failed test(s)"
        }
        label $w.result.fd.t -text $fd_title -bg white -fg "#C22020" -font $f_rowb
        grid $w.result.fd.t -row 0 -column 0 -columnspan 3 -pady 4
        label $w.result.fd.h0 -text "Failed Step" -bg white -anchor w -font $f_rowb
        label $w.result.fd.h1 -text "Measured" -bg white -anchor w -font $f_rowb
        label $w.result.fd.h2 -text "Pass Criteria" -bg white -anchor w -font $f_rowb
        grid $w.result.fd.h0 -row 1 -column 0 -sticky w -padx 14 -pady $row_pady
        grid $w.result.fd.h1 -row 1 -column 1 -sticky w -padx 14 -pady $row_pady
        grid $w.result.fd.h2 -row 1 -column 2 -sticky w -padx 14 -pady $row_pady
        set fr 2
        set fd_max 18
        foreach f $fail_list {
            if {($fr - 2) >= $fd_max} { break }
            set stp [lindex $f 0] ; set msn [lindex $f 1] ; set val [lindex $f 2] ; set crit [lindex $f 3]
            label $w.result.fd.a$fr -text $stp -bg white -anchor w -font $f_row
            label $w.result.fd.b$fr -text "$msn = $val" -bg white -anchor w -font $f_row -fg "#C22020"
            label $w.result.fd.c$fr -text $crit -bg white -anchor w -font $f_row -fg "#1E8A3C"
            grid $w.result.fd.a$fr -row $fr -column 0 -sticky w -padx 14 -pady $row_pady
            grid $w.result.fd.b$fr -row $fr -column 1 -sticky w -padx 14 -pady $row_pady
            grid $w.result.fd.c$fr -row $fr -column 2 -sticky w -padx 14 -pady $row_pady
            incr fr
        }
        if {$nfails > $fd_max} {
            label $w.result.fd.more -text "... and [expr {$nfails - $fd_max}] more failure(s) - see the results CSV" \
                -bg white -fg "#C22020" -anchor w -font $f_rowb
            grid $w.result.fd.more -row $fr -column 0 -columnspan 3 -sticky w -padx 14 -pady $row_pady
        }
        grid columnconfigure $w.result.fd 2 -weight 1
    }

    button $w.result.next -text "Test Next DUT" -command {set aescans_test_done NEXT} -height 2 -width 14 -font tfont1
    button $w.result.exit -text "Exit" -command {set aescans_test_done EXIT} -height 2 -width 10 -font tfont1
    button $w.result.res  -text "Results" -command aescans_show_results -height 2 -width 12 -font tfont1
    grid $w.result.next -row 6 -column 0 -pady 24 -padx 60 -sticky sw
    grid $w.result.exit -row 6 -column 1 -pady 24 -sticky s
    grid $w.result.res  -row 6 -column 2 -pady 24 -padx 60 -sticky se
    grid rowconfigure $w.result 6 -weight 1
    grid columnconfigure $w.result 1 -weight 1

    label $w.result.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg $rbg -font tfont3
    grid $w.result.rev -row 7 -column 0 -columnspan 3 -pady 4 -sticky s

    set aescans_test_done ""
    vwait aescans_test_done

    destroy $w.result
    wm withdraw $w
    return $aescans_test_done
}

#----------------------------------------------------------------------------------------------
puts_log "DEBUG: main{...}"
# -----------------------------------------------------------------------------------------------
# Name : main 
# Description : main test script procedure
# Parmmeters  : None
# Returns   : None 
# -----------------------------------------------------------------------------------------------
# SIFOS RX Power Script
# TODO JCM make a main procedure and pass in a list of globals 
# ================================================================================================
# AESCANS CONSOLE MODE (no Tk GUI)
# ------------------------------------------------------------------------------------------------
# Launch modes for aescans.tcl (one script, two faces):
#     -c | --console : run headless from ::argv (set by aescans_console.sh, or manually:
#                      set ::argv {-c board -n <serial> ...} ; source .../aescans.tcl)
#     -g | --gui     : launch the Tk GUI explicitly
#     neither flag   : launch the Tk GUI (default)
# Usage:
#     board|cable  -n <serial> [-a assembly#] [-j netport] [-p data_path] [-v]
#     custom                          (not yet supported in console mode)
#     -v | --version                  print version and exit
#     -? | -h | --help                version + argument help
# Options:
#     -n | --number <serial>    RCM / board / cable serial number (required)
#     -a | --assembly <apn>     assembly (part or cable) number
#     -j | --netport <p>        board network port (J49..) for file naming / CSV column
#     -p | --path <dir>         override the pvadata output directory
#     -d | --debug              per-step progress plus startup / shell log on stdout
# Output (stdout):  RESULT: PASS|FAIL   and   TEST_TIME: <n> s
# Exit codes (bash standard):  0 = PASS   1 = FAIL   2 = usage / environment error
# ================================================================================================
global AESCANS_CONSOLE
set AESCANS_CONSOLE 0

proc aescans_console_usage {} {
    global AESCANS_SCRIPT_REV
    puts "AESCANS Rev $AESCANS_SCRIPT_REV - Apptronik EtherCAT Sifos Cable And Network Scan (console mode)"
    puts ""
    puts "usage: aescans_console.sh <board|cable> \[options\]"
    puts "       (aescans.tcl launch modes: -c/--console = headless, -g/--gui = GUI;"
    puts "        with neither flag the GUI launches)"
    puts ""
    puts "  -c, --console            run headless (no Tk GUI)"
    puts "  -g, --gui                launch the GUI (default when no mode flag given)"
    puts "  -n, --number <serial>    RCM / board / cable serial number (required;"
    puts "                           may also be given as a bare positional argument)"
    puts "  -a, --assembly <apn>     assembly (part or cable) number     default: CONSOLE"
    puts "  -j, --netport <Jxx>      board network port for file naming and results CSV"
    puts "  -t, --test-port <1|2>    Sifos test port to use (1 or 2)     default: 1"
    puts "                           (or set AESCANS_TEST_PORT_NUM=2 in the environment)"
    puts "  -p, --path <dir>         data output directory               default: pvadata"
    puts "  -d, --debug              per-step progress plus startup / shell log on stdout"
    puts "  -v, --version            print version and exit"
    puts "  -?, -h, --help           this help"
    puts ""
    puts "output : RESULT: PASS|FAIL and TEST_TIME: <n> s"
    puts "exit   : 0 = PASS   1 = FAIL   2 = usage / environment error"
}

proc aescans_console_main { arglist } {
    global AESCANS_CONSOLE AESCANS_SCRIPT_REV AESCANS_TEST_PORT PVADATA_DIR
    global SIMULATE aescans_bt_data aescans_bt_fail_count aescans_run_number
    global aescans_part_number aescans_serial_number aescans_network_port
    global aescans_cable_number aescans_cable_id aescans_test_abort
    set AESCANS_CONSOLE 1

    # ---- help / version-only invocations ----
    if {[lindex $arglist 0] in {-? -h --help}} {
        aescans_console_usage
        exit 0
    }
    if {[lindex $arglist 0] in {-v --version}} {
        puts "AESCANS Rev $AESCANS_SCRIPT_REV"
        exit 0
    }

    # ---- parse ----
    set mode [lindex $arglist 0]
    set serial ""
    set number ""
    set netport ""
    set verbose 0
    set positional {}
    for {set i 1} {$i < [llength $arglist]} {incr i} {
        set a [lindex $arglist $i]
        switch -exact -- $a {
            -n - --number   { incr i ; set serial [lindex $arglist $i] }
            -a - --assembly { incr i ; set number [lindex $arglist $i] }
            -j - --netport  { incr i ; set netport [lindex $arglist $i] }
            -p - --path     { incr i ; set PVADATA_DIR [lindex $arglist $i] }
            -t - --test-port { incr i ; aescans_set_test_port [lindex $arglist $i] }
            -d - --debug    { set verbose 1 }
            -v - --version  { puts "AESCANS Rev $AESCANS_SCRIPT_REV" ; exit 0 }
            -? - -h - --help { aescans_console_usage ; exit 0 }
            default         { lappend positional $a }
        }
    }
    # bare positionals accepted for convenience : first = serial, second = assembly
    if {$serial eq "" && [llength $positional]} { set serial [lindex $positional 0] }
    if {$number eq "" && [llength $positional] > 1} { set number [lindex $positional 1] }

    if {$mode ni {board cable custom} || $serial eq ""} {
        aescans_console_usage
        exit 2
    }
    if {$mode eq "custom"} {
        puts "ERROR: custom test type is not yet supported in console mode (GUI only)"
        exit 2
    }
    if {$SIMULATE} {
        puts "ERROR: Sifos instrument not reachable or in demo mode - console mode requires a live instrument"
        exit 2
    }

    # ---- stage identity globals the engines and stores expect ----
    if {$mode eq "board"} {
        set aescans_serial_number $serial
        set aescans_part_number   [expr {$number ne "" ? $number : "CONSOLE"}]
        set aescans_network_port  $netport
        set steps {
            {"Instrument connection check"                  aescans_bt_conncheck}
            {"Link test - 10 cycles @ 100 Mbps Full Duplex" aescans_bt_link_test}
            {"SNR - pairs 2 & 3"                            aescans_bt_snr}
            {"PSD - pairs 2 & 3 (1-100 MHz)"                aescans_bt_psd}
            {"Rx Power - pairs 2 & 3"                       aescans_bt_rxpwr}
            {"Evaluate & store results"                     aescans_bt_store}
        }
    } else {
        set aescans_cable_id     $serial
        set aescans_cable_number [expr {$number ne "" ? $number : "CONSOLE"}]
        set steps {
            {"Instrument connection check"          aescans_bt_conncheck}
            {"Link test - 10 auto-negotiated cycles" aescans_ct_link_test}
            {"SNR - pairs 1-4"                      aescans_ct_snr}
            {"PSD - pairs 1-4 (1-100 MHz)"          aescans_ct_psd}
            {"Echo - pairs 1-4"                     aescans_ct_echo}
            {"Crosstalk - cross pairs 1-4"          aescans_ct_xtalk}
            {"Rx Power - pairs 1-4"                 aescans_ct_rxpwr}
            {"Skew - pairs 1-4"                     aescans_ct_skew}
            {"Evaluate & store results"             aescans_ct_store}
        }
    }

    file mkdir $PVADATA_DIR
    set aescans_test_abort 0
    set aescans_bt_data [dict create]
    set aescans_bt_fail_count 0
    set aescans_run_number [aescans_next_run_number]
    dict set aescans_bt_data test_number $aescans_run_number

    if {$verbose} {
        puts "AESCANS Rev $AESCANS_SCRIPT_REV : console $mode test"
        puts "  serial=$serial  number=[expr {$number ne {} ? $number : {CONSOLE}}]  test#=$aescans_run_number  port=$AESCANS_TEST_PORT  data=$PVADATA_DIR"
    }

    # ---- run ----
    set t0 [clock seconds]
    set fail_list {}
    set nsteps [llength $steps]
    set i 0
    foreach entry $steps {
        incr i
        set lbl [lindex $entry 0]
        set eng [lindex $entry 1]
        if {$verbose} { puts -nonewline [format "  step %d/%d %-46s : " $i $nsteps $lbl] ; flush stdout }
        if {[catch {$eng ""} res]} {
            set res [dict create status FAIL fails [list [list $lbl "engine error: $res" "step completes"]]]
        }
        foreach f [dict get $res fails] {
            lappend fail_list [list "$i. $lbl" [lindex $f 0] [lindex $f 1] [lindex $f 2]]
        }
        set aescans_bt_fail_count [llength $fail_list]
        if {$verbose} { puts [dict get $res status] }
    }
    set elapsed [expr {[clock seconds] - $t0}]

    # ---- report ----
    set overall [expr {[llength $fail_list] ? "FAIL" : "PASS"}]
    if {[llength $fail_list]} {
        puts "FAILURES:"
        foreach f $fail_list {
            puts "  [lindex $f 0] : [lindex $f 1] = [lindex $f 2]  (criteria: [lindex $f 3])"
        }
    }
    if {[dict exists $aescans_bt_data results_file]} {
        puts "RESULTS_FILE: [dict get $aescans_bt_data results_file]"
    }
    puts "RESULT: $overall"
    puts "TEST_TIME: $elapsed s"
    # bash standard : 0 = success (PASS), 1 = failure (FAIL)
    exit [expr {$overall eq "PASS" ? 0 : 1}]
}

puts_log ""
puts_log "INFO: Starting AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan  Rev: $AESCANS_SCRIPT_REV"
puts_log "------------------------------------------------------"

set ping_check [ping_test $SIFOS_INSTRUMENT_IP_ADDRESS]
set pva_check  [pva_exists $SIFOS_INSTRUMENT_IP_ADDRESS]

puts_log "DEBUG: Sifos Startup Ping Check : $ping_check"
puts_log "DEBUG: Sifos Startup PVA Check  : $pva_check"

# ---- launch mode dispatch : -c/--console runs headless, -g/--gui (or nothing) opens the GUI ----
# ::argv is set by aescans_console.sh, or manually before source. Bare test-type argv
# (e.g. "board -n <sn>") is also accepted as an implicit console request for compatibility.
set aescans_console_req 0
set aescans_gui_req 0
set aescans_argv_rest {}
if {[info exists ::argv]} {
    set aescans_ai 0
    while {$aescans_ai < [llength $::argv]} {
        set aescans_a [lindex $::argv $aescans_ai]
        switch -exact -- $aescans_a {
            -c - --console { set aescans_console_req 1 }
            -g - --gui     { set aescans_gui_req 1 }
            -t - --test-port { incr aescans_ai }   ;# value already applied by the early scan
            default        { lappend aescans_argv_rest $aescans_a }
        }
        incr aescans_ai
    }
}
if {$aescans_port_arg_err ne ""} {
    puts "ERROR: $aescans_port_arg_err"
    exit 2
}
if {$aescans_console_req && $aescans_gui_req} {
    puts "ERROR: -c/--console and -g/--gui are mutually exclusive"
    exit 2
}
if {$aescans_console_req || \
    ([llength $aescans_argv_rest] > 0 && !$aescans_gui_req && \
     [lindex $aescans_argv_rest 0] in {board cable custom -v --version -? -h --help})} {
    if { $ping_check ne $RET_OK } { set SIMULATE 1 }
    aescans_console_main $aescans_argv_rest
    # aescans_console_main exits the shell; no fall-through to the GUI
}
if {$aescans_gui_req && [llength $aescans_argv_rest]} {
    puts_log "INFO: GUI mode requested - extra arguments ignored: $aescans_argv_rest"
}

# Instrument unreachable is no longer fatal : AESCANS falls back to SIMULATION mode so the
# GUI and test flow can be exercised without hardware (real engines stay gated by SIMULATE).
if { $ping_check ne $RET_OK } {
    set SIMULATE 1
    puts_log "WARNING: Sifos instrument not reachable - starting AESCANS in SIMULATION mode"
    tk_messageBox -type ok -default ok -icon warning -title "AESCANS - Simulation Mode" \
        -message "Sifos instrument not communicating." \
        -detail "AESCANS will start in SIMULATION mode: full GUI flow, simulated test results, no instrument data. Check Sifos power / Ethernet / demo mode and re-source for real testing."
}

# -----------------------------------------------------------------------------------------------
# STEP 1 : system component barcode scan - startup only. "Test Next DUT" returns to STEP 2
# (test type selection), never back here.
# -----------------------------------------------------------------------------------------------
if {![aescans_system_scan_dialog]} {
    puts "AESCANS exited. Shell remains active - source the script again to restart."
    return
}

# -----------------------------------------------------------------------------------------------
# AESCANS entry page : select the Device Under Test type before the test loop
# -----------------------------------------------------------------------------------------------
# ---- STEP 2 <-> STEP 3 navigation loop : Back on a STEP 3 page returns to DUT select ----
set aescans_flow done
while {1} {
    if {![aescans_dut_select_dialog]} {
        puts "AESCANS exited. Shell remains active - source the script again to restart."
        return
    }
    puts_log "INFO: AESCANS Device Under Test : $aescans_dut_type"

    # ---- STEP 2 <-> STEP 3 inner loop ----
    set advance 0
    while {1} {
        # STEP 2 : context-sensitive DUT info page
        if {$aescans_dut_type eq $DUT_TYPE_BOARD} {
            set rc [aescans_board_info_dialog]
        } elseif {$aescans_dut_type eq $DUT_TYPE_CABLE} {
            set rc [aescans_cable_select_dialog]
        } else {
            set rc [aescans_custom_config_dialog]
        }
        if {$rc == 0} {
            puts "AESCANS exited. Shell remains active - source the script again to restart."
            return
        }
        if {$rc == 2} { break }   ;# Back -> STEP 1

        # STEP 3 : setup verification (board / cable only)
        if {$aescans_dut_type eq $DUT_TYPE_BOARD} {
            set rc3 [aescans_setup_verify_dialog board]
        } elseif {$aescans_dut_type eq $DUT_TYPE_CABLE} {
            set rc3 [aescans_setup_verify_dialog cable]
        } else {
            set rc3 [aescans_custom_info_dialog]
        }
        if {$rc3 == 0} {
            puts "AESCANS exited. Shell remains active - source the script again to restart."
            return
        }
        if {$rc3 == 2} { continue }   ;# Back -> STEP 2

        # ---- STEP 4 : RUN TEST -> progress splash -> auto PASS/FAIL screen ----
        puts ""
        puts "=============================================================="
        puts " RUN TEST : DUT type   : $aescans_dut_type"
        if {$aescans_dut_type eq $DUT_TYPE_BOARD} {
            puts "            Part Number  : $aescans_part_number"
            puts "            Serial Number: $aescans_serial_number"
            set test_mode board
        } elseif {$aescans_dut_type eq $DUT_TYPE_CABLE} {
            puts "            Cable Number : $aescans_cable_number"
            puts "            Cable Serial : $aescans_cable_id"
            set test_mode cable
        } else {
            set test_mode custom
        }
        puts "=============================================================="
        set test_result [aescans_test_progress_dialog $test_mode]
        puts_log "INFO: AESCANS STEP5 dialog returned : $test_result"
        if {$test_mode eq "custom"} {
            # auto-increment the test number for the next run of this test name
            incr aescans_cust_test_num
            puts_log "INFO: custom test number auto-incremented to $aescans_cust_test_num"
        }
        if {$test_result eq "EXIT"} {
            puts "AESCANS exited. Shell remains active - source the script again to restart."
            return
        }
        # Test Next DUT -> back to STEP 2 for the next unit
        continue
    }
    if {$advance} { break }
}

return

set run_test_complete 0
set test_run_number 0
set scan_info_valid 1

while { $run_test_complete == 0 } {

    set ping_check [ ping_test $SIFOS_INSTRUMENT_IP_ADDRESS ]

    puts_log "DEBUG: Sifos first Ping Check Returns: $ping_check"
    puts_log ""
    
    if {  $ping_check eq $PING_TIMEOUT_ERR || $ping_check eq $PING_UNREACHABLE_ERR } {
        set answer [tk_messageBox -type retrycancel -default retry -icon error -title $NORMAL_ERROR -detail $SIFOS_PING_TIMEOUT_ERR_MSG -message "Error Number: $SIFOS_PING_ERR"]
        switch -- $answer {   
            retry { set test_state_valid "0" }
            cancel { 
              close_log              
              exit
            }  
        }    
    } elseif { $ping_check eq $RET_ERR } {
        tk_messageBox -type ok -default ok -icon error -title $FATAL_ERROR -detail $SIFOS_UNKNOWN_PING_ERR_MSG -message "Fatal Error Number: $RET_ERR" 
        close_log 
        exit
    } else { 
        puts "Got Here"
        set test_state_valid "1" 
        incr test_run_number

        reset_test

        # --- SIMULATION prefill (no DUT required) ---
        if {$SIMULATE} {
            set ::radar_1_serial_number   "UH-0011"
            set ::radar_1_item_number     "850-0001-0"
            set ::radar_1_mac_address     "00:11:22:33:44:01"
            set ::radar_1_phy_part_number "KSZ9131"
            set ::radar_2_serial_number   "UH-0012"
            set ::radar_2_item_number     "850-0001-0"
            set ::radar_2_mac_address     "00:11:22:33:44:02"
            set ::radar_2_phy_part_number "KSZ9131"
        }

        puts_log "INFO: Run - $test_run_number"
        puts_log "DEBUG: Sifos Info Dialog Debug Section"
        
        # scan radar 1 information 
        sifos_test_info_dialog "SIFOS Test Info" radar_1_serial_number radar_1_item_number radar_1_mac_address radar_1_phy_part_number \
                                           radar_2_serial_number radar_2_item_number radar_2_mac_address radar_2_phy_part_number \
                                           $radar_1_result $radar_1_result_serial_number \
                                           $radar_2_result $radar_2_result_serial_number  

        if { $progress_bar_enable eq 1 } {
            # reset the test progress bar for new updates 
            set progress_value 0
            update_test_progress 
        }
        
        set ping_check [ping_test $SIFOS_INSTRUMENT_IP_ADDRESS ]

        puts_log "DEBUG: Sifos 2nd Ping Check Returns: $ping_check"
        puts_log ""
        
        if { $ping_check eq $PING_TIMEOUT_ERR || $ping_check eq $PING_UNREACHABLE_ERR } {
            set answer [tk_messageBox -type retrycancel -default retry -icon error -title $NORMAL_ERROR -detail $SIFOS_PING_TIMEOUT_ERR_MSG -message "Error Number: $SIFOS_PING_ERR"]
            switch -- $answer {   
                retry { 
                    set test_state_valid "0" 
                }
                cancel {
                    close_log
                    exit   
                }    
            }    
        } elseif { $ping_check eq $RET_ERR } {
            tk_messageBox -type ok -default ok -icon error -title $FATAL_ERROR -detail $SIFOS_UNKNOWN_PING_ERR_MSG -message "Fatal Error Number: $RET_ERR" 
            close_log 
            exit
        } 
        
        # -------------------------------------------------------------------------------------------------------------------------
        # Radar barcode info checks
        
        if {$test_state_valid==1} {
            # radar serial number checks
            if {$radar_1_serial_number eq ""} {
                puts_log "Scanner Error! Serial Number 1 is required!"
                set test_state_valid "0"
            }

            # if {$radar_1_serial_number < $RADARSERIAL_MIN || $radar_1_serial_number > $RADARSERIAL_MAX}  {
                # puts_log "Scanner Error! Serial Number 1 must be number between $RADARSERIAL_MIN and $RADARSERIAL_MAX!"
                # set test_state_valid "0"
            # }

            # radar serial number checks
            if {$radar_2_serial_number eq ""} {
                puts_log "Scanner Error! Serial Number 2 is required!" 
                set test_state_valid "0"
            }

            # if {$radar_2_serial_number < $RADARSERIAL_MIN || $radar_2_serial_number > $RADARSERIAL_MAX}  {
                # puts_log "Scanner Error! Serial Number 2 must be number between $RADARSERIAL_MIN and $RADARSERIAL_MAX!"
                # set test_state_valid "0"
            # }
            
            #JCM TBD Add Item number check
        
            #JCM TBD Add MAC sheck
        
            #JCM TBD Add Phy Check
        }

        # ---------------------------------------------------------------------------------------------------------------------------------
        # Put Radar 1 in Through Mode for Pinging and Arping 

        if {$test_state_valid==1} {

            set relink_check [set_relink_mode $port1 $TIMEOUT_RELINK $LINK_SPEED "through"] 
            if { $relink_check ne $RET_OK } {
                set test_state_valid "0" 
            }

            # Parse Radar 1 Part #
            set radar_1_item_info [split $radar_1_item_number '-']
            puts_log "DEBUG: Radar 1 item info: $radar_1_item_info"
           
            # Extract Radar 1 Sku and IP Address
            set radar_1_sku [lindex $radar_1_item_info 2]
            puts_log "DEBUG: Radar 1 sku : $radar_1_sku"

            if { $radar_1_sku eq 0 } {
                 set radar_1_ip_address $UHNDER_ORBEA_DEFAULT_IP_ADDRESS
            } else {    
                set radar_1_ip_address_index [expr { $radar_1_sku - 1 }]    
                set radar_1_ip_address_last_num [expr { $UHNDER_ORBEA_IP_ADDRESS_START_ADDR + $radar_1_ip_address_index }]
                set radar_1_ip_address [concat $UHNDER_ORBEA_IP_ADDRESS_BASE $radar_1_ip_address_last_num]
                regsub -all { } $radar_1_ip_address {} radar_1_ip_address
                
                puts_log "DEBUG: Radar 1 address index : $radar_1_ip_address_index"
                puts_log "DEBUG  Radar 1 Ip address Last Number : $radar_1_ip_address_last_num"
            }
            puts_log "DEBUG: Radar 1 ip address : $radar_1_ip_address"

            # Ping Radar 1
            set ping_check [ping_test $radar_1_ip_address] 
            if { $ping_check eq $PING_TIMEOUT_ERR || $ping_check eq $PING_UNREACHABLE_ERR || $ping_check eq $RET_ERR } {
                set answer [tk_messageBox -type abortretryignore -default retry -icon error -title $NORMAL_ERROR -detail $RADAR_1_PING_ERR_MSG -message "Fatal Error Number: $RADAR_1_PING_ERR"] 
                switch -- $answer {   
                    retry { 
                        set test_state_valid "0" 
                    }
                    cancel {
                        close_log
                        exit   
                    }    
                } 
            }
            
            # Reset Radar 1 in Phy Mode
            set phy_port_check [set_relink_mode $port1 $TIMEOUT_RELINK $LINK_SPEED "Phy"] 
            if { $phy_port_check ne $RET_OK } {
                tk_messageBox -type ok -default ok -icon error -title $FATAL_ERROR -detail $SIFOS_PHY_PORT_ERR_MSG -message "Fatal Error Number: $SIFOS_PHY_PORT_ERR" 
                close_log    
                exit
            }
        }
        
        # ---------------------------------------------------------------------------------------------------------------------------------
        # Put Radar 2 in Through Mode for Pinging and Arping 
        
        if {$test_state_valid==1} {
            
            set relink_complete_check [set_relink_mode $port2 $TIMEOUT_RELINK $LINK_SPEED "through"] 
            if { $relink_check ne $RET_OK } {
                set test_state_valid "0" 
            }

            # Parse Radar 2 Part #
            set radar_2_item_info [split $radar_2_item_number '-']
            puts_log "DEBUG: Radar 1 item info: $radar_2_item_info"
          
            # Extract Radar 2 Sku and IP Address
            set radar_2_sku [lindex $radar_2_item_info 2]
            puts_log "DEBUG: Radar 2 sku : $radar_2_sku"

            if { $radar_2_sku eq 0 } {
                 set radar_2_ip_address $UHNDER_ORBEA_DEFAULT_IP_ADDRESS
            } else {    
                set radar_2_ip_address_index [expr { $radar_2_sku - 1 }]    
                set radar_2_ip_address_last_num [expr { $UHNDER_ORBEA_IP_ADDRESS_START_ADDR + $radar_2_ip_address_index }]
                set radar_2_ip_address [concat $UHNDER_ORBEA_IP_ADDRESS_BASE $radar_2_ip_address_last_num]
                regsub -all { } $radar_2_ip_address {} radar_2_ip_address
                
                puts_log "DEBUG: Radar 2 address index : $radar_2_ip_address_index"
                puts_log "DEBUG  Radar 2 Ip address Last Number : $radar_2_ip_address_last_num"
            }
            puts_log "DEBUG: Radar 2 ip address : $radar_2_ip_address"

            # Ping Radar 2
            set ping_check [ping_test $radar_2_ip_address] 
            if { $ping_check eq $PING_TIMEOUT_ERR || $ping_check eq $PING_UNREACHABLE_ERR || $ping_check eq $RET_ERR } {
                set answer [tk_messageBox -type abortretryignore -default ignore -icon error -title $NORMAL_ERROR -detail $RADAR_2_PING_ERR_MSG -message "Fatal Error Number: $RADAR_2_PING_ERR"] 
                switch -- $answer {   
                    retry { 
                        set test_state_valid "0" 
                    }
                    cancel {
                        close_log
                        exit   
                    }    
                }
            }
            
            # Reset Radar 1 in Phy Mode
            set phy_port_check [set_relink_mode $port2 $TIMEOUT_RELINK $LINK_SPEED "Phy"] 
            if { $phy_port_check ne $RET_OK } {
                tk_messageBox -type ok -default ok -icon error -title $FATAL_ERROR -detail $SIFOS_PHY_PORT_ERR_MSG -message "Fatal Error Number: $SIFOS_PHY_PORT_ERR" 
                close_log    
                exit
            }
        }    
    }    

    puts_log "MAT3B Execution Test State: $test_state_valid"

    # ---------------------------------------------------------------------------------------------------------------------------------
    # Run Sifos Veriphy Test 

    if { $test_state_valid==1 } {

        puts_log "DEBUG: Scan Info is Valid Setting up Log File Name Test Debug Section"

        # Start SIFO Veriphy Test Validation (TODO JCM make this proc)
        global systemTime
        set systemTime [clock seconds]
        set filename_datetime [clock format $systemTime -format %Y%m%d_%H%M]
        set filename_veriphy [concat "$PVADATA_DIR/" $filename_datetime "_sifos_veriphy.rep"]
        regsub -all { } $filename_veriphy {} filename_veriphy

        # set the slot and port # (TODO JCM make this proc)
        puts_log "INFO: Set Test slots and ports: 1,1 and 1,2"
        puts_log "-------------------------------------------------------------------------"
        puts_log "INFO: Start SIFOS Veriphy Phy Test Validation ..."
        puts_log ""

        set err ""

        if {$TEST_RUN_ENABLE==1} {
        
            puts_log "DEBUG: Running Sifos Verify Test ..."

            # display the test progress dialog 
            if { $progress_bar_enable eq 0 } {
                sifos_test_progress_dialog "SIFOS Test Progress" 
                set progress_bar_enable 1
            }
            
            # start the test progress bar updates 
            set progress_value 0
            update_test_progress 

            # Block comment to remove Catch Exception Handler for DEBUG
            set veriphy_complete 0
            set test_retry 1    
            while { $veriphy_complete == 0 } {  
                if { [catch {
                # ----------------------------------------------------------        

                    if {$SIMULATE} {
                        set veriphy_results [sim_veriphy_report]
                    } else {
                        set veriphy_results [pva_veriphy $port1 $port2 $veriphy_test_speed dte all exclude file $filename_veriphy]
                    }
                    set veriphy_complete 1

                # Block comment to remove Catch Exception Handler for DEBUG
                # ----------------------------------------------------------        
                } err ] } {
                    if {$PUTS_RETRIES_ENABLE==1} {
                         puts_log "veriphy test failure: $test_retry"
                    }
                    
                    if {$test_retry > $MAX_TEST_RETRIES} {
                         puts_log "Max Retries: $MAX_TEST_RETRIES Executed: Ending test!  Not complete!"
                         return
                    } else {
                        if {$PUTS_RETRIES_ENABLE==1} {
                            puts_log "veriphy test retrying ..."
                        }   
                        incr test_retry
                    }   
                }   
            }   
            
            # ----------------------------------------------------------        
            puts_log "-------------------------------------------------------------------------"
            puts_log "INFO: SIFOS Veriphy Phy Test Reults Report ..."
            puts_log ""
            puts_log $veriphy_results
            puts_log "-------------------------------------------------------------------------"
            puts_log ""
            
            # set the slot and port # (TODO JCM make this proc)
            puts_log "DEBUG: Parsing Veriphy report results ..."
            set port1 1,1
            set port2 1,2

            # Split veriphy report results in lines 
            set veriphy_lines [split $veriphy_results "\n"]

            set line_number 0
            set parse_error_count 0
            # Parse test values and results from veriphy report 
            foreach line $veriphy_lines {
                incr line_number

                puts_log "DEBUG: Run Veriphy Result Lines"
                puts_log "DEBUG: $line_number : $line"                
                
                # parse the link test results
                if {$line_number eq 4} {
                    set radar_1_link_test_result [lindex $line 1] 
                    set radar_2_link_test_result [lindex $line 2]
                    set radar_1_link_test_result [string trim $radar_1_link_test_result] 
                    set radar_2_link_test_result [string trim $radar_2_link_test_result] 
                    

                    if { [lsearch $valid_sifos_test_results $radar_1_link_test_result]>=0 && [lsearch $valid_sifos_test_results $radar_2_link_test_result]>=0 } {    
                        puts_log "DEBUG: radar_1_link_test_result: $radar_1_link_test_result"
                        puts_log "DEBUG: radar_2_link_test_result: $radar_2_link_test_result"
                    } else {
                        puts_log ""
                        puts_log "DEBUG: ERROR Parsing Veriphy Report Line link test results!" 
                        puts_log $radar_1_link_test_result
                        puts_log $radar_2_link_test_result                        
                        puts_log ""
                        set radar_1_link_test_result "parse error line 4, item 1" 
                        set radar_2_link_test_result "parse error line 4, item 2"
                        incr parse_error_count
                    }
                }
                
                # parse the link success results
                if {$line_number eq 5} {
                    set radar_1_link_success_100 [lindex $line 3] 
                    set radar_2_link_success_100 [lindex $line 4]
                    set radar_1_link_success_100 [string trim $radar_1_link_success_100] 
                    set radar_2_link_success_100 [string trim $radar_2_link_success_100] 
                    
                    if { [lsearch $valid_sifos_test_results $radar_1_link_success_100]>=0 && [lsearch $valid_sifos_test_results $radar_2_link_success_100]>=0 } {    
                        puts_log "DEBUG: radar_1_link_success_100: $radar_1_link_success_100"
                        puts_log "DEBUG: radar_2_link_success_100: $radar_2_link_success_100"
                    } else {
                        puts_log ""
                        puts_log "DEBUG: ERROR Parsing Veriphy Report Line 5 link success!"    
                        puts_log $radar_1_link_success_100
                        puts_log $radar_2_link_success_100                        
                        puts_log ""
                        set radar_1_link_success_100 "parse error line 5, item 3" 
                        set radar_2_link_success_100 "parse error line 5, item 4"
                        incr parse_error_count
                    }
                }
                
                # parse the link stability test results
                if {$line_number eq 6} {
                    set radar_1_link_stability_100 [lindex $line 2] 
                    set radar_2_link_stability_100 [lindex $line 3]
                    set radar_1_link_stability_100 [string trim $radar_1_link_stability_100] 
                    set radar_2_link_stability_100 [string trim $radar_2_link_stability_100]                     
                    
                    if { [string is integer $radar_1_link_stability_100] && [string is integer $radar_2_link_stability_100] } {    
                        puts_log "DEBUG: radar_1_link_stability_100: $radar_1_link_stability_100"
                        puts_log "DEBUG: radar_2_link_stability_100: $radar_2_link_stability_100"
                    } else {
                        puts_log ""
                        puts_log "DEBUG: ERROR Parsing Veriphy Report Line 6 link stability!"  
                        puts_log $radar_1_link_stability_100
                        puts_log $radar_2_link_stability_100                        
                        puts_log ""
                        set radar_1_link_stability_100 "parse error line 6, item 2" 
                        set radar_2_link_stability_100 "parse error line 6, item 3"
                        incr parse_error_count
                    }
                }
                
                # parse the SNR test results
                if {$line_number eq 7} {
                    set radar_1_pair_2_SNR [lindex $line 3] 
                    set radar_2_pair_2_SNR [lindex $line 4]
                    set radar_1_pair_2_SNR [string trim $radar_1_pair_2_SNR] 
                    set radar_2_pair_2_SNR [string trim $radar_2_pair_2_SNR]                     

                    if { [isdecimal $radar_1_pair_2_SNR] && [isdecimal $radar_2_pair_2_SNR] } {    
                        puts_log "DEBUG: radar_1_pair_2_SNR: $radar_1_pair_2_SNR"
                        puts_log "DEBUG: radar_2_pair_2_SNR: $radar_2_pair_2_SNR"
                    } else {
                        puts_log ""
                        puts_log "DEBUG: ERROR Parsing Veriphy Report Line 7 SNR"   
                        puts_log $radar_1_pair_2_SNR
                        puts_log $radar_2_pair_2_SNR                        
                        puts_log ""                        
                        set radar_1_pair_2_SNR "parse error line 7, item 3" 
                        set radar_2_pair_2_SNR "parse error line 7, item 4"
                        incr parse_error_count
                    }
                }
                
                # parse the tx test results
                if {$line_number eq 9} {
                    set radar_1_tx_test_result [lindex $line 1] 
                    set radar_2_tx_test_result [lindex $line 2]
                    set radar_1_tx_test_result [string trim $radar_1_tx_test_result] 
                    set radar_2_tx_test_result [string trim $radar_2_tx_test_result]                    
                    
                    if { [lsearch $valid_sifos_test_results $radar_1_tx_test_result]>=0 && [lsearch $valid_sifos_test_results $radar_2_tx_test_result]>=0 } {    
                        puts_log "DEBUG: radar_1_tx_test_result: $radar_1_tx_test_result"
                        puts_log "DEBUG: radar_2_tx_test_result: $radar_2_tx_test_result"
                    } else {
                        puts_log ""
                        puts_log "DEBUG: ERROR Parsing Veriphy Report Line 9 Tx test results!"  
                        puts_log $radar_1_tx_test_result
                        puts_log $radar_2_tx_test_result                        
                        puts_log ""                          
                        set radar_1_tx_test_result "parse error line 9, item 1" 
                        set radar_2_tx_test_result "parse error line 9, item 2"
                        incr parse_error_count
                    }
                }
                
                # parse the Vpk-pk test results
                if {$line_number eq 10} {
                    set radar_1_pair_2_Vpk_pk [lindex $line 3] 
                    set radar_2_pair_2_Vpk_pk [lindex $line 4]
                    set radar_1_pair_2_Vpk_pk [string trim $radar_1_pair_2_Vpk_pk] 
                    set radar_2_pair_2_Vpk_pk [string trim $radar_2_pair_2_Vpk_pk]                    
                    
                    if { [isdecimal $radar_1_pair_2_Vpk_pk] && [isdecimal $radar_2_pair_2_Vpk_pk] } {
                        puts_log "DEBUG: radar_1_pair_2_Vpk_pk: $radar_1_pair_2_Vpk_pk"
                        puts_log "DEBUG: radar_2_pair_2_Vpk_pk: $radar_2_pair_2_Vpk_pk"
                   } else {
                        puts_log ""
                        puts_log "ERROR: Veriphy Report Line 10: Pair 2 Vpk-pk!"  
                        puts_log $radar_1_pair_2_Vpk_pk
                        puts_log $radar_2_pair_2_Vpk_pk                        
                        puts_log ""                        
                        set radar_1_pair_2_Vpk_pk "parse error line 10, item 3" 
                        set radar_2_pair_2_Vpk_pk "parse error line 10, item 4"
                        incr parse_error_count
                    }
                }
                
                # parse the PSD 50Khz test results
                if {$line_number eq 11} {
                    set radar_1_pair_2_PSD_50Khz [lindex $line 4] 
                    set radar_2_pair_2_PSD_50Khz [lindex $line 5]
                    set radar_1_pair_2_PSD_50Khz [string trim $radar_1_pair_2_PSD_50Khz] 
                    set radar_2_pair_2_PSD_50Khz [string trim $radar_2_pair_2_PSD_50Khz]                    


                    if { [isdecimal $radar_1_pair_2_PSD_50Khz] && [isdecimal $radar_2_pair_2_PSD_50Khz] } {
                        puts_log "DEBUG: radar_1_pair_2_PSD_50Khz: $radar_1_pair_2_PSD_50Khz"
                        puts_log "DEBUG: radar_2_pair_2_PSD_50Khz: $radar_2_pair_2_PSD_50Khz"
                    } else {
                        puts_log ""
                        puts_log "ERROR: Veriphy Report Line 11: Pair 2 PSD 50Khz!"  
                        puts_log $radar_1_pair_2_PSD_50Khz
                        puts_log $radar_2_pair_2_PSD_50Khz                        
                        puts_log ""                           
                        set radar_1_pair_2_PSD_50Khz "parse error line 11, item 4" 
                        set radar_2_pair_2_PSD_50Khz "parse error line 11, item 5"
                        incr parse_error_count
                    }
                }    
                
                # parse the PSD 62p5MHz test results
                if {$line_number eq 12} {
                    set radar_1_pair_2_PSD_62p5MHz [lindex $line 4] 
                    set radar_2_pair_2_PSD_62p5MHz [lindex $line 5]
                    set radar_1_pair_2_PSD_62p5MHz [string trim $radar_1_pair_2_PSD_62p5MHz] 
                    set radar_2_pair_2_PSD_62p5MHz [string trim $radar_2_pair_2_PSD_62p5MHz]  
                    
                    if { [isdecimal $radar_1_pair_2_PSD_62p5MHz] && [isdecimal $radar_2_pair_2_PSD_62p5MHz] } {
                        puts_log "DEBUG: radar_1_pair_2_PSD_62p5MHz: $radar_1_pair_2_PSD_62p5MHz"
                        puts_log "DEBUG: radar_2_pair_2_PSD_62p5MHz: $radar_2_pair_2_PSD_62p5MHz"
                    } else {
                        puts_log ""
                        puts_log "ERROR: Veriphy Report Line 12: Pair 2 62.5Khz" 
                        puts_log $radar_1_pair_2_PSD_62p5MHz
                        puts_log $radar_2_pair_2_PSD_62p5MHz                        
                        puts_log ""                             
                        set radar_1_pair_2_PSD_62p5MHz "parse error line 12, item 4" 
                        set radar_2_pair_2_PSD_62p5MHz "parse error line 12, item 5"
                        incr parse_error_count
                    }      
                }
                
                # parse the rx test results
                if {$line_number eq 14} {
                    set radar_1_rx_test_result [lindex $line 1] 
                    set radar_2_rx_test_result [lindex $line 2]
                    set radar_1_rx_test_result [string trim $radar_1_rx_test_result] 
                    set radar_2_rx_test_result [string trim $radar_2_rx_test_result]  
                    
                    if { [lsearch $valid_sifos_test_results $radar_1_rx_test_result]>=0 && [lsearch $valid_sifos_test_results $radar_2_rx_test_result]>=0 } {    
                        puts_log "DEBUG: radar_1_rx_test_result: $radar_1_rx_test_result"
                        puts_log "DEBUG: radar_2_rx_test_result: $radar_2_rx_test_result"
                    } else {
                        puts_log ""
                        puts_log "ERROR: Veriphy Report Line 14: Rx Test Results!"
                        puts_log $radar_1_rx_test_result
                        puts_log $radar_2_rx_test_result                        
                        puts_log ""                        
                        set radar_1_rx_test_result "parse error line 14, item 1" 
                        set radar_2_rx_test_result "parse error line 14, item 2"
                        incr parse_error_count
                    } 
                }
                
                # parse the rx integrity test results
                if {$line_number eq 15} {
                    set radar_1_rx_integrity_100 [lindex $line 3] 
                    set radar_2_rx_integrity_100 [lindex $line 4]
                    set radar_1_rx_integrity_100 [string trim $radar_1_rx_integrity_100] 
                    set radar_2_rx_integrity_100 [string trim $radar_2_rx_integrity_100]                     
                    
                    if { [string is integer $radar_1_rx_integrity_100] && [string is integer $radar_2_rx_integrity_100] } {
                        puts_log "DEBUG: radar_1_rx_integrity_100: $radar_1_rx_integrity_100"
                        puts_log "DEBUG: radar_2_rx_integrity_100: $radar_2_rx_integrity_100"
                    } else {
                        puts_log ""
                        puts_log "ERROR: Veriphy Report Line 15: Rx Integrity!" 
                        puts_log $radar_1_rx_integrity_100
                        puts_log $radar_2_rx_integrity_100                        
                        puts_log ""                         
                        set radar_1_rx_integrity_100 "parse error line 15, item 3" 
                        set radar_2_rx_integrity_100 "parse error line 15, item 4"
                        incr parse_error_count
                    } 
                }
                
                # parse the test time
                if {$line_number eq 16} {
                    set radar_1_test_time [lindex $line 3] 
                    set radar_2_test_time [lindex $line 3]
                    set radar_1_test_time [string trim $radar_1_test_time] 
                    set radar_2_test_time [string trim $radar_2_test_time]                     
                    
                    if { [string is integer $radar_1_test_time] } {    
                    
                        puts_log "DEBUG: radar_1_test_time: $radar_1_test_time"
                        puts_log "DEBUG: radar_2_test_time: $radar_2_test_time"
                    } else {
                        puts_log ""
                        puts_log "ERROR: Veriphy Report Line 16: Test time!"  
                        puts_log $radar_1_test_time
                        puts_log $radar_2_test_time                        
                        puts_log ""                          
                        set radar_1_test_time "parse error line 16, item 3" 
                        set radar_2_test_time "parse error line 16, item 3"
                        puts_log ""
                        incr parse_error_count
                    } 
                }
            }

            if { $parse_error_count ne 0 } {
                set answer [tk_messageBox -type retrycancel -default retry -icon error -title $NORMAL_ERROR -detail $VERIPHY_REPORT_PARSE_ERR_MSG -message "Fatal Error Number: $VERIPHY_REPORT_PARSE_ERR"] 
                 switch -- $answer {   
                    retry { 
                        set test_state_valid "0" 
                        return
                    }
                    cancel { 
                        close_log   
                        exit 
                    } 
                }    
            }            

            if { $test_state_valid==1 } {
                puts_log "DEBUG: Writing Test Results ... "

                # Set the radar 1 serial number and PASS/FAIL to the results 
                set radar_1_result_serial_number $radar_1_serial_number
                set radar_1_result "FAIL"
                if { $radar_1_link_test_result eq "GOOD"}  {
                    if { $radar_1_tx_test_result eq "GOOD"} {    
                        if { $radar_1_rx_test_result eq "GOOD"} {
                            set radar_1_result "PASS"
                        }   
                    }
                }

                # Set the radar 2 serial number and PASS/FAIL to the results 
                set radar_2_result_serial_number $radar_2_serial_number
                set radar_2_result "FAIL"
                if { $radar_2_link_test_result eq "GOOD"}  {
                    if { $radar_2_tx_test_result eq "GOOD"} {    
                        if { $radar_2_rx_test_result eq "GOOD"} {
                            set radar_2_result "PASS"
                        }   
                    }
                }

                puts_log "DEBUG: Check Test Log File Exists Debug Section"
                
                # write test file header (TODO JCM make this proc)
                puts_log "INFO: Writing test log ..."
                set filename "$PVADATA_DIR/sifos_production_test_log.csv"
                regsub -all { } $filename {} filename
                set file_exists_flag [file exists $filename]
                puts_log "DEBUG File Exists : $file_exists_flag"
                puts_log "DEBUG: Test Log File Open/Create Debug Section"
                
                # open a file to write data (TODO JCM make this proc)
                puts_log "INFO: Append to test log data file ..."
                set fH [open $filename "a+"]


                # if first write then write the file header 
                if { $file_exists_flag eq 0 } {
                    puts_log "DEBUG: Test Log File Write Header Section"

                    # write to csv file header
                    puts $fH "record_id, data_schema, script_rev, test_date, test_time, test_id, test_name, instrument_mfg, instrument_number, slot_number, \
            port_number, serial_number, item_number, mac_address, phy_part_number, \
            link_test_result, link_success, link_stability, pair_2_SNR, \
            tx_test_result, pair_2_vpk_pk, pair_2_PSD_50Khz, pair_2_PSD_62.5MHz, \
            rx_test_result, rx_integrity, test_time, test_result"
                }
                puts_log "DEBUG: Test Log File Write Data Section"

                # Get a record id 
                set radar_1_key [ uniqkey ]
                
                #Write test radar 1 results
                puts $fH "$radar_1_key, $UHPASS_DATA_SCHEMA, $UHPASS_SCRIPT_REV, [clock format $systemTime -format %D], [clock format $systemTime -format %H:%M:%S], \
            2002, Sifos_VeriPHY_100, Sifos, 3002-1, 1, 1, $radar_1_serial_number, $radar_1_item_number, $radar_1_mac_address, $radar_1_phy_part_number, \
            $radar_1_link_test_result, $radar_1_link_success_100, $radar_1_link_stability_100, $radar_1_pair_2_SNR, \
            $radar_1_tx_test_result, $radar_1_pair_2_Vpk_pk, $radar_1_pair_2_PSD_50Khz, $radar_1_pair_2_PSD_62p5MHz, \
            $radar_1_rx_test_result, $radar_1_rx_integrity_100, $radar_1_test_time, $radar_1_result"

                flush $fH 

                set radar_2_key [ uniqkey ]

                #write test radar 2 results
                puts $fH "$radar_2_key, $UHPASS_DATA_SCHEMA, $UHPASS_SCRIPT_REV, [clock format $systemTime -format %D], [clock format $systemTime -format %H:%M:%S], \
            2002, Sifos_VeriPHY_100, Sifos, 3002-1, 1, 2, $radar_2_serial_number, $radar_2_item_number, $radar_2_mac_address, $radar_2_phy_part_number, \
            $radar_2_link_test_result, $radar_2_link_success_100, $radar_2_link_stability_100, $radar_2_pair_2_SNR, \
            $radar_2_tx_test_result, $radar_2_pair_2_Vpk_pk, $radar_2_pair_2_PSD_50Khz, $radar_2_pair_2_PSD_62p5MHz, \
            $radar_2_rx_test_result, $radar_2_rx_integrity_100, $radar_2_test_time, $radar_2_result"

                flush $fH 
                close $fH

                puts_log "INFO: End test - $test_run_number"
                puts_log ""
            } else {
                incr test_run_number -1
            }
        }
        
        puts_log "DEBUG: Test Run End Loop"
    }   
}

# end test loop
puts_log "end script"
