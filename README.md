# Hubbard Brook W3 harvest planner

R tools for designing cutting plans on the harvest unit of the Hubbard Brook W3 harvest experiment (Hubbard Brook
Experimental Forest, New Hampshire). Write a design in a few lines; get basal area removed, sawlog volume and
stumpage value with 90% intervals, and the similarity of the paired subwatersheds.

![Decision units](designs/units_map.png)

The harvest unit (64.67 ha) is divided into 17 subwatersheds and 33 subunits of about 1 acre on operable ground
outside them. Inoperable ground is never cut.

## Use

1. Open `hbef-w3-harvest-planner.Rproj` in RStudio (R 4.3 or later) and install the packages once:
   `install.packages(c("sf", "dplyr", "ggplot2", "rmarkdown", "knitr"))`.
2. Write a design: copy `designs/template.csv`, which lists every option and unit ID in its notes, and edit the
   rules at the bottom. **[designs/README.md](designs/README.md)** explains the rules and walks through
   `designs/ninas_table.csv`.
3. Run it:

   ```r
   source("R/planner.R")
   run_design("designs/ninas_table.csv")
   ```

Results go to `outputs/<design name>/` in about 10 seconds:

| File | Contents |
|---|---|
| `harvest_plan.html` | the harvest report: summary, species, units, map |
| `plan_summary.csv` | basal area removed (% and m²), sawlog MBF and stumpage $, with 90% intervals, for the W3 watershed and the whole harvest unit |
| `plan_by_species.csv`, `plan_by_unit.csv` | removal by species; each unit's target, reached, most possible and shortfall |
| `plan_removal_map.png` | percent of basal area removed by unit |
| `similarity.html` | the similarity report (sawlog value, sawlog volume, bedrock soils): heat map, every pair ranked, and each design pair's rank and best alternative partner |

Check the code with `source("tests/tests.R")`.

**Working through a chat assistant?** Point it to [AGENTS.md](AGENTS.md): it explains the planner, how to turn
a request into a design, how to run it and how to report the results.

## Methods

**Cutting.** Each 2026 prism cruise point (BAF 20 ft²/ac) belongs to one operability class (open; individual tree
or open; inoperable) and elevation band (447–560, 562–624, 630–710 m). A class's per-acre stand table, by species
and product, is the mean over its points (the open-high class, with one point, uses the individual-tree-or-open
high table). A unit's stand is the sum of its classes' tables, each times the unit's acres in that class. A design
sets a percent of each unit's live basal area (trees ≥ 6 in DBH), removed from operable ground only: sawtimber first
(every sawtimber tree at the same fraction), then unacceptable growing stock, then acceptable growing stock. Cavity
trees are kept. A target that cannot be met is reported as a shortfall. The W3 watershed is its 14 subwatersheds,
the main-stem corridor and its inoperable ground (37.22 ha).

**Volume and value.** Gross sawlog board feet, International ¼-inch rule (Wiant 1986 equations for the Mesavage
and Girard tables, form class 78), times the Summer 2026 Northern New Hampshire stumpage price for the species
(`data/stumpage_prices_summer2026.csv`; edit it to use other prices). Only sawlogs carry value. Intervals come from
1,000 bootstrap resamples of cruise points within each class and reflect cruise sampling error only.

**Similarity.** By default (the 21 Dec 2026 index) two subwatersheds are compared on three things, equally
weighted, all measured within the harvest unit:

* sawlog value per acre;
* sawlog volume per acre;
* share of bedrock-controlled soils (O, E and Bhs podzols).

For each, the difference between the two subwatersheds is divided by its range across the subwatersheds compared,
and similarity = 1 − the mean of the three (1 = identical). The 10 Experiment 2 subwatersheds are compared unless
the `units` parameter says otherwise (`all` or a list).

Other options (knit `analysis/compare_subwatersheds.Rmd` with parameters): `preset = "dec14"` uses the earlier
index of terrain (Beers aspect, slope, elevation, TPI 100 m, log upslope area), soil units (8 shares, as share of
area that differs) and operability (3 classes); `variables` and `weights` use any columns of
`data/subwatershed_variables.csv`.

## Files

```
R/planner.R                       stand tables, cutting rules, designs, value, bootstrap, run_design()
R/similarity.R                    subwatershed similarity
analysis/run_harvest_plan.Rmd     harvest report
analysis/compare_subwatersheds.Rmd  similarity report
data/                             units, cruise data, prices, subwatershed variables (data/DATA_SOURCES.md)
designs/                          template, unit map, example designs, the list of units, and the guide to writing a design
tests/tests.R                     checks
AGENTS.md                         guide for using the planner through a chat assistant
```

## Citation

Battles, J. (2026). *Hubbard Brook W3 harvest planner* [R code]. https://github.com/johnbattles/hbef-w3-harvest-planner

Please also cite the data providers listed in `data/DATA_SOURCES.md`.

Code: MIT license (`LICENSE`). Data: see `data/DATA_SOURCES.md`.
