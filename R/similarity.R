# similarity.R
# Similarity among subwatersheds for Experiment 2 (subwatershed response), Hubbard Brook W3 harvest experiment.
#
# Each subwatershed is described by the variables in data/subwatershed_variables.csv. Similarity = 1 - dissimilarity,
# where dissimilarity is the weighted mean over "terms":
#   * a single variable: Gower distance, |a - b| / range of that variable across the subwatersheds compared;
#   * a group of variables: the mean Gower distance over the group (a block, such as terrain);
#   * a group of shares that sum to 100%: the share of area that differs, 0.5 * sum |p - q| (soil units, operability).
# 1 = identical on every term; 0 = as different as the most different pair on every term.
#
# Presets
#   "dec21" (default; 21 Dec 2026): sawlog value per acre, sawlog volume per acre and bedrock-controlled soil share,
#           each one term, equal weights. Value uses the planner's Summer 2026 prices.
#   "dec14" (14 Dec 2026): terrain block (Gower over Beers aspect, slope, elevation, TPI 100 m, log upslope area),
#           soils (8 soil-unit shares, area that differs) and operability (3 classes, area that differs).

suppressPackageStartupMessages(library(dplyr))

read_subwatershed_variables <- function(repo = ".") {
  read.csv(file.path(repo, "data", "subwatershed_variables.csv"), check.names = FALSE)
}

HPU_SHARES <- c("hpu_pct_o_podzol", "hpu_pct_e_podzol", "hpu_pct_bhs_podzol", "hpu_pct_typical_podzol",
                "hpu_pct_bimodal_podzol", "hpu_pct_bh_podzol", "hpu_pct_inceptisol", "hpu_pct_histosol")
OP_SHARES <- c("op_pct_inoperable", "op_pct_open", "op_pct_indiv_tree_or_open")
TERRAIN <- c("beers_aspect", "slope_deg", "elev_m", "tpi100_m", "log10_upslope_m2")
EXP2_UNITS <- c("w1", "w2", "w3", "w4", "e4", "e5", "PB headwaters", "d1", "d2", "d3")

# A term: list(name, vars, type = "gower" or "shares", weight)
term <- function(name, vars, type = "gower", weight = 1) list(name = name, vars = vars, type = type, weight = weight)

preset_terms <- function(preset = c("dec21", "dec14")) {
  switch(match.arg(preset),
    dec21 = list(term("sawlog value", "value_usd_ac"), term("sawlog volume", "volume_bdft_ac"), term("bedrock soils", "bedrock_frac")),
    dec14 = list(term("terrain", TERRAIN), term("soils", HPU_SHARES, "shares"), term("operability", OP_SHARES, "shares")))
}

# Terms from a plain vector of column names: each column its own Gower term, equal weights.
terms_from_vars <- function(vars, weights = NULL) {
  if (is.null(weights)) weights <- rep(1, length(vars))
  Map(function(v, w) term(v, v, "gower", w), vars, weights)
}

term_distance <- function(t, dat) {
  x <- as.matrix(dat[, t$vars, drop = FALSE])
  if (t$type == "shares") {
    p <- x / rowSums(x)
    return(0.5 * as.matrix(dist(p, method = "manhattan")))
  }
  d <- lapply(seq_len(ncol(x)), function(j) {
    r <- diff(range(x[, j]))
    if (r == 0) matrix(0, nrow(x), nrow(x)) else as.matrix(dist(x[, j], method = "manhattan")) / r
  })
  Reduce(`+`, d) / length(d)
}

# Returns similarity matrix, per-term dissimilarities, and a long table of pairs.
similarity <- function(vars_table, units = EXP2_UNITS, terms = preset_terms("dec21")) {
  bad <- setdiff(units, vars_table$unit_id)
  if (length(bad)) stop("Unknown subwatersheds: ", paste(bad, collapse = ", "))
  miss <- setdiff(unlist(lapply(terms, `[[`, "vars")), names(vars_table))
  if (length(miss)) stop("Unknown variables: ", paste(miss, collapse = ", "))
  X <- vars_table[match(units, vars_table$unit_id), ]
  D <- lapply(terms, term_distance, dat = X); names(D) <- vapply(terms, `[[`, "", "name")
  w <- vapply(terms, `[[`, 0, "weight"); w <- w / sum(w)
  overall <- Reduce(`+`, Map(`*`, D, w))
  S <- 1 - overall; dimnames(S) <- list(units, units)
  idx <- which(upper.tri(S), arr.ind = TRUE)
  pairs <- data.frame(unit_a = units[idx[, 1]], unit_b = units[idx[, 2]], similarity = S[idx])
  for (k in names(D)) pairs[[paste0("dissim_", gsub(" ", "_", k))]] <- D[[k]][idx]
  pairs <- pairs[order(-pairs$similarity), ]; pairs$rank <- seq_len(nrow(pairs)); rownames(pairs) <- NULL
  list(S = S, D = D, weights = w, pairs = pairs, units = units, terms = terms)
}

# Order for a heat map: average-linkage clustering of dissimilarity.
cluster_order <- function(sim) {
  h <- hclust(as.dist(1 - sim$S), method = "average"); sim$units[h$order]
}

# A proposed pairing (data frame with columns unit_a, unit_b): each pair's similarity and rank among all pairs,
# and the most similar other partner of each unit.
check_pairs <- function(sim, pairs_df) {
  S <- sim$S; n <- nrow(sim$pairs)
  out <- lapply(seq_len(nrow(pairs_df)), function(i) {
    a <- pairs_df$unit_a[i]; b <- pairs_df$unit_b[i]
    if (!all(c(a, b) %in% rownames(S))) stop("Pair not among the units compared: ", a, " - ", b)
    s <- S[a, b]
    best_a <- setdiff(colnames(S)[order(-S[a, ])], c(a, b))[1]
    best_b <- setdiff(colnames(S)[order(-S[b, ])], c(a, b))[1]
    data.frame(pair_label = if (!is.null(pairs_df$label)) pairs_df$label[i] else "", unit_a = a, unit_b = b,
               similarity = s, rank = sum(sim$pairs$similarity > s + 1e-12) + 1, of = n,
               best_other_for_a = best_a, sim_best_a = S[a, best_a],
               best_other_for_b = best_b, sim_best_b = S[b, best_b])
  })
  do.call(rbind, out)
}

# How the pair ranking changes when each term is left out: Spearman rank correlation with the full ranking.
leave_one_out <- function(vars_table, units, terms) {
  full <- similarity(vars_table, units, terms)$pairs
  if (length(terms) < 2) return(data.frame())
  do.call(rbind, lapply(seq_along(terms), function(k) {
    p <- similarity(vars_table, units, terms[-k])$pairs
    m <- merge(full[, c("unit_a", "unit_b", "similarity")], p[, c("unit_a", "unit_b", "similarity")], by = c("unit_a", "unit_b"))
    data.frame(left_out = terms[[k]]$name, spearman_with_full = cor(m$similarity.x, m$similarity.y, method = "spearman"))
  }))
}
