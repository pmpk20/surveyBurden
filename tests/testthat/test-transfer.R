# Carrying settings to another version; listing scenario inputs.

test_that("declarations are re-validated per input, never copied to missing ids", {
  orig <- lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2), fg_mc("QID2", 2)))))
  rev <- lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2), fg_mc("QID3", 2)))))
  spec <- assessment_spec(orig, overrides = c(QID1 = 4, QID2 = 9),
    scenarios = list(burden_scenario("a", answers = list(QID2 = "1")),
                     burden_scenario("b", answers = list(QID1 = "2"))))
  x <- transfer_spec(spec, rev)
  expect_identical(x$declarations$overrides, c(QID1 = 4))
  expect_identical(vapply(x$scenarios, `[[`, "", "name"), "b")
  d <- attr(x, "dropped")
  expect_setequal(d$item, c("override QID2", "scenario a"))
  expect_true(all(nzchar(d$reason)))
  expect_identical(x$settings, spec$settings)
  expect_false(identical(x$source$fingerprint, spec$source$fingerprint))
})

test_that("scenario_choices lists condition inputs with readable labels and raw ids", {
  sc <- scenario_choices(demo_qsf())
  expect_true(all(c("QID6", "QID2", "BL6", "BL8") %in% sc$input))
  ch <- sc$choices[[match("QID6", sc$input)]]
  expect_true(all(ch %in% c("1", "2", "3", "4", "5", "6")))
  expect_false(any(names(ch) == ch))  # labels, not ids
  expect_identical(sc$max[sc$input == "BL6"], 5L)
  expect_true(sc$forced[sc$input == "QID2"])
  # a non-trigger question is not listed
  expect_false("QID26" %in% sc$input)
})

test_that("transfer_spec labels the new survey by the supplied name", {
  other <- system.file("extdata", "demo_simple_linear.qsf", package = "surveyBurden")
  x <- transfer_spec(assessment_spec(demo_qsf()), read_qsf(other), name = "revised.qsf")
  expect_identical(x$source$name, "revised.qsf")
})
