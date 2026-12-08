grid_logic <- function(qid, choice = "1") {
  parse_display_logic(list(`0` = list(`0` = list(
    LogicType = "Question", QuestionID = qid, Operator = "Selected",
    ChoiceLocator = paste0("q://", qid, "/SelectableChoice/", choice)),
    Type = "If"), Type = "BooleanExpression"))
}

test_that("grid evaluation settles hidden triggers before their dependants", {
  parsed <- list(QID2 = grid_logic("QID1"), QID3 = grid_logic("QID2"))
  states <- list(QID1 = list("1", character(0)), QID2 = list("1", character(0)))
  grid <- expand.grid(lapply(states, seq_along), KEEP.OUT.ATTRS = FALSE)
  # QID2 earns two points only when QID1 selects 1. Its answer can then
  # show QID3 (five points); an answer assigned to hidden QID2 cannot.
  expect_identical(grid_burdens(states, lapply(grid, as.integer), 4L,
    c("QID2", "QID3"), "QID2", parsed, c(2, 5), c(QID1 = TRUE)),
    c(7, 0, 2, 0))
})

test_that("a predicate is evaluated only for the gate states it reads", {
  calls <- 0L
  p <- grid_logic("QID1")
  original <- p$predicate
  p$predicate <- function(...) { calls <<- calls + 1L; original(...) }
  states <- list(QID1 = list("1", "2", character(0)),
                 QID2 = list("1", "2", character(0)),
                 QID3 = list("1", "2", character(0)))
  grid <- expand.grid(lapply(states, seq_along), KEEP.OUT.ATTRS = FALSE)
  out <- grid_burdens(states, lapply(grid, as.integer), 27L, "QID4",
    character(0), list(QID4 = p), 5, logical(0))
  expect_identical(out, rep(c(5, 0, 0), 9))
  expect_identical(calls, 3L)
})

test_that("fixed loop positions and permissive gates retain scalar semantics", {
  p <- parse_display_logic(list(`0` = list(`0` = list(
    LogicType = "LoopAndMerge", Operator = "EqualTo",
    LeftOperand = "BL_loop,2", RightOperand = "lm://CurrentLoop"), Type = "If"),
    Type = "BooleanExpression"))
  expect_identical(grid_burdens(list(), list(), 1L, "QID1", character(0),
    list(QID1 = p), 3, logical(0), fixed = list('@@iter' = 2L)), 3)
  expect_identical(grid_burdens(list(), list(), 1L, "QID1", character(0),
    list(QID1 = p), 3, logical(0), fixed = list('@@iter' = 1L)), 0)
  expect_identical(grid_burdens(list(), list(), 1L, "QID1", character(0),
    list(QID1 = p), 3, logical(0), permissive = '@@iter'), 3)
})
