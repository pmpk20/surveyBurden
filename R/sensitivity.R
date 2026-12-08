#' How much do the reviewable assumptions move the burden?
#'
#' Recalculates the burden report with one assumption changed at a time and
#' reports how far the median (and the range) moves. Every other input keeps
#' its current value; alternatives are never combined, so the number of
#' recalculations equals the number of alternatives.
#'
#' **Default alternatives**, built from [assumption_review()] issues that the
#' specification has not already changed:
#' \describe{
#'   \item{Inferred scores}{The inferred score one point lower (if at least
#'     one) and one point higher.}
#'   \item{Loops}{Repetition weights tilted towards fewer passes
#'     (`max:1`) and towards more passes (`1:max`), against equal weights.}
#'   \item{Possible choice tasks}{Declared as a two-alternative task with the
#'     suggested number of attributes, when that number can be read.}
#' }
#' Unscored questions, stored fields and unsupported logic have no defensible
#' default alternative and are not tested; supply `alternatives` to test them.
#' A change of zero means the median did not move under that alternative; it
#' is not evidence the assumption cannot matter under other alternatives.
#'
#' @param spec An [assessment_spec()].
#' @param source The survey it describes.
#' @param alternatives Optional list of alternatives, each a list with
#'   `issue_id`, `label` and `changes`: a list with any of `overrides`,
#'   `loop_weights` and `choice_tasks`, in the forms [assessment_spec()]
#'   accepts. Each is validated against the survey.
#' @param max_alternatives Upper bound on recalculations (default 20).
#'   Alternatives beyond it are skipped and counted in attribute `n_skipped`.
#' @return A tibble of class `assumption_sensitivity`: `alternative_id`,
#'   `issue_id`, `alternative`, `median_base`, `median_alternative`,
#'   `median_change`, `min_change` and `max_change` (GfS+ points). Attributes:
#'   `changes` (the declarations of each alternative), `n_skipped`, `basis`.
#' @examples
#' \donttest{
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' assumption_sensitivity(assessment_spec(qsf_path), qsf_path, max_alternatives = 4)
#' }
#' @export
assumption_sensitivity <- function(spec, source, alternatives = NULL, max_alternatives = 20L) {
  q <- as_survey_input(source)
  check_fingerprint(spec, q)
  max_alternatives <- as_whole(max_alternatives, "max_alternatives")
  if (is.null(alternatives)) alternatives <- default_alternatives(spec, q)
  n_skipped <- max(0L, length(alternatives) - max_alternatives)
  alternatives <- utils::head(alternatives, max_alternatives)
  d <- spec$declarations
  run <- function(dec) {
    s <- spec$settings
    burden_report(q, scheme = s$scheme, max_paths = s$max_paths,
                  max_condition_states = s$max_condition_states,
                  overrides = dec$overrides, choice_tasks = dec$choice_tasks,
                  field_domains = dec$field_domains, loop_weights = dec$loop_weights,
                  respect_force_response = s$respect_force_response,
                  certainty = FALSE, quiet = TRUE)$burden
  }
  base <- run(d)
  pick <- function(b, st) b$points[as.character(b$statistic) == st]
  changes <- list()
  rows <- lapply(seq_along(alternatives), function(i) {
    alt <- alternatives[[i]]
    if (!is.list(alt) || is.null(alt$issue_id) || is.null(alt$label) || !is.list(alt$changes)) {
      cli::cli_abort("Each alternative needs {.field issue_id}, {.field label} and a {.field changes} list.")
    }
    dec <- apply_changes(d, alt$changes)
    # validate exactly as a specification would
    assessment_spec(q, scheme = spec$settings$scheme, overrides = dec$overrides,
                    choice_tasks = dec$choice_tasks, field_domains = dec$field_domains,
                    loop_weights = dec$loop_weights,
                    respect_force_response = spec$settings$respect_force_response,
                    max_paths = spec$settings$max_paths,
                    max_condition_states = spec$settings$max_condition_states)
    b <- run(dec)
    id <- paste0(alt$issue_id, "#", i)
    changes[[id]] <<- dec
    tibble::tibble(alternative_id = id, issue_id = alt$issue_id, alternative = alt$label,
                   median_base = pick(base, "median"), median_alternative = pick(b, "median"),
                   median_change = pick(b, "median") - pick(base, "median"),
                   min_change = pick(b, "min") - pick(base, "min"),
                   max_change = pick(b, "max") - pick(base, "max"))
  })
  out <- if (length(rows)) do.call(rbind, rows) else tibble::tibble(
    alternative_id = character(0), issue_id = character(0), alternative = character(0),
    median_base = numeric(0), median_alternative = numeric(0), median_change = numeric(0),
    min_change = numeric(0), max_change = numeric(0))
  attr(out, "changes") <- changes
  attr(out, "n_skipped") <- n_skipped
  attr(out, "report_key") <- report_key(spec)
  attr(out, "basis") <- "One assumption changed at a time; every other input at its current value. Structural burden distribution."
  class(out) <- c("assumption_sensitivity", class(out))
  out
}

apply_changes <- function(d, ch) {
  extra <- setdiff(names(ch), c("overrides", "loop_weights", "choice_tasks"))
  if (length(extra)) cli::cli_abort("Alternatives can change {.field overrides}, {.field loop_weights} or {.field choice_tasks}; not {.val {extra}}.")
  if (!is.null(ch$overrides)) {
    o <- d$overrides
    d$overrides <- c(o[!names(o) %in% names(ch$overrides)], ch$overrides)
  }
  if (!is.null(ch$loop_weights)) {
    lw <- d$loop_weights %||% list()
    lw[names(ch$loop_weights)] <- ch$loop_weights
    d$loop_weights <- lw
  }
  if (!is.null(ch$choice_tasks)) {
    ct <- norm_choice_tasks(ch$choice_tasks)
    old <- d$choice_tasks
    d$choice_tasks <- if (is.null(old)) ct else rbind(old[!old$question_id %in% ct$question_id, , drop = FALSE], ct)
  }
  d
}

default_alternatives <- function(spec, q) {
  rv <- review_with_status(spec, q)
  rv <- rv[rv$status != "changed", ]
  scored <- adjust_scores(score_burden(parse_qsf(q), scheme = spec$settings$scheme),
                          spec$settings$scheme, spec$declarations$choice_tasks,
                          spec$declarations$overrides)
  blocks <- resolve_live_blocks(q)
  cand <- suggest_choice_tasks(q)
  out <- list()
  add <- function(issue, label, changes) out[[length(out) + 1L]] <<- list(issue_id = issue, label = label, changes = changes)
  for (i in seq_len(nrow(rv))) {
    id <- rv$affected_ids[i]; iss <- rv$issue_id[i]
    if (rv$category[i] == "score") {
      p <- scored$gfs_points[match(id, scored$question_id)]
      if (is.na(p)) next
      if (p >= 1) add(iss, sprintf("%s scored %s points (inferred %s)", id, format(p - 1), format(p)), list(overrides = stats::setNames(p - 1, id)))
      add(iss, sprintf("%s scored %s points (inferred %s)", id, format(p + 1), format(p)), list(overrides = stats::setNames(p + 1, id)))
    } else if (rv$category[i] == "loop") {
      m <- blocks$loop_max[match(id, blocks$block_id)]
      if (is.na(m) || m < 2) next
      add(iss, sprintf("%s: fewer passes more likely (weights %s)", rv$label[i], paste(m:1, collapse = ", ")), list(loop_weights = stats::setNames(list(as.numeric(m:1)), id)))
      add(iss, sprintf("%s: more passes more likely (weights %s)", rv$label[i], paste(1:m, collapse = ", ")), list(loop_weights = stats::setNames(list(as.numeric(1:m)), id)))
    } else if (rv$category[i] == "choice_task") {
      na <- cand$n_attributes[match(id, cand$question_id)]
      if (is.na(na)) next
      add(iss, sprintf("%s declared a choice task: 2 alternatives, %d attributes", id, as.integer(na)),
          list(choice_tasks = data.frame(question_id = id, n_alternatives = 2L, n_attributes = as.integer(na))))
    }
  }
  out
}

#' @export
print.assumption_sensitivity <- function(x, ...) {
  cli::cli_h1("Assumption sensitivity")
  cli::cli_text(attr(x, "basis"))
  for (i in seq_len(nrow(x))) {
    cli::cli_text("{x$alternative[i]}: median {sprintf('%+.1f', x$median_change[i])} GfS+ points.")
  }
  if (attr(x, "n_skipped") > 0) cli::cli_text("{attr(x, 'n_skipped')} further alternative{?s} not calculated (max_alternatives).")
  invisible(x)
}
