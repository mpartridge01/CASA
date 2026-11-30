********************************************************************************
** Purpose: Create table of means
** Date: 10/13/2026
** Author: Emily Marsh
********************************************************************************

********************************************************************************
*                              Run globals script                              *
********************************************************************************

* Clear environment
clear all
macro drop _all

* Find and run build/code/SetGlobals.do (runglobals.ado in PERSONAL ado folder)
runglobals

********************************************************************************
** Import data 
*******************************************************************************


use "$onedrive/data/clean_data/program_pop_fund_ccwip_990.dta", clear

keep if has_program

******************************************************************************
********** Creating the table ***********
******************************************************************************
/*

local vars    "baseline_pc supp_pc tot_fund_pc mlos_total reentry2"   // variables to summarize
local outfile "$onedrive/tables/summary_stats.tex"                 // output file
local title   "Summary Statistics"                // table title
local tablabel "tab:sumstats"                     // LaTeX \label{}
local dec     2                                   // decimal places


label var baseline_pc "Baseline funding per child"
label var supp_pc "Supplemental funding per child"
label var tot_fund_pc "Total funding per child"
label var mlos_total "Median length of stay (days)"
label var place_stability "Placement stability"
label var permanence_12m "Permanence within 12 months"


** Table **
estpost summarize `vars'

esttab using "`outfile'", replace                                         ///
    cells("mean(fmt(`dec')) sd(fmt(`dec')) count(fmt(%9.0fc)) min(fmt(`dec')) max(fmt(`dec'))") ///
    collabels("Mean" "Std. Dev." "N" "Min" "Max")                         ///
    label nomtitle nonumber noobs                                         ///
    booktabs                                              ///
	 prehead("\begin{table}[htbp]\centering" "\begin{threeparttable}" "\caption{`Means Table'}\label{`tablabel'}" "\begin{tabular}{lrrrrr}" "\toprule") ///
	     postfoot("\bottomrule" "\end{tabular}" "\begin{tablenotes}[flushleft]\footnotesize" "\item Notes: Foster care data from California Child Welfare Indicators Project, managed by University of California at Berkeley and the California Department of Social Services. Supplemental funding data scraped from Judicial Council Reports required under the California Budget Act of 2022. Baseline funding data scraped from the Family and Juvenile Law Advisory Committee reports to the Judicial Council. The unit of observation is at the county x year level. Baseline funding is between Fiscal Year (FY) 2015-2016 through FY 2025-2026. Supplemental funding is between FY 2022-2023 and FY 2024-2025. Per child refers to per child in foster care."  "\end{tablenotes}" "\end{threeparttable}" "\end{table}")

	

* Show the same table in the Results window as a check
esttab, cells("mean(fmt(`dec')) sd(fmt(`dec')) count(fmt(%9.0fc)) min(fmt(`dec')) max(fmt(`dec'))") ///
    collabels("Mean" "Std. Dev." "N" "Min" "Max")                         ///
    label nomtitle nonumber noobs

*/


*************************** REVISED ********************************************

drop if mi(program_name)

local vars     "baseline_pc supp_pc tot_fund_pc mlos_total place_stability permanence_12m"
local outfile  "$analysisoutput/tables/summary_stats_byperiod_v2.tex"
local dec      2

label var baseline_pc "Baseline funding per child"
label var supp_pc "Supplemental funding per child"
label var tot_fund_pc "Total funding per child"
label var mlos_total "Median length of stay (days)"
label var place_stability "Placement stability"
label var permanence_12m "Permanence within 12 months"


** Store stats for each period **
eststo clear
eststo pre:  estpost summarize `vars' if inrange(year, 2018, 2021)
count if inrange(year, 2018, 2021)
estadd scalar nobs = r(N) : pre

eststo post: estpost summarize `vars' if inrange(year, 2022, 2024)
count if inrange(year, 2022, 2024)
estadd scalar nobs = r(N) : post

** Table **
esttab pre post using "`outfile'", replace                                   ///
    cells(mean(fmt(`dec')) sd(par fmt(`dec')))                               ///
    mtitles("2018--2021" "2022--2024")                                       ///
    collabels(none) label nonumber noobs booktabs                            ///
    stats(nobs, labels("Observations") fmt(%9.0fc))                         ///
    prehead("\begin{table}[htbp]\centering" "\begin{threeparttable}"         ///
            "\begin{tabular}{lcc}" "\toprule")                               ///
    postfoot("\bottomrule" "\end{tabular}"                                   ///
             "\end{threeparttable}" "\end{table}")

** Check in Results window **
esttab pre post, cells(mean(fmt(`dec')) sd(par fmt(`dec')))                  ///
    mtitles("2018-2021" "2022-2024") collabels(none)                         ///
    label nonumber noobs stats(nobs, labels("Observations") fmt(%9.0fc))


*************************** FUNDING BY PERIOD ************************************
* Create funding by period table for presentation

** Funding in thousands of dollars for the table
gen double baseline_k = baseline_sum / 1000
gen double supp_k     = ca_casa_supplemental / 1000
label var baseline_k "Baseline funding (\textdollar 1,000s)"
label var supp_k     "Supplemental funding (\textdollar 1,000s)"

local fvars    "baseline_k supp_k"
local outfile2 "$analysisoutput/tables/funding_byperiod_pres.tex"

** Store stats for each period **
eststo clear
eststo pre:  estpost summarize `fvars' if inrange(year, 2018, 2021)
eststo post: estpost summarize `fvars' if inrange(year, 2022, 2024)

** Table: rows = funding type, columns = mean, min, max, N for each period **
esttab pre post using "`outfile2'", replace                                  ///
    cells("mean(fmt(%9.1fc)) min(fmt(%9.1fc)) max(fmt(%9.1fc)) count(fmt(%9.0fc))") ///
    collabels("Mean" "Min" "Max" "N")                                        ///
    mgroups("2018--2021" "2022--2024", pattern(1 1)                          ///
            prefix(\multicolumn{@span}{c}{) suffix(}) span                   ///
            erepeat(\cmidrule(lr){@span}))                                   ///
    label nomtitle nonumber noobs booktabs                                   ///
    prehead("\begin{table}[htbp]\centering" "\begin{threeparttable}"         ///
            "\begin{tabular}{l*{8}{c}}" "\toprule")                          ///
    postfoot("\bottomrule" "\end{tabular}"                                   ///
             "\end{threeparttable}" "\end{table}")

** Check in Results window **
esttab pre post, cells("mean(fmt(%9.1fc)) min(fmt(%9.1fc)) max(fmt(%9.1fc)) count(fmt(%9.0fc))") ///
    collabels("Mean" "Min" "Max" "N") mtitles("2018-2021" "2022-2024")      ///
    label nonumber noobs

