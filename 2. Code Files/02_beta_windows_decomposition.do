/* ============================================================
   Bank Interest-Rate Sensitivity - Part II: betas by window and decomposition
   Did the distribution of bank interest-rate betas change as
   US banking consolidated?
   Name - Tejas Chhabra
   Run from "00_master.do",
   which sets the globals and parameters used below.
   ============================================================ */

set scheme s1color


*------------------------------------------------------------------------------
* Choices
*------------------------------------------------------------------------------

local run_estimation $q2_run_estimation
local panel "$clean/Bank_Quarter_Final_Data.dta"

local minobs $q2_minobs
local minsd  $q2_minsd

local nwin 3
local w1_start = tq(1984q2)
local w1_end   = tq(1993q4)
local w2_start = tq(1994q1)
local w2_end   = tq(2001q4)
local w3_start = tq(2002q1)
local w3_end   = tq(2008q4)
local w1_lbl "1984-93"
local w2_lbl "1994-2001"
local w3_lbl "2002-08"


/************************************************
**STEP A: BANK-WINDOW BETAS (SLOW, RUN ONCE) **
***********************************************/

if `run_estimation' {

    use idrssd qdate total_asset total_deposit fedfunds                     ///
        Interest_Income_Rate_wins Interest_Exp_Rate_wins                     ///
        diff_in_fed diff_in_fed_l1 diff_in_fed_l2 diff_in_fed_l3 using "`panel'", clear
    xtset idrssd qdate

    *--------------------------------------------------------------------------
    * Consolidation series, all commercial banks, every quarter
    *--------------------------------------------------------------------------

    preserve
        gen negta = -total_asset
        bysort qdate (negta): gen top10_ta = total_asset if _n <= 10 & !missing(total_asset)
        collapse (count) n_banks = idrssd (sum) tot_ta = total_asset top10_ta ///
                 (first) fedfunds diff_in_fed, by(qdate)
        gen top10_share = 100 * top10_ta / tot_ta
        gen window = .
        forvalues w = 1/`nwin' {
            replace window = `w' if inrange(qdate, `w`w'_start', `w`w'_end')
        }
        label variable n_banks     "Number of commercial banks"
        label variable top10_share "Asset share of the 10 largest banks (%)"
        save "$clean/q2_consolidation_quarterly.dta", replace
    restore

    *--------------------------------------------------------------------------
    * Usable quarters and eligibility within each window
    *--------------------------------------------------------------------------

    gen diff_Interest_Income_Rate = D.Interest_Income_Rate_wins
    gen diff_Interest_Exp_Rate    = D.Interest_Exp_Rate_wins

    gen window = .
    forvalues w = 1/`nwin' {
        replace window = `w' if inrange(qdate, `w`w'_start', `w`w'_end')
    }
    keep if !missing(window)

    gen usable = !missing(diff_Interest_Income_Rate, diff_Interest_Exp_Rate, ///
                          diff_in_fed, diff_in_fed_l1, diff_in_fed_l2, diff_in_fed_l3)
    bysort idrssd window: egen n_usable       = total(usable)
    bysort idrssd window: egen sd_diff_in_fed = sd(cond(usable, diff_in_fed, .))
    gen eligible = n_usable >= `minobs' & sd_diff_in_fed >= `minsd' & !missing(sd_diff_in_fed)

    egen bw_tag = tag(idrssd window)
    tab window eligible if bw_tag
    drop bw_tag

    *--------------------------------------------------------------------------
    * Bank characteristics per window
    *--------------------------------------------------------------------------

    preserve
        collapse (mean)  assets_mean = total_asset deposits_mean = total_deposit ///
                 (first) n_usable sd_diff_in_fed eligible, by(idrssd window)
        tempfile bank_window_chars
        save `bank_window_chars'
    restore

    *--------------------------------------------------------------------------
    * Bank-by-bank regressions within each window (Part 2 specification)
    *--------------------------------------------------------------------------

    capture program drop window_beta
    program define window_beta
        foreach y in Interest_Income_Rate Interest_Exp_Rate {
            regress diff_`y' diff_in_fed diff_in_fed_l1 diff_in_fed_l2 diff_in_fed_l3, vce(robust)
            lincom diff_in_fed + diff_in_fed_l1 + diff_in_fed_l2 + diff_in_fed_l3
            gen beta_`y' = r(estimate)
            gen se_`y'   = r(se)
            replace beta_`y' = . if e(rank) < 5
            replace se_`y'   = . if e(rank) < 5
        }
        gen nobs = e(N)
        keep in 1
        keep idrssd window beta_* se_* nobs
    end

    tempfile window_betas
    preserve
        keep if eligible & usable
        keep idrssd window diff_Interest_Income_Rate diff_Interest_Exp_Rate ///
             diff_in_fed diff_in_fed_l1 diff_in_fed_l2 diff_in_fed_l3
        runby window_beta, by(idrssd window) status
        save `window_betas'
    restore

    use `bank_window_chars', clear
    keep if eligible
    merge 1:1 idrssd window using `window_betas', keep(1 3) nogen
    isid idrssd window

    label variable window                    "Estimation window"
    label variable assets_mean               "Mean total assets in window (USD thousands)"
    label variable deposits_mean             "Mean total deposits in window (USD thousands)"
    label variable beta_Interest_Income_Rate "Interest income beta"
    label variable beta_Interest_Exp_Rate    "Interest expense beta"
    label variable se_Interest_Income_Rate   "Robust SE, income beta"
    label variable se_Interest_Exp_Rate      "Robust SE, expense beta"
    label variable nobs                      "Quarters in regression"
    compress
    save "$clean/bank_window_betas.dta", replace
}


/************************************************
**STEP B: DISTRIBUTIONS, DECOMPOSITION, OUTPUTS **
***********************************************/

*------------------------------------------------------------------------------
* Window context: rate environment and industry structure
*------------------------------------------------------------------------------

use "$clean/q2_consolidation_quarterly.dta", clear
keep if !missing(window)
gen rate_rise = max(diff_in_fed, 0)
gen rate_cut  = min(diff_in_fed, 0)
collapse (count) quarters = qdate (sd) sd_dff = diff_in_fed  ///
         (sum) sum_rise = rate_rise sum_cut = rate_cut       ///
         (mean) n_banks top10_share, by(window)
tempfile window_context
save `window_context'

*------------------------------------------------------------------------------
* Bank-window betas: winsorize within window, asset weights, balanced sample
*------------------------------------------------------------------------------

use "$clean/bank_window_betas.dta", clear
keep if !missing(beta_Interest_Exp_Rate, beta_Interest_Income_Rate)
winsor2 beta_Interest_Exp_Rate beta_Interest_Income_Rate, cuts(1 99) by(window) suffix(_wins)

bysort window: egen double assets_total = total(assets_mean)
gen double share = assets_mean / assets_total

bysort idrssd: gen n_windows = _N
gen balanced = n_windows == `nwin'

tempfile betas_ready
save `betas_ready'

*------------------------------------------------------------------------------
* Distribution statistics per window
* Spread is measured by the IQR rather than a noise-corrected SD,
* sqrt(var(beta) - mean(se^2)): robust SEs are heavy-tailed, so the mean
* squared SE can exceed the variance of the betas (it did for the income
* beta in Part 3A) and the correction breaks down. The IQR is robust to both.
*------------------------------------------------------------------------------

preserve
    collapse (count) n = beta_Interest_Exp_Rate_wins                                                  ///
             (mean)  mean_exp = beta_Interest_Exp_Rate_wins mean_inc = beta_Interest_Income_Rate_wins ///
             (p10)   p10_exp  = beta_Interest_Exp_Rate_wins p10_inc  = beta_Interest_Income_Rate_wins ///
             (p25)   p25_exp  = beta_Interest_Exp_Rate_wins p25_inc  = beta_Interest_Income_Rate_wins ///
             (p50)   p50_exp  = beta_Interest_Exp_Rate_wins p50_inc  = beta_Interest_Income_Rate_wins ///
             (p75)   p75_exp  = beta_Interest_Exp_Rate_wins p75_inc  = beta_Interest_Income_Rate_wins ///
             (p90)   p90_exp  = beta_Interest_Exp_Rate_wins p90_inc  = beta_Interest_Income_Rate_wins, by(window)
    tempfile s_equal
    save `s_equal'
restore

preserve
    collapse (mean) wmean_exp = beta_Interest_Exp_Rate_wins wmean_inc = beta_Interest_Income_Rate_wins ///
             [aweight = assets_mean], by(window)
    tempfile s_weighted
    save `s_weighted'
restore

preserve
    keep if balanced
    collapse (count) n_bal = beta_Interest_Exp_Rate_wins                                                     ///
             (mean)  bmean_exp = beta_Interest_Exp_Rate_wins bmean_inc = beta_Interest_Income_Rate_wins ///
             (p25)   bp25_exp = beta_Interest_Exp_Rate_wins bp25_inc = beta_Interest_Income_Rate_wins ///
             (p50)   bp50_exp = beta_Interest_Exp_Rate_wins bp50_inc = beta_Interest_Income_Rate_wins ///
             (p75)   bp75_exp = beta_Interest_Exp_Rate_wins bp75_inc = beta_Interest_Income_Rate_wins, by(window)
    tempfile s_bal
    save `s_bal'
restore

preserve
    keep if balanced
    collapse (mean) bwmean_exp = beta_Interest_Exp_Rate_wins bwmean_inc = beta_Interest_Income_Rate_wins ///
             [aweight = assets_mean], by(window)
    tempfile s_bal_w
    save `s_bal_w'
restore

*------------------------------------------------------------------------------
* Decomposition of the change in the asset-weighted mean expense beta
* (Foster-Haltiwanger-Krizan): within + between + cross + entry - exit.
* Entry and exit are defined by having an estimated beta in a window, not by
* bank births and deaths: a bank with too few usable quarters "exits", and an
* acquirer keeps its RSSD ID, so absorbed targets show up in its within change.
*------------------------------------------------------------------------------

use `betas_ready', clear
keep idrssd window beta_Interest_Exp_Rate_wins share
rename beta_Interest_Exp_Rate_wins beta_
rename share share_
reshape wide beta_ share_, i(idrssd) j(window)

tempname pf
tempfile decomp
postfile `pf' window total within between cross entry exit n_stay n_entry n_exit using `decomp'

forvalues b = 2/`nwin' {
    local a = `b' - 1

    gen  contrib_a = share_`a' * beta_`a'
    gen  contrib_b = share_`b' * beta_`b'
    quietly summarize contrib_a, meanonly
    local B_a = r(sum)
    quietly summarize contrib_b, meanonly
    local B_b = r(sum)

    gen byte stayer  = !missing(beta_`a') & !missing(beta_`b')
    gen byte entrant =  missing(beta_`a') & !missing(beta_`b')
    gen byte exiter  = !missing(beta_`a') &  missing(beta_`b')

    gen  c_within  = share_`a' * (beta_`b' - beta_`a')                     if stayer
    gen  c_between = (share_`b' - share_`a') * (beta_`a' - `B_a')          if stayer
    gen  c_cross   = (share_`b' - share_`a') * (beta_`b' - beta_`a')       if stayer
    gen  c_entry   = share_`b' * (beta_`b' - `B_a')                        if entrant
    gen  c_exit    = share_`a' * (`B_a' - beta_`a')                        if exiter

    foreach c in within between cross entry exit {
        quietly summarize c_`c', meanonly
        local `c' = r(sum)
    }
    quietly count if stayer
    local n_stay = r(N)
    quietly count if entrant
    local n_entry = r(N)
    quietly count if exiter
    local n_exit = r(N)

    local total = `B_b' - `B_a'
    assert abs(`within' + `between' + `cross' + `entry' + `exit' - `total') < 1e-8
    display as text "W`a' -> W`b': total " %6.3f `total' "  within " %6.3f `within' ///
        "  between " %6.3f `between' "  cross " %6.3f `cross' "  entry " %6.3f `entry' "  exit " %6.3f `exit'

    post `pf' (`b') (`total') (`within') (`between') (`cross') (`entry') (`exit') (`n_stay') (`n_entry') (`n_exit')
    drop contrib_a contrib_b stayer entrant exiter c_*
}
postclose `pf'

*------------------------------------------------------------------------------
* One dataset with all window-level results
*------------------------------------------------------------------------------

use `window_context', clear
foreach f in s_equal s_weighted s_bal s_bal_w {
    merge 1:1 window using ``f'', assert(match) nogenerate
}
merge 1:1 window using `decomp', nogenerate
isid window
sort window
gen iqr_exp  = p75_exp  - p25_exp
gen iqr_inc  = p75_inc  - p25_inc
gen biqr_exp = bp75_exp - bp25_exp
gen biqr_inc = bp75_inc - bp25_inc
save "$clean/q2_window_stats.dta", replace

* Short log per window
list window n p50_exp iqr_exp wmean_exp p50_inc iqr_inc wmean_inc top10_share, noobs sep(0) abbreviate(12)


*------------------------------------------------------------------------------
* Table: distribution of betas by window and decomposition
*------------------------------------------------------------------------------

capture program drop q2row
program define q2row
    args fh lbl v fmt
    file write `fh' "`lbl'"
    forvalues w = 1/3 {
        if missing(`v'[`w']) file write `fh' " & --"
        else file write `fh' " & " `fmt' (`v'[`w'])
    }
    file write `fh' " \\" _n
end

capture file close _all
tempname fh
file open `fh' using "$tables/tab_q2_beta_distribution.tex", write replace
file write `fh' "\begin{table}[htbp]\centering" _n
file write `fh' "\caption{Distribution of bank interest-rate betas by window}\label{tab:q2}" _n
file write `fh' "\small" _n
file write `fh' "\begin{tabular}{l c c c}" _n "\toprule" _n
file write `fh' " & W1: `w1_lbl' & W2: `w2_lbl' & W3: `w3_lbl' \\" _n "\midrule" _n

file write `fh' "\multicolumn{4}{l}{\textit{Panel A: Rate environment and industry structure}} \\" _n
q2row `fh' "Quarters"                                   quarters    %9.0f
q2row `fh' "SD of quarterly fed funds change (pp)"      sd_dff      %9.2f
q2row `fh' "Sum of rate rises (pp)"                     sum_rise    %9.2f
q2row `fh' "Sum of rate cuts (pp)"                      sum_cut     %9.2f
q2row `fh' "Commercial banks (quarterly average)"       n_banks     %9.0fc
q2row `fh' "Top-10 asset share (\%, average)"           top10_share %9.1f
q2row `fh' "Banks with estimated betas"                 n           %9.0fc

file write `fh' "\midrule" _n "\multicolumn{4}{l}{\textit{Panel B: Interest expense beta}} \\" _n
q2row `fh' "Mean, equal-weighted"                       mean_exp    %9.3f
q2row `fh' "Mean, asset-weighted"                       wmean_exp   %9.3f
q2row `fh' "P10"                                        p10_exp     %9.3f
q2row `fh' "Median"                                     p50_exp     %9.3f
q2row `fh' "P90"                                        p90_exp     %9.3f
q2row `fh' "Interquartile range"                        iqr_exp     %9.3f
q2row `fh' "Balanced sample: mean, equal-weighted"      bmean_exp   %9.3f
q2row `fh' "Balanced sample: median"                    bp50_exp    %9.3f
q2row `fh' "Balanced sample: interquartile range"       biqr_exp    %9.3f
q2row `fh' "Balanced sample: asset-weighted mean"       bwmean_exp  %9.3f

file write `fh' "\midrule" _n "\multicolumn{4}{l}{\textit{Panel C: Interest income beta}} \\" _n
q2row `fh' "Mean, equal-weighted"                       mean_inc    %9.3f
q2row `fh' "Mean, asset-weighted"                       wmean_inc   %9.3f
q2row `fh' "P10"                                        p10_inc     %9.3f
q2row `fh' "Median"                                     p50_inc     %9.3f
q2row `fh' "P90"                                        p90_inc     %9.3f
q2row `fh' "Interquartile range"                        iqr_inc     %9.3f
q2row `fh' "Balanced sample: mean, equal-weighted"      bmean_inc   %9.3f
q2row `fh' "Balanced sample: median"                    bp50_inc    %9.3f
q2row `fh' "Balanced sample: interquartile range"       biqr_inc    %9.3f
q2row `fh' "Balanced sample: asset-weighted mean"       bwmean_inc  %9.3f

file write `fh' "\midrule" _n "\multicolumn{4}{l}{\textit{Panel D: Change in asset-weighted mean expense beta from previous window}} \\" _n
q2row `fh' "Total change"                               total       %9.3f
q2row `fh' "\quad Within (same banks' betas)"           within      %9.3f
q2row `fh' "\quad Between (same banks' weights)"        between     %9.3f
q2row `fh' "\quad Cross"                                cross       %9.3f
q2row `fh' "\quad Entry"                                entry       %9.3f
q2row `fh' "\quad Exit"                                 exit        %9.3f
q2row `fh' "Stayers (banks in both windows)"             n_stay      %9.0fc

file write `fh' "\bottomrule" _n "\end{tabular}" _n
file write `fh' "\begin{minipage}{0.95\linewidth}\footnotesize \vspace{4pt}" _n
file write `fh' "\textit{Notes:} Betas are re-estimated within each window with the Part 2 specification "
file write `fh' "(change in rate on the current and three lagged quarterly fed funds changes, robust SEs; beta = sum "
file write `fh' "of the four coefficients). Banks need at least `minobs' usable quarters and an SD of fed funds changes of "
file write `fh' "at least `minsd' pp in the window. Betas winsorized at 1/99 within window; asset weights use mean total "
file write `fh' "assets in the window. 2009--2017 is excluded (zero lower bound). The balanced sample keeps banks with betas in "
file write `fh' "all three windows. Panel D splits the change between consecutive windows (Foster--Haltiwanger--Krizan); "
file write `fh' "entry and exit refer to having an estimated beta in a window, not to bank births or failures, and acquirers "
file write `fh' "keep their identifier." _n
file write `fh' "\end{minipage}" _n "\end{table}" _n
file close `fh'
type "$tables/tab_q2_beta_distribution.tex"

* Entrant and exiter counts for the text
list window n_stay n_entry n_exit if !missing(n_stay), noobs


*------------------------------------------------------------------------------
* Figure Q2.1: consolidation over time, windows marked, excluded years shaded
*------------------------------------------------------------------------------

use "$clean/q2_consolidation_quarterly.dta", clear
gen t = year(dofq(qdate)) + (quarter(dofq(qdate)) - 1) / 4
gen excluded = 75 if qdate > `w3_end'

twoway (area excluded t, color(gs14) lwidth(none))                                       ///
       (line top10_share t, lwidth(medthick))                                           ///
       (line n_banks t, yaxis(2) lwidth(medthick) lpattern(dash)),                      ///
    xline(1994 2002, lcolor(gs10) lpattern(shortdash))                                  ///
    text(72 1989 "W1") text(72 1998 "W2") text(72 2005.5 "W3") text(72 2013.5 "Excluded", size(small)) ///
    ylabel(0(10)70, angle(0)) ytitle("Top-10 asset share (%)")                          ///
    ylabel(, angle(0) format(%9.0fc) axis(2)) ytitle("Number of commercial banks", axis(2)) ///
    xlabel(1985(5)2015) xtitle("")                                                      ///
    legend(order(2 "Top-10 asset share (left)" 3 "Number of banks (right)") rows(1) region(lcolor(white))) ///
    graphregion(color(white)) plotregion(color(white))
graph export "$figures/fig_q2_consolidation.png", replace width(2000)


*------------------------------------------------------------------------------
* Figure Q2.3: mean betas (equal- and asset-weighted) with IQR by window
*------------------------------------------------------------------------------

use "$clean/q2_window_stats.dta", clear
forvalues w = 1/`nwin' {
    local sh = strtrim(string(top10_share[`w'], "%3.0f"))
    local xl`w' `"`w' `""W`w': `w`w'_lbl'" "Top-10 share `sh'%""'"'
}
gen x_eq = window - 0.08
gen x_w  = window + 0.08

foreach y in exp inc {
    local ttl = cond("`y'" == "exp", "(a) Interest expense beta", "(b) Interest income beta")
    twoway (rcap p25_`y' p75_`y' window, lcolor(gs8) lwidth(medthick))              ///
           (scatter mean_`y' x_eq, msymbol(O) msize(medlarge))                       ///
           (scatter wmean_`y' x_w, msymbol(D) msize(medlarge)),                      ///
        xlabel(`xl1' `xl2' `xl3', labsize(small)) xscale(range(0.5 3.5)) xtitle("") ///
        ylabel(, angle(0)) ytitle("Beta")                                            ///
        title("`ttl'", size(medium))                                                 ///
        legend(order(1 "Interquartile range" 2 "Mean, equal-weighted" 3 "Mean, asset-weighted") ///
               rows(1) size(small) region(lcolor(white)))                            ///
        graphregion(color(white)) plotregion(color(white)) name(g_`y', replace)
}
graph combine g_exp g_inc, cols(2) ycommon xsize(12) ysize(5) graphregion(color(white))
graph export "$figures/fig_q2_beta_by_window.png", replace width(2000)


*------------------------------------------------------------------------------
* Figure Q2.5: decomposition of the change in the asset-weighted mean expense beta
*------------------------------------------------------------------------------

use "$clean/q2_window_stats.dta", clear
keep if !missing(total)
keep window total within between cross entry exit
rename (total within between cross entry exit) (v1 v2 v3 v4 v5 v6)
reshape long v, i(window) j(component)
label define comp_lbl 1 "Total" 2 "Within" 3 "Between" 4 "Cross" 5 "Entry" 6 "Exit"
label values component comp_lbl
label define pair_lbl 2 "W1 to W2" 3 "W2 to W3"
label values window pair_lbl

graph bar v, over(component) over(window) asyvars                                    ///
    blabel(bar, format(%5.3f) size(vsmall))                                          ///
    yline(0, lcolor(gs10)) ylabel(, angle(0) format(%4.2f) labsize(small))                         ///
    ytitle("Change in weighted mean beta", size(small) margin(r=4))                                ///
    legend(rows(1) size(small) region(lcolor(white)))                                ///
    note("Within: same banks' betas changed. Between: same banks' asset weights changed. Entry/exit: banks with" ///
         "a beta in only one of the two windows (includes banks with too few usable quarters).", size(vsmall)) ///
    graphregion(color(white)) plotregion(color(white))
graph export "$figures/fig_q2_decomposition.png", replace width(2000)
