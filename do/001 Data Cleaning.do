clear all

global path "C:\Users\xkosh\projects\national homelessness"
cd "$path"
global path_raw "$path/data/raw"
global path_temp "$path/data/temp"
global path_clean"$path/data/clean"
global censuskey 460239ccfbb4bb7b55090834e6add604f5f6851f						//for accessing ACS data via getcensus


* 1) Cleaning PIT total 2007-2025 and Veteran PIT counts 2011-2025
{
** Import, clean, and audit overall and veteran PIT data using one shared workflow.

		** To process on dataset at a time comment desired dataset out:
foreach dataset in PIT PIT_veteran {

    ** Set workbook details and separate output names for this dataset.
    local firstyear = cond("`dataset'" == "PIT", 2007, 2011)
    local mergerrow = cond("`dataset'" == "PIT", 2, 4)
    local filename "2007-2025-PIT-Counts-by-CoC.xlsx"
    if "`dataset'" == "PIT_veteran" local filename "2011-2025-PIT-Veteran-Counts-by-CoC.xlsx"
    local book "$path_raw/`filename'"
    local wide "$path_temp/`dataset'_wide.dta"
    local crosswalk "$path_temp/`dataset'_category_crosswalk.dta"
    tempfile comparison
    tempname lookup source sample mergers names
    display as result "PROCESSING: `dataset'"

** A) IMPORT AND CLEAN: collect categories across every annual sheet.
    frame create `lookup' strL category
    forvalues yr = 2025(-1)`firstyear' {
        quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear
        keep in 1
        foreach v of varlist _all {
            local category = strtrim(ustrregexra(strtrim(`v'[1]), ",[ ]*[0-9]{4}$", "")) // Remove veteran header year suffixes
            frame post `lookup' (`"`category'"')
        }
    }

    ** Build one descriptive naming crosswalk, retaining complete category text.
    frame `lookup' {
        drop if category == ""
        compress category
        duplicates drop
        sort category
        generate long id = _n
        generate shortname = ustrregexra(lower(category), "[^a-z0-9]+", "_")
        local from overall unsheltered sheltered homelessness homeless individuals persons households children adults african_?american american_?indian alaska_?native native_?hawaiian pacific_?islander white black asian hispanic latino
        local to tot uns sh hml hml ind pers hh ch ad aa ai an nh pi wht blk asn hisp lat
        if "`dataset'" == "PIT_veteran" {
            local from `from' veterans veteran // Preserve the established names in the totals crosswalk
            local to `to' vet vet
        }
        local nterms : word count `from'
        forvalues j = 1/`nterms' {
            local original : word `j' of `from'
            local abbreviation : word `j' of `to'
            quietly replace shortname = ustrregexra(shortname, "`original'", "`abbreviation'")
        }
        replace shortname = ustrregexra(shortname, "^_+|_+$", "")
        replace shortname = "tot_hml_vet" if shortname == "hml_vet"
        generate str32 varname = strtoname(shortname)
        replace varname = "CoCNumber" if inlist(shortname, "cocnumber", "coc_number")
        replace varname = "CoCName" if inlist(shortname, "cocname", "coc_name")
        bysort varname: generate collisions = _N
        replace varname = substr(varname, 1, 25) + "_" + string(id, "%06.0f") ///
            if (collisions > 1 & !inlist(varname, "CoCNumber", "CoCName")) | varname == "year" // Resolve collisions within 32 characters
        bysort varname: assert _N == 1 | inlist(varname, "CoCNumber", "CoCName")
        keep category varname
        save "`crosswalk'", replace
    }

    ** Rename columns, preserve category labels, remove descriptions, and append years.
    forvalues yr = 2025(-1)`firstyear' {
        quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear
        foreach v of varlist _all {
            local category = strtrim(ustrregexra(strtrim(`v'[1]), ",[ ]*[0-9]{4}$", ""))
            if `"`category'"' == "" {
                drop `v'
                continue
            }
            frame `lookup': quietly levelsof varname if category == `"`category'"', local(newname) clean
            assert "`newname'" != ""
            local varlabel = usubstr(`"`category'"', 1, 80)
            label variable `v' `"`varlabel'"' // Full category text remains in the crosswalk; labels are limited to 80 characters
            rename `v' `newname'
        }
        drop in 1
        drop if strlen(CoCNumber) > 10 | CoCNumber == "" // Drop description rows and blank CoC identifiers
        compress CoCNumber
        generate int year = `yr'
        if `yr' < 2025 append using "`wide'"
        quietly save "`wide'", replace
    }
    isid year CoCNumber
    unab counts : tot_* sh_* uns_*
    quietly destring `counts', replace ignore(",~")
    confirm numeric variable `counts'
    order year CoCNumber CoCName
    sort year CoCNumber
    compress
    save "`wide'", replace // Keep the pre-merger dataset for auditing

** B) WORKBOOK AUDIT: independently reimport every sheet and compare names, rows, and values.
    frame `lookup': use "`crosswalk'", clear
    frame create `source'
    quietly ds
    local loadedvars `r(varlist)'
    local workbook_failed = 0
    forvalues yr = 2025(-1)`firstyear' {
        local failed = 0
        frame put if year == `yr', into(`sample')
        frame `sample' {
            quietly destring `counts', replace ignore(",~")
            local nclean = _N
            sort CoCNumber
            quietly save "`comparison'", replace
        }
        frame `source' {
            quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear
            foreach v of varlist _all {
                local category = strtrim(ustrregexra(strtrim(`v'[1]), ",[ ]*[0-9]{4}$", ""))
                if `"`category'"' == "" {
                    drop `v'
                    continue
                }
                frame `lookup': quietly levelsof varname if category == `"`category'"', local(newname) clean
                assert "`newname'" != ""
                rename `v' `newname'
            }
            drop in 1
            drop if strlen(CoCNumber) > 10 | CoCNumber == ""
            compress CoCNumber
            isid CoCNumber
            generate int year = `yr'
            sort CoCNumber
            if _N != `nclean' local failed = 1
            quietly ds
            local expected `r(varlist)'
            foreach v of local expected {
                capture frame `sample': confirm numeric variable `v', exact
                if _rc == 0 {
                    capture confirm string variable `v'
                    if _rc == 0 quietly destring `v', replace ignore(",~") // Avoid false differences caused only by numeric/string storage
                }
            }
            capture noisily cf _all using "`comparison'"
            if _rc local failed = 1
        }
        local extras : list loadedvars - expected
        foreach v of local extras {
            frame `sample': quietly count if !missing(`v')
            if r(N) > 0 {
                display as error "`yr': `v' is populated but absent from this Excel sheet."
                local failed = 1
            }
        }
        if `failed' == 0 display as result "`dataset' workbook `yr': PASS"
        else {
            display as error "`dataset' workbook `yr': FAIL"
            local workbook_failed = 1
        }
        frame drop `sample'
    }
    frame drop `source' `lookup'
    assert `workbook_failed' == 0 // Stop before reconciling data that failed the workbook audit

** C) MERGER RECONCILIATION: read this workbook's merger table and retain successor names.
    frame create `mergers'
    frame `mergers' {
        import excel "`book'", sheet("CoC Mergers") cellrange(A`mergerrow') allstring clear
        keep A B C
        rename (A B C) (CoC_2025 successor merger_text)
        replace CoC_2025 = strtrim(CoC_2025)
        replace successor = strtrim(successor)
        drop if CoC_2025 == "" | successor == ""
        generate int merger_year = real(substr(merger_text, 1, 4)) // "2007 or earlier" uses 2007 as its upper bound
        assert !missing(merger_year)
        isid CoC_2025
        local nmergers = _N
    }
    frame put CoCNumber CoCName year, into(`names')
    frame `names' {
        bysort CoCNumber (year): keep if _n == _N
        keep CoCNumber CoCName
        isid CoCNumber
    }
    generate str10 CoC_2025 = strtrim(CoCNumber)
    replace CoC_2025 = "CA-527a" if CoC_2025 == "CA-527" & year <= 2010 // Historical Nevada County, not later Tehama County
    tempvar link total incomplete
    local changes = 1
    local pass = 0
    while `changes' > 0 {
        local ++pass
        assert `pass' <= `nmergers' + 1 // Guard against circular merger chains
        quietly frlink m:1 CoC_2025, frame(`mergers') generate(`link')
        quietly frget successor, from(`link')
        quietly count if successor != ""
        local changes = r(N)
        quietly replace CoC_2025 = successor if successor != ""
        drop `link' successor
    }
    recast double `counts'
    foreach v of local counts {
        quietly bysort year CoC_2025: egen double `total' = total(`v')
        quietly by year CoC_2025: egen byte `incomplete' = max(missing(`v'))
        quietly replace `v' = cond(`incomplete', ., `total') // Any missing constituent makes the merged count missing
        drop `total' `incomplete'
    }
    keep year CoC_2025 `counts'
    bysort year CoC_2025: keep if _n == 1
    rename CoC_2025 CoCNumber
    quietly frlink m:1 CoCNumber, frame(`names') generate(`link')
    quietly frget CoCName, from(`link')
    drop `link'
    assert CoCName != ""
    isid year CoCNumber
    sort year CoCNumber
    quietly save "`comparison'", replace

** D) MERGER AUDIT: check all retired codes, Tehama's identity, and reconstructed totals.
    frame create `source'
    frame `source' {
        use "`wide'", clear
        generate str10 CoC_2025 = strtrim(CoCNumber)
        replace CoC_2025 = "CA-527a" if CoC_2025 == "CA-527" & year <= 2010
    }
    local merger_failed = 0
    display as text "`dataset': retired-code audit"
    forvalues i = 1/`nmergers' {
        frame `mergers' {
            local old = CoC_2025[`i']
            local new = successor[`i']
            local merger = merger_year[`i']
        }
        quietly count if CoCNumber == "`old'"
        local retained = r(N)
        quietly count if CoCNumber == "`old'" & year > `merger'
        local after = r(N)
        frame `source': quietly count if CoC_2025 == "`old'"
        local original_n = r(N)
        frame `source': quietly count if CoC_2025 == "`old'" & year > `merger'
        local source_after = r(N)
        local status = cond(`retained' > 0, "FAIL", cond(`original_n' == 0, "NO SOURCE ROWS", "PASS"))
        display as text "`old' -> `new' (`merger'): source=`original_n'; source after=`source_after'; retained=`retained'; retained after=`after'; `status'"
        if `retained' > 0 local merger_failed = 1
        if `source_after' > 0 display as error "REVIEW: original `old' observations occur after its listed merger year."
    }

    ** Verify Tehama's code, name, observation count, and every count variable against the original data.
    capture assert year > 2010 & strpos(lower(CoCName), "tehama") > 0 if CoCNumber == "CA-527"
    if _rc local merger_failed = 1
    quietly count if CoCNumber == "CA-527"
    local ntehama = r(N)
    frame `source': quietly count if CoCNumber == "CA-527" & year > 2010
    if r(N) != `ntehama' local merger_failed = 1
    quietly frlink 1:1 year CoCNumber, frame(`source') generate(`link')
    capture assert !missing(`link') if CoCNumber == "CA-527"
    if _rc local merger_failed = 1
    foreach v of local counts {
        capture assert `v' == frval(`link', `v') if CoCNumber == "CA-527"
        if _rc local merger_failed = 1
    }
    drop `link'

    ** Independently rebuild the totals with collapse, then compare them with the reconciled data.
    frame `source' {
        local changes = 1
        local pass = 0
        while `changes' > 0 {
            local ++pass
            assert `pass' <= `nmergers' + 1
            quietly frlink m:1 CoC_2025, frame(`mergers') generate(`link')
            quietly frget successor, from(`link')
            quietly count if successor != ""
            local changes = r(N)
            quietly replace CoC_2025 = successor if successor != ""
            drop `link' successor
        }
        tempvar components
        generate byte `components' = 1
        local countspec ""
        local countvars ""
        foreach v of local counts {
            tempvar nvalid
            local countspec `countspec' `nvalid'=`v'
            local countvars `countvars' `nvalid'
        }
        collapse (sum) `counts' `components' (count) `countspec', by(year CoC_2025)
        local j = 0
        foreach v of local counts {
            local ++j
            local nvalid : word `j' of `countvars'
            quietly replace `v' = . if `nvalid' < `components' // Reapply the missing-component rule independently
        }
        keep year CoC_2025 `counts'
        rename CoC_2025 CoCNumber
        sort year CoCNumber
        capture noisily cf year CoCNumber `counts' using "`comparison'"
        if _rc local merger_failed = 1
    }
    frame drop `source' `mergers' `names'
    assert `merger_failed' == 0 // Stop if a retired code remains, Tehama changed, or reconstructed counts differ

** E) Save the reconciled dataset only after the workbook and merger audits pass.
    order year CoCNumber CoCName
    sort year CoCNumber
    compress
    save "$path_temp/`dataset'_wide_CoC2025.dta", replace
    display as result "`dataset': WORKBOOK AND MERGER AUDITS PASSED. Review NO SOURCE ROWS separately."
}

}

* 2) Cleaning HIC totals 2007-2025
{

local book "$path_raw/2007-2025-HIC-Counts-by-CoC.xlsx"
local mergerbook "$path_raw/2007-2025-PIT-Counts-by-CoC.xlsx" // HIC has no merger sheet
local wide "$path_temp/HIC_wide.dta"
tempfile comparison
tempname lookup source sample mergers

** A) IMPORT AND CLEAN: build one crosswalk from the complete annual headers.
frame create `lookup' strL category int year

forvalues yr = 2025(-1)2007 {
    quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear
    local h = cond(`yr' == 2025, 1, 2) // Earlier sheets have a grouping row above the headers

    foreach v of varlist _all {
        local category = ustrregexra(strtrim(`v'[`h']), ",[ ]*", ",")
        if "`category'" == "CoC" local category "CoC Number"
        frame post `lookup' (`"`category'"') (`yr')
    }
}

frame `lookup' {
    drop if category == ""
    compress category
    duplicates drop category year, force
    collapse (min) firstyear=year (max) lastyear=year (count) nyears=year, by(category)

    generate byte israte = strpos(category, "Participation Rate") > 0
    assert nyears == lastyear - firstyear + 1 if israte // Verify continuous availability of each rate

    sort category
    generate long id = _n
    generate shortname = ustrregexra(lower(category), "[^a-z0-9]+", "_")

    local from participation_rate year_round non_dv households without with children chronically homeless dedicated veterans veteran seasonal overflow excluding total
    local to   rate               yr         ndv    hh         wo      w    ch       chr         hml      ded       vet      vet     seas     ov       excl      tot

    local nterms : word count `from'
    forvalues j = 1/`nterms' {
        local original : word `j' of `from'
        local abbreviation : word `j' of `to'
        replace shortname = subinstr(shortname, "`original'", "`abbreviation'", .)
    }

    replace shortname = subinstr(shortname, "_for_", "_", .)
    replace shortname = ustrregexra(shortname, "^_+|_+$", "")
    generate str32 varname = strtoname("hic_" + shortname) // Keep HIC variables distinct when merging with PIT
    replace varname = "CoCNumber" if category == "CoC Number"

    bysort varname: generate collisions = _N
    replace varname = substr(varname, 1, 25) + "_" + string(id, "%06.0f") if collisions > 1
    isid varname

    ** Match each HMIS rate to its numerator and denominator; definitions change over time.
    generate str32 numerator = ""
    generate str32 denominator = ""

    forvalues i = 1/`=_N' {
        if israte[`i'] {
            local category = category[`i']

            if ustrregexm(`"`category'"', "\(([^)]+)\)$") {
                local group = ustrregexs(1)
                local num "Total HMIS Year-Round Beds (`group')"
                local den "Total Non-DV Year-Round Beds (`group')"

                if strpos(`"`category'"', "for Year-Round") ///
                    local den "Total Year-Round Beds (`group')"
            }
            else {
                local group : word 1 of `category'
                local num "Total HMIS Year-Round `group' Beds"
                local den "Total Non-DV Year-Round `group' Beds"
            }

            quietly levelsof varname if category == `"`num'"', local(numname) clean
            quietly levelsof varname if category == `"`den'"', local(denname) clean
            assert "`numname'" != "" & "`denname'" != ""

            replace numerator = "`numname'" in `i'
            replace denominator = "`denname'" in `i'
        }
    }

    quietly levelsof varname if !israte & varname != "CoCNumber", local(counts) clean
    quietly levelsof varname if israte, local(rates) clean
    local nrates : word count `rates'

    forvalues i = 1/`nrates' {
        local r : word `i' of `rates'
        quietly levelsof numerator if varname == "`r'", local(num`i') clean
        quietly levelsof denominator if varname == "`r'", local(den`i') clean

        quietly summarize firstyear if varname == "`r'", meanonly
        local first`i' = r(min)
        quietly summarize lastyear if varname == "`r'", meanonly
        local last`i' = r(max)
    }

    keep category varname israte numerator denominator firstyear lastyear
    save "$path_temp/HIC_category_crosswalk.dta", replace
}

** B) WORKBOOK AUDIT: first import and append; then reread each sheet and verify the saved data.
frame create `source'

forvalues pass = 1/2 {
    forvalues yr = 2025(-1)2007 {
        frame `source' {
            quietly import excel "`book'", sheet("`yr'") cellrange(A1) allstring clear
            local h = cond(`yr' == 2025, 1, 2)

            foreach v of varlist _all {
                local category = ustrregexra(strtrim(`v'[`h']), ",[ ]*", ",")
                if "`category'" == "CoC" local category "CoC Number"

                if `"`category'"' == "" {
                    drop `v'
                    continue
                }

                frame `lookup': quietly levelsof varname ///
                    if category == `"`category'"', local(newname) clean
                assert "`newname'" != ""

                capture confirm variable `newname', exact
                if _rc == 0 {
                    assert `v' == `newname' if _n > `h' // Repeated columns must contain identical values
                    drop `v'
                }
                else {
                    local varlabel = usubstr(`"`category'"', 1, 80)
                    label variable `v' `"`varlabel'"' // Complete headers remain in the crosswalk
                    rename `v' `newname'
                }
            }

            drop in 1/`h'
            drop if lower(strtrim(CoCNumber)) == "total" // Remove national totals from every sheet
            drop if strlen(CoCNumber) > 10 | CoCNumber == ""
            compress CoCNumber
            isid CoCNumber

            foreach v of varlist hic_* {
                quietly replace `v' = ///
                    string(real(ustrregexra(`v', "[()%, ]", "")) / 100 * ///
                    cond(strpos(`v', "(") > 0, -1, 1), "%21.15g") ///
                    if strpos(`v', "%") > 0 // Accounting percentages such as (250%) become -2.5
            }

            quietly destring hic_*, replace ignore(",~") // Preserve source negatives; never force text to missing
            unab currentvars : hic_*
            confirm numeric variable `currentvars'
            recast double hic_*

            generate int year = `yr'
            sort CoCNumber
            local nsource = _N
            quietly ds
            local expected `r(varlist)'

            if `pass' == 1 {
                if `yr' < 2025 append using "`wide'"
                quietly save "`wide'", replace
            }
            else quietly save "`comparison'", replace
        }

        if `pass' == 2 {
            frame put if year == `yr', into(`sample')

            frame `sample' {
                assert _N == `nsource'
                sort CoCNumber
                cf `expected' using "`comparison'" // Compare every imported column, including rates

                local extras : list loadedvars - expected
                foreach v of local extras {
                    assert missing(`v') // Categories absent from this year's sheet must remain missing
                }
            }

            frame drop `sample'
            display as result "HIC workbook `yr': PASS"
        }
    }

    if `pass' == 1 {
        use "`wide'", clear
        isid year CoCNumber
        order year CoCNumber
        sort year CoCNumber
        quietly ds
        local loadedvars `r(varlist)'
        compress
        save "`wide'", replace
    }
}
frame drop `source'

** Verify reported HMIS ratios, allowing rounding and retaining the workbook's negative values.
forvalues i = 1/`nrates' {
    local r : word `i' of `rates'
    assert abs(`r' - `num`i'' / `den`i'') <= .0011 ///
        if !missing(`r', `num`i'', `den`i'') & `den`i'' != 0
}

foreach v of local counts {
    quietly count if `v' < 0
    if r(N) display as text ///
        "SOURCE NOTE: `v' has " r(N) " negative counts; retained as reported."
}

** C) MERGER RECONCILIATION: read the PIT merger table and align HIC reporting units with PIT.
frame create `mergers'

frame `mergers' {
    import excel "`mergerbook'", sheet("CoC Mergers") cellrange(A2) allstring clear
    keep A B C
    rename (A B C) (CoC_2025 successor merger_text)

    replace CoC_2025 = strtrim(CoC_2025)
    replace successor = strtrim(successor)
    drop if CoC_2025 == "" | successor == ""

    generate int merger_year = real(substr(merger_text, 1, 4))
    assert !missing(merger_year)
    isid CoC_2025
    local nmergers = _N
}

generate str10 CoC_2025 = strtrim(CoCNumber)
replace CoC_2025 = "CA-527a" if CoC_2025 == "CA-527" & year <= 2010 // Historical Nevada County, not newer Tehama

** Apply reporting combinations and code changes omitted from the merger sheet.
replace CoC_2025 = "MO-604a" if CoC_2025 == "MO-604" // Match PIT's Kansas City footnote suffix
replace CoC_2025 = "MO-604a" if CoC_2025 == "KS-501" & inrange(year, 2007, 2015) // Include the separate Kansas/Wyandotte portion
replace CoC_2025 = "CA-530" if CoC_2025 == "CA-615" & inrange(year, 2015, 2016) // Alpine/Inyo/Mono code change
replace CoC_2025 = "LA-509" if CoC_2025 == "LA-501" & inrange(year, 2007, 2014) // Match PIT's historical Lake Charles aggregation
replace CoC_2025 = "OR-505" if CoC_2025 == "OR-504" & inrange(year, 2007, 2010) // Preserve the re-established Salem CoC from 2020

tempvar link total incomplete components
local changes = 1
local pass = 0

while `changes' > 0 {
    local ++pass
    assert `pass' <= `nmergers' + 1 // Stop circular merger chains

    quietly frlink m:1 CoC_2025, frame(`mergers') generate(`link')
    quietly frget successor, from(`link')
    quietly count if successor != ""
    local changes = r(N)

    quietly replace CoC_2025 = successor if successor != ""
    drop `link' successor
}

** Sum bed/unit counts, retaining missingness when any constituent count is unavailable.
recast double hic_*
bysort year CoC_2025: generate int `components' = _N

foreach v of local counts {
    quietly by year CoC_2025: egen double `total' = total(`v')
    quietly by year CoC_2025: egen byte `incomplete' = max(missing(`v'))
    quietly replace `v' = cond(`incomplete', ., `total')
    drop `total' `incomplete'
}

** Recalculate rates for combined CoCs using the correct numerator, denominator, and reporting years.
forvalues i = 1/`nrates' {
    local r : word `i' of `rates'
    quietly replace `r' = ///
        cond(`den`i'' != 0 & !missing(`num`i'', `den`i''), `num`i'' / `den`i'', .) ///
        if `components' > 1 & inrange(year, `first`i'', `last`i'')
}

bysort year CoC_2025: keep if _n == 1
keep year CoC_2025 hic_*
rename CoC_2025 CoCNumber
isid year CoCNumber
sort year CoCNumber
quietly save "`comparison'", replace

** D) MERGER AUDIT: check all corrections, protect reused codes, and independently rebuild the counts.
frame create `source'

frame `source' {
    use "`wide'", clear
    generate str10 CoC_2025 = strtrim(CoCNumber)

    ** Apply the same reporting definitions to the original data used by the audit.
    replace CoC_2025 = "CA-527a" if CoC_2025 == "CA-527" & year <= 2010
    replace CoC_2025 = "MO-604a" if CoC_2025 == "MO-604"
    replace CoC_2025 = "MO-604a" if CoC_2025 == "KS-501" & inrange(year, 2007, 2015)
    replace CoC_2025 = "CA-530" if CoC_2025 == "CA-615" & inrange(year, 2015, 2016)
    replace CoC_2025 = "LA-509" if CoC_2025 == "LA-501" & inrange(year, 2007, 2014)
    replace CoC_2025 = "OR-505" if CoC_2025 == "OR-504" & inrange(year, 2007, 2010)
}

** Check every retired code listed in the merger sheet.
forvalues i = 1/`nmergers' {
    frame `mergers' {
        local old = CoC_2025[`i']
        local new = successor[`i']
        local merger = merger_year[`i']
    }

    assert CoCNumber != "`old'" // Historical observations should also use their final successor
    frame `source': quietly count if CoC_2025 == "`old'"
    local original_n = r(N)
    frame `source': assert CoC_2025 != "`old'" if year > `merger'

    display as result ///
        "`old' -> `new' (`merger'): source rows=`original_n'; retired rows remaining=0"
}

** Verify the additional reporting-code corrections within their specified years.
assert CoCNumber != "MO-604"
assert CoCNumber != "KS-501" if inrange(year, 2007, 2015)
assert CoCNumber != "CA-615" if inrange(year, 2015, 2016)
assert CoCNumber != "LA-501" if inrange(year, 2007, 2014)
assert CoCNumber != "OR-504" if inrange(year, 2007, 2010)

** Verify that newer Tehama and Salem observations retain every original value.
quietly frlink 1:1 year CoCNumber, frame(`source') generate(`link')

foreach code in CA-527 OR-504 {
    local start = cond("`code'" == "CA-527", 2011, 2020)
    assert year >= `start' if CoCNumber == "`code'"

    quietly count if CoCNumber == "`code'" & year >= `start'
    local nkeep = r(N)
    frame `source': quietly count if CoCNumber == "`code'" & year >= `start'
    assert r(N) == `nkeep'

    assert !missing(`link') if CoCNumber == "`code'"
    foreach v of varlist hic_* {
        assert `v' == frval(`link', `v') if CoCNumber == "`code'"
    }
}
drop `link'

** Rebuild with collapse instead of egen, including missing counts and recalculated merger rates.
frame `source' {
    local changes = 1
    local pass = 0

    while `changes' > 0 {
        local ++pass
        assert `pass' <= `nmergers' + 1

        quietly frlink m:1 CoC_2025, frame(`mergers') generate(`link')
        quietly frget successor, from(`link')
        quietly count if successor != ""
        local changes = r(N)

        quietly replace CoC_2025 = successor if successor != ""
        drop `link' successor
    }

    recast double hic_*
    generate int `components' = 1
    local countspec ""
    local countvars ""

    foreach v of local counts {
        tempvar nvalid
        local countspec `countspec' `nvalid'=`v'
        local countvars `countvars' `nvalid'
    }

    collapse (sum) `counts' `components' (count) `countspec' ///
        (firstnm) `rates', by(year CoC_2025)

    local j = 0
    foreach v of local counts {
        local ++j
        local nvalid : word `j' of `countvars'
        quietly replace `v' = . if `nvalid' < `components'
    }

    forvalues i = 1/`nrates' {
        local r : word `i' of `rates'
        quietly replace `r' = ///
            cond(`den`i'' != 0 & !missing(`num`i'', `den`i''), `num`i'' / `den`i'', .) ///
            if `components' > 1 & inrange(year, `first`i'', `last`i'')
    }

    keep year CoC_2025 hic_*
    rename CoC_2025 CoCNumber
    sort year CoCNumber
    cf _all using "`comparison'" // Every reconciled count and rate must match the reconstruction
}

frame drop `source' `lookup' `mergers'

** Save one row per year and CoC for section 3; HIC itself does not contain CoC names.
order year CoCNumber
sort year CoCNumber
compress
save "$path_temp/HIC_wide_CoC2025.dta", replace

display as result "HIC: WORKBOOK AND MERGER AUDITS PASSED."
}

* 3) Merge and verify CoC/year panel
use  "$path_temp/PIT_wide_CoC2025.dta", clear
merge 1:1 year CoCNumber using "$path_temp/PIT_Veteran_wide_CoC2025.dta", nogen // veteran years missing 2007-2010, keep merg 1 and 3
merge 1:1 year CoCNumber using "$path_temp/HIC_wide_CoC2025.dta"				// 3 unmatched are PIT only observations, dont appear in HIC. keep as missing

egen coc_id = group(CoCNumber)
order year  CoCName coc_id
xtset  coc_id year
xtset 
xtdescribe 	//generally balanced panel 2011-2025
compress
save "$path_temp/PIT_HIC_merged_wide.dta",replace


** Visual check:compare to HUD plots on https://endhomelessness.org/resources/research-and-analysis/2026-national-homelessness-estimate/
use "$path_temp/PIT_HIC_merged_wide.dta",clear

**Totals
{
preserve
keep if inrange(year, 2007, 2025)
isid year CoCNumber

** Calculate national totals and verify that overall equals sheltered plus unsheltered.
local vars tot_hml sh_total_hml uns_hml tot_chronically_hml
quietly destring `vars', replace ignore(",~")
assert tot_hml == sh_total_hml + uns_hml if !missing(tot_hml, sh_total_hml, uns_hml)

generate byte n_coc = 1
collapse (sum) `vars' n_coc (count) n1=tot_hml n2=sh_total_hml ///
    n3=uns_hml n4=tot_chronically_hml, by(year)

forvalues i = 1/4 {
    local v : word `i' of `vars'
    replace `v' = . if n`i' < n_coc // Require every observed CoC to report this measure
}

assert tot_hml == sh_total_hml + uns_hml if !missing(tot_hml, sh_total_hml, uns_hml)
sort year
format `vars' %12.0fc

** Display and export the reported counts before excluding incomplete 2021 totals.
generate byte incomplete_unsheltered = year == 2021
label variable incomplete_unsheltered "Incomplete national unsheltered coverage"

list year `vars', noobs separator(0)
export delimited year `vars' n1-n4 n_coc incomplete_unsheltered ///
    using "$path_temp/PIT_national_counts.csv", replace

foreach v in tot_hml uns_hml tot_chronically_hml {
    replace `v' = . if year == 2021 // Retain the reported sheltered count
}

** Recreate the navy lines and white background, preserving gaps for incomplete counts.
local navy "12 58 112"

twoway ///
    (line tot_hml year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)) ///
    (line sh_total_hml year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)) ///
    (line uns_hml year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)) ///
    (line tot_chronically_hml year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)), ///
    scheme(stcolor) graphregion(color(white)) plotregion(color(white)) ///
    xsize(12) ysize(9) legend(off) ///
    xlabel(2007(2)2025, nogrid labsize(small) tlcolor(gs14)) ///
    ylabel(0(100000)800000, nogrid angle(horizontal) format(%12.0fc) ///
        labsize(small) tlcolor(gs14)) ///
    xscale(range(2006 2026) noline) yscale(range(0 800000) noline) ///
    xtitle("Year") ytitle("Point-in-time count") ///
    title("POINT-IN-TIME COUNTS, 2007-2025", ///
        position(11) span size(medlarge) color(black)) ///
    subtitle("National totals from the cleaned PIT data", ///
        position(11) span size(small) color(gs6)) ///
    text(670000 2006 "{bf:Overall}" ///
         413000 2006 "{bf:Sheltered}" ///
         280000 2006 "{bf:Unsheltered}" ///
         140000 2011 "{bf:Chronic total}", ///
         place(e) size(small) color(black)) ///
    note("Chronic total begins in 2011; earlier chronic-individual counts are a different measure." ///
         "2021: incomplete overall, unsheltered, and chronic totals omitted; sheltered count retained." ///
         "Source: HUD PIT workbook, 2007-2025. No 2026 estimates included.", ///
         position(7) span size(vsmall)) ///
    name(PIT_national, replace)


restore
}
***Veterans
{
preserve
keep if inrange(year, 2011, 2025)
isid year CoCNumber

** Calculate national totals and verify that overall equals sheltered plus unsheltered.
local vars tot_hml_vet sh_total_hml_vet uns_hml_vet
quietly destring `vars', replace ignore(",~")
assert tot_hml_vet == sh_total_hml_vet + uns_hml_vet ///
    if !missing(tot_hml_vet, sh_total_hml_vet, uns_hml_vet)

generate byte n_coc = 1
collapse (sum) `vars' n_coc (count) n1=tot_hml_vet ///
    n2=sh_total_hml_vet n3=uns_hml_vet, by(year)

forvalues i = 1/3 {
    local v : word `i' of `vars'
    replace `v' = . if n`i' < n_coc // Require every observed CoC to report this measure
}

assert tot_hml_vet == sh_total_hml_vet + uns_hml_vet ///
    if !missing(tot_hml_vet, sh_total_hml_vet, uns_hml_vet)
sort year
format `vars' %12.0fc

** Display and export the reported counts before excluding incomplete 2021 totals.
generate byte incomplete_unsheltered = year == 2021
label variable incomplete_unsheltered "Incomplete national unsheltered coverage"

list year `vars', noobs separator(0)
export delimited year `vars' n1-n3 n_coc incomplete_unsheltered ///
    using "$path_temp/PIT_veteran_national_counts.csv", replace

foreach v in tot_hml_vet uns_hml_vet {
    replace `v' = . if year == 2021 // Retain the reported sheltered count
}

** Position labels above the first observation and scale the axis to the data.
quietly summarize tot_hml_vet, meanonly
local ymax = ceil((r(max) + 3000) / 10000) * 10000
local y1 = tot_hml_vet[1] + 2500
local y2 = sh_total_hml_vet[1] + 2500
local y3 = uns_hml_vet[1] + 2500
local navy "12 58 112"

** Recreate the navy lines and white background, preserving gaps for incomplete counts.
twoway ///
    (line tot_hml_vet year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)) ///
    (line sh_total_hml_vet year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)) ///
    (line uns_hml_vet year, sort cmissing(n) lcolor("`navy'") lwidth(medthick)), ///
    scheme(stcolor) graphregion(color(white)) plotregion(color(white)) ///
    xsize(12) ysize(9) legend(off) ///
    xlabel(2011(2)2025, nogrid labsize(small) tlcolor(gs14)) ///
    ylabel(0(10000)`ymax', nogrid angle(horizontal) format(%12.0fc) ///
        labsize(small) tlcolor(gs14)) ///
    xscale(range(2010 2026) noline) yscale(range(0 `ymax') noline) ///
    xtitle("Year") ytitle("Veterans experiencing homelessness") ///
    title("VETERAN POINT-IN-TIME COUNTS, 2011-2025", ///
        position(11) span size(medlarge) color(black)) ///
    subtitle("National totals from the cleaned veteran PIT data", ///
        position(11) span size(small) color(gs6)) ///
    text(`y1' 2010 "{bf:Overall}" ///
         `y2' 2010 "{bf:Sheltered}" ///
         `y3' 2010 "{bf:Unsheltered}", ///
         place(e) size(small) color(black)) ///
    note("2021: incomplete overall and unsheltered totals omitted; sheltered count retained." ///
         "Source: HUD Veteran PIT workbook, 2011-2025.", ///
         position(7) span size(vsmall)) ///
    name(PIT_veteran_national, replace)


restore
}
