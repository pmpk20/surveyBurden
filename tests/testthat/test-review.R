# Assumption review: issues, statuses and decisions.

test_that("demo survey lists inferred scores and loops, not ordinary items", {
  spec <- assessment_spec(demo_qsf())
  r <- assumption_review(spec, demo_qsf())
  expect_setequal(r$issue_id[r$category == "loop"], c("loop:BL6", "loop:BL8"))
  expect_equal(sum(r$category == "score"), 7)  # 7 inferred scores on the demo
  expect_true(all(r$status == "unreviewed"))
  expect_true(all(nzchar(r$reason)) && all(nzchar(r$current)))
  expect_false(any(duplicated(r$issue_id)))
})

test_that("a declaration marks its issue changed; decisions mark accepted/deferred", {
  first_score <- assumption_review(assessment_spec(demo_qsf()), demo_qsf())
  sid <- first_score$affected_ids[first_score$category == "score"][1]
  spec <- assessment_spec(demo_qsf(),
    overrides = stats::setNames(5, sid),
    loop_weights = list(BL8 = c(1, 2, 1)),
    review = review_decision(c("loop:BL6", paste0("score:", first_score$affected_ids[first_score$category == "score"][2])),
                             c("accept_default", "defer"), c("fine", "ask Peter")))
  r <- assumption_review(spec, demo_qsf())
  st <- stats::setNames(r$status, r$issue_id)
  expect_identical(st[[paste0("score:", sid)]], "changed")
  expect_identical(st[["loop:BL8"]], "changed")
  expect_identical(st[["loop:BL6"]], "accepted")
  expect_identical(unname(st[r$status == "deferred"]), "deferred")
  expect_match(r$spec_change[r$issue_id == "loop:BL8"], "1, 2, 1")
  # decisions survive a round trip
  path <- withr::local_tempfile(fileext = ".json")
  write_assessment_spec(spec, path)
  expect_identical(read_assessment_spec(path), spec)
})

test_that("decisions for unknown issues or values are rejected", {
  expect_error(assessment_spec(demo_qsf(), review = review_decision("loop:BL99")), "unknown issue")
  expect_error(review_decision("loop:BL6", "delete"), "accept_default")
  expect_error(review_decision(c("loop:BL6", "loop:BL6")), "one decision")
})

test_that("stored fields: branch fields can be declared, display-only fields cannot", {
  q <- lp_qsf(list(list(id = "BL_A", qs = list(
    fg_mc("QID1", 2, fg_logic(fg_emb("Panel", "EqualTo", "1")))))))
  r <- assumption_review(assessment_spec(q), q)
  expect_identical(r$category[r$issue_id == "field:Panel"], "field_display")
  spec <- assessment_spec(q, field_domains = list(Panel = c("1", "2")))
  # the engine ignores a domain no branch reads, and the review must not claim a change
  expect_warning(r2 <- assumption_review(spec, q), "no branch tests")
  expect_identical(r2$status[r2$issue_id == "field:Panel"], "unreviewed")
})

test_that("run_assessment's review equals a standalone assumption_review", {
  spec <- assessment_spec(demo_qsf(), loop_weights = list(BL8 = c(1, 2, 1)),
                          review = review_decision("loop:BL6", "defer"))
  a <- suppressMessages(run_assessment(spec, demo_qsf(), quiet = TRUE))
  expect_identical(a$review, assumption_review(spec, demo_qsf()))
})
