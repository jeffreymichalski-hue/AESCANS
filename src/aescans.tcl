# Copyright Apptronik 2026 (derived from Uhnder UhPASS v0.34-RC1, Copyright Uhnder 2021)
# AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan
# Apptronik Apollo 2 EtherCAT Physical Layer Test Automation
# ------------------------------------------------------------------------------------------------
# Description: Sifos Automation script to run Veriphy Test and to perform signal measurements on DUT Phy:
#              Rx power, Skew, SNR, Echo (line loss) Xtalk, PSD
#              Results output to .csv formatted text file for Excel import 
#              This script include TK dialog for meta data form entry 
#              This Script performs Veriphy Test on 2 units simultaneously
#
#
# Tested on:   Windows 10
# Built on:    Sifos Wish Power Shell 5.2 
# Launguage:   TCL 8.6                  
# Orignal    Ver 0.11 JCM 3/3/2021
# Modified     Ver 0.28-RC1 JCM Production Test Veriphy Dual Unit (no signal tests) with verification and execution logging  
#------------------------------------------------------------------------------------------------

puts "Running AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan"

# -----------------------------------------------------------------------------------------------
# Load Tk for the GUI. The Sifos PowerShell TCL shell is tclsh-based and does not preload Tk
# (the original UhPASS script ran under Sifos Wish, which does). ttk is used by the progress bar.
# -----------------------------------------------------------------------------------------------
if { [catch {package require Tk} tk_err] } {
    puts "FATAL: Unable to load Tk package required for the AESCANS GUI: $tk_err"
    puts "       Verify Tk is installed for this TCL (e.g. apt install tk8.6) and try again."
    exit
}
catch {package require Ttk}
# hide the default root window; AESCANS uses its own toplevels
catch {wm withdraw .}

global DEBUG_LOG_FILE_ENABLE
set DEBUG_LOG_FILE_ENABLE 0 
global PVADATA_DIR
set PVADATA_DIR /home/apptronik/Sifos/AESCANS/pvadata
global PVASCRIPTS_DIR
set PVASCRIPTS_DIR home/apptronik/Sifos/AESCANS/src
global AESCANS_IMAGES_DIR
set AESCANS_IMAGES_DIR /home/apptronik/Sifos/AESCANS/images

# SIMULATE: 1 = no DUTs; prefill fields, skip pings/relink, fake VeriPHY.
#           0 = real hardware run.
global SIMULATE
set SIMULATE 1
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
        puts $log_str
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
set AESCANS_SCRIPT_REV 0.1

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

# Selected DUT type (set by aescans_dut_select_dialog)
global aescans_dut_type
set aescans_dut_type ""

# DUT identity collected on the context-sensitive STEP 2 pages
global aescans_part_number
set aescans_part_number ""
global aescans_serial_number
set aescans_serial_number ""
global aescans_cable_type
set aescans_cable_type ""
global aescans_cable_id
set aescans_cable_id ""
global aescans_cable_number
set aescans_cable_number ""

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
puts_log "DEBUG: aescans_dut_select_dialog{...} procedure"
# -----------------------------------------------------------------------------------------------
# Name : aescans_dut_select_dialog
# Description : AESCANS entry page. Presents the AESCANS (Apptronik EtherCAT Sifos Cable And Network Scan) title page with
#               Apptronik / Sifos branding, the Apollo A2 robot, the PVA-3002 instrument, and a
#               Device Under Test (DUT) type selection. The Next button advances to the DUT
#               scan/info page.
#               Images expected in: $AESCANS_IMAGES_DIR/
#                   apptronik_logo.png, sifos_logo.png, apollo_a2.png, pva3002.png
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
    label $w.dut_prompt -text "STEP 1. Select Network Phy Test Type" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.sfont1

    radiobutton $w.rb1 -text $DUT_TYPE_BOARD  -variable aescans_dut_type -value $DUT_TYPE_BOARD  -bg gray94 -font w.sfont2
    radiobutton $w.rb2 -text $DUT_TYPE_CABLE  -variable aescans_dut_type -value $DUT_TYPE_CABLE  -bg gray94 -font w.sfont2
    radiobutton $w.rb3 -text $DUT_TYPE_CUSTOM -variable aescans_dut_type -value $DUT_TYPE_CUSTOM -bg gray94 -font w.sfont2

    # default selection
    set aescans_dut_type $DUT_TYPE_BOARD

    label $w.spacer2 -text " " -bg gray94 -height 1 -font w.sfont3

    # ---- footer : script rev + Next button at the bottom ----
    label  $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.sfont3
    button $w.exit -text "Exit" -command {set aescans_next -1} -height 1 -width 7 -font w.sfont2
    button $w.next -text "Next  >" -command {set aescans_next 1} -height 1 -width 9 -font w.sfont2

    # ---- layout ----
    grid $w.f0 -row 0 -column 0 -rowspan 12 -columnspan 4 -sticky news

    grid $w.banner_apptronik -row 0 -column 0 -rowspan 2 -padx 12 -pady 10 -sticky w
    grid $w.banner_title_1   -row 0 -column 1 -columnspan 3 -pady 4 -sticky s
    grid $w.banner_title_2   -row 1 -column 1 -columnspan 3 -sticky n

    grid $w.spacer0 -row 2 -column 0 -columnspan 4 -sticky news

    grid $w.pic_apollo     -row 3 -column 0 -columnspan 2 -rowspan 2 -padx 20
    grid $w.banner_sifos   -row 3 -column 2 -columnspan 2 -padx 20 -pady 2 -sticky n
    grid $w.pic_pva        -row 4 -column 2 -columnspan 2 -padx 20 -sticky n

    grid $w.spacer1 -row 5 -column 0 -columnspan 4 -sticky news

    grid $w.dut_prompt -row 6 -column 0 -columnspan 4 -sticky news -padx 16
    grid $w.rb1 -row 7 -column 0 -columnspan 4
    grid $w.rb2 -row 8 -column 0 -columnspan 4
    grid $w.rb3 -row 9 -column 0 -columnspan 4

    grid $w.spacer2 -row 10 -column 0 -columnspan 4 -sticky news

    grid $w.rev  -row 11 -column 0 -padx 12 -pady 12 -sticky sw
    grid $w.exit -row 11 -column 1 -padx 4 -pady 12 -sticky w
    grid $w.next -row 11 -column 2 -columnspan 2 -pady 12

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
proc aescans_board_validate { w } {
    global aescans_part_number aescans_serial_number
    if {[string trim $aescans_part_number] ne "" && [string trim $aescans_serial_number] ne ""} {
        $w.next configure -state normal
    } else {
        $w.next configure -state disabled
    }
}

proc aescans_board_scan_parse { w } {
    global aescans_board_scan aescans_part_number aescans_serial_number
    set scan [string trim $aescans_board_scan]
    if {$scan eq ""} { return }
    # split on first separator: comma / semicolon / whitespace
    if {[regexp {^([^,;\s]+)[,;\s]+(.+)$} $scan -> pn sn]} {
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
    wm geometry $w "780x760+50+20"
    wm title $w "AESCANS - System Board Test Info"

    catch {font delete w.bfont1}; font create w.bfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.bfont2}; font create w.bfont2 -family Verdana -size 12
    catch {font delete w.bfont3}; font create w.bfont3 -family Verdana -size 9

    # images : boards photo (top), scanner + 2D barcode (scan row); missing files degrade to blanks
    foreach {img fname sub} {w.bimg0 apollo_a2_boards.png 3 w.bimg1 scanner.png 2 w.bimg2 barcode_2d.png 2} {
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

    label $w.hdr -text "STEP 2. System Board Info" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.bfont1

    # boards photo at top of page
    label $w.boards_pic -image w.bimg0 -bg gray94

    # scan row : scanner + barcode pictures with the scan input beside them
    label $w.scan_img -image w.bimg1 -bg gray94
    label $w.bc_img   -image w.bimg2 -bg gray94
    entry $w.scan_ent -textvar aescans_board_scan -bg lightyellow -relief sunken -borderwidth 2 -font w.bfont2 -width 28
    label $w.scan_hint -text "Scan the 2D barcode (populates the fields below) - or type them by hand" -bg gray94 -font w.bfont3

    label $w.pn_lbl -text "Part Number :"   -bg gray94 -anchor e -font w.bfont2
    entry $w.pn_ent -textvar aescans_part_number -bg white -relief sunken -borderwidth 2 -font w.bfont2 -width 36
    label $w.sn_lbl -text "Serial Number :" -bg gray94 -anchor e -font w.bfont2
    entry $w.sn_ent -textvar aescans_serial_number -bg white -relief sunken -borderwidth 2 -font w.bfont2 -width 36

    label  $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.bfont3
    button $w.exit -text "Exit"    -command {set aescans_next -1} -height 1 -width 7 -font w.bfont2
    button $w.back -text "< Back"  -command {set aescans_next 2}  -height 1 -width 8 -font w.bfont2
    button $w.next -text "Next  >" -command {set aescans_next 1}  -height 1 -width 9 -font w.bfont2 -state disabled

    grid $w.f0 -row 0 -column 0 -rowspan 10 -columnspan 3 -sticky news

    grid $w.hdr        -row 0 -column 0 -columnspan 3 -sticky news -padx 12 -pady 8
    grid $w.boards_pic -row 1 -column 0 -columnspan 3 -pady 4

    grid $w.scan_img   -row 2 -column 0 -padx 8 -pady 6 -sticky e
    grid $w.bc_img     -row 2 -column 1 -padx 4 -pady 6 -sticky w
    grid $w.scan_ent   -row 2 -column 2 -sticky w -padx 4
    grid $w.scan_hint  -row 3 -column 0 -columnspan 3

    grid $w.pn_lbl    -row 4 -column 0 -sticky e -padx 8 -pady 8
    grid $w.pn_ent    -row 4 -column 1 -columnspan 2 -sticky w -pady 8
    grid $w.sn_lbl    -row 5 -column 0 -sticky e -padx 8 -pady 8
    grid $w.sn_ent    -row 5 -column 1 -columnspan 2 -sticky w -pady 8

    grid $w.back -row 8 -column 0 -pady 12
    grid $w.exit -row 8 -column 1 -pady 12
    grid $w.next -row 8 -column 2 -pady 12
    grid $w.rev  -row 9 -column 0 -padx 12 -pady 2 -sticky sw

    grid columnconfigure $w 0 -weight 1
    grid columnconfigure $w 1 -weight 1
    grid columnconfigure $w 2 -weight 1
    grid rowconfigure $w 9 -weight 1

    # scanner sends Enter after the code
    bind $w.scan_ent <Return> [list aescans_board_scan_parse $w]
    # manual typing enables Next once both fields have content
    bind $w.pn_ent <KeyRelease> [list aescans_board_validate $w]
    bind $w.sn_ent <KeyRelease> [list aescans_board_validate $w]
    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}

    set aescans_board_scan ""
    focus -force $w.scan_ent
    aescans_board_validate $w

    set aescans_next 0
    vwait aescans_next

    font delete w.bfont1 ; font delete w.bfont2 ; font delete w.bfont3
    catch {image delete w.bimg0} ; catch {image delete w.bimg1} ; catch {image delete w.bimg2}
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
set AESCANS_CABLE_NUMBERS {
    {810-000352 810-000352 "810-000352  RCM > Splitter Arm (ECAT trunk)"}
    {810-000389 810-000389 "810-000389  Pelvis Splitter > Leg Splitter"}
    {810-000353 810-000353 "810-000353  RCM > Pelvis Splitter (ECAT trunk)"}
    {840-000044 840-000044 "840-000044  Axon MP 1135MM  Splitter Arm > arm chain"}
    {840-000041 840-000041 "840-000041  Axon MP 410MM   Splitter > R_shoulder_ie"}
    {840-000045 840-000045 "840-000045  Axon MP 150MM   arm chain hop"}
    {840-000046 840-000046 "840-000046  Axon MP 305MM   PB250 elbow hop"}
    {840-000051 840-000051 "840-000051  Axon MP 250MM   L_elbow_fe hop"}
    {840-000047 840-000047 "840-000047  Axon MP 825.5MM shank PB250 L1>L2"}
    {840-000054 840-000054 "840-000054  Axon MP 978MM   shank chain"}
    {840-000050 840-000050 "840-000050  Axon HP 622MM   leg > PB1000 hip"}
    {840-000052 840-000052 "840-000052  Axon HP 410MM   leg HP hop"}
    {840-000053 840-000053 "840-000053  Axon MP 591MM   leg chain hop"}
    {840-000055 840-000055 "840-000055  Axon HP 476MM   Leg Splitter > leg HP"}
    {840-000057 840-000057 "840-000057  Axon HP 229MM   torso RB430 hop"}
    {810-000358 810-000358 "810-000358  Wrist Ctrl > Axon LP (neck)"}
    {810-000348 810-000348 "810-000348  Wrist Ctrl > Axon LP (arm/wrist)"}
    {810-000349 810-000349 "810-000349  Splitter Arm > Wrist Controller"}
    {810-000359 810-000359 "810-000359  RCM > Wrist Controller (head)"}
    {840-000043 840-000043 "840-000043  Axon MP 480MM   Wrist Ctrl > Neck RB150"}
    {810-000324 810-000324 "810-000324  PMU > shoulder AUX (Ecat/Estop/12V)"}
    {810-000345 810-000345 "810-000345  PMU > RTC PC (J18 Ecat IN)"}
    {810-000347 810-000347 "810-000347  Network switch > RCM internal"}
    {810-000364 810-000364 "810-000364  Wrist Ctrl > Psyonic hand (pwr/data)"}
    {810-000344 810-000344 "810-000344  RTC PC > network switch (Ethernet)"}
}

proc aescans_cable_gen_id {} {
    global aescans_cable_type aescans_cable_id aescans_cable_number
    global AESCANS_CABLE_TYPES AESCANS_CABLE_NUMBERS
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
}

proc aescans_cable_select_dialog {} {
    global AESCANS_SCRIPT_REV
    global aescans_next
    global aescans_cable_type aescans_cable_id
    global AESCANS_CABLE_TYPES AESCANS_CABLE_NUMBERS

    set w [toplevel .[clock seconds]]
    wm geometry $w "1060x900+30+10"
    wm title $w "AESCANS - System Cable Test Info"

    catch {font delete w.cfont1}; font create w.cfont1 -family Verdana -size 14 -weight bold
    catch {font delete w.cfont2}; font create w.cfont2 -family Verdana -size 12
    catch {font delete w.cfont2s}; font create w.cfont2s -family Verdana -size 10
    catch {font delete w.cfont3}; font create w.cfont3 -family Verdana -size 9

    frame $w.f0 -bg gray94
    grid $w.f0 -row 0 -column 0 -rowspan 40 -columnspan 4 -sticky news

    label $w.hdr -text "STEP 2. Select System Cable" -bg gray80 -height 2 -relief ridge -borderwidth 1 -font w.cfont1
    grid $w.hdr -row 0 -column 0 -columnspan 4 -sticky news -padx 12 -pady 6

    # ---- section A : select by cable type ----
    label $w.sec_a -text "Select by Cable Type" -bg gray88 -anchor w -padx 8 -font w.cfont2
    grid $w.sec_a -row 1 -column 0 -columnspan 4 -sticky news -padx 12 -pady 4

    set r 2 ; set c 0 ; set i 0
    foreach entry $AESCANS_CABLE_TYPES {
        set val [lindex $entry 0] ; set lbl [lindex $entry 2]
        radiobutton $w.rbt$i -text $lbl -variable aescans_cable_type -value $val \
            -bg gray94 -anchor w -font w.cfont2s -command aescans_cable_gen_id
        grid $w.rbt$i -row $r -column $c -columnspan 2 -sticky w -padx 30
        incr i
        if {$c == 0} { set c 2 } else { set c 0 ; incr r }
    }
    incr r

    # ---- section B : select by cable number (EtherCAT harness list, 2 columns) ----
    label $w.sec_b -text "OR Select by Cable Number (EtherCAT harness, with joint)" -bg gray88 -anchor w -padx 8 -font w.cfont2
    grid $w.sec_b -row $r -column 0 -columnspan 4 -sticky news -padx 12 -pady 4
    incr r
    set r0 $r ; set c 0 ; set i 0
    set half [expr {([llength $AESCANS_CABLE_NUMBERS] + 1) / 2}]
    foreach entry $AESCANS_CABLE_NUMBERS {
        set val [lindex $entry 0] ; set lbl [lindex $entry 2]
        radiobutton $w.rbn$i -text $lbl -variable aescans_cable_type -value $val \
            -bg gray94 -anchor w -font w.cfont2s -command aescans_cable_gen_id
        set rr [expr {$r0 + ($i % $half)}]
        set cc [expr {($i / $half) * 2}]
        grid $w.rbn$i -row $rr -column $cc -columnspan 2 -sticky w -padx 20
        incr i
    }
    set r [expr {$r0 + $half}]

    # ---- cable number (hand-entered unit #) + generated test serial ----
    label $w.num_lbl -text "Cable Number :" -bg gray94 -anchor e -font w.cfont2
    entry $w.num_ent -textvar aescans_cable_number -bg white -relief sunken -borderwidth 2 -font w.cfont2 -width 30
    grid $w.num_lbl -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.num_ent -row $r -column 1 -columnspan 3 -sticky w -pady 6
    incr r

    label $w.id_lbl -text "Cable Test Serial Number :" -bg gray94 -anchor e -font w.cfont2
    label $w.id_val -textvar aescans_cable_id -bg lightyellow -relief sunken -borderwidth 2 -font w.cfont2 -width 30
    grid $w.id_lbl -row $r -column 0 -sticky e -padx 8 -pady 6
    grid $w.id_val -row $r -column 1 -columnspan 3 -sticky w -pady 6
    incr r

    label  $w.rev -text "AESCANS Rev: $AESCANS_SCRIPT_REV" -bg gray94 -font w.cfont3
    button $w.exit -text "Exit"    -command {set aescans_next -1} -height 1 -width 7 -font w.cfont2
    button $w.back -text "< Back"  -command {set aescans_next 2}  -height 1 -width 8 -font w.cfont2
    button $w.next -text "Next  >" -command {set aescans_next 1}  -height 1 -width 9 -font w.cfont2
    grid $w.back -row $r -column 0 -pady 10
    grid $w.exit -row $r -column 1 -columnspan 2 -pady 10
    grid $w.next -row $r -column 3 -pady 10
    incr r
    grid $w.rev  -row $r -column 0 -padx 12 -pady 2 -sticky sw

    grid columnconfigure $w 0 -weight 1
    grid columnconfigure $w 1 -weight 1
    grid columnconfigure $w 2 -weight 1
    grid columnconfigure $w 3 -weight 1
    grid rowconfigure $w $r -weight 1

    wm protocol $w WM_DELETE_WINDOW {set aescans_next -1}

    # default selection + ID
    set aescans_cable_type "Main Robot PC Cable (DSub15 to RJ45)"
    aescans_cable_gen_id
    focus -force $w.next
    bind $w <Return> "$w.next invoke"

    set aescans_next 0
    vwait aescans_next

    font delete w.cfont1 ; font delete w.cfont2 ; font delete w.cfont2s ; font delete w.cfont3
    destroy $w

    if {$aescans_next == -1} { return 0 }
    if {$aescans_next == 2}  { return 2 }
    puts_log "INFO: AESCANS cable sel=$aescans_cable_type number=$aescans_cable_number test_sn=$aescans_cable_id"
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
puts_log "DEBUG: main{...}"
# -----------------------------------------------------------------------------------------------
# Name : main 
# Description : main test script procedure
# Parmmeters  : None
# Returns   : None 
# -----------------------------------------------------------------------------------------------
# SIFOS RX Power Script
# TODO JCM make a main procedure and pass in a list of globals 
puts_log ""
puts_log "INFO: Starting MAT3 Sifos Production Script: $UHPASS_SCRIPT_REV ..."
puts_log "------------------------------------------------------"

set ping_check [ping_test $SIFOS_INSTRUMENT_IP_ADDRESS]
set pva_check  [pva_exists $SIFOS_INSTRUMENT_IP_ADDRESS]

puts_log "DEBUG: Sifos Startup Ping Check : $ping_check"
puts_log "DEBUG: Sifos Startup PVA Check  : $pva_check"

if { $ping_check ne $RET_OK } {
    tk_messageBox -type ok -default ok -icon error -title $FATAL_ERROR -detail $SIFOS_EXIST_ERR_MSG -message "Fatal Error Number: $SIFOS_EXIST_ERR" 
    close_log 
    exit
}

# -----------------------------------------------------------------------------------------------
# AESCANS entry page : select the Device Under Test type before the test loop
# -----------------------------------------------------------------------------------------------
# ---- STEP 1 <-> STEP 2 navigation loop : Back on a STEP 2 page returns to DUT select ----
set aescans_flow done
while {1} {
    if {![aescans_dut_select_dialog]} {
        puts "AESCANS exited. Shell remains active - source the script again to restart."
        return
    }
    puts_log "INFO: AESCANS Device Under Test : $aescans_dut_type"

    # ---- STEP 2 : context-sensitive DUT info page ----
    if {$aescans_dut_type eq $DUT_TYPE_BOARD} {
        set rc [aescans_board_info_dialog]
    } elseif {$aescans_dut_type eq $DUT_TYPE_CABLE} {
        set rc [aescans_cable_select_dialog]
    } else {
        # Custom Test : info page not yet specified
        puts "Custom Test selected - custom test page not yet implemented."
        set rc 1
    }

    if {$rc == 0} {
        puts "AESCANS exited. Shell remains active - source the script again to restart."
        return
    }
    if {$rc == 2} { continue }
    break
}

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
