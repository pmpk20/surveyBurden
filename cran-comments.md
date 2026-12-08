## Update submission (0.4.0)

This is an update of surveyBurden 0.3.1. It adds a practitioner workflow
(assessment specifications, named respondent scenarios, assumption review and
sensitivity, comparison of questionnaire versions, a review agenda), speeds up
route enumeration without changing results, and fixes two bugs (see NEWS.md).

## R CMD check results

0 errors | 0 warnings | 0 notes (local, Windows 11, R 4.5.0,
`--run-donttest`).

TO DO before submitting: replace this line with the win-builder and GitHub
Actions results for the exact release commit. They have not been run yet.

## Notes

* One example (`fetch_qsf()`) is wrapped in `\dontrun{}` because it needs a
  user's Qualtrics API credentials and network access. All other examples run.
* The Qualtrics API path is exercised only in tests that are skipped when
  `QUALTRICS_API_KEY` is not set, so no network access occurs during
  `R CMD check`.

## Reverse dependencies

There are currently no downstream dependencies for this package.
