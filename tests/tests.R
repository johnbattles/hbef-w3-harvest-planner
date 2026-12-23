# Checks for the harvest planner. Run from the repository folder: source("tests/tests.R")
source(file.path("R", "planner.R"))
inp <- read_inputs(".")
ok <- function(cond, msg) { if (!isTRUE(cond)) stop("FAILED: ", msg); cat("ok:", msg, "\n") }
tmp <- tempfile(fileext = ".csv")
ids <- inp$units$unit_id[inp$units$unit_type != "inoperable"]

# 1. Units cover the harvest unit once (64.67 ha); subunits are 0.5-1.5 ac
ok(abs(sum(inp$units$area_ha) - 64.67) < 0.01, "unit areas sum to 64.67 ha")
ch <- inp$units$area_ac[inp$units$unit_type == "subunit"]
ok(all(ch >= 0.5 & ch <= 1.5), "subunits are 0.5-1.5 acres")

# 2. Cutting every tree on operable ground (cavity trees too) returns the operable stand totals
CUT_ORDER <- c("Sawtimber", "UGS", "AGS", "Cavity")
write.csv(data.frame(unit_id = ids, removal_pct = 100), tmp, row.names = FALSE)
full <- run_plan(tmp, inp, n_boot = 0)
ok(abs(full$est[["unit_ba_removed_m2"]] - 1194.5) < 2, "full cut removes the operable basal area (about 1,195 m2)")
ok(abs(full$est[["unit_sawlog_mbf"]] - 797) < 2, "full cut removes the operable sawlog volume (about 797 MBF)")
CUT_ORDER <- c("Sawtimber", "UGS", "AGS")

# 3. A light cut takes sawtimber only
write.csv(data.frame(unit_id = ids, removal_pct = 10), tmp, row.names = FALSE)
u <- by_unit(run_plan(tmp, inp, n_boot = 0))
ok(all(abs(u$sawtimber_share_pct[u$ba_removed_m2 > 0] - 100) < 1e-6), "a 10% cut takes sawtimber only")

# 4. The example plan reproduces its published summary, and the bootstrap median sits near the estimate
r <- run_plan(file.path("designs", "ninas_table.csv"), inp, n_boot = 200)
ok(abs(r$est[["W3_ba_removed_pct"]] - 33.74) < 0.01, "Nina's Table design: W3 basal area removed 33.7%")
med <- apply(r$boot, 2, median)
ok(all(abs(med / r$est - 1) < 0.05), "bootstrap medians within 5% of the estimates")

ref <- read.csv(file.path("designs", "units_reference.csv"))
now <- units_reference(inp)
ok(isTRUE(all.equal(ref$sawlog_value_usd_ac, unname(now$sawlog_value_usd_ac))) && isTRUE(all.equal(ref$max_removal_pct, unname(now$max_removal_pct))),
   "designs/units_reference.csv matches the data")

# 5. Designs: rules expand as expected; later rules override; bad input is caught
e <- expand_design(file.path("designs", "ninas_table_corridor_uncut.csv"), inp$units)
ok(all(e$removal_pct[startsWith(e$unit_id, "corridor-")] == 0), "zone rule sets every corridor subunit")
ok(e$removal_pct[e$unit_id == "d3"] == 80 && e$role[e$unit_id == "d3"] == "harvest", "a later unit rule overrides 'all'")
ok(nrow(design_pairs(e)) == 6, "Nina's Table design gives 6 control pairs")
ok(inherits(try(expand_design(data.frame(applies_to = "zone: nowhere", removal_pct = 10), inp$units), silent = TRUE), "try-error"), "unknown selector is an error")
ok(inherits(try(expand_design(data.frame(applies_to = "all", removal_pct = 120), inp$units), silent = TRUE), "try-error"), "percent over 100 is an error")
w <- tryCatch(expand_design(data.frame(applies_to = "e5", removal_pct = 10), inp$units), warning = function(w) "warned")
ok(identical(w, "warned"), "units no rule covers raise a warning")
tpl <- expand_design(file.path("designs", "template.csv"), inp$units)
ok(nrow(tpl) == 50 && all(tpl$removal_pct == 40), "the template's notes are ignored and its rule covers all 50 units")
txt <- readLines(file.path("designs", "template.csv")); k <- seq(grep("^applies_to", txt), length(txt))
txt[k] <- sub("^# ", "", txt[k])                                              # switch the example rules on
writeLines(txt, f <- tempfile(fileext = ".csv"))
tex <- expand_design(f, inp$units)
ok(all(tex$removal_pct[startsWith(tex$unit_id, "corridor-")] == 0) && tex$removal_pct[tex$unit_id == "d3"] == 80,
   "the template's example rules work when switched on")
xl <- c('# note,,,', '"# a note with ""quotes"" that Excel wrapped",,,', 'applies_to,removal_pct,role,pair', 'all,80,,', 'zone: corridor,0,reserve,', ',,,')
writeLines(xl, f <- tempfile(fileext = ".csv"))
ex <- expand_design(f, inp$units)
ok(all(ex$removal_pct[startsWith(ex$unit_id, "corridor-")] == 0) && ex$removal_pct[ex$unit_id == "w1"] == 80,
   "a design re-saved from Excel (quoted notes, trailing commas) still reads")
cat("All checks passed.\n")

# 6. Subwatershed similarity reproduces the saved matrices
source(file.path("R", "similarity.R"))
vt <- read_subwatershed_variables(".")
ok(nrow(vt) == 17, "variables for all 17 subwatersheds")
s3 <- similarity(vt, terms = preset_terms("dec21"))
ok(abs(s3$S["w2", "w3"] - 0.953) < 0.005 && abs(s3$S["e5", "d3"] - 0.755) < 0.005, "dec21 preset matches the 21 Dec matrix within 0.005 (W2-W3 0.95, E5-D3 0.76)")
s14 <- similarity(vt, terms = preset_terms("dec14"))
ok(abs(s14$S["w2", "w3"] - 0.867) < 0.002 && abs(s14$S["e5", "d3"] - 0.574) < 0.002, "dec14 preset reproduces the 14 Dec matrix (W2-W3 0.87, E5-D3 0.57)")
cat("All similarity checks passed.\n")
