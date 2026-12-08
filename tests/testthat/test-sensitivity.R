# One-at-a-time sensitivity of burden to reviewable assumptions.

test_that("default alternatives come from open review issues and are recalculated", {
  spec <- assessment_spec(demo_qsf())
  s <- suppressMessages(assumption_sensitivity(spec, demo_qsf()))
  expect_s3_class(s, "assumption_sensitivity")
  base <- burden_report(demo_qsf(), quiet = TRUE, certainty = FALSE)$burden
  expect_true(all(s$median_base == base$points[base$statistic == "median"]))
  expect_true(all(c("loop:BL6", "loop:BL8") %in% s$issue_id))
  expect_true(any(startsWith(s$issue_id, "score:")))
  # each row equals an independent recalculation with that one change
  row <- s[s$issue_id == "loop:BL6", ][1, ]
  direct <- burden_report(demo_qsf(), quiet = TRUE, certainty = FALSE,
                          loop_weights = attr(s, "changes")[[row$alternative_id]]$loop_weights)$burden
  expect_equal(row$median_alternative, direct$points[direct$statistic == "median"])
  expect_equal(row$median_change, row$median_alternative - row$median_base)
  expect_identical(suppressMessages(assumption_sensitivity(spec, demo_qsf())), s)
})

test_that("the number of recalculations is bounded and the cap is reported", {
  spec <- assessment_spec(demo_qsf())
  s <- suppressMessages(assumption_sensitivity(spec, demo_qsf(), max_alternatives = 2))
  expect_equal(nrow(s), 2)
  expect_true(attr(s, "n_skipped") > 0)
})

test_that("custom alternatives are applied one at a time and validated", {
  spec <- assessment_spec(demo_qsf())
  alt <- list(list(issue_id = "score:QID1", label = "Intro scored 2 points",
                   changes = list(overrides = c(QID1 = 2))))
  s <- suppressMessages(assumption_sensitivity(spec, demo_qsf(), alternatives = alt))
  direct <- burden_report(demo_qsf(), quiet = TRUE, certainty = FALSE, overrides = c(QID1 = 2))$burden
  expect_equal(s$median_alternative, direct$points[direct$statistic == "median"])
  expect_error(assumption_sensitivity(spec, demo_qsf(), alternatives = list(list(
    issue_id = "score:QID1", label = "bad", changes = list(overrides = c(QID999 = 2))))), "QID999")
})

test_that("the agenda ranks assumptions only by recalculated effects", {
  spec <- assessment_spec(demo_qsf())
  a <- suppressMessages(run_assessment(spec, demo_qsf(), quiet = TRUE))
  s <- suppressMessages(assumption_sensitivity(spec, demo_qsf()))
  plain <- review_agenda(a)
  expect_false(any(startsWith(plain$finding_id, "A-sens-")))
  g <- review_agenda(a, sensitivity = s)
  sens <- g[startsWith(g$finding_id, "A-sens-"), ]
  moved <- unique(s$issue_id[s$median_change != 0])
  expect_setequal(sub("^A-sens-", "", sens$finding_id), moved)
  expect_false(is.unsorted(-abs(sens$magnitude)))
  # a sensitivity run for different inputs is refused
  other <- suppressMessages(assumption_sensitivity(assessment_spec(demo_qsf(), overrides = c(QID19 = 9)), demo_qsf(), max_alternatives = 1))
  expect_error(review_agenda(a, sensitivity = other), "different")
})
