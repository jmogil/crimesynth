## tests/test_engine.R: engine regression tests
## Run from the repository root:  Rscript tests/test_engine.R
## Generates data for a range of specifications and seeds, runs every
## verification check, and confirms that a repeated run is byte-identical.
source("public/generator/engine.R")

specs <- list(
  default = list(),
  property_only = list(offence = list(divisions = list("06", "07", "11"))),
  tiny = list(size = list(n_incidents = 300L, n_persons = 200L, n_places = 50L),
              time = list(start_year = 2020L, end_year = 2022L)),
  offender_only = list(units = list("offender"), fields = list(location = FALSE, mo_text = FALSE)),
  events = list(signals = list(trend = list(annual_pct_change = 5), seasonality = list(enabled = FALSE),
    policy_events = list(
      list(date = "2020-03-15", end_date = "2020-06-30", label = "Lockdown", effect = "level", level_pct = -40, divisions = list()),
      list(date = "2016-01-01", label = "New offence", effect = "slope", slope_pct = 10, divisions = list("02"))))),
  concentrated = list(offence = list(specialisation = "specialised", include_unsolved = FALSE),
    signals = list(offender_concentration = list(chronic_share = 0.06, offence_share = 0.6),
                   place_concentration = list(enabled = TRUE, top_pct_for_half = 2, disadvantage_effect = 0),
                   repeat_victimisation = list(level = "high"))),
  messy = list(geography = list(region = "london"),
    data_quality = list(missing_pct = 10, missing_mechanism = "MAR", duplicate_pct = 2,
                        date_error_pct = 5, id_fragmentation_pct = 10))
)

failures <- 0L
for (nm in names(specs)) for (sd in 1:3) {
  sp <- specs[[nm]]; sp$seed <- sd
  res <- tryCatch({
    o <- cs_generate(sp); ch <- cs_verify(o)
    bad <- ch[pass == FALSE, check]
    sprintf("%-14s seed %d: %2d checks, %d failed %s", nm, sd, nrow(ch), length(bad),
            if (length(bad)) paste0("[", paste(bad, collapse = "; "), "]") else "")
  }, error = function(e) { failures <<- failures + 1L; sprintf("%-14s seed %d: ERROR %s", nm, sd, conditionMessage(e)) })
  if (grepl("[1-9][0-9]* failed", res)) failures <- failures + 1L
  cat(res, "\n")
}

d1 <- tempfile(); d2 <- tempfile()
o <- cs_generate(list(seed = 7L)); m1 <- cs_write(o, cs_verify(o), d1)
o <- cs_generate(list(seed = 7L)); m2 <- cs_write(o, cs_verify(o), d2)
same <- identical(unname(m1[!grepl("run_info", names(m1))]), unname(m2[!grepl("run_info", names(m2))]))
cat("Repeat run identical:", same, "\n")
if (!same) failures <- failures + 1L

if (failures > 0L) { cat(failures, "problem(s)\n"); quit(status = 1) } else cat("All engine tests passed\n")
