# Using this repository with an AI assistant

This file is for two readers:

* **People** who would rather describe a cutting design in plain words to a chat assistant (Claude, ChatGPT and
  similar) than edit files and run R themselves. Part A says how.
* **The assistant** reading the repository. Parts B to F say what the planner does, how to turn a request into a
  design file, how to run it, how to report the results honestly and what to avoid.

---

## A. For people: how to work with an assistant

1. Give the assistant this repository. Either open it in an assistant that can read files and run R (for example
   Claude Code, or a chat with code execution and the folder attached), or paste the link to the repository.
2. Ask it to read `AGENTS.md` first.
3. Describe what you want in your own words, for example:
   * "Run Nina's Table and tell me how much of W3's basal area it removes and what the stumpage is worth."
   * "Same as Nina's Table, but leave the main-stem corridor uncut and cut the D6 subunits at 60%."
   * "Which Experiment 2 subwatershed is the best control for d2?"
   * "What is the most basal area I can remove from w1 without cutting inoperable ground?"
   * "Make a design that removes about 40% of W3's basal area while keeping w1, w2 and e5 as controls."
4. Ask the assistant to show you the design file before it runs it. Check that every unit you care about got the
   percent you meant.
5. Read the results it reports, and ask for the files: `outputs/<design>/harvest_plan.html` and
   `similarity.html` hold the full reports.

An assistant that cannot run R can still write the design file and explain what it will do; you then run
`run_design()` yourself (see the README).

---

## B. For the assistant: what the planner is

The repository plans cuts on the **harvest unit** of the Hubbard Brook W3 harvest experiment (64.67 ha, New
Hampshire). A **design** says what percent of live basal area to remove from each **unit**. The planner returns basal
area, sawlog volume and stumpage value removed, with 90% intervals, plus the similarity of subwatersheds that the
design pairs as control and treatment.

### Units (`data/decision_units.gpkg`, `designs/units_reference.csv`, map `designs/units_map.png`)

| Type | Count | IDs |
|---|---|---|
| Subwatershed, Experiment 2 | 10 | `w1 w2 w3 w4 e4 e5 PB headwaters d1 d2 d3` |
| Subwatershed, not in Experiment 2 | 7 | `w5 e0a e0b e0c e1 e2 e3` |
| Subunit, about 1 acre (0.58–1.44 ac), operable ground outside the subwatersheds | 33 | `corridor-01`…`corridor-12`, `D5-01`…`D5-07`, `D1-01`…`D1-07`, `D6-01`…`D6-07` |
| Inoperable ground outside the subwatersheds (never cut, not selectable) | 4 | `corridor-inoperable`, `D5-inoperable`, `D1-inoperable`, `D6-inoperable` |

* `w*`, `e*` and `PB headwaters` are in the **W3 watershed**, as are the 12 corridor subunits. `d1`, `d2`, `d3` and
  the D5, D1 and D6 subunits are **below the W3 weir**.
* IDs are case-insensitive, but `d1` (a subwatershed) and `D1-01` (a subunit) are different units.
* `designs/units_reference.csv` gives, for every unit that can be cut: area (ac), live basal area (m²), standing
  sawlog value per acre ($/ac) and `max_removal_pct`, the most that can be removed (operable ground only, cavity
  trees kept). **Read this file before promising a percent**; for example w1 tops out near 30% and e3 near 44%.

### How a cut is computed (`R/planner.R`)

* Stand tables come from Ben Farina's 2026 prism cruise (BAF 20), by operability class × elevation band.
* `removal_pct` is a percent of the unit's live basal area on **all** its ground; removal comes from **operable
  ground only**, in this order: sawtimber (every sawtimber tree at the same fraction), then unacceptable growing
  stock, then acceptable growing stock. Cavity trees are kept. What cannot be met is reported as a **shortfall** and
  is **not** moved to another unit.
* Sawlog volume: gross board feet, International ¼-inch rule. Value: board feet × Summer 2026 Northern New Hampshire
  stumpage price for the species (`data/stumpage_prices_summer2026.csv`). Only sawlogs carry value.
* Intervals: 1,000 bootstrap resamples of cruise points; they cover cruise sampling error only.
* "W3" in results = its 14 subwatersheds, the corridor and its inoperable ground (37.22 ha). "Harvest unit" =
  all 64.67 ha. Because inoperable ground is in the denominator, a uniform 40% design removes about 37% of W3.

### Similarity (`R/similarity.R`)

Default (`dec21`): two subwatersheds are compared on sawlog value per acre, sawlog volume per acre and share of
bedrock-controlled soils, each difference divided by its range across the subwatersheds compared; similarity =
1 − the mean (1 = identical). Only subwatersheds are compared (not subunits); by default the 10 Experiment 2 units.

---

## C. Turning a request into a design file

A design is a CSV in `designs/` with the header `applies_to,removal_pct,role,pair`. Lines starting with `#` are
notes. **Rules are applied top to bottom; a later rule overrides an earlier one** for the units it covers. Units no
rule covers are left uncut (with a warning). Start from `designs/template.csv`.

`applies_to` codes:

| Code | Covers |
|---|---|
| `all` | all 50 units that can be cut |
| `all subwatersheds` / `all subunits` | 17 subwatersheds / 33 subunits |
| `experiment 2` / `not in experiment 2` | the 10 / the other 7 subwatersheds |
| `watershed: W3` / `watershed: below weir` | everything above / below the W3 weir |
| `zone: corridor`, `zone: D5`, `zone: D1`, `zone: D6` | the subunits of one zone |
| unit IDs | one or more IDs separated by `;` (e.g. `w1; d3; D6-03`) |

`role` (optional) labels units in the reports: use `control`, `harvest`, `alternate`, `reserve`. `pair` (optional)
names a stratum or pair: the similarity report compares each `control` with every other unit that has the same
`pair` label. A pair needs exactly the word `control` in `role` for the control unit; controls without a `pair`
label are not checked (`design_pairs()` then returns `NULL`).

### Recipe

1. List every group the user mentioned and the percent for each. Ask if a percent or a unit is ambiguous (for
   example "the lower subwatersheds", "heavy cut").
2. Write the general rule first (usually `all,<default>,,`), then the specific ones. Put a unit's own line **after**
   any group line that also covers it.
3. Check each requested percent against `max_removal_pct`; tell the user before running if a target cannot be met.
4. Expand the design and show the user the result before running (section D).

### Worked translations

"Nina's Table" (`designs/ninas_table.csv`): everything at 40%; four strata, each with a control at 0%, a harvest
at 80% and, in two strata, an alternate at 60%.

```
applies_to,removal_pct,role,pair
all,40,,
e5,0,control,No BC
d3,80,harvest,No BC
w1,0,control,Low BC
d2,80,harvest,Low BC
w2,0,control,Mid BC
w4,80,harvest,Mid BC
w3,60,alternate,Mid BC
PB headwaters,0,control,High BC
e4,80,harvest,High BC
d1,60,alternate,High BC
```

"Same, but leave the corridor uncut and cut the D6 subunits at 60%": add after the `all` line

```
zone: corridor,0,reserve,
zone: D6,60,,
```

"Only cut below the weir, 50%": `all,0,,` then `watershed: below weir,50,,`.

"Controls w1, w2 and e5; everything else 40%": `all,40,,` then `w1; w2; e5,0,control,`.

---

## D. Running it

Work from the repository folder (open `hbef-w3-harvest-planner.Rproj`, or `setwd()` there). Packages:
`sf`, `dplyr`, `ggplot2`, `rmarkdown`, `knitr` (and pandoc, which RStudio includes).

Check a design without running it:

```r
source("R/planner.R")
inp <- read_inputs()
expand_design("designs/my_design.csv", inp$units)          # every unit: removal_pct, role, pair, rule line
```

Run both reports (about 10 s; `n_boot = 200` is fine for a quick look):

```r
run_design("designs/my_design.csv")                       # writes outputs/my_design/
```

Get numbers directly, without the reports:

```r
run <- run_plan("designs/my_design.csv", inp, n_boot = 1000)
summarise_plan(run)        # W3 and harvest unit: ba_removed_pct, ba_removed_m2, sawlog_mbf, stumpage_usd, 90% interval
by_unit(run)               # per unit: removal_pct, achieved_pct, max_possible_pct, shortfall_m2, sawlog_mbf, stumpage_usd, role
by_species(run)            # basal area, MBF and $ by species

source("R/similarity.R")
sim <- similarity(read_subwatershed_variables())                     # 10 Experiment 2 subwatersheds, dec21
check_pairs(sim, design_pairs(expand_design("designs/my_design.csv", inp$units)))
sim$pairs                                                            # every pair, most similar first
```

Other similarity options: `similarity(vars, units = <IDs>, terms = preset_terms("dec14"))`, or
`terms_from_vars(c("value_usd_ac", "bedrock_frac"), weights = c(2, 1))` with any columns of
`data/subwatershed_variables.csv`.

Before trusting a changed setup, run `source("tests/tests.R")`; every line should start with `ok:`.

---

## E. Reporting results

* Lead with the W3 numbers from `summarise_plan()`: basal area removed (%), sawlog volume (MBF) and stumpage value
  ($), each with its 90% interval. Give the harvest-unit numbers too if the design cuts below the weir.
* List every unit with a shortfall (`by_unit(run)$shortfall_m2 > 0.05`): asked, reached and most possible.
* For paired designs, give each pair's similarity and its rank among all pairs (`check_pairs()`), and mention a
  clearly more similar alternative partner if one exists.
* Say which files were written and where.
* Round sensibly: percents to 0.1, MBF to whole numbers, dollars to the nearest $100.
* Only report numbers the code produced. Do not estimate results by hand.

Reference values to sanity-check a setup: `designs/ninas_table.csv` gives W3 basal area removed 33.7% (90%
interval 32.1–35.4), 312 MBF and $70,100; its pairs range from 0.56 (PB headwaters–d1) to 0.95 (w2–w3).

---

## F. Things to avoid

* Do not edit files in `data/` or the functions in `R/` to satisfy a design request; designs go in `designs/`.
  Changing prices means editing `data/stumpage_prices_summer2026.csv`, and only when the user asks.
* Do not cut inoperable ground or move a shortfall to another unit; the planner does neither, by design.
* Do not treat the stumpage value as revenue: it covers sawlogs only (no pulpwood) at one season's prices.
* Do not claim the intervals cover everything: they reflect cruise sampling only, not mapping or price uncertainty.
* Do not compare subunits in the similarity tool; it describes subwatersheds only.
* Keep American English spelling in anything you write to the repository.
