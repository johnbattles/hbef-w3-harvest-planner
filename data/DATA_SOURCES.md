# Data sources

| File | Contents | Source |
|---|---|---|
| `decision_units.gpkg` | 54 decision units (layer `units`) and the four zones outside the subwatersheds (layer `zones`); NAD83 / UTM zone 19N (EPSG:26919) | Built 2026-12-23 in the Harvest Experiment project (`02_scripts/harvest_design_units.Rmd`) from the W3 synoptic subwatersheds and harvest operability sketch in the W2/W3 cutting-layers GeoPackage (Mark Green, Hubbard Brook) |
| `unit_class_area.csv` | Hectares of each unit by operability class and elevation band | Same; elevation from the Hubbard Brook 1 m lidar DEM (EDI knb-lter-hbr.211) |
| `cruise_trees.csv` | 514 trees tallied in the 2026 prism cruise (BAF 20; the 403 at the 63 points in `cruise_points.csv` are used): point, stand, species, DBH (in), sawlogs (16-ft logs), product (1 sawtimber, 2 AGS, 3 UGS, 4 cavity) | Ben Farina, 2026 reconnaissance cruise for the White Mountain National Forest; cleaned Tree Data |
| `cruise_points.csv` | Cruise points in the harvest unit, with operability class, elevation band, elevation and UTM coordinates | Point locations georeferenced from Ben Farina's stand maps; classes from the operability sketch and the 1 m DEM |
| `stumpage_prices_summer2026.csv` | Sawlog price by species ($/MBF), Summer 2026 (Apr–Sep 2026), Northern region | New Hampshire Department of Revenue Administration stumpage values; species matched to price groups |
| `subwatershed_variables.csv` | One row per subwatershed (17): area; live basal area, sawlog volume and value per acre (Summer 2026 prices) and most removable basal area, all from the cruise stand tables within the harvest unit; bedrock-controlled soil share within the harvest unit; terrain means (Beers aspect, slope, elevation, TPI 100 m, log10 upslope area) and soil-unit and operability shares (%) over the whole subwatershed | Stand variables: `R/harvest_functions.R`. Soils and terrain: 25 m grid of the project's `w3_exp2_similarity.py` (1 m DEM, EDI knb-lter-hbr.211; HPU raster, EDI knb-lter-hbr.380) |

Cite the Hubbard Brook Ecosystem Study and the data providers above when using these data.
