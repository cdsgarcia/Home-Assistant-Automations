# Battery Threshold History

Tracks SOC (%) threshold changes for A/C automations as the solar battery bank capacity changes over time. Kept separately from the README so historical values aren't lost when thresholds are re-tuned again in the future.

## Capacity History

| Date | Bank Capacity | Notes |
|---|---|---|
| — | 300 Ah | 3× 100Ah packs (M1, S1, S2) |
| 2026-09 | 624 Ah | Added a 4th pack (324Ah, PaceEX BMS) |

## Threshold Formula (300Ah → 624Ah change)

New thresholds were derived by picking clean **remaining-Ah-to-full** checkpoints in 50Ah increments (counting backward from each automation's last time-of-day checkpoint), then converting to % via:

```
% = (Capacity_Ah - Remaining_Ah) / Capacity_Ah × 100
```

### A/C 3F Power Meter - Auto Turn Off
(turns off if SOC falls *below* threshold)

| Time | Old % (300Ah) | Old Remaining Ah | New % (624Ah) | New Remaining Ah |
|---|---|---|---|---|
| 9:00 AM | 30% | 210 Ah | 52% | 300 Ah |
| 10:00 AM | 45% | 165 Ah | 60% | 250 Ah |
| 11:00 AM | 60% | 120 Ah | 68% | 200 Ah |
| 12:00 PM | 70% | 90 Ah | 76% | 150 Ah |
| 1:00 PM | 80% | 60 Ah | 84% | 100 Ah |
| 2:00 PM | 90% | 30 Ah | 92% | 50 Ah |

### A/C 3F Power Meter - Auto Turn On
(turns on if SOC rises *above* threshold)

| Time | Old % (300Ah) | Old Remaining Ah | New % (624Ah) | New Remaining Ah |
|---|---|---|---|---|
| 10:00 AM | 45% | 165 Ah | 68% | 200 Ah |
| 11:00 AM | 60% | 120 Ah | 76% | 150 Ah |
| 12:00 PM | 75% | 75 Ah | 84% | 100 Ah |
| 1:00 PM | 90% | 30 Ah | 92% | 50 Ah |

> "Remaining Ah" = Ah still needed to reach 100% at that capacity.

### Other thresholds changed at the same time

| Automation | Old | New |
|---|---|---|
| A/C Night ON Sequence - 8PM | above 75% | above 65% (user-set, not formula-derived) |
| Daily SOC Check | above 98.9% | above 95% |

### Deferred (not yet recalibrated)

| Automation | Current threshold | Notes |
|---|---|---|
| A/C Night OFF Sequence - SOC | below 15% / 20% | Manual tuning planned after a week of observation |

## 2026-11-02 — Manual tuning

| Automation | Old | New |
|---|---|---|
| A/C Night ON Sequence - 8PM | above 65% | above 75% |
| Daily SOC Check (battery full) | above 95% for 15 min | above 98% for 5 min |
| A/C Afternoon OFF Sequence | below 98% | below 97% |
| A/C Set Target Temp +1C (non-SOC) | 5 h before sunrise | 4 h before sunrise |

## 2026-11-04 — A/C 3F energy cap

| Automation | Old | New |
|---|---|---|
| A/C 3F Power Meter - kWh Limit (15:00–09:00) | 3.0 kWh | 3.5 kWh |

Rationale: on full-charge days (SOC ~95% at 17:00, 624Ah bank), projected pre-sunrise SOC with a 3.5 kWh cap is ~59–71% monthly average (worst nights ~53%). Each extra 1 kWh costs ~1.5% SOC; a cap up to ~5 kWh still keeps ≥50% before sunrise.

## 2026-11-05 — Battery-full detection

| Automation | Old | New |
|---|---|---|
| Daily SOC Check (battery full) | above 98% for 5 min | above 97% for 5 min |

Rationale: `battery_soc_mean` is capacity-weighted (CST 324Ah = 52%). The Gentai packs (JBD) reset to 100% only when a cell reaches Cell Full Voltage (3600mV), which M1/S1 don't reach at 56.4V, so they stick at ~96–97% and the mean peaked at only 98.9% on a real full day (Nov 5). Plan: lower Gentai Cell Full Voltage to 3500mV (`tools/jbd_cell_full_voltage.py` or the app).

Outcome: register `0x12` is firmware-locked at 3600mV on Gentai firmware 12.x (DD writes are ignored), so the script was removed. Instead, the ES-UP full-charge reset point (`FullAdjust`) was changed from 56.80V/15A to 56.00V/2A via `jbd_config.esup_set` on 2026-11-07. All packs reset to 100% that day (~16:09).

## Live configuration sync — 2026-11-26 snapshot

The downloaded live `automations.yaml` uses **above 65%** for `A/C Night ON Sequence - 8PM`, whereas the 2026-11-02 history records a change to above 75%. The live value is reflected in the current automation files and README; the reason for the later difference is not recorded.

## 2026-12-07 — Raised SOC gates, added 15:00 Auto Turn Off check

Synced from the live `automations.yaml`. The A/C stays on only when the battery is higher at each hour; no specific reason, a routine threshold update.

### A/C 3F Power Meter - Auto Turn Off
(turns off if SOC falls *below* threshold)

| Time | Old % | New % |
|---|---|---|
| 9:00 AM | 52% | 62% |
| 10:00 AM | 60% | 68% |
| 11:00 AM | 68% | 74% |
| 12:00 PM | 76% | 80% |
| 1:00 PM | 84% | 86% |
| 2:00 PM | 92% | 92% (unchanged) |
| 3:00 PM | — | 98% (new time trigger at 15:00) |

### A/C 3F Power Meter - Auto Turn On
(turns on if SOC rises *above* threshold)

| Time | Old % | New % |
|---|---|---|
| 10:00 AM | 68% | 74% |
| 11:00 AM | 76% | 80% |
| 12:00 PM | 84% | 86% |
| 1:00 PM | 92% | 92% (unchanged) |

## 2027-01-01 — Synced from live

| Automation | Old | New |
|---|---|---|
| A/C Night ON Sequence - 8PM | above 65% | above 70% (changed in the live HA UI) |
