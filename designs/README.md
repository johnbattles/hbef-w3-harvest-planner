# Writing a design

A design is a small CSV file that says how much basal area to remove from each part of the harvest unit. Instead of
filling in a value for every one of the 50 units, you write a few rules. The planner expands them into a value per
unit, applies the cut and reports basal area removed, sawlog volume and stumpage value.

![Units and their IDs](units_map.png)

The map (`units_map.png`) shows every unit and its ID: the 17 subwatersheds (blue = Experiment 2, tan = not in
Experiment 2), the 33 subunits of about 1 acre (green) and inoperable ground (gray, never cut). Keep it open while
you write a design.

## Start from the template

`template.csv` is a ready-to-edit design. Its top half is notes (lines starting with `#`, which the planner
ignores) listing the columns and every code you can use in `applies_to`, including the ID of every subwatershed and
subunit. Its bottom half holds the rules. Copy it, rename it, edit the rules, and run it.

## The file

A design has four columns:

| Column | Required | Meaning |
|---|---|---|
| `applies_to` | yes | Which units the line covers (see the selectors below) |
| `removal_pct` | yes | Percent of each unit's live basal area to remove, 0–100 |
| `role` | no | A label such as `control`, `harvest`, `alternate` or `reserve`; shown in the reports |
| `pair` | no | A pair or stratum label; units that share it are compared in the similarity report |

**Rules are read from top to bottom, and a later line overrides an earlier one** for the units it covers. Write
the general rules first and the exceptions after them.

### Selectors for `applies_to`

| You write | It covers |
|---|---|
| `all` | every unit that can be cut: 17 subwatersheds and 33 subunits |
| `all subwatersheds` | the 17 subwatersheds |
| `all subunits` | the 33 subunits of about 1 acre outside the subwatersheds |
| `zone: corridor` | the 12 subunits in the W3 main-stem corridor (also `zone: D5`, `zone: D1`, `zone: D6`) |
| `watershed: W3` | all units in the W3 watershed (or `watershed: below weir`) |
| `experiment 2` | the 10 Experiment 2 subwatersheds |
| `not in experiment 2` | the other 7 subwatersheds |
| `e5; w1; D6-03` | specific units by ID, separated by semicolons (or commas, inside quotes) |

Unit IDs, areas, basal area, standing sawlog value per acre and the most removable percent for every unit are in
`units_reference.csv`; the map is `units_map.png`. Capitalization does not matter.

Points to keep in mind:

* `removal_pct` is a percent of the **whole unit's** basal area. The cut comes only from operable ground, so some
  units cannot reach a high target; `max_removal_pct` in `units_reference.csv` gives the limit, and the report
  flags any shortfall.
* Inoperable ground is never cut, whatever the rules say.
* Units that no rule covers are left uncut, and the planner warns you.
* A selector, unit ID or percent that does not make sense stops the run with a message naming the line.

## Example: Nina's Table (`ninas_table.csv`)

Nina's Table is the paired design for Experiment 2. The 10 subwatersheds are grouped into four strata by their
share of bedrock-controlled (BC) soils; within each stratum one subwatershed is the control and the others are cut,
80% for the harvest unit and 60% for the alternate. Everything else in the harvest unit is cut at 40%.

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

Line by line:

1. `all,40` sets every subwatershed and subunit to 40%. This is the default for everything the later lines do not
   name: the 7 subwatersheds outside Experiment 2 and all 33 subunits.
2. The next ten lines override that default for the 10 Experiment 2 subwatersheds:
   * **No BC:** e5 is the control (0%); d3 is harvested at 80%.
   * **Low BC:** w1 is the control; d2 is harvested at 80%.
   * **Mid BC:** w2 is the control; w4 is harvested at 80% and w3 is the alternate at 60%.
   * **High BC:** PB headwaters is the control; e4 is harvested at 80% and d1 is the alternate at 60%.

The `pair` column gives each stratum a name, so the similarity report compares each control with the other units in
its stratum: e5–d3, w1–d2, w2–w4, w2–w3, PB headwaters–e4 and PB headwaters–d1.

### A variation

`ninas_table_corridor_uncut.csv` is the same design with one extra line after `all`:

```
zone: corridor,0,reserve,
```

It leaves the 12 corridor subunits uncut as a riparian reserve. Because it comes after `all,40`, it overrides the
default for those subunits only.

## Running a design

In R, from the repository folder (open `hbef-w3-harvest-planner.Rproj`):

```r
source("R/planner.R")
run_design("designs/ninas_table.csv")
```

Results go to `outputs/ninas_table/`. To check a design first, list the percent, role, pair and rule line that
every unit gets:

```r
expand_design("designs/ninas_table.csv", read_inputs()$units)
```

### What Nina's Table gives

| | Estimate | 90% interval |
|---|---|---|
| W3 basal area removed | 33.7% | 32.1–35.4% |
| W3 sawlog volume removed | 312 MBF | 249–366 MBF |
| W3 stumpage value | $70,100 | $53,600–86,000 |
| Harvest unit basal area removed | 37.2% | 35.7–38.5% |

Five of the 80% and 60% targets cannot be met on operable ground: w4 reaches 74%, e4 74%, d3 75%, d2 63% and w3
51%. The report lists them as shortfalls. In the similarity report (sawlog value, sawlog volume and bedrock soils), the pairs range from 0.56 (PB headwaters–d1) to 0.95 (w2–w3).

## Making your own

1. Copy `template.csv` (or `ninas_table.csv`) and give it a new name.
2. Edit the rule lines in Excel, RStudio or any text editor; keep the header row. Lines starting with `#` are notes
   and can stay or go.
3. Run it with `run_design("designs/<new name>.csv")`.
