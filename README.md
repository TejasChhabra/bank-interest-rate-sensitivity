# Bank Interest-Rate Sensitivity: Income, Expense and ROA Betas of US Banks

An empirical banking project. It asks **how sensitive US commercial banks' interest income, interest expense and profitability are to changes in the federal funds rate**, how that sensitivity varies across banks, how it shows up in stock returns, and whether its distribution changed as US banking consolidated between 1984 and 2008.

Banks that pass only a small share of policy-rate changes through to their deposit rates (a low *expense beta*) earn a deposit franchise. The literature on the deposits channel argues that such banks match this with low *income betas*, which hedges their net interest margin against interest-rate risk. This project measures these betas bank by bank from regulatory filings and tests that relationship.

## What the code does

**Part I: bank betas and the cross-section** (`01_bank_betas_cross_section.do`)

1. **Data audit and cleaning.** Quarterly Call Reports, 1984–2017: checks the identifiers, maps missing values, removes impossible values, converts year-to-date flows into quarterly flows, winsorises, and restricts the sample to commercial banks. Produces summary statistics and industry trend figures (number of banks, size distribution, growth, bank rates against the fed funds rate).
2. **Bank-level betas.** For each bank, regresses quarterly changes in interest income/assets, interest expense/assets and ROA on changes in the fed funds rate (with minimum-observation and minimum-variation rules) to get income, expense and ROA betas.
3. **Cross-sectional tests.**
   - **3A:** income beta on expense beta.
   - **3B:** ROA beta on expense beta, with and without size controls and binned scatter plots.
   - **3C:** links banks to CRSP through the bank–CRSP linking table, builds a monthly panel of listed bank holding companies, and relates stock returns to bank characteristics and betas.

**Part II: betas over time and consolidation** (`02_beta_windows_decomposition.do`)

- Re-estimates betas by bank within three windows (1984–93, 1994–2001, 2002–08).
- Compares the distribution of betas across windows.
- Decomposes the change in the asset-weighted mean beta into a within-bank component and a reallocation (consolidation) component.

## How to run

1. Open `2. Code Files/00_master.do`.
2. Set `global base` to the project folder. All other paths are built from it.
3. Set `global install_packages 1` if the SSC packages below are not installed.
4. Run the master file. It runs Part I and then Part II, from the raw files to every table and figure. Part II reads `Bank_Quarter_Final_Data.dta`, which Part I saves, so Part I must run first at least once.

A full run takes about 50 minutes (about 28 for Part I and about 20 for Part II).

### Parameters (set in `00_master.do`)

| Global | Default | Meaning |
|---|---|---|
| `run_q1`, `run_q2` | 1, 1 | Run Part I / Part II (1) or skip (0) |
| `q1_minobs`, `q1_minsd` | 20, 0.10 | Part I betas: minimum usable quarters per bank; minimum SD of quarterly fed funds changes (pp) |
| `q2_run_estimation` | 1 | 1 = estimate the bank-window betas; 0 = reuse the saved `bank_window_betas.dta` |
| `q2_minobs`, `q2_minsd` | 16, 0.10 | Same rules applied within each window |
| `install_packages` | 0 | 1 = install the SSC packages |

### Requirements

- Stata 17 or later
- SSC packages: `winsor2`, `runby`, `estout`, `binscatter`, `ftools`, `reghdfe`

## Folder structure

```
2. Code Files/     00_master.do, 01_bank_betas_cross_section.do, 02_beta_windows_decomposition.do
3. Raw Data/       (not included) callreports_1984_2017.dta, FedFunds.csv,
                   Bank_and_CRSP_Linking_Table.csv, CRSP_Monthly_Stock_File.csv
4. Clean Data/     (not included) datasets written by the code
5. Latex/Figures/  figures (.png)
5. Latex/Tables/   regression and summary tables (.tex)
```

The code does not create folders, so `4. Clean Data`, `5. Latex/Figures` and `5. Latex/Tables` must exist.

> **Data are not included.** The Call Reports extract is over 100 MB and the CRSP stock file is licensed through WRDS. Fed funds data are available from FRED. Place the four raw files in `3. Raw Data/` to reproduce the results.

## Outputs

| Type | Part I | Part II |
|---|---|---|
| Tables | `tab_summary_stats`, `tab_betas`, `tab_3A_income_on_expense`, `tab_3B_roa_on_expense`, `tab_stock_returns_bank_charact` | `tab_q2_beta_distribution` |
| Figures | `missing_by_variable`, `fig_no_of_banks`, `fig_bank_size`, `bank_growth_trends`, `fig_bank_and_fed_rates`, `fig_beta_hist`, `fig_beta_roa_hist`, `fig_binscatter_3A(_size)`, `fig_binscatter_3B(_size)`, `fig_3C_matched`, `fig_3C_bank_price_index` | `fig_q2_consolidation`, `fig_q2_beta_by_window`, `fig_q2_decomposition` |
| Datasets | `Bank_Quarter_Final_Data`, `bank_betas`, `company_quarter`, `crsp_bank_monthly`, `company_month_panel` | `q2_consolidation_quarterly`, `bank_window_betas`, `q2_window_stats` |
