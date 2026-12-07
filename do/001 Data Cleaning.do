clear all

global path "C:\Users\xkosh\projects\national homelessness"
cd "$path"
global path_raw "$path/data/raw"
global path_temp "$path/data/temp"
global path_clean"$path/data/clean"
global censuskey 460239ccfbb4bb7b55090834e6add604f5f6851f						//for accessing ACS data via getcensus


* 1) Cleaning National Homelessness PIC 2007-2025 data
{
	
* A) import indiviudal year sheet, add year and append together. 
		** Reconcile vars longer than 32 chars by importing all rows, abbreviating varnames in row 2, renaming vars to abbreviations. 
{
local book "$path_raw/2007-2025-PIT-Counts-by-CoC.xlsx"
local ignorechars ",~"                                    // Match any characters ignored when destringing

tempfile combined comparison
tempname lookup source sample
frame create `lookup' strL category                       // Store the shared header crosswalk separately

// Collect original headers across all years
forvalues yr = 2025(-1)2007 {
    quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear
    keep in 1                                             // Keep only the original header row

    foreach v of varlist _all {
        frame post `lookup' (strtrim(`v'[1]))             // Preserve each complete header
    }
}

// Create one abbreviation mapping for all years
frame `lookup' {
    drop if category == ""
    compress category
    duplicates drop
    sort category
    generate long id = _n                                 // Unique identifier for resolving name collisions
    generate shortname = lower(category)
    replace shortname = ustrregexra(shortname, "[^a-z0-9]+", "_") // Replace spaces and punctuation with underscores

    local from overall unsheltered sheltered homelessness homeless individuals persons households children adults african_?american american_?indian alaska_?native native_?hawaiian pacific_?islander white black asian hispanic latino
    local to tot uns sh hml hml ind pers hh ch ad aa ai an nh pi wht blk asn hisp lat // Abbreviations match the preceding terms in order
    local nterms : word count `from'

    forvalues j = 1/`nterms' {
        local original : word `j' of `from'
        local abbreviation : word `j' of `to'
        replace shortname = ustrregexra(shortname, "`original'", "`abbreviation'") // _? allows an optional underscore
    }

    replace shortname = ustrregexra(shortname, "^_+|_+$", "") // Remove leading and trailing underscores
    generate str32 varname = strtoname(shortname)           // Create valid names capped at 32 characters
    replace varname = "CoCNumber" if inlist(shortname, "cocnumber", "coc_number")
    replace varname = "CoCName" if inlist(shortname, "cocname", "coc_name")

    bysort varname: generate collisions = _N
    replace varname = substr(varname, 1, 25) + "_" + string(id, "%06.0f") if (collisions > 1 & !inlist(varname, "CoCNumber", "CoCName")) | varname == "year" // Resolve collisions and reserve year for the generated year column
    bysort varname: assert _N == 1 | inlist(varname, "CoCNumber", "CoCName") // Allow only identifier spelling variants to share names

    keep category varname
    save "$path_temp/PIT_category_crosswalk.dta", replace
}

// Import, rename, filter, and append each year's wide data
forvalues yr = 2025(-1)2007 {
    quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear

    foreach v of varlist _all {
        local header = strtrim(`v'[1])
        if `"`header'"' == "" {
            drop `v'                                      // Exclude columns without headers
            continue
        }

        frame `lookup': quietly levelsof varname if category == `"`header'"', local(newname) clean // Retrieve the shared abbreviation
        local varlabel = usubstr(`v'[1], 1, 80)            // Preserve the original header within Stata's label limit
        label variable `v' `"`varlabel'"'
        rename `v' `newname'
    }

    drop in 1                                             // Remove the header after using it
    drop if strlen(CoCNumber) > 10 | CoCNumber == ""        // Drop description rows and blank CoC numbers
    compress CoCNumber                                    // Remove excess string storage width
    generate int year = `yr'

    if `yr' < 2025 append using `combined'
    quietly save `combined', replace
}

isid year CoCNumber                                        // Require one observation per year and CoC
order year CoCNumber
sort year CoCNumber
compress
save "$path_temp/PIT_wide.dta", replace
}

* B) Audit the loaded dataset against the original workbook
{
local book "$path_raw/2007-2025-PIT-Counts-by-CoC.xlsx"
local map "$path_raw/PIT_category_crosswalk.dta"             // Use the crosswalk matching the loaded dataset
local ignorechars ",~"

tempfile comparison
tempname lookup source sample                             // Define the temporary frame names for this execution

frame create `lookup'
frame `lookup': use "`map'", clear                         // Reload the saved crosswalk
frame create `source'

isid year CoCNumber                                        // Validate the currently loaded dataset
quietly ds
local loadedvars `r(varlist)'

forvalues yr = 2025(-1)2007 {
    display as text "Checking `yr'"
    local failed = 0

    frame put if year == `yr', into(`sample')              // Audit a copy without changing the loaded dataset
    frame `sample' {
        local nclean = _N
        sort CoCNumber                                    // Align rows before comparing values
        quietly save `comparison', replace
    }

    frame `source' {
        quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear

        foreach v of varlist _all {
            local header = strtrim(`v'[1])
            if `"`header'"' == "" {
                drop `v'
                continue
            }

            local key = lower(ustrregexra(`"`header'"', "[^a-zA-Z0-9]", ""))
            local newname ""

            if "`key'" == "cocnumber" local newname "CoCNumber" // Also support crosswalks from the earlier reshape script
            if "`key'" == "cocname" local newname "CoCName"
            if "`newname'" == "" {
                frame `lookup': quietly levelsof varname if category == `"`header'"', local(newname) clean
            }

            if "`newname'" == "" {
                display as error `"Header missing from crosswalk: `header'"'
                local failed = 1
                drop `v'
                continue
            }

            rename `v' `newname'
        }

        drop in 1
        drop if strlen(CoCNumber) > 10 | CoCNumber == ""    // Apply exactly the same filtering as the import
        compress CoCNumber
        assert _N > 0
        isid CoCNumber
        generate int year = `yr'
        sort CoCNumber

        if _N != `nclean' {
            display as error "Row count differs: Excel = " _N "; cleaned = `nclean'"
            local failed = 1
        }

        quietly ds
        local expected `r(varlist)'                       // Identify columns present in this year's Excel sheet

        foreach v of local expected {
            capture frame `sample': confirm numeric variable `v', exact // Check whether the cleaned column has been destringed
            if _rc == 0 {
                capture confirm string variable `v'
                if _rc == 0 {
                    quietly destring `v', replace ignore("`ignorechars'") // Convert the reference without forcing unexpected text to missing
                }
            }
        }

        capture noisily cf _all using `comparison'        // Compare column presence and values; labels are not compared
        if _rc != 0 local failed = 1
    }

    local extras : list loadedvars - expected             // Other years' columns should be missing when absent from this sheet
    foreach v of local extras {
        frame `sample': quietly count if !missing(`v')
        if r(N) > 0 {
            display as error "`v': populated in cleaned data but absent from Excel sheet `yr'"
            local failed = 1
        }
    }

    if `failed' == 0 display as result "`yr': PASS"
    if `failed' == 1 display as error "`yr': FAIL — see differences above"
    frame drop `sample'
}

frame drop `source' `lookup'
}

* C) Reconcile CoC mergers and changes overtime
{
	tempfile mergers names

preserve
    bysort CoCNumber (year): keep if _n == _N              // Retain the latest name for each surviving code
    keep CoCNumber CoCName
    save `names'

    import excel "$path_raw/2007-2025-PIT-Counts-by-CoC.xlsx", sheet("CoC Mergers") cellrange(A2) allstring clear
    rename (A B) (CoC_2025 successor)
    keep CoC_2025 successor
    replace CoC_2025 = strtrim(CoC_2025)
    replace successor = strtrim(successor)
    drop if successor == ""                               // Remove blank rows and explanatory notes
    isid CoC_2025
    save `mergers'
restore

gen str10 CoC_2025 = strtrim(CoCNumber)                    // Preserve suffixes: historical CA-527a differs from today's CA-527
local changes = 1

while `changes' > 0 {
    merge m:1 CoC_2025 using `mergers', keep(master match) nogen
    quietly count if successor != ""
    local changes = r(N)
    quietly replace CoC_2025 = successor if successor != "" // Repeat until every merger chain reaches its final successor
    drop successor
}

unab counts : tot_* sh_* uns_*                            // Aggregate homelessness counts, excluding descriptive metadata
quietly destring `counts', replace ignore(",~")
recast double `counts'                                   // Allow merged totals to exceed the original storage limits

tempvar total incomplete
foreach v of local counts {
    quietly bysort year CoC_2025: egen double `total' = total(`v')
    quietly by year CoC_2025: egen byte `incomplete' = max(missing(`v'))
    quietly replace `v' = cond(`incomplete', ., `total')    // Do not turn incomplete component counts into complete totals
    drop `total' `incomplete'
}

keep year CoC_2025 `counts'
bysort year CoC_2025: keep if _n == 1                      // One observation per year and successor CoC
rename CoC_2025 CoCNumber
merge m:1 CoCNumber using `names', keep(master match) nogen

order year CoCNumber CoCName
isid year CoCNumber
compress
save "$path_temp/PIT_wide_CoC2025.dta", replace
}

* D) Audit CoC mergers against the workbook crosswalk, verify retired codes are removed, preserve Tehama's distinct CA-527 identity if necessary, and confirm merged counts match the original data.
{
	// Run this entire block with the reconciled dataset loaded.
// Uses your existing $path_raw and $path_temp globals; restores your data afterward.
local book "$path_raw/2007-2025-PIT-Counts-by-CoC.xlsx"
local original "$path_temp/PIT_wide.dta"
tempfile cleaned mapping checks tehama
tempname audit
local failed = 0

// Save a sorted copy of the reconciled data and check that CoC-year identifiers are unique.
preserve
isid year CoCNumber
sort year CoCNumber
quietly save "`cleaned'"

// Read the merger crosswalk, excluding blank rows and the explanatory footnote.
import excel "`book'", sheet("CoC Mergers") cellrange(A2) allstring clear
keep A B C
rename (A B C) (audit_code successor merger_text)
replace audit_code = strtrim(audit_code)
replace successor = strtrim(successor)
drop if audit_code == "" | successor == ""
generate int merger_year = real(substr(merger_text, 1, 4)) // "2007 or earlier" uses 2007 as its upper bound
assert !missing(merger_year)
isid audit_code

// Confirm that the crosswalk distinguishes historical Nevada County from today's Tehama County.
count if audit_code == "CA-527a" & successor == "CA-515" & merger_year == 2010
assert r(N) == 1

// Store each merger in local macros so we can check it while other datasets are loaded.
local nmergers = _N
forvalues i = 1/`nmergers' {
    local old`i' = audit_code[`i']
    local new`i' = successor[`i']
    local merger`i' = merger_year[`i']
}
keep audit_code successor
quietly save "`mapping'"

// Create a temporary results table containing observation counts for every merger.
postfile `audit' str10 old str10 successor int merger_year ///
    long source_n source_after cleaned_n cleaned_after using "`checks'"

// Check both the original data and the reconciled data against every merger.
foreach stage in source cleaned {
    if "`stage'" == "source" use "`original'", clear
    else use "`cleaned'", clear

    // Every post-2010 observation using CA-527 should identify Tehama County.
    capture assert strpos(lower(CoCName), "tehama") > 0 if CoCNumber == "CA-527" & year > 2010
    if _rc {
        display as error "FAIL: `stage' has post-2010 CA-527 observations not named Tehama."
        list year CoCNumber CoCName if CoCNumber == "CA-527" & year > 2010 & ///
            !strpos(lower(CoCName), "tehama"), noobs
        local failed = 1
    }

    // Recognize historical Nevada County even if its identifying "a" suffix was omitted.
    generate str10 audit_code = strtrim(CoCNumber)
    replace audit_code = "CA-527a" if audit_code == "CA-527" & ///
        (year <= 2010 | strpos(lower(CoCName), "nevada"))

    // Count all observations under each retired code, and those strictly after its merger year.
    forvalues i = 1/`nmergers' {
        local old "`old`i''"
        local merger = `merger`i''
        quietly count if audit_code == "`old'"
        local n = r(N)
        quietly count if audit_code == "`old'" & year > `merger' & !missing(year)
        local after = r(N)

        // Retain source counts, then combine them with cleaned counts in the results table.
        if "`stage'" == "source" {
            local source`i' = `n'
            local after`i' = `after'
        }
        else {
            post `audit' ("`old'") ("`new`i''") (`merger') ///
                (`source`i'') (`after`i'') (`n') (`after')
            if `n' > 0 local failed = 1 // Fixed-geography harmonization should remove retired codes from every year
        }
    }
}
postclose `audit'

// Display all mergers. *_n counts all years; *_after counts years after the merger.
// NO SOURCE ROWS means no separate predecessor observations exist to test its transfer.
display as text "CHECK 1: Every merger and retirement year"
use "`checks'", clear
generate str16 status = cond(cleaned_n > 0, "FAIL: retained", ///
    cond(source_n == 0, "NO SOURCE ROWS", "PASS"))
local oldlinesize = c(linesize)
set linesize 160
list old successor merger_year source_n source_after cleaned_n cleaned_after status, ///
    noobs sep(0) abbreviate(16)
set linesize `oldlinesize'
quietly count if source_after > 0
if r(N) > 0 display as error "REVIEW: some source codes occur after their listed merger year."

// Identify whether original Nevada County observations are available for verification.
display as text "CHECK 2: Nevada CA-527a versus Tehama CA-527"
use "`original'", clear
quietly count if CoCNumber == "CA-527a" | ///
    (CoCNumber == "CA-527" & (year <= 2010 | strpos(lower(CoCName), "nevada")))
if r(N) == 0 display as text "No historical Nevada CA-527 rows in the source; its transfer cannot be independently tested."

// Save Tehama's original counts as a reference; these should not be absorbed into CA-515.
keep if CoCNumber == "CA-527" & strpos(lower(CoCName), "tehama")
local ntehama = _N
quietly destring tot_* sh_* uns_*, replace ignore(",~")
sort year CoCNumber
quietly save "`tehama'"

// Verify that Tehama retains its identity, CoC-years, and every homelessness count.
use "`cleaned'", clear
keep if CoCNumber == "CA-527"
sort year CoCNumber
list year CoCNumber CoCName, noobs sep(0)
if _N != `ntehama' {
    display as error "FAIL: the number of Tehama CoC-years changed."
    local failed = 1
}
capture assert strpos(lower(CoCName), "tehama") > 0
if _rc local failed = 1
capture noisily cf year CoCNumber tot_* sh_* uns_* using "`tehama'"
if _rc local failed = 1

// Rebuild expected merged counts from the original data to verify the actual aggregation.
display as text "CHECK 3: Reconstruct merged counts from the original data"
use "`original'", clear
isid year CoCNumber
generate str10 audit_code = strtrim(CoCNumber)
replace audit_code = "CA-527a" if audit_code == "CA-527" & ///
    (year <= 2010 | strpos(lower(CoCName), "nevada"))

// Follow merger chains until every original CoC reaches its final successor.
local changes = 1
local pass = 0
while `changes' > 0 {
    local ++pass
    assert `pass' <= `nmergers' + 1 // Stop if mappings form a cycle
    quietly merge m:1 audit_code using "`mapping'", ///
        keepusing(successor) keep(master match) nogen
    quietly count if successor != ""
    local changes = r(N)
    quietly replace audit_code = successor if successor != ""
    drop successor
}

// Sum each count within the final CoC-year, preserving your missing-component rule.
unab counts : tot_* sh_* uns_*
quietly destring `counts', replace ignore(",~")
recast double `counts'
tempvar total incomplete
foreach v of local counts {
    quietly bysort year audit_code: egen double `total' = total(`v')
    quietly by year audit_code: egen byte `incomplete' = max(missing(`v'))
    quietly replace `v' = cond(`incomplete', ., `total') // Any missing constituent makes the merged count missing
    drop `total' `incomplete'
}

// Keep one row per final CoC-year and compare every reconstructed count with your cleaned data.
keep year audit_code `counts'
bysort year audit_code: keep if _n == 1
rename audit_code CoCNumber
sort year CoCNumber
capture noisily cf year CoCNumber `counts' using "`cleaned'"
if _rc local failed = 1

// Restore the dataset you started with and report the overall audit result.
restore
if `failed' == 0 display as result "PASS: all checks passed. Review NO SOURCE ROWS separately."
else display as error "FAIL: see differences above. Your loaded dataset has been restored."
}

}

* 2) Cleaning National Homelessness PIC 2007-2025 data
{
	
}





