********************************************************************************
*							1_program_controls.do							   *
********************************************************************************
/*******************************************************************************
* Builds a program-level dataset of baseline controls (44 rows, one per CASA
* program) from raw county-level data:
*   - 2020 Decennial Census P.L. 94-171, table P2 (Hispanic / race)
*   - 2016-2020 ACS 5-year, table B19013 (median household income)
*   - 2016-2020 ACS 5-year, table S1701 (poverty status)
*   - CA DOJ OpenJustice arrest data, 1980-2025 (violent and drug arrests)
*
* Counties are mapped to programs
*
* Aggregation to the program level:
*   - Counts (population, Hispanic, Black, poverty universe, below poverty,
*     arrests) are summed across the program's counties, and percentages and
*     per-capita rates are recomputed from those sums.
*   - Median household income is averaged across counties, weighted by 2020
*     Census population.
*
*******************************************************************************/

clear all
set more off

*------------------------------------------------------------------------------*
* 1. County -> program crosswalk (baseline year 2021)
*------------------------------------------------------------------------------*
use program_name year counties using "$cleandata/instr_reg.dta", clear
keep if year == 2021
drop year

split counties, parse(",") gen(cty)
drop counties
reshape long cty, i(program_name) j(k)
drop if missing(cty)
gen county = strtrim(cty)
keep program_name county

isid county
tempfile xwalk
save `xwalk'

*------------------------------------------------------------------------------*
* 2. 2020 Census P2: total population, Hispanic, non-Hispanic Black alone
*------------------------------------------------------------------------------*
import delimited using "$rawdata/Census/DECENNIALPL2020.P2-2026-11-29T235000.csv", ///
	varnames(nonames) stringcols(_all) encoding("utf-8") bindquote(strict) clear

rename v1 rowlab
* row labels are indented with non-breaking spaces
replace rowlab = ustrregexra(rowlab, "^[\s ]+|[\s ]+$", "")
gen row = _n

keep if row == 1 | inlist(rowlab, "Total:", "Hispanic or Latino", "Black or African American alone")
reshape long v, i(row) j(col)
bysort col (row): gen header = v[1]
drop if row == 1

gen measure = ""
replace measure = "pop"   if rowlab == "Total:"
replace measure = "hisp"  if rowlab == "Hispanic or Latino"
replace measure = "black" if rowlab == "Black or African American alone"

gen county = subinstr(header, " County, California", "", 1)
keep county measure v
reshape wide v, i(county) j(measure) string
rename v* *
destring pop hisp black, replace ignore(",")

assert _N == 58
tempfile p2
save `p2'

*------------------------------------------------------------------------------*
* 3. ACS 2016-2020 B19013: median household income
*------------------------------------------------------------------------------*
import delimited using "$rawdata/Census/ACSDT5Y2020.B19013-2026-11-29T235115.csv", ///
	varnames(nonames) stringcols(_all) encoding("utf-8") bindquote(strict) clear

rename v1 rowlab
gen row = _n
keep if row <= 2
reshape long v, i(row) j(col)
bysort col (row): gen header = v[1]
drop if row == 1

keep if strpos(header, "!!Estimate") > 0
gen county = substr(header, 1, strpos(header, " County, California") - 1)
rename v medinc
keep county medinc
destring medinc, replace ignore(",")

assert _N == 58
tempfile b19013
save `b19013'

*------------------------------------------------------------------------------*
* 4. ACS 2016-2020 S1701: poverty universe and population below poverty
*------------------------------------------------------------------------------*
import delimited using "$rawdata/Census/ACSST5Y2020.S1701-2026-11-29T235229.csv", ///
	varnames(nonames) stringcols(_all) encoding("utf-8") bindquote(strict) clear

rename v1 rowlab
replace rowlab = ustrregexra(rowlab, "^[\s ]+|[\s ]+$", "")
gen row = _n

keep if row == 1 | rowlab == "Population for whom poverty status is determined"
reshape long v, i(row) j(col)
bysort col (row): gen header = v[1]
drop if row == 1

gen measure = ""
replace measure = "pov_univ"  if strpos(header, "!!Total!!Estimate") > 0
replace measure = "pov_below" if strpos(header, "!!Below poverty level!!Estimate") > 0
keep if measure != ""

gen county = substr(header, 1, strpos(header, " County, California") - 1)
keep county measure v
reshape wide v, i(county) j(measure) string
rename v* *
destring pov_univ pov_below, replace ignore(",")

assert _N == 58
tempfile s1701
save `s1701'

*------------------------------------------------------------------------------*
* 5. CA DOJ arrests: violent and felony drug arrests, average 2022-2024
*------------------------------------------------------------------------------*
import delimited using "$rawdata/DOJ/OnlineArrestData1980-2025.csv", varnames(1) clear

keep if inrange(year, 2022, 2024)
collapse (sum) violent f_drugoff, by(county year)

* every county should have all three years
bysort county: assert _N == 3
collapse (mean) violent f_drugoff, by(county)
replace county = subinstr(county, " County", "", 1)

assert _N == 58
tempfile arrests
save `arrests'

*------------------------------------------------------------------------------*
* 6. Combine county files and aggregate to programs
*------------------------------------------------------------------------------*
use `p2', clear
merge 1:1 county using `b19013', assert(match) nogen
merge 1:1 county using `s1701',  assert(match) nogen
merge 1:1 county using `arrests', assert(match) nogen

* counties not served by a program in 2021 drop out here
merge 1:1 county using `xwalk', assert(master match) keep(match) nogen

gen medinc_x_pop = medinc * pop

collapse (sum) pop hisp black pov_univ pov_below violent f_drugoff medinc_x_pop, by(program_name)

assert _N == 44

gen pop20_census  = pop
gen pct_black20   = 100 * black / pop
gen pct_hisp20    = 100 * hisp / pop
gen medinc20      = medinc_x_pop / pop
gen pct_pov20     = 100 * pov_below / pov_univ
gen viol_arr_pc   = 1000 * violent / pop
gen drug_arr_pc   = 1000 * f_drugoff / pop

keep program_name pop20_census pct_black20 pct_hisp20 medinc20 pct_pov20 viol_arr_pc drug_arr_pc
order program_name pop20_census pct_black20 pct_hisp20 medinc20 pct_pov20 viol_arr_pc drug_arr_pc

*------------------------------------------------------------------------------*
* 7. Labels and save
*------------------------------------------------------------------------------*
label variable program_name "CASA program name (matches instr_reg.dta)"
label variable pop20_census "Total population, 2020 (Census P.L. 94-171 P2), sum of program counties"
label variable pct_black20  "% non-Hispanic Black alone, 2020 (Census P2), from summed county counts"
label variable pct_hisp20   "% Hispanic or Latino, 2020 (Census P2), from summed county counts"
label variable medinc20     "Median HH income, 2020 $ (ACS 2016-20 B19013), county pop-weighted mean"
label variable pct_pov20    "% below poverty line (ACS 2016-20 S1701), from summed county counts"
label variable viol_arr_pc  "Violent arrests per 1,000 pop, avg 2022-24 (CA DOJ), 2020 Census pop"
label variable drug_arr_pc  "Felony drug arrests per 1,000 pop, avg 2022-24 (CA DOJ), 2020 Census pop"

label data "Program-level baseline controls; counties mapped to programs as of 2021"

isid program_name
compress
save "$cleandata/program_controls.dta", replace
