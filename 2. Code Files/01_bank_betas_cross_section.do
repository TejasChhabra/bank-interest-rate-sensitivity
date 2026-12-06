/* ============================================================
   Bank Interest-Rate Sensitivity - Part I: bank betas and cross-section
   Name - Tejas Chhabra
   Run from "00_master.do",
   which sets the globals and parameters used below.
   ============================================================ */


/************************************************
*** PART I: BANK BETAS AND CROSS-SECTION ****
***********************************************/

use "$raw/callreports_1984_2017", clear 


/************************************************
**PART 1: DATA AUDIT AND DESCRIPTIVE EVIDENCE **
***********************************************/

*** Doing some formatting variables before doing everything else ****************

describe // the qdate variable is formatted correctly and some variables are in a year-to-date format

*** Checking the unique identifies 
isid idrssd qdate // the test goes through. Unique at the bank - quarter level and these two are not missing 
count if missing(year) | missing(quarter) // just crosschecking 
sort idrssd qdate
xtset idrssd qdate



*** MISSING VARIABLES ****

** preliminary check for missing values and creating a table for that 
misstable summarize, all // flags the missing values and negative values 
count if missing(bank_name) // 5 returnees. It is a string variable did not get captured above 

** fixing the missing bank names as we have bank_codes, we can match and rename the variables 
tab idrssd qdate if missing(bank_name)
by idrssd: replace bank_name = bank_name[_n-1] if missing(bank_name) // no missing the name in the 1st observation
count if missing(bank_name)

** Doing a similar matching for charter type and holding compnay ID. If the adjacent quaters (before and after are the same filling that value in) This just reduces the number of missing values

by idrssd: replace charter_type = charter_type[_n-1] if missing(charter_type) & charter_type[_n-1] == charter_type[_n+1]
by idrssd: replace bhc_id = bhc_id[_n-1] if missing(bhc_id) & bhc_id[_n-1] == bhc_id[_n+1]

** Graphing the extent of missing values pre 2001 and post 2001 as a few variables were introduced in 2001

set scheme s1color

foreach period in pre post {
    preserve
    if "`period'" == "pre" {
        keep if year < 2001
        drop ave_mbs ave_securities interest_income_treasury_agency interest_income_other_securities interest_income_mbs
        local ttl "(a) 1984-2000"
    }
    else {
        keep if year > 2000
        local ttl "(b) 2001-2017"
    }

    ds idrssd qdate year quarter bank_name, not
    local vars `r(varlist)'
    local k = 0
    foreach var of local vars {
        local ++k
        gen byte miss_`k' = missing(`var')
    }
    collapse (mean) miss_*
    xpose, clear varname
    rename v1 pct_missing
    replace pct_missing = pct_missing * 100

    gen varname = ""
    local k = 0
    foreach var of local vars {
        local ++k
        replace varname = "`var'" if _varname == "miss_`k'"
    }

    quietly summarize pct_missing
    local top = r(max) * 1.3
    graph hbar pct_missing, ///
        over(varname, sort(1) descending label(labsize(vsmall))) ///
        blabel(bar, format(%4.2f) size(vsmall)) ///
        ytitle("% of bank-quarters missing", size(small)) ///
        yscale(range(0 `top')) ylabel(, labsize(small)) ///
        title("`ttl'", size(medium)) ///
        graphregion(color(white)) plotregion(color(white)) name(miss_`period', replace)
    restore
}

graph combine miss_pre miss_post, cols(2) xsize(12) ysize(6) graphregion(color(white))
graph export "$figures/missing_by_variable.png", replace width(2000)



***************** Remove the unrealistic Numbers *****************
local flow interest_income interest_expense salary_expense interest_income_securities interest_income_mbs interest_income_other_securities interest_income_treasury_agency 
foreach v of local flow {
    replace `v' = . if `v' < 0 
}

foreach v in ave_asset total_asset {
    replace `v' = . if `v' <= 0
}


************** Changing the Year to Date to Quarter Variables ****************

xtset idrssd qdate 

local old  interest_income interest_expense net_income salary_expense interest_income_securities interest_income_mbs interest_income_other_securities interest_income_treasury_agency

local new quat_interest_income quat_interest_expense quat_net_income quat_salary_expense quat_interest_income_securities quat_interest_income_mbs quat_interest_income_other_sec quat_int_income_treasury_agy

local n : word count `old'
forvalues k = 1/`n' {
    local v  : word `k' of `old'
    local nv : word `k' of `new'

    gen double `nv' = cond(quarter == 1, `v', `v' - L.`v')

    local lbl : variable label `v'
    label variable `nv' "`=subinstr("`lbl'", "year to date", "single quarter", 1)'"

    * counting the number of missing before/after and negatives created
    count if missing(`v')
    local m0 = r(N)
    count if missing(`nv')
    local m1 = r(N)
    count if `nv' < 0 
}


***************** Remove the unrealistic Numbers Post the Change *****************
local flow quat_interest_income quat_interest_expense quat_salary_expense quat_interest_income_securities quat_interest_income_mbs quat_interest_income_other_sec quat_int_income_treasury_agy
foreach v of local flow {
    replace `v' = . if `v' < 0 
}

* Just doing a quick check
ds idrssd qdate year quarter charter_type bhc_id bank_name, not
local vars `r(varlist)'

foreach var of local vars {
	summarize `var', detail
}

// Keeping the Equity and Net Income negative as that is possible in cases of bankcruptcy and net losses. 

*--------------------------------
* Merging the Fed Rates
*--------------------------------
preserve
import delimited "$raw/FedFunds.csv", clear
rename date date_string
gen date = date(date_string, "YMD")
keep if inlist(month(date), 3, 6, 9, 12)
gen qdate = qofd(date)
format qdate %tq
keep qdate fedfunds
tsset qdate
gen diff_in_fed   = D.fedfunds               // Δf_t
gen diff_in_fed_l1 = L1.diff_in_fed                  // Δf_{t-1}
gen diff_in_fed_l2 = L2.diff_in_fed                  // Δf_{t-2}
gen diff_in_fed_l3 = L3.diff_in_fed                  // Δf_{t-3}
label variable fedfunds "Fed funds rate, quarter-end month (%)"
label variable diff_in_fed  "Change in fed fund rate"
tempfile ffq
save `ffq'
restore

merge m:1 qdate using `ffq', nogen keep(3) // Checked for the match, dropping the additional quarters
xtset idrssd qdate

/*********************************************************
******* Summary Stats and Figures of Trends **************
*********************************************************/

*** Restricting the Sample to Commercial Banks
count if charter_type != 200
drop if charter_type != 200 // drops 8571 Observations: 8,570 non-commercial charters plus 1 bank-quarter with missing charter type

*------------------------------------------------------------------------------
* Creating the Ratio variables (flows / quarterly avg. assets; stocks / end-of-quarter assets)
*------------------------------------------------------------------------------
gen Total_Assets_Million   = total_asset / 1000
gen Interest_Income_Rate     = 400 * quat_interest_income / ave_asset
gen Interest_Exp_Rate     = 400 * quat_interest_expense / ave_asset
gen ROA         = 400 * quat_net_income / ave_asset
gen NIM         = Interest_Income_Rate - Interest_Exp_Rate
gen Equity_Assets_Ratio    = 100 * total_equity        / total_asset
gen Deposit_Assets_Ratio   = 100 * total_deposit       / total_asset
gen Trans_Dep_Assets_Ratio = 100 * transaction_deposit / total_asset
gen Sect_Assets_Ratio   = 100 * securities          / total_asset

label variable Total_Assets_Million   "Total assets (USD million)"
label variable Interest_Income_Rate     "Interest income / Avg. assets (%, ann.)"
label variable Interest_Exp_Rate     "Interest expense / Avg. assets (%, ann.)"
label variable NIM         "Net interest margin (%, ann.)"
label variable ROA         "Return on assets (%, ann.)"
label variable Equity_Assets_Ratio    "Equity / assets (%)"
label variable Deposit_Assets_Ratio   "Deposits / assets (%)"
label variable Trans_Dep_Assets_Ratio "Transaction accounts / assets (%)"
label variable Sect_Assets_Ratio   "Securities / assets (%)"

*------------------------------------------------------------------------------
* Winsorizing Variables to account for extreme values 
*------------------------------------------------------------------------------

local winsorize Interest_Income_Rate Interest_Exp_Rate ROA NIM Equity_Assets_Ratio Deposit_Assets_Ratio Trans_Dep_Assets_Ratio Sect_Assets_Ratio

winsor2 `winsorize', cuts(1 99) by(qdate) suffix(_wins)

* winsor2 overwrites labels with the variable name: restore them
foreach v of local winsorize {
    local lbl : variable label `v'
    label variable `v'_wins "`lbl'"
}
xtset idrssd qdate

*------------------------------------------------------------------------------
* Summary Stats 
*------------------------------------------------------------------------------

local tabvars Total_Assets_Million Interest_Income_Rate_wins Interest_Exp_Rate_wins ROA_wins NIM_wins Equity_Assets_Ratio_wins Deposit_Assets_Ratio_wins Trans_Dep_Assets_Ratio_wins Sect_Assets_Ratio_wins


tempname fh
file open `fh' using "$tables/tab_summary_stats.tex", write replace
file write `fh' "\begin{table}[htbp]\centering" _n
file write `fh' "\caption{Descriptive statistics, bank-quarter level, 1984Q1--2017Q4}\label{tab:sumstats}" _n
file write `fh' "\small" _n
file write `fh' "\resizebox{\textwidth}{!}{%" _n
file write `fh' "\begin{tabular}{l r r r r r r r r r r}" _n "\toprule" _n
file write `fh' " & Obs & Mean & SD & P1 & P10 & P25 & P50 & P75 & P90 & P99 \\" _n "\midrule" _n

foreach v of local tabvars {
    quietly summarize `v', detail
    local lbl : variable label `v'
    local lbl = subinstr("`lbl'", "%", "\%", .)          // escape % for LaTeX
    local lbl = subinstr("`lbl'", "&", "\&", .)          // escape & for LaTeX
    file write `fh' "`lbl'" " & " %12.0fc (r(N))
    foreach s in mean sd p1 p10 p25 p50 p75 p90 p99 {
        file write `fh' " & " %9.2fc (r(`s'))
    }
    file write `fh' " \\" _n
}

file write `fh' "\bottomrule" _n "\end{tabular}}" _n          // closes tabular and resizebox
file write `fh' "\begin{minipage}{0.95\linewidth}\footnotesize \vspace{4pt}" _n
file write `fh' "\textit{Notes:} Commercial banks (charter type 200). Income-statement items are "
file write `fh' "converted from year-to-date to single-quarter values and annualized (\$\times 4\$). "
file write `fh' "Flow ratios use quarterly average assets; stock ratios use end-of-quarter total assets. "
file write `fh' "Ratios are winsorized at the 1st and 99th percentiles within each calendar quarter, "
file write `fh' "so the pooled P1 and P99 reported here lie close to, but not exactly at, the "
file write `fh' "winsorizing bounds. Total assets are not winsorized." _n
file write `fh' "\end{minipage}" _n "\end{table}" _n
file close `fh'

type "$tables/tab_summary_stats.tex"     // Cross - Checking the table output



*------------------------------------------------------------------------------
* Graphical Representation of Trends
*------------------------------------------------------------------------------

set scheme s1color
xtset idrssd qdate

*------------------------------------------------------------------------------
* Using Annual Fed Rates (12 month Average)
*------------------------------------------------------------------------------
tempfile ffy
preserve
    import delimited "$raw/FedFunds.csv", clear
    gen year = year(date(date, "YMD"))
    collapse (mean) ff_avg = fedfunds, by(year)
    save `ffy'
restore

*------------------------------------------------------------------------------
* Quarterly industry series graphs: bank count, size, concentration, ROA, rates
*------------------------------------------------------------------------------
* top-10 banks by total assets in each quarter (charter level, not BHC level)
gen double negta = -total_asset
bysort qdate (negta): gen double top10_ta = total_asset if _n <= 10 & !missing(total_asset)
drop negta
* aggregate ROA uses only banks with both net income and average assets
gen double agg_ni = quat_net_income if !missing(quat_net_income, ave_asset)
gen double agg_aa = ave_asset       if !missing(quat_net_income, ave_asset)
* aggregate deposits/assets uses only banks with both items
gen double agg_dep = total_deposit if !missing(total_deposit, total_asset)
gen double agg_ta  = total_asset   if !missing(total_deposit, total_asset)

preserve
    collapse (count)  nbanks  = idrssd            /* every bank filing that quarter */ ///
             (sum)    tot_ta  = total_asset top10_ta agg_ni agg_aa              ///
                      agg_dep agg_ta                                            ///
             (median) med_ta  = Total_Assets_Million med_roa = ROA_wins         ///
                      med_dep = Deposit_Assets_Ratio_wins                       ///
                      med_inc = Interest_Income_Rate_wins                       ///
                      med_exp = Interest_Exp_Rate_wins                          ///
             (mean)   mean_ta = Total_Assets_Million                            ///
             (first)  fedfunds, by(qdate)                 // same value for every bank in a quarter
    gen t         = year(dofq(qdate)) + (quarter(dofq(qdate)) - 1) / 4
    gen tot_ta_tn = tot_ta / 1e9                  // USD thousands -> trillions
    gen top10_sh  = 100 * top10_ta / tot_ta
    gen agg_roa   = 400 * agg_ni / agg_aa         // annualized, percent
    gen agg_dep_sh = 100 * agg_dep / agg_ta       // percent

    local xopt xlabel(1985(5)2015) xtitle("")
    local gopt graphregion(color(white)) plotregion(color(white))
    local yz   yline(0, lcolor(gs10) lpattern(dash)) ylabel(, angle(0))

    * Figure 1: number of banks
    twoway line nbanks t, lwidth(medthick) `xopt' `gopt' ///
        ytitle("Number of commercial banks") ylabel(, format(%9.0fc) angle(0))
    graph export "$figures/fig_no_of_banks.png", replace width(2000)

    * Figure 2: size and concentration
    twoway line tot_ta_tn t, lwidth(medthick) `xopt' `gopt' ylabel(, angle(0)) ///
        ytitle("USD trillion") title("(a) Industry total assets", size(medium)) name(s1, replace)
    twoway (line med_ta t, lwidth(medthick)) (line mean_ta t, lwidth(medthick) lpattern(dash)), ///
        `xopt' `gopt' yscale(log) ylabel(50 100 250 500 1000 2500 5000, angle(0) format(%9.0fc)) ///
        ytitle("USD million (log scale)") title("(b) Bank size: median and mean", size(medium)) ///
        legend(order(1 "Median" 2 "Mean") rows(1) region(lcolor(white))) name(s2, replace)
    twoway line top10_sh t, lwidth(medthick) `xopt' `gopt' ylabel(, angle(0)) ///
        ytitle("% of industry assets") title("(c) Share of 10 largest banks", size(medium)) name(s3, replace)
    graph combine s1 s2 s3, rows(1) xsize(13) ysize(4.5) `gopt'
    graph export "$figures/fig_bank_size.png", replace width(2000)

    * Figure 4: median rates vs fed funds (quarter-end rate = f_t)
    twoway (line med_inc t, lwidth(medthick)) (line med_exp t, lwidth(medthick)) ///
           (line fedfunds t, lcolor(gs9) lpattern(dash)), `xopt' `gopt' ///
        ytitle("% annualized") ylabel(, angle(0)) ///
        legend(order(1 "Interest income / assets (median)" 2 "Interest expense / assets (median)" ///
               3 "Fed funds rate") cols(1) region(lcolor(white)))
    graph export "$figures/fig_bank_and_fed_rates.png", replace width(2000)

    * Panel (a) of Figure 3: deposits / assets (quarterly; combined below)
    twoway (line agg_dep_sh t, lwidth(medthick)) (line med_dep t, lwidth(medthick) lpattern(dash)), ///
        `xopt' `gopt' ylabel(, angle(0)) ytitle("% of total assets") ///
        title("(a) Deposits / assets", size(medium)) ///
        legend(order(1 "Aggregate" 2 "Median bank") rows(1) region(lcolor(white))) name(g1, replace)

    * Panel (d) of Figure 3: ROA (quarterly; combined below)
    twoway (line agg_roa t, lwidth(medthick)) (line med_roa t, lwidth(medthick) lpattern(dash)), ///
        `xopt' `gopt' `yz' ytitle("% annualized") title("(d) Net income: return on assets", size(medium)) ///
        legend(order(1 "Aggregate" 2 "Median bank") rows(1) region(lcolor(white))) name(g4, replace)
restore
drop top10_ta agg_ni agg_aa agg_dep agg_ta

*-----------------------------------
* Annual Growth Banking Trends
*-----------------------------------
preserve
    bysort idrssd year (qdate): keep if _n == _N
    collapse (sum) ii = interest_income ie = interest_expense, by(year)
    merge 1:1 year using `ffy', keep(1 3) nogenerate
    tsset year
    foreach v in ii ie {
        gen g_`v' = 100 * (`v' / L.`v' - 1)
    }
    gen d_ff = D.ff_avg                            // pp change in annual-average fed funds

    local xopt xlabel(1985(5)2015) xtitle("")
    local gopt graphregion(color(white)) plotregion(color(white))
    local yz   yline(0, lcolor(gs10) lpattern(dash)) ylabel(, angle(0))
    local ffax ytitle("Change in fed funds (pp)", axis(2)) ylabel(, angle(0) axis(2))
    local leg  legend(order(1 "Growth" 2 "Change in fed funds") rows(1) region(lcolor(white)))

    twoway (connected g_ii year, msize(small)) (line d_ff year, yaxis(2) lcolor(gs9) lpattern(dash)), ///
        `xopt' `gopt' `yz' `ffax' `leg' ytitle("% change, full year", margin(r=2)) ///
        title("(b) Interest income", size(medium)) name(g2, replace)
    twoway (connected g_ie year, msize(small)) (line d_ff year, yaxis(2) lcolor(gs9) lpattern(dash)), ///
        `xopt' `gopt' `yz' `ffax' `leg' ytitle("% change, full year", margin(r=2)) ///
        title("(c) Interest expense", size(medium)) name(g3, replace)

    * Figure 3: deposits/assets and ROA (quarterly), interest growth (annual)
    graph combine g1 g2 g3 g4, rows(2) xsize(10) ysize(7) graphregion(color(white))
    graph export "$figures/bank_growth_trends.png", replace width(2000)
restore

save "$clean/Bank_Quarter_Final_Data.dta", replace 


**# Part I, Section 2 

/************************************************
**PART 2: BANK-LEVEL INTEREST INCOME, EXPENSE AND ROA BETAS **
***********************************************/

xtset idrssd qdate

local minobs  $q1_minobs
local minsd   $q1_minsd


*------------------------------------------------------------------------------
*  First differences
*------------------------------------------------------------------------------

gen diff_Interest_Income_Rate = D.Interest_Income_Rate_wins
gen diff_Interest_Exp_Rate    = D.Interest_Exp_Rate_wins
label variable diff_Interest_Income_Rate "Change in interest income / avg. assets (pp)"
label variable diff_Interest_Exp_Rate    "Change in interest expense / avg. assets (pp)"

gen diff_ROA = D.ROA_wins
label variable diff_ROA "Change in return on assets (pp)"


*------------------------------------------------------------------------------
* Usable quarters per bank
*------------------------------------------------------------------------------

gen usable = !missing(diff_Interest_Income_Rate, diff_Interest_Exp_Rate, diff_in_fed, diff_in_fed_l1, diff_in_fed_l2, diff_in_fed_l3)

bysort idrssd: egen n_usable       = total(usable)
bysort idrssd: egen sd_diff_in_fed = sd(cond(usable, diff_in_fed, .))
gen eligible = n_usable >= `minobs' & sd_diff_in_fed >= `minsd' & !missing(sd_diff_in_fed)

egen banktag = tag(idrssd)
count if banktag
count if banktag & n_usable < `minobs'
count if banktag & n_usable >= `minobs' & !eligible
count if banktag & eligible

foreach c in 8 12 16 20 24 30 40 {
    quietly count if banktag & n_usable >= `c' & sd_diff_in_fed >= `minsd' & !missing(sd_diff_in_fed)
    display "banks with >= `c' usable quarters: " r(N)
}
drop banktag


*------------------------------------------------------------------------------
* Bank-by-bank regressions and sum of the coefficients
*------------------------------------------------------------------------------

capture program drop bank_beta
program define bank_beta
    foreach y in Interest_Income_Rate Interest_Exp_Rate {
        regress diff_`y' diff_in_fed diff_in_fed_l1 diff_in_fed_l2 diff_in_fed_l3, vce(robust)
        gen b0_`y' = _b[diff_in_fed]
        gen b1_`y' = _b[diff_in_fed_l1]
        gen b2_`y' = _b[diff_in_fed_l2]
        gen b3_`y' = _b[diff_in_fed_l3]
        lincom diff_in_fed + diff_in_fed_l1 + diff_in_fed_l2 + diff_in_fed_l3
        gen beta_`y' = r(estimate)
        gen se_`y'   = r(se)
    }
    gen nobs = e(N)

    foreach s in ROA ROA_qd {
        local qdummies = cond("`s'" == "ROA_qd", "i.quarter", "")
        regress diff_ROA diff_in_fed diff_in_fed_l1 diff_in_fed_l2 diff_in_fed_l3 `qdummies', vce(robust)
        gen b0_`s' = _b[diff_in_fed]
        gen b1_`s' = _b[diff_in_fed_l1]
        gen b2_`s' = _b[diff_in_fed_l2]
        gen b3_`s' = _b[diff_in_fed_l3]
        lincom diff_in_fed + diff_in_fed_l1 + diff_in_fed_l2 + diff_in_fed_l3
        gen beta_`s' = r(estimate)
        gen se_`s'   = r(se)
    }
    gen nobs_ROA = e(N)

    keep in 1
    keep idrssd beta_* se_* b0_* b1_* b2_* b3_* nobs nobs_ROA
end

tempfile betas
preserve
    keep if eligible & usable
    keep idrssd qdate quarter diff_Interest_Income_Rate diff_Interest_Exp_Rate diff_ROA ///
         diff_in_fed diff_in_fed_l1 diff_in_fed_l2 diff_in_fed_l3
    runby bank_beta, by(idrssd) status
    save `betas'
restore


*------------------------------------------------------------------------------
* Bank-level dataset
*------------------------------------------------------------------------------

preserve
    keep if eligible
    collapse (lastnm) bank_name                                   ///
             (min)    first_q = qdate                             ///
             (max)    last_q  = qdate                             ///
             (mean)   assets_mean = Total_Assets_Million          ///
                      dep_assets_mean = Deposit_Assets_Ratio_wins ///
             (first)  n_usable sd_diff_in_fed, by(idrssd)
    format first_q last_q %tq
    merge 1:1 idrssd using `betas', assert(match) nogenerate

    label variable bank_name                 "Bank name (latest reported)"
    label variable beta_Interest_Income_Rate "Interest income beta"
    label variable beta_Interest_Exp_Rate    "Interest expense beta"
    label variable se_Interest_Income_Rate   "Robust SE, income beta"
    label variable se_Interest_Exp_Rate      "Robust SE, expense beta"
    label variable b0_Interest_Income_Rate   "Income: contemporaneous coefficient"
    label variable b1_Interest_Income_Rate   "Income: lag 1 coefficient"
    label variable b2_Interest_Income_Rate   "Income: lag 2 coefficient"
    label variable b3_Interest_Income_Rate   "Income: lag 3 coefficient"
    label variable b0_Interest_Exp_Rate      "Expense: contemporaneous coefficient"
    label variable b1_Interest_Exp_Rate      "Expense: lag 1 coefficient"
    label variable b2_Interest_Exp_Rate      "Expense: lag 2 coefficient"
    label variable b3_Interest_Exp_Rate      "Expense: lag 3 coefficient"
    label variable beta_ROA                  "ROA beta"
    label variable beta_ROA_qd               "ROA beta, with quarter dummies"
    label variable se_ROA                    "Robust SE, ROA beta"
    label variable se_ROA_qd                 "Robust SE, ROA beta with quarter dummies"
    label variable b0_ROA                    "ROA: contemporaneous coefficient"
    label variable b1_ROA                    "ROA: lag 1 coefficient"
    label variable b2_ROA                    "ROA: lag 2 coefficient"
    label variable b3_ROA                    "ROA: lag 3 coefficient"
    label variable b0_ROA_qd                 "ROA (quarter dummies): contemporaneous coefficient"
    label variable b1_ROA_qd                 "ROA (quarter dummies): lag 1 coefficient"
    label variable b2_ROA_qd                 "ROA (quarter dummies): lag 2 coefficient"
    label variable b3_ROA_qd                 "ROA (quarter dummies): lag 3 coefficient"
    label variable nobs_ROA                  "Quarters per ROA regression"
    label variable nobs                      "Quarters per regression"
    label variable n_usable                  "Usable quarters"
    label variable sd_diff_in_fed            "SD of change in fed funds in bank sample (pp)"
    label variable first_q                   "First quarter in panel"
    label variable last_q                    "Last quarter in panel"
    label variable assets_mean               "Mean total assets (USD million)"
    label variable dep_assets_mean           "Mean deposits / assets (%)"

    order idrssd bank_name beta_Interest_Income_Rate se_Interest_Income_Rate ///
          beta_Interest_Exp_Rate se_Interest_Exp_Rate beta_ROA se_ROA        ///
          beta_ROA_qd se_ROA_qd nobs nobs_ROA
    isid idrssd
    compress
    save "$clean/bank_betas.dta", replace
restore


*------------------------------------------------------------------------------
* Summary stats of the betas
*------------------------------------------------------------------------------

preserve
    use "$clean/bank_betas.dta", clear
    gen beta_gap = beta_Interest_Income_Rate - beta_Interest_Exp_Rate
    label variable beta_gap "Income beta minus expense beta"

    local tabvars beta_Interest_Income_Rate beta_Interest_Exp_Rate beta_gap          ///
                  beta_ROA beta_ROA_qd                                               ///
                  b0_Interest_Income_Rate b1_Interest_Income_Rate                    ///
                  b2_Interest_Income_Rate b3_Interest_Income_Rate                    ///
                  b0_Interest_Exp_Rate b1_Interest_Exp_Rate                          ///
                  b2_Interest_Exp_Rate b3_Interest_Exp_Rate                          ///
                  b0_ROA b1_ROA b2_ROA b3_ROA                                        ///
                  b0_ROA_qd b1_ROA_qd b2_ROA_qd b3_ROA_qd                            ///
                  se_Interest_Income_Rate se_Interest_Exp_Rate se_ROA se_ROA_qd      ///
                  nobs nobs_ROA

    capture file close _all
    tempname fh
    file open `fh' using "$tables/tab_betas.tex", write replace
    file write `fh' "\begin{table}[htbp]\centering" _n
    file write `fh' "\caption{Bank-level interest income, interest expense and ROA betas}\label{tab:betas}" _n
    file write `fh' "\small" _n
    file write `fh' "\resizebox{\textwidth}{!}{%" _n
    file write `fh' "\begin{tabular}{l r r r r r r r r r r}" _n "\toprule" _n
    file write `fh' " & Banks & Mean & SD & P1 & P10 & P25 & P50 & P75 & P90 & P99 \\" _n "\midrule" _n

    foreach v of local tabvars {
        quietly summarize `v', detail
        local lbl : variable label `v'
        local lbl = subinstr("`lbl'", "%", "\%", .)
        local lbl = subinstr("`lbl'", "&", "\&", .)
        file write `fh' "`lbl'" " & " %12.0fc (r(N))
        foreach s in mean sd p1 p10 p25 p50 p75 p90 p99 {
            file write `fh' " & " %9.3fc (r(`s'))
        }
        file write `fh' " \\" _n
    }

    file write `fh' "\bottomrule" _n "\end{tabular}}" _n
    file write `fh' "\begin{minipage}{0.95\linewidth}\footnotesize \vspace{4pt}" _n
    file write `fh' "\textit{Notes:} One observation per bank. For each commercial bank, the quarterly "
    file write `fh' "change in the annualized interest income rate, interest expense rate or ROA is regressed "
    file write `fh' "on the current and three lagged quarterly changes in the federal funds rate; the beta is "
    file write `fh' "the sum of the four coefficients. The quarter-dummy ROA specification adds dummies for "
    file write `fh' "the second, third and fourth calendar quarter to absorb seasonality in net income. "
    file write `fh' "Rates and ROA are winsorized at the 1st and 99th percentiles within "
    file write `fh' "each quarter. Banks need at least `minobs' usable quarters and a standard deviation "
    file write `fh' "of fed funds changes of at least `minsd' percentage points in their own sample. "
    file write `fh' "Standard errors are heteroskedasticity-robust." _n
    file write `fh' "\end{minipage}" _n "\end{table}" _n
    file close `fh'

    type "$tables/tab_betas.tex"


*------------------------------------------------------------------------------
* Histogram of both betas
*------------------------------------------------------------------------------

    count if !inrange(beta_Interest_Income_Rate, -0.25, 1.25)
    local out_inc = r(N)
    count if !inrange(beta_Interest_Exp_Rate, -0.25, 1.25)
    local out_exp = r(N)
    summarize beta_Interest_Income_Rate, detail
    local med_inc : display %4.2f r(p50)
    summarize beta_Interest_Exp_Rate, detail
    local med_exp : display %4.2f r(p50)

    set scheme s1color
    twoway histogram beta_Interest_Exp_Rate if inrange(beta_Interest_Exp_Rate, -0.25, 1.25),        ///
        frequency width(0.025) start(-0.25) fcolor(navy%60) lcolor(navy)                           ///
        xline(`med_exp', lcolor(black) lpattern(dash))                                             ///
        xlabel(-0.25(0.25)1.25) ylabel(, angle(0) format(%9.0fc))                                  ///
        xtitle("Expense beta (pp per 1pp change in fed funds)") ytitle("Number of banks", margin(r=3)) ///
        title("(a) Interest expense beta", size(medium))                                           ///
        note("Dashed line: median (`med_exp'). Not shown: `out_exp' banks outside [-0.25, 1.25].", size(small)) ///
        graphregion(color(white)) plotregion(color(white)) name(h_exp, replace)

    twoway histogram beta_Interest_Income_Rate if inrange(beta_Interest_Income_Rate, -0.25, 1.25),  ///
        frequency width(0.025) start(-0.25) fcolor(maroon%60) lcolor(maroon)                       ///
        xline(`med_inc', lcolor(black) lpattern(dash))                                             ///
        xlabel(-0.25(0.25)1.25) ylabel(, angle(0) format(%9.0fc))                                  ///
        xtitle("Income beta (pp per 1pp change in fed funds)") ytitle("Number of banks", margin(r=3)) ///
        title("(b) Interest income beta", size(medium))                                            ///
        note("Dashed line: median (`med_inc'). Not shown: `out_inc' banks outside [-0.25, 1.25].", size(small)) ///
        graphregion(color(white)) plotregion(color(white)) name(h_inc, replace)

    graph combine h_exp h_inc, cols(2) ycommon xcommon xsize(12) ysize(5) graphregion(color(white))
    graph export "$figures/fig_beta_hist.png", replace width(2000)


*------------------------------------------------------------------------------
* Histogram of the ROA betas, with and without quarter dummies
*------------------------------------------------------------------------------

    count if !inrange(beta_ROA, -1.5, 1.5)
    local out_roa = r(N)
    count if !inrange(beta_ROA_qd, -1.5, 1.5)
    local out_roa_qd = r(N)
    summarize beta_ROA, detail
    local med_roa : display %4.2f r(p50)
    summarize beta_ROA_qd, detail
    local med_roa_qd : display %4.2f r(p50)
    if "`med_roa'" == "`med_roa_qd'" local med_note "Dashed lines: median = `med_roa' (with and without quarter dummies)."
    else local med_note "Dashed lines: median = `med_roa' without and `med_roa_qd' with quarter dummies."

    twoway (histogram beta_ROA if inrange(beta_ROA, -1.5, 1.5),                                     ///
                frequency width(0.05) start(-1.5) fcolor(navy%45) lcolor(navy%70))                  ///
           (histogram beta_ROA_qd if inrange(beta_ROA_qd, -1.5, 1.5),                               ///
                frequency width(0.05) start(-1.5) fcolor(maroon%40) lcolor(maroon%70)),             ///
        xline(`med_roa', lcolor(navy) lpattern(dash))                                               ///
        xline(`med_roa_qd', lcolor(maroon) lpattern(dash))                                          ///
        xlabel(-1.5(0.5)1.5) ylabel(, angle(0) format(%9.0fc))                                      ///
        xtitle("ROA beta (pp change in ROA per 1pp change in fed funds)")                           ///
        ytitle("Number of banks", margin(r=3))                                                      ///
        legend(order(1 "Without quarter dummies" 2 "With quarter dummies") rows(1) region(lcolor(white))) ///
        note("`med_note'"                                                                       ///
             "Not shown: banks outside [-1.5, 1.5] (`out_roa' without, `out_roa_qd' with quarter dummies).", ///
             size(small))                                                                           ///
        graphregion(color(white)) plotregion(color(white))
    graph export "$figures/fig_beta_roa_hist.png", replace width(2000)
restore


/*------------------------------------------------------------------------------
NOTES FOR THE WRITE-UP: effect of the fed funds variation rule (minsd)

What changes in the results if the rule is dropped: 101 more banks enter, so
13,858 instead of 13,757. These are the banks observed almost only during the
near-zero-rate period (2009-15). Their betas, estimated separately, are very
noisy:

                                    The 101 added banks   All other banks
    Income beta: P5 to P95          -1.98 to 1.63         0.13 to 0.68
    Income beta: min / max          -10.3 / 4.8           -0.97 / 2.56
    Median robust SE, income beta   0.63                  0.12
    Median robust SE, expense beta  0.12                  0.06

The medians barely move, since 101 banks out of about 13,900 is small. But
these banks would widen the tails in the table (P1/P99) and in the histogram
note, which counts betas outside the plotted range. They could also pull the
Part 3 cross-sectional regressions around, because those use plain OLS.
Removing the rule is a two-line change (the minsd local and the eligible line).
------------------------------------------------------------------------------*/



/************************************************
**PART 3: CROSS-SECTIONAL ANALYSIS (SECTIONS A AND B) **
***********************************************/

*------------------------------------------------------------------------------
* Bank size: average within-quarter percentile of total assets
*------------------------------------------------------------------------------

preserve
    bysort qdate: egen size_rank = rank(total_asset)
    bysort qdate: egen n_banks_q = count(total_asset)
    gen size_pct = 100 * size_rank / n_banks_q
    collapse (mean) size_pct, by(idrssd)
    tempfile bank_size
    save `bank_size'
restore



*------------------------------------------------------------------------------
* Bank-level dataset
*------------------------------------------------------------------------------

preserve
use "$clean/bank_betas.dta", clear
merge 1:1 idrssd using `bank_size', keep(master match) nogenerate

winsor2 beta_Interest_Income_Rate beta_Interest_Exp_Rate beta_ROA beta_ROA_qd, ///
    cuts(1 99) suffix(_wins)
label variable beta_Interest_Income_Rate_wins "Interest income beta"
label variable beta_Interest_Exp_Rate_wins    "Interest expense beta"
label variable beta_ROA_wins                  "ROA beta"
label variable beta_ROA_qd_wins               "ROA beta"

label variable size_pct "Average size percentile"
xtile size_q = size_pct, nq(4)
_pctile size_pct, p(95)
gen top5  = size_pct >= r(r1)
gen large = size_q == 4
label variable large "Large bank (top size quartile)"
label define large_lbl 0 "Bottom 75% by size" 1 "Top 25% by size"
label values large large_lbl

gen exp_x_large = beta_Interest_Exp_Rate_wins * large
label variable exp_x_large "Expense beta \(\times\) Large bank"

tab size_q
count if top5


*------------------------------------------------------------------------------
* Part 3A: Income beta on expense beta
*------------------------------------------------------------------------------

eststo clear

eststo a1: regress beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins, vce(robust)
sum beta_Interest_Income_Rate_wins if e(sample)
estadd scalar depmean = r(mean)

forvalues q = 1/4 {
    eststo a`=`q'+1': regress beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins if size_q == `q', vce(robust)
    sum beta_Interest_Income_Rate_wins if e(sample)
    estadd scalar depmean = r(mean)
}

eststo a6: regress beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins if top5, vce(robust)
sum beta_Interest_Income_Rate_wins if e(sample)
estadd scalar depmean = r(mean)

eststo a7: regress beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins large exp_x_large, vce(robust)
sum beta_Interest_Income_Rate_wins if e(sample)
estadd scalar depmean = r(mean)

esttab a1 a2 a3 a4 a5 a6 a7 using "$tables/tab_3A_income_on_expense.tex", ///
    replace label b(%9.3f) t(%9.2f) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    order(beta_Interest_Exp_Rate_wins exp_x_large large _cons) ///
    varlabels(_cons "Intercept") ///
    stats(N r2_a depmean, ///
        fmt(%9.0fc %9.3f %9.3f) ///
        labels("Number of banks" "Adjusted R-squared" "Mean dep. var.")) ///
    title("Interest income beta on interest expense beta\label{tab:3A}") ///
    mgroups("Dependent variable: interest income beta", pattern(1 0 0 0 0 0 0) ///
        prefix(\multicolumn{@span}{c}{) suffix(}) span erepeat(\cmidrule(lr){@span})) ///
    mtitles("All" "Size Q1" "Size Q2" "Size Q3" "Size Q4" "Top 5\%" "All") ///
    alignment(c) compress nonotes ///
    addnotes("t-statistics in parentheses. \sym{*} \(p<0.1\), \sym{**} \(p<0.05\), \sym{***} \(p<0.01\)." ///
             "Heteroskedasticity-robust standard errors." ///
             "One observation per bank; betas winsorized at the 1st and 99th percentiles." ///
             "Size quartiles and top 5\% are based on each bank's average within-quarter percentile of total assets.")


*------------------------------------------------------------------------------
* Part 3B: ROA beta on expense beta
*------------------------------------------------------------------------------

eststo clear

eststo b1: regress beta_ROA_qd_wins beta_Interest_Exp_Rate_wins, vce(robust)
sum beta_ROA_qd_wins if e(sample)
estadd scalar depmean = r(mean)
estadd local qdummies "Y"

forvalues q = 1/4 {
    eststo b`=`q'+1': regress beta_ROA_qd_wins beta_Interest_Exp_Rate_wins if size_q == `q', vce(robust)
    sum beta_ROA_qd_wins if e(sample)
    estadd scalar depmean = r(mean)
    estadd local qdummies "Y"
}

eststo b6: regress beta_ROA_qd_wins beta_Interest_Exp_Rate_wins if top5, vce(robust)
sum beta_ROA_qd_wins if e(sample)
estadd scalar depmean = r(mean)
estadd local qdummies "Y"

eststo b7: regress beta_ROA_qd_wins beta_Interest_Exp_Rate_wins large exp_x_large, vce(robust)
sum beta_ROA_qd_wins if e(sample)
estadd scalar depmean = r(mean)
estadd local qdummies "Y"

eststo b8: regress beta_ROA_wins beta_Interest_Exp_Rate_wins, vce(robust)
sum beta_ROA_wins if e(sample)
estadd scalar depmean = r(mean)
estadd local qdummies "N"


esttab b8 b1 b2 b3 b4 b5 b6 b7 using "$tables/tab_3B_roa_on_expense.tex", ///
    replace label b(%9.3f) t(%9.2f) ///
    star(* 0.10 ** 0.05 *** 0.01) ///
    order(beta_Interest_Exp_Rate_wins exp_x_large large _cons) ///
    varlabels(_cons "Intercept") ///
    stats(N r2_a depmean qdummies, ///
        fmt(%9.0fc %9.3f %9.3f) ///
        labels("Number of banks" "Adjusted R-squared" "Mean dep. var." "Quarter dummies in ROA beta")) ///
    title("ROA beta on interest expense beta\label{tab:3B}") ///
    mgroups("Dependent variable: ROA beta", pattern(1 0 0 0 0 0 0 0) ///
        prefix(\multicolumn{@span}{c}{) suffix(}) span erepeat(\cmidrule(lr){@span})) ///
    mtitles("All" "All" "Size Q1" "Size Q2" "Size Q3" "Size Q4" "Top 5\%" "All") ///
    alignment(c) compress nonotes ///
    addnotes("t-statistics in parentheses. \sym{*} \(p<0.1\), \sym{**} \(p<0.05\), \sym{***} \(p<0.01\)." ///
             "Heteroskedasticity-robust standard errors." ///
             "One observation per bank; betas winsorized at the 1st and 99th percentiles." ///
             "Size quartiles and top 5\% are based on each bank's average within-quarter percentile of total assets.")


*------------------------------------------------------------------------------
* Binned scatter plots with fitted OLS line
*------------------------------------------------------------------------------

set scheme s1color

regress beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins, vce(robust)
local slope : display %5.3f _b[beta_Interest_Exp_Rate_wins]
local cons  : display %5.3f _b[_cons]

binscatter beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins, nquantiles(20) ///
    xtitle("Interest expense beta") ytitle("Interest income beta")             ///
    note("20 equal-sized bins of banks by expense beta; dots are bin means. Line: OLS fit on all banks"  ///
         "(slope `slope', intercept `cons').", size(small))                     ///
    ylabel(, angle(0)) graphregion(color(white)) plotregion(color(white))
graph export "$figures/fig_binscatter_3A.png", replace width(2000)

binscatter beta_Interest_Income_Rate_wins beta_Interest_Exp_Rate_wins, nquantiles(20) by(large) ///
    xtitle("Interest expense beta") ytitle("Interest income beta")                          ///
    legend(order(1 "Bottom 75% by size" 2 "Top 25% by size") rows(1) region(lcolor(white))) ///
    note("20 equal-sized bins within each size group; lines are OLS fits within each group.", size(small)) ///
    ylabel(, angle(0)) graphregion(color(white)) plotregion(color(white))
graph export "$figures/fig_binscatter_3A_size.png", replace width(2000)

regress beta_ROA_qd_wins beta_Interest_Exp_Rate_wins, vce(robust)
local slope : display %5.3f _b[beta_Interest_Exp_Rate_wins]
local cons  : display %5.3f _b[_cons]

binscatter beta_ROA_qd_wins beta_Interest_Exp_Rate_wins, nquantiles(20) ///
    xtitle("Interest expense beta") ytitle("ROA beta")                ///
    yline(0, lcolor(gs10) lpattern(dash))                             ///
    note("20 equal-sized bins of banks by expense beta; dots are bin means. Line: OLS fit on all banks"  ///
         "(slope `slope', intercept `cons'). ROA beta includes quarter dummies.", size(small))           ///
    ylabel(, angle(0)) graphregion(color(white)) plotregion(color(white))
graph export "$figures/fig_binscatter_3B.png", replace width(2000)

binscatter beta_ROA_qd_wins beta_Interest_Exp_Rate_wins, nquantiles(20) by(large) ///
    xtitle("Interest expense beta") ytitle("ROA beta")                         ///
    yline(0, lcolor(gs10) lpattern(dash))                                      ///
    legend(order(1 "Bottom 75% by size" 2 "Top 25% by size") rows(1) region(lcolor(white))) ///
    note("20 equal-sized bins within each size group; lines are OLS fits within each group.", size(small)) ///
    ylabel(, angle(0)) graphregion(color(white)) plotregion(color(white))
graph export "$figures/fig_binscatter_3B_size.png", replace width(2000)

restore



/************************************************
**PART 3C: SHARE PRICES OF THE PUBLICLY TRADED BANKS **
***********************************************/


*------------------------------------------------------------------------------
* Linking table
*------------------------------------------------------------------------------

preserve
    import delimited using "$raw/Bank_and_CRSP_Linking_Table.csv", clear
    gen link_start = date(dt_start, "YMD")
    gen link_end   = date(dt_end, "YMD")
    format link_start link_end %td
    keep permco rssd9001 link_start link_end
    tempfile link
    save `link'

    keep permco
    duplicates drop
    tempfile link_permcos
    save `link_permcos'
restore


*------------------------------------------------------------------------------
* Matching bank-quarters to listed companies
*------------------------------------------------------------------------------

preserve
    keep idrssd bhc_id qdate year total_asset ave_asset total_equity total_deposit securities ///
         quat_net_income quat_interest_income quat_interest_expense
    gen qend_date = dofq(qdate + 1) - 1
    format qend_date %td
    tempfile bankq
    save `bankq'

    gen rssd9001 = idrssd
    joinby rssd9001 using `link'
    keep if inrange(qend_date, link_start, link_end)
    gen via = 1
    tempfile match_own
    save `match_own'

    use `bankq', clear
    gen rssd9001 = bhc_id
    joinby rssd9001 using `link'
    keep if inrange(qend_date, link_start, link_end)
    gen via = 2
    append using `match_own'

    duplicates report idrssd qdate via
    isid idrssd qdate via
    gsort idrssd qdate -via permco
    by idrssd qdate: keep if _n == 1
    isid idrssd qdate
    drop rssd9001 link_start link_end qend_date
    label define via_lbl 1 "Own RSSD" 2 "Holding company"
    label values via via_lbl

    tab via
    egen tag_bank = tag(idrssd)
    egen tag_comp = tag(permco)
    count if tag_bank
    count if tag_comp
    drop tag_bank tag_comp
    egen tag_bank = tag(idrssd) if year >= 2000
    egen tag_comp = tag(permco) if year >= 2000
    count if tag_bank == 1
    count if tag_comp == 1
    drop tag_bank tag_comp

    tempfile bank_permco
    save `bank_permco'

    egen tag_bank = tag(idrssd year)
    egen tag_comp = tag(permco year)
    collapse (sum) n_banks = tag_bank n_companies = tag_comp, by(year)
    list, noobs sep(0)

    set scheme s1color
    twoway (connected n_banks year, msize(small)) (connected n_companies year, msize(small) lpattern(dash)), ///
        xtitle("") ytitle("Number matched", margin(r=3)) ylabel(, angle(0) format(%9.0fc))            ///
        xlabel(1985(5)2015)                                                                           ///
        xline(2000, lcolor(gs10) lpattern(dash))                                                      ///
        legend(order(1 "Banks" 2 "Listed companies (PERMCO)") rows(1) region(lcolor(white)))          ///
        note("Banks linked to a listed company through their own or their holding company's RSSD ID," ///
             "within the link dates. CRSP stock data start in January 2000 (dashed line).", size(small)) ///
        graphregion(color(white)) plotregion(color(white))
    graph export "$figures/fig_3C_matched.png", replace width(2000)
restore


*------------------------------------------------------------------------------
* Company-quarter accounting data
*------------------------------------------------------------------------------

preserve
    use "$clean/bank_betas.dta", clear
    winsor2 beta_Interest_Exp_Rate, cuts(1 99) suffix(_wins)
    keep idrssd beta_Interest_Exp_Rate_wins
    tempfile bank_beta
    save `bank_beta'

    use `bank_permco', clear
    merge m:1 idrssd using `bank_beta', keep(master match) nogenerate

    gen net_income_used     = quat_net_income if !missing(quat_net_income, ave_asset)
    gen ave_asset_ni   = ave_asset       if !missing(quat_net_income, ave_asset)
    gen net_int_income_used    = quat_interest_income - quat_interest_expense ///
                 if !missing(quat_interest_income, quat_interest_expense, ave_asset)
    gen ave_asset_nii  = ave_asset if !missing(net_int_income_used)
    gen beta_x_assets = beta_Interest_Exp_Rate_wins * total_asset
    gen assets_with_beta      = total_asset if !missing(beta_Interest_Exp_Rate_wins, total_asset)

    collapse (sum) total_asset total_equity total_deposit securities net_income_used ave_asset_ni net_int_income_used ave_asset_nii beta_x_assets assets_with_beta ///
             (count) n_banks = idrssd n_banks_net_income = net_income_used n_banks_net_int_income = net_int_income_used, by(permco qdate)

    foreach v in net_income_used ave_asset_ni {
        replace `v' = . if n_banks_net_income == 0
    }
    foreach v in net_int_income_used ave_asset_nii {
        replace `v' = . if n_banks_net_int_income == 0
    }

    gen beta_Interest_Exp_Rate   = beta_x_assets / assets_with_beta if assets_with_beta > 0
    gen Log_Total_Assets = ln(total_asset / 1000)
    gen Equity_Assets_Ratio  = 100 * total_equity  / total_asset
    gen Deposit_Assets_Ratio = 100 * total_deposit / total_asset
    gen Sect_Assets_Ratio = 100 * securities    / total_asset

    tsset permco qdate
    gen ROA_4Q = 400 * (net_income_used + L.net_income_used + L2.net_income_used + L3.net_income_used) / (ave_asset_ni + L.ave_asset_ni + L2.ave_asset_ni + L3.ave_asset_ni)
    gen NIM_4Q = 400 * (net_int_income_used + L.net_int_income_used + L2.net_int_income_used + L3.net_int_income_used) / (ave_asset_nii + L.ave_asset_nii + L2.ave_asset_nii + L3.ave_asset_nii)

    label variable n_banks    "Banks in the company"
    label variable beta_Interest_Exp_Rate   "Interest expense beta"
    label variable Log_Total_Assets "Log total assets"
    label variable Equity_Assets_Ratio  "Equity / assets (\%)"
    label variable Deposit_Assets_Ratio "Deposits / assets (\%)"
    label variable Sect_Assets_Ratio "Securities / assets (\%)"
    label variable ROA_4Q     "ROA, trailing four quarters (\%)"
    label variable NIM_4Q     "NIM, trailing four quarters (\%)"

    keep permco qdate n_banks total_asset beta_Interest_Exp_Rate Log_Total_Assets Equity_Assets_Ratio Deposit_Assets_Ratio Sect_Assets_Ratio ROA_4Q NIM_4Q
    save "$clean/company_quarter.dta", replace

    keep permco
    duplicates drop
    tempfile matched_permcos
    save `matched_permcos'
restore


*------------------------------------------------------------------------------
* CRSP monthly stock file (read in chunks, linked companies only)
*------------------------------------------------------------------------------

preserve
    local chunk 400000
    local start 2
    local first 1
    tempfile crsp
    while 1 {
        local end = `start' + `chunk' - 1
        import delimited using "$raw/CRSP_Monthly_Stock_File.csv", ///
            varnames(1) rowrange(`start':`end') colrange(1:84) clear
        if _N == 0 continue, break
        keep permno permco yyyymm mthret mthretx mthcap mthprevcap ///
             sharetype securitytype securitysubtype primaryexch usincflg vwretx
        merge m:1 permco using `link_permcos', keep(match) nogenerate
        foreach v in sharetype securitytype securitysubtype primaryexch usincflg {
            capture tostring `v', replace
        }
        foreach v in mthret mthretx mthcap mthprevcap vwretx {
            capture destring `v', replace force
        }
        if !`first' append using `crsp'
        save `crsp', replace
        local first 0
        local start = `end' + 1
    }

    use `crsp', clear
    keep if sharetype == "NS" & securitytype == "EQTY" & securitysubtype == "COM" ///
            & usincflg == "Y" & inlist(primaryexch, "N", "A", "Q")
    duplicates drop
    isid permno yyyymm
    gen mdate = ym(floor(yyyymm / 100), mod(yyyymm, 100))
    format mdate %tm
    gsort permco mdate -mthcap
    by permco mdate: keep if _n == 1
    isid permco mdate
    drop sharetype securitytype securitysubtype primaryexch usincflg
    save "$clean/crsp_bank_monthly.dta", replace
restore


*------------------------------------------------------------------------------
* Share price index of the publicly traded banks
*------------------------------------------------------------------------------

preserve
    use "$clean/crsp_bank_monthly.dta", clear
    merge m:1 permco using `matched_permcos', keep(match) nogenerate

    gen retx_x_lagcap = mthretx * mthprevcap if !missing(mthretx, mthprevcap)
    gen lag_cap = mthprevcap           if !missing(mthretx, mthprevcap)
    collapse (sum) retx_x_lagcap lag_cap (mean) vwretx (count) n_companies = permco, by(mdate)
    gen Bank_Index_Return = retx_x_lagcap / lag_cap

    sort mdate
    gen Bank_Price_Index = 100 * exp(sum(ln(1 + Bank_Index_Return)))
    gen Market_Price_Index  = 100 * exp(sum(ln(1 + vwretx)))
    summarize n_companies

    twoway (line Bank_Price_Index mdate, lwidth(medthick))                                     ///
           (line Market_Price_Index mdate, lcolor(gs10) lpattern(dash)),                          ///
        xtitle("") ytitle("Index (December 1999 = 100)") ylabel(, angle(0))           ///
        xlabel(`=tm(2000m1)'(60)`=tm(2025m1)', format(%tmCY))                         ///
        legend(order(1 "Publicly traded banks" 2 "CRSP market") rows(1) region(lcolor(white))) ///
        note("Value-weighted price index (returns excluding dividends; weights = previous month's" ///
             "market cap) of the listed companies matched to the commercial banks in the sample.", size(small)) ///
        graphregion(color(white)) plotregion(color(white))
    graph export "$figures/fig_3C_bank_price_index.png", replace width(2000)
restore


*------------------------------------------------------------------------------
* Company-month panel: returns, lagged accounting data, fed funds changes
*------------------------------------------------------------------------------

preserve
    import delimited using "$raw/FedFunds.csv", clear
    gen mdate = mofd(date(date, "YMD"))
    format mdate %tm
    tsset mdate
    gen diff_in_fed_month    = D.fedfunds
    gen diff_in_fed_month_l1 = L.diff_in_fed_month
    keep mdate diff_in_fed_month diff_in_fed_month_l1
    tempfile ff_month
    save `ff_month'
restore

preserve
    use "$clean/company_quarter.dta", clear
    rename qdate acct_qdate
    tempfile comp_acc
    save `comp_acc'

    use "$clean/crsp_bank_monthly.dta", clear
    gen Stock_Return   = 100 * mthret
    gen acct_qdate = qofd(dofm(mdate - 5))
    format acct_qdate %tq
    merge m:1 permco acct_qdate using `comp_acc', keep(match) nogenerate
    merge m:1 mdate using `ff_month', keep(master match) nogenerate

    gen beta_x_diff_in_fed    = beta_Interest_Exp_Rate * diff_in_fed_month
    gen beta_x_diff_in_fed_l1 = beta_Interest_Exp_Rate * diff_in_fed_month_l1

    winsor2 Stock_Return, cuts(1 99) by(mdate) suffix(_wins)
    winsor2 Equity_Assets_Ratio Deposit_Assets_Ratio Sect_Assets_Ratio ROA_4Q NIM_4Q, cuts(1 99) suffix(_wins)

    label variable Stock_Return_wins        "Monthly stock return (\%)"
    label variable Log_Total_Assets      "Log total assets"
    label variable Equity_Assets_Ratio_wins  "Equity / assets (\%)"
    label variable Deposit_Assets_Ratio_wins "Deposits / assets (\%)"
    label variable Sect_Assets_Ratio_wins "Securities / assets (\%)"
    label variable ROA_4Q_wins     "ROA, trailing four quarters (\%)"
    label variable NIM_4Q_wins     "NIM, trailing four quarters (\%)"
    label variable beta_Interest_Exp_Rate        "Interest expense beta"
    label variable beta_x_diff_in_fed      "Expense beta \(\times\) \(\Delta\) fed funds"
    label variable beta_x_diff_in_fed_l1   "Expense beta \(\times\) \(\Delta\) fed funds, previous month"

    gen sample = !missing(Stock_Return_wins, Log_Total_Assets, Equity_Assets_Ratio_wins, Deposit_Assets_Ratio_wins, Sect_Assets_Ratio_wins, ///
                          ROA_4Q_wins, NIM_4Q_wins, beta_Interest_Exp_Rate, diff_in_fed_month, diff_in_fed_month_l1)
    count if sample
    summarize mdate if sample
    display "First month: " %tm r(min) "   Last month: " %tm r(max)
    save "$clean/company_month_panel.dta", replace

    local characteristics Log_Total_Assets Equity_Assets_Ratio_wins Deposit_Assets_Ratio_wins Sect_Assets_Ratio_wins ROA_4Q_wins NIM_4Q_wins

    eststo clear

    eststo c1: reghdfe Stock_Return_wins `characteristics' beta_Interest_Exp_Rate if sample, ///
        absorb(mdate) vce(cluster permco mdate)
    sum Stock_Return_wins if e(sample)
    estadd scalar depmean = r(mean)
    egen tag_c = tag(permco) if e(sample)
    count if tag_c == 1
    estadd scalar ncomp = r(N)
    drop tag_c
    estadd local monthfe "Y"
    estadd local compfe  "N"

    eststo c2: reghdfe Stock_Return_wins `characteristics' beta_Interest_Exp_Rate beta_x_diff_in_fed beta_x_diff_in_fed_l1 if sample, ///
        absorb(mdate) vce(cluster permco mdate)
    sum Stock_Return_wins if e(sample)
    estadd scalar depmean = r(mean)
    egen tag_c = tag(permco) if e(sample)
    count if tag_c == 1
    estadd scalar ncomp = r(N)
    drop tag_c
    estadd local monthfe "Y"
    estadd local compfe  "N"

    eststo c3: reghdfe Stock_Return_wins `characteristics' beta_x_diff_in_fed beta_x_diff_in_fed_l1 if sample, ///
        absorb(permco mdate) vce(cluster permco mdate)
    sum Stock_Return_wins if e(sample)
    estadd scalar depmean = r(mean)
    egen tag_c = tag(permco) if e(sample)
    count if tag_c == 1
    estadd scalar ncomp = r(N)
    drop tag_c
    estadd local monthfe "Y"
    estadd local compfe  "Y"

    esttab c1 c2 c3 using "$tables/tab_stock_returns_bank_charact.tex", ///
        replace label b(%9.3f) t(%9.2f) ///
        star(* 0.10 ** 0.05 *** 0.01) ///
        order(beta_Interest_Exp_Rate beta_x_diff_in_fed beta_x_diff_in_fed_l1 `characteristics') ///
        stats(N ncomp r2 depmean monthfe compfe, ///
            fmt(%9.0fc %9.0fc %9.3f %9.3f) ///
            labels("Company-months" "Listed companies" "R-squared" "Mean dep. var." "Month FE" "Company FE")) ///
        title("Bank characteristics and monthly stock returns\label{tab:3C}") ///
        mgroups("Dependent variable: monthly stock return (\%)", pattern(1 0 0) ///
            prefix(\multicolumn{@span}{c}{) suffix(}) span erepeat(\cmidrule(lr){@span})) ///
        nomtitles alignment(c) compress nogaps nonotes ///
        addnotes("t-statistics in parentheses. \sym{*} \(p<0.1\), \sym{**} \(p<0.05\), \sym{***} \(p<0.01\). Standard errors clustered by company and month." ///
                 "Accounting data for the quarter ending in month E are matched to returns in months E+3 to E+5. ROA and NIM are trailing four-quarter ratios." ///
                 "Company values sum the linked commercial banks; the expense beta is the asset-weighted average of the banks' betas." ///
                 "\(\Delta\) fed funds is the monthly change in the average effective federal funds rate (pp). Returns and ratios winsorized at 1/99.")
restore
