# Review agenda: deterministic, supported by its source tables.
ag_assess <- function(q, ...) suppressMessages(run_assessment(assessment_spec(q, ...), q, quiet = TRUE))

test_that("assessment agenda is deterministic and backed by its tables", {
  a <- ag_assess(demo_qsf(), scenarios = list(
    burden_scenario("No car", answers = list(QID6 = "1")),
    burden_scenario("Any")))
  g <- review_agenda(a)
  expect_s3_class(g, "review_agenda")
  expect_identical(review_agenda(a), g)
  expect_false(is.unsorted(g$priority))
  expect_false(any(duplicated(g$finding_id)))
  # block findings equal the report's inventory contributions
  for (id in sub("^B-", "", g$finding_id[g$category == "block"])) {
    expect_equal(g$magnitude[g$finding_id == paste0("B-", id)],
                 a$report$blocks$gfs_points[a$report$blocks$block_id == id])
  }
  # loop bound = points per pass x maximum passes
  it <- a$report$items
  expect_equal(g$magnitude[g$finding_id == "L-BL6"], sum(it$gfs_points[it$block_id == "BL6"]) * 5)
  expect_equal(g$magnitude[g$finding_id == "A-open-score"], 7)
  expect_true(any(g$category == "scenario"))
  # never recommends deletion or predicts dropout
  txt <- tolower(paste(g$title, g$explanation))
  expect_false(any(grepl("unnecessary|delete|remove this|dropout|drop-out|savings", txt)))
})

test_that("a failed scenario is a priority-1 finding, not a silent gap", {
  q <- aw_fixture()
  spec <- assessment_spec(q, scenarios = list(burden_scenario("ok", answers = list(QID1 = "1"))))
  # make the scenario fail at run time by fixing an incompatible loop on a copy
  spec$scenarios[[1]]$loops <- list(BL_none = 1L)
  a <- suppressMessages(run_assessment(spec, q, quiet = TRUE))
  expect_identical(a$scenarios$ok$status, "failed")
  g <- review_agenda(a)
  expect_identical(g$priority[g$finding_id == "S-failed-ok"], 1L)
})

test_that("comparison agenda: none for identical versions, edits for known edits", {
  a <- ag_assess(demo_qsf())
  expect_equal(nrow(review_agenda(compare_assessments(a, a))), 0)
  orig <- lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2), fg_mc("QID2", 2)))))
  rev <- lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2), fg_mc("QID3", 4)))))
  g <- review_agenda(compare_assessments(ag_assess(orig), ag_assess(rev)))
  expect_true(all(c("C-added", "C-removed") %in% g$finding_id))
  expect_identical(g$affected_ids[g$finding_id == "C-added"], "QID3")
})

test_that("route findings come from the report's route medians", {
  a <- ag_assess(demo_qsf())
  g <- review_agenda(a)
  rt <- g[g$category == "route", ]
  expect_true(nrow(rt) >= 1)
  p <- a$report$paths
  p <- p[p$status == "complete", ]
  top <- p$path_id[which.max(p$burden_median)]
  expect_identical(rt$finding_id[1], paste0("R-", top))
  expect_equal(rt$magnitude[1], max(p$burden_median))
  expect_match(rt$explanation[1], "lowest-burden complete route")
  # single complete route: nothing to contrast, no route finding
  one <- ag_assess(lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2))))))
  expect_false(any(review_agenda(one)$category == "route"))
})
