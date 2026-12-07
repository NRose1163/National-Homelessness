# National Homelessness

Explore homelessness, homeless-assistance capacity, and community conditions across U.S. **Continuums of Care (CoCs)**. The goal is a longitudinal dataset and an interactive **R Shiny map**, with work in both Stata and R.

HUD PIT, veteran PIT, and Housing Inventory Count (HIC) data are cleaned, audited, and merged in **Stata**. ACS integration and the Shiny application are planned. HIC measures homeless-assistance beds and units, not the entire housing supply.

## Workflow

```mermaid
flowchart TD
    A["HUD PIT, veteran PIT, and HIC workbooks"] --> B["Clean data and align CoC reporting units in Stata"]
    B --> C["Audit and merge into a CoC-year panel"]
    C --> D["Add ACS measures and geographic crosswalks (planned)"]
    D --> E["Analysis and interactive R Shiny map (planned)"]
```

## Data management

```text
.
├── do/
│   └── 001 Data Cleaning.do   # Stata preparation, reconciliation, and audits
├── data/
│   ├── raw/                  # Original source workbooks
│   ├── temp/                 # Intermediate datasets, crosswalks, and merged panel
│   └── clean/                # Reserved for finalized analytical datasets
├── data materials/           # Source notes and the cleaning guide
├── output/                   # Figures, tables, and analytical outputs
├── writing/                  # Research notes and written analysis
└── README.md
```

Keep source workbooks in `data/raw/` unchanged. Generated files can be rebuilt in `data/temp/`; the current merged panel is `PIT_HIC_merged_wide.dta`. Use `data/clean/` for finalized analytical datasets.

Set the path globals in the cleaning do-file and run the complete sections; tested in Stata 19. See [HUD's source data](https://www.huduser.gov/portal/datasets/ahar.html) and the [cleaning methods, decisions, and limitations](<data materials/Data Cleaning Guide.docx>).

The analytical key is `CoCNumber` and `year`. Missing observations are retained; geographic and definition changes still matter for comparisons over time.
