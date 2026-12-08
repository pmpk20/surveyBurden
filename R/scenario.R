#' A named respondent scenario
#'
#' Describes a kind of respondent by the answers, stored-field values and loop
#' counts they are assumed to have, e.g. "car owner with two vehicles". A
#' scenario is a design calculation conditional on these assumptions, not a
#' forecast of how many respondents will be like this, how long they will
#' take or whether they will finish.
#'
#' Three states are distinguished:
#' \describe{
#'   \item{Fixed}{An input named here. A fixed answer applies only when its
#'     question is shown: it cannot make a hidden question appear. An answer
#'     to a question that no display or branch condition reads changes no
#'     modelled burden; [scenario_burden()] says so in its `inputs` table.}
#'   \item{Explicitly unanswered}{An answer of `""` (or `character(0)`): the
#'     question is shown and left blank. Not allowed for a forced-response
#'     question while forced response is respected.}
#'   \item{Unspecified}{Anything not named. Unspecified inputs keep the
#'     package's structural convention (every answer state equally weighted),
#'     so a partly specified scenario has a burden distribution, not one value.
#'     Unspecified is not the same as unanswered.}
#' }
#'
#' @param name A non-empty scenario name. Names are labels only: renaming a
#'   scenario changes no result.
#' @param answers Named list: question id to the raw choice id selected (for a
#'   multi-select question, every selected choice id). `""` means shown but
#'   unanswered.
#' @param fields Named list: stored (embedded-data) field, without `@`, to its
#'   single value.
#' @param loops Named list: Loop & Merge block id to a fixed iteration count
#'   between 1 and the block's maximum.
#' @param description Optional free text.
#' @return An object of class `burden_scenario`.
#' @examples
#' burden_scenario("No car", answers = list(QID6 = "1"),
#'                 description = "Household without a car")
#' @export
burden_scenario <- function(name, answers = list(), fields = list(), loops = list(),
                            description = "") {
  new_scenario(name, answers, fields, loops, description)
}

new_scenario <- function(name, answers, fields, loops, description) {
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(trimws(name))) {
    cli::cli_abort("A scenario needs a non-empty {.arg name}.")
  }
  chk <- function(x, arg) {
    if (is.null(x) || !length(x)) return(list())
    if (!is.list(x) || is.null(names(x)) || any(!nzchar(names(x)))) {
      cli::cli_abort("Scenario {.val {name}}: {.arg {arg}} must be a named list.")
    }
    if (anyDuplicated(names(x))) {
      cli::cli_abort("Scenario {.val {name}}: each entry in {.arg {arg}} can be fixed only once; repeated {.val {unique(names(x)[duplicated(names(x))])}}.")
    }
    x
  }
  answers <- lapply(chk(answers, "answers"), function(v) {
    v <- as.character(v)
    if (!length(v)) "" else v
  })
  fields <- lapply(chk(fields, "fields"), function(v) {
    if (length(v) != 1L) cli::cli_abort("Scenario {.val {name}}: each stored field takes exactly one value.")
    as.character(v)
  })
  loops <- lapply(chk(loops, "loops"), function(v) {
    if (!is.numeric(v) || length(v) != 1L || is.na(v) || v != floor(v)) {
      cli::cli_abort("Scenario {.val {name}}: each loop count must be one whole number.")
    }
    as.integer(v)
  })
  structure(list(name = name, description = as.character(description %||% ""),
                 answers = answers, fields = fields, loops = loops),
            class = "burden_scenario")
}

#' @export
print.burden_scenario <- function(x, ...) {
  cli::cli_text("{.strong Scenario} {.val {x$name}}{if (nzchar(x$description)) paste0(': ', x$description) else ''}")
  show <- function(l, prefix = "") vapply(names(l), function(k) {
    v <- l[[k]]; paste0(prefix, k, " = ", if (identical(v, "")) "(unanswered)" else paste(v, collapse = "+"))
  }, character(1), USE.NAMES = FALSE)
  b <- c(show(x$answers), show(x$fields, "@"), show(x$loops))
  if (length(b)) cli::cli_bullets(stats::setNames(b, rep("*", length(b)))) else
    cli::cli_text("Nothing fixed: every input is a modelled possibility.")
  invisible(x)
}

# Variables read by branch conditions in the survey flow.
flow_condition_vars <- function(q) {
  vars <- character(0)
  flow_walk(qsf_flow(q)[["Flow"]], function(node) {
    if (identical(node$Type, "Branch")) {
      vars <<- union(vars, parse_display_logic(node$BranchLogic)$vars)
    }
  })
  vars
}
display_condition_vars <- function(ctx) as.character(unique(unlist(lapply(ctx$parsed, `[[`, "vars"))))

#' Translate a scenario into answer weights and loop point masses; validate.
#' @noRd
scenario_inputs <- function(sc, q, ctx, blocks, field_domains = NULL) {
  qids <- names(sc$answers)
  unknown <- setdiff(qids, names(ctx$choices))
  if (length(unknown)) {
    cli::cli_abort("Scenario {.val {sc$name}} fixes {.val {unknown}}, which {?is not a/are not} choice question{?s} in this survey.")
  }
  aw <- c(
    stats::setNames(lapply(sc$answers, function(v) stats::setNames(1, paste(v, collapse = "+"))),
                    qids),
    if (length(sc$fields)) stats::setNames(lapply(sc$fields, function(v) stats::setNames(1, v)),
                                           paste0("@", names(sc$fields))))
  if (length(aw)) normalise_answer_weights(aw, q, ctx, field_domains)
  maxes <- stats::setNames(blocks$loop_max, blocks$block_id)
  maxes <- maxes[!is.na(maxes)]
  lw <- lapply(names(sc$loops), function(bid) {
    if (!bid %in% names(maxes)) {
      cli::cli_abort(c("Scenario {.val {sc$name}} fixes the loop count of {.val {bid}}, which is not a Loop & Merge block with a known maximum.",
                       i = "Loop blocks: {.val {names(maxes)}}."))
    }
    n <- sc$loops[[bid]]; m <- maxes[[bid]]
    if (n < 1L || n > m) {
      cli::cli_abort("Scenario {.val {sc$name}}: the loop count for {.val {bid}} must be a whole number from 1 to {m}; got {n}.")
    }
    replace(numeric(m), n, 1)
  })
  names(lw) <- names(sc$loops)
  list(answer_weights = if (length(aw)) aw else NULL, loop_weights = lw)
}

#' Burden of a named respondent scenario
#'
#' Fixes the scenario's answers, stored fields and loop counts and calculates
#' the burden of completing the survey with every other input left as a
#' modelled possibility (see [burden_scenario()]). Uses
#' [path_burden_traversals()] with `answer_weights` set to point masses, so
#' the same limits apply: weighted branch conditions must read earlier
#' unconditional questions or constant stored fields, and unsupported logic is
#' an error rather than a guess.
#'
#' Burden is conditional on completing the survey. `complete_share` is the
#' model share of routes that complete under the scenario (each route has
#' equal weight before the scenario is applied); it is a model weight, not a
#' predicted completion rate. A scenario whose every route ends early has
#' `status = "early_exit_only"` and no burden values: it is not zero burden.
#' A scenario no route can satisfy is an error.
#'
#' @param qsf A `.qsf` path or `qsf_raw` object.
#' @param scenario A [burden_scenario()].
#' @param spec An [assessment_spec()] for the same survey; its settings,
#'   declarations and sampler are used. `NULL` uses the defaults.
#' @return A list of class `scenario_burden`: `name`, `status` (`"ok"` or
#'   `"early_exit_only"`), `burden` (tibble of `statistic`, `points`,
#'   `minutes`), `complete_share`, `inputs` (tibble: `input`, `kind`, `value`,
#'   `role` -- `"routing"`, `"display"`, `"loop_count"` or `"no_effect"` --
#'   and `note`), `unspecified` (condition inputs left as modelled
#'   possibilities), `method`, `seed`, `n_draws` and `convention`.
#' @examples
#' \donttest{
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' scenario_burden(qsf_path, burden_scenario("No car", answers = list(QID6 = "1")))
#' }
#' @export
scenario_burden <- function(qsf, scenario, spec = NULL) {
  q <- as_survey_input(qsf)
  if (is.null(spec)) spec <- assessment_spec(q) else check_fingerprint(spec, q)
  if (!inherits(scenario, "burden_scenario")) {
    cli::cli_abort("{.arg scenario} must be a {.fn burden_scenario}.")
  }
  s <- spec$settings; d <- spec$declarations; smp <- spec$sampler
  scored <- adjust_scores(score_burden(parse_qsf(q), scheme = s$scheme), s$scheme,
                          d$choice_tasks, d$overrides)
  blocks <- resolve_live_blocks(q)
  ctx <- traversal_context(q, scored, blocks, list(), s$respect_force_response)
  inp <- scenario_inputs(scenario, q, ctx, blocks, d$field_domains)
  lw <- d$loop_weights %||% list()
  lw[names(inp$loop_weights)] <- inp$loop_weights
  if (!length(lw)) lw <- NULL

  # model share of completing routes under the scenario, screen-outs included
  paths <- resolve_paths(q, max_paths = s$max_paths, field_domains = d$field_domains)
  early <- paths$terminates_early
  if (is.null(inp$answer_weights)) {
    mass <- rep(1 / nrow(paths), nrow(paths)); idx <- seq_len(nrow(paths))
  } else {
    awn <- normalise_answer_weights(inp$answer_weights, q, ctx, d$field_domains)
    ctx$answer_payloads <- index_questions(q)
    comps <- answer_weight_routes(q, ctx, paths, seq_len(nrow(paths)), awn,
                                  d$field_domains, s$max_paths)
    mass <- vapply(comps, `[[`, numeric(1), "mass")
    idx <- vapply(comps, `[[`, integer(1), "path_index")
  }
  if (!length(mass) || sum(mass) <= 0) {
    cli::cli_abort(c("Scenario {.val {scenario$name}} is impossible: no route of this survey is consistent with its fixed inputs.",
                     i = "Check the fixed answers and stored fields against the survey's branch conditions."),
                   class = "surveyBurden_impossible_scenario")
  }
  complete_share <- sum(mass[!early[idx]]) / sum(mass)
  # blocks on the routes this scenario can take (completing routes, unless none)
  live <- mass > 0 & (if (complete_share > 0) !early[idx] else TRUE)
  route_blocks <- unique(unlist(paths$block_ids[idx[live]]))

  probs <- c(0, .1, .25, .5, .75, .9, 1)
  stat <- c("min", "p10", "p25", "median", "p75", "p90", "max")
  status <- "ok"; method <- NA_character_
  if (complete_share <= 0) {
    status <- "early_exit_only"
    pts <- rep(NA_real_, length(probs))
  } else {
    tr <- path_burden_traversals(q, method = smp$method, n_draws = smp$n_draws,
                                 seed = smp$seed, loop_weights = lw,
                                 scheme = s$scheme, max_paths = s$max_paths,
                                 overrides = d$overrides, choice_tasks = d$choice_tasks,
                                 field_domains = d$field_domains,
                                 respect_force_response = s$respect_force_response,
                                 output = "summary", probs = probs,
                                 answer_weights = inp$answer_weights)
    pts <- tr$totals$points
    method <- paste(unique(attr(tr, "method")$method), collapse = "+")
  }
  structure(list(
    name = scenario$name, status = status,
    burden = tibble::tibble(statistic = stat, points = pts,
                            minutes = pts / s$scheme$points_per_minute),
    complete_share = complete_share,
    inputs = scenario_roles(scenario, q, ctx, scored),
    unspecified = scenario_unspecified(scenario, q, ctx, blocks, scored, route_blocks),
    method = method, seed = smp$seed, n_draws = smp$n_draws,
    convention = paste(
      "Burden conditional on completing, with the scenario's inputs fixed and",
      "every other input a modelled possibility (equal weights). A design",
      "calculation under stated assumptions. It is not a forecast.")
  ), class = "scenario_burden")
}

scenario_roles <- function(sc, q, ctx, scored) {
  fv <- flow_condition_vars(q); dv <- display_condition_vars(ctx)
  dl <- stats::setNames(scored$has_display_logic, scored$question_id)
  role_of <- function(key) if (key %in% fv) "routing" else if (key %in% dv) "display" else "no_effect"
  rows <- list()
  for (k in names(sc$answers)) {
    role <- role_of(k)
    note <- switch(role,
      routing = "Sets which branch of the survey flow is taken.",
      display = "Sets which display conditions hold.",
      no_effect = "Answer changes no modelled burden: no display or branch condition reads it.")
    if (isTRUE(dl[[k]])) note <- paste(note, "Applies only where this question is shown; where it is hidden it is unanswered.")
    v <- sc$answers[[k]]
    rows[[length(rows) + 1L]] <- c(k, "answer", if (identical(v, "")) "(unanswered)" else paste(v, collapse = "+"), role, note)
  }
  for (k in names(sc$fields)) {
    role <- role_of(paste0("@", k))
    rows[[length(rows) + 1L]] <- c(paste0("@", k), "stored_field", sc$fields[[k]], role,
      if (role == "no_effect") "No condition reads this field." else "Stored-field value assumed for the whole survey.")
  }
  for (k in names(sc$loops)) {
    rows[[length(rows) + 1L]] <- c(k, "loop", as.character(sc$loops[[k]]), "loop_count",
      "Fixed iteration count, used whenever the loop runs.")
  }
  if (!length(rows)) return(tibble::tibble(input = character(0), kind = character(0),
    value = character(0), role = character(0), note = character(0)))
  m <- do.call(rbind, rows)
  tibble::tibble(input = m[, 1], kind = m[, 2], value = m[, 3], role = m[, 4], note = m[, 5])
}

# Condition inputs the scenario leaves open, limited to the routes it can
# take: a question or loop on no such route cannot affect its burden.
scenario_unspecified <- function(sc, q, ctx, blocks, scored, route_blocks) {
  vars <- union(flow_condition_vars(q), display_condition_vars(ctx))
  vars <- vars[!startsWith(vars, "@?") & !startsWith(vars, "@@")]
  qblock <- stats::setNames(scored$block_id, scored$question_id)
  on_route <- startsWith(vars, "@") | qblock[vars] %in% route_blocks
  fixed <- c(names(sc$answers), paste0("@", names(sc$fields)))
  loops <- blocks$block_id[!is.na(blocks$loop_max) & blocks$block_id %in% route_blocks]
  c(sort(setdiff(vars[on_route], fixed)), setdiff(loops, names(sc$loops)))
}

failed_scenario <- function(sc, message) {
  structure(list(name = sc$name, status = "failed", message = message,
                 burden = tibble::tibble(statistic = character(0), points = numeric(0),
                                         minutes = numeric(0)),
                 complete_share = NA_real_, inputs = NULL, unspecified = character(0)),
            class = "scenario_burden")
}

scenario_line <- function(s) {
  if (s$status == "failed") return(paste0(s$name, ": not calculated. ", s$message))
  if (s$status == "early_exit_only") {
    return(paste0(s$name, ": every route under this scenario ends early; no completion burden."))
  }
  b <- stats::setNames(s$burden$points, s$burden$statistic)
  sprintf("%s: median %s GfS+ points (range %s to %s), conditional on completing.",
          s$name, format(round(b[["median"]], 1)), format(round(b[["min"]], 1)),
          format(round(b[["max"]], 1)))
}

#' @export
print.scenario_burden <- function(x, ...) {
  cli::cli_text(scenario_line(x))
  if (!is.na(x$complete_share %||% NA_real_)) {
    cli::cli_text("{round(100 * x$complete_share)}% of modelled routes complete under this scenario. It is a model share of routes and does not predict how many respondents finish.")
  }
  if (length(x$unspecified)) {
    cli::cli_text("Not fixed, so modelled as possibilities where they apply: {.val {x$unspecified}}.")
  }
  invisible(x)
}

#' Inputs a named scenario can fix
#'
#' Lists the questions, stored fields and loops whose values change modelled
#' burden -- those read by a display or branch condition, and Loop & Merge
#' blocks with a known maximum -- with readable labels and raw ids, for
#' building scenarios without knowing internal ids. Answers to other questions
#' change no modelled burden and are not listed.
#'
#' @param source A `.qsf` path or `qsf_raw` object.
#' @param spec Optional [assessment_spec()] for the same survey (its
#'   `field_domains` supply stored-field values; forced-response handling
#'   follows its settings).
#' @return A tibble: `input` (question id, stored field or loop block id),
#'   `kind` (`"answer"`, `"stored_field"` or `"loop"`), `label`, `role`
#'   (`"routing"`, `"display"` or `"loop_count"`), `multiple` (multi-select),
#'   `forced` (forced response), `choices` (list of named character vectors:
#'   values are raw ids, names are display labels; `NULL` when values are
#'   free) and `max` (loop maximum).
#' @examples
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' scenario_choices(qsf_path)
#' @export
scenario_choices <- function(source, spec = NULL) {
  q <- as_survey_input(source)
  if (is.null(spec)) spec <- assessment_spec(q) else check_fingerprint(spec, q)
  s <- spec$settings
  scored <- score_burden(parse_qsf(q), scheme = s$scheme)
  blocks <- resolve_live_blocks(q)
  ctx <- traversal_context(q, scored, blocks, list(), s$respect_force_response)
  fv <- flow_condition_vars(q); dv <- display_condition_vars(ctx)
  vars <- union(fv, dv)
  payloads <- index_questions(q)
  qv <- intersect(scored$question_id, vars[vars %in% names(ctx$choices)])
  qv <- qv[ctx$stype[qv] %in% c("single_choice", "multi_choice")]
  lab <- function(id) {
    t <- trimws(gsub("\\s+", " ", gsub("<[^>]+>|&nbsp;", " ", scored$question_text[match(id, scored$question_id)])))
    ifelse(nchar(t) > 90, paste0(substr(t, 1, 87), "..."), t)
  }
  choice_labels <- function(id) {
    ids <- ctx$choices[[id]]
    ch <- payloads[[id]]$Choices %||% list()
    l <- vapply(ids, function(k) {
      d <- ch[[k]]$Display %||% k
      trimws(gsub("\\s+", " ", gsub("<[^>]+>|&nbsp;", " ", d)))
    }, character(1))
    stats::setNames(ids, l)
  }
  fields <- sort(vars[startsWith(vars, "@") & !startsWith(vars, "@?") & !startsWith(vars, "@@")])
  loops <- blocks[!is.na(blocks$loop_max) & blocks$in_loop, ]
  dom <- spec$declarations$field_domains
  tibble::tibble(
    input = c(qv, substring(fields, 2L), loops$block_id),
    kind = c(rep("answer", length(qv)), rep("stored_field", length(fields)), rep("loop", nrow(loops))),
    label = c(lab(qv), substring(fields, 2L), loops$block_name),
    role = c(ifelse(qv %in% fv, "routing", "display"), ifelse(fields %in% fv, "routing", "display"),
             rep("loop_count", nrow(loops))),
    multiple = c(ctx$stype[qv] == "multi_choice", rep(FALSE, length(fields) + nrow(loops))),
    forced = c(qv %in% ctx$forced, rep(FALSE, length(fields) + nrow(loops))),
    choices = c(lapply(qv, choice_labels),
                lapply(substring(fields, 2L), function(f) if (is.null(dom[[f]])) NULL else
                  stats::setNames(as.character(dom[[f]]), as.character(dom[[f]]))),
                rep(list(NULL), nrow(loops))),
    max = c(rep(NA_integer_, length(qv) + length(fields)), as.integer(loops$loop_max)))
}
