# The Invisible Queue

**Efficiency, Commitment, and Fairness in On-Demand Food Delivery**

This repository reproduces an observational study of delivery order in 73,867 episodes where one courier held two picked-up orders. It contains code, public aggregate results, Table 1, and the final V4 Figures 1–3. Raw and order-level data are excluded.

## Data

Download the four original CSV files from the [Meituan INFORMS TSL Research Challenge](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge), subject to its [data licence](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/License.txt). Put these files directly in the repository root:

```text
all_waybill_info_meituan_0322.csv
courier_wave_info_meituan.csv
dispatch_rider_meituan.csv
dispatch_waybill_meituan.csv
```

Do not commit these files. See [the data dictionary](docs/data_dictionary.md) for variables and construction rules.

## Environment and reproduction

Use Python 3, R, and the package versions recorded in [requirements.txt](requirements.txt) and [r-packages.txt](r-packages.txt). The final figures require Arial to be installed on the system; the font file is not redistributed. On macOS the script writes vector PDFs with Quartz; on other systems it uses Cairo PDF. The PNGs are 4252 × 3189 pixels at 600 dpi, corresponding to a 180 × 135 mm canvas.

After installing the dependencies and placing the four CSVs above, run from the repository root:

```sh
sh run_all.sh
```

The command checks the raw files, constructs the two-order sample, calculates Phase 3 summaries and courier-clustered intervals, cross-fits delivery-time functions by courier, fits the joint choice models, and writes Table 1 and the final figures. Intermediate order-level data stay under ignored `data/` directories.

| Output | Generating code | Public result |
| --- | --- | --- |
| Two-order episodes | `src/01_audit_raw.py`, `02_build_pairs.py` | Generated locally in `data/processed/` |
| Figure 1 and Figure 2 statistics | `src/05_phase3_revision_analysis.R`, `08_phase3_final_analysis.R` | Aggregate tables in `outputs/phase3_revision/` |
| Figure 3 statistics and Table 1 | `src/phase4_build_dataset.py`, `src/phase5_run.sh` | Aggregate tables and Table 1 in `outputs/phase5/` |
| Final Figures 1–3 | `src/10_figures_v4.R` | `outputs/figures/figure01–03.{png,pdf}` |

After the statistical tables have been generated, rerun only the final artwork with `Rscript src/10_figures_v4.R`. The final [English figure captions](outputs/figures/figure_captions.md) describe the data, uncertainty and interpretive limits. The Figure 2d cumulative-distribution confidence intervals are calculated from the original episodes in `src/05_phase3_revision_analysis.R` using courier-clustered standard errors at each one-minute threshold; the final drawing renders those existing intervals as steps. No new statistic is estimated by the V4 plotting script. `set.seed(4000)` is recorded in that analysis script; this interval calculation itself uses no random resampling.

## Availability and acknowledgement

The public files include code, variable definitions, aggregate source data, model summaries, figures and captions. Meituan raw data and order-level derived records must be obtained or generated locally and are not redistributed. The Meituan data licence is separate from any licence for this repository's code; no code licence is asserted here.

This research was supported by data provided by Meituan.
