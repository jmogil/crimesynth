## tests/test_engine.R: engine regression tests
## Run from the repository root:  Rscript tests/test_engine.R
## Generates data for a range of specifications and seeds, runs every
## verification check (including extract integrity), and confirms that a
## repeated run is byte-identical.
source("public/generator/engine.R")

specs <- list(
  default = list(),
  quick_flat = list(layout = "flat", units = list("incident"), noncrime = list(enabled = FALSE),
                    fields = list(mo_text = FALSE, victim_relationship = FALSE)),
  extract_only = list(layout = "extract", size = list(n_incidents = 5000L, n_persons = 1200L, n_places = 800L)),
  property_only = list(offence = list(divisions = list("06", "07", "11"))),
  tiny = list(size = list(n_incidents = 300L, n_persons = 200L, n_places = 50L),
              time = list(start_year = 2020L, end_year = 2022L)),
  events = list(signals = list(trend = list(annual_pct_change = 5), seasonality = list(enabled = FALSE),
    policy_events = list(
      list(date = "2020-03-15", end_date = "2020-06-30", label = "Lockdown", effect = "level", level_pct = -40, divisions = list()),
      list(date = "2016-01-01", label = "New offence", effect = "slope", slope_pct = 10, divisions = list("02"))))),
  concentrated = list(offence = list(specialisation = "specialised", include_unsolved = FALSE),
    signals = list(offender_concentration = list(chronic_share = 0.06, offence_share = 0.6),
                   place_concentration = list(enabled = TRUE, top_pct_for_half = 2, disadvantage_effect = 0),
                   repeat_victimisation = list(level = "high"))),
  longitudinal = list(time = list(start_year = 2000L, end_year = 2024L),
    cohort = list(prevalence_change_pct = -4, onset_shift_per_decade = 1.5, female_share_change_per_decade = 3)),
  disparities = list(groups = list(enabled = TRUE, labels = list("Majority", "Minority 1", "Minority 2"),
                                   shares = list(0.85, 0.1, 0.05), offending_rr = list(1, 3, 1.5),
                                   victimisation_rr = list(1, 2, 1.3)),
                     overlap = list(enabled = TRUE, share = 0.15, youth_multiplier = 3)),
  vulnerability = list(signals = list(mo_signals = list(mental_health = 0.2, cognitive_disability = 0.1,
                       homelessness = 0.1, self_harm = 0.08, child_protection = 0.3)),
                       noncrime = list(enabled = TRUE, share = 0.4)),
  messy = list(geography = list(region = "london"),
    data_quality = list(missing_pct = 10, missing_mechanism = "MAR", duplicate_pct = 2,
                        date_error_pct = 5, id_fragmentation_pct = 10))
)

failures <- 0L
for (nm in names(specs)) for (sd in 1:3) {
  sp <- specs[[nm]]; sp$seed <- sd
  res <- tryCatch({
    o <- withCallingHandlers(cs_generate(sp), warning = function(w) stop("warning: ", conditionMessage(w)))
    ch <- cs_verify(o)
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
same <- identical(unname(m1), unname(m2)) && length(m1) > 20
cat("Repeat run identical:", same, sprintf("(%d files)", length(m1)), "\n")
if (!same) failures <- failures + 1L

if (failures > 0L) { cat(failures, "problem(s)\n"); quit(status = 1) } else cat("All engine tests passed\n")
