*********************************************************************************
** Purpose: IV regressions and tables
** Author: Michael
** Date: November 16, 2026
*********************************************************************************

* Clear environment
clear all
macro drop _all

* Find and run build/code/SetGlobals.do (runglobals.ado in PERSONAL ado folder)
runglobals

* Packages used: ssc install ftools ; ssc install reghdfe ; ssc install ivreg2 ; ssc install ranktest ; ssc install ivreghdfe ; ssc install weakivtest

********************************************************************************
* 				Import data and define locals for iv regressions			   *
********************************************************************************

* import data (made in 08_predictions.do)
use "$onedrive/data/clean_data/instr_reg.dta", clear

* merge in control variables data
merge m:1 program_name using "$cleandata/program_controls.dta", assert(match) nogen


local base 2021                    // pre-period year
local mlos_log 1                   // 1 = median length of stay in logs, 0 = in levels (updates the outcome and the table labels)

** Outcomes (in levels; differenced from 2021 below), with names for the table headers
local outcomes "mlos_total place_stability permanence_12m"
local t_mlos_total       "Median Length of Stay"
local t_place_stability  "Placement Stability"
local t_permanence_12m   "Permanency within 12 Months"
local h1_mlos_total      "Median length"
local h2_mlos_total      "of stay"
local h1_place_stability "Placement"
local h2_place_stability "stability"
local h1_permanence_12m  "Permanency"
local h2_permanence_12m  "within 12 months"

** Dependent variable labels for the table headers
local dv_mlos_total      "Change in median length of stay"
local dv_place_stability "Change in placement stability"
local dv_permanence_12m  "Change in permanency"

** Log version of median length of stay: replace its labels when the switch is on
if `mlos_log' {
	local t_mlos_total  "Log Median Length of Stay"
	local h1_mlos_total "Log median length"
	local dv_mlos_total "Change in log median length of stay"
}

** Two versions of funding, each with its own tables (see the loop over unit below):
**   log: treatment and instrument are changes in log state funding since 2021 (log points, roughly the percent change).
**        Coefficients are the change in the outcome for a 1 log-point increase in funding; for a 10% increase multiply by about 0.095.
**        The smearing factors from 08 are constant shifts in logs, absorbed by the year fixed effects.
**   pc:  treatment and instrument are changes in state funding per child in care in 2021, in thousands of dollars (levels, not logs).
**        The denominator is fixed at 2021, so caseload changes don't enter. Coefficients are the change in the outcome for one thousand dollars more per child.
**        Predictions are 08's log predictions converted to dollars (exp times the smearing factor) and divided by 2021 children in care (*_pc0 from 08).
** With mlos_log = 1, the median length of stay coefficient in the log version is an elasticity.


** Fixed effects and controls
** Everything is a change from 2021, so the program fixed effect is already differenced out (like Dahl & Lochner's d02 variables). Only year effects are needed.
local fe   "year"                  // add "year#c.b_ln_pop" to compare programs of the same size (b_ln_pop = 2021 ln population, made in 08)
local fe_iv "i.year"               // the same fixed effects as dummies, for the ivreg2 runs behind the effective F (keep in line with fe)
local ctrl ""                      // Which controls do we add?
local samp "has_program & inrange(year, 2022, 2024)" // Supplemental years only: the instrument (change in funding from the formula change) is defined 2022-2024

** Standard errors: heteroskedasticity-robust and clustered by program (the panel unit), so errors can be correlated across a program's years.
** Weak-instrument benchmark: Montiel Olea-Pflueger effective F (weakivtest), robust to clustering, compared with its critical value for a 5% test with at most 10% bias (tau = 10%).

xtset prog_id year

********************************************************************************
* 							Helper programs for the tables					   *
********************************************************************************

** Coefficient with stars (** 5%, * 10%, as in Dahl & Lochner) and standard error in parentheses
capture program drop cellfmt
program define cellfmt, rclass
	args b se df
	if missing(`se') | `se' == 0 {
		return local b "."
		return local se ""
		exit
	}
	local p = cond(missing(`df'), 2 * normal(-abs(`b' / `se')), 2 * ttail(`df', abs(`b' / `se')))
	local st = cond(`p' < 0.05, "\textsuperscript{**}", cond(`p' < 0.10, "\textsuperscript{*}", ""))
	local bs  = strtrim(string(`b',  "%9.3f"))
	local ses = strtrim(string(`se', "%9.3f"))
	return local b  "`bs'`st'"
	return local se "(`ses')"
end

** One table row: label, then the stored result for each column (results are kept in globals R_<key><column>)
capture program drop texrow
program define texrow
	args handle label key ncol
	local r "`label'"
	forvalues j = 1/`ncol' {
		local r "`r' & ${R_`key'`j'}"
	}
	file write `handle' "`r' \\" _n
end

** Header for tables whose columns are outcomes: outcome names on two lines, then column numbers. stub = text for the first cell of the outcome-name row (e.g. "Sample:")
capture program drop texhead
program define texhead
	args handle stub
	local r1 "`stub'"
	local r2 ""
	local r3 ""
	forvalues j = 1/$NOUT {
		local r1 "`r1' & ${H1_`j'}"
		local r2 "`r2' & ${H2_`j'}"
		local r3 "`r3' & (`j')"
	}
	file write `handle' "`r1' \\" _n "`r2' \\" _n "`r3' \\" _n "\midrule" _n
end

local j = 0
foreach v of local outcomes {
	local ++j
	global H1_`j' "`h1_`v''"
	global H2_`j' "`h2_`v''"
}
global NOUT = `j'

********************************************************************************
* 		Loop over the two versions of funding: log and per child			   *
********************************************************************************

foreach unit in log pc {
preserve

********************************************************************************
* 						Treatment, instrument and outcome				       *
********************************************************************************

if "`unit'" == "log" {
	** Treatment: change in log state funding since 2021 = ln(funding this year) - ln(funding in 2021). F0_act = actual 2021 funding (from 08). Exactly 0 in 2021.
	gen double dlnfund = ln(total_fund) - ln(F0_act)

	** Instrument: change in log funding due to the formula change = ln F1(X0) - ln F0(X0), both formulas at 2021 characteristics (from 08)
	**   Pooled model (one formula for 2022-2024): F1_X0_pool
	gen double zln = ln(F1_X0_pool) - ln(F0_X0)
	**   Year-by-year models (a formula for each year): F1_X0
	gen double zln_yr = ln(F1_X0) - ln(F0_X0)
	**   Averaged annual instrument: average of the three year-by-year predictions, ln F_t(X0) for t = 2022-2024 (each from its own model), minus ln F0(X0). One value per program, the same in every year.
	bysort prog_id: egen double lnF1_bar = mean(cond(inrange(year, 2022, 2024), ln(F1_X0), .))
	gen double zln_avg = lnF1_bar - ln(F0_X0)

	** Table labels and file suffix
	local sfx     ""
	local lab_d   "\(\Delta\) log state funding"
	local lab_z   "Predicted change in log funding"
	local head_fs "Change in log state funding since 2021"
}

if "`unit'" == "pc" {
	** Treatment: change in state funding per child in care in 2021 since 2021, in thousands of dollars = (funding this year - funding in 2021) / children in care in 2021 / 1,000. Exactly 0 in 2021.
	** total_fund_pc0 and F0_act_pc0 = actual funding this year and in 2021, each divided by 2021 children in care (from 08). Variable names are kept from the log version so the code below is unchanged.
	gen double dlnfund = (total_fund_pc0 - F0_act_pc0) / 1000

	** Instrument: change in funding per child due to the formula change = [F1(X0) - F0(X0)] / children in care in 2021 / 1,000, both formulas at 2021 characteristics (from 08)
	**   Pooled model (one formula for 2022-2024): F1_X0_pool_pc0
	gen double zln = (F1_X0_pool_pc0 - F0_X0_pc0) / 1000
	**   Year-by-year models (a formula for each year): F1_X0_pc0
	gen double zln_yr = (F1_X0_pc0 - F0_X0_pc0) / 1000
	**   Averaged annual instrument: average of the three year-by-year predictions per child, minus the old-formula prediction per child. One value per program, the same in every year.
	bysort prog_id: egen double F1_bar_pc0 = mean(cond(inrange(year, 2022, 2024), F1_X0_pc0, .))
	gen double zln_avg = (F1_bar_pc0 - F0_X0_pc0) / 1000

	** Table labels and file suffix
	local sfx     "_pc"
	local lab_d   "\(\Delta\) state funding per child (thousands of dollars)"
	local lab_z   "Predicted change in funding per child (thousands of dollars)"
	local head_fs "Change in state funding per child since 2021 (thousands of dollars)"
}

local d        "dlnfund"
local z_pooled "zln"
local z_avg    "zln_avg"

** Outcomes: change since 2021, to match the treatment and instrument
** With mlos_log = 1, median length of stay is logged first, so dy_mlos_total = ln(mlos_total) - ln(mlos_total in 2021)
foreach v of local outcomes {
	local yv "`v'"
	if `mlos_log' & "`v'" == "mlos_total" {
		gen double ln_mlos_total = ln(mlos_total)
		local yv "ln_mlos_total"
	}
	bysort prog_id: egen double y0_`v' = max(cond(year == `base', `yv', .))
	gen double dy_`v' = `yv' - y0_`v'
}

** Year-specific endogenous variables and instruments (change in that year, 0 otherwise). Year instruments come from the year-by-year models, as in 08 (Z_2022-Z_2024).
foreach t in 2022 2023 2024 {
	gen double d_`t'   = `d'    * (year == `t')
	gen double zln_`t' = zln_yr * (year == `t')
}
local d_nonpooled "d_2022 d_2023 d_2024"
local z_nonpooled "zln_2022 zln_2023 zln_2024"


** Last year's change in log funding per child and instrument. In 2021 both are 0 by construction (no change from itself), so 2022's lag is 0.
replace `d'        = 0 if year == `base'
replace `z_pooled' = 0 if year == `base'
bysort prog_id (year): gen double d_lag = `d'[_n-1]        if year == year[_n-1] + 1
bysort prog_id (year): gen double z_lag = `z_pooled'[_n-1] if year == year[_n-1] + 1

** Pre-trend check (section E): average instrument over 2022-2024, one value per program
bysort prog_id: egen double zbar = mean(cond(inrange(year, 2022, 2024), `z_pooled', .))

********************************************************************************
* 								Run iv regressions						       *
********************************************************************************

* set control variables for regressions
local controls "pct_black20 pct_hisp20 medinc20 pct_pov20 viol_arr_pc drug_arr_pc"

local j = 0
foreach v of local outcomes {
	local ++j
	display as text _n "==================== `v' ===================="
	capture drop esamp_pool esamp_avg esamp_iv3 esamp_yr esamp_lag

	***** Pooled: all three years together (one endogenous, one instrument)
	** Assumes a unit of funding has the same effect in every year. Just-identified.
	** Report: the Kleibergen-Paap rk Wald F (cluster-robust first-stage F) and the Anderson-Rubin test; both are in the ivreghdfe output.
	ivreghdfe dy_`v' (`d' = `z_pooled') `controls' if `samp', absorb(`fe') cluster(prog_id) first
	gen esamp_pool = e(sample)
	cellfmt `=_b[`d']' `=_se[`d']' `=e(df_r)'
	global R_`v'_b3  "`r(b)'"
	global R_`v'_se3 "`r(se)'"
	global R_`v'_f3  = strtrim(string(e(widstat), "%9.2f"))
	global R_`v'_r23 = strtrim(string(e(r2),      "%9.3f"))
	global R_`v'_n3  = strtrim(string(e(N),       "%9.0fc"))
	global R_`v'_pfe3 "No"
	global R_`v'_yfe3 "Yes"

	* First stage by hand, with cluster-robust F (Panel A of the first-stage table)
	reghdfe `d' `z_pooled' `controls' if esamp_pool, absorb(`fe') cluster(prog_id)
	cellfmt `=_b[`z_pooled']' `=_se[`z_pooled']' `=e(df_r)'
	global R_fsA_b`j'  "`r(b)'"
	global R_fsA_se`j' "`r(se)'"
	global R_fsA_r2`j' = strtrim(string(e(r2), "%9.3f"))
	global R_fsA_n`j'  = strtrim(string(e(N),  "%9.0fc"))
	testparm `z_pooled'
	global R_fsA_f`j' = strtrim(string(r(F), "%9.2f"))

	***** OLS (no instrument), on the same sample as the pooled IV
	* (1) No fixed effects
	reg dy_`v' `d' `controls' if esamp_pool, cluster(prog_id)
	cellfmt `=_b[`d']' `=_se[`d']' `=e(df_r)'
	global R_`v'_b1  "`r(b)'"
	global R_`v'_se1 "`r(se)'"
	global R_`v'_f1  ""
	global R_`v'_r21 = strtrim(string(e(r2), "%9.3f"))
	global R_`v'_n1  = strtrim(string(e(N),  "%9.0fc"))
	global R_`v'_pfe1 "No"
	global R_`v'_yfe1 "No"

	* (2) Program and year fixed effects
	reghdfe dy_`v' `d' if esamp_pool, absorb(prog_id year) cluster(prog_id)
	cellfmt `=_b[`d']' `=_se[`d']' `=e(df_r)'
	global R_`v'_b2  "`r(b)'"
	global R_`v'_se2 "`r(se)'"
	global R_`v'_f2  ""
	global R_`v'_r22 = strtrim(string(e(r2), "%9.3f"))
	global R_`v'_n2  = strtrim(string(e(N),  "%9.0fc"))
	global R_`v'_pfe2 "Yes"
	global R_`v'_yfe2 "Yes"

	***** Averaged annual instrument (one endogenous, one instrument)
	** The three year-by-year predictions averaged into one instrument per program. Just-identified, like the pooled spec.
	ivreghdfe dy_`v' (`d' = `z_avg') `controls' if `samp', absorb(`fe') cluster(prog_id) first
	gen esamp_avg = e(sample)
	cellfmt `=_b[`d']' `=_se[`d']' `=e(df_r)'
	global R_`v'_b4  "`r(b)'"
	global R_`v'_se4 "`r(se)'"
	global R_`v'_f4  = strtrim(string(e(widstat), "%9.2f"))
	global R_`v'_r24 = strtrim(string(e(r2),      "%9.3f"))
	global R_`v'_n4  = strtrim(string(e(N),       "%9.0fc"))
	global R_`v'_pfe4 "No"
	global R_`v'_yfe4 "Yes"

	* First stage by hand, with cluster-robust F (Panel B of the first-stage table)
	reghdfe `d' `z_avg' `controls' if esamp_avg, absorb(`fe') cluster(prog_id)
	cellfmt `=_b[`z_avg']' `=_se[`z_avg']' `=e(df_r)'
	global R_fsM_b`j'  "`r(b)'"
	global R_fsM_se`j' "`r(se)'"
	global R_fsM_r2`j' = strtrim(string(e(r2), "%9.3f"))
	global R_fsM_n`j'  = strtrim(string(e(N),  "%9.0fc"))
	testparm `z_avg'
	global R_fsM_f`j' = strtrim(string(r(F), "%9.2f"))

	***** Pooled effect, three instruments (one endogenous, overidentified)
	** Same single effect as above, identified from each year's instrument. Hansen J (in the output) tests whether the three years point to the same effect.
	ivreghdfe dy_`v' (`d' = `z_nonpooled') `controls' if `samp', absorb(`fe') cluster(prog_id) first
	gen esamp_iv3 = e(sample)
	cellfmt `=_b[`d']' `=_se[`d']' `=e(df_r)'
	global R_`v'_b5  "`r(b)'"
	global R_`v'_se5 "`r(se)'"
	global R_`v'_f5  = strtrim(string(e(widstat), "%9.2f"))
	global R_`v'_r25 = strtrim(string(e(r2),      "%9.3f"))
	global R_`v'_n5  = strtrim(string(e(N),       "%9.0fc"))
	global R_`v'_pfe5 "No"
	global R_`v'_yfe5 "Yes"

	* First stage on this spec's sample (Panel C of the first-stage table)
	reghdfe `d' `z_nonpooled' `controls' if esamp_iv3, absorb(`fe') cluster(prog_id)
	foreach t in 2022 2023 2024 {
		cellfmt `=_b[zln_`t']' `=_se[zln_`t']' `=e(df_r)'
		global R_fsB_b`t'_`j'  "`r(b)'"
		global R_fsB_se`t'_`j' "`r(se)'"
	}
	global R_fsB_r2`j' = strtrim(string(e(r2), "%9.3f"))
	global R_fsB_n`j'  = strtrim(string(e(N),  "%9.0fc"))
	testparm `z_nonpooled'
	global R_fsB_f`j' = strtrim(string(r(F), "%9.2f"))

	* Effective F and its benchmark (Panel C): with three instruments the critical value depends on the data, so weakivtest computes it
	ivreg2 dy_`v' (`d' = `z_nonpooled') `fe_iv' `controls' if esamp_iv3, cluster(prog_id)
	weakivtest
	global R_fsB_feff`j' = strtrim(string(r(F_eff),     "%9.2f"))
	global R_fsB_cv`j'   = strtrim(string(r(c_TSLS_10), "%9.2f"))

	***** By year: each year's funding gets its own instrument (three endogenous, three instruments)
	** Lets the effect differ by year. Each first stage only uses one year of data, so check the Sanderson-Windmeijer F for EACH endogenous variable (in the first-stage output), not just the joint F.
	** Funding is persistent across years, so the 2023 and 2024 effects partly pick up earlier years' money. More of a check than what we should be doing
	ivreghdfe dy_`v' (`d_nonpooled' = `z_nonpooled') `controls' if `samp', absorb(`fe') cluster(prog_id) first
	foreach t in 2022 2023 2024 {
		cellfmt `=_b[d_`t']' `=_se[d_`t']' `=e(df_r)'
		global R_yr_b`t'_`j'  "`r(b)'"
		global R_yr_se`t'_`j' "`r(se)'"
	}
	global R_yr_n`j' = strtrim(string(e(N), "%9.0fc"))
	gen esamp_yr = e(sample)
	lincom (d_2022 + d_2023 + d_2024) / 3    // average effect across the three years (this is similar to what Gordon does I think)
	cellfmt `=r(estimate)' `=r(se)' `=r(df)'
	global R_yr_avg_b`j'  "`r(b)'"
	global R_yr_avg_se`j' "`r(se)'"

	* The three first stages by hand, each with a cluster-robust joint F
	local fl ""
	foreach t in 2022 2023 2024 {
		reghdfe d_`t' `z_nonpooled' `controls' if esamp_yr, absorb(`fe') cluster(prog_id)
		testparm `z_nonpooled'
		local fl = "`fl'" + cond("`fl'" == "", "", ", ") + strtrim(string(r(F), "%9.2f"))
	}
	global R_yr_f`j' "`fl'"

	***** Current and last year's funding (two endogenous, two instruments)
	** Does money take a year to show up in outcomes? The sum is the cumulative effect of a log point of funding kept for two years. Dahl does something like this in Table 5. Maybe it makes sense in our setting?
	** Only 2023-2024 have a nonzero lag, so this first stage will be weaker.
	ivreghdfe dy_`v' (`d' d_lag = `z_pooled' z_lag) `controls' if `samp', absorb(`fe') cluster(prog_id) first
	cellfmt `=_b[`d']' `=_se[`d']' `=e(df_r)'
	global R_lag_b0_`j'  "`r(b)'"
	global R_lag_se0_`j' "`r(se)'"
	cellfmt `=_b[d_lag]' `=_se[d_lag]' `=e(df_r)'
	global R_lag_b1_`j'  "`r(b)'"
	global R_lag_se1_`j' "`r(se)'"
	global R_lag_n`j' = strtrim(string(e(N), "%9.0fc"))
	gen esamp_lag = e(sample)
	lincom `d' + d_lag
	cellfmt `=r(estimate)' `=r(se)' `=r(df)'
	global R_lag_sum_b`j'  "`r(b)'"
	global R_lag_sum_se`j' "`r(se)'"

	* The two first stages by hand
	reghdfe `d'  `z_pooled' z_lag `controls' if esamp_lag, absorb(`fe') cluster(prog_id)
	testparm `z_pooled' z_lag
	local f0 = strtrim(string(r(F), "%9.2f"))
	reghdfe d_lag `z_pooled' z_lag `controls' if esamp_lag, absorb(`fe') cluster(prog_id)
	testparm `z_pooled' z_lag
	local f1 = strtrim(string(r(F), "%9.2f"))
	global R_lag_f`j' "`f0', `f1'"

	***** Pre-trend check (placebo): before the money arrived, the instrument shouldn't predict changes in the outcome
	** Changes from 2021 in 2018-2020 regressed on the program's (future) instrument. Coefficients should be near 0.
	reghdfe dy_`v' c.zbar#i.year `controls' if has_program & inrange(year, 2018, 2020), absorb(`fe') cluster(prog_id)
}

********************************************************************************
* 	Table 1: OLS and IV estimates, all outcomes in one table				   *
* 	(rows = specifications, columns = outcomes; like Table 5 in Clemens, Hoxie & Veuger 2025)
********************************************************************************

** Rearrange the stored results so each specification is a row block and each outcome is a column: R_s<spec>_<stat><outcome column>
** Specs: 1 = OLS no FE, 2 = OLS program + year FE, 3 = IV pooled instrument, 4 = IV averaged annual instrument, 5 = IV annual instrument
local j = 0
foreach v of local outcomes {
	local ++j
	forvalues s = 1/5 {
		foreach k in b se f r2 n {
			global R_s`s'_`k'`j' "${R_`v'_`k'`s'}"
		}
	}
}

file open tab using "$analysisoutput/tables/iv_all_outcomes`sfx'.tex", write replace
file write tab "\begin{table}[htbp]" _n "\centering" _n
file write tab "\label{tab:iv_all_outcomes`sfx'}" _n
file write tab "\begin{tabular}{l*{$NOUT}{c}}" _n "\toprule" _n
** Dependent variables as a header across all columns; each column is one outcome
file write tab " & \multicolumn{$NOUT}{c}{Change since 2021 in:} \\" _n
file write tab "\cmidrule(lr){2-`=$NOUT+1'}" _n

** Outcome names on two lines, then Panel A's label on the same row as the column numbers (as in Clemens, Hoxie & Veuger Table 5)
local r1 ""
local r2 ""
local r3 "\textit{Panel A: OLS + controls}"
forvalues j = 1/$NOUT {
	local r1 "`r1' & ${H1_`j'}"
	local r2 "`r2' & ${H2_`j'}"
	local r3 "`r3' & (`j')"
}
file write tab "`r1' \\" _n "`r2' \\" _n "`r3' \\" _n "\midrule" _n

texrow tab "`lab_d'" s1_b $NOUT
texrow tab "" s1_se $NOUT
texrow tab "R\textsuperscript{2}" s1_r2 $NOUT
texrow tab "Observations" s1_n $NOUT
file write tab "\addlinespace" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel B: OLS + program and year fixed effects}} \\" _n "\midrule" _n
texrow tab "`lab_d'" s2_b $NOUT
texrow tab "" s2_se $NOUT
texrow tab "R\textsuperscript{2}" s2_r2 $NOUT
texrow tab "Observations" s2_n $NOUT
file write tab "\addlinespace" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel C: Pooled instrument + year fixed effects + controls}} \\" _n "\midrule" _n
texrow tab "`lab_d'" s3_b $NOUT
texrow tab "" s3_se $NOUT
texrow tab "First-stage F-statistic" s3_f $NOUT
texrow tab "Observations" s3_n $NOUT
file write tab "\addlinespace" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel D: Averaged annual instrument + year fixed effects + controls}} \\" _n "\midrule" _n
texrow tab "`lab_d'" s4_b $NOUT
texrow tab "" s4_se $NOUT
texrow tab "First-stage F-statistic" s4_f $NOUT
texrow tab "Observations" s4_n $NOUT
file write tab "\addlinespace" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel E: Annual instrument + year fixed effects + controls}} \\" _n "\midrule" _n
texrow tab "`lab_d'" s5_b $NOUT
texrow tab "" s5_se $NOUT
texrow tab "First-stage F-statistic" s5_f $NOUT
texrow tab "Observations" s5_n $NOUT

file write tab "\bottomrule" _n "\end{tabular}" _n "\end{table}" _n
file close tab

********************************************************************************
* 				Table 2: First stages of the three IV specs				   *
********************************************************************************

file open tab using "$analysisoutput/tables/iv_first_stage`sfx'.tex", write replace
file write tab "\begin{table}[htbp]" _n "\centering" _n
file write tab "\label{tab:iv_first_stage`sfx'}" _n
file write tab "\begin{tabular}{l*{$NOUT}{c}}" _n "\toprule" _n
** Dependent variable as a header across all columns; the columns are the samples for each outcome
file write tab " & \multicolumn{$NOUT}{c}{`head_fs'} \\" _n
file write tab "\cmidrule(lr){2-`=$NOUT+1'}" _n

** Outcome names on two lines, then Panel A's label on the same row as the column numbers (as in Table 1)
local r1 ""
local r2 ""
local r3 "\textit{Panel A: Pooled instrument + year fixed effects + controls}"
forvalues j = 1/$NOUT {
	local r1 "`r1' & ${H1_`j'}"
	local r2 "`r2' & ${H2_`j'}"
	local r3 "`r3' & (`j')"
}
file write tab "`r1' \\" _n "`r2' \\" _n "`r3' \\" _n "\midrule" _n

texrow tab "`lab_z'" fsA_b $NOUT
texrow tab "" fsA_se $NOUT
texrow tab "F-statistic on instrument" fsA_f $NOUT
texrow tab "R\textsuperscript{2}" fsA_r2 $NOUT
texrow tab "Observations" fsA_n $NOUT
file write tab "\addlinespace" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel B: Averaged annual instrument + year fixed effects + controls}} \\" _n "\midrule" _n
texrow tab "`lab_z'" fsM_b $NOUT
texrow tab "" fsM_se $NOUT
texrow tab "F-statistic on instrument" fsM_f $NOUT
texrow tab "R\textsuperscript{2}" fsM_r2 $NOUT
texrow tab "Observations" fsM_n $NOUT
file write tab "\addlinespace" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel C: Annual instrument + year fixed effects + controls}} \\" _n "\midrule" _n
foreach t in 2022 2023 2024 {
	texrow tab "`lab_z' \(\times\) `t'" fsB_b`t'_ $NOUT
	texrow tab "" fsB_se`t'_ $NOUT
}
texrow tab "F-statistic on instruments (joint)" fsB_f $NOUT
texrow tab "Effective F-statistic" fsB_feff $NOUT
texrow tab "Critical value (\(\tau\) = 10\%)" fsB_cv $NOUT
texrow tab "R\textsuperscript{2}" fsB_r2 $NOUT
texrow tab "Observations" fsB_n $NOUT

file write tab "\bottomrule" _n "\end{tabular}" _n "\end{table}" _n
file close tab

restore
}

********************************************************************************
* 		Table 3: Year-specific and lagged effects (export commented out)	   *
********************************************************************************

/*
file open tab using "$analysisoutput/tables/iv_year_lag.tex", write replace
file write tab "\begin{table}[htbp]" _n "\centering" _n
file write tab "\label{tab:iv_year_lag}" _n
file write tab "\begin{tabular}{l*{$NOUT}{c}}" _n "\toprule" _n
** Dependent variable as a header across all columns; each column is a different outcome
file write tab " & \multicolumn{$NOUT}{c}{Dependent variable: change in outcome since 2021} \\" _n
file write tab "\cmidrule(lr){2-`=$NOUT+1'}" _n
texhead tab "Outcome:"

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel A. Separate effect each year}} \\" _n
foreach t in 2022 2023 2024 {
	texrow tab "Change in log state funding per child \(\times\) `t'" yr_b`t'_ $NOUT
	texrow tab "" yr_se`t'_ $NOUT
}
texrow tab "Average of the three years" yr_avg_b $NOUT
texrow tab "" yr_avg_se $NOUT
texrow tab "First-stage F-statistics (2022, 2023, 2024)" yr_f $NOUT
texrow tab "Observations" yr_n $NOUT
file write tab "\midrule" _n

file write tab "\multicolumn{`=$NOUT+1'}{l}{\textit{Panel B. Current and last year's funding}} \\" _n
texrow tab "Change in log state funding per child, current year" lag_b0_ $NOUT
texrow tab "" lag_se0_ $NOUT
texrow tab "Change in log state funding per child, last year" lag_b1_ $NOUT
texrow tab "" lag_se1_ $NOUT
texrow tab "Sum of current and last year" lag_sum_b $NOUT
texrow tab "" lag_sum_se $NOUT
texrow tab "First-stage F-statistics (current, last year)" lag_f $NOUT
texrow tab "Observations" lag_n $NOUT

file write tab "\bottomrule" _n "\end{tabular}" _n "\end{table}" _n
file close tab
*/
