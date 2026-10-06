# ================================================================================================
# AESCANS Cable Test PASS Criteria
# ------------------------------------------------------------------------------------------------
# Sourced by aescans.tcl at startup. Edit values here - no code changes needed.
# Link partner is a Gbps Ethernet switch : links auto-negotiate and must land at 1000BaseT.
# Echo / Crosstalk / Skew require 1000BaseT and the stored port calibrations.
# ================================================================================================

set AESCANS_CABLE_CRITERIA {
    link_test {
        cycles              10
        gap_ms              100
        link_timeout_sec    10
        expected_speed      1000
        max_link_time_ms    5000
        max_avg_link_ms     5000
    }
    snr {
        pairs               {1 2 3 4}
        avg                 1
        min_snr_db          30
    }
    psd {
        pairs               {1 2 3 4}
        start_mhz           1
        stop_mhz            100
        avg                 8
        min_psd_db          -5
        near_min_margin_db  5
        near_min_freq_mhz   85
        # dip detection DISABLED for cable testing : production cables roll off to
        # ~70 MHz then run flat, which sits below the least-squares fit line at the
        # knee and recovers after it - the detector reads that as a notch. With both
        # gates at 9999 dB no local minimum can ever qualify. Restore 0.5 / 0.5 to
        # re-enable. Board and custom tests are unaffected (separate criteria).
        dip_recovery_db     9999
        dip_fit_margin_db   9999
    }
    echo {
        pairs               {1 2 3 4}
        avg                 1
        max_echo_db         -22
    }
    xtalk {
        pair_groups         {12 13 14 23 24 34}
        avg                 1
        max_xtalk_db        -35
    }
    skew {
        pairs               {1 2 3 4}
        max_skew_ns         8
    }
    rx_power {
        pairs               {1 2 3 4}
        min_rx_db           -5
    }
}
