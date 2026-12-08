#' Assumptions to review before trusting a burden figure
#'
#' Lists the scoring and routing assumptions a person should look at, one row
#' per issue: candidate stated-choice tasks, scores inferred from text cues
#' or not scored, loop repetition weights, stored fields that routing reads,
#' and logic the engine approximates or cannot evaluate. Ordinary questions
#' scored automatically are not listed.
#'
#' Each issue's `status` is `"changed"` when the specification declares
#' something for it (an override, a choice task, loop weights or a field
#' domain), otherwise the recorded [review_decision()] (`"accepted"` default
#' or `"deferred"`), otherwise `"unreviewed"`. Deferred and unreviewed issues
#' stay visible in results and exports.
#'
#' @param spec An [assessment_spec()].
#' @param source The survey (`.qsf` path or `qsf_raw`) the spec describes.
#' @return A tibble: `issue_id`, `category`, `affected_ids`, `label`
#'   (readable question or block text), `reason`, `current` (the value now
#'   used), `status`, `decision_note` and `spec_change`.
#' @examples
#' \donttest{
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' assumption_review(assessment_spec(qsf_path), qsf_path)
#' }
#' @export
assumption_review <- function(spec, source) {
  q <- as_survey_input(source)
  check_fingerprint(spec, q)
  review_with_status(spec, q)
}

# `cert`: a calculation_certainty() result for the same survey and settings,
# reused when the caller already has one.
review_with_status <- function(spec, q, cert = NULL) {
  issues <- review_issues_for(q, spec, cert)
  d <- spec$declarations
  changed <- rep(NA_character_, nrow(issues))
  for (i in seq_len(nrow(issues))) {
    id <- issues$affected_ids[i]
    changed[i] <- switch(issues$category[i],
      choice_task = if (id %in% d$choice_tasks$question_id) {
        r <- d$choice_tasks[d$choice_tasks$question_id == id, ]
        sprintf("Declared choice task: %d alternatives, %d attributes.", r$n_alternatives, r$n_attributes)
      } else NA_character_,
      score = if (id %in% names(d$overrides)) sprintf("Score overridden to %s points.", format(d$overrides[[id]])) else NA_character_,
      loop = if (id %in% names(d$loop_weights)) paste0("Loop weights: ", paste(format(d$loop_weights[[id]]), collapse = ", "), ".") else NA_character_,
      field = if (id %in% names(d$field_domains)) paste0("Field values: ", paste(d$field_domains[[id]], collapse = ", "), ".") else NA_character_,
      NA_character_)
  }
  rv <- spec$review
  dec <- if (is.null(rv)) rep(NA_character_, nrow(issues)) else rv$decision[match(issues$issue_id, rv$issue_id)]
  note <- if (is.null(rv)) rep(NA_character_, nrow(issues)) else rv$note[match(issues$issue_id, rv$issue_id)]
  issues$status <- ifelse(!is.na(changed), "changed",
                   ifelse(is.na(dec), "unreviewed",
                   ifelse(dec == "defer", "deferred", "accepted")))
  issues$decision_note <- note
  issues$spec_change <- changed
  issues
}

#' Record review decisions for assumption-review issues
#'
#' A decision keeps the documented default (`"accept_default"`) or postpones
#' the issue (`"defer"`). To change an assumption, change the specification
#' itself (`overrides`, `choice_tasks`, `loop_weights`, `field_domains`);
#' [assumption_review()] then reports the issue as changed.
#'
#' @param issue_id Issue ids from [assumption_review()].
#' @param decision `"accept_default"` or `"defer"`, recycled.
#' @param note Optional note, recycled.
#' @return A data frame for the `review` argument of [assessment_spec()].
#' @examples
#' review_decision("loop:BL6", "accept_default", "Equal weights are fine here")
#' @export
review_decision <- function(issue_id, decision = "accept_default", note = "") {
  norm_review(data.frame(issue_id = as.character(issue_id),
                         decision = as.character(decision),
                         note = as.character(note), stringsAsFactors = FALSE))
}

norm_review <- function(x) {
  if (is.null(x) || !NROW(x)) return(NULL)
  if (!is.data.frame(x) || !all(c("issue_id", "decision", "note") %in% names(x))) {
    cli::cli_abort("{.arg review} must come from {.fn review_decision}.")
  }
  x <- data.frame(issue_id = as.character(x$issue_id), decision = as.character(x$decision),
                  note = as.character(x$note), stringsAsFactors = FALSE)
  bad <- setdiff(x$decision, c("accept_default", "defer"))
  if (length(bad)) cli::cli_abort("Review decisions must be {.val accept_default} or {.val defer}, not {.val {bad}}.")
  if (anyDuplicated(x$issue_id)) cli::cli_abort("Each review issue can have one decision; repeated {.val {unique(x$issue_id[duplicated(x$issue_id)])}}.")
  x
}

#' The undecided issue list for a survey and specification.
#' @noRd
review_issues_for <- function(q, spec, cert = NULL) {
  s <- spec$settings; d <- spec$declarations
  scored <- adjust_scores(score_burden(parse_qsf(q), scheme = s$scheme), s$scheme,
                          d$choice_tasks, NULL)
  blocks <- resolve_live_blocks(q)
  qlabel <- function(id) {
    t <- scored$question_text[match(id, scored$question_id)]
    t <- gsub("<[^>]+>", "", t %||% "")
    ifelse(nchar(t) > 80, paste0(substr(t, 1, 77), "..."), t)
  }
  rows <- list()
  add <- function(id, cat, aff, label, reason, current) {
    rows[[length(rows) + 1L]] <<- list(issue_id = id, category = cat, affected_ids = aff,
                                       label = label, reason = reason, current = current)
  }
  cand <- suggest_choice_tasks(q)
  for (i in seq_len(nrow(cand))) {
    id <- cand$question_id[i]
    add(paste0("choice_task:", id), "choice_task", id, qlabel(id),
        paste0("Looks like a stated-choice task (", cand$evidence[i], "); a QSF does not mark choice tasks."),
        "Not declared: scored by its question type.")
  }
  inf <- scored[scored$score_flag %in% c("inferred", "unknown"), ]
  for (i in seq_len(nrow(inf))) {
    id <- inf$question_id[i]
    add(paste0("score:", id), "score", id, qlabel(id),
        if (inf$score_flag[i] == "unknown") "Not scored: the question type is not covered by the scheme." else
          "Score inferred from text cues rather than read directly from the question type.",
        sprintf("%s points (%s)", format(inf$gfs_points[i]), inf$score_basis[i]))
  }
  for (i in which(!is.na(blocks$loop_max) & blocks$in_loop)) {
    add(paste0("loop:", blocks$block_id[i]), "loop", blocks$block_id[i], blocks$block_name[i],
        "Loop repetitions are modelled; the survey file does not say how often each count occurs.",
        sprintf("1 to %d repetitions, equally weighted.", blocks$loop_max[i]))
  }
  for (i in which(is.na(blocks$loop_max) & blocks$in_loop)) {
    add(paste0("unsupported:loop:", blocks$block_id[i]), "unsupported", blocks$block_id[i],
        blocks$block_name[i], "Loop maximum cannot be read from the survey file.",
        "Treated as one pass.")
  }
  ctx <- traversal_context(q, scored, blocks, list(), s$respect_force_response)
  vars <- union(flow_condition_vars(q), display_condition_vars(ctx))
  fvars <- flow_condition_vars(q)
  for (v in sort(vars[startsWith(vars, "@") & !startsWith(vars, "@?") & !startsWith(vars, "@@")])) {
    f <- substring(v, 2L)
    if (v %in% fvars) {
      add(paste0("field:", f), "field", f, f,
          "A stored field read by branch conditions; its values come from outside the questionnaire. Declaring its possible values removes impossible routes.",
          "Every outcome of each branch condition on it is possible.")
    } else {
      add(paste0("field:", f), "field_display", f, f,
          "A stored field read only by display conditions. Declared field values apply to branch conditions only; fix its value in a named scenario instead.",
          "Every outcome of each display condition on it is possible.")
    }
  }
  for (v in sort(vars[startsWith(vars, "@?")])) {
    f <- substring(v, 3L)
    add(paste0("unsupported:field:", f), "unsupported", f, f,
        "A stored-field comparison the engine cannot evaluate exactly.",
        "Both outcomes of the condition are treated as possible.")
  }
  if (is.null(cert)) cert <- calculation_certainty(q, scheme = s$scheme, max_paths = s$max_paths,
                                max_condition_states = s$max_condition_states,
                                overrides = d$overrides, choice_tasks = d$choice_tasks,
                                field_domains = d$field_domains, loop_weights = d$loop_weights,
                                respect_force_response = s$respect_force_response)
  for (id in cert$display_logic$approx_questions) {
    add(paste0("approx:", id), "unsupported", id, qlabel(id),
        "Display logic too large to enumerate in full; the primary-gate approximation is used.",
        sprintf("Approximated (limit %d condition states).", s$max_condition_states))
  }
  for (i in which(cert$branches$trigger == "(unparsed)")) {
    fid <- cert$branches$flow_id[i]
    add(paste0("unsupported:branch:", fid), "unsupported", fid, fid,
        "A branch condition the engine cannot read.", "Both outcomes are treated as possible.")
  }
  rn <- cert$randomisers
  for (i in which(!rn$enumerated)) {
    add(paste0("unsupported:randomiser:", rn$flow_id[i]), "unsupported", rn$flow_id[i], rn$flow_id[i],
        "The number of elements a randomiser shows cannot be read.", "Every element is treated as shown.")
  }
  if (!length(rows)) {
    return(tibble::tibble(issue_id = character(0), category = character(0),
                          affected_ids = character(0), label = character(0),
                          reason = character(0), current = character(0)))
  }
  tibble::as_tibble(do.call(rbind.data.frame, c(rows, stringsAsFactors = FALSE)))
}
