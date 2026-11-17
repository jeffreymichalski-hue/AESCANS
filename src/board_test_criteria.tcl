# ================================================================================================
# AESCANS Board Test PASS Criteria
# ------------------------------------------------------------------------------------------------
# Sourced by aescans.tcl at startup. Edit values here - no code changes needed.
# Native Tcl dict format (stock tclsh has no JSON/XML parser; this is the zero-dependency option).
# All thresholds parameterized per V&V spec.
# ================================================================================================

set AESCANS_BOARD_CRITERIA {
    link_test {
        cycles              10
        speed_mbps          100
        duplex              full
        gap_ms              100
        link_timeout_sec    5
        max_link_time_ms    2500
        max_avg_link_ms     2500
    }
    snr {
        pairs               {2 3}
        avg                 1
        min_snr_db          30
    }
    psd {
        pairs               {2 3}
        start_mhz           1
        stop_mhz            100
        avg                 8
        min_psd_db          -5
        near_min_margin_db  5
        near_min_freq_mhz   85
        dip_recovery_db     0.5
        dip_fit_margin_db   0.5
        dip_chord_sag_db    0.4
        dip_sustained_db    0.3
        dip_sustained_pts   5
    }
    rx_power {
        pairs               {2 3}
        min_rx_db           -5
    }
}
