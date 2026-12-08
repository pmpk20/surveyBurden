# Comparing two questionnaire versions.
cmp_assess <- function(q, ...) suppressMessages(run_assessment(assessment_spec(q, ...), q, quiet = TRUE))

cmp_versions <- function() {
  orig <- lp_qsf(list(
    list(id = "BL_A", qs = list(fg_mc("QID1", 2), fg_mc("QID2", 2), fg_mc("QID3", 3))),
    list(id = "BL_B", qs = list(fg_mc("QID5", 2)))))
  q1 <- fg_mc("QID1", 2); q1$QuestionText <- "Question QID1, reworded"
  q3 <- fg_mc("QID3", 3, fg_logic(lp_sel("QID1", 1)))      # now conditional
  q5 <- fg_mc("QID5", 9)                                    # structure change
  rev <- lp_qsf(list(
    list(id = "BL_A", qs = list(q1, q3, fg_mc("QID4", 3))),  # QID2 removed, QID4 added
    list(id = "BL_B", qs = list(q5))))
  list(orig = orig, rev = rev)
}

test_that("an identical survey has zero differences and every item unchanged", {
  a <- cmp_assess(demo_qsf())
  x <- compare_assessments(a, a)
  expect_s3_class(x, "burden_comparison")
  expect_true(all(x$burden$difference == 0))
  expect_true(all(x$items$change == "unchanged"))
  expect_true(all(x$blocks$difference == 0))
  expect_true(all(x$routing$difference == 0))
  expect_equal(nrow(x$settings), 0)
})

test_that("known edits are classified and inventory changes add up", {
  v <- cmp_versions()
  a <- cmp_assess(v$orig); b <- cmp_assess(v$rev)
  x <- compare_assessments(a, b)
  ch <- stats::setNames(x$items$change, ifelse(is.na(x$items$original_id), x$items$revised_id, x$items$original_id))
  expect_identical(ch[["QID2"]], "removed")
  expect_identical(ch[["QID4"]], "added")
  expect_identical(ch[["QID1"]], "changed")
  expect_true(x$items$wording_changed[x$items$original_id %in% "QID1"])
  expect_true(x$items$display_logic_changed[x$items$original_id %in% "QID3"])
  expect_true(x$items$structure_changed[x$items$original_id %in% "QID5"])
  # block inventory difference = sum of item point differences in that block
  pa <- a$report$items; pb <- b$report$items
  expect_equal(x$blocks$difference[x$blocks$block_id == "BL_A"],
               sum(pb$gfs_points[pb$block_id == "BL_A"]) - sum(pa$gfs_points[pa$block_id == "BL_A"]))
  expect_equal(sum(x$items$point_difference, na.rm = TRUE) +
                 sum(x$items$points_revised[x$items$change == "added"]) -
                 sum(x$items$points_original[x$items$change == "removed"]),
               sum(pb$gfs_points) - sum(pa$gfs_points))
  r <- stats::setNames(x$routing$difference, x$routing$measure)
  expect_equal(r[["conditional_items"]], 1)
})

test_that("swapping baseline and revision negates signed differences", {
  v <- cmp_versions()
  a <- cmp_assess(v$orig); b <- cmp_assess(v$rev)
  ab <- compare_assessments(a, b); ba <- compare_assessments(b, a)
  expect_equal(ba$burden$difference, -ab$burden$difference)
  expect_equal(ba$blocks$difference[order(ba$blocks$block_id)],
               -ab$blocks$difference[order(ab$blocks$block_id)])
  expect_equal(ba$routing$difference, -ab$routing$difference)
  expect_setequal(ba$items$original_id[ba$items$change == "removed"], "QID4")
})

test_that("zero baselines give undefined percentages, not Inf", {
  q0 <- lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2)))))
  a <- cmp_assess(q0, overrides = c(QID1 = 0)); b <- cmp_assess(q0)
  x <- compare_assessments(a, b)
  expect_true(all(is.na(x$burden$pct_difference)))
  expect_true(all(x$burden$pct_note == "undefined: zero baseline"))
  # different settings are reported beside the result
  expect_true("overrides" %in% x$settings$setting)
})

test_that("reused ids with different content are flagged, text never confirms a match", {
  orig <- lp_qsf(list(list(id = "BL_A", qs = list(fg_mc("QID1", 2), fg_mc("QID2", 2)))))
  q1 <- list(QuestionID = "QID1", QuestionType = "TE", Selector = "SL",
             QuestionText = "Completely different open text", DataExportTag = "QID1",
             QuestionDescription = "QID1")
  q9 <- fg_mc("QID9", 2); q9$QuestionText <- "Question QID2"   # same text as old QID2
  rev <- lp_qsf(list(list(id = "BL_A", qs = list(q1, q9))))
  a <- cmp_assess(orig); b <- cmp_assess(rev)
  x <- compare_assessments(a, b)
  expect_true(x$items$questionable[x$items$original_id %in% "QID1"])
  # QID2 -> QID9 is suggested by text but stays unmatched
  expect_identical(x$items$change[x$items$original_id %in% "QID2"], "removed")
  expect_identical(x$items$suggested_match[x$items$original_id %in% "QID2"], "QID9")
  # an explicit mapping confirms it
  m <- compare_assessments(a, b, mapping = data.frame(original_id = "QID2", revised_id = "QID9"))
  row <- m$items[m$items$original_id %in% "QID2", ]
  expect_identical(row$revised_id, "QID9")
  expect_identical(row$match_basis, "user mapping")
  expect_error(compare_assessments(a, b, mapping = data.frame(original_id = "QID7", revised_id = "QID9")),
               "QID7")
})
