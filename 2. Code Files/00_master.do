/* ============================================================
   Bank Interest-Rate Sensitivity - Master File
   Author - Tejas Chhabra

   Sets the folder globals and the parameters, then runs
   Part I and Part II. Only this file needs editing.
   ============================================================ */

clear all
set more off
macro drop _all
capture log close


/************************************************
Setting up the Globals based on a defined file structure
(change base to the location of the project folder)
***********************************************/

global base    "D:/bank-interest-rate-sensitivity"
global code    "$base/2. Code Files"
global raw     "$base/3. Raw Data"
global clean   "$base/4. Clean Data"
global latex   "$base/5. Latex"
global figures "$latex/Figures"
global tables  "$latex/Tables"

cd "$base"


/************************************************
Parameters
***********************************************/

* Which parts to run (Question 2 needs the bank-quarter panel saved by Question 1)
global run_q1 1
global run_q2 1

* Question 1, Part 2 bank betas: minimum usable quarters and minimum SD of fed funds changes (pp)
global q1_minobs 20
global q1_minsd  0.10

* Question 2 bank-window betas
global q2_run_estimation 1             // 1 = estimate bank-window betas; 0 = use the saved file
global q2_minobs 16
global q2_minsd  0.10

* User-written packages from SSC (set to 1 on a machine that does not have them)
global install_packages 0

if $install_packages {
    foreach p in winsor2 runby estout binscatter ftools reghdfe {
        ssc install `p', replace
    }
}


/************************************************
Running the code
***********************************************/

if $run_q1 do "$code/01_bank_betas_cross_section.do"
if $run_q2 do "$code/02_beta_windows_decomposition.do"
