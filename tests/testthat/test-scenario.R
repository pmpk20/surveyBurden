# Named respondent scenarios, checked against hand-worked burdens.
# aw_fixture(): QID1 (1 pt) always shown; QID2 (10 pts) shown if QID1 = 1;
# QID3 (20 pts) shown if QID1 = 2. Not forced, so QID1 can be unanswered.
sc_spec <- function(q, ...) assessment_spec(q, overrides = aw_scores, ...)
sc_run <- function(q, s, ...) suppressMessages(scenario_burden(q, s, sc_spec(q, ...)))

test_that("a fully fixed answer gives one deterministic burden", {
  q <- aw_fixture()
  r <- sc_run(q, burden_scenario("Picks 1", answers = list(QID1 = "1")))
  expect_identical(r$status, "ok")
  expect_equal(unique(r$burden$points), 11)
  r2 <- sc_run(q, burden_scenario("Picks 2", answers = list(QID1 = "2")))
  expect_equal(unique(r2$burden$points), 21)
})

test_that("unspecified triggers remain modelled possibilities", {
  q <- aw_fixture()
  r <- sc_run(q, burden_scenario("Open"))
  # states 1, 2 and unanswered, equally weighted: 11, 21, 1
  expect_equal(r$burden$points[r$burden$statistic == "min"], 1)
  expect_equal(r$burden$points[r$burden$statistic == "max"], 21)
  expect_equal(r$burden$points[r$burden$statistic == "median"], 11)
  expect_true("QID1" %in% r$unspecified)
})

test_that("explicit unanswered is a state, distinct from unspecified", {
  q <- aw_fixture()
  r <- sc_run(q, burden_scenario("Skips", answers = list(QID1 = "")))
  expect_equal(unique(r$burden$points), 1)
  expect_false("QID1" %in% r$unspecified)
  forced <- q
  forced$SurveyElements <- lapply(forced$SurveyElements, function(e) {
    if (identical(e$PrimaryAttribute, "QID1")) e$Payload <- lp_forced(e$Payload)
    e
  })
  expect_error(sc_run(forced, burden_scenario("Skips", answers = list(QID1 = ""))),
               "Forced-response")
})

test_that("renaming a scenario changes no numbers; same spec reproduces", {
  q <- aw_fixture()
  a <- sc_run(q, burden_scenario("A", answers = list(QID1 = "1")))
  b <- sc_run(q, burden_scenario("B", answers = list(QID1 = "1")))
  expect_identical(a$burden, b$burden)
  expect_identical(sc_run(q, burden_scenario("A", answers = list(QID1 = "1"))), a)
})

test_that("inputs are classified: routing, display, no effect", {
  q <- aw_fixture()
  r <- sc_run(q, burden_scenario("x", answers = list(QID1 = "1", QID2 = "2")))
  roles <- stats::setNames(r$inputs$role, r$inputs$input)
  expect_identical(roles[["QID1"]], "display")
  expect_identical(roles[["QID2"]], "no_effect")
  # QID2 is shown only when QID1 = 1: its answer is conditional on being shown
  expect_match(r$inputs$note[r$inputs$input == "QID2"], "changes no modelled burden")
})

test_that("invalid and contradictory inputs fail explicitly", {
  q <- aw_fixture()
  expect_error(sc_run(q, burden_scenario("x", answers = list(QID1 = "9"))), "Invalid choice")
  expect_error(sc_run(q, burden_scenario("x", answers = list(QID9 = "1"))), "QID9")
  expect_error(sc_run(q, burden_scenario("x", answers = list(QID1 = c("1", "2")))),
               "Invalid choice")
  expect_error(burden_scenario("x", answers = list(QID1 = "1", QID1 = "2")), "once")
  expect_error(burden_scenario(""), "name")
})

test_that("a scenario ending only in early exit is not reported as zero burden", {
  q <- aw_flow_fixture(end_early = TRUE)
  sc_run <- function(q, s) suppressMessages(scenario_burden(q, s,
    assessment_spec(q, overrides = c(QID1 = 1, QID2 = 10))))
  out <- sc_run(q, burden_scenario("Screened", answers = list(QID1 = "1")))
  expect_identical(out$status, "early_exit_only")
  expect_true(all(is.na(out$burden$points)))
  expect_equal(out$complete_share, 0)
  ok <- sc_run(q, burden_scenario("Continues", answers = list(QID1 = "2")))
  expect_identical(ok$status, "ok")
  expect_equal(ok$complete_share, 1)
  # QID1 = 2 skips the branch to the end and continues to BL_Yes, where QID2
  # (shown only if QID1 = 1) is hidden: burden is QID1 alone.
  expect_equal(unique(ok$burden$points), 1)
  # unspecified: the screen-out route keeps its structural share
  open <- sc_run(q, burden_scenario("Open"))
  expect_true(open$complete_share > 0 && open$complete_share < 1)
})

test_that("loop counts are bounded by the instrument and fixed exactly", {
  q <- lp_qsf(list(list(id = "BL_x", loop = 3L, qs = list(fg_mc("QID1", 2)))))
  spec <- assessment_spec(q, overrides = c(QID1 = 2))
  two <- suppressMessages(scenario_burden(q, burden_scenario("two", loops = list(BL_x = 2L)), spec))
  expect_equal(unique(two$burden$points), 4)
  expect_error(scenario_burden(q, burden_scenario("many", loops = list(BL_x = 4L)), spec),
               "1 to 3")
  expect_error(scenario_burden(q, burden_scenario("bad", loops = list(BL_nope = 1L)), spec),
               "BL_nope")
})

test_that("scenarios on the demo survey: nested hidden trigger and stored defaults", {
  spec <- assessment_spec(demo_qsf())
  # QID23 is shown only for some QID6 answers and itself gates QID22/QID24.
  r <- suppressMessages(scenario_burden(demo_qsf(),
         burden_scenario("No car", answers = list(QID6 = "1", QID23 = "1")), spec))
  expect_identical(r$status, "ok")
  expect_true(all(c("QID6", "QID23") %in% r$inputs$input))
  expect_true(all(is.finite(r$burden$points)))
})

test_that("scenarios and their results print", {
  expect_no_error(capture.output(print(burden_scenario("a", answers = list(QID1 = "1")))))
  expect_no_error(capture.output(print(burden_scenario("b"))))
  expect_no_error(capture.output(print(burden_scenario("c", fields = list(F = "x"), loops = list(BL = 2L)))))
})

test_that("'not fixed' lists only inputs on routes the scenario can take", {
  spec <- assessment_spec(demo_qsf())
  open <- suppressMessages(scenario_burden(demo_qsf(), burden_scenario("Open"), spec))
  expect_true("BL8" %in% open$unspecified)
  expect_true("QID23" %in% open$unspecified)
  # some answer to the work-branch trigger skips BL11 (QID22-24)
  trig <- c("QID2", "QID3", "QID6")
  runs <- unlist(lapply(trig, function(t) lapply(c("1", "2", "3"), function(v)
    tryCatch(suppressMessages(scenario_burden(demo_qsf(),
      burden_scenario("x", answers = stats::setNames(list(v), t)), spec)), error = function(e) NULL))),
    recursive = FALSE)
  runs <- Filter(function(x) !is.null(x) && x$status == "ok", runs)
  expect_true(any(vapply(runs, function(x) !"QID23" %in% x$unspecified, logical(1))))
})

test_that("the completing share is described as a model share of routes", {
  q <- aw_flow_fixture(end_early = TRUE)
  spec <- assessment_spec(q, overrides = c(QID1 = 1, QID2 = 10))
  open <- suppressMessages(scenario_burden(q, burden_scenario("Open"), spec))
  out <- paste(cli::cli_fmt(print(open)), collapse = " ")
  expect_match(out, "of modelled routes complete")
})
