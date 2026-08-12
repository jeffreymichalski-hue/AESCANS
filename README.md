# AESCANS — Apptronik EtherCAT Sifos Cable And Network Scan

## About

**Jeff Michalski**  
Senior Robot System Engineer  
jeffreymichalski@apptronik.com  

Date: August 6, 2026  
Version: 0.01

Automated EtherCAT physical-layer test application for the Apollo 2 robot program.
AESCANS drives a **Sifos PVA-3002 PhyVerify** analyzer to run repetitive link
robustness tests and electrical signal measurements against three classes of
Device Under Test (DUT), and organizes the results into CSV logs formatted for
Excel import.

| | |
|---|---|
| Current rev | `AESCANS_SCRIPT_REV 0.01` |
| Language | TCL 8.6 (Tk UI) |
| Runtime | Sifos Wish PowerShell TCL, Linux (Ubuntu) |
| Instrument | Sifos PVA-3002, default IP `192.168.221.105` |
| Host | AL-0427, static IP `192.168.221.10` |

---

## Device Under Test types

AESCANS opens with an entry page (DUT selection). The selected type determines
which metadata fields are collected; the measurement set is common.

1. **System EtherCAT Cable** — full schema: cable identity (Cable Under Test
   #/Part #/Description, Golden Cable #/Description, Ethernet Switch Cable
   #/Switch #/Port) + link configuration + electrical measurements.
2. **Dev or RTC Computer** — link configuration + electrical measurements
   (no cable-identity fields; DUT ID/description instead).
3. **PCB ECAT Phy** — same subset as Computer.

## Test flow

```
Entry page (DUT select) ──> DUT scan/info page ──> Phase 1: Link Test ──┬─ PASS ─> Phase 2: Measurements ─> CSV log
                                                                        └─ FAIL ─> report + error statistics, stop
```

### Phase 1 — Repetitive Link Test (all DUT types)

For each configuration in the matrix **link speed × master/slave × MDI/MDI-X**
(filtered by the DUT's advertised Link Partner Capabilities):

- Perform `LINKS_PER_CONFIG` (default **10**) link / re-link cycles, separated
  by `DWELL_TIME_SEC` of dwell.
- Re-links are Sifos-commanded (`pva_relink` after armed config) and/or natural
  renegotiation.
- Each cycle records link up/down; link errors observed during dwell are
  captured via the Link Monitor (latched link status and IEEE 802.3 Register 1
  remote-fault history).

**Gate condition: 100% of link cycles must succeed.** Any single failed link
fails Phase 1; the failure and full error statistics (error types, counts,
per-config breakdown) are reported and Phase 2 is not run.

### Phase 2 — Electrical Measurement Test (gated on Phase 1 pass)

VeriPHY-class signal measurements, per pair (1–4), recorded to the results
table:

- SNR (dB)
- PSD worst-case attenuation, 1–100 MHz (dB)
- Echo worst-case attenuation / line loss (dB)
- Crosstalk (dB)
- Rx Power (dB)
- Pair Skew (ns)

Plus link configuration metadata: Link Partner Capabilities (10F/10H/100F/
100H/1000), Tested Link Speeds, Tested Modes (Auto/MDI/MDI-X), Tested Roles
(Auto/Master/Slave).

## Script parameters

Defined near the top of `AESCANS_sifos_v0_1.tcl`:

| Parameter | Default | Description |
|---|---|---|
| `LINKS_PER_CONFIG` | `10` | Link/re-link repetitions at each speed × role × polarity configuration |
| `DWELL_TIME_SEC` | `2` | Dwell between link cycles (seconds) |
| `SIMULATE` | `1` | 1 = no DUT required; prefill fields, skip pings/relink, fake VeriPHY. Set `0` for real hardware runs |
| `SIFOS_INSTRUMENT_IP_ADDRESS` | `192.168.221.105` | PVA-3002 address |
| `PVADATA_DIR` | `.../sifos_11_dev/pvadata` | CSV output directory |
| `PVASCRIPTS_DIR` | `.../sifos_11_dev/pvascripts` | Script + image assets directory |
| `DEBUG_LOG_FILE_ENABLE` | `0` | 1 = console output tee'd to a timestamped debug log |
| `AESCANS_ENTRY_DIALOG_GEOMETRY` | `900x760+5+5` | Entry page window size |

## Key Sifos PVA commands used

From the PVA-3000 Reference Manual (April 2024):

| Command | Purpose |
|---|---|
| `pva_speed <port> auto\|1000\|100\|10\|10+100 [duplex ...] [arm]` | Advertise link speed; immediate or armed re-link |
| `pva_gig_mode <port> auto\|master\|slave [arm]` | Force 1000BaseT timing role |
| `pva_polarity <port> auto\|mdi\|mdi-x [arm]` | Force pair function |
| `pva_relink <port>` | Fire re-link with armed configs; returns `LINKED`/`UNLINKED` |
| `pva_link_mon <port> sample link count N period 20\|50\|100 clear stat reg1` | Link status/stability sampling + latched fault history |
| `pva_reset <port> [restore]` | Restore Test PHY to autoneg defaults |
| `pva_connect <port> phy\|through` | Route DUT to Test PHY or pass-through |

## Repository layout

```
~/Sifos/AESCANS/
├── src/
│   └── aescans.tcl             # main application
├── images/                     # entry-page assets
│   ├── apollo_a2.png
│   ├── apptronik_logo.png
│   ├── pva3002.png
│   └── sifos_logo.png
└── README.md
```

## Installation & running

Prerequisites: Sifos PSA/PVA software stack installed on Ubuntu. Note the
installer fails to place `libplpa.so.0` on Ubuntu — install it manually.

Image assets load from `AESCANS_IMAGES_DIR`
(default `/home/apptronik/Sifos/AESCANS/images`).

```bash
# ~/.tclshrc must NOT exist when launching the Sifos PowerShell TCL
rm -f ~/.tclshrc

# from the Sifos PowerShell TCL shell (PVA prompt):
source /home/apptronik/Sifos/AESCANS/src/aescans.tcl
```

Set `SIMULATE 0` in the script for real hardware runs.

## Output

Results append to a CSV in `$PVADATA_DIR` (header written on first run),
one row per DUT test, formatted for direct Excel import. Schema follows the
`EtherCAT_Sifos_Tests_Result_Spreadsheet.xlsx` results table.

## Known constraints

- Apollo 2 LAN9253 slave PHYs are 100BASE-TX fixed: 1000BaseT configurations
  (and master/slave role forcing) apply only when the DUT/link partner is
  gigabit-capable (e.g. cable test with gig partner, Dev/RTC computer NICs).
  Bulk Return Loss and Crosstalk measurements require a 1000BaseT link.
- PVA-3002 timing resolution (8 ns) limits absolute skew accuracy at short
  Apollo cable lengths; use the golden-reference difference method
  (Δ = M_b − M_a).

## Version history

| Rev | Notes |
|---|---|
| 0.01 | Entry page (DUT type selection) with AESCANS branding; parameters `LINKS_PER_CONFIG`, `DWELL_TIME_SEC` defined. Phase 1 link-test engine and Phase 2 DUT-specific measurement flow pending. |
