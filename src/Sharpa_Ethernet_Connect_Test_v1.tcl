# Copyright Apptronik 2026
# Sharpa_Ethernet_Connect_Test_v1
# ------------------------------------------------------------------------------------------------
# Author  : Jeffrey Michalski
# Title   : Senior Robotics System Engineer
# Date    : August 6, 2026
# Version : 1.0
# ------------------------------------------------------------------------------------------------
# Description : Console (no GUI) actuator Ethernet test for the Sifos PVA-3002.
#               Phase 1 : 25 consecutive auto-negotiated links on Test Port 1, recording link
#                         speed, link time (ms), and success/failure per link.
#                         Report : <test_name>_<time_date>_link_report.csv
#                         (header row + single data row : speed, polarity, master/slave,
#                          25 link times, average link time)
#               Phase 2 : Tight loop measuring Rx power per pair (4 pairs on a 1000BaseT link),
#                         one CSV row per measurement, flushed after every row.
#                         Report : <test_name>_<time_date>_signal_report.csv
#                         Loop runs until the script is terminated with Ctrl-C.
#
# Run (from the Sifos PowerShell TCL shell):
#   source /home/apptronik/Sifos/AESCANS/src/Sharpa_Ethernet_Connect_Test_v1.tcl
# ------------------------------------------------------------------------------------------------

# ================================================================================================
# Script parameters
# ================================================================================================

# Script identification
set SCRIPT_AUTHOR   "Jeffrey Michalski"
set SCRIPT_TITLE    "Senior Robotics System Engineer"
set SCRIPT_DATE     "August 6, 2026"
set SCRIPT_VERSION  "1.0"


# 1 = no instrument required; prompts run normally, link/power results are simulated
set SIMULATE            0

# Sifos PVA-3002 instrument IP address (script forces connection to this at startup)
set INSTRUMENT_IP       192.168.221.105

# Sifos Test Port 1 (slot,port)
set TEST_PORT           1,1

# Number of consecutive auto-negotiated links to perform in the link test
set NUM_LINKS           25

# Per-link timeout waiting for LINKED state (seconds)
set LINK_TIMEOUT_SEC    10

# Poll interval while waiting for link (milliseconds)
set LINK_POLL_MS        100

# Dwell between link cycles (milliseconds)
set LINK_DWELL_MS       500

# SNR measurement averaging (1-64 raw measurements per coefficient).
# Instrument default is 10; 1 is fastest with noisier single readings.
set SNR_AVG             1

# Echo measurement averaging (1-64 raw measurements per coefficient).
# Instrument default is 10; 1 is ~10x faster per pair with noisier single readings -
# appropriate here since the measurement loop itself provides averaging.
set ECHO_AVG            1

# Measure Echo only every Nth loop pass (1 = every pass). SNR/RxPwr run every pass.
set ECHO_EVERY_N        1

# PSD measurement frequency (MHz). PSD sweeps return 33 freq/amplitude points across the
# configured start/stop range; the script reports the amplitude at the point closest to
# PSD_FREQ_MHZ.
set PSD_FREQ_MHZ        50

# PSD sweep range (MHz)
set PSD_START_MHZ       1
set PSD_STOP_MHZ        100

# PSD measurement averaging. NOTE: PSD valid range is 8-64 (unlike SNR/Echo 1-64);
# 8 is the fastest legal setting.
set PSD_AVG             8

# Delay after the SNR measurements, before the Rx power measurement (milliseconds)
set SNR_TO_PWR_DELAY_MS  250

# Delay after the Rx power measurement, at the end of each loop pass (milliseconds)
set PWR_END_DELAY_MS     250

# Additional delay between loop passes (milliseconds, 0 = none)
set SIGNAL_LOOP_DELAY_MS 0

# Output directory for CSV reports ("" = current working directory)
# Directory is created automatically at startup if it does not exist.
set REPORT_DIR          "/home/apptronik/Sifos/AESCANS/pvadata"

# ================================================================================================
# Helpers
# ================================================================================================

proc msleep { ms } {
    after $ms
}

proc timestamp_file {} {
    # For filenames : e.g. 2026-08-06_17-52-30
    return [clock format [clock seconds] -format "%Y-%m-%d_%H-%M-%S"]
}

proc timestamp_row {} {
    # For CSV rows : e.g. 2026-08-06 17:52:30
    return [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"]
}

proc prompt { msg } {
    puts -nonewline stdout $msg
    flush stdout
    return [string trim [gets stdin]]
}

proc prompt_enter { msg } {
    puts -nonewline stdout $msg
    flush stdout
    gets stdin
}

# Extract all numeric tokens (handles negative / decimal) from an instrument result string
proc numeric_tokens { s } {
    set out {}
    foreach tok [regexp -all -inline {\-?\d+\.?\d*} $s] {
        lappend out $tok
    }
    return $out
}

# Measure SNR on a single pair. pva_snr configures + measures in one call;
# returns READY + pairNo + Link_Speed + SNR(dB). We take the last numeric token as SNR.
# IMPORTANT: the pva_snr link 100|1000 configuration is RETAINED in the test port. It must
# match the present link speed or the measurement can force a renegotiation and drop a
# 1000BaseT link down to 100BaseTx. Caller passes the current speed.
# At 100BaseTx only pairs 2 and 3 carry signal - other pairs return NA without touching
# the instrument.
proc phy_snr_pair { port pairNo speed } {
    global SIMULATE SNR_AVG
    if {$SIMULATE} { return [format "%.1f" [expr {33.0 + rand()*3.0}]] }
    if {$speed == 100 && $pairNo != 2 && $pairNo != 3} { return NA }
    if {$speed != 100 && $speed != 1000} { return NA }
    if {[catch {pva_snr $port pair $pairNo link $speed avg $SNR_AVG stat} raw]} { return NA }
    set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
    if {[llength $vals] == 0} { return NA }
    return [lindex $vals end]
}

# Measure bulk Echo response (Return Loss, dB) on a single pair.
# NOTE: pva_echo requires 1000BaseT and prior Echo Response calibration data for the port.
# The pair config is retained in the port; measure per pair like SNR.
proc phy_echo_pair { port pairNo speed } {
    global SIMULATE ECHO_AVG
    if {$SIMULATE} { return [format "%.1f" [expr {-22.0 + rand()*6.0}]] }
    if {$speed != 1000} { return NA }
    if {[catch {pva_echo $port pair $pairNo avg $ECHO_AVG stat} raw]} { return NA }
    set vals [regexp -all -inline {\-?\d+\.?\d*} $raw]
    if {[llength $vals] == 0} { return NA }
    return [lindex $vals end]
}

# Measure PSD (Power Spectral Distortion, dB) on a single pair at PSD_FREQ_MHZ.
# pva_psd returns 33 frequency/amplitude points over the configured range; we configure a
# single-frequency range (start = stop = PSD_FREQ_MHZ) and return the amplitude at the point
# closest to the target frequency. Requires prior PSD calibration data for the port/speed.
set PSD_DIAG_SHOWN 0
proc phy_psd_pair { port pairNo speed } {
    global SIMULATE PSD_FREQ_MHZ PSD_START_MHZ PSD_STOP_MHZ PSD_AVG PSD_DIAG_SHOWN
    if {$SIMULATE} { return [format "%.1f" [expr {-3.0 + rand()*2.0}]] }
    if {$speed == 100 && $pairNo != 2 && $pairNo != 3} { return NA }
    if {$speed != 100 && $speed != 1000} { return NA }
    if {[catch {pva_psd $port pair $pairNo link $speed start $PSD_START_MHZ stop $PSD_STOP_MHZ avg $PSD_AVG stat} raw]} {
        if {!$PSD_DIAG_SHOWN} {
            set PSD_DIAG_SHOWN 1
            puts ""
            puts "PSD DIAG: pva_psd command ERROR on pair $pairNo :"
            puts "PSD DIAG: $raw"
            puts ""
        }
        return NA
    }
    # reply format:
    #   Slot,Port 1,1
    #     Status: READY
    #     Pair: 1
    #     PSD: {f1 a1 f2 a2 ... f33 a33}
    # anchor on the PSD: {...} block so leading slot/pair numbers are not parsed as data
    if {![regexp {PSD:\s*\{([^\}]*)\}} $raw -> psd_block]} {
        if {!$PSD_DIAG_SHOWN} {
            set PSD_DIAG_SHOWN 1
            puts ""
            puts "PSD DIAG: no PSD data block in reply on pair $pairNo. Raw reply :"
            puts "PSD DIAG: $raw"
            puts ""
        }
        return NA
    }
    # freq/amplitude pairs - find amplitude at freq closest to target
    set best_amp NA
    set best_diff 1e9
    foreach {f a} $psd_block {
        if {$a eq ""} { break }
        set diff [expr {abs($f - $PSD_FREQ_MHZ)}]
        if {$diff < $best_diff} { set best_diff $diff ; set best_amp $a }
    }
    return $best_amp
}

# Parse the multi-line pva_rx_pwr output, e.g.:
#   Slot,Port 1,1
#     Status: LINKED
#     Rx_Power_1: -1.5 dB
#     ...
#     Rx_Power_Avg: -1.2 dB
# Returns dict: status p1 p2 p3 p4 avg  (values NA when absent)
proc parse_rx_power { raw } {
    set d [dict create status UNKNOWN p1 NA p2 NA p3 NA p4 NA avg NA]
    if {[regexp {Status:\s*(\S+)} $raw -> st]} { dict set d status $st }
    foreach {key pat} {p1 Rx_Power_1 p2 Rx_Power_2 p3 Rx_Power_3 p4 Rx_Power_4 avg Rx_Power_Avg} {
        if {[regexp "${pat}:\\s*(-?\\d+\\.?\\d*)" $raw -> v]} { dict set d $key $v }
    }
    # single-pair 100BaseTx form: Rx_Power_<n>: value with no Avg
    if {[dict get $d avg] eq "NA"} {
        set vals {}
        foreach k {p1 p2 p3 p4} { if {[dict get $d $k] ne "NA"} { lappend vals [dict get $d $k] } }
        if {[llength $vals] == 1} { dict set d avg [lindex $vals 0] }
    }
    return $d
}

# ================================================================================================
# Instrument wrappers (SIMULATE-aware)
# ================================================================================================

# Restore Test PHY to full auto-negotiation.
# pva_reset is not supported on all hardware (PSA blade firmware rejects it) -
# fall back to pva_speed auto, which also restores auto-negotiation.
proc phy_reset { port } {
    global SIMULATE
    if {$SIMULATE} { return "READY" }
    if {![catch {pva_reset $port} rslt] && [string first "Not Supported" $rslt] < 0} {
        return $rslt
    }
    if {![catch {pva_speed $port auto} rslt]} {
        return $rslt
    }
    puts "WARNING: could not restore auto-negotiation ($rslt) - continuing with current PHY config"
    return "SKIPPED"
}

# Fire a re-link using current (auto-negotiation) configuration
proc phy_relink { port } {
    global SIMULATE
    if {$SIMULATE} { msleep [expr {int(rand()*300)+150}] ; return "LINKED" }
    return [pva_relink $port]
}

# Query link monitor status : returns raw result string
#   Fields include: LINKED|UNLINKED, speed 10|100|1000, MDI|MDI-X, FULL|HALF, MASTER|SLAVE
proc phy_link_stat { port } {
    global SIMULATE
    if {$SIMULATE} { return "READY LINKED 1000 MDI FULL MASTER 1 1 1 NOT_SWAPPED OFF" }
    return [pva_link_mon $port stat]
}

# Measure Rx power. Returns raw result string.
#   1000BaseT : LINKED + power on 4 pairs + average
#   100BaseTx : LINKED + power on single Rx pair
proc phy_rx_power { port } {
    global SIMULATE
    if {$SIMULATE} {
        set p1 [format "%.2f" [expr {-1.0 + rand()*0.6}]]
        set p2 [format "%.2f" [expr {-1.0 + rand()*0.6}]]
        set p3 [format "%.2f" [expr {-1.0 + rand()*0.6}]]
        set p4 [format "%.2f" [expr {-1.0 + rand()*0.6}]]
        set av [format "%.2f" [expr {($p1+$p2+$p3+$p4)/4.0}]]
        return "Slot,Port 1,1\n  Status: LINKED\n  Rx_Power_1: $p1 dB\n  Rx_Power_2: $p2 dB\n  Rx_Power_3: $p3 dB\n  Rx_Power_4: $p4 dB\n  Rx_Power_Avg: $av dB"
    }
    return [pva_rx_pwr $port stat]
}

# Parse link monitor result string into a dict: state speed polarity duplex gig_mode
proc parse_link_stat { raw } {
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

# ================================================================================================
# Phase 1 : Link Test
# ================================================================================================
proc run_link_test { test_name test_start } {
    global TEST_PORT NUM_LINKS LINK_TIMEOUT_SEC LINK_POLL_MS LINK_DWELL_MS REPORT_DIR

    puts ""
    puts "=== Link Test : $NUM_LINKS consecutive auto-negotiated links on port $TEST_PORT ==="
    puts ""

    # full auto-negotiation
    phy_reset $TEST_PORT

    set link_times   {}
    set link_speeds  {}
    set pass_count   0
    set fail_count   0
    set last_stat    ""

    for {set i 1} {$i <= $NUM_LINKS} {incr i} {
        set t0 [clock milliseconds]
        phy_relink $TEST_PORT

        # poll for LINKED
        set linked 0
        set deadline [expr {$t0 + ($LINK_TIMEOUT_SEC * 1000)}]
        while {[clock milliseconds] < $deadline} {
            set raw [phy_link_stat $TEST_PORT]
            set st  [parse_link_stat $raw]
            if {[dict get $st state] eq "LINKED"} {
                set linked 1
                set last_stat $st
                break
            }
            msleep $LINK_POLL_MS
        }
        set t1 [clock milliseconds]
        set elapsed [expr {$t1 - $t0}]

        if {$linked} {
            incr pass_count
            lappend link_times $elapsed
            lappend link_speeds [dict get $last_stat speed]
            puts [format "Link %2d/%d : PASS  speed=%-4s  time=%5d ms" \
                $i $NUM_LINKS [dict get $last_stat speed] $elapsed]
        } else {
            incr fail_count
            lappend link_times "FAIL"
            lappend link_speeds "FAIL"
            puts [format "Link %2d/%d : FAIL  (no link within %d s)" $i $NUM_LINKS $LINK_TIMEOUT_SEC]
        }
        msleep $LINK_DWELL_MS
    }

    # average over successful links
    set sum 0 ; set n 0
    foreach t $link_times {
        if {$t ne "FAIL"} { set sum [expr {$sum + $t}] ; incr n }
    }
    if {$n > 0} {
        set avg [format "%.1f" [expr {double($sum) / $n}]]
    } else {
        set avg "NA"
    }

    # link test end date-time
    set link_test_stop [timestamp_row]

    if {$last_stat eq ""} {
        set speed NA ; set polarity NA ; set gig_mode NA
    } else {
        set speed    [dict get $last_stat speed]
        set polarity [dict get $last_stat polarity]
        set gig_mode [dict get $last_stat gig_mode]
    }

    puts ""
    puts "Link Test complete : $pass_count PASS / $fail_count FAIL   avg link time: $avg ms"

    # ---- CSV report : header + single data row ----
    set fname "${test_name}_[timestamp_file]_link_report.csv"
    if {$REPORT_DIR ne ""} { set fname [file join $REPORT_DIR $fname] }

    set hdr [list test_name link_test_start link_test_stop link_speed polarity gig_mode links_attempted links_passed links_failed]
    for {set i 1} {$i <= $NUM_LINKS} {incr i} { lappend hdr "link_speed_${i}" }
    for {set i 1} {$i <= $NUM_LINKS} {incr i} { lappend hdr "link_time_${i}_ms" }
    lappend hdr avg_link_time_ms

    set row [list $test_name $test_start $link_test_stop $speed $polarity $gig_mode $NUM_LINKS $pass_count $fail_count]
    foreach s $link_speeds { lappend row $s }
    foreach t $link_times { lappend row $t }
    lappend row $avg

    set fh [open $fname w]
    puts $fh [join $hdr ","]
    puts $fh [join $row ","]
    close $fh
    puts "Link report written : $fname"
    puts ""

    return [list $pass_count $fail_count]
}

# ================================================================================================
# Non-blocking single-key input (press S to stop the signal loop)
# ================================================================================================
set TTY_SAVED ""

proc key_input_start {} {
    global TTY_SAVED
    # raw, no-echo, non-blocking single-char reads
    if {![catch {exec stty -g <@stdin} saved]} {
        set TTY_SAVED $saved
        catch {exec stty -icanon -echo min 0 time 0 <@stdin}
        fconfigure stdin -blocking 0
        return 1
    }
    # fallback : line-based non-blocking (requires S + Enter)
    fconfigure stdin -blocking 0
    return 0
}

proc key_input_stop {} {
    global TTY_SAVED
    fconfigure stdin -blocking 1
    if {$TTY_SAVED ne ""} { catch {exec stty $TTY_SAVED <@stdin} }
}

proc stop_key_pressed {} {
    set c [read stdin 1]
    return [expr {$c eq "S" || $c eq "s"}]
}

# Sleep in 50 ms slices, polling for the stop key. Returns 1 if S was pressed.
proc msleep_check_stop { ms } {
    set remaining $ms
    while {$remaining > 0} {
        set slice [expr {$remaining > 50 ? 50 : $remaining}]
        after $slice
        set remaining [expr {$remaining - $slice}]
        if {[stop_key_pressed]} { return 1 }
    }
    return 0
}

# ================================================================================================
# Phase 2 : Signal Test (Rx power loop, press S to stop)
# ================================================================================================
proc run_signal_test { test_name } {
    global TEST_PORT SIGNAL_LOOP_DELAY_MS SNR_TO_PWR_DELAY_MS PWR_END_DELAY_MS ECHO_EVERY_N PSD_FREQ_MHZ REPORT_DIR

    puts ""
    puts "=== Signal Test : Rx power loop on port $TEST_PORT ==="
    puts ""
    puts ">>> Press S to stop the test and clean up the instrument connection <<<"
    puts ""

    set fname "${test_name}_[timestamp_file]_signal_report.csv"
    if {$REPORT_DIR ne ""} { set fname [file join $REPORT_DIR $fname] }

    set fh [open $fname w]
    set psd_hdr {}
    for {set i 1} {$i <= 4} {incr i} { lappend psd_hdr "psd_${PSD_FREQ_MHZ}MHz_pair${i}_dB" }
    puts $fh [join [concat [list test_name time_date snr_1_dB snr_2_dB snr_3_dB snr_4_dB echo_1_dB echo_2_dB echo_3_dB echo_4_dB] $psd_hdr [list rx_pwr_1_dB rx_pwr_2_dB rx_pwr_3_dB rx_pwr_4_dB]] ","]
    flush $fh
    puts "Signal report : $fname"
    puts ""

    set row_count 0
    set raw_keys [key_input_start]

    # console table header
    set fmt "%-19s  %5s  %6s  %6s  %6s  %6s  %6s  %6s  %6s  %6s  %6s  %6s  %6s  %6s  %7s  %7s  %7s  %7s"
    puts [format $fmt "Time" "Tst#" "SNR1" "SNR2" "SNR3" "SNR4" "Echo1" "Echo2" "Echo3" "Echo4" "PSD1" "PSD2" "PSD3" "PSD4" "RxPwr1" "RxPwr2" "RxPwr3" "RxPwr4"]
    puts [string repeat - 162]

    while {1} {
        if {[stop_key_pressed]} { break }

        # current link state and negotiated speed - SNR link config must match it
        set lst   [parse_link_stat [phy_link_stat $TEST_PORT]]
        set speed [dict get $lst speed]

        if {[dict get $lst state] ne "LINKED"} {
            puts $fh [join [list $test_name [timestamp_row] NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK] ","]
            flush $fh
            puts [format $fmt [timestamp_row] "-" NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK NO_LINK]
            if {[msleep_check_stop 1000]} { break }
            continue
        }

        # ---- 1. SNR per pair (stop-key checked between measurements) ----
        set s1 [phy_snr_pair $TEST_PORT 1 $speed]
        if {[stop_key_pressed]} { break }
        set s2 [phy_snr_pair $TEST_PORT 2 $speed]
        if {[stop_key_pressed]} { break }
        set s3 [phy_snr_pair $TEST_PORT 3 $speed]
        if {[stop_key_pressed]} { break }
        set s4 [phy_snr_pair $TEST_PORT 4 $speed]
        if {[stop_key_pressed]} { break }

        # ---- 1b. Echo (Return Loss) per pair - 1000BaseT only, every Nth pass ----
        if {$ECHO_EVERY_N <= 1 || ($row_count % $ECHO_EVERY_N) == 0} {
            set e1 [phy_echo_pair $TEST_PORT 1 $speed]
            if {[stop_key_pressed]} { break }
            set e2 [phy_echo_pair $TEST_PORT 2 $speed]
            if {[stop_key_pressed]} { break }
            set e3 [phy_echo_pair $TEST_PORT 3 $speed]
            if {[stop_key_pressed]} { break }
            set e4 [phy_echo_pair $TEST_PORT 4 $speed]
            if {[stop_key_pressed]} { break }
        } else {
            set e1 "" ; set e2 "" ; set e3 "" ; set e4 ""
        }

        # ---- 1c. PSD per pair at PSD_FREQ_MHZ ----
        set d1 [phy_psd_pair $TEST_PORT 1 $speed]
        if {[stop_key_pressed]} { break }
        set d2 [phy_psd_pair $TEST_PORT 2 $speed]
        if {[stop_key_pressed]} { break }
        set d3 [phy_psd_pair $TEST_PORT 3 $speed]
        if {[stop_key_pressed]} { break }
        set d4 [phy_psd_pair $TEST_PORT 4 $speed]
        if {[stop_key_pressed]} { break }

        # ---- 2. delay after SNR/Echo/PSD, before Rx power (stop-key aware) ----
        if {$SNR_TO_PWR_DELAY_MS > 0 && [msleep_check_stop $SNR_TO_PWR_DELAY_MS]} { break }

        # ---- 3. Rx power ----
        set m [parse_rx_power [phy_rx_power $TEST_PORT]]
        set p1 [dict get $m p1] ; set p2 [dict get $m p2]
        set p3 [dict get $m p3] ; set p4 [dict get $m p4]

        # ---- 4. delay after Rx power (stop-key aware) ----
        if {$PWR_END_DELAY_MS > 0 && [msleep_check_stop $PWR_END_DELAY_MS]} { break }

        puts $fh [join [list $test_name [timestamp_row] $s1 $s2 $s3 $s4 $e1 $e2 $e3 $e4 $d1 $d2 $d3 $d4 $p1 $p2 $p3 $p4] ","]
        # commit row to file
        flush $fh

        incr row_count
        puts [format $fmt [timestamp_row] $row_count $s1 $s2 $s3 $s4 $e1 $e2 $e3 $e4 $d1 $d2 $d3 $d4 $p1 $p2 $p3 $p4]

        if {$SIGNAL_LOOP_DELAY_MS > 0} { msleep $SIGNAL_LOOP_DELAY_MS }
    }

    # ---- S pressed : clean shutdown ----
    key_input_stop
    close $fh
    puts ""
    puts "Signal test stopped by user after $row_count measurements."

    # leave the instrument in a good state for the next source of this script:
    # restore Test PHY to auto-negotiation defaults (phy_reset has firmware fallbacks)
    phy_reset $TEST_PORT
    puts "Instrument port $TEST_PORT restored to auto-negotiation."
    puts "Signal report : $fname"
    puts "Done."
}

# ================================================================================================
# Main
# ================================================================================================
# clear the console (ANSI: clear screen + home cursor; works in the Sifos shell terminal)
puts -nonewline "\033\[2J\033\[H"
flush stdout

puts "------------------------------------------------------------------"
puts " Sharpa Sifos Ethernet Connect Test v1  (PVA-3002, port $TEST_PORT)"
puts ""
puts " Author  : $SCRIPT_AUTHOR"
puts " Title   : $SCRIPT_TITLE"
puts " Date    : $SCRIPT_DATE"
puts " Version : $SCRIPT_VERSION"
if {$SIMULATE} { puts "" ; puts " *** SIMULATE MODE - no instrument required ***" }
puts "------------------------------------------------------------------"
puts ""

# ------------------------------------------------------------------------------------------------
# Instrument connection guard : bind the shell to the PVA-3002 and force demo mode OFF.
# Prevents runs against the PSA-DEMO emulator (symptom: every pva_* command returns
# "Command Not Supported by PSA Test Blades!").
# ------------------------------------------------------------------------------------------------
if {!$SIMULATE} {
    # 1. demo mode OFF first (dropping demo discards any prior connection)
    catch {pva_demo OFF}

    # 2. connect to the instrument (psa and pva are aliases; use psa per firmware banner)
    if {[catch {psa $INSTRUMENT_IP} err]} {
        puts "FATAL: could not connect to instrument at $INSTRUMENT_IP : $err"
        return
    }

    # 3. verify with a live probe - a demo/unconnected shell answers "Not Supported"
    set probe ""
    catch {set probe [pva_link_mon $TEST_PORT stat]}
    if {[string first "Not Supported" $probe] >= 0 || $probe eq ""} {
        puts "FATAL: shell is not connected to a live PVA instrument."
        puts "       Probe result : $probe"
        puts "       Fix manually : psa $INSTRUMENT_IP   then   pva_demo OFF   then re-source."
        return
    }
    puts "Instrument : PVA-3002 @ $INSTRUMENT_IP (live, probe OK)"
    puts ""
}

# Ensure report directory exists
if {$REPORT_DIR ne "" && ![file isdirectory $REPORT_DIR]} {
    file mkdir $REPORT_DIR
    puts "Created report directory : $REPORT_DIR"
}
puts "CSV reports will be written to : [expr {$REPORT_DIR ne "" ? $REPORT_DIR : [pwd]}]"
puts ""

# 1. Prompt user to connect the test cable
prompt_enter "Connect the test cable to Sifos Test Port 1, then press Enter ... "

# 2/3. Test name, must not be blank
set test_name ""
while {$test_name eq ""} {
    set test_name [prompt "Enter a test name : "]
    if {$test_name eq ""} {
        puts "Test name must not be blank."
    }
}
# sanitize for filenames (spaces -> _, strip path-hostile chars)
regsub -all {[ \t]+} $test_name "_" test_name
regsub -all {[^A-Za-z0-9_\-\.]} $test_name "" test_name

# 4. Store test start time/date
set test_start [timestamp_row]
puts "Test name  : $test_name"
puts "Test start : $test_start"
puts ""

# 5. Prompt to begin link testing
prompt_enter "Press Enter to begin Link Testing ... "

# 6-9. Link test + CSV report
run_link_test $test_name $test_start

# 10. Prompt to launch signal test
prompt_enter "Press Enter to launch the Signal (Rx power) Test ... "

# 11-15. Rx power loop, one flushed CSV row per measurement, Ctrl-C to terminate
run_signal_test $test_name
