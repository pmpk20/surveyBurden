#' Where to look first: a questionnaire-review agenda
#'
#' Turns an assessment, or a comparison of two versions, into a short ranked
#' list of factual findings. Every finding is computed from the assessment's
#' own tables, which it names in `source_table`; no model or language model
#' is involved, and the same input always gives the same agenda.
#'
#' **Ranking.** Findings are ordered by `priority` (1 first), then by the
#' category order below, then by magnitude (largest first), then by id.
#' \describe{
#'   \item{Priority 1}{Content the engine cannot evaluate or approximates;
#'     scenarios that could not be calculated; in a comparison, questions that
#'     keep their id but changed content, settings that differ between the
#'     versions, and a change in median burden.}
#'   \item{Priority 2}{Assumptions not yet reviewed or deferred; scenarios in
#'     which every route ends early; in a comparison, routing changes and added
#'     or removed questions.}
#'   \item{Priority 3}{Magnitudes: the largest block inventory contributions,
#'     loops by their maximum repeated contribution, the highest-burden named
#'     scenario, and the largest question-level point changes.}
#' }
#' Priorities rank what to check, not how important a question is to the
#' research. A large contribution is not a recommendation to delete
#' anything; scientific relevance is the designer's decision. Scoring
#' uncertainty (assumption findings) is kept separate from burden magnitude.
#' The agenda does not attribute burden to individual routes; `notes` says so.
#'
#' @param x A `burden_assessment` from [run_assessment()] or a
#'   `burden_comparison` from [compare_assessments()].
#' @param n_top Number of blocks and question changes to list as magnitude
#'   findings.
#' @param sensitivity Optional [assumption_sensitivity()] result for the same
#'   inputs. Assumptions whose recalculated alternatives moved the median are
#'   then listed at priority 2, largest move first. Without it, no assumption
#'   is ranked by consequence.
#' @return A tibble of class `review_agenda`: `finding_id`, `priority`,
#'   `category`, `priority_rule`, `affected_ids`, `title`, `explanation`,
#'   `magnitude`, `units`, `basis`, `limitations` and `source_table`, with
#'   attribute `notes`.
#' @examples
#' \donttest{
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' a <- run_assessment(assessment_spec(qsf_path), qsf_path, quiet = TRUE)
#' review_agenda(a)
#' }
#' @export
review_agenda <- function(x, n_top = 3L, sensitivity = NULL) {
  f <- if (inherits(x, "burden_comparison")) agenda_comparison(x, n_top) else
    if (inherits(x, "burden_assessment")) agenda_assessment(x, n_top, sensitivity) else
      cli::cli_abort("{.arg x} must come from {.fn run_assessment} or {.fn compare_assessments}.")
  cat_order <- c("assumption", "scenario", "comparison", "routing", "route", "block", "loop", "question")
  if (nrow(f)) {
    o <- order(f$priority, match(f$category, cat_order), -abs(f$magnitude %|NA|% 0), f$finding_id)
    f <- f[o, ]
  }
  attr(f, "notes") <- c(
    "Ranking follows a fixed rule (see ?review_agenda). It is not a quality score.",
    "Route findings compare structural route medians. Routes are not weighted by how many respondents take them.",
    "Findings describe modelled burden; they do not predict dropout, time or cost.")
  class(f) <- c("review_agenda", class(f))
  f
}

`%|NA|%` <- function(x, y) ifelse(is.na(x), y, x)

finding <- function(id, priority, category, rule, affected, title, explanation,
                    magnitude = NA_real_, units = NA_character_, basis = NA_character_,
                    limitations = NA_character_, source = NA_character_) {
  tibble::tibble(finding_id = id, priority = as.integer(priority), category = category,
                 priority_rule = rule, affected_ids = paste(affected, collapse = ", "),
                 title = title, explanation = explanation, magnitude = as.numeric(magnitude),
                 units = units, basis = basis, limitations = limitations, source_table = source)
}

empty_agenda <- function() finding("x", 1, "x", "x", "x", "x", "x")[0, ]

agenda_assessment <- function(a, n_top, sensitivity = NULL) {
  out <- list(empty_agenda())
  if (!is.null(sensitivity)) {
    if (!inherits(sensitivity, "assumption_sensitivity") ||
        !identical(attr(sensitivity, "report_key"), report_key(a$spec))) {
      cli::cli_abort("{.arg sensitivity} was calculated for different inputs than this assessment.")
    }
    for (iss in unique(sensitivity$issue_id)) {
      r <- sensitivity[sensitivity$issue_id == iss, ]
      if (all(r$median_change == 0)) next
      k <- which.max(abs(r$median_change))
      lab <- a$review$label[match(iss, a$review$issue_id)]
      out[[length(out) + 1L]] <- finding(paste0("A-sens-", iss), 2, "assumption",
        "Assumption whose recalculated alternatives move the median burden",
        a$review$affected_ids[match(iss, a$review$issue_id)] %|NA|% iss,
        paste("Consequential assumption:", lab %|NA|% iss),
        paste0(paste(sprintf("%s: median %+.1f points", r$alternative, r$median_change), collapse = "; "), "."),
        magnitude = r$median_change[k], units = "GfS+ points",
        basis = attr(sensitivity, "basis"),
        limitations = "Only the listed alternatives were recalculated; other values could move it more or less.",
        source = "sensitivity")
    }
  }
  rv <- a$review
  uns <- rv[rv$category == "unsupported", ]
  for (i in seq_len(nrow(uns))) {
    out[[length(out) + 1L]] <- finding(paste0("A-", uns$issue_id[i]), 1, "assumption",
      "Content the engine cannot evaluate or approximates", uns$affected_ids[i],
      paste("Check:", uns$label[i]), paste(uns$reason[i], "Current treatment:", uns$current[i]),
      basis = "assumption review", limitations = "Burden figures depend on this treatment.",
      source = "review")
  }
  open <- rv[rv$category != "unsupported" & rv$status %in% c("unreviewed", "deferred"), ]
  for (cat in unique(open$category)) {
    r <- open[open$category == cat, ]
    what <- switch(cat, choice_task = "possible stated-choice task",
                   score = "inferred or missing score", loop = "loop repetition assumption",
                   field = "stored field on a branch", field_display = "stored field in display logic", cat)
    out[[length(out) + 1L]] <- finding(paste0("A-open-", cat), 2, "assumption",
      "Assumption not yet reviewed or deferred", r$affected_ids,
      sprintf("%d %s%s to review", nrow(r), what, if (nrow(r) == 1) "" else "s"),
      sprintf("%d unreviewed, %d deferred. The current default is used in every figure until reviewed.",
              sum(r$status == "unreviewed"), sum(r$status == "deferred")),
      magnitude = nrow(r), units = "issues", basis = "assumption review", source = "review")
  }
  for (s in a$scenarios) {
    if (s$status == "failed") {
      out[[length(out) + 1L]] <- finding(paste0("S-failed-", s$name), 1, "scenario",
        "Scenario could not be calculated", s$name, paste("Scenario not calculated:", s$name),
        s$message, basis = "scenario_burden", source = "scenarios")
    } else if (s$status == "early_exit_only") {
      out[[length(out) + 1L]] <- finding(paste0("S-exit-", s$name), 2, "scenario",
        "Every route under the scenario ends early", s$name,
        paste("Scenario ends early:", s$name),
        "Every route consistent with this scenario ends before completion; burden of completing is not defined for it (not zero).",
        basis = "scenario_burden", source = "scenarios")
    }
  }
  ok <- Filter(function(s) s$status == "ok", a$scenarios)
  if (length(ok) > 1L) {
    med <- vapply(ok, function(s) s$burden$points[s$burden$statistic == "median"], numeric(1))
    top <- ok[[which.max(med)]]
    out[[length(out) + 1L]] <- finding(paste0("S-high-", top$name), 3, "scenario",
      "Highest median burden among named scenarios", top$name,
      paste("Highest-burden scenario:", top$name),
      sprintf("Median %s GfS+ points conditional on completing, against %s for the lowest named scenario.",
              format(round(max(med), 1)), format(round(min(med), 1))),
      magnitude = max(med), units = "GfS+ points",
      basis = "structural traversal under the scenario's fixed inputs",
      limitations = "A design calculation under stated assumptions. It is not a forecast.",
      source = "scenarios")
  }
  p <- a$report$paths
  p <- p[p$status == "complete" & !is.na(p$burden_median), ]
  rts <- attr(a$report, "route_flowchart")$routes
  route_blocks <- function(id) unlist(rts$block_ids[match(id, rts$path_id)])
  if (nrow(p) > 1L && !is.null(rts)) {
    low <- p[which.min(p$burden_median), ]
    low_blocks <- route_blocks(low$path_id)
    p <- p[order(-p$burden_median, p$path_id), ]
    p <- p[p$burden_median > low$burden_median, ]
    for (i in seq_len(min(n_top, nrow(p)))) {
      extra <- setdiff(route_blocks(p$path_id[i]), low_blocks)
      nm <- a$report$blocks$block_name[match(extra, a$report$blocks$block_id)]
      out[[length(out) + 1L]] <- finding(paste0("R-", p$path_id[i]), 3, "route",
        "Complete routes with the highest median burden", c(paste0("route ", p$path_id[i]), extra),
        sprintf("High-burden route %d", p$path_id[i]),
        sprintf("Median %s GfS+ points on this route against %s on the lowest-burden complete route (route %d).%s",
                format(round(p$burden_median[i], 1)), format(round(low$burden_median, 1)), low$path_id,
                if (length(extra)) paste0(" Blocks on this route but not that one: ", paste(nm, collapse = ", "), ".") else ""),
        magnitude = p$burden_median[i], units = "GfS+ points",
        basis = "route median over equally weighted display-logic combinations",
        limitations = "Route numbers are internal labels. Medians are structural and do not say how many respondents take the route.",
        source = "paths")
    }
  }
  b <- a$report$blocks
  b <- b[order(-b$gfs_points, b$block_id), ]
  for (i in seq_len(min(n_top, nrow(b)))) {
    if (b$gfs_points[i] <= 0) break
    out[[length(out) + 1L]] <- finding(paste0("B-", b$block_id[i]), 3, "block",
      "Largest block inventory contributions", b$block_id[i],
      paste("Large block:", b$block_name[i]),
      sprintf("%s GfS+ points, %.0f%% of all question points in the survey.",
              format(b$gfs_points[i]), 100 * b$share[i]),
      magnitude = b$gfs_points[i], units = "GfS+ points",
      basis = "inventory contribution (every question in the block, one pass)",
      limitations = "Not weighted by how many routes show the block or how often it loops.",
      source = "blocks")
  }
  it <- a$report$items
  lb <- a$report$certainty$loops$bounds
  if (!is.null(lb)) for (i in seq_len(nrow(lb))) {
    pts <- sum(it$gfs_points[it$block_id == lb$block_id[i]], na.rm = TRUE)
    out[[length(out) + 1L]] <- finding(paste0("L-", lb$block_id[i]), 3, "loop",
      "Loops by maximum repeated contribution", lb$block_id[i],
      paste("Loop:", lb$block_name[i]),
      sprintf("%s GfS+ points per pass, up to %d passes: at most %s points.",
              format(pts), lb$max_iter[i], format(pts * lb$max_iter[i])),
      magnitude = pts * lb$max_iter[i], units = "GfS+ points",
      basis = "inventory contribution times maximum repetitions",
      limitations = "An upper bound; display logic inside the loop and the repetition weights lower the modelled burden.",
      source = "blocks")
  }
  do.call(rbind, out)
}

agenda_comparison <- function(x, n_top) {
  out <- list(empty_agenda())
  if (nrow(x$settings)) {
    out[[2]] <- finding("C-settings", 1, "comparison", "Settings differ between versions",
      x$settings$setting, "The two versions were assessed with different settings",
      paste("Differences may reflect settings rather than questionnaire changes:",
            paste(x$settings$setting, collapse = ", "), "."),
      magnitude = nrow(x$settings), units = "settings", source = "settings")
  }
  qs <- x$items[x$items$questionable, ]
  for (i in seq_len(nrow(qs))) {
    out[[length(out) + 1L]] <- finding(paste0("C-reused-", qs$original_id[i]), 1, "comparison",
      "Same question id with different content", qs$original_id[i],
      paste("Check the match for", qs$original_id[i]),
      "The id is unchanged but the text and type differ substantially; it may be a new question reusing an old id. Confirm or supply a mapping.",
      source = "items")
  }
  med <- x$burden[x$burden$statistic == "median", ]
  if (nrow(med) && !is.na(med$difference) && med$difference != 0) {
    out[[length(out) + 1L]] <- finding("C-median", 1, "comparison", "Change in median burden",
      "survey", sprintf("Median burden %s by %s GfS+ points",
                        if (med$difference > 0) "rises" else "falls", format(abs(med$difference))),
      sprintf("From %s to %s GfS+ points (structural distribution).", format(med$original), format(med$revised)),
      magnitude = med$difference, units = "GfS+ points",
      basis = "difference between distribution medians",
      limitations = "Not a within-person change; route composition may differ between versions.",
      source = "burden")
  }
  r <- x$routing[x$routing$difference != 0 & !is.na(x$routing$difference), ]
  if (nrow(r)) {
    out[[length(out) + 1L]] <- finding("C-routing", 2, "routing", "Routing changes", r$measure,
      "Routing changed between versions",
      paste(sprintf("%s: %s to %s", r$measure, format(r$original), format(r$revised)), collapse = "; "),
      magnitude = nrow(r), units = "measures", source = "routing")
  }
  for (k in c("added", "removed")) {
    ids <- if (k == "added") x$items$revised_id[x$items$change == k] else x$items$original_id[x$items$change == k]
    if (length(ids)) {
      pts <- if (k == "added") x$items$points_revised[x$items$change == k] else x$items$points_original[x$items$change == k]
      out[[length(out) + 1L]] <- finding(paste0("C-", k), 2, "question", paste("Questions", k), ids,
        sprintf("%d question%s %s", length(ids), if (length(ids) == 1) "" else "s", k),
        sprintf("%s GfS+ points of questions %s (inventory).", format(sum(pts, na.rm = TRUE)), k),
        magnitude = sum(pts, na.rm = TRUE), units = "GfS+ points", basis = "inventory contribution",
        limitations = "Unmatched questions may have a suggested match; check `suggested_match`.",
        source = "items")
    }
  }
  ch <- x$items[!is.na(x$items$point_difference) & x$items$point_difference != 0, ]
  ch <- ch[order(-abs(ch$point_difference), ch$original_id), ]
  for (i in seq_len(min(n_top, nrow(ch)))) {
    out[[length(out) + 1L]] <- finding(paste0("C-points-", ch$original_id[i]), 3, "question",
      "Largest question-level point changes", ch$original_id[i],
      sprintf("Score change for %s", ch$original_id[i]),
      sprintf("%s to %s GfS+ points (%s to %s).", format(ch$points_original[i]), format(ch$points_revised[i]),
              ch$basis_original[i], ch$basis_revised[i]),
      magnitude = ch$point_difference[i], units = "GfS+ points", basis = "item score", source = "items")
  }
  do.call(rbind, out)
}

#' @export
print.review_agenda <- function(x, ...) {
  cli::cli_h1("Review agenda")
  if (!nrow(x)) cli::cli_text("No findings.")
  for (i in seq_len(nrow(x))) {
    cli::cli_text("{.strong [{x$priority[i]}] {x$title[i]}} ({x$category[i]}): {x$explanation[i]}")
  }
  for (n in attr(x, "notes")) cli::cli_bullets(c(i = n))
  invisible(x)
}
