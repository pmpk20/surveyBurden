#' Assessment specification: one record of every input to a burden assessment
#'
#' An assessment specification records everything needed to reproduce a burden
#' assessment of one survey: which survey (by content fingerprint, never by
#' absolute path), the engine version, every scoring and routing setting
#' (defaults included), the user's declarations (choice tasks, score
#' overrides, stored-field domains, loop weights), named respondent scenarios
#' ([burden_scenario()]), sampler settings and assumption-review decisions.
#' It holds inputs only; [run_assessment()] calculates the results.
#'
#' Declarations are checked against the survey when the specification is
#' built, so an override for a question the survey does not have, or a loop
#' weight vector of the wrong length, is an error here rather than later.
#'
#' Specifications are plain data. [write_assessment_spec()] saves one as JSON
#' and [read_assessment_spec()] reads it back exactly; no R code is stored or
#' evaluated. Function-valued `loop_weights` and `field_rules` cannot be
#' serialised and are not accepted.
#'
#' @param source A path to a `.qsf` file or a `qsf_raw` object.
#' @param scheme A [gfs_scheme()] list.
#' @param overrides,choice_tasks,field_domains,loop_weights,respect_force_response,max_paths,max_condition_states
#'   As in [burden_report()]. `loop_weights` must be numeric vectors.
#' @param scenarios A list of [burden_scenario()] objects with unique names.
#' @param sampler A list with `method` (`"auto"`, `"exact"` or `"sample"`),
#'   `n_draws` and `seed`, used for scenario traversals.
#' @param review Assumption-review decisions, as returned by
#'   [review_decision()] (a data frame), or `NULL`.
#' @param name A label for the survey file, recorded in place of a path.
#'   Defaults to the file name of `source`, or the survey's name for a
#'   `qsf_raw` object. Only the base name is kept.
#'
#' @return An object of class `burden_assessment_spec`.
#' @examples
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' spec <- assessment_spec(qsf_path, overrides = c(QID19 = 10))
#' spec$source
#' @export
assessment_spec <- function(source, scheme = gfs_scheme(), overrides = NULL,
                            choice_tasks = NULL, field_domains = NULL,
                            loop_weights = NULL, respect_force_response = TRUE,
                            max_paths = 10000L, max_condition_states = 10000L,
                            scenarios = list(), sampler = list(),
                            review = NULL, name = NULL) {
  q <- as_survey_input(source)
  validate_condition_states(max_condition_states)
  spec <- structure(list(
    schema_version = ASSESSMENT_SCHEMA,
    source = list(kind = "qsf", name = if (is.null(name)) source_name(source) else basename(as.character(name)),
                  fingerprint = survey_fingerprint(q)),
    engine = engine_identity(),
    settings = list(
      scheme = check_scheme(scheme),
      max_paths = as_whole(max_paths, "max_paths"),
      max_condition_states = as_whole(max_condition_states, "max_condition_states"),
      respect_force_response = isTRUE(respect_force_response)),
    declarations = list(
      overrides = norm_overrides(overrides),
      choice_tasks = norm_choice_tasks(choice_tasks),
      field_domains = norm_field_domains(field_domains),
      loop_weights = norm_loop_weights(loop_weights)),
    scenarios = norm_scenarios(scenarios),
    sampler = norm_sampler(sampler),
    review = norm_review(review)
  ), class = "burden_assessment_spec")
  validate_spec_against(spec, q)
  spec
}

ASSESSMENT_SCHEMA <- 1L

#' @export
print.burden_assessment_spec <- function(x, ...) {
  d <- x$declarations
  cli::cli_text("{.strong Assessment specification} for {.file {x$source$name}} ",
                "(fingerprint {substr(x$source$fingerprint, 1, 8)}).")
  cli::cli_bullets(c(
    "*" = "Engine: {x$engine$package} {x$engine$version}{if (is.na(x$engine$revision)) ' (revision unknown)' else paste0(' @ ', substr(x$engine$revision, 1, 7))}.",
    "*" = "{length(d$overrides)} score override{?s}, {NROW(d$choice_tasks)} choice task{?s}, {length(d$field_domains)} field domain{?s}, {length(d$loop_weights)} loop weight declaration{?s}.",
    "*" = "{length(x$scenarios)} named scenario{?s}; {NROW(x$review)} review decision{?s}."))
  invisible(x)
}

# ---- inputs --------------------------------------------------------------

as_survey_input <- function(source) {
  if (inherits(source, "qsf_raw")) source else read_qsf(source)
}

source_name <- function(source) {
  if (inherits(source, "qsf_raw")) {
    nm <- source$SurveyEntry$SurveyName %||% "survey"
    return(paste0(nm, ".qsf"))
  }
  basename(source)
}

#' Content fingerprint of a survey: MD5 of its canonical JSON.
#' The same survey read from any location has the same fingerprint.
#' @noRd
survey_fingerprint <- function(q) {
  md5_string(jsonlite::toJSON(unclass(q), auto_unbox = TRUE, digits = NA,
                              null = "null", na = "null"))
}

md5_string <- function(x) {
  f <- tempfile()
  on.exit(unlink(f))
  writeBin(charToRaw(enc2utf8(paste(x, collapse = ""))), f)
  unname(tools::md5sum(f))
}

#' Package version and, when installed from a remote, its commit.
#' A version alone does not identify a development build, so `revision` is
#' `NA` when it is unknown.
#' @noRd
engine_identity <- function() {
  version <- as.character(getNamespaceVersion("surveyBurden"))
  desc <- tryCatch(suppressWarnings(utils::packageDescription("surveyBurden")),
                   error = function(e) NULL)
  rev <- if (is.list(desc)) desc$RemoteSha %||% desc$GithubSHA1 else NULL
  list(package = "surveyBurden", version = version,
       revision = if (is.null(rev)) NA_character_ else as.character(rev))
}

check_scheme <- function(scheme) {
  template <- gfs_scheme()
  if (!is.list(scheme)) cli::cli_abort("{.arg scheme} must be a {.fn gfs_scheme} list.")
  extra <- setdiff(names(scheme), names(template))
  if (length(extra)) cli::cli_abort("Unknown scheme setting{?s}: {.val {extra}}.")
  missing <- setdiff(names(template), names(scheme))
  if (length(missing)) cli::cli_abort("Missing scheme setting{?s}: {.val {missing}}.")
  out <- lapply(names(template), function(k) {
    v <- scheme[[k]]
    if (length(v) != 1L || is.na(v)) cli::cli_abort("Scheme setting {.val {k}} must be one non-missing value.")
    as_type(v, typeof(template[[k]]))
  })
  stats::setNames(out, names(template))
}

as_whole <- function(x, arg) {
  if (!is.numeric(x) || length(x) != 1L || is.na(x) || x < 1 || x != floor(x)) {
    cli::cli_abort("{.arg {arg}} must be one positive whole number.")
  }
  as.integer(x)
}

norm_overrides <- function(x) {
  if (is.null(x) || !length(x)) return(NULL)
  if (!is.numeric(x) || is.null(names(x)) || anyNA(x) || anyDuplicated(names(x))) {
    cli::cli_abort("{.arg overrides} must be a named numeric vector with one value per question id.")
  }
  stats::setNames(as.numeric(x), names(x))
}

norm_choice_tasks <- function(x) {
  if (is.null(x) || !NROW(x)) return(NULL)
  need <- c("question_id", "n_alternatives", "n_attributes")
  if (!is.data.frame(x) || !all(need %in% names(x))) {
    cli::cli_abort("{.arg choice_tasks} must be a data frame with columns {.val {need}}.")
  }
  data.frame(question_id = as.character(x$question_id),
             n_alternatives = as.integer(x$n_alternatives),
             n_attributes = as.integer(x$n_attributes),
             stringsAsFactors = FALSE)
}

norm_field_domains <- function(x) {
  if (is.null(x) || !length(x)) return(NULL)
  if (!is.list(x) || is.null(names(x)) || any(!nzchar(names(x))) ||
      any(!vapply(x, is.atomic, logical(1)))) {
    cli::cli_abort("{.arg field_domains} must be a named list of value vectors.")
  }
  x
}

norm_loop_weights <- function(x) {
  if (is.null(x) || !length(x)) return(NULL)
  if (any(vapply(x, is.function, logical(1)))) {
    cli::cli_abort("{.arg loop_weights} in an assessment specification must be numeric vectors; functions cannot be saved or reproduced.")
  }
  lapply(x, as.numeric)
}

norm_sampler <- function(x) {
  d <- list(method = "auto", n_draws = 10000L, seed = 1L)
  extra <- setdiff(names(x), names(d))
  if (length(extra)) cli::cli_abort("Unknown sampler setting{?s}: {.val {extra}}.")
  d[names(x)] <- x
  if (!d$method %in% c("auto", "exact", "sample")) {
    cli::cli_abort("Sampler {.field method} must be {.val auto}, {.val exact} or {.val sample}.")
  }
  d$n_draws <- as_whole(d$n_draws, "sampler$n_draws")
  if (!is.numeric(d$seed) || length(d$seed) != 1L || is.na(d$seed) || d$seed != floor(d$seed)) {
    cli::cli_abort("Sampler {.field seed} must be one whole number.")
  }
  d$seed <- as.integer(d$seed)
  d
}

norm_scenarios <- function(x) {
  if (inherits(x, "burden_scenario")) x <- list(x)
  if (!is.list(x) || !all(vapply(x, inherits, logical(1), "burden_scenario"))) {
    cli::cli_abort("{.arg scenarios} must be a list of {.fn burden_scenario} objects.")
  }
  nm <- vapply(x, `[[`, character(1), "name")
  if (anyDuplicated(nm)) cli::cli_abort("Scenario names must be unique; repeated: {.val {unique(nm[duplicated(nm)])}}.")
  unname(x)
}

validate_spec_against <- function(spec, q) {
  s <- spec$settings; d <- spec$declarations
  scored <- adjust_scores(score_burden(parse_qsf(q), scheme = s$scheme), s$scheme,
                          d$choice_tasks, d$overrides)
  blocks <- resolve_live_blocks(q)
  validate_loop_weights(d$loop_weights, blocks)
  if (length(spec$scenarios)) {
    ctx <- traversal_context(q, scored, blocks, list(), s$respect_force_response)
    for (sc in spec$scenarios) scenario_inputs(sc, q, ctx, blocks, d$field_domains)
  }
  if (!is.null(spec$review) && nrow(spec$review)) {
    known <- review_issues_for(q, spec)$issue_id
    bad <- setdiff(spec$review$issue_id, known)
    if (length(bad)) cli::cli_abort("Review decision{?s} for unknown issue{?s}: {.val {bad}}.")
  }
  invisible(TRUE)
}

#' Input key of an assessment specification
#'
#' An MD5 fingerprint of everything in a specification, including the survey
#' fingerprint, every setting, declarations, scenarios, review decisions and
#' the engine identity. Use it as a cache key or to check that a stored result
#' belongs to the current inputs: any change to the inputs changes the key.
#'
#' @param spec An [assessment_spec()].
#' @return A 32-character string.
#' @examples
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' assessment_key(assessment_spec(qsf_path))
#' @export
assessment_key <- function(spec) {
  md5_string(jsonlite::toJSON(spec_to_list(spec), auto_unbox = TRUE, digits = NA,
                              null = "null", na = "null"))
}

# Key of the inputs a burden report depends on: everything except scenarios,
# review decisions and sampler settings.
report_key <- function(spec) {
  x <- spec_to_list(spec)
  x$scenarios <- NULL; x$review <- NULL; x$sampler <- NULL
  md5_string(jsonlite::toJSON(x, auto_unbox = TRUE, digits = NA, null = "null", na = "null"))
}

# ---- serialisation -------------------------------------------------------

# typed vector encoding keeps integer/double/character and names exact
enc_vec <- function(x) {
  list(type = typeof(x), values = as.list(unname(x)),
       names = if (is.null(names(x))) NULL else as.list(names(x)))
}
dec_vec <- function(e, where) {
  if (!is.list(e) || is.null(e$type) || !e$type %in% c("integer", "double", "character", "logical")) {
    cli::cli_abort("Invalid typed value at {.field {where}}.")
  }
  v <- unlist(lapply(e$values, function(z) if (is.null(z)) NA else z))
  v <- if (is.null(v)) vector(e$type, 0L) else as_type(v, e$type)
  if (!is.null(e$names)) names(v) <- unlist(e$names)
  v
}
enc_named <- function(x) if (is.null(x)) NULL else lapply(x, enc_vec)
dec_named <- function(x, where) {
  if (is.null(x)) return(NULL)
  stats::setNames(lapply(names(x), function(k) dec_vec(x[[k]], paste0(where, "$", k))), names(x))
}

spec_to_list <- function(spec) {
  d <- spec$declarations
  list(
    schema_version = spec$schema_version,
    source = spec$source, engine = spec$engine,
    settings = list(scheme = spec$settings$scheme,
                    max_paths = spec$settings$max_paths,
                    max_condition_states = spec$settings$max_condition_states,
                    respect_force_response = spec$settings$respect_force_response),
    declarations = list(
      overrides = if (is.null(d$overrides)) NULL else enc_vec(d$overrides),
      choice_tasks = if (is.null(d$choice_tasks)) NULL else lapply(d$choice_tasks, enc_vec),
      field_domains = enc_named(d$field_domains),
      loop_weights = enc_named(d$loop_weights)),
    scenarios = lapply(spec$scenarios, function(s) list(
      name = s$name, description = s$description,
      answers = enc_named(s$answers), fields = enc_named(s$fields),
      loops = enc_named(s$loops))),
    sampler = spec$sampler,
    review = if (is.null(spec$review)) NULL else lapply(spec$review, enc_vec)
  )
}

#' @rdname assessment_spec
#' @param spec A `burden_assessment_spec`.
#' @param path File path for the JSON specification.
#' @export
write_assessment_spec <- function(spec, path) {
  if (!inherits(spec, "burden_assessment_spec")) {
    cli::cli_abort("{.arg spec} must be a {.cls burden_assessment_spec}.")
  }
  jsonlite::write_json(spec_to_list(spec), path, auto_unbox = TRUE, digits = NA,
                       null = "null", na = "null", pretty = TRUE)
  invisible(path)
}

#' @rdname assessment_spec
#' @export
read_assessment_spec <- function(path) {
  x <- tryCatch(jsonlite::read_json(path, simplifyVector = FALSE),
                error = function(e) cli::cli_abort("{.path {basename(path)}} is not a valid assessment specification (not JSON)."))
  spec_from_list(x)
}

spec_from_list <- function(x) {
  if (!is.list(x) || is.null(x$schema_version)) {
    cli::cli_abort("This is not a valid assessment specification: {.field schema_version} is missing.")
  }
  v <- x$schema_version
  if (!identical(as.integer(v), ASSESSMENT_SCHEMA)) {
    cli::cli_abort(c("Assessment specification schema version {v} is not supported.",
                     i = "This version of surveyBurden reads schema version {ASSESSMENT_SCHEMA}; a newer specification needs a newer package."))
  }
  for (f in c("source", "engine", "settings", "declarations", "sampler")) {
    if (!is.list(x[[f]])) cli::cli_abort("Assessment specification is missing {.field {f}}.")
  }
  st <- x$settings; d <- x$declarations
  ct <- if (is.null(d$choice_tasks)) NULL else {
    cols <- dec_named(d$choice_tasks, "declarations$choice_tasks")
    data.frame(cols, stringsAsFactors = FALSE)
  }
  scen <- lapply(x$scenarios %||% list(), function(s) {
    new_scenario(name = s$name %||% "", description = s$description %||% "",
                 answers = dec_named(s$answers, "scenario answers") %||% list(),
                 fields = dec_named(s$fields, "scenario fields") %||% list(),
                 loops = dec_named(s$loops, "scenario loops") %||% list())
  })
  review <- if (is.null(x$review)) NULL else
    data.frame(dec_named(x$review, "review"), stringsAsFactors = FALSE)
  structure(list(
    schema_version = ASSESSMENT_SCHEMA,
    source = list(kind = as.character(x$source$kind), name = as.character(x$source$name),
                  fingerprint = as.character(x$source$fingerprint)),
    engine = list(package = as.character(x$engine$package),
                  version = as.character(x$engine$version),
                  revision = if (is.null(x$engine$revision)) NA_character_ else as.character(x$engine$revision)),
    settings = list(
      scheme = check_scheme(st$scheme),
      max_paths = as_whole(st$max_paths, "max_paths"),
      max_condition_states = as_whole(st$max_condition_states, "max_condition_states"),
      respect_force_response = isTRUE(st$respect_force_response)),
    declarations = list(
      overrides = if (is.null(d$overrides)) NULL else dec_vec(d$overrides, "declarations$overrides"),
      choice_tasks = ct,
      field_domains = dec_named(d$field_domains, "declarations$field_domains"),
      loop_weights = dec_named(d$loop_weights, "declarations$loop_weights")),
    scenarios = norm_scenarios(scen),
    sampler = norm_sampler(x$sampler),
    review = norm_review(review)
  ), class = "burden_assessment_spec")
}

# ---- running -------------------------------------------------------------

#' Run an assessment specification
#'
#' Calculates the burden report and every named scenario for the survey a
#' specification describes. The survey must match the specification's
#' fingerprint: running a specification against a different survey is an
#' error rather than a silent mismatch.
#'
#' @param spec A [assessment_spec()].
#' @param source The survey: a `.qsf` path or `qsf_raw` object.
#' @param quiet Passed to [burden_report()].
#' @param reuse Optional earlier result of `run_assessment()` whose
#'   specification differed only in scenarios, review decisions or sampler
#'   settings. Its report is reused instead of recalculated, so editing a
#'   scenario does not repeat route enumeration. A result for any other inputs
#'   is refused.
#' @return An object of class `burden_assessment`: `spec`, `key` (an input
#'   fingerprint for caching and mismatch detection), `report` (a
#'   [burden_report()]), `scenarios` (a named list of [scenario_burden()]
#'   results; a scenario that cannot be calculated has `status = "failed"`
#'   and its error message) and `review` ([assumption_review()]).
#' @examples
#' \donttest{
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' spec <- assessment_spec(qsf_path, scenarios = list(
#'   burden_scenario("No car", answers = list(QID6 = "1"))))
#' a <- run_assessment(spec, qsf_path, quiet = TRUE)
#' a$scenarios[["No car"]]$burden
#' }
#' @export
run_assessment <- function(spec, source, quiet = FALSE, reuse = NULL) {
  if (!inherits(spec, "burden_assessment_spec")) {
    cli::cli_abort("{.arg spec} must be a {.cls burden_assessment_spec}.")
  }
  q <- as_survey_input(source)
  check_fingerprint(spec, q)
  s <- spec$settings; d <- spec$declarations
  if (!is.null(reuse)) {
    if (!inherits(reuse, "burden_assessment")) {
      cli::cli_abort("{.arg reuse} must be an earlier result of {.fn run_assessment}.")
    }
    if (!identical(report_key(reuse$spec), report_key(spec))) {
      cli::cli_abort("{.arg reuse} was calculated for different inputs; its report cannot be reused for this specification.")
    }
    report <- reuse$report
  } else report <- burden_report(q, scheme = s$scheme, max_paths = s$max_paths,
                          max_condition_states = s$max_condition_states,
                          overrides = d$overrides, choice_tasks = d$choice_tasks,
                          field_domains = d$field_domains, loop_weights = d$loop_weights,
                          respect_force_response = s$respect_force_response,
                          quiet = quiet)
  scen <- lapply(spec$scenarios, function(sc) tryCatch(
    scenario_burden(q, sc, spec),
    error = function(e) failed_scenario(sc, conditionMessage(e))))
  names(scen) <- vapply(spec$scenarios, `[[`, character(1), "name")
  structure(list(spec = spec, key = assessment_key(spec), report = report,
                 scenarios = scen, review = review_with_status(spec, q, report$certainty)),
            class = "burden_assessment")
}

check_fingerprint <- function(spec, q) {
  fp <- survey_fingerprint(q)
  if (!identical(fp, spec$source$fingerprint)) {
    cli::cli_abort(c("This survey does not match the specification's fingerprint.",
                     i = "Specification: {.file {spec$source$name}} ({substr(spec$source$fingerprint, 1, 8)}); supplied survey: {substr(fp, 1, 8)}.",
                     i = "Build a new specification for a changed survey; use {.fn compare_assessments} to compare versions."))
  }
  invisible(TRUE)
}

#' @export
print.burden_assessment <- function(x, ...) {
  print(x$spec)
  print(x$report)
  if (length(x$scenarios)) {
    cli::cli_h2("Named scenarios")
    for (s in x$scenarios) cli::cli_bullets(c("*" = scenario_line(s)))
  }
  invisible(x)
}

as_type <- function(v, type) {
  switch(type, integer = as.integer(v), double = as.numeric(v),
         character = as.character(v), logical = as.logical(v),
         cli::cli_abort("Unsupported value type {.val {type}}."))
}

#' Carry an assessment specification over to another version of the survey
#'
#' Builds a specification for `source` (for example a revised questionnaire)
#' with the same settings as `spec`. Each id-specific declaration (score
#' override, choice task, loop weights, field domain) and each named scenario
#' is checked against the new survey separately: those that do not apply
#' there are left out, never copied to a missing id, and listed in the
#' `dropped` attribute with the reason. Review decisions are not carried over.
#'
#' @param spec An [assessment_spec()].
#' @param source The other survey (`.qsf` path or `qsf_raw`).
#' @param name Optional file-name label, as in [assessment_spec()].
#' @return A `burden_assessment_spec` with attribute `dropped`: a tibble of
#'   `item` and `reason`.
#' @examples
#' qsf_path <- system.file("extdata", "demo_travel_survey.qsf",
#'                         package = "surveyBurden")
#' other <- system.file("extdata", "demo_simple_linear.qsf", package = "surveyBurden")
#' x <- transfer_spec(assessment_spec(qsf_path, overrides = c(QID19 = 10)), other)
#' attr(x, "dropped")
#' @export
transfer_spec <- function(spec, source, name = NULL) {
  q <- as_survey_input(source)
  s <- spec$settings; d <- spec$declarations
  nm <- name %||% (if (inherits(source, "qsf_raw")) NULL else source)
  dropped <- list()
  keep <- function(item, try_spec) {
    tryCatch(try_spec(), error = function(e) {
      dropped[[length(dropped) + 1L]] <<- c(item, gsub("\\s+", " ", conditionMessage(e)))
      NULL
    })
  }
  ov <- d$overrides
  for (k in names(ov)) if (is.null(keep(paste0("override ", k), function()
    assessment_spec(q, overrides = ov[k])))) ov <- ov[names(ov) != k]
  ct <- d$choice_tasks
  if (!is.null(ct)) {
    ok <- vapply(seq_len(nrow(ct)), function(i) !is.null(keep(paste0("choice task ", ct$question_id[i]),
      function() assessment_spec(q, choice_tasks = ct[i, , drop = FALSE]))), logical(1))
    ct <- if (any(ok)) ct[ok, , drop = FALSE] else NULL
    if (!is.null(ct)) rownames(ct) <- NULL
  }
  lw <- d$loop_weights
  for (k in names(lw)) if (is.null(keep(paste0("loop weights ", k), function()
    assessment_spec(q, loop_weights = lw[k])))) lw[[k]] <- NULL
  fd <- d$field_domains
  known_fields <- substring(Filter(function(v) startsWith(v, "@"), flow_condition_vars(q)), 2L)
  for (k in names(fd)) if (!k %in% known_fields) {
    dropped[[length(dropped) + 1L]] <- c(paste0("field values ", k), "No branch condition in this survey reads this field.")
    fd[[k]] <- NULL
  }
  sc <- Filter(function(x) !is.null(keep(paste0("scenario ", x$name), function()
    assessment_spec(q, scenarios = list(x), field_domains = if (length(fd)) fd else NULL))), spec$scenarios)
  out <- assessment_spec(q, scheme = s$scheme, overrides = if (length(ov)) ov else NULL,
                         choice_tasks = ct, field_domains = if (length(fd)) fd else NULL,
                         loop_weights = if (length(lw)) lw else NULL,
                         respect_force_response = s$respect_force_response,
                         max_paths = s$max_paths, max_condition_states = s$max_condition_states,
                         scenarios = sc, sampler = spec$sampler, name = nm)
  m <- if (length(dropped)) do.call(rbind, dropped) else matrix(character(0), 0, 2)
  attr(out, "dropped") <- tibble::tibble(item = m[, 1], reason = m[, 2])
  out
}
