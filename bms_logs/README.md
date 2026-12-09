# BMS debug log history

Running record of BMS_BLE debug-log captures (CST + Gentai M1/S1/S2), so each new capture can be compared with earlier ones.

## Add a new capture

Daily files come from the [`BMS Debug Log - Start on Boot`](../automations/bms_debug_log_start_on_boot.yaml) automation: `/config/bms_logs/bms_ble_YYYY-MM-DD.log.gz` on the HA host. The script reads `.gz` files directly, and each daily file becomes one capture.

```powershell
python bms_logs\bms_log_summary.py "<path>\bms_ble_2026-11-08.log.gz" `
  --settings "Inverter HMI 56.0V, stop chg 2A, recharge 54.0V, no BMS comm; balance 3.400V/8mV" `
  --note "What changed / why this capture"
```

- `HISTORY.md` holds the readable tables, newest first. `history.json` holds the full data, including per-cell average deviation.
- Running the script again on the same log file replaces its entry instead of adding a duplicate.
- `python bms_logs\bms_log_summary.py --rebuild` regenerates `HISTORY.md` and `full_charge_report.xlsx` from `history.json` without a log (use after changing the table layout).
- `full_charge_report.xlsx` lists every day on which a pack reached 100% SOC, newest first. It has a Summary sheet (date, charge setting, flags such as OVP trips, and notes) plus one sheet per pack (CST, M1, S1, S2) showing: max Δ while the top cell is ≥ 3.40 V, balancing minutes, charge current at the peak, highest and 2nd-highest cell (number and V), the gap between them, the lowest cell at the same moment, and the peak time. OVP trips are highlighted. It is rebuilt automatically every time a log is processed (`full_charge_report.py`), so a new day always lands on top; column widths set in Excel are kept (matched by header). Close the file in Excel before processing a log, otherwise the save fails. Blank Bal min = balancing not tracked yet (before 2026-11-07).
- The top-cells table includes the gap (mV) between the 1st and 2nd highest / lowest cell at peak Δ. A large highest-cell gap means a single runaway cell.
- The **top-of-charge** table records, for the first time each pack's highest cell reaches 3.40 / 3.45 / 3.50 / 3.55 / 3.58 / 3.60 / 3.62 / 3.65 V, the charge current, the cell, the gap to the 2nd-highest cell and the pack Δ, plus the minutes and mean/max current from 3.40 V to the peak. Charge current lifts the highest cell (I × R), so only compare gaps between captures at similar current. `--rebuild` backfills this from `samples_<date>.csv` for older captures.
- `samples_<date>.csv` holds parsed samples with all 16 cell voltages, one file per day: time, pack, pack V, current, SOC, remaining Ah, power, cycles, problem code, balance mask, all 16 cells, every temperature sensor (`temps`, `;`-separated; CST's 4 cell sensors, Gentai's 6) and BLE errors as rows with `event=ble_error`. Samples without all 16 cell voltages are skipped. The CSV preserves fields for reanalysing saved samples, but is not a complete raw-log replacement. Re-running a log merges into the file without duplicates. Files before 2026-11-09 lack `remaining_ah`, `power`, `temps` and `event`.
- The **balancing** table shows, per pack, the minutes with any balance bit set (split into charge > +0.2 A / rest / discharge < −0.2 A), the min/mean/max pack current while balancing, and the minutes per cell. Below it, every balancing start/stop is listed with pack V, current, highest cell and Δ. Gentai cells in this section use the mirrored bit order (bit0 = cell 16). The 2026-11-07 captures show the highest cells balancing under that order (patman15/aiobmsble#328).
- CST balance cells come from aiobmsble's `balancer` field (0.33.0+ reads `0x0A03` natively: bytes 6–7, little-endian, bit0 = cell 1). Older captures used the patched `0A03 payload` debug lines. Gentai balance bits come from aiobmsble's `balancer` field, and their bit order is **unverified** (it may be mirrored).

## Weekly review checklist (every pack: M1, S1, S2, CST)

Report each item for **all four packs side by side**, not just a pack under trial. A trial pack (e.g. S2 static balancing) is judged against the others.

- Peak highest cell (#, V) and peak Δ / gap to the 2nd-highest cell, at similar top-cell voltage and current
- Top-of-charge crossings (3.40 V → peak): time, current, cell
- Balancing: minutes (charge / rest / discharge), current while balancing, max temp while balancing, minutes per cell, start/stop events
- Full-charge SOC resets: time, pack V, current, Ah before → after, 99↔100 flips, release time and Ah
- Days that didn't reach full (low sun): from the *Daily charge peak* table, the peak SOC / Ah, top cell and the days since the last full charge. Below about 3.40 V no balancing happens and the SOC drifts, so after a run of such days compare the Ah jump at the next reset and the top-of-charge Δ with the previous full day
- Temperature range (all sensors) and any pack running hotter than the others
- Charge current share between packs, and any pack-to-pack current (one discharging while another charges)
- Lowest cell at the bottom of discharge
- BLE errors per pack, BMS alarm/protection codes, missing samples

## Baseline — 2026-11-02 (compare future captures against this)

Data: `samples_2026-11-02.csv` (5 logs, 11:40–15:26). Compare at the **same top-cell voltage** — spread grows on the charge knee, so mid-SOC readings hide imbalance.

| Pack | Cycles | Δ at rest ~3.32V | Δ at rest, top cell ~3.545V | Runner cell(s) (mV above pack min at peak) | Low cell(s) |
|---|---|---|---|---|---|
| CST | 16 | 1 mV | 40–43 mV | #8 +55, #5 +52 | #16, #15 (never bled) |
| M1 | 265 | 3 mV | — | #12 +42 | #3 |
| S1 | 294 | 3 mV | — | #13 +45, #16 | #7 |
| S2 | 308 | 5 mV | 66 mV (@3.592V) | **#15 +115 (3.649V, OVP trip at ≥56.8V)**, #13 +66, #10 +57, #14 +53 | #1 |

Notes:
- At 56.4V charge, S2 #15 peaks 3.60–3.61V (~40mV under OVP). OVP trip 3.65V, release ~3.38V.
- CST (Pace) bleeds cells 1–14 together, leaving only #15/#16; ~3 mV improvement per 1.5 h at rest. Balancer too weak to show as a voltage drop on 324Ah.
- Gentai balancing was charge-only at baseline (FW 0x0A ignores register 0x2D; balance mode lives in ES-UP `0x1C7C`, see Settings changes); start 3.400V, delta 8mV.

**Better** = smaller Δ at the same top-cell voltage, lower S2 #15 peak, CST #15/#16 closer to mean. **Worse** = rising Δ, new runner cells, or S2 #15 tripping at the current charge voltage (56.4V from 2026-11-17 to 2026-12-06; 57.6V, then 57.2V on 2026-12-07; 57.8V then 58.0V on 2026-12-08, back to 56.4V ~14:28).

## Settings changes (Gentai ES-UP, via `jbd_config`)

Original values were read from all three packs over BLE before any change. To revert, use `jbd_config.esup_set` for full-charge settings and balance mode, `jbd_config.esup_set_gain` for current gains, or the corresponding HA entities.

| Date | Pack(s) | Setting | Original | New | Result |
|---|---|---|---|---|---|
| 2026-11-07 ~11:00 | M1, S1, S2 | Full charge voltage `FullAdjustV` (`0x1C0C`) | 56.80 V | 56.00 V | First 100% SOC reset on 2026-11-07 16:09 (all packs) |
| 2026-11-07 ~11:00 | M1, S1, S2 | Full charge current `FullAdjustC` (`0x1C0E`) | 15.00 A | 2.00 A | Same |
| 2026-11-07 11:07 | S2 only | Balance mode (`0x1C7C`) | 0 = charge | 1 = static | Balances while charging and at rest, stops on discharge (34.7 min on 2026-11-07 vs 17.5 min S1) |
| 2026-11-14 14:17 | Inverter (HMI) | Max charge voltage | 56.4 V | 56.8 V | Step 1 of 0.4 V increments (ceiling 57.2 V, see 11-06 OVP test). Changed after the 11-14 full charge (S2 max Δ 19 mV, #15 peak 3.553 V). Projected S2 #15 peak ~3.60 V. At 14:21 (packs full, ~0 A): pack ~56.9–57.0 V, S2 #15 3.578, S1 #13 3.567, M1 #12 3.564, CST #8 3.568 |
| 2026-11-14 14:24 | Inverter (HMI) | Max charge voltage | 56.8 V | 57.2 V | Step 2, set 7 min after step 1 (no multi-day check at 56.8 V). This is the ceiling: highest setting without OVP trips in the 11-06 test (M1/S1 3.619, CST 3.607). Expect CST cell-OV warning (3.60 V alarm) |
| 2026-11-17 16:02 | Inverter (HMI) | Max charge voltage | 57.2 V | 57.6 V | Step 3, set with packs already full (~0 A). Above the 11-06 ceiling (57.6 V tripped M1/S1/CST then, S2 at 56.8 V). At 16:08: pack 57.7–57.8 V, peaks CST #8 3.629, M1 #12 3.626, S1 #13 3.628, S2 #15 3.625; Δ CST 35, M1 21, S1 21, **S2 12 mV**. No faults. Revert to 57.2 V if any pack trips cell OVP (3.65 V) |
| 2026-11-17 16:00:57 | S1 only | Balance mode (`0x1C7C`, set via ES-UP, verified) | 0 = charge | 1 = static | Same as S2 since 11-07. M1 stays in charge mode as the reference |
| 2026-11-17 16:19:11 | M1 only | Balance mode (`0x1C7C`, set via ES-UP, verified) | 0 = charge | 1 = static | All three Gentai packs now static (no charge-mode reference left; packs well matched: Max Δ 11-17 M1 21, S1 21, S2 12 mV) |
| 2026-11-17 ~16:25 | Inverter (HMI) | Max charge voltage | 57.6 V | 56.4 V | Back to long-term setting to reduce cell stress: at 57.6 V all peaks ~3.63 V (CST above its 3.60 V alarm). 11-17 peaks: CST #8 3.629, M1 #12 3.626, S1 #13 3.628, S2 #15 3.625; Max Δ CST 40, M1 21, S1 21, S2 12 mV. Compare future Max Δ with the 56.4 V days (11-07 to 11-10). Optional monthly top-check day at 57.2 V |
| 2026-11-26 08:16 | S2 only | Discharge current gain (`0x3800`+4, written at `0x3802` in DV/DP mode, verified) | 10710 | 10320 | S2 SOC drift: full-charge corrections 11-10 to 11-17 were 5.7% of discharged Ah vs M1 2.6%, S1 1.6%; S2 read ~4% more than M1/S1 when discharging but matched them when charging. Charge gain 10714 unchanged (M1 10585/10567, S1 10593/10563). Likely a zero offset (~0.1 A), so heavy discharge may now read 2–3% low. Revert: write 10710. Check the next full-charge correction (expect ≤ M1's) |
| 2026-11-26 08:30 | S2 only | Charge current gain (`0x3800`+0, written at `0x3800` in DV/DP mode, verified) | 10714 | 10320 | User request to match the other packs, whose charge and discharge gains are nearly equal. Expect S2 to now read ~3.7% low on charge, so watch for the drift to come back in the other direction (SOC under-reads charge and hits 100% late, giving a positive full-charge correction). Revert: write 10714 |
| 2026-11-26 08:48 | S2 only | Charge gain 10320 → **10714** (restored) and discharge gain 10320 → **10250**, written via pinned address 3 and verified | 10320 / 10320 | 10714 / 10250 | Full analysis of BMS counters 11-09 to 11-25 (about 590 Ah charge and 640 Ah discharge per pack, split by current direction). S2 vs the M1/S1 mean: charge ×1.001 (per-period range 0.988–1.018), discharge ×1.045 (range 1.034–1.051). The discharge excess is about +0.1 A whatever the current (an offset); 10710 ÷ 1.045 ≈ 10250. Live check: after charge 10320, S2 read ×0.984 of M1/S1 on charge (under-read), so it was restored. The inverter current (1 A steps, +1.3 to +1.8 A offset) can't resolve S2 on its own. Check: S2 discharge Ah ≈ M1/S1 and its next full-charge correction ≈ M1/S1's. Original values: 10714 / 10710 |
| 2026-11-27 08:24 | M1 only | Discharge current gain (`0x3800`+4, written at `0x3802` in DV/DP mode, pinned address 1 and freshly verified) | 10567 | 10410 | Provisional S1-relative calculation from 3,367 shared 5-minute discharge bins (Nov 5–27): M1 logged 1.48% more discharge than S1. Assumes equal actual current and S1 as reference. The period-based estimate varied (~10350–10440); monitor the next full-charge correction before further gain changes. |
| 2026-11-30 17:22:17 | M1 only | Charge current gain (`0x3800`+0, pinned address 1) | 10585 | 10700 | S1-relative recalibration. The HA service request timed out, but a fresh direct ES-UP read and the HA entity confirmed 10700. |
| 2026-11-30 17:24:38 | M1 only | Discharge current gain (`0x3800`+4, pinned address 1) | 10410 | 10346 | S1-relative post-reset Ah estimate; write verified. |
| 2026-11-30 17:25:28 | S2 only | Charge current gain (`0x3800`+0, pinned address 3) | 10714 | 10730 | S1-relative post-reset estimate; write verified. |
| 2026-11-30 17:25:50 | S2 only | Discharge current gain (`0x3800`+4, pinned address 3) | 10250 | 10200 | S1-relative whole-period estimate, rounded from ~9950 due to load-band spread; write verified. |
| 2026-11-30 17:58 | M1 only | Charge current gain (`0x3800`+0, pinned address 1) | 10700 | 10699 | Set to the full-reset Ah-counter estimate; fresh ES-UP read verified. |
| 2026-11-30 17:59 | M1 only | Discharge current gain (`0x3800`+4, pinned address 1) | 10346 | 10348 | Set to the full-reset Ah-counter estimate; fresh ES-UP read verified. |
| 2026-11-30 17:59 | S2 only | Charge current gain (`0x3800`+0, pinned address 3) | 10730 | 10731 | Set to the full-reset Ah-counter estimate; fresh ES-UP read verified. |
| 2026-11-30 17:59 | S2 only | Discharge current gain (`0x3800`+4, pinned address 3) | 10200 | 9926 | Set to the full-reset Ah-counter estimate; fresh ES-UP read verified. This is about 2.7% below the earlier >2 A estimate (~10200); monitor before further changes. |
| 2026-12-06 ~13:45 | M1 only | Charge current gain (`0x3800`+0, pinned address 1) | 10699 | 10772 | Based on two full-to-full cycles (2026-11-27 to 12-05 and 12-05 to 12-06), converted to the gains in force, using S1 as reference (about 275 Ah charge and 268 Ah discharge per pack): M1 charge read 0.7% below S1 and was consistent across the periods (10766–10792). Write verified. |
| 2026-12-06 ~13:45 | M1 only | Discharge current gain (`0x3800`+4, pinned address 1) | 10348 | 10294 | Same data: M1 discharge read 0.5% above S1, with the periods ranging 10247–10377. Write verified. |
| 2026-12-06 ~13:45 | S2 only | Charge current gain (`0x3800`+0, pinned address 3) | 10731 | 10939 | Same data: S2 charge read 1.9% below S1 in every period (implied 10893–11111). S2 discharge left at 9926 (already within 0.1% of S1 overall). Write verified; check the next full-cycle nets and reset corrections. |
| 2026-12-07 | Inverter | Max charge voltage | 56.4 V | 57.6 V | Set by the user; no BMS change. 57.6 V was tried on 2026-11-17 and reverted after about 25 minutes because all peaks reached ~3.63 V (CST above its 3.60 V alarm). Compare the next full charges' peaks and Max Δ with the 11-17 and 56.4 V days, and check that no pack trips cell OVP (3.65 V). |
| 2026-12-07 ~16:30 | Inverter | Max charge voltage | 57.6 V | 57.2 V | Lowered by the user, no BMS change. 57.2 V is the 11-06 test ceiling (M1/S1 3.619, CST 3.607); on 11-14 it was only briefly set. Compare the next full charge's peaks and Max Δ with the 11-17 and 56.4 V days. |
| 2026-12-08 07:09 | M1 only | Discharge current gain (`0x3800`+4, pinned address 1) | 10294 | 10400 | Overnight discharge 2026-12-07 17:00 to 12-08 07:00 (S1 as reference, 10 s grid): M1 read 3.4% less discharge than S1 (35.2 vs 36.3 Ah on the counters), about 1.6% less above 2 A, with the rest a low-current offset a gain can't fix. CST's drop (about 36.7%) is close to S1's 36.3%. Set partway to 10400 (full correction would be about 10450); write verified in a fresh ES-UP session. Charge on 2026-12-07 was within 1% of S1, so the charge gain is unchanged. |
| 2026-12-08 07:09 | S2 only | Discharge current gain (`0x3800`+4, pinned address 3) | 9926 | 10200 | Same night: S2 read 4.5% less discharge than S1 (34.8 vs 36.3 Ah), about 5% less above 2 A. This conflicts with the earlier estimate behind 9926, so it was set partway to 10200 (full correction would be about 10450); write verified. Check the next full discharge and full-charge reset correction. |
| 2026-12-08 11:31 | S2 only | Discharge current gain (`0x3800`+4, pinned address 3) | 10200 | 10350 | Refined from the same overnight discharge by current band vs S1: S2 reads about 3.6% low at 3 A and above (implies ~10290), about 7–10% low at 1.5–3 A, and at or above S1 below 1.5 A, so no single gain fits every band. 10350 sits between the loaded-range fit (~10290) and the 2 A-and-above and whole-night fits (~10390–10460); write verified. M1 kept at 10400 (matches S1 at 3 A and above; the shortfall at lower current is an offset). Recheck after the next full discharge. |
| 2026-12-08 ~14:15 | Inverter | Max charge voltage | 57.2 V | 57.8 V | Set by the user, no BMS change, after advice against going above 57.2 V. At 57.2 V (14:15) the packs sat at 57.33–57.43 V with peaks CST #8 3.591, M1 #12 3.592, S1 #4 3.591, S2 #15 3.599 V (S2 about 50 mV under the 3.65 V OVP trip; Max Δ 13–26 mV). Risk: 57.6 V tripped M1/S1/CST on 11-06 and put every peak at about 3.63 V on 11-17 (CST above its 3.60 V alarm). Watch S2 #15 and the CST alarm on the next full charge; revert to 57.2 V or 56.4 V if any pack trips OVP. |
| 2026-12-08 ~14:22 | Inverter | Max charge voltage | 57.8 V | 58.0 V | Test by the user: whether the inverter can return to BMS communication, because the Gentai BMS requests a 58.4 V charge voltage (16 × 3.65 V, the cell OVP trip). Result by 14:25: pack 58.14–58.17 V (CST, S1); peaks S2 #15 **3.653 V** (14:23:56, above the 3.65 V OVP trip, then fell back), CST #8 3.646 V, S1 #13 3.643 V, M1 #12 3.640 V. Max Δ today CST 28, S2 22, M1 16, S1 14 mV. Reset order today: CST 14:12:09 (+3.46 Ah), S2 14:15:25 (+2.24), M1 14:15:51 (+2.44), S1 14:17:25 (+2.65), at 57.2 V. |
| 2026-12-08 ~14:28 | Inverter | Max charge voltage | 58.0 V | 56.4 V | Reverted by the user after the test. Conclusion: a 58.4 V BMS charge request would take cells to or past the 3.65 V OVP trip, so BMS communication needs the Gentai charge-voltage limit lowered to about 56.4–57.2 V (or the inverter must clamp it) first. |
| 2026-12-09 09:10 | M1 only | Discharge current gain (`0x3800`+4, pinned address 1) | 10400 | 10570 | Overnight discharge 2026-12-08 17:00 to 12-09 06:30 vs S1 (counter drop 35.2 vs 35.8 Ah, integrated current ratio 0.984): M1 read about 1.6% low. New gain = 10400 / 0.984. First write attempt returned no ES-UP reply and changed nothing; the retry was verified in a fresh session. Final SOC spread was 60–61% (CST 60, M1 61, S1 60, S2 60). |
| 2026-12-09 09:10 | S2 only | Discharge current gain (`0x3800`+4, pinned address 3) | 10350 | 10210 | Same night: S2 read about 1.4% high vs S1 (36.3 vs 35.8 Ah, integrated ratio 1.013). New gain = 10350 / 1.014; write verified. The mid-night SOC gap between CST and the Gentai packs (up to ~9 points at 01:00) is current sharing, not a gain error: CST carried the whole load while the Gentai packs sat near 0 A, and it had closed by about 05:00. Recheck after the next overnight discharge. |

## Current Gain Table — live read 2026-12-09 09:11 (+08)

Read-only `jbd_config.esup_read` of the live ES-UP gain blocks via HA, using each pack's pinned address (M1=1, S1=2, S2=3), confirmed the final values below. All the latest writes were also verified in fresh ES-UP sessions, and the live gain entities were read back on 2026-12-09 09:11 after the last writes.

| Pack | Original charge / discharge | Gain changes, date/time (+08) | Live charge / discharge |
|---|---:|---|---:|
| M1 | 10585 / 10567 | 2026-11-27 08:24 — discharge 10567 → 10410<br>2026-11-30 17:22 — charge 10585 → 10700<br>2026-11-30 17:24 — discharge 10410 → 10346<br>2026-11-30 17:58 — charge 10700 → 10699<br>2026-11-30 17:59 — discharge 10346 → 10348<br>2026-12-06 ~13:45 — charge 10699 → 10772<br>2026-12-06 ~13:45 — discharge 10348 → 10294<br>2026-12-08 07:09 — discharge 10294 → 10400<br>2026-12-09 09:10 — discharge 10400 → 10570 | 10772 / 10570 |
| S1 | 10593 / 10563 | No gain changes | 10593 / 10563 |
| S2 | 10714 / 10710 | 2026-11-26 08:16 — discharge 10710 → 10320 (trial)<br>2026-11-26 08:30 — charge 10714 → 10320 (trial)<br>2026-11-26 08:48 — charge restored to 10714; discharge set to 10250<br>2026-11-30 17:25 — charge 10714 → 10730<br>2026-11-30 17:25 — discharge 10250 → 10200<br>2026-11-30 17:59 — charge 10730 → 10731<br>2026-11-30 17:59 — discharge 10200 → 9926<br>2026-12-06 ~13:45 — charge 10731 → 10939<br>2026-12-08 07:09 — discharge 9926 → 10200<br>2026-12-08 11:31 — discharge 10200 → 10350<br>2026-12-09 09:10 — discharge 10350 → 10210 | 10939 / 10210 |

The 2026-11-30 gain changes use data from the 2026-11-27 full-charge reset through 17:20 (+08), before the writes, and assume S1 is accurate with equal actual current sharing. The reset-period Ah-counter estimates were approximately M1 10700/10350 and S2 10730/9930 (charge/discharge). S2's 9926 discharge setting follows the full-period estimate and is about 2.7% below the earlier paired-bin estimate above 2 A (~10200); the disagreement remains a reason to monitor the next full-charge cycle before making another adjustment.

The 2026-12-06 changes (M1 charge and discharge, S2 charge) use S1-referenced totals from the 2026-11-27 to 12-05 and 12-05 to 12-06 full-to-full cycles. S1 is not independently verified, so check the next cycle's reset corrections and net Ah before any further change. The 2026-12-02 to 12-05 captures in `HISTORY.md` used the previous gains (M1 10699/10348, S2 10731/9926).

The 2026-12-09 discharge changes (M1 10570, S2 10210) come from the 2026-12-08 evening to 12-09 morning discharge vs S1 (M1 about 1.6% low, S2 about 1.4% high); check the next overnight discharge. The 2026-12-08 discharge changes (M1 10400, S2 10200 then 10350) come from one overnight discharge compared with S1 (S1's drop matches CST's within about 0.4%). M1 and S2 show current-dependent errors (M1 reads 0.1–0.3 A low below about 3 A; S2 is about 3.6% low above 3 A), so the values were set between the loaded-range and whole-night fits, so check the next full discharge before any further change. The 2026-12-06 and 12-07 captures used the previous discharge gains (M1 10294, S2 9926; the 12-08 morning discharge also ran on those).

Unchanged on all three packs: balance start 3400 mV, balance delta 8 mV, Cell Full 3600 mV, sleep 3000/2880 mV, RS485 protocol 6, CAN 0. Inverter: charge 56.4 V (since 2026-12-08 ~14:28 after a 57.8 V then 58.0 V test; 57.2 V from 2026-12-07 ~16:30; 57.6 V earlier that day; 56.4 V from 2026-11-17 ~16:25), stop charge 2 A, recharge 53.6 V. Balance mode: M1, S1 and S2 static.
