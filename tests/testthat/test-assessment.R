# Serialisable assessment specification: round trip, validation, keys.

test_that("a default spec records source, engine and complete default settings", {
  spec <- assessment_spec(demo_qsf())
  expect_s3_class(spec, "burden_assessment_spec")
  expect_identical(spec$schema_version, 1L)
  expect_identical(spec$source$name, "demo_travel_survey.qsf")
  expect_match(spec$source$fingerprint, "^[0-9a-f]{32}$")
  expect_identical(spec$settings$scheme, gfs_scheme())
  expect_identical(spec$settings$max_paths, 10000L)
  expect_true(spec$settings$respect_force_response)
  expect_identical(spec$engine$package, "surveyBurden")
  # never an absolute path
  expect_false(grepl("[/\\\\]", spec$source$name))
})

test_that("fingerprint depends on survey content, not file location", {
  tmp <- withr::local_tempfile(fileext = ".qsf")
  file.copy(demo_qsf(), tmp)
  expect_identical(assessment_spec(tmp)$source$fingerprint,
                   assessment_spec(demo_qsf())$source$fingerprint)
  expect_identical(assessment_spec(read_qsf(tmp))$source$fingerprint,
                   assessment_spec(demo_qsf())$source$fingerprint)
  other <- system.file("extdata", "demo_simple_linear.qsf", package = "surveyBurden")
  expect_false(identical(assessment_spec(other)$source$fingerprint,
                         assessment_spec(demo_qsf())$source$fingerprint))
})

test_that("write/read round trip keeps every declaration and type", {
  sc <- burden_scenario("Car owner", answers = list(QID6 = "1"),
                        loops = list(BL6 = 2L), description = "Owns one car")
  spec <- assessment_spec(
    demo_qsf(),
    overrides = c(QID19 = 10),
    choice_tasks = data.frame(question_id = "QID21", n_alternatives = 3L,
                              n_attributes = 4L),
    field_domains = list(SP_05 = 0:5),
    loop_weights = list(BL6 = c(1, 1, 2, 1, 1)),
    scenarios = list(sc),
    sampler = list(method = "sample", n_draws = 500L, seed = 7L))
  path <- withr::local_tempfile(fileext = ".json")
  write_assessment_spec(spec, path)
  back <- read_assessment_spec(path)
  expect_identical(back, spec)
})

test_that("unsupported or invalid schemas fail with field-specific messages", {
  spec <- assessment_spec(demo_qsf())
  path <- withr::local_tempfile(fileext = ".json")
  write_assessment_spec(spec, path)
  x <- jsonlite::read_json(path)
  x$schema_version <- 99L
  jsonlite::write_json(x, path, auto_unbox = TRUE)
  expect_error(read_assessment_spec(path), "schema version 99")
  x$schema_version <- 1L
  x$settings$scheme$not_a_setting <- 1
  jsonlite::write_json(x, path, auto_unbox = TRUE)
  expect_error(read_assessment_spec(path), "not_a_setting")
  writeLines("not json", path)
  expect_error(read_assessment_spec(path), "not a valid assessment")
})

test_that("declarations are validated against the survey they describe", {
  expect_error(assessment_spec(demo_qsf(), overrides = c(QID999 = 2)), "QID999")
  expect_error(assessment_spec(demo_qsf(), loop_weights = list(BL6 = c(1, 1))),
               "loop_weights")
  expect_error(assessment_spec(demo_qsf(), scenarios = list(
    burden_scenario("a"), burden_scenario("a"))), "unique")
  # source mismatch is detected when an assessment is run on another survey
  spec <- assessment_spec(demo_qsf())
  other <- system.file("extdata", "demo_simple_linear.qsf", package = "surveyBurden")
  expect_error(run_assessment(spec, other, quiet = TRUE), "fingerprint")
})

test_that("assessment keys change with settings and ignore nothing that matters", {
  a <- assessment_spec(demo_qsf())
  b <- assessment_spec(demo_qsf(), overrides = c(QID19 = 10))
  expect_false(identical(assessment_key(a), assessment_key(b)))
  expect_identical(assessment_key(a), assessment_key(assessment_spec(demo_qsf())))
})

test_that("run_assessment equals a direct burden_report call with the same settings", {
  spec <- assessment_spec(demo_qsf(), overrides = c(QID19 = 10))
  a <- run_assessment(spec, demo_qsf(), quiet = TRUE)
  direct <- burden_report(demo_qsf(), overrides = c(QID19 = 10), quiet = TRUE)
  expect_identical(a$report$burden, direct$burden)
  expect_identical(a$report$items, direct$items)
  expect_identical(a$key, assessment_key(spec))
})

test_that("a supplied name labels the source; only its base name is kept", {
  spec <- assessment_spec(read_qsf(demo_qsf()), name = "C:/private/folder/my survey.qsf")
  expect_identical(spec$source$name, "my survey.qsf")
  expect_identical(spec$source$fingerprint, assessment_spec(demo_qsf())$source$fingerprint)
})

test_that("run_assessment can reuse a report computed for the same inputs", {
  base <- assessment_spec(demo_qsf(), overrides = c(QID19 = 10))
  a0 <- suppressMessages(run_assessment(base, demo_qsf(), quiet = TRUE))
  with_sc <- assessment_spec(demo_qsf(), overrides = c(QID19 = 10),
    scenarios = list(burden_scenario("No car", answers = list(QID6 = "1"))),
    review = review_decision("loop:BL6", "defer"))
  full <- suppressMessages(run_assessment(with_sc, demo_qsf(), quiet = TRUE))
  reused <- suppressMessages(run_assessment(with_sc, demo_qsf(), quiet = TRUE, reuse = a0))
  expect_identical(reused, full)
  # the report itself is exactly burden_report()'s: nothing is stamped on it
  expect_identical(a0$report, burden_report(demo_qsf(), quiet = TRUE, overrides = c(QID19 = 10)))
  # a report for different settings is refused, never silently reused
  other <- suppressMessages(run_assessment(assessment_spec(demo_qsf()), demo_qsf(), quiet = TRUE))
  expect_error(run_assessment(with_sc, demo_qsf(), quiet = TRUE, reuse = other), "different inputs")
  expect_error(run_assessment(with_sc, demo_qsf(), quiet = TRUE,
                              reuse = burden_report(demo_qsf(), quiet = TRUE)), "earlier")
})
