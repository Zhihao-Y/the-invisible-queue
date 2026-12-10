# The Invisible Queue

**Efficiency, Commitment, and Fairness in On-Demand Food Delivery**

This repository reproduces an observational study of which of two already picked-up orders is delivered first by the same courier. It compares distance efficiency, the platform's promised arrival times, and first-come-first-served order seniority. The data identify the implemented delivery order, not the courier's private motives or the platform's objective function. Predicted outcomes for an unchosen delivery sequence are model-based and cannot be observed directly.

## Data and terms of use

The source is the [Meituan–INFORMS TSL Research Challenge](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge), whose [data license](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/License.txt) states CC BY-NC 4.0, noncommercial use and no redistribution of the dataset without permission. Obtain the files from Meituan yourself. This repository contains no source CSVs or order-level analytical data. The source archive and three companion CSVs are:

| Official download | File expected at repository root |
|---|---|
| [Waybill archive](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/all_waybill_info_meituan_0322.csv.zip) | Extract `all_waybill_info_meituan_0322.csv` |
| [Courier waves](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/courier_wave_info_meituan.csv) | `courier_wave_info_meituan.csv` |
| [Dispatch riders](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/dispatch_rider_meituan.csv) | `dispatch_rider_meituan.csv` |
| [Dispatch waybills](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/dispatch_waybill_meituan.csv) | `dispatch_waybill_meituan.csv` |

The referenced upstream `main` commit is [`1f9b4288cee5a78d1e5da007fc306bbaa662fc6d`](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/commit/1f9b4288cee5a78d1e5da007fc306bbaa662fc6d). The local *extracted* CSVs used for the supplied results have these SHA-256 checksums; they are not checksums of Meituan's compressed archive:

```text
1d31aac21e17c11aec6ab0033d4040c03aea5bab1dfd60aa11e74d766bbd2c04  all_waybill_info_meituan_0322.csv
8f8a4c2f3761f7fcb5c645c926e6ae4272650200c36028480ad6f223cced5b5a  courier_wave_info_meituan.csv
71007a5c72198e31b907eaa1685633d2de910d8f9fbe276e8e5200bc2a9a6d3a  dispatch_rider_meituan.csv
90a395115b707fa720a44a1cfb54b71bd5669c180d684a2c54e211650ad9e1a8  dispatch_waybill_meituan.csv
```

The upstream commit identifies the repository state consulted for documentation. Exact byte identity between that commit's archive and the four local extracted CSVs has **not** been independently established. Check your local files with `shasum -a 256 <filename>` before comparing reproduced numbers.

## Environment

The results were produced with Python 3.13.5 and R 4.5.3. Python package versions are pinned in `requirements.txt`; the observed R package versions are in `r-packages.txt`. Install the Python environment with:

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
```

Install the eight R packages listed in `r-packages.txt` with `install.packages()` in R. If `svglite` is in a nonstandard R library, set `CEC4000_R_LIB` to that library path. This variable is optional when all packages are in the default R library. R package versions document the tested environment; they are not an automated lockfile.

## Reproduce

After placing the four extracted CSVs at the repository root, run from that root:

```sh
sh run_all.sh
```

The pipeline audits the raw files; builds the strict two-order episodes; runs the final Phase 3 descriptive and dynamic-priority analyses; cross-fits delivery-time functions and constructs the Phase 4 analytical variables; fits the M1–M4 choice models; performs the lightweight prediction-error sensitivity analysis; and generates Table 1 and Figures 1–3. It writes private row-level intermediates under `data/processed/` and private model caches under `outputs/phase3_revision/diagnostics/` and `outputs/phase5/models/`. These paths are ignored by Git. An input check stops immediately if a source CSV is missing.

To run modules separately, use the commands in `run_all.sh` in order. For a Figure 1/2 redraw after Phase 3 tables exist, run `Rscript src/09_phase3_final_figures.R`. For Phase 5 after the Phase 4 Parquet exists, run `sh src/phase5_run.sh`; for a Figure 3 redraw from cached numeric source tables, run `Rscript src/phase5_figure03.R outputs/phase5`. Set `PYTHON_BIN` if your Python executable is not `python3`.

| Stage | Main scripts | Principal outputs |
|---|---|---|
| Raw audit and episodes | `01_audit_raw.py`, `02_build_pairs.py`, `03_spotcheck.py` | Private episode table; audit counts |
| Descriptive and dynamic priority | `05_phase3_revision_analysis.R`, `08_phase3_final_analysis.R`, `09_phase3_final_figures.R` | Figures 1–2; aggregate source tables |
| Analytical variables | `phase4_build_dataset.py` | Private Phase 4 Parquet; variable dictionary |
| Joint models and sensitivity | `phase5_models.py`, `phase5_derived.py`, `phase5_prediction_sensitivity.py`, `phase5_package.py`, `phase5_figure03.R` | Table 1; Figure 3; aggregate source tables |

The detailed official-field and episode definitions are in [`docs/data_dictionary.md`](docs/data_dictionary.md); Phase 4 variable definitions, units and construction sources are in [`outputs/phase4/phase4_variable_dictionary.csv`](outputs/phase4/phase4_variable_dictionary.csv). The scripts retain fixed seeds, courier-grouped five-fold validation, no-intercept A/B-symmetric choice models and rider-clustered uncertainty estimates. See the model specification JSON and full coefficient CSV under `outputs/phase5/`.

## Repository layout and outputs

```text
README.md, requirements.txt, r-packages.txt, run_all.sh
docs/data_dictionary.md
src/                         # ordered analysis and figure scripts
tests/                       # episode and Phase 3 accounting tests
outputs/phase3_revision/     # final Figures 1–2 and aggregate tables
outputs/phase4/              # variable dictionary and prediction diagnostics
outputs/phase5/              # Table 1, Figure 3, coefficients and source tables
data/processed/              # generated locally; never published
```

Committed figure source data contain aggregate bins, probabilities, model boundaries and intervals. The two order-level tables and the single-case geometry used to build Figure 1 are **not** committed; Figure 1 can be regenerated locally from the official inputs. The published outputs are supplied for comparison, while the scripts and licensed source data provide the full reproduction path.

## Availability, citation and acknowledgment

Code and shareable aggregate results are available in this repository. Raw Meituan data must be obtained under the [upstream data license](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/blob/main/License.txt); individual-order derived data are not distributed. The code license and manuscript author list are pending the authors' decision; the data license does not automatically license this code. When citing the study, use the final paper citation once available and cite the [Meituan challenge data source](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge). No paper DOI is asserted here.

This research was supported by data provided by Meituan.
