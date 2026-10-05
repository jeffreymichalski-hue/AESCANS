================================================================================
AESCANS - Apptronik EtherCAT Sifos Cable And Network Scan
================================================================================

ABOUT
-----
Jeff Michalski
Senior Robot System Engineer
jeffreymichalski@apptronik.com   512-743-3271

Date:            September 30, 2026
README Version:  0.83

Automated EtherCAT physical-layer test application for the Apollo 2 robot
program. AESCANS drives a Sifos PVA-3002 PhyVerify analyzer to run repetitive
link robustness tests and electrical signal measurements against three classes
of Device Under Test (DUT), and organizes the results into CSV logs formatted
for Excel import.

  Current rev : AESCANS_SCRIPT_REV 0.83
  Language    : TCL 8.6 (Tk UI)
  Runtime     : Sifos PowerShell TCL, Ubuntu Linux 20.04 - 24.04
  Instrument  : Sifos PVA-3002, default IP 192.168.221.105
  Legacy rev  : AESCANS_SCRIPT_REV 0.72 (launched via AESCANS_072.sh)


REPOSITORY LAYOUT
-----------------
~/Sifos/AESCANS/
|-- src/
|   |-- aescans.tcl                  main application (current release)
|   |-- aescans_console.sh           console/GUI launcher wrapper
|   |-- aescans_setup.sh             environment + desktop icon installer
|   |-- aescans_install_0.83.sh      full Sifos + AESCANS automated installer
|   |-- board_test_criteria.tcl      board-test pass/fail criteria
|   |-- cable_test_criteria.tcl      cable-test pass/fail criteria
|   |-- AESCANS_0.72_aescans.tcl     legacy release 0.72
|   |-- AESCANS_072.sh               legacy launcher wrapper
|   `-- AESCANS_072.exp              expect script for legacy launcher
|-- images/                          icons and reference images
|-- sifos_install_files/             offline install inputs (see Installation)
|   |-- psa_installer_5.sh
|   |-- Sifos_PSA_Archive_5_4_06.tar
|   |-- pva_meters.ui.tbc
|   |-- tcl8.6.9-src.tar.gz
|   |-- tk8.6.9-src.tar.gz
|   `-- bwidget-1.9.14.tar.gz
|-- docs/                            engineering analysis decks
|-- install_reports/                 per-host installer run reports
`-- README.md


DEVICE UNDER TEST (DUT) TYPES
-----------------------------
AESCANS opens with an entry page (DUT selection). The selected type determines
which metadata fields are collected; the measurement set is common.

  1. System EtherCAT Cable - full schema: cable identity (Cable Under Test
     #/Part #/Description, Golden Cable #/Description, Ethernet Switch Cable
     #/Switch #/Port) + link configuration + electrical measurements.
  2. Dev or RTC Computer - link configuration + electrical measurements
     (no cable-identity fields; DUT ID/description instead).
  3. PCB ECAT Phy - same subset as Computer.


TEST FLOW
---------
Entry page (DUT select) -> DUT scan/info page -> Phase 1: Link Test
    PASS -> Phase 2: Measurements -> CSV log
    FAIL -> report + error statistics, stop

Phase 1 - Repetitive Link Test (all DUT types)

  For each configuration in the matrix (link speed x master/slave x
  MDI/MDI-X), filtered by the DUT's advertised Link Partner Capabilities:

    - Perform LINKS_PER_CONFIG (default 10) link / re-link cycles, separated
      by DWELL_TIME_SEC of dwell.
    - Each cycle records link up/down; errors during dwell are captured via
      the Link Monitor (latched link status and IEEE 802.3 Register 1
      remote-fault history).

  GATE CONDITION: 100% of link cycles must succeed. Any single failed link
  fails Phase 1; Phase 2 is not run.

Phase 2 - Electrical Measurement Test (gated on Phase 1 pass)

  VeriPHY-class signal measurements per pair (1-4), recorded to the results
  CSV:

    - SNR (dB), PSD worst-case attenuation 1-100 MHz (dB)
    - Echo worst-case attenuation / line loss (dB), Crosstalk (dB)
    - Rx Power (dB), Pair Skew (ns)


INSTALLATION
------------
Supported platforms
  Ubuntu Linux 20.04 LTS (Focal), 22.04 LTS (Jammy), 24.04 LTS (Noble).

Prerequisites
  - Sifos PVA-3002 instrument connected to the laptop's wired Ethernet port
  - sudo privileges
  - Internet access OR the AESCANS USB stick (stored in the documentation
    envelope on the AESCANS test cart)

Step 1 - Obtain the files

  Option A - Git clone (requires internet)

    mkdir -p ~/Sifos
    cd ~/Sifos
    git clone git@github.com:jeffreymichalski-hue/AESCANS.git AESCANS

  Option B - USB stick

    mkdir -p ~/Sifos
    USB=/media/$USER/GIGASTONE
    cp -rp $USB/Sifos/AESCANS ~/Sifos/

Step 2 - Set execute permissions

  Always run this after a clone, git pull, or USB copy (FAT sticks strip
  execute bits):

    chmod +x ~/Sifos/AESCANS/src/*.sh ~/Sifos/AESCANS/src/*.exp ~/Sifos/AESCANS/src/*.tcl

Step 3 - Run the automated installer

  The installer is idempotent and safe to re-run on an already-configured
  machine.

    cd ~/Sifos/AESCANS/src
    ./aescans_install_0.83.sh --check   # verify state; no changes made
    ./aescans_install_0.83.sh           # perform full installation

  *** WARNING: The installer sets a static IP address on the wired NIC in
  *** the 192.168.221.x/24 range (instrument is .105). It does not modify
  *** Wi-Fi or the default route.

  The installer performs these steps automatically, reporting PASS / FAIL /
  WARN for each:

    #   Step                                     Notes
    --  ---------------------------------------  ------------------------------
    1   Stage Sifos installer files in ~/bin     Copies from sifos_install_files/
    2   apt prerequisites                        expect, gnome-terminal; build
                                                 tools only if Tcl/Tk must be
                                                 compiled
    3   Tcl 8.6                                  Uses system package if present;
                                                 builds 8.6.9 from tarball if
                                                 absent
    4   Tk 8.6                                   Same logic as Tcl
    5   BWidget                                  Same logic
    6   /usr/local/Sifos permissions             Skipped when Sifos is already
                                                 installed
    7   psa_installer_5.sh executable            chmod +x
    8   Sifos PSA/PVA stack                      Runs psa_installer_5.sh;
                                                 skipped when already present
    9   libplpa.so.0 in /usr/lib64               Manual copy the Sifos installer
                                                 always misses on Ubuntu
    10  pva_meters.ui.tbc patch                  Applied to /usr/local/Sifos/
                                                 PSA3000/PVA_Interactive
    11  AESCANS environment + 4 desktop icons    Runs aescans_setup.sh
    12  Static IP on instrument NIC              NetworkManager profile
                                                 sifos-psa
    13  Instrument ping                          Warning only - does not affect
                                                 PASS/FAIL
    14  Sleep / screen lock disabled             Warning only

  A Tk progress window opens automatically once Tcl/Tk are confirmed (after
  step 5). Console output mirrors the GUI for headless or SSH sessions.

  *** NOTE: Interactive prompts during step 8 (Sifos PSA/PVA stack).
  *** While psa_installer_5.sh runs, the installer pauses in the CONSOLE
  *** (not the Tk progress window) and requires user input:
  ***
  ***   1. Confirm the installation - type Y and press Enter when asked to
  ***      proceed with the Sifos software installation.
  ***   2. Accept the default IP address - when prompted for the PC IP
  ***      address, press Enter to accept the default (192.168.221.100).
  ***      Do not enter a different address.
  ***
  *** Keep the console visible during installation; the install will wait
  *** indefinitely at these prompts.

Step 4 - Post-install

    # Log out and back in so environment.d variables take effect, then:
    ~/bin/PowerShell_TCL_5.sh        # run once to persist chassis/port config

  Verify the four desktop icons are present: PVA Interactive, PVA Console,
  AESCANS v0.83, AESCANS v0.72. Right-click any showing an "untrusted" badge
  and select Allow Launching.

  *** REQUIRED NEXT: immediately run PVA Interactive to set the instrument
  *** IP address, then calibrate the Sifos instrument. See "SIFOS INSTRUMENT
  *** CALIBRATION" below. AESCANS measurements are not valid on an
  *** uncalibrated instrument.

Instrument IP address convention

  Each workstation uses a static address derived from its asset number:

    Workstation              IP
    -----------------------  ----------------
    AL-0427 (dev)            192.168.221.42
    AL-0140                  192.168.221.140
    AL-0310                  192.168.221.31
    AL-0352                  192.168.221.35
    Instrument (PVA-3002)    192.168.221.105


SIFOS INSTRUMENT CALIBRATION
----------------------------
Calibration of the Sifos PVA-3002 is REQUIRED after every new installation
and must be REPEATED at the points listed under "Repetitive calibration".
All calibration is performed in PVA Interactive.

First-time setup (after installation)

  1. Set the instrument IP address

     Immediately after the installer finishes (and after you have logged
     out/in and run ~/bin/PowerShell_TCL_5.sh once), launch PVA Interactive
     from the desktop icon and set the instrument IP address to:

         192.168.221.105

     Confirm PVA Interactive connects to the PVA-3002 (it should not show
     PSA-DEMO) before continuing.

  2. Connect the calibration cable

     The cable used for calibration depends on what will be tested:

       Testing                          Calibration cable
       -------------------------------  ------------------------------------
       BOARDS (PCB ECAT Phy, Dev or     Sifos-supplied CAT6 test cable
       RTC Computer)                    ("Sifos calibration cable")

       CABLES (System EtherCAT Cable)   Apptronik-supplied "golden cable"
                                        test cable(s) for the cable DUT

     Connect the calibration cable BETWEEN TEST PORT 1 AND TEST PORT 2 on
     the front of the PVA-3002:

                 Sifos calibration cable (CAT6)
         +--------------------------------------------+
         |                                            |
       [ Test Port 1 ]                          [ Test Port 2 ]
         PVA-3002 front panel

       - One connector end of the Sifos calibration cable plugs into
         TEST PORT 1.
       - The other connector end plugs into TEST PORT 2.
       - When calibrating for cable testing, substitute the Apptronik
         golden cable in exactly the same way (one end in Test Port 1, the
         other in Test Port 2).

  3. Run the calibration - TWICE (once per port)

     In PVA Interactive, open the calibration function and run the complete
     calibration two times:

       Pass   Top-window radio button    Result
       -----  -------------------------  -------------------
       1      Select Test Port 1         Port 1 calibrated
       2      Select Test Port 2         Port 2 calibrated

     For BOTH passes, use these settings:

       - Link types: 100BASE-T and 1000BASE-T (calibrate both)
       - Measurement types: ALL measurement types
       - Number of averages: MAXIMUM, 64

     Do not skip the second pass - each test port holds its own calibration.

Repetitive calibration (re-calibration)

  Re-run the full calibration procedure above (both ports, 100BASE-T and
  1000BASE-T, all measurement types, 64 averages) at these points:

    1. WHEN FIRST STARTING AESCANS TESTING OF A LOT OF BOARDS - re-calibrate
       the Sifos instrument using the Sifos-supplied CAT6 calibration cable
       before the first board of the lot is tested.

    2. BEFORE TESTING CABLES - re-calibrate the instrument using the
       Apptronik golden test cables for the cable Device-Under-Test (DUT)
       type being tested, before the first cable is tested.

  Calibrating with the wrong cable type (for example, the Sifos CAT6 cable
  and then testing cables) invalidates the measurements, so always match the
  calibration cable to the DUT class about to be tested.


RUNNING AESCANS
---------------
GUI mode - desktop icon (recommended)

  Double-click the AESCANS v0.83 desktop icon. The Tk wizard opens connected
  to the instrument.

GUI mode - console launch

    # Stale ~/.tclshrc left by a crashed shell can block launch - clear it:
    rm -f ~/.tclshrc

    # Launch the GUI wrapper directly:
    aescans_console.sh -g

Console mode - version check

    aescans_console.sh -v
    # Output: AESCANS Rev 0.83

Console mode - automated test (no GUI)

    # Full console run against a live instrument:
    aescans_console.sh

    # At the PVA prompt, source the script directly for debugging:
    source /home/apptronik/Sifos/AESCANS/src/aescans.tcl

Console mode flags

    Flag                  Description
    --------------------  ----------------------------------------------
    -g                    GUI mode (Tk window)
    -v / --version        Print version and exit
    -d / --debug          Enable verbose debug logging to console
    -s / --simulate       Demo mode - no instrument required
    -c / --cable          Run cable test (non-interactive)
    -b / --board          Run board test (non-interactive)

Legacy release v0.72

  v0.72 uses its own launcher because it pre-dates the -g/argv handling in
  0.83:

    ~/Sifos/AESCANS/src/AESCANS_072.sh
    # Opens a gnome-terminal, connects to the instrument, and auto-sources
    # AESCANS_0.72_aescans.tcl into the PVA shell.

  Or use the AESCANS v0.72 desktop icon.


SCRIPT PARAMETERS
-----------------
Defined near the top of aescans.tcl:

    Parameter                     Default                    Description
    ----------------------------  -------------------------  -----------------
    LINKS_PER_CONFIG              10                         Link/re-link
                                                             repetitions per
                                                             speed x role x
                                                             polarity config
    DWELL_TIME_SEC                2                          Dwell between link
                                                             cycles (seconds)
    SIMULATE                      0                          1 = demo mode; no
                                                             DUT required, fake
                                                             VeriPHY
    SIFOS_INSTRUMENT_IP_ADDRESS   192.168.221.105            PVA-3002 address
    PVADATA_DIR                   ~/Sifos/AESCANS/pvadata    CSV output
                                                             directory
    DEBUG_LOG_FILE_ENABLE         0                          1 = tee console
                                                             output to
                                                             timestamped debug
                                                             log


KEY SIFOS PVA COMMANDS USED
---------------------------
    pva_speed <port> auto|1000|100|10 [arm]
        Advertise link speed
    pva_gig_mode <port> auto|master|slave [arm]
        Force 1000BaseT timing role
    pva_polarity <port> auto|mdi|mdi-x [arm]
        Force pair function
    pva_relink <port>
        Fire re-link with armed configs
    pva_link_mon <port> sample link count N period 20|50|100 clear stat reg1
        Link status sampling
    pva_reset <port> [restore]
        Restore Test PHY to autoneg defaults
    pva_connect <port> phy|through
        Route DUT to Test PHY or pass-through


OUTPUT
------
Results append to a CSV in $PVADATA_DIR (header written on first run), one row
per DUT test, formatted for direct Excel import. Schema follows the
EtherCAT_Sifos_Tests_Result_Spreadsheet.xlsx results table.


KNOWN CONSTRAINTS
-----------------
  - Apollo 2 LAN9253 slave PHYs are 100BASE-TX fixed: 1000BaseT
    configurations apply only when the link partner is gigabit-capable.
  - PVA-3002 timing resolution (8 ns) limits absolute skew accuracy at short
    Apollo cable lengths; use the golden-reference difference method
    (Delta = M_b - M_a).
  - libplpa.so.0 must be copied manually to /usr/lib64 on Ubuntu - the Sifos
    installer always fails this step. aescans_install_0.83.sh handles it
    automatically.


TROUBLESHOOTING
---------------
  Symptom: AESCANS icon says "untrusted"
    Fix:   Right-click -> Allow Launching

  Symptom: AESCANS v0.72 fails with "Failed to execve"
    Fix:   sudo apt install -y expect

  Symptom: GUI does not open after clicking icon
    Fix:   Run "rm -f ~/.tclshrc" then retry

  Symptom: Instrument shows PSA-DEMO instead of PVA
    Fix:   No instrument connection - check cable and IP

  Symptom: Installer stuck at step 2
    Fix:   apt can take 2-3 min on first run; wait 5 min before cancelling


VERSION HISTORY
---------------
  0.83  Sep 2026
        Production-ready release. Full GUI wizard, console mode with
        -g/-v/-d/-s/-c/-b flags, board and cable test engines. Automated
        installer aescans_install_0.83.sh covers full Sifos + AESCANS stack.
        Four desktop launchers (PVA Interactive, PVA Console, AESCANS v0.83,
        AESCANS v0.72). Deployed to AL-0427, AL-0140, AL-0310.

  0.72  Aug 2026
        Legacy release. Entry page, Phase 1 link test, Phase 2 measurements.
        Launched via expect wrapper.

  0.01  Aug 2026
        Initial release. Entry page (DUT type selection) with AESCANS
        branding. Phase 1 and Phase 2 engines pending.
