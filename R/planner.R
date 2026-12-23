# planner.R
# Functions for designing cutting plans on the harvest unit (Hubbard Brook W3 harvest experiment).
# Main entry point: run_design("designs/my_design.csv").
#
# Decision units (data/decision_units.gpkg): 17 subwatersheds, 33 subunits of about 1 acre on operable ground outside
# the subwatersheds, and 4 inoperable units. A decision is a removal percent per unit: the percent of the unit's
# live basal area (all its ground) to remove. Removal comes only from operable ground, in this order:
#   1. sawtimber (product 1), every sawtimber tree at the same fraction;
#   2. unacceptable growing stock (UGS, product 3);
#   3. acceptable growing stock (AGS, product 2).
# Cavity trees (product 4) and inoperable ground are never cut. What cannot be met is reported as a shortfall.
#
# Stand tables come from Ben Farina's 2026 prism cruise (BAF 20): each cruise point belongs to one operability x
# elevation-band class; a class's per-acre table (by species and product) is the mean over its points. A unit's
# table = sum over classes of (class table x the unit's acres in that class).
# Board feet: Wiant (1986) equations for Mesavage & Girard, International 1/4-inch rule, form class 78, gross.
# Value: board feet removed x stumpage price for the species (data/stumpage_prices_summer2026.csv). Sawlogs only.
# Uncertainty: cruise points resampled with replacement within each class (bootstrap); 90% intervals.

suppressPackageStartupMessages({ library(sf); library(dplyr) })

BAF <- 20; K <- 0.005454; AC_PER_HA <- 2.471054; M2HA_PER_FT2AC <- 0.229568
PRODUCTS <- c("1" = "Sawtimber", "2" = "AGS", "3" = "UGS", "4" = "Cavity")
CUT_ORDER <- c("Sawtimber", "UGS", "AGS")      # cavity trees are kept

board_feet <- function(D, L, form_class = 78) {
  v1 <- -13.35212 + 9.58615 * L + 1.52968 * L^2
  v2 <- (1.79620 - 2.59995 * L - 0.27465 * L^2) * D
  v3 <- (0.04482 + 0.45997 * L - 0.00961 * L^2) * D^2
  (v1 + v2 + v3) * (1 + 0.03 * (form_class - 78))
}

# Repository root: the folder holding R/, data/ and designs/. Defaults to the working directory or its parent.
find_repo <- function(repo = NULL) {
  cand <- c(repo, getwd(), file.path(getwd(), ".."))
  for (p in cand) if (!is.null(p) && dir.exists(file.path(p, "data")) && dir.exists(file.path(p, "R")))
    return(normalizePath(p))
  stop("Cannot find the repository folder (with data/ and R/). Pass repo = 'path/to/hbef-w3-harvest-planner'.")
}

# ---- inputs -------------------------------------------------------------------------------------------------
read_inputs <- function(repo = NULL) {
  repo <- find_repo(repo)
  d <- function(f) file.path(repo, "data", f)
  pts <- read.csv(d("cruise_points.csv")) |>
    transmute(point = as.character(point), class = paste(opclass, band, sep = " | "))
  trees <- read.csv(d("cruise_trees.csv")) |>
    mutate(point = as.character(point), product = PRODUCTS[as.character(product)],
           tpa = BAF / (K * dbh_in^2),
           bf_tree = ifelse(is.na(sawlogs), 0, board_feet(dbh_in, sawlogs)),
           ba_ft2ac = BAF, bf_ac = bf_tree * tpa) |>
    filter(point %in% pts$point)
  list(repo = repo, points = pts, trees = trees,
       units = st_drop_geometry(st_read(d("decision_units.gpkg"), "units", quiet = TRUE)),
       class_area = read.csv(d("unit_class_area.csv")),
       prices = read.csv(d("stumpage_prices_summer2026.csv")),
       shapes = st_read(d("decision_units.gpkg"), "units", quiet = TRUE))
}

# ---- stand tables -------------------------------------------------------------------------------------------
# Per-point table: one row per point x species x product, with ba (ft2/ac) and bf (bd ft/ac). Points with no
# tallied trees are kept as zeros.
point_table <- function(inp) {
  key <- inp$trees |> distinct(species, product) |> arrange(product, species)
  key$col <- paste(key$species, key$product, sep = " | ")
  t <- inp$trees |> mutate(col = paste(species, product, sep = " | ")) |>
    group_by(point, col) |> summarise(ba = sum(ba_ft2ac), bf = sum(bf_ac), .groups = "drop")
  pt <- inp$points$point
  BA <- matrix(0, length(pt), nrow(key), dimnames = list(pt, key$col)); BF <- BA
  BA[cbind(t$point, t$col)] <- t$ba; BF[cbind(t$point, t$col)] <- t$bf
  list(BA = BA, BF = BF, key = key, class_of = setNames(inp$points$class, pt))
}

# Class means (classes x species-product). Open-high has one cruise point and takes the
# individual-tree-or-open high table, as in the 3 x 3 matrix. `rows` = point rows to use (bootstrap).
class_tables <- function(pt, rows = seq_len(nrow(pt$BA))) {
  cls <- pt$class_of[rows]
  mean_by <- function(M) { s <- rowsum(M[rows, , drop = FALSE], cls); s / as.vector(table(cls)[rownames(s)]) }
  BA <- mean_by(pt$BA); BF <- mean_by(pt$BF)
  fill <- c("Open | high" = "Individual tree or open | high")
  for (k in names(fill)) { BA[k, ] <- BA[fill[k], ]; BF[k, ] <- BF[fill[k], ] }
  list(BA = BA, BF = BF)
}

# Acres of each unit in each class, split into operable (cuttable) and inoperable.
area_matrices <- function(inp, classes) {
  ca <- inp$class_area |> mutate(class = paste(opclass, band, sep = " | "), ac = ha * AC_PER_HA)
  u <- inp$units$unit_id
  A <- matrix(0, length(u), length(classes), dimnames = list(u, classes))
  agg <- ca |> group_by(unit_id, class) |> summarise(ac = sum(ac), .groups = "drop")
  A[cbind(agg$unit_id, agg$class)] <- agg$ac
  inop <- grepl("^Inoperable", classes)
  list(op = A[, !inop, drop = FALSE], inop = A[, inop, drop = FALSE], op_cols = classes[!inop], inop_cols = classes[inop])
}

# ---- decisions ----------------------------------------------------------------------------------------------
# A plan file is either a design (rules; see the designs section below) or one row per unit (unit_id, removal_pct).
read_decisions <- function(file, inp) {
  d <- read_design_csv(file)
  if (is_design(d)) d <- expand_design(d, inp$units)
  stopifnot("decision file needs columns unit_id and removal_pct" = all(c("unit_id", "removal_pct") %in% names(d)))
  bad <- setdiff(d$unit_id, inp$units$unit_id)
  if (length(bad)) stop("Unknown unit IDs in ", basename(file), ": ", paste(bad, collapse = ", "))
  dup <- d$unit_id[duplicated(d$unit_id)]
  if (length(dup)) stop("Units listed twice: ", paste(unique(dup), collapse = ", "))
  d$removal_pct <- suppressWarnings(as.numeric(d$removal_pct))
  d$removal_pct[is.na(d$removal_pct)] <- 0
  if (any(d$removal_pct < 0 | d$removal_pct > 100)) stop("removal_pct must be between 0 and 100")
  inop <- d$unit_id[d$removal_pct > 0 & d$unit_id %in% inp$units$unit_id[inp$units$unit_type == "inoperable"]]
  if (length(inop)) warning("Inoperable units are never cut; ignored: ", paste(inop, collapse = ", "))
  out <- setNames(rep(0, nrow(inp$units)), inp$units$unit_id)
  out[d$unit_id] <- d$removal_pct
  attr(out, "roles") <- setNames(if (is.null(d$role)) rep("", nrow(d)) else d$role, d$unit_id)
  out
}

# ---- apply a plan -------------------------------------------------------------------------------------------
# Returns unit x species-product matrices of basal area (ft2) and board feet removed, plus unit totals.
apply_plan <- function(pct, ct, am, key) {
  ba_op <- am$op %*% ct$BA[am$op_cols, , drop = FALSE]        # ft2, cuttable
  bf_op <- am$op %*% ct$BF[am$op_cols, , drop = FALSE]
  ba_in <- am$inop %*% ct$BA[am$inop_cols, , drop = FALSE]
  bf_in <- am$inop %*% ct$BF[am$inop_cols, , drop = FALSE]
  ba_total <- rowSums(ba_op) + rowSums(ba_in)
  target <- pct[rownames(ba_op)] / 100 * ba_total
  frac <- matrix(0, nrow(ba_op), ncol(ba_op), dimnames = dimnames(ba_op))
  cuttable <- rowSums(ba_op[, key$product[match(colnames(ba_op), key$col)] %in% CUT_ORDER, drop = FALSE])
  left <- target
  for (g in CUT_ORDER) {
    cols <- key$product[match(colnames(ba_op), key$col)] == g
    avail <- rowSums(ba_op[, cols, drop = FALSE])
    f <- ifelse(avail > 0, pmin(1, left / avail), 0)
    frac[, cols] <- f
    left <- pmax(0, left - f * avail)
  }
  ba_rm <- frac * ba_op; bf_rm <- frac * bf_op
  list(ba_rm = ba_rm, bf_rm = bf_rm, ba_total = ba_total, bf_total = rowSums(bf_op) + rowSums(bf_in),
       ba_operable = rowSums(ba_op), ba_cuttable = cuttable, target = target, shortfall = left)
}

value_of <- function(bf_rm, key, prices) {
  sp <- key$species[match(colnames(bf_rm), key$col)]
  usd <- prices$usd_per_mbf[match(sp, prices$species)]; usd[is.na(usd)] <- 0
  sweep(bf_rm, 2, usd / 1000, `*`)
}

# One number set for a plan: W3 and harvest-unit totals.
plan_numbers <- function(res, key, prices, units) {
  usd <- value_of(res$bf_rm, key, prices)
  w3 <- units$watershed[match(rownames(res$ba_rm), units$unit_id)] == "W3"
  f <- function(sel) c(ba_removed_pct = 100 * sum(res$ba_rm[sel, ]) / sum(res$ba_total[sel]),
                       ba_removed_m2 = sum(res$ba_rm[sel, ]) / AC_PER_HA * M2HA_PER_FT2AC,
                       sawlog_mbf = sum(res$bf_rm[sel, ]) / 1000, stumpage_usd = sum(usd[sel, ]))
  c(setNames(f(w3), paste0("W3_", names(f(w3)))), setNames(f(rep(TRUE, length(w3))), paste0("unit_", names(f(w3)))))
}

# ---- run a plan with bootstrap --------------------------------------------------------------------------------
run_plan <- function(design_file, inp, n_boot = 1000, seed = 1) {
  pt <- point_table(inp)
  pct <- read_decisions(design_file, inp)
  ct <- class_tables(pt)
  am <- area_matrices(inp, rownames(ct$BA))
  res <- apply_plan(pct, ct, am, pt$key)
  est <- plan_numbers(res, pt$key, inp$prices, inp$units)
  set.seed(seed)
  idx <- split(seq_along(pt$class_of), pt$class_of)
  boot <- t(replicate(n_boot, {
    rows <- unlist(lapply(idx, function(i) i[sample.int(length(i), length(i), replace = TRUE)]), use.names = FALSE)
    ctb <- class_tables(pt, rows)
    plan_numbers(apply_plan(pct, ctb, am, pt$key), pt$key, inp$prices, inp$units)
  }))
  list(pct = pct, roles = attr(pct, "roles"), res = res, est = est, boot = boot, key = pt$key, inp = inp)
}

# ---- summaries ------------------------------------------------------------------------------------------------
summarise_plan <- function(run) {
  q <- apply(run$boot, 2, quantile, c(0.05, 0.5, 0.95))
  nm <- names(run$est)
  data.frame(area = ifelse(startsWith(nm, "W3_"), "W3 watershed", "Harvest unit"),
             measure = sub("^(W3|unit)_", "", nm), estimate = run$est,
             lower_90 = q[1, ], median_boot = q[2, ], upper_90 = q[3, ], row.names = NULL)
}

by_species <- function(run) {
  usd <- value_of(run$res$bf_rm, run$key, run$inp$prices)
  sp <- run$key$species[match(colnames(run$res$ba_rm), run$key$col)]
  data.frame(species = sp, ba_removed_m2 = colSums(run$res$ba_rm) / AC_PER_HA * M2HA_PER_FT2AC,
             sawlog_mbf = colSums(run$res$bf_rm) / 1000, stumpage_usd = colSums(usd)) |>
    group_by(species) |> summarise(across(everything(), sum), .groups = "drop") |>
    left_join(run$inp$prices |> select(species, usd_per_mbf), by = "species") |>
    filter(ba_removed_m2 > 0) |> arrange(desc(stumpage_usd))
}

by_unit <- function(run) {
  r <- run$res; usd <- value_of(r$bf_rm, run$key, run$inp$prices)
  saw <- run$key$product[match(colnames(r$ba_rm), run$key$col)] == "Sawtimber"
  u <- run$inp$units
  data.frame(unit_id = rownames(r$ba_rm), removal_pct = run$pct[rownames(r$ba_rm)],
             ba_total_m2 = r$ba_total / AC_PER_HA * M2HA_PER_FT2AC,
             ba_removed_m2 = rowSums(r$ba_rm) / AC_PER_HA * M2HA_PER_FT2AC,
             achieved_pct = 100 * rowSums(r$ba_rm) / pmax(r$ba_total, 1e-9),
             max_possible_pct = 100 * r$ba_cuttable / pmax(r$ba_total, 1e-9),
             sawtimber_share_pct = 100 * rowSums(r$ba_rm[, saw, drop = FALSE]) / pmax(rowSums(r$ba_rm), 1e-9),
             sawlog_mbf = rowSums(r$bf_rm) / 1000, stumpage_usd = rowSums(usd),
             shortfall_m2 = r$shortfall / AC_PER_HA * M2HA_PER_FT2AC) |>
    mutate(role = unname(ifelse(is.na(run$roles[unit_id]), "", run$roles[unit_id]))) |>
    left_join(u |> select(unit_id, unit_type, zone, watershed, experiment, area_ac), by = "unit_id") |>
    relocate(unit_type, zone, watershed, experiment, area_ac, .after = unit_id)
}

# The table in designs/units_reference.csv: every unit that can be cut, with its area, live basal area, standing
# sawlog value per acre (operable ground, per acre of the whole unit) and the most removable percent.
units_reference <- function(inp) {
  pt <- point_table(inp); ct <- class_tables(pt); am <- area_matrices(inp, rownames(ct$BA))
  cav <- pt$key$product[match(colnames(ct$BA), pt$key$col)] == "Cavity"
  ba_op <- am$op %*% ct$BA[am$op_cols, , drop = FALSE]
  ba_tot <- rowSums(ba_op) + rowSums(am$inop %*% ct$BA[am$inop_cols, , drop = FALSE])
  usd <- value_of(am$op %*% ct$BF[am$op_cols, , drop = FALSE], pt$key, inp$prices)
  ac <- rowSums(am$op) + rowSums(am$inop)
  inp$units |> filter(unit_type != "inoperable") |>
    transmute(unit_id, unit_type, zone, watershed, experiment, area_ac = round(area_ac, 2),
              ba_m2 = round(ba_tot[unit_id] / AC_PER_HA * M2HA_PER_FT2AC, 1),
              sawlog_value_usd_ac = round(rowSums(usd)[unit_id] / ac[unit_id]),
              max_removal_pct = round(100 * rowSums(ba_op[unit_id, !cav, drop = FALSE]) / ba_tot[unit_id], 1))
}

# ---- designs ----------------------------------------------------------------------------------------------
# A design is a short CSV of rules, read top to bottom; a later rule overrides an earlier one for the units it covers.
#
# Columns
#   applies_to   which units the rule covers (see selectors below)
#   removal_pct  percent of each unit's live basal area to remove (0-100)
#   role         optional label: control, harvest, alternate, reserve, ...
#   pair         optional pair or stratum label; units that share a label are compared in the similarity report
#
# Selectors (case does not matter)
#   all                          every cuttable unit (17 subwatersheds and 33 subunits)
#   all subwatersheds            the 17 subwatersheds
#   all subunits                 the 33 subunits of about 1 acre outside the subwatersheds
#   zone: corridor | D5 | D1 | D6  subunits in the W3 main-stem corridor, D-5 lobe, rest of D-1 or D-6
#   watershed: W3 | below weir   units in the W3 watershed, or below the W3 weir
#   experiment 2                 the 10 Experiment 2 subwatersheds
#   not in experiment 2          the other 7 subwatersheds
#   unit IDs                     one or more IDs separated by ; or commas, e.g. "e5; w1; PB headwaters; D6-03"
# Inoperable units are never cut and are not covered by any selector.

select_units <- function(sel, units) {
  u <- units[units$unit_type != "inoperable", ]
  s <- tolower(trimws(sel))
  if (s == "all") return(u$unit_id)
  if (s == "all subwatersheds") return(u$unit_id[u$unit_type == "subwatershed"])
  if (s == "all subunits") return(u$unit_id[u$unit_type == "subunit"])
  if (s == "experiment 2") return(u$unit_id[u$experiment == "Experiment 2"])
  if (s == "not in experiment 2") return(u$unit_id[u$experiment == "Not in Experiment 2"])
  if (startsWith(s, "zone:")) {
    z <- trimws(sub("^zone:", "", s))
    ids <- u$unit_id[u$unit_type == "subunit" & tolower(sub("-[0-9]+$", "", u$unit_id)) == z]
    if (!length(ids)) stop("Unknown zone '", z, "'. Use corridor, D5, D1 or D6.")
    return(ids)
  }
  if (startsWith(s, "watershed:")) {
    w <- trimws(sub("^watershed:", "", s))
    key <- c("w3" = "W3", "below weir" = "Below the weir", "below the weir" = "Below the weir")
    if (!w %in% names(key)) stop("Unknown watershed '", w, "'. Use W3 or below weir.")
    return(u$unit_id[u$watershed == key[[w]]])
  }
  ids <- trimws(strsplit(sel, "[,;]")[[1]])
  bad <- ids[!tolower(ids) %in% tolower(u$unit_id)]
  if (length(bad)) stop("Unknown unit or selector: ", paste(bad, collapse = ", "))
  u$unit_id[match(tolower(ids), tolower(u$unit_id))]
}

is_design <- function(d) "applies_to" %in% names(d)

# Read a design or unit table. Note lines start with # (spreadsheets may wrap them in quotes, as "#...);
# blank lines and empty trailing columns added by spreadsheets are dropped.
read_design_csv <- function(file) {
  lines <- readLines(file, warn = FALSE, encoding = "UTF-8")
  lines <- sub("^\ufeff", "", lines)                                  # byte-order mark from Excel
  keep <- !grepl('^\\s*"?\\s*#', lines) & nzchar(trimws(gsub(",", "", lines)))
  d <- read.csv(text = lines[keep], stringsAsFactors = FALSE, strip.white = TRUE, check.names = FALSE)
  d[, nzchar(names(d)) & !grepl("^V[0-9]+$|^\\.\\.\\.", names(d)), drop = FALSE]
}

# Expand a design into one row per unit: unit_id, removal_pct, role, pair, rule (the line that set it).
expand_design <- function(design, units, warn = TRUE) {
  if (is.character(design)) design <- read_design_csv(design)
  for (k in c("role", "pair")) if (!k %in% names(design)) design[[k]] <- ""
  design$role[is.na(design$role)] <- ""; design$pair[is.na(design$pair)] <- ""
  pct <- suppressWarnings(as.numeric(design$removal_pct))
  if (anyNA(pct) || any(pct < 0 | pct > 100)) stop("removal_pct must be a number from 0 to 100 on every line")
  cut <- units[units$unit_type != "inoperable", ]
  out <- data.frame(unit_id = cut$unit_id, unit_type = cut$unit_type, removal_pct = NA_real_, role = "", pair = "", rule = NA_integer_)
  for (i in seq_len(nrow(design))) {
    ids <- select_units(design$applies_to[i], units)
    k <- match(ids, out$unit_id)
    out$removal_pct[k] <- pct[i]; out$rule[k] <- i + 1L          # +1 = line number in the file (header is line 1)
    if (nzchar(design$role[i])) out$role[k] <- design$role[i]
    if (nzchar(design$pair[i])) out$pair[k] <- design$pair[i]
  }
  miss <- is.na(out$removal_pct)
  if (any(miss) && warn) warning(sum(miss), " units not covered by any rule are left uncut: ",
                                 paste(head(out$unit_id[miss], 10), collapse = ", "), if (sum(miss) > 10) ", ...")
  out$removal_pct[miss] <- 0
  out
}

# Pairs implied by a design: within each pair label, each control against each other unit.
design_pairs <- function(expanded) {
  e <- expanded[nzchar(expanded$pair), ]
  do.call(rbind, lapply(split(e, e$pair), function(g) {
    ctl <- g$unit_id[g$role == "control"]; oth <- g$unit_id[g$role != "control"]
    if (!length(ctl) || !length(oth)) return(NULL)
    p <- expand.grid(unit_a = ctl, unit_b = oth, stringsAsFactors = FALSE)
    p$label <- paste0(g$pair[1], ": ", g$role[match(p$unit_b, g$unit_id)]); p
  }))
}

# ---- one call: both reports ---------------------------------------------------------------------------------
# Runs the harvest-plan report and the similarity report for one design; results go to outputs/<design name>/.
run_design <- function(design, n_boot = 1000, similarity = TRUE, repo = NULL) {
  repo <- find_repo(repo)
  if (!file.exists(design)) design <- file.path(repo, design)
  design <- normalizePath(design, mustWork = TRUE)
  out <- file.path(repo, "outputs", tools::file_path_sans_ext(basename(design)))
  knit <- function(rmd, html, p) rmarkdown::render(file.path(repo, "analysis", rmd), params = p, output_dir = out,
                                                   output_file = html, intermediates_dir = tempdir(), quiet = TRUE,
                                                   envir = new.env())
  knit("run_harvest_plan.Rmd", "harvest_plan.html", list(design = design, n_boot = n_boot))
  if (similarity) knit("compare_subwatersheds.Rmd", "similarity.html", list(design = design))
  message("Results in ", out)
  invisible(out)
}
