# National Homelessness

Explore homelessness, homeless-assistance capacity, and community conditions across U.S. **Continuums of Care (CoCs)**. The goal is a longitudinal dataset and an interactive **R Shiny map**, with work in both Stata and R.

HUD PIT, veteran PIT, and Housing Inventory Count (HIC) data are cleaned, audited, and merged in **Stata**. ACS integration and the Shiny application are planned. HIC measures homeless-assistance beds and units, not the entire housing supply.

## Workflow

```mermaid
---
config:
  htmlLabels: false
---
flowchart TD
    A["Clean homelessness<br/>data in Stata"] --> B["Match ACS data<br/>to CoCs and merge<br/>(planned)"]
    B --> C["Analysis + R Shiny<br/>(planned)"]
```

## Data download and releases

Download the attached `National-Homelessness-data-v*.zip` from [GitHub Releases](https://github.com/NRose1163/National-Homelessness/releases). It contains the `data/` folder: source workbooks, intermediate datasets, crosswalks, the merged panel, and the reserved `clean/` folder. Temporary Excel lock files are excluded.

Extract the archive into the project root so `data/` sits alongside `do/`. Keep the folder structure and filenames unchanged, then set the path globals in the cleaning do-file.

Both `data/` and the versioned data ZIPs are ignored by Git. Cloning the repository or downloading GitHub's automatic **Source code (zip)** does not include the data; download the attached data ZIP separately.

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
├── National-Homelessness-data-v*.zip  # Local release archives (ignored by Git)
└── README.md
```

See [HUD's source data](https://www.huduser.gov/portal/datasets/ahar.html) and the [cleaning methods, decisions, and limitations](<data materials/Data Cleaning Guide.docx>).
