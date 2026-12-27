# P07 · Continuum campaign archive

[Paper 7](PAPER_7_CONTINUUM.md) · [Seven-stop portrait strip](H00_H12.webp) · [Epoch 6 showcase](EPOCH6_SHOWCASE_GRID.webp) · [Frame timings](FRAME_SPANS.webp)  
[Verified Epoch 5–6 CSV](verified_results.csv) · [Evidence for all six epochs](evidence.json)

**131 Apple M4 Metal profiles, 8,145 frames, zero timestamp discrepancies.** The census covers 126 `metal/*.json` files and five earlier Epoch 1 profiles in `renders/`. The M12.5 baseline is separate. The CSV retains all 46 late profiles, including retries. Eleven were quiet and 35 contended. Every contention flag agrees with the 1.10 ms rule. The raw files retain only the before and after control summaries. Resolution comes from archived stills or the single-subject protocol.

| Finding | Limit |
|---|---|
| D06 → D08 dressed median fell from 15.24 to 7.61 ms in quiet f32 runs. The same 52.25 KiB of assets fed both. | 2.00× across the full runs, 1.99× at matching clock values. The sculpt changed. D08 p95 was 10.063 ms against 9 ms. |
| M09 ran seven domains on one shader set at 2.35–7.57 ms quiet p50. R06 compiled six briefs under 1.9 KiB each. | R06's 6.71–7.78 ms medians were all contended and half precision. Its gallery tables total 301.8 MB. |
| Q01's 64-spp CPU films gave 71.48% of recorded exits beyond 1.9 mm and 37.46% / 37.58% lower reverse blocker RMSE. | The audit labels the Metal stills 16 spp. No capture receipt or Cinema timing survives. E08 Elder shows a dotted Metal seam absent from the Elba frame. |
| W06 portrait and wide medians were 6.84 and 11.70 ms. F05 retained its pin over a 200,000× field change in CPU replay. | Both camera runs and the zoom trace were contended. F05's 120 frames stop short of the macro endpoint. D07 totals 54,914 B, or 53.63 KiB including source. |

**Release status.** The [final audit](../audit/EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md) rated E08 Elba and W06 wide 7.6/10 each. No Epoch 5 or 6 lane met the combined review and timing protocol. Q02's six hash-pinned modules and the two engine forks remain staged. P07 touched no tracked files and ran no GPU commands.

**Verification.** From the checkout root, run `bash out/campaign_12h_continuum_frontier/epoch_6/P07_paper_synthesis_and_montage/run.sh rebuild.py --check`. The [reproduction guide](PAPER_7_CONTINUUM.md#8-reproduction) covers dependencies, input paths and exact-byte comparison.
