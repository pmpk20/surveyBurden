# Run from the source root with Rscript --vanilla benchmarks/speed.R.
# Optional: SURVEYBURDEN_BENCH_QSF and SURVEYBURDEN_BENCH_STATES select a
# local survey and enumeration limit. No survey or response data is written.
# The default synthetic survey has twelve independent metadata-only branches.
options(cli.num_colors = 1, cli.unicode = FALSE)
pkgload::load_all('.', quiet = TRUE)
baseline_revision <- '995b04fbf1a4385dfa8dbdbcc304c5554471a23f'
ns <- asNamespace('surveyBurden')
baseline <- new.env(parent = ns)
for (file in c('parse_display_logic.R', 'resolve_live_blocks.R',
               'path_burden_profile.R', 'resolve_flow.R')) {
  code <- system2('git', c('show', paste0(baseline_revision, ':R/', file)), stdout = TRUE)
  if (!is.null(attr(code, 'status'))) stop('Cannot read baseline revision')
  eval(parse(text = code), baseline)
}
changed <- c('parse_display_logic', 'resolve_live_blocks', 'component_dist_exact',
             'loop_unit_dist', 'one_path_components', 'enumerate_paths')
candidate <- mget(changed, ns)
select_engine <- function(use_baseline) for (name in changed)
  assignInNamespace(name, if (use_baseline) baseline[[name]] else candidate[[name]],
                    ns = 'surveyBurden')
input <- Sys.getenv('SURVEYBURDEN_BENCH_QSF')
states <- as.numeric(Sys.getenv('SURVEYBURDEN_BENCH_STATES', '10000'))
q <- read_qsf(if (nzchar(input)) input else 'inst/extdata/demo_simple_linear.qsf')
if (!nzchar(input)) {
  idx <- which(vapply(q$SurveyElements, function(x) identical(x$Element, 'FL'), logical(1)))
  branches <- lapply(1:12, function(i) list(Type = 'Branch', FlowID = paste0('B', i),
    BranchLogic = list(Type = 'BooleanExpression', `0` = list(Type = 'If', `0` = list(
      LogicType = 'EmbeddedField', Operator = 'EqualTo', LeftOperand = paste0('flag', i),
      RightOperand = '1'))),
    Flow = list(list(Type = 'EmbeddedData', FlowID = paste0('E', i),
      EmbeddedData = list(list(Field = paste0('derived', i), Value = '1', Type = 'Custom'))))))
  q$SurveyElements[[idx]]$Payload$Flow <- c(branches, q$SurveyElements[[idx]]$Payload$Flow)
}
report <- function() suppressMessages(burden_report(q, quiet = TRUE,
                                                    max_condition_states = states))
select_engine(TRUE)
reference <- report()
select_engine(FALSE)
stopifnot(isTRUE(all.equal(reference, report(), tolerance = 0)))
results <- list()
for (round in 1:5) for (use_baseline in if (round %% 2) c(TRUE, FALSE) else c(FALSE, TRUE)) {
  select_engine(use_baseline)
  gc()
  tm <- system.time(value <- report())
  stopifnot(isTRUE(all.equal(reference, value, tolerance = 0)))
  row <- data.frame(round, baseline = use_baseline, elapsed = tm[['elapsed']],
                    cpu = tm[['user.self']] + tm[['sys.self']])
  results[[length(results) + 1L]] <- row
  print(row); flush.console()
}
select_engine(FALSE)
results <- do.call(rbind, results)
print(aggregate(cbind(elapsed, cpu) ~ baseline, results, median))
dir.create('misc/performance', recursive = TRUE, showWarnings = FALSE)
write.csv(results, 'misc/performance/reproducible-benchmark.csv', row.names = FALSE)
