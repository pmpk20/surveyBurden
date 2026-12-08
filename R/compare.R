#' Compare two versions of a questionnaire
#'
#' Compares two assessments from [run_assessment()], usually an original
#' questionnaire and its revision. Signed differences are revised minus
#' original; swapping the arguments negates them.
#'
#' **Matching questions.** Questions match by QSF question id, which is stable
#' within one survey's lineage. A matched pair whose text and type both differ
#' substantially is flagged `questionable` (an id may have been reused for new
#' content). Questions that do not match by id get a `suggested_match` from
#' word overlap, but a suggestion never confirms a match: only `mapping` does.
#' Unmatched questions are reported as added or removed. Blocks match by block
#' id, never by position.
#'
#' **What the differences mean.** `burden` compares quantiles of the two
#' structural burden distributions; a difference between medians is not the
#' change any one respondent would experience. Route numbers (`path_id`) are
#' not comparable between versions, so no route-by-route difference is given;
#' `routing` compares route counts and routing features instead. `blocks`
#' compares inventory contributions (the points of every question in a block),
#' not route-weighted or realised exposure. A percentage difference from a
#' zero baseline is undefined and reported as `NA`.
#'
#' @param original,revised `burden_assessment` objects from [run_assessment()].
#' @param mapping Optional data frame with columns `original_id` and
#'   `revised_id`, confirming question correspondences the ids do not show.
#'   Each id may appear once.
#' @return An object of class `burden_comparison`: `burden`, `items`,
#'   `blocks`, `routing`, `scenarios`, `settings` (settings that differ between
#'   the two assessments), `inputs` (names and fingerprints of both surveys)
#'   and `notes`.
#' @examples
#' \donttest{
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' a <- run_assessment(assessment_spec(qsf_path), qsf_path, quiet = TRUE)
#' b <- run_assessment(assessment_spec(qsf_path, overrides = c(QID19 = 4)),
#'                     qsf_path, quiet = TRUE)
#' compare_assessments(a, b)$burden
#' }
#' @export
compare_assessments <- function(original, revised, mapping = NULL) {
  for (x in list(original, revised)) {
    if (!inherits(x, "burden_assessment")) {
      cli::cli_abort("{.arg original} and {.arg revised} must come from {.fn run_assessment}.")
    }
  }
  ra <- original$report; rb <- revised$report
  ppm_a <- attr(ra, "points_per_minute"); ppm_b <- attr(rb, "points_per_minute")

  # ---- burden distribution ----
  pa <- ra$burden$points; pb <- rb$burden$points
  pct <- ifelse(is.na(pa) | pa == 0, NA_real_, 100 * (pb - pa) / pa)
  burden <- tibble::tibble(
    statistic = as.character(ra$burden$statistic),
    original = pa, revised = pb, difference = pb - pa, pct_difference = pct,
    pct_note = ifelse(!is.na(pa) & pa == 0, "undefined: zero baseline", NA_character_),
    original_minutes = pa / ppm_a, revised_minutes = pb / ppm_b)

  items <- compare_items(ra$items, rb$items, mapping)
  blocks <- compare_blocks(ra$blocks, rb$blocks)
  routing <- compare_routing(original, revised)
  scenarios <- compare_scenarios(original$scenarios, revised$scenarios)
  settings <- compare_settings(original$spec, revised$spec)

  notes <- c(
    "Burden differences compare quantiles of two distributions; they are not within-person changes.",
    "Route numbers are not comparable between versions; routing is compared by counts and features.",
    "Block differences are inventory contributions. They are not weighted by route or by realised exposure.",
    if (nrow(settings)) "The two assessments use different settings; see `settings`." else NULL,
    if (any(items$questionable, na.rm = TRUE)) "Some questions keep their id but have different content; check `questionable` items." else NULL,
    if (length(scenarios$scenario) && any(scenarios$sampled))
      "Some scenarios were sampled; matching seeds do not make a paired design or remove Monte Carlo error." else NULL)
  structure(list(
    burden = burden, items = items, blocks = blocks, routing = routing,
    scenarios = scenarios, settings = settings,
    inputs = tibble::tibble(role = c("original", "revised"),
                            name = c(original$spec$source$name, revised$spec$source$name),
                            fingerprint = c(original$spec$source$fingerprint, revised$spec$source$fingerprint),
                            assessment_key = c(original$key, revised$key)),
    notes = notes), class = "burden_comparison")
}

strip_text <- function(x) {
  x <- gsub("<[^>]+>|&nbsp;", " ", x %||% "")
  trimws(gsub("\\s+", " ", tolower(x)))
}
word_overlap <- function(a, b) {
  wa <- unique(strsplit(a, "[^[:alnum:]]+")[[1]]); wb <- unique(strsplit(b, "[^[:alnum:]]+")[[1]])
  wa <- wa[nzchar(wa)]; wb <- wb[nzchar(wb)]
  if (!length(wa) && !length(wb)) return(1)
  length(intersect(wa, wb)) / length(union(wa, wb))
}

check_mapping <- function(mapping, a_ids, b_ids) {
  if (is.null(mapping) || !NROW(mapping)) {
    return(data.frame(original_id = character(0), revised_id = character(0)))
  }
  if (!is.data.frame(mapping) || !all(c("original_id", "revised_id") %in% names(mapping))) {
    cli::cli_abort("{.arg mapping} must be a data frame with columns {.val original_id} and {.val revised_id}.")
  }
  m <- data.frame(original_id = as.character(mapping$original_id),
                  revised_id = as.character(mapping$revised_id), stringsAsFactors = FALSE)
  bad_a <- setdiff(m$original_id, a_ids); bad_b <- setdiff(m$revised_id, b_ids)
  if (length(bad_a)) cli::cli_abort("{.arg mapping} names {.val {bad_a}}, not a question in the original survey.")
  if (length(bad_b)) cli::cli_abort("{.arg mapping} names {.val {bad_b}}, not a question in the revised survey.")
  if (anyDuplicated(m$original_id) || anyDuplicated(m$revised_id)) {
    cli::cli_abort("{.arg mapping}: each question can be mapped once.")
  }
  m
}

compare_items <- function(ia, ib, mapping) {
  m <- check_mapping(mapping, ia$question_id, ib$question_id)
  rest_a <- setdiff(ia$question_id, m$original_id)
  rest_b <- setdiff(ib$question_id, m$revised_id)
  same <- intersect(rest_a, rest_b)
  pairs <- rbind(
    data.frame(original_id = m$original_id, revised_id = m$revised_id,
               match_basis = rep("user mapping", nrow(m)), stringsAsFactors = FALSE),
    data.frame(original_id = same, revised_id = same,
               match_basis = rep("question id", length(same)), stringsAsFactors = FALSE),
    data.frame(original_id = setdiff(rest_a, same),
               revised_id = rep(NA_character_, length(setdiff(rest_a, same))),
               match_basis = rep("none", length(setdiff(rest_a, same))), stringsAsFactors = FALSE),
    data.frame(original_id = rep(NA_character_, length(setdiff(rest_b, same))),
               revised_id = setdiff(rest_b, same),
               match_basis = rep("none", length(setdiff(rest_b, same))), stringsAsFactors = FALSE))
  ga <- function(col) ia[[col]][match(pairs$original_id, ia$question_id)]
  gb <- function(col) ib[[col]][match(pairs$revised_id, ib$question_id)]
  ta <- strip_text(ga("question_text")); tb <- strip_text(gb("question_text"))
  matched <- !is.na(pairs$original_id) & !is.na(pairs$revised_id)
  diffs <- function(cols) {
    out <- rep(FALSE, nrow(pairs))
    for (cl in cols) {
      x <- as.character(ga(cl)); y <- as.character(gb(cl))
      out <- out | (matched & !(x == y | (is.na(x) & is.na(y))) %in% TRUE)
    }
    out
  }
  wording <- matched & ta != tb
  structure_chg <- diffs(c("std_type", "selector", "subselector", "n_options", "n_rows",
                           "n_cols", "is_multi_answer"))
  dl_chg <- diffs(c("has_display_logic", "display_logic_refs", "in_loop", "loop_max"))
  pts_a <- ga("gfs_points"); pts_b <- gb("gfs_points")
  score_chg <- matched & !(pts_a == pts_b) %in% TRUE
  overlap <- vapply(seq_len(nrow(pairs)), function(i) if (matched[i]) word_overlap(ta[i], tb[i]) else NA_real_, numeric(1))
  questionable <- matched & pairs$match_basis == "question id" &
    ((overlap < 0.3 & as.character(ga("std_type")) != as.character(gb("std_type"))) | overlap < 0.1)
  change <- ifelse(is.na(pairs$revised_id), "removed", ifelse(is.na(pairs$original_id), "added",
            ifelse(wording | structure_chg | dl_chg | score_chg, "changed", "unchanged")))
  # suggestions for unmatched originals from unmatched revised questions
  un_b <- pairs$revised_id[is.na(pairs$original_id)]
  tb_un <- strip_text(ib$question_text[match(un_b, ib$question_id)])
  sugg <- rep(NA_character_, nrow(pairs))
  for (i in which(is.na(pairs$revised_id))) {
    if (!length(un_b)) break
    sc <- vapply(tb_un, function(t) word_overlap(ta[i], t), numeric(1))
    if (max(sc) >= 0.5) sugg[i] <- un_b[which.max(sc)]
  }
  tibble::tibble(
    original_id = pairs$original_id, revised_id = pairs$revised_id,
    match_basis = pairs$match_basis, change = change,
    wording_changed = wording, structure_changed = structure_chg,
    display_logic_changed = dl_chg, score_changed = score_chg,
    questionable = questionable, text_overlap = overlap, suggested_match = sugg,
    block_original = ga("block_id"), block_revised = gb("block_id"),
    label_original = ga("question_text"), label_revised = gb("question_text"),
    basis_original = ga("score_basis"), basis_revised = gb("score_basis"),
    points_original = pts_a, points_revised = pts_b,
    point_difference = ifelse(matched, pts_b - pts_a, NA_real_))
}

compare_blocks <- function(ba, bb) {
  ids <- union(ba$block_id, bb$block_id)
  pa <- ba$gfs_points[match(ids, ba$block_id)]; pb <- bb$gfs_points[match(ids, bb$block_id)]
  tibble::tibble(
    block_id = ids,
    block_name = ifelse(is.na(bb$block_name[match(ids, bb$block_id)]),
                        ba$block_name[match(ids, ba$block_id)], bb$block_name[match(ids, bb$block_id)]),
    status = ifelse(is.na(pa), "added", ifelse(is.na(pb), "removed", "both")),
    original_points = pa, revised_points = pb,
    difference = ifelse(is.na(pa), 0, -pa) + ifelse(is.na(pb), 0, pb),
    basis = "inventory contribution")
}

routing_measures <- function(a) {
  s <- a$report$survey; it <- a$report$items
  ce <- a$report$certainty
  c(n_paths = s$n_paths, n_complete_paths = s$n_complete_paths,
    n_screenout_paths = s$n_screenout_paths, n_branches = s$n_branches,
    n_randomisers = s$n_randomisers, n_loop_blocks = s$n_loop_blocks,
    conditional_items = sum(it$has_display_logic),
    approximated_items = if (is.null(ce)) NA_real_ else ce$display_logic$n_approx,
    unsupported_issues = sum(a$review$category == "unsupported"))
}

compare_routing <- function(a, b) {
  ma <- routing_measures(a); mb <- routing_measures(b)
  tibble::tibble(measure = names(ma), original = unname(ma), revised = unname(mb),
                 difference = unname(mb - ma))
}

compare_scenarios <- function(sa, sb) {
  nm <- intersect(names(sa), names(sb))
  med <- function(s) if (identical(s$status, "ok")) s$burden$points[s$burden$statistic == "median"] else NA_real_
  tibble::tibble(
    scenario = nm,
    original_status = vapply(sa[nm], `[[`, character(1), "status"),
    revised_status = vapply(sb[nm], `[[`, character(1), "status"),
    original_median = vapply(sa[nm], med, numeric(1)),
    revised_median = vapply(sb[nm], med, numeric(1)),
    difference = vapply(sb[nm], med, numeric(1)) - vapply(sa[nm], med, numeric(1)),
    sampled = vapply(nm, function(k) any(grepl("sample", c(sa[[k]]$method, sb[[k]]$method))), logical(1)))
}

compare_settings <- function(a, b) {
  flat <- function(s) {
    x <- c(s$settings$scheme, s$settings[c("max_paths", "max_condition_states", "respect_force_response")])
    x <- vapply(x, function(v) paste(format(v), collapse = ","), character(1))
    d <- s$declarations
    dec <- vapply(c("overrides", "choice_tasks", "field_domains", "loop_weights"), function(k)
      if (is.null(d[[k]])) "(none)" else as.character(jsonlite::toJSON(d[[k]], digits = NA)), character(1))
    smp <- vapply(s$sampler, function(v) paste(v), character(1))
    c(x, dec, stats::setNames(smp, paste0("sampler_", names(smp))))
  }
  fa <- flat(a); fb <- flat(b)
  keys <- union(names(fa), names(fb))
  diff <- keys[!(fa[keys] == fb[keys]) %in% TRUE]
  tibble::tibble(setting = diff, original = unname(fa[diff]), revised = unname(fb[diff]))
}

#' @export
print.burden_comparison <- function(x, ...) {
  cli::cli_h1("Questionnaire comparison")
  cli::cli_text("{.file {x$inputs$name[1]}} (original) vs {.file {x$inputs$name[2]}} (revised).")
  b <- x$burden
  med <- b[b$statistic == "median", ]
  cli::cli_text("Median structural burden: {format(med$original)} to {format(med$revised)} GfS+ points ({sprintf('%+.1f', med$difference)}).")
  tab <- table(factor(x$items$change, levels = c("unchanged", "changed", "added", "removed")))
  cli::cli_text("Questions: {tab[['unchanged']]} unchanged, {tab[['changed']]} changed, {tab[['added']]} added, {tab[['removed']]} removed.")
  for (n in x$notes) cli::cli_bullets(c(i = n))
  invisible(x)
}
