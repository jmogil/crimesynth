## =====================================================================
##  crimesynth base engine: synthetic police-recorded crime data
##  Engine version: 0.2.0
##  Requires R >= 4.1 and data.table (no other packages).
##
##  All randomness flows from spec$seed through cs_set_seed(), which fixes
##  the RNG kinds explicitly so results do not depend on session defaults.
##  Parameters marked "illustrative" are plausible placeholders, not
##  empirical estimates: set them for your jurisdiction before treating the
##  data as realistic. Nothing here is specific to any one jurisdiction.
##
##  Output: out$flat (analysis-ready tables), out$extract (relational
##  police-extract tables: Occurrence, OffenceType, ModusOperandi, Person,
##  Address, PersonRelationship + link tables) and out$truth (ground truth).
## =====================================================================

suppressPackageStartupMessages(library(data.table))
CS_ENGINE_VERSION <- "0.3.0"

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

cs_set_seed <- function(seed) {
  RNGkind(kind = "Mersenne-Twister", normal.kind = "Inversion",
          sample.kind = "Rejection")
  set.seed(as.integer(seed))
}

## ---------------------------------------------------------------------
## Defaults (any element of `spec` overrides these via cs_merge)
## ---------------------------------------------------------------------
cs_defaults <- function() list(
  seed   = 20261202L,
  layout = "both",                  # flat | extract | both
  units  = list("incident", "offender", "victim", "place", "population"),   # flat layout tables
  size   = list(n_incidents = 20000L, n_persons = 4000L, n_places = 2000L),
  time   = list(start_year = 2010L, end_year = 2024L),
  offence = list(
    divisions = NULL,               # offence group codes "01".."17"; NULL = all
    weights   = NULL,               # named list, e.g. list(`02` = 14); illustrative defaults below
    specialisation = "moderate",    # versatile | moderate | specialised
    include_unsolved = TRUE,
    multi_offence_share = 0.15),    # share of crime occurrences with a second offence (illustrative)
  fields = list(
    offence_type = TRUE, victim_relationship = TRUE, offender_demographics = TRUE,
    victim_demographics = TRUE, location = TRUE, time_of_day = TRUE,
    mo_text = TRUE, outcome = TRUE, weapons = TRUE),
  noncrime = list(enabled = TRUE, share = 0.25, annual_pct_change = 0),   # illustrative
  demographics = list(min_age = 10L, male_share = 0.75),                  # illustrative
  population = list(size = 1000000L, annual_growth_pct = 1),              # synthetic denominators
  cohort = list(prevalence_change_pct = 0,           # % change in offending per later birth year
                onset_shift_per_decade = 0,          # years later onset per decade of birth
                female_share_change_per_decade = 0), # percentage points per decade of birth
  groups = list(enabled = FALSE,
                labels = list("Group A", "Group B", "Group C"),
                shares = list(0.80, 0.15, 0.05),
                offending_rr = list(1, 1, 1),        # recorded offending rate ratio vs first group
                victimisation_rr = list(1, 1, 1)),
  overlap = list(enabled = TRUE, share = 0.10, youth_multiplier = 2.5, youth_age = 18L),  # illustrative
  co_offending = list(share = 0.10, youth_multiplier = 2),                               # illustrative
  geography = list(region = "generic", bbox = NULL, n_areas_side = 10L),
  signals = list(
    trend       = list(annual_pct_change = -2),
    seasonality = list(enabled = TRUE, amplitude = 0.12, peak_month = 1L),
    weekly      = list(enabled = TRUE, weekend_uplift = 0.30),
    policy_events = list(),
    # Wolfgang, Figlio & Sellin (1972): 18% of offenders -> 52% of offences
    offender_concentration = list(chronic_share = 0.18, offence_share = 0.52),
    # Weisburd (2015): 50% of crime at 2.1-6% of street segments
    place_concentration = list(enabled = TRUE, top_pct_for_half = 4, disadvantage_effect = 0.3),
    repeat_victimisation = list(level = "moderate", ipv_same_partner = 0.85),
    near_repeat = list(enabled = TRUE, share = 0.10, max_days = 14L, max_metres = 400),
    mo_signals  = list(mental_health = 0.08, alcohol_drugs = 0.15, cognitive_disability = 0.03,
                       homelessness = 0.04, self_harm = 0.03, child_protection = 0.15,
                       hard_negatives = TRUE)),
  # Weapons and firearms. Defaults are the "low firearm prevalence" setting (illustrative);
  # the site's US-like and Canada-like settings fill these with sourced values where available.
  weapons = list(
    enabled = TRUE,
    setting = "low",
    firearm_share = list(homicide = 0.15, robbery = 0.08, serious_assault = 0.05, other_person = 0.005),
    firearm_mix = list(urban = list(handgun = 0.55, long_gun = 0.15),   # remainder: other or unknown firearm
                       rural = list(handgun = 0.25, long_gun = 0.45)),  # suburban areas take the average
    rifle_share_of_long_guns = 0.6,
    modified_share = 0.03,                 # fully automatic or sawn-off
    handgun_change_pp_per_year = 0,        # trend in the handgun share of firearms
    discharged = 0.2,                      # firearm fired (non-homicide violent incidents)
    gunshot_injury = 0.35,                 # victim struck, given the firearm was fired
    recovered_identified = 0.5, recovered_unidentified = 0.05,
    stolen_if_recovered = 0.25, privately_made_if_recovered = 0.03,
    firearm_offence_share = 0.3,           # firearm offences as a share of weapons offences (group 10)
    possession_charge = 0.3,               # added possession charge on firearm violence with an identified offender
    shots_fired_share = 0.02),             # "shots fired" calls as a share of non-crime occurrences
  recording = list(flag_completeness = 0.6),          # share of true occurrence flags recorded "Yes"
  data_quality = list(missing_pct = 0, missing_mechanism = "MCAR",
                      duplicate_pct = 0, date_error_pct = 0, id_fragmentation_pct = 0),
  free_text = "")

## Offence groups. Codes and labels follow the 17 ANZSOC 2023 divisions
## (ABS 2023); `iccs` is an approximate concordance to the 11 ICCS sections
## (UNODC 2015) made for crimesynth, not an official correspondence table.
## Weights, unsolved shares and time-of-day profiles are illustrative.
cs_divisions <- function() data.table(
  code  = sprintf("%02d", 1:17),
  label = c("Homicide", "Assault", "Sexual offences", "Harm or endanger persons",
            "Robbery, blackmail, and extortion", "Burglary", "Theft",
            "Fraud and related offences", "Drug offences",
            "Weapons and explosives offences", "Property damage",
            "Public order, health, and safety offences", "Traffic and vehicle offences",
            "Offences against justice procedures and orders",
            "Offences against government", "Environmental offences",
            "Miscellaneous offences"),
  against_person = c(rep(TRUE, 5), rep(FALSE, 12)),
  w_default  = c(0.2, 14, 3, 3, 1.5, 7, 25, 6, 9, 2, 9, 6, 6, 7, 0.5, 0.3, 1),
  p_unsolved = c(0.10, 0.30, 0.50, 0.40, 0.60, 0.85, 0.80, 0.70, 0.03, 0.15,
                 0.85, 0.20, 0.05, 0.02, 0.30, 0.60, 0.50),
  tod = c("night", "night", "evening", "day", "evening", "day", "day", "day",
          "evening", "evening", "night", "night", "evening", "day", "day", "day", "day"),
  iccs = c("01", "02", "03", "02", "04", "05", "05", "07", "06", "09", "05", "08", "09",
           "08", "08", "10", "11"),
  co_ok = c(FALSE, TRUE, FALSE, FALSE, TRUE, TRUE, TRUE, FALSE, TRUE, FALSE, TRUE, TRUE,
            FALSE, FALSE, FALSE, FALSE, FALSE))

cs_iccs_labels <- function() c(
  `01` = "Acts leading to death or intending to cause death",
  `02` = "Acts causing harm or intending to cause harm to the person",
  `03` = "Injurious acts of a sexual nature",
  `04` = "Acts against property involving violence or threat against a person",
  `05` = "Acts against property only",
  `06` = "Acts involving controlled drugs or other psychoactive substances",
  `07` = "Acts involving fraud, deception or corruption",
  `08` = "Acts against public order, authority and provisions of the State",
  `09` = "Acts against public safety and state security",
  `10` = "Acts against the natural environment",
  `11` = "Other criminal acts not elsewhere classified")

## Generic offence catalogue (codes are crimesynth's own; within-group weights illustrative)
cs_offences <- function() {
  x <- data.table(
    offence_code = c("0101", "0102", "0103", "0201", "0202", "0203", "0204", "0301", "0302",
                     "0401", "0402", "0403", "0404", "0501", "0502", "0503", "0601", "0602",
                     "0701", "0702", "0703", "0704", "0801", "0802", "0901", "0902", "0903",
                     "1001", "1002", "1003", "1004", "1005", "1006", "1007", "1101", "1102", "1201", "1202", "1301", "1302", "1303", "1304",
                     "1401", "1402", "1403", "1501", "1601", "1701"),
    description = c("Murder", "Manslaughter", "Attempted murder",
                    "Common assault", "Assault causing bodily harm", "Serious assault (grievous harm)",
                    "Assault on police or public officer",
                    "Sexual assault", "Non-assaultive sexual offence",
                    "Threats to harm", "Stalking or harassment", "Dangerous act endangering persons",
                    "Driving causing serious injury",
                    "Armed robbery", "Unarmed robbery", "Extortion or blackmail",
                    "Burglary - residential", "Burglary - non-residential",
                    "Shop theft", "Theft from motor vehicle", "Motor vehicle theft", "Other theft",
                    "Card or online fraud", "Other fraud or deception",
                    "Possess or use illicit drug", "Possess drug utensils", "Supply or traffic illicit drug",
                    "Possess prohibited weapon (non-firearm)", "Unlawful possession of a firearm",
                    "Carrying a concealed or loaded firearm", "Firearm possession by a prohibited person",
                    "Unsafe storage of a firearm", "Unlicensed sale or trafficking of firearms",
                    "Reckless discharge of a firearm",
                    "Property damage", "Graffiti",
                    "Public nuisance or disorderly conduct", "Obstruct or resist police",
                    "Drink or drug driving", "Unlicensed or disqualified driving",
                    "Unregistered or uninsured vehicle", "Dangerous or unsafe driving",
                    "Breach of protection order", "Breach of bail", "Breach of community-based order",
                    "Offence against government operations", "Environmental offence",
                    "Miscellaneous regulatory offence"),
    w = c(.3, .2, .5, .45, .35, .1, .1, .6, .4, .35, .3, .2, .15, .35, .5, .15, .65, .35,
          .35, .2, .12, .33, .6, .4, .65, .2, .15, .7, .12, .06, .06, .024, .012, .024, .75, .25, .6, .4, .4, .35, .15, .1,
          .45, .4, .15, 1, 1, 1))
  x[, group := substr(offence_code, 1, 2)]
  x
}

## Non-crime (non-actioned) occurrence types, modelled on the kinds of
## administrative and welfare events found in police occurrence data.
## Weights, time-of-day profiles and place preferences are illustrative.
cs_noncrime_types <- function() data.table(
  nc_code = sprintf("NC%02d", 1:15),
  description = c("Non-reportable call for service", "Lost property", "Found property",
                  "Traffic crash - no injury", "Traffic crash - injury", "Concern for welfare",
                  "Mental health incident", "Missing person", "Domestic disturbance - no offence",
                  "Suspicious person or vehicle", "Noise or nuisance complaint", "Move-on direction",
                  "Referral to support services", "Warrant executed", "Shots fired reported - no offence identified"),
  w = c(30, 10, 6, 6, 4, 10, 8, 5, 8, 6, 5, 3, 3, 3, 0),   # NC15 weight is set from weapons$shots_fired_share
  subject = c("none", "none", "none", "none", "none", "welfare", "mh", "missing", "domestic",
              "none", "none", "moveon", "referral", "warrant", "none"),
  tod = c("day", "day", "day", "day", "evening", "evening", "night", "evening", "night",
          "night", "night", "night", "day", "day", "night"),
  ptype = c(NA, "Commercial", "Public space", "Public space", "Public space", "Residential",
            "Residential", "Residential", "Residential", "Public space", "Residential",
            "Public space", "Residential", "Residential", "Public space"),
  # police action recorded against the subject person (OffenceType.OffenderActionStatus); NA = none
  action = c(NA, NA, NA, NA, NA, NA, "Transported for assessment", NA, NA, NA, NA,
             "Move-on direction issued", "Referred to support service", "Arrested on warrant", NA))

cs_region_bbox <- function(geo) {
  # (lat_min, lon_min, lat_max, lon_max). "generic" is a synthetic box at
  # 0 N 0 E (about 33 km square): use a named region or a custom box to map.
  presets <- list(
    generic   = c(-0.15, -0.15, 0.15, 0.15),
    brisbane  = c(-27.62, 152.92, -27.33, 153.18),
    seq       = c(-28.20, 152.50, -26.45, 153.50),
    sydney    = c(-34.02, 150.92, -33.72, 151.28),
    melbourne = c(-37.95, 144.80, -37.65, 145.20),
    auckland  = c(-37.05, 174.60, -36.75, 174.95),
    london    = c( 51.38,  -0.35,  51.62,   0.15),
    new_york  = c( 40.57, -74.05,  40.90, -73.75),
    toronto   = c( 43.58, -79.64,  43.86, -79.12))
  bb <- as.numeric(unlist(geo$bbox))
  if (length(bb) == 4 && all(is.finite(bb))) return(bb)
  presets[[geo$region %||% "generic"]] %||% presets$generic
}

cs_groups <- function(spec) {
  g <- spec$groups
  if (!isTRUE(g$enabled)) return(list(enabled = FALSE, tab = data.table(label = "All", share = 1, orr = 1, vrr = 1)))
  lab <- as.character(unlist(g$labels)); k <- length(lab)
  num <- function(x, d) { v <- as.numeric(unlist(x)); if (length(v) < k) v <- c(v, rep(d, k - length(v))); v[seq_len(k)] }
  tab <- data.table(label = lab, share = num(g$shares, 0), orr = num(g$offending_rr, 1), vrr = num(g$victimisation_rr, 1))
  tab <- tab[share > 0]
  tab[, share := share / sum(share)]
  list(enabled = nrow(tab) > 0, tab = tab)
}

## ---------------------------------------------------------------------
## Helpers
## ---------------------------------------------------------------------
# Categorical draw: one draw per row of a non-negative weight matrix
cs_rcat <- function(W) {
  W[!is.finite(W)] <- 0
  rs <- rowSums(W); rs[rs <= 0] <- 1
  cum <- W / rs
  for (j in seq_len(ncol(cum))[-1]) cum[, j] <- cum[, j] + cum[, j - 1]
  u <- runif(nrow(W))
  pmin(ncol(W), 1L + rowSums(cum < u))
}

# Draw day indices with density proportional to the increments of G0
# (cumulative intensity with leading 0), restricted to [a, b]
cs_rday <- function(G0, a, b) {
  lo <- G0[a]; hi <- G0[b + 1L]
  x <- lo + runif(length(a)) * (hi - lo)
  pmax(a, pmin(b, findInterval(x, G0, left.open = TRUE)))
}

cs_sample_from <- function(pool, n) pool[sample.int(length(pool), n, replace = TRUE)]
cs_pick <- function(x, n, prob = NULL) x[sample.int(length(x), n, replace = TRUE, prob = prob)]

# Recursive merge of named lists; unnamed lists (e.g. policy_events) and
# NULLs in `y` replace the default wholesale
cs_merge <- function(x, y) {
  for (nm in names(y)) {
    yy <- y[[nm]]; xx <- x[[nm]]
    named <- function(z) is.list(z) && length(z) && !is.null(names(z)) && all(nzchar(names(z)))
    if (named(xx) && named(yy)) x[[nm]] <- cs_merge(xx, yy) else x[nm] <- list(yy)
  }
  x
}

cs_days_between <- function(d1, d0) as.integer(d1) - as.integer(d0)
cs_age <- function(date, dob) as.integer(floor(cs_days_between(date, dob) / 365.25))

# Gamma shape such that the top p share of units hold half the expected mass
cs_gamma_shape_for <- function(p) {
  if (p >= 0.5) return(1e3)
  f <- function(lk) { k <- exp(lk); 1 - pgamma(qgamma(1 - p, k), k + 1) - 0.5 }
  exp(uniroot(f, c(log(1e-3), log(1e3)))$root)
}

cs_metres <- function(lat1, lon1, lat2, lon2) {
  dy <- (lat2 - lat1) * 110574
  dx <- (lon2 - lon1) * 111320 * cos(lat1 * pi / 180)
  sqrt(dx^2 + dy^2)
}

# For each request i, pick a person whose dob lies in [lo_i, hi_i] (integer
# days), excluding self_i. `pool` must be sorted by dob. Returns row indices
# into pool (NA when no candidate exists).
# Systematic probability-proportional-to-size sampling of k units: inclusion
# probabilities are exactly k * w / sum(w) (capped at 1, remainder re-spread),
# unlike sample.int(prob = ), whose sequential draws attenuate the weights.
cs_pps <- function(w, k) {
  n <- length(w)
  if (k <= 0L) return(structure(integer(0), p = numeric(n)))
  if (k >= n) return(structure(seq_len(n), p = rep(1, n)))
  p <- numeric(n); fixed <- rep(FALSE, n)
  repeat {
    p[!fixed] <- (k - sum(fixed)) * w[!fixed] / sum(w[!fixed])
    over <- !fixed & p >= 1
    if (!any(over)) break
    fixed[over] <- TRUE; p[fixed] <- 1
  }
  o <- sample.int(n)
  cp <- c(0, cumsum(p[o]))
  hit <- pmin(n, findInterval(runif(1) + 0:(k - 1L), cp, left.open = TRUE))
  structure(sort(o[hit]), p = p)
}

cs_pick_by_dob <- function(pool_dob, pool_id, lo, hi, self_id) {
  L <- findInterval(lo, pool_dob, left.open = TRUE) + 1L
  H <- findInterval(hi, pool_dob)
  ok <- H >= L
  idx <- rep(NA_integer_, length(lo))
  if (!any(ok)) return(idx)
  idx[ok] <- L[ok] + as.integer(floor(runif(sum(ok)) * (H[ok] - L[ok] + 1L)))
  same <- which(ok & pool_id[idx] == self_id)
  for (j in same) {
    if (idx[j] + 1L <= H[j]) idx[j] <- idx[j] + 1L
    else if (idx[j] - 1L >= L[j]) idx[j] <- idx[j] - 1L
    else idx[j] <- NA_integer_
  }
  idx
}

## ---------------------------------------------------------------------
## Daily intensity by offence group: trend x season x weekday x policy events
## ---------------------------------------------------------------------
cs_season <- function(spec, days) {
  sig <- spec$signals
  if (!isTRUE(sig$seasonality$enabled)) return(rep(1, length(days)))
  peak_doy <- ((sig$seasonality$peak_month %||% 1) - 1) * 30.44 + 15
  1 + (sig$seasonality$amplitude %||% 0) * cos(2 * pi * (yday(days) - peak_doy) / 365.25)
}

cs_intensity <- function(spec, days, div) {
  K <- nrow(div); nd <- length(days)
  sig <- spec$signals
  t_yrs <- as.numeric(days - days[1]) / 365.25
  base <- exp(log1p((sig$trend$annual_pct_change %||% 0) / 100) * t_yrs) * cs_season(spec, days)
  G <- matrix(base, nd, K)
  if (isTRUE(sig$weekly$enabled)) {
    wd <- wday(days)                                # 1 = Sunday ... 7 = Saturday
    up <- sig$weekly$weekend_uplift %||% 0
    wmult <- 1 + up * ((wd %in% c(6L, 7L)) + 0.5 * (wd == 1L))
    night <- which(div$tod == "night")
    if (length(night)) G[, night] <- G[, night] * wmult
  }
  for (ev in sig$policy_events) {
    d0 <- as.IDate(ev$date)
    d1 <- if (!is.null(ev$end_date) && nzchar(ev$end_date %||% "")) as.IDate(ev$end_date) else NA
    codes <- sprintf("%02d", as.integer(unlist(ev$divisions)))
    cols <- if (length(codes)) match(codes, div$code) else seq_len(K)
    cols <- cols[!is.na(cols)]
    if (!length(cols)) next
    post <- days >= d0 & (is.na(d1) | days <= d1)
    yrs  <- pmax(0, as.numeric(days - d0) / 365.25)
    ramp <- (ev$ramp_months %||% 0) / 12
    frac <- if (ramp > 0) pmin(1, yrs / ramp) else rep(1, nd)
    frac[!post] <- 0
    eff  <- ev$effect %||% "level"
    mult <- rep(1, nd)
    if (eff %in% c("level", "both"))
      mult <- mult * (1 + frac * max(-99, ev$level_pct %||% 0) / 100)
    if (eff %in% c("slope", "both"))
      mult <- mult * exp(log1p((ev$slope_pct %||% 0) / 100) * yrs * post)
    G[, cols] <- G[, cols] * mult
  }
  G
}

## ---------------------------------------------------------------------
## Places, areas and generic police geography
## ---------------------------------------------------------------------
cs_places <- function(spec, n_places) {
  bb <- cs_region_bbox(spec$geography)
  lat0 <- bb[1]; lon0 <- bb[2]; lat1 <- bb[3]; lon1 <- bb[4]
  n_cent <- max(3L, as.integer(round(n_places / 250)))
  c_lat <- runif(n_cent, lat0 + 0.15 * (lat1 - lat0), lat1 - 0.15 * (lat1 - lat0))
  c_lon <- runif(n_cent, lon0 + 0.15 * (lon1 - lon0), lon1 - 0.15 * (lon1 - lon0))
  clustered <- runif(n_places) < 0.7
  ci <- sample.int(n_cent, n_places, replace = TRUE)
  lat <- fifelse(clustered, rnorm(n_places, c_lat[ci], 0.06 * (lat1 - lat0)), runif(n_places, lat0, lat1))
  lon <- fifelse(clustered, rnorm(n_places, c_lon[ci], 0.06 * (lon1 - lon0)), runif(n_places, lon0, lon1))
  lat <- pmin(lat1, pmax(lat0, lat)); lon <- pmin(lon1, pmax(lon0, lon))
  ptypes <- c("Residential", "Commercial", "Public space", "Licensed venue", "Transport", "Other")
  P <- data.table(place_id = sprintf("L%05d", seq_len(n_places)),
                  lat = round(lat, 6), lon = round(lon, 6),
                  place_type = sample(ptypes, n_places, TRUE, prob = c(.55, .15, .15, .05, .05, .05)),
                  cluster = fifelse(clustered, ci, NA_integer_))
  # Entertainment precinct: the cluster holding the most licensed venues
  lv <- P[place_type == "Licensed venue" & !is.na(cluster), .N, by = cluster][order(-N, cluster)]
  ep <- if (nrow(lv)) lv$cluster[1] else -1L
  P[, in_precinct := !is.na(cluster) & cluster == ep &
        cs_metres(c_lat[pmax(1L, cluster)], c_lon[pmax(1L, cluster)], lat, lon) < 1500]
  # Areas: regular grid (suburbs), grouped into districts and four regions
  ns <- as.integer(spec$geography$n_areas_side %||% 10L)
  nd_side <- max(1L, as.integer(ceiling(ns / 3)))
  P[, area_row := pmin(ns - 1L, as.integer((lat - lat0) / (lat1 - lat0) * ns))]
  P[, area_col := pmin(ns - 1L, as.integer((lon - lon0) / (lon1 - lon0) * ns))]
  P[, area_id := sprintf("A%03d", area_row * ns + area_col + 1L)]
  A <- CJ(area_row = 0:(ns - 1L), area_col = 0:(ns - 1L))
  A[, area_id := sprintf("A%03d", area_row * ns + area_col + 1L)]
  A[, suburb := sprintf("Suburb %03d", area_row * ns + area_col + 1L)]
  A[, district := sprintf("District %02d", (area_row %/% 3L) * nd_side + area_col %/% 3L + 1L)]
  A[, region := paste("Region", c("SW", "SE", "NW", "NE")[1L + (area_col >= ns / 2) + 2L * (area_row >= ns / 2)])]
  # Urban / suburban / rural by distance from the centre of the box: inner 30% of cells urban, outer 30% rural
  A[, ctr_rank := frank((area_row - (ns - 1) / 2)^2 + (area_col - (ns - 1) / 2)^2, ties.method = "first") / .N]
  A[, area_type := fifelse(ctr_rank <= 0.3, "Urban", fifelse(ctr_rank <= 0.7, "Suburban", "Rural"))]
  A[, ctr_rank := NULL]
  hr <- runif(3, 0, ns - 1); hc <- runif(3, 0, ns - 1)
  A[, score := Reduce(`+`, lapply(1:3, function(j)
    exp(-((area_row - hr[j])^2 + (area_col - hc[j])^2) / (2 * (ns / 4)^2)))) + rnorm(.N, 0, 0.1)]
  # Quintile 1 = most disadvantaged (SEIFA-style convention)
  A[, disadv_quintile := 6L - as.integer(cut(frank(score, ties.method = "first"), breaks = 5, labels = FALSE))]
  P[A, `:=`(disadv_quintile = i.disadv_quintile, suburb = i.suburb, district = i.district, region = i.region,
            area_type = i.area_type), on = "area_id"]
  pc <- spec$signals$place_concentration
  k <- if (isTRUE(pc$enabled)) cs_gamma_shape_for((pc$top_pct_for_half %||% 4) / 100) else 50
  beta <- if (isTRUE(pc$enabled)) (pc$disadvantage_effect %||% 0) else 0
  P[, w := rgamma(.N, shape = k, rate = k) * exp(beta * (3 - disadv_quintile))]
  # Scene keyword and MO location type, consistent with the place type (illustrative mixes)
  kw <- list(Residential = list(c("Dwelling", "Unit", "Private grounds", "Garage"), c(.6, .2, .15, .05)),
             Commercial = list(c("Shop", "Shopping area", "Business", "Carpark"), c(.5, .2, .2, .1)),
             `Public space` = list(c("Street", "Open space", "Recreational", "Beach"), c(.7, .15, .1, .05)),
             `Licensed venue` = list(c("Licensed premises", "Hotel", "Night club", "Restaurant"), c(.5, .25, .15, .1)),
             Transport = list(c("Railway", "Carpark", "In transit"), c(.5, .3, .2)),
             Other = list(c("Education", "Medical", "Government", "Community"), c(.3, .25, .25, .2)))
  P[, scene_keyword := NA_character_]
  for (pt in names(kw)) {
    ix <- which(P$place_type == pt)
    if (length(ix)) P[ix, scene_keyword := sample(kw[[pt]][[1]], length(ix), TRUE, prob = kw[[pt]][[2]])]
  }
  lt <- c(Dwelling = "Dwelling", Unit = "Dwelling", `Private grounds` = "Private grounds", Garage = "Private grounds",
          Shop = "Commercial", `Shopping area` = "Commercial", Business = "Commercial", Carpark = "Public place",
          Street = "Public place", `Open space` = "Public place", Recreational = "Leisure", Beach = "Leisure",
          `Licensed premises` = "Commercial", Hotel = "Commercial", `Night club` = "Leisure", Restaurant = "Commercial",
          Railway = "Public building", `In transit` = "Moving vehicle", Education = "Education",
          Medical = "Medical", Government = "Public building", Community = "Public building")
  P[, location_type := unname(lt[scene_keyword])]
  P[, c("area_row", "area_col", "cluster") := NULL]
  A[, c("score") := NULL]
  list(places = P, areas = A, bbox = bb)
}

# Relative affinity of each offence group (rows 01-17) for each place type (illustrative)
cs_affinity <- function() {
  m <- matrix(c(
    3,   .5, 1,   .5, .3, .5,
    2,   1,  2,   4,  1.5, .5,
    3,   .5, 1,   1.5, .5, .5,
    2,   .5, 2,   .5, 1,  .5,
    .5,  2,  2,   1,  2,  .5,
    4,   1.5, .1, .3, .1, .5,
    1.5, 4,  1.5, .5, 1.5, 1,
    2,   2,  .3,  .3, .3, 1,
    1,   .5, 2,   1.5, 1.5, .5,
    1,   .5, 2,   1.5, 1.5, .5,
    2,   2,  2,   1,  1,  1,
    .3,  1,  3,   4,  2,  .5,
    .1,  .5, 4,   .5, 1,  1,
    3,   .5, 1,   .5, .5, .5,
    1,   2,  1,   .3, .5, 2,
    1,   1,  2,   .1, .1, 3,
    1,   1,  1,   1,  1,  1), nrow = 17, byrow = TRUE)
  dimnames(m) <- list(sprintf("%02d", 1:17),
                      c("Residential", "Commercial", "Public space", "Licensed venue", "Transport", "Other"))
  m
}

# Synthetic population denominators: year x single year of age x sex x group
cs_population <- function(spec, grp) {
  yrs <- as.integer(spec$time$start_year):as.integer(spec$time$end_year)
  ages <- 0:99
  w <- exp(-ages / 60) * ifelse(ages > 70, exp(-(ages - 70) / 8), 1)
  w <- w / sum(w)
  P0 <- as.numeric(spec$population$size %||% 1e6)
  g <- as.numeric(spec$population$annual_growth_pct %||% 0) / 100
  G <- grp$tab[, .(group = label, share)]
  pop <- CJ(year = yrs, age = ages, sex = c("Female", "Male"), group = G$group, sorted = FALSE)
  pop[G, share := i.share, on = "group"]
  pop[, population := as.integer(round(P0 * (1 + g)^(year - yrs[1]) * w[age + 1L] * 0.5 * share))]
  pop[, share := NULL]
  setorder(pop, year, age, sex, group)
  pop
}

## ---------------------------------------------------------------------
## Police modus operandi (MO) narrative text with labelled signals
## ---------------------------------------------------------------------
# Phrase pools: rows starting with "@" are prefixed with the person's role
# ("Offender" / "Subject person"); others are used as written.
cs_phrase <- function(pool, role, n) {
  s <- cs_sample_from(pool, n)
  rf <- startsWith(s, "@")
  out <- s
  out[rf] <- paste(role[rf], substring(s[rf], 2))
  out
}

cs_vuln_pools <- function() list(
  mh = c("@presented as disoriented and was speaking incoherently.",
         "@was transported to hospital for a mental health assessment.",
         "Family advised the person has a history of mental illness and had stopped taking prescribed medication.",
         "@expressed beliefs that they were being followed and watched.",
         "Witness stated the person appeared to be experiencing a psychotic episode.",
         "@was detained under emergency mental health provisions."),
  alc = c("@was heavily intoxicated.", "@smelt strongly of liquor.", "@had been drinking at a nearby venue."),
  drg = c("@appeared affected by an unknown substance.", "@admitted to using methamphetamine earlier that day.",
          "@appeared drug affected and agitated."),
  cd  = c("@has an intellectual disability and was assisted by a support worker.",
          "Carer advised the person has a cognitive impairment.",
          "@had difficulty understanding police instructions due to a disability."),
  hl  = c("@has no fixed address.", "@is currently sleeping rough.",
          "@advised they had been staying in temporary accommodation."),
  sh  = c("@expressed thoughts of self-harm and was referred to a mental health service.",
          "@made statements about not wanting to live; a safety plan was discussed and a referral made."),
  cp  = c("@is a young person in the care of child protection services.",
          "Child safety officers were notified.",
          "@was reported absent from a residential care placement."),
  oc  = c("@is an older person who appeared confused and disoriented.",
          "Family advised the person has dementia."),
  dv  = c("The parties are in a domestic relationship.",
          "The parties were previously in a relationship.",
          "Police have attended the address previously for domestic matters."),
  neg = c("No mental health concerns were identified.", "@denied any history of mental illness.",
          "@did not appear affected by alcohol or drugs.", "@has stable accommodation.",
          "No disability or support needs were identified."))

cs_mo_text <- function(O) {
  n <- nrow(O)
  S <- function(pool) cs_sample_from(pool, n)
  off <- fifelse(is.na(O$person_id), "Unknown offender(s)", "The offender")
  lo_off <- tolower(off)
  where <- c(Residential = "at a residential address", Commercial = "at a retail premises",
             `Public space` = "in a public area", `Licensed venue` = "outside a licensed venue",
             Transport = "at a transport hub", Other = "at a location")[O$place_type]
  where[is.na(where)] <- "at a location"
  when <- sprintf("at approx %02d%02dhrs", O$hour, O$minute)
  when[is.na(O$hour)] <- "at an unknown time"
  money <- sprintf("$%s", format(round(rlnorm(n, 6, 1)), big.mark = ",", trim = TRUE))
  oc <- O$offence_code
  wt <- if ("weapon_type" %in% names(O)) O$weapon_type else rep(NA_character_, n)
  modf <- if ("firearm_modified" %in% names(O)) O$firearm_modified %in% TRUE else rep(FALSE, n)
  disch <- if ("firearm_discharged" %in% names(O)) O$firearm_discharged %in% TRUE else rep(FALSE, n)
  gsi <- if ("gunshot_injury" %in% names(O)) O$gunshot_injury %in% TRUE else rep(FALSE, n)
  isfa <- wt %in% c("Handgun", "Rifle", "Shotgun", "Other or unknown firearm")
  wphr <- fcase(wt %in% "Handgun", fifelse(modf, "a modified pistol", S(c("a handgun", "a pistol", "a revolver"))),
                wt %in% "Rifle", fifelse(modf, "a sawn-off rifle", S(c("a rifle", "a semi-automatic rifle"))),
                wt %in% "Shotgun", fifelse(modf, "a sawn-off shotgun", "a shotgun"),
                wt %in% "Other or unknown firearm", S(c("a firearm", "what appeared to be a firearm")),
                wt %in% "Knife or cutting instrument", S(c("a knife", "a machete", "a box cutter")),
                wt %in% "Blunt object", S(c("a metal bar", "a baseball bat", "a hammer")),
                wt %in% "Other weapon", S(c("a broken bottle", "a knuckle duster", "a syringe")),
                default = NA_character_)
  armed <- !is.na(wphr)
  weapon <- fifelse(armed, wphr, S(c("a knife", "a metal bar")))
  item7 <- S(c("a wallet", "a bicycle", "a mobile phone", "fuel (drive-off)", "a handbag"))
  item7 <- fifelse(oc %in% "0701", "goods from a retail store without paying",
           fifelse(oc %in% "0702", "items from a parked vehicle",
           fifelse(oc %in% "0703", "a motor vehicle", item7)))
  premises <- fifelse(oc %in% "0602", "the business premises", "the dwelling")
  tpl <- list(
    `01` = sprintf("Police attended %s %s following a report of a person with critical injuries. Investigation indicates the injuries were inflicted by %s%s.",
                   where, when, lo_off, fifelse(armed, paste(" using", weapon), "")),
    `02` = fifelse(oc %in% "0204",
                   sprintf("%s assaulted an attending police officer %s %s while being taken into custody.", off, where, when),
                   sprintf("%s assaulted the victim %s %s by %s. Victim sustained %s.", off, where, when,
                           fifelse(isfa & gsi, paste("shooting them with", weapon),
                           fifelse(isfa & disch, paste("discharging", weapon, "towards them"),
                           fifelse(isfa, paste("threatening them with", weapon),
                           fifelse(wt %in% "Knife or cutting instrument", paste("stabbing them with", weapon),
                           fifelse(armed, paste("striking them with", weapon),
                                   S(c("punching them several times to the face", "pushing them to the ground",
                                       "kicking them while they were on the ground",
                                       "grabbing them by the throat", "slapping them across the face"))))))),
                           fifelse(gsi, "a gunshot wound",
                                   S(c("minor bruising", "a laceration requiring treatment", "no visible injuries",
                                       "swelling to the face", "injuries requiring hospital treatment"))))),
    `03` = sprintf("Complainant reported a sexual offence committed %s. Statement obtained and matter referred to specialist investigators.",
                   S(c("at a private residence", "after a social event", "at a known address", "in a public area"))),
    `04` = fifelse(oc %in% "0404",
                   sprintf("%s drove a vehicle %s and collided with %s, who sustained serious injuries.", off, when,
                           S(c("a pedestrian", "a cyclist", "the occupant of another vehicle"))),
                   sprintf("%s %s. %s", off,
                           fifelse(oc %in% "0401" & armed, paste("threatened the victim with", weapon),
                           S(c("sent the victim repeated threatening messages", "followed the victim on multiple occasions",
                               "threatened to harm the victim", "engaged in conduct that endangered members of the public"))),
                           S(c("Victim fearful for their safety.", "Screenshots provided to police.", "Witness details obtained.")))),
    `05` = fifelse(oc %in% "0503",
                   sprintf("%s demanded money from the victim and threatened to publish private material if not paid.", off),
                   sprintf("%s approached the victim %s %s, demanded %s and %s. Offender(s) fled on foot.", off, where, when,
                           S(c("their wallet", "their mobile phone", "cash", "their bag")),
                           fifelse(oc %in% "0501", paste("produced", weapon),
                                   S(c("threatened violence", "pushed the victim", "made verbal threats"))))),
    `06` = sprintf("%s entered %s %s while unoccupied. %s removed. %s", off, premises,
                   S(c("via an unlocked rear door", "by forcing a front window", "through an open garage",
                       "by smashing a glass sliding door", "by an unknown method")),
                   S(c("Jewellery and cash were", "A laptop and car keys were", "Power tools were",
                       "Electronic devices were", "Nothing was")),
                   S(c("No CCTV located.", "Scene examined by forensic officers.", "Neighbours canvassed with negative result.", ""))),
    `07` = sprintf("%s took %s %s %s without consent.", off, item7, where, when),
    `08` = sprintf("Victim reported unauthorised transactions totalling approx %s. %s", money,
                   S(c("Card details believed compromised online.", "Victim responded to a scam phone call.",
                       "Funds transferred after a fake invoice was received.", "Account accessed without authority."))),
    `09` = fifelse(oc %in% "0903",
                   sprintf("Police observed %s selling small packages to passers-by %s. A quantity of drugs packaged for supply and cash were located.", lo_off, where),
                   sprintf("During %s %s, police located %s in the possession of %s.",
                           S(c("a street check", "a vehicle intercept", "the execution of a search warrant")), where,
                           fifelse(oc %in% "0902", "drug utensils",
                                   S(c("a small quantity of cannabis", "a clip seal bag containing a crystalline substance",
                                       "several unlabelled tablets"))), lo_off)),
    `10` = fifelse(oc %in% "1003", sprintf("Police located %s concealed %s by %s %s %s.", weapon,
                                         S(c("in a bag carried", "in the waistband of clothing worn", "under the seat of a vehicle driven")),
                                         lo_off, where, when),
           fifelse(oc %in% "1004", sprintf("Police located %s in the possession of %s, who is prohibited from possessing firearms, %s %s.",
                                         weapon, lo_off, where, when),
           fifelse(oc %in% "1005", sprintf("During a compliance check %s, police located %s stored unsecured and accessible.", where, weapon),
           fifelse(oc %in% "1006", sprintf("Enquiries identified that %s sold %s to a person without a licence.", lo_off, weapon),
           fifelse(oc %in% "1007", sprintf("%s discharged %s %s %s, endangering members of the public.", off, weapon, where, when),
           fifelse(oc %in% "1002", sprintf("Police located %s in the possession of %s %s %s. No licence was held for the firearm.",
                                         weapon, lo_off, where, when),
                   sprintf("Police located %s in the possession of %s %s %s.", weapon, lo_off, where, when))))))) |>
           (\(t10) fifelse(is.na(O$person_id) & oc %in% c("1001", "1002", "1003", "1004", "1006"),
                           sprintf("Police located %s %s %s %s. The person responsible was not identified.", weapon,
                                   S(c("discarded", "hidden in bushland", "abandoned in a vehicle")), where, when), t10))(),
    `11` = fifelse(oc %in% "1102",
                   sprintf("%s applied graffiti to %s %s %s.", off, S(c("a wall", "a bus shelter", "a fence")), where, when),
                   sprintf("%s damaged %s %s %s. Estimated damage approx %s.", off,
                           S(c("a fence", "a vehicle window", "a shop front window", "public signage")), where, when, money)),
    `12` = fifelse(oc %in% "1202",
                   sprintf("%s resisted officers and refused to comply with directions %s %s.", off, where, when),
                   sprintf("%s was observed %s %s %s.", off,
                           S(c("behaving in a disorderly manner", "using offensive language toward members of the public",
                               "fighting in a public place", "creating a disturbance")), where, when)),
    `13` = sprintf("%s was intercepted driving a vehicle %s. %s", off, when,
                   fifelse(oc %in% "1301", "Roadside breath test returned a positive reading.",
                   fifelse(oc %in% "1302", "Driver was unlicensed.",
                   fifelse(oc %in% "1304", "Vehicle was observed travelling at excessive speed through a residential street, endangering pedestrians.",
                           "Vehicle was unregistered and uninsured.")))),
    `14` = sprintf("%s breached the conditions of %s by %s.", off,
                   fifelse(oc %in% "1401", "a protection order", fifelse(oc %in% "1402", "bail", "a community-based order")),
                   fifelse(oc %in% "1401", "contacting the protected person",
                           S(c("failing to report as required", "being found outside curfew hours", "attending a prohibited location")))),
    `15` = sprintf("%s %s.", off, S(c("provided false information to a government agency",
                                      "obstructed a government official", "hindered a public officer"))),
    `16` = sprintf("%s was observed %s.", off, S(c("illegally dumping household waste",
                                                   "clearing protected vegetation without a permit"))),
    `17` = sprintf("%s was dealt with for a miscellaneous regulatory offence %s.", off, where),
    NC01 = sprintf("Call for service received regarding %s. Police attended; no offence detected.",
                   S(c("a verbal argument between neighbours", "a person acting unusually", "an alarm activation",
                       "a reported disturbance"))),
    NC02 = sprintf("Informant reported losing %s %s.", S(c("a wallet", "a mobile phone", "a set of keys", "a bag")), where),
    NC03 = sprintf("%s handed in to police after being found %s.", S(c("A wallet", "A mobile phone", "A set of keys", "A bag")), where),
    NC04 = sprintf("Two-vehicle collision %s %s. No injuries reported; details exchanged.", where, when),
    NC05 = sprintf("Vehicle collision %s %s. One person transported to hospital with minor injuries.", where, when),
    NC06 = sprintf("Police conducted a welfare check on the subject person at the request of %s.",
                   S(c("a family member", "a neighbour", "a health service", "a friend"))),
    NC07 = sprintf("Police attended %s %s after reports of a person in distress.", where, when),
    NC08 = sprintf("The subject person was reported missing %s. Located %s.",
                   fifelse(O$cp_flag, "from a residential care placement",
                           fifelse(O$oc_flag, "after leaving home on foot", "from home")),
                   S(c("later the same day", "the following morning", "after two days"))),
    NC09 = sprintf("Police attended %s following a verbal argument between %s. No offences disclosed.", where,
                   S(c("partners", "former partners", "family members"))),
    NC10 = sprintf("Report of a suspicious %s %s %s. Area patrolled with nil located.",
                   S(c("person", "vehicle")), where, when),
    NC11 = sprintf("Complaint of excessive noise %s %s. Occupants advised.", where, when),
    NC12 = sprintf("The subject person was directed to leave %s %s after causing a disturbance.", where, when),
    NC13 = "The subject person was referred to a support service following contact with police.",
    NC14 = "The subject person was located and arrested on an outstanding warrant.",
    NC15 = sprintf("Callers reported hearing what sounded like gunshots %s %s. Police patrolled the area; %s.", where, when,
                   S(c("no victims or offenders were located", "spent cartridge cases were located and seized",
                       "no further information was obtained"))))
  key <- fifelse(O$class == "Crime", O$code, O$nc_code)
  txt <- character(n)
  for (k in unique(key)) {
    ix <- which(key == k)
    tk <- tpl[[k]]
    txt[ix] <- trimws(if (length(tk) == 1L) rep(tk, length(ix)) else tk[ix])
  }
  # Firearm circumstances (violent offences; weapons offences describe the firearm themselves)
  if ("firearm_recovered" %in% names(O)) {
    viol <- isfa & !(O$code %in% "10")
    s1 <- fifelse(viol & disch & !(O$code %in% c("01", "02")),
                  fifelse(gsi, "A shot was fired and the victim sustained a gunshot wound.", "A shot was fired; no person was struck."), "")
    s1 <- fifelse(viol & O$code %in% "01" & gsi, "The victim sustained gunshot wounds.", s1)
    rec <- isfa & O$firearm_recovered %in% TRUE
    s2 <- fifelse(rec, fifelse(O$code %in% "10", "The firearm was seized.", "The firearm was later recovered and seized."), "")
    s3 <- fifelse(rec & O$firearm_origin %in% "Stolen", "Checks indicate it had been reported stolen.",
          fifelse(rec & O$firearm_origin %in% "Privately made (no serial number)",
                  "It had no serial number and appeared to be privately manufactured.", ""))
    txt <- trimws(paste(txt, s1, s2, s3))
    txt <- gsub(" {2,}", " ", txt)
  }
  role <- fifelse(O$class == "Crime", "Offender", "Subject person")
  vp <- cs_vuln_pools()
  add <- function(flag, pool) {
    f <- which(flag %in% TRUE)
    if (length(f)) txt[f] <<- paste(txt[f], cs_phrase(pool, role[f], length(f)))
  }
  add(O$dv_context, vp$dv)
  add(O$mh_flag, vp$mh); add(O$alc_flag, vp$alc); add(O$drg_flag, vp$drg)
  add(O$cd_flag, vp$cd); add(O$hl_flag, vp$hl); add(O$sh_flag, vp$sh)
  add(O$cp_flag & !(O$nc_code %in% "NC08"), vp$cp); add(O$oc_flag & O$nc_code %in% c("NC06", "NC08"), vp$oc)
  add(O$neg_flag, vp$neg)
  txt
}

## ---------------------------------------------------------------------
## Weapons and firearms
## ---------------------------------------------------------------------
# Weapon category of an offence, which selects the firearm share and the non-firearm mix
cs_weapon_cat <- function(code, oc) {
  fcase(oc %in% c("0101", "0102", "0103"), "homicide",
        oc %in% c("0501", "0502"), "robbery",
        oc %in% c("0202", "0203"), "serious_assault",
        oc %in% c("0201", "0204", "0301", "0401"), "other_person",
        oc %in% "0404", "vehicle",
        code %in% "10", "weapons_offence",
        code %in% c("01", "02", "03", "04", "05"), "no_weapon",
        default = NA_character_)
}
CS_FIREARM_CODES <- c("1002", "1003", "1004", "1005", "1006", "1007")
CS_WEAPON_LABELS <- c(handgun = "Handgun", rifle = "Rifle", shotgun = "Shotgun", ofa = "Other or unknown firearm",
                      knife = "Knife or cutting instrument", blunt = "Blunt object",
                      personal = "Personal weapons (hands, feet)", vehicle = "Motor vehicle",
                      other = "Other weapon", none = "No weapon")
# Weapon mix when no firearm is involved. Homicide: FBI Crime in the United States 2019,
# Expanded Homicide Data Table 8 (knives 1,476; blunt objects 397; personal weapons 600;
# all other or not stated 1,196). Robbery: CIUS 2019 robbery page (strong-arm 44.8%,
# knives 8.5%, other dangerous weapons 10.3%). Aggravated assault: CIUS 2018 (personal
# weapons 25.2%, knives 17.3%, other 31.5%). "Other" is split equally between blunt
# objects and other weapons (illustrative). Other person offences: illustrative.
cs_nonfirearm_mix <- function() list(
  homicide        = c(knife = 1476, blunt = 397, personal = 600, other = 1196),
  robbery         = c(personal = 44.8, knife = 8.5, blunt = 5.15, other = 5.15),
  serious_assault = c(personal = 25.2, knife = 17.3, blunt = 15.75, other = 15.75),
  other_person    = c(personal = 0.80, knife = 0.07, blunt = 0.05, other = 0.08),
  weapons_offence = c(knife = 0.5, other = 0.4, blunt = 0.1))

# Adds weapon columns to O (crime rows) in place; returns nothing.
cs_weapons <- function(O, spec, OC, start_year, end_year) {
  w <- spec$weapons
  n <- nrow(O)
  cat <- fifelse(O$class == "Crime", cs_weapon_cat(O$code, O$offence_code), NA_character_)
  num <- function(x, d) { v <- suppressWarnings(as.numeric(x)); if (!length(v) || is.na(v)) d else v }
  fs <- w$firearm_share
  pf <- fcase(cat == "homicide", num(fs$homicide, 0), cat == "robbery", num(fs$robbery, 0),
              cat == "serious_assault", num(fs$serious_assault, 0), cat == "other_person", num(fs$other_person, 0),
              cat == "weapons_offence", as.numeric(O$offence_code %in% CS_FIREARM_CODES), default = 0)
  u1 <- runif(n); u2 <- runif(n); u3 <- runif(n); u4 <- runif(n); u5 <- runif(n); u6 <- runif(n); u7 <- runif(n)
  firearm <- !is.na(cat) & u1 < pf
  # firearm type: urban/rural mix, suburban = average, plus a linear trend in the handgun share
  mx <- w$firearm_mix
  hu <- num(mx$urban$handgun, .5); lu <- num(mx$urban$long_gun, .2)
  hr <- num(mx$rural$handgun, .3); lr <- num(mx$rural$long_gun, .4)
  at <- O$area_type
  h <- fifelse(at %in% "Urban", hu, fifelse(at %in% "Rural", hr, (hu + hr) / 2))
  l <- fifelse(at %in% "Urban", lu, fifelse(at %in% "Rural", lr, (lu + lr) / 2))
  mid <- (start_year + end_year) / 2
  h2 <- pmin(0.98, pmax(0.01, h + num(w$handgun_change_pp_per_year, 0) / 100 * (year(O$date) - mid)))
  l2 <- l * (1 - h2) / pmax(1e-9, 1 - h)
  long <- fifelse(u3 < num(w$rifle_share_of_long_guns, .6), "rifle", "shotgun")
  ftype <- fifelse(u2 < h2, "handgun", fifelse(u2 < h2 + l2, long, "ofa"))
  # non-firearm weapon by category
  nf <- cs_nonfirearm_mix()
  wt <- rep(NA_character_, n)
  wt[cat %in% "vehicle"] <- "vehicle"
  wt[cat %in% "no_weapon"] <- "none"
  for (k in names(nf)) {
    ix <- which(cat %in% k & !firearm)
    if (length(ix)) {
      pr <- nf[[k]] / sum(nf[[k]])
      wt[ix] <- names(pr)[findInterval(u4[ix], c(0, cumsum(pr)), rightmost.closed = TRUE, all.inside = TRUE)]
    }
  }
  wt[firearm] <- ftype[firearm]
  set(O, j = "weapon_type", value = unname(CS_WEAPON_LABELS[wt]))
  set(O, j = "firearm", value = firearm)
  set(O, j = "p_handgun", value = fifelse(firearm, h2, NA_real_))
  # circumstances
  fatal <- firearm & O$offence_code %in% c("0101", "0102")
  disch <- firearm & fifelse(fatal, TRUE,
                    fifelse(O$offence_code %in% "0103", u5 < 0.8,
                    fifelse(cat %in% "weapons_offence", O$offence_code %in% "1007", u5 < num(w$discharged, 0))))
  victim <- !is.na(O$victim_id)
  injury <- disch & victim & (fatal | u6 < num(w$gunshot_injury, 0))
  identified <- !is.na(O$person_id)
  rec <- firearm & (cat %in% "weapons_offence" |
                    u7 < fifelse(identified, num(w$recovered_identified, 0), num(w$recovered_unidentified, 0)))
  ps <- num(w$stolen_if_recovered, 0); pp <- num(w$privately_made_if_recovered, 0)
  u8 <- runif(n); u9 <- runif(n)
  origin <- fifelse(!rec, NA_character_,
             fifelse(u8 < ps, "Stolen", fifelse(u8 < ps + pp, "Privately made (no serial number)", "Other or unknown origin")))
  set(O, j = "firearm_modified", value = fifelse(firearm, u9 < num(w$modified_share, 0), NA))
  set(O, j = "firearm_discharged", value = fifelse(firearm, disch, NA))
  set(O, j = "gunshot_injury", value = fifelse(firearm & victim, injury, NA))
  set(O, j = "firearm_recovered", value = fifelse(firearm, rec, NA))
  set(O, j = "firearm_origin", value = origin)
  set(O, j = "weapon_cat", value = cat)
  # robbery subtype follows the weapon: armed unless personal weapons only
  rob <- which(cat %in% "robbery")
  if (length(rob)) set(O, rob, "offence_code", fifelse(wt[rob] %in% "personal", "0502", "0501"))
  # secondary weapons offences agree with the weapon, and firearm violence can carry a possession charge
  has <- function(code) code %in% OC$offence_code
  set(O, j = "sec_weapon", value = FALSE)
  set(O, j = "pc_eligible", value = FALSE)
  if (has("1001") && has("1002")) {
    c2 <- O$offence_code2
    fx <- which(c2 %in% CS_FIREARM_CODES & !firearm); if (length(fx)) set(O, fx, "offence_code2", "1001")
    gx <- which(c2 %in% "1001" & firearm); if (length(gx)) set(O, gx, "offence_code2", "1002")
    elig <- firearm & cat %in% c("homicide", "robbery", "serious_assault", "other_person") & identified & is.na(O$offence_code2)
    u10 <- runif(n); u11 <- runif(n)
    pcg <- elig & u10 < num(w$possession_charge, 0)
    if (any(pcg)) set(O, which(pcg), "offence_code2", fifelse(u11[pcg] < 0.6, "1002", "1004"))
    set(O, j = "sec_weapon", value = pcg)
    set(O, j = "pc_eligible", value = elig)
  }
  invisible(NULL)
}

## ---------------------------------------------------------------------
## Main generator
## ---------------------------------------------------------------------
cs_generate <- function(spec) {
  spec <- cs_merge(cs_defaults(), spec)
  cs_set_seed(spec$seed)
  log <- character(0)
  note <- function(...) log <<- c(log, paste0(...))
  min_age <- as.numeric(spec$demographics$min_age %||% 10)
  yage <- as.numeric(spec$overlap$youth_age %||% 18)
  grp <- cs_groups(spec)
  ms <- spec$signals$mo_signals
  days_at <- function(t, y, f = floor) t - as.integer(f(y * 365.25))   # dob bound for age y at date t

  ## 1. Offence groups and mix ------------------------------------------
  div <- cs_divisions()
  sel <- unlist(spec$offence$divisions)
  if (length(sel)) div <- div[code %in% sprintf("%02d", as.integer(sel))]
  wts <- unlist(spec$offence$weights)
  if (length(wts)) {
    m <- match(sprintf("%02d", as.integer(names(wts))), div$code)
    div[m[!is.na(m)], w_default := as.numeric(wts[!is.na(m)])]
  }
  div <- div[w_default > 0]
  if (!nrow(div)) stop("No offence groups with a positive weight are selected.")
  if (!isTRUE(spec$offence$include_unsolved)) div[, p_unsolved := 0]
  K <- nrow(div)
  pi_all <- div$w_default / sum(div$w_default)
  OC <- cs_offences()[group %in% div$code]
  wsp <- spec$weapons
  fos <- if (isTRUE(wsp$enabled)) as.numeric(wsp$firearm_offence_share %||% 0.3) else 0
  if ("10" %in% OC$group) {
    fm <- OC$offence_code %in% CS_FIREARM_CODES
    OC[fm, w := w / sum(w) * fos]
    OC[offence_code == "1001", w := 1 - fos]
  }

  ## 2. Calendar and intensity ------------------------------------------
  start <- as.IDate(sprintf("%d-01-01", as.integer(spec$time$start_year)))
  end   <- as.IDate(sprintf("%d-12-31", as.integer(spec$time$end_year)))
  days  <- as.IDate(seq(as.Date(start), as.Date(end), by = "day"))
  nd    <- length(days)
  gk    <- cs_intensity(spec, days, div)
  N   <- as.integer(spec$size$n_incidents)
  N_u <- as.integer(round(N * sum(pi_all * div$p_unsolved)))
  N_s <- N - N_u
  pi_s <- pi_all * (1 - div$p_unsolved); pi_s <- pi_s / sum(pi_s)
  G0s  <- c(0, cumsum(as.vector(gk %*% pi_s)))

  ## 3. Offenders: candidate pool, then cohort-weighted selection within
  ##    strata of anchor year (period volume stays as specified) ---------
  n <- as.integer(spec$size$n_persons)
  if (n > N_s) { note("n_persons reduced from ", n, " to ", N_s, " (each offender needs >= 1 solved incident)"); n <- N_s }
  oc <- spec$signals$offender_concentration
  co <- spec$cohort
  dc <- as.numeric(co$prevalence_change_pct %||% 0)
  # a larger candidate pool keeps cohort-weighted inclusion probabilities below 1
  M <- max(if (dc != 0) 8L * n else 3L * n, n + 500L)
  Q <- data.table(chronic = runif(M) < (oc$chronic_share %||% 0.18))
  # Onset early and concentrated for the chronic group, later with a long
  # adult-onset tail otherwise; careers longer for the chronic group (illustrative)
  # (truncated by inversion so ages stay plausible: onset <= min age + 55, careers <= 25 / 40 years)
  Q[, onset0 := min_age + fifelse(chronic, qgamma(runif(.N) * pgamma(20, 2.5, scale = 1.6), 2.5, scale = 1.6),
                                  qgamma(runif(.N) * pgamma(55, 1.5, scale = 10), 1.5, scale = 10))]
  Q[, career_yrs := fifelse(chronic, 3 + qgamma(runif(.N) * pgamma(37, 2, scale = 6), 2, scale = 6),
                            qexp(runif(.N) * pexp(25, 1 / 4), 1 / 4))]
  Q[, anchor := cs_rday(G0s, rep(1L, .N), rep(nd, .N))]
  Q[, cs_day := as.integer(round(anchor - 1L - runif(.N) * career_yrs * 365.25))]
  y0 <- as.numeric(spec$time$start_year)
  Q[, ks_year := y0 + cs_day / 365.25]
  bref <- round(median(Q$ks_year - Q$onset0))
  s_on <- max(-5, min(5, as.numeric(co$onset_shift_per_decade %||% 0)))
  # onset = onset0 + s * (birth year - bref) / 10, solved exactly given career start
  Q[, onset_age := pmax(min_age, (onset0 + s_on * (ks_year - bref) / 10) / (1 + s_on / 10))]
  Q[, dob := start + cs_day - as.integer(round(onset_age * 365.25))]
  Q[, birth_year := year(dob)]
  Q[, ayear := year(days[anchor])]
  Q[, wc := exp(log1p(dc / 100) * (birth_year - bref))]
  st <- Q[, .N, by = ayear][order(ayear)]
  raw <- st$N * n / M; tgt <- floor(raw); rem <- n - sum(tgt)
  if (rem > 0) { o <- order(-(raw - tgt)); tgt[o[seq_len(rem)]] <- tgt[o[seq_len(rem)]] + 1L }
  Q[, pinc := 0]
  pick <- unlist(lapply(seq_len(nrow(st)), function(j) {
    ix <- which(Q$ayear == st$ayear[j])
    r <- cs_pps(Q$wc[ix], tgt[j])
    set(Q, ix, "pinc", attr(r, "p"))
    ix[r]
  }))
  pick <- sort(pick)
  Q[, selected := FALSE]; Q[pick, selected := TRUE]
  P <- Q[pick]
  P[, person_id := sprintf("P%06d", .I)]
  P[, a := pmax(1L, cs_day + 1L)]
  P[, b := pmin(nd, as.integer(round(cs_day + pmax(1, career_yrs * 365.25))) + 1L)]
  P[b < a, b := a]
  male_share <- spec$demographics$male_share %||% 0.75
  fdc <- as.numeric(co$female_share_change_per_decade %||% 0) / 100
  P[, p_fem := pmin(0.99, pmax(0.01, (1 - male_share) + fdc * (birth_year - bref) / 10))]
  P[, sex := fifelse(runif(.N) < p_fem, "Female", "Male")]
  P[, group := if (grp$enabled) cs_pick(grp$tab$label, .N, grp$tab$share * grp$tab$orr) else NA_character_]
  P[, w := rgamma(.N, shape = 1.5, rate = 1.5) * (G0s[b + 1L] - G0s[a])]
  extra <- N_s - n
  nc <- P[chronic == TRUE, .N]
  s  <- oc$offence_share %||% 0.52
  R  <- if (extra > 0) (s * N_s - nc) / extra else NA_real_
  calibrated <- is.finite(R) && R > 0 && R < 1 && nc > 0 && nc < n
  if (calibrated) {
    Wc <- P[chronic == TRUE, sum(w)]; Wn <- P[chronic == FALSE, sum(w)]
    P[chronic == TRUE, w := w * R * Wn / (Wc * (1 - R))]
  } else if (nc > 0) note("offender concentration target not reachable with these sizes (too few solved incidents per offender); left uncalibrated")
  P[, n_offences := 1L + as.integer(rmultinom(1L, extra, w / sum(w)))]
  # Latent vulnerabilities (mentioned in MO text with probability 0.5 when present)
  lat_q <- function(r) min(1, max(0, (r %||% 0) / 0.5))
  P[, mh_latent := runif(.N) < min(1, max(0, ((ms$mental_health %||% 0) - 0.01) / 0.49))]
  P[, cd_latent := runif(.N) < lat_q(ms$cognitive_disability)]
  P[, hl_latent := runif(.N) < lat_q(ms$homelessness)]
  P[, sh_latent := runif(.N) < lat_q(ms$self_harm)]
  P[, cp_latent := runif(.N) < lat_q(ms$child_protection)]
  alpha <- switch(spec$offence$specialisation %||% "moderate", versatile = 30, moderate = 6, specialised = 1, 6)
  Mx <- matrix(rgamma(n * K, shape = rep(alpha * pi_s, each = n)), n, K) + 1e-12

  ## 4. Crime occurrences ------------------------------------------------
  pidx <- rep(seq_len(n), P$n_offences)
  day  <- cs_rday(G0s, P$a[pidx], P$b[pidx])
  k    <- cs_rcat(Mx[pidx, , drop = FALSE] * gk[day, , drop = FALSE])
  I <- data.table(person_id = P$person_id[pidx], day = day, k = k)
  if (N_u > 0) {
    pi_u <- pi_all * div$p_unsolved; pi_u <- pi_u / sum(pi_u)
    G0u  <- c(0, cumsum(as.vector(gk %*% pi_u)))
    du   <- cs_rday(G0u, rep(1L, N_u), rep(nd, N_u))
    ku   <- cs_rcat(gk[du, , drop = FALSE] * matrix(pi_u, N_u, K, byrow = TRUE))
    I <- rbind(I, data.table(person_id = NA_character_, day = du, k = ku))
  }
  I[, code := div$code[k]]
  I[, against_person := div$against_person[k]]
  I[, offence_code := NA_character_]
  for (g in unique(I$code)) {
    ix <- which(I$code == g); sb <- OC[group == g]
    I[ix, offence_code := cs_pick(sb$offence_code, length(ix), sb$w)]
  }

  ## 5. Places ------------------------------------------------------------
  G <- cs_places(spec, as.integer(spec$size$n_places))
  PL <- G$places
  aff <- cs_affinity()
  I[, place_idx := NA_integer_]
  for (cd in unique(I$code)) {
    ix <- which(I$code == cd)
    I[ix, place_idx := sample.int(nrow(PL), length(ix), replace = TRUE, prob = PL$w * aff[cd, PL$place_type])]
  }

  ## Near-repeat burglary (Townsley, Homel & Chaseling 2003)
  I[, near_repeat_of := NA_integer_]
  nr <- spec$signals$near_repeat
  bix <- which(I$code == "06"); n_nr <- 0L
  if (isTRUE(nr$enabled) && length(bix) > 20) {
    bun <- bix[is.na(I$person_id[bix])]           # children are unsolved, so careers stay intact
    n_nr <- max(0L, min(as.integer(round(min(0.5, nr$share %||% 0.1) * length(bix))), length(bun)))
  }
  if (n_nr > 0) {
    child <- bun[sample.int(length(bun), n_nr)]
    parents_pool <- setdiff(bix, child)
    parent <- parents_pool[sample.int(length(parents_pool), n_nr, replace = TRUE)]
    I[child, day := pmin(nd, I$day[parent] + sample.int(as.integer(nr$max_days %||% 14L), n_nr, TRUE))]
    res <- which(PL$place_type == "Residential")
    rad <- nr$max_metres %||% 400
    new_place <- vapply(seq_len(n_nr), function(j) {
      p0 <- I$place_idx[parent[j]]
      d <- cs_metres(PL$lat[p0], PL$lon[p0], PL$lat[res], PL$lon[res])
      cand <- res[d > 0 & d <= rad]
      if (length(cand)) cand[sample.int(length(cand), 1L)] else res[d > 0][which.min(d[d > 0])]
    }, integer(1))
    I[child, place_idx := new_place]
    I[child, near_repeat_of := parent]
  }

  ## Dates, times, weapons
  tod_p <- list(night   = c(6,5,4,3,2,1,1,1,1,1,2,2,2,2,2,3,3,3,4,5,6,7,8,8),
                evening = c(3,2,2,1,1,1,1,2,2,3,3,4,4,4,4,5,5,6,7,7,7,6,5,4),
                day     = c(1,1,1,1,1,1,2,3,5,6,6,6,6,6,6,6,5,5,4,3,3,2,2,1))
  set_hours <- function(X, tod) {
    X[, hour := NA_integer_]
    for (tp in names(tod_p)) {
      ix <- which(tod == tp)
      if (length(ix)) X[ix, hour := sample.int(24L, length(ix), TRUE, prob = tod_p[[tp]]) - 1L]
    }
    X[, minute := sample.int(60L, .N, TRUE) - 1L]
  }
  I[, date := days[day]]
  set_hours(I, div$tod[I$k])
  I[, firearm := FALSE]   # set by cs_weapons() once places are known

  ## 6. Offender attributes on occurrences
  I[P, `:=`(offender_dob = i.dob, offender_sex = i.sex, offender_group = i.group, mh_latent = i.mh_latent,
            cd_latent = i.cd_latent, hl_latent = i.hl_latent, sh_latent = i.sh_latent,
            cp_latent = i.cp_latent), on = "person_id"]
  I[, offender_age := cs_age(date, offender_dob)]
  od <- P[order(dob, person_id), .(person_id, dob = as.integer(dob))]
  # Peer pick: a different offender born within +/- span years, in the same
  # youth/adult band at date t, and at least min_age
  peer_pick <- function(rows, span_y) {
    t <- as.integer(I$date[rows]); d0 <- as.integer(I$offender_dob[rows])
    yv <- I$offender_age[rows] < yage
    lo <- d0 - as.integer(span_y * 365); hi <- d0 + as.integer(span_y * 365)
    lo <- fifelse(yv, pmax(lo, days_at(t, yage) + 1L), lo)
    hi <- fifelse(yv, pmin(hi, days_at(t, min_age, ceiling)), pmin(hi, days_at(t, yage, ceiling)))
    idx <- cs_pick_by_dob(od$dob, od$person_id, lo, hi, I$person_id[rows])
    od$person_id[idx]
  }

  ## 7. Victims, relationships, victim-offender overlap -------------------
  rel_levels <- c("Intimate partner", "Family member", "Acquaintance", "Stranger", "Not stated")
  rel_mix <- rbind(`01` = c(.25, .20, .30, .20, .05), `02` = c(.25, .15, .25, .30, .05),
                   `03` = c(.15, .25, .35, .15, .10), `04` = c(.10, .10, .20, .50, .10),
                   `05` = c(.02, .03, .15, .75, .05))
  I[, victim_relationship := NA_character_]
  vix <- which(I$against_person & !is.na(I$person_id))
  for (cd in intersect(rownames(rel_mix), unique(I$code[vix]))) {
    ix <- vix[I$code[vix] == cd]
    I[ix, victim_relationship := sample(rel_levels, length(ix), TRUE, prob = rel_mix[cd, ])]
  }
  uix <- which(I$against_person & is.na(I$person_id))
  if (length(uix)) I[uix, victim_relationship := sample(c("Acquaintance", "Stranger", "Not stated"),
                                                        length(uix), TRUE, prob = c(.10, .55, .35))]
  I[, `:=`(victim_id = NA_character_, overlap_victim = FALSE)]
  rv <- spec$signals$repeat_victimisation
  rho <- rv$ipv_same_partner %||% 0.85
  dy <- which(I$victim_relationship %in% c("Intimate partner", "Family member"))
  if (length(dy)) {
    tmp <- I[dy, .(i = dy, person_id, rel = victim_relationship, date)]
    setorder(tmp, person_id, rel, date, i)
    tmp[, sq := seq_len(.N), by = .(person_id, rel)]
    tmp[, newp := sq == 1L | runif(.N) > rho]
    tmp[, kk := cumsum(newp), by = .(person_id, rel)]
    I[tmp$i, victim_id := paste0(fifelse(tmp$rel == "Intimate partner", "VP", "VF"),
                                 substring(tmp$person_id, 2), "_", tmp$kk)]
  }
  ov <- spec$overlap
  pooled_solved <- which(I$against_person & is.na(I$victim_id) & !is.na(I$person_id))
  if (isTRUE(ov$enabled) && length(pooled_solved) && n > 1) {
    youth <- I$offender_age[pooled_solved] < yage
    p <- pmin(0.95, (ov$share %||% 0) * fifelse(youth, ov$youth_multiplier %||% 1, 1))
    sv <- pooled_solved[runif(length(pooled_solved)) < p]
    if (length(sv)) {
      vid <- peer_pick(sv, 3)
      ok <- !is.na(vid)
      I[sv[ok], `:=`(victim_id = vid[ok], overlap_victim = TRUE)]
    }
  }
  oth <- which(I$against_person & is.na(I$victim_id))
  if (length(oth)) {
    lev <- switch(rv$level %||% "moderate", none = c(50, 50), low = c(5, 5),
                  moderate = c(3, 0.5), high = c(2, 0.2), c(3, 0.5))
    Mv <- as.integer(ceiling(length(oth) * lev[1]))
    vw <- rgamma(Mv, shape = lev[2], rate = lev[2])
    I[oth, victim_id := sprintf("VQ%07d", sample.int(Mv, length(oth), TRUE, prob = vw))]
  }
  # Victim attributes, drawn once at first victimisation (illustrative)
  Vall <- I[!is.na(victim_id) & !overlap_victim][order(victim_id, date)]
  V <- Vall[!duplicated(victim_id), .(victim_id, first_date = date, rel = victim_relationship, code,
                                       oa = offender_age, osex = offender_sex, ogrp = offender_group)]
  if (nrow(V)) {
    nv <- nrow(V); kind <- substr(V$victim_id, 1, 2); oa <- V$oa; u <- runif(nv)
    ftype <- fifelse(!is.na(oa) & oa < 18, fifelse(u < .65, "Parent", "Sibling"),
             fifelse(!is.na(oa) & oa >= 30,
                     fifelse(u < .25, "Child", fifelse(u < .60, "Parent", fifelse(u < .85, "Sibling", "Other family member"))),
                     fifelse(u < .50, "Parent", fifelse(u < .85, "Sibling", "Other family member"))))
    a_fam <- fifelse(ftype == "Parent", oa + runif(nv, 18, 40),
             fifelse(ftype == "Child", oa - runif(nv, 18, 35),
             fifelse(ftype == "Sibling", oa + runif(nv, -8, 8), oa + rnorm(nv, 0, 15))))
    a_ipv <- oa + rnorm(nv, 0, 4)
    sdv <- fifelse(V$rel == "Acquaintance", 4, fifelse(V$rel == "Stranger", 10, 8))
    a_peer <- oa + rnorm(nv) * sdv
    a_unk <- 15 + rgamma(nv, 3, scale = 7)
    age <- fifelse(kind == "VP", pmax(14, a_ipv), fifelse(kind == "VF", pmax(0, a_fam),
           fifelse(is.na(oa), a_unk, pmax(5, a_peer))))
    age <- pmin(95, age)
    fem <- c(`Intimate partner` = .75, `Family member` = .60, Acquaintance = .45, Stranger = .35, `Not stated` = .45)
    pf <- unname(fem[V$rel]); pf[V$code == "03"] <- 0.85
    pf <- fifelse(kind == "VP", fifelse(V$osex %in% "Male", 0.92, 0.12), pf)
    pf <- fifelse(kind == "VF" & ftype == "Parent", 0.65, pf)
    V[, sex := fifelse(runif(.N) < pf, "Female", "Male")]
    V[, dob := first_date - as.integer(round(age * 365.25 + runif(.N, 0, 364)))]
    V[, family_type := fifelse(kind == "VF", ftype, NA_character_)]
    V[, ipv_type := fifelse(kind == "VP", fifelse(runif(.N) < 0.6, "Partner", "Ex-partner"), NA_character_)]
    gv <- if (grp$enabled) cs_pick(grp$tab$label, nv, grp$tab$share * grp$tab$vrr) else rep(NA_character_, nv)
    V[, group := fifelse(kind %in% c("VP", "VF") & runif(.N) < 0.85 & !is.na(ogrp), ogrp, gv)]
  } else V <- data.table(victim_id = character(0), first_date = as.IDate(character(0)), sex = character(0),
                         dob = as.IDate(character(0)), group = character(0), family_type = character(0),
                         ipv_type = character(0), rel = character(0), code = character(0))
  I[, victim_dob := as.IDate(NA)]
  if (nrow(V)) I[V, victim_dob := i.dob, on = "victim_id"]
  ovr <- which(I$overlap_victim)
  if (length(ovr)) I[ovr, victim_dob := P$dob[match(victim_id, P$person_id)]]
  I[, victim_age := cs_age(date, victim_dob)]

  ## 8. Co-offending (Reiss 1988: more common among juveniles) ------------
  coo <- spec$co_offending
  I[, co_offender_id := NA_character_]
  elig <- which(!is.na(I$person_id) & div$co_ok[I$k])
  if (length(elig) && (coo$share %||% 0) > 0 && n > 1) {
    youth <- I$offender_age[elig] < yage
    p <- pmin(0.9, coo$share * fifelse(youth, coo$youth_multiplier %||% 1, 1))
    cs <- elig[runif(length(elig)) < p]
    if (length(cs)) {
      cid <- peer_pick(cs, 2)
      ok <- !is.na(cid) & (is.na(I$victim_id[cs]) | cid != I$victim_id[cs])
      I[cs[ok], co_offender_id := cid[ok]]
    }
  }

  ## 9. Secondary offences within the same occurrence ----------------------
  sec_map <- list(`01` = c("10", "02"), `02` = c("11", "12", "14"), `03` = c("02", "04"), `04` = c("02", "14"),
                  `05` = c("02", "10"), `06` = c("07", "11"), `07` = c("11", "06"), `08` = c("07"),
                  `09` = c("09", "10", "13"), `10` = c("09"), `11` = c("12"), `12` = c("12", "11"),
                  `13` = c("09", "13"), `14` = c("02", "04"), `15` = c("12"), `16` = c("11"), `17` = c("12"))
  I[, offence_code2 := NA_character_]
  msh <- as.numeric(spec$offence$multi_offence_share %||% 0)
  cand <- which(runif(nrow(I)) < msh)
  for (g in unique(I$code[cand])) {
    ix <- cand[I$code[cand] == g]
    opts <- intersect(sec_map[[g]], div$code)
    if (!length(opts)) next
    sg <- cs_pick(opts, length(ix))
    code2 <- character(length(ix))
    for (h in unique(sg)) {
      jj <- which(sg == h); sb <- OC[group == h]
      code2[jj] <- cs_pick(sb$offence_code, length(jj), sb$w)
      clash <- jj[code2[jj] == I$offence_code[ix[jj]]]
      for (c1 in clash) {
        alt <- sb[offence_code != I$offence_code[ix[c1]]]
        code2[c1] <- if (nrow(alt)) cs_pick(alt$offence_code, 1L, alt$w) else NA_character_
      }
    }
    I[ix, offence_code2 := code2]
  }

  ## 10. Crime-occurrence MO signals ----------------------------------------
  I[, mh_flag := !is.na(person_id) & runif(.N) < fifelse(mh_latent %in% TRUE, 0.5, 0.01)]
  I[, ad_any := !is.na(person_id) & runif(.N) < (ms$alcohol_drugs %||% 0)]
  I[, ad_alc := runif(.N) < 0.6]
  I[, `:=`(alc_flag = ad_any & ad_alc, drg_flag = ad_any & !ad_alc)]
  I[, cd_flag := cd_latent %in% TRUE & runif(.N) < 0.5]
  I[, hl_flag := hl_latent %in% TRUE & runif(.N) < 0.5]
  I[, sh_flag := sh_latent %in% TRUE & runif(.N) < 0.5]
  I[, cp_flag := cp_latent %in% TRUE & offender_age %in% (0:17) & runif(.N) < 0.5]
  I[offender_age >= 18 | is.na(offender_age), cp_flag := FALSE]
  I[, oc_flag := FALSE]
  I[, neg_flag := isTRUE(ms$hard_negatives) & !is.na(person_id) &
        !(mh_flag | ad_any | cd_flag | hl_flag | sh_flag | cp_flag) & runif(.N) < 0.05]
  I[, dv_context := victim_relationship %in% c("Intimate partner", "Family member")]
  I[, `:=`(class = "Crime", nc_code = NA_character_, subject_id = NA_character_, party2_id = NA_character_)]
  I[, description := OC$description[match(offence_code, OC$offence_code)]]

  ## 11. Non-crime (non-actioned) occurrences --------------------------------
  ncs <- spec$noncrime
  ns_share <- as.numeric(ncs$share %||% 0)
  N_nc <- if (isTRUE(ncs$enabled) && ns_share > 0 && ns_share < 0.95) as.integer(round(N * ns_share / (1 - ns_share))) else 0L
  S <- data.table(person_id = character(0), sex = character(0), dob = as.IDate(character(0)), group = character(0),
                  mh_latent = logical(0), cd_latent = logical(0), hl_latent = logical(0), sh_latent = logical(0),
                  cp_latent = logical(0))
  NC <- NULL
  if (N_nc > 0) {
    NCT <- cs_noncrime_types()
    sfs <- if (isTRUE(spec$weapons$enabled)) min(0.9, max(0, as.numeric(spec$weapons$shots_fired_share %||% 0))) else 0
    NCT[nc_code == "NC15", w := sfs / (1 - sfs) * sum(NCT[nc_code != "NC15", w])]
    t_yrs <- as.numeric(days - days[1]) / 365.25
    G0nc <- c(0, cumsum(exp(log1p((ncs$annual_pct_change %||% 0) / 100) * t_yrs) * cs_season(spec, days)))
    NC <- data.table(day = cs_rday(G0nc, rep(1L, N_nc), rep(nd, N_nc)))
    NC[, ti := sample.int(nrow(NCT), .N, TRUE, prob = NCT$w)]
    NC[, `:=`(nc_code = NCT$nc_code[ti], description = NCT$description[ti], kind = NCT$subject[ti])]
    NC[, date := days[day]]
    set_hours(NC, NCT$tod[NC$ti])
    pk <- fifelse(is.na(NCT$ptype[NC$ti]), "ANY", NCT$ptype[NC$ti])
    NC[, place_idx := NA_integer_]
    for (pt in unique(pk)) {
      ix <- which(pk == pt)
      pr <- PL$w * (if (pt == "ANY") 1 else fifelse(PL$place_type == pt, 4, 1))
      NC[ix, place_idx := sample.int(nrow(PL), length(ix), TRUE, prob = pr)]
    }
    # Subject persons: existing offenders/victims where plausible, otherwise new people
    pick_existing <- function(ids, dobs, t, a_lo, a_hi, tries = 12L) {
      out <- rep(NA_character_, length(t))
      if (!length(ids) || !length(t)) return(out)
      todo <- seq_along(t)
      for (r in seq_len(tries)) {
        if (!length(todo)) break
        j <- sample.int(length(ids), length(todo), TRUE)
        a <- cs_age(t[todo], dobs[j])
        okk <- a >= a_lo & a <= a_hi
        out[todo[okk]] <- ids[j[okk]]
        todo <- todo[!okk]
      }
      out
    }
    new_people <- function(t, age, lat = list()) {
      m <- length(t)
      if (!m) return(character(0))
      ids <- sprintf("S%07d", nrow(S) + seq_len(m))
      g <- function(nm) { v <- lat[[nm]]; if (is.null(v)) rep(FALSE, m) else rep_len(v, m) }
      S <<- rbind(S, data.table(person_id = ids, sex = fifelse(runif(m) < 0.5, "Female", "Male"),
                                dob = t - as.integer(round(age * 365.25 + runif(m, 0, 364))),
                                group = if (grp$enabled) cs_pick(grp$tab$label, m, grp$tab$share) else NA_character_,
                                mh_latent = g("mh"), cd_latent = g("cd"), hl_latent = g("hl"),
                                sh_latent = g("sh"), cp_latent = g("cp")))
      ids
    }
    NC[, `:=`(subject_id = NA_character_, party2_id = NA_character_)]
    Vp <- V[, .(victim_id, dob)]
    mhP <- P[mh_latent == TRUE]
    for (kd in setdiff(unique(NC$kind), "none")) {
      ix <- which(NC$kind == kd); t <- NC$date[ix]; m <- length(ix); r <- runif(m); sid <- rep(NA_character_, m)
      if (kd == "mh") {
        e <- which(r < 0.4); sid[e] <- pick_existing(mhP$person_id, mhP$dob, t[e], 16, 80)
        nw <- which(is.na(sid))
        sid[nw] <- new_people(t[nw], pmin(85, 18 + rgamma(length(nw), 2, scale = 12)),
                              list(mh = TRUE, sh = runif(length(nw)) < 0.3, hl = runif(length(nw)) < 0.15,
                                   cd = runif(length(nw)) < 0.05))
      } else if (kd == "welfare") {
        e1 <- which(r < 0.25); sid[e1] <- pick_existing(Vp$victim_id, Vp$dob, t[e1], 16, 95)
        e2 <- which(r >= 0.25 & r < 0.40); sid[e2] <- pick_existing(P$person_id, P$dob, t[e2], 16, 90)
        nw <- which(is.na(sid)); old <- runif(length(nw)) < 0.35
        sid[nw] <- new_people(t[nw], fifelse(old, runif(length(nw), 70, 95), runif(length(nw), 18, 69)),
                              list(mh = runif(length(nw)) < 0.15, cd = runif(length(nw)) < 0.08,
                                   hl = runif(length(nw)) < 0.05))
      } else if (kd == "missing") {
        e <- which(r < 0.2); sid[e] <- pick_existing(P$person_id, P$dob, t[e], min_age, 17)
        y <- which(is.na(sid) & r < 0.7)
        sid[y] <- new_people(t[y], runif(length(y), 12, 17.9), list(cp = runif(length(y)) < 0.4))
        nw <- which(is.na(sid)); old <- runif(length(nw)) < 0.4
        sid[nw] <- new_people(t[nw], fifelse(old, runif(length(nw), 70, 95), runif(length(nw), 18, 69)),
                              list(mh = runif(length(nw)) < 0.2))
      } else if (kd == "domestic") {
        dyi <- which(I$dv_context)
        e <- if (length(dyi)) which(r < 0.5) else integer(0)
        if (length(e)) {
          pr <- dyi[sample.int(length(dyi), length(e), TRUE)]
          sid[e] <- I$person_id[pr]; NC[ix[e], party2_id := I$victim_id[pr]]
        }
        nw <- which(is.na(sid))
        if (length(nw)) {
          sid[nw] <- new_people(t[nw], runif(length(nw), 20, 60))
          NC[ix[nw], party2_id := new_people(t[nw], runif(length(nw), 20, 60))]
        }
      } else if (kd == "moveon") {
        e <- which(r < 0.5); sid[e] <- pick_existing(P$person_id, P$dob, t[e], min_age, 40)
        nw <- which(is.na(sid))
        sid[nw] <- new_people(t[nw], runif(length(nw), 15, 40), list(hl = runif(length(nw)) < 0.4))
      } else if (kd == "referral") {
        e1 <- which(r < 0.4); sid[e1] <- pick_existing(Vp$victim_id, Vp$dob, t[e1], 16, 90)
        e2 <- which(r >= 0.4 & r < 0.7); sid[e2] <- pick_existing(P$person_id, P$dob, t[e2], min_age, 80)
        nw <- which(is.na(sid))
        sid[nw] <- new_people(t[nw], runif(length(nw), 16, 80),
                              list(mh = runif(length(nw)) < 0.3, cd = runif(length(nw)) < 0.1, hl = runif(length(nw)) < 0.2))
      } else if (kd == "warrant") {
        sid <- pick_existing(P$person_id, P$dob, t, max(min_age, 17), 80)
      }
      NC[ix, subject_id := sid]
    }
    # Vulnerability flags for subjects
    lat <- rbind(P[, .(person_id, dob, mh_latent, cd_latent, hl_latent, sh_latent, cp_latent)],
                 S[, .(person_id, dob, mh_latent, cd_latent, hl_latent, sh_latent, cp_latent)])
    NC[lat, `:=`(s_dob = i.dob, mh_latent = i.mh_latent, cd_latent = i.cd_latent, hl_latent = i.hl_latent,
                 sh_latent = i.sh_latent, cp_latent = i.cp_latent), on = c(subject_id = "person_id")]
    NC[V, s_dob := fifelse(is.na(s_dob), i.dob, s_dob), on = c(subject_id = "victim_id")]
    NC[, s_age := cs_age(date, s_dob)]
    NC[, mh_flag := kind == "mh" | (mh_latent %in% TRUE & runif(.N) < 0.5)]
    NC[, cd_flag := cd_latent %in% TRUE & runif(.N) < 0.5]
    NC[, hl_flag := hl_latent %in% TRUE & runif(.N) < fifelse(kind == "moveon", 0.8, 0.5)]
    NC[, sh_flag := sh_latent %in% TRUE & runif(.N) < fifelse(kind == "mh", 0.7, 0.5)]
    NC[, cp_flag := cp_latent %in% TRUE & s_age %in% (0:17) & runif(.N) < fifelse(kind == "missing", 1, 0.6)]
    NC[, oc_flag := kind %in% c("welfare", "missing") & s_age %in% (70:110) & runif(.N) < 0.6]
    NC[, ad_any := kind %in% c("mh", "moveon", "domestic") & !is.na(subject_id) & runif(.N) < 0.25]
    NC[, ad_alc := runif(.N) < 0.6]
    NC[, `:=`(alc_flag = ad_any & ad_alc, drg_flag = ad_any & !ad_alc)]
    NC[, neg_flag := isTRUE(ms$hard_negatives) & !is.na(subject_id) &
          !(mh_flag | ad_any | cd_flag | hl_flag | sh_flag | cp_flag | oc_flag) & runif(.N) < 0.05]
    NC[, dv_context := kind == "domestic"]
    NC[, `:=`(class = "Non-crime", code = NA_character_, offence_code = NA_character_, offence_code2 = NA_character_,
              person_id = NA_character_, co_offender_id = NA_character_, victim_id = NA_character_,
              victim_relationship = NA_character_, overlap_victim = FALSE, firearm = FALSE,
              against_person = FALSE, near_repeat_of = NA_integer_, k = NA_integer_)]
  }

  ## 12. All occurrences, sorted chronologically with IDs ---------------------
  keep <- c("class", "day", "date", "hour", "minute", "k", "code", "offence_code", "offence_code2", "nc_code",
            "description", "person_id", "co_offender_id", "victim_id", "victim_relationship", "overlap_victim",
            "subject_id", "party2_id", "place_idx", "near_repeat_of", "firearm", "against_person",
            "mh_flag", "alc_flag", "drg_flag", "ad_any", "cd_flag", "hl_flag", "sh_flag", "cp_flag", "oc_flag",
            "neg_flag", "dv_context", "offender_age", "offender_sex", "offender_group", "victim_age", "s_age")
  kI <- intersect(keep, names(I))
  O <- if (!is.null(NC)) rbind(I[, ..kI], NC[, intersect(keep, names(NC)), with = FALSE], fill = TRUE) else I[, ..kI]
  for (cl in setdiff(keep, names(O))) set(O, j = cl, value = NA)
  O[, row0 := .I]
  setorder(O, date, hour, minute, row0)
  O[, incident_id := sprintf("I%07d", .I)]
  remap <- integer(nrow(O)); remap[O$row0] <- seq_len(nrow(O))
  O[, near_repeat_of := fifelse(is.na(near_repeat_of), NA_character_, sprintf("I%07d", remap[near_repeat_of]))]
  O[, c("place_id", "lat", "lon", "place_type", "area_id", "disadv_quintile", "scene_keyword",
        "location_type", "suburb", "district", "region", "in_precinct", "area_type") :=
      PL[place_idx, .(place_id, lat, lon, place_type, area_id, disadv_quintile, scene_keyword,
                      location_type, suburb, district, region, in_precinct, area_type)]]
  # Keep offence subtypes consistent with the place they were assigned to
  O[class == "Crime" & code %in% "06", offence_code := fifelse(place_type == "Residential", "0601", "0602")]
  O[class == "Crime" & offence_code %in% "0701" & !(scene_keyword %in% c("Shop", "Shopping area")), offence_code := "0704"]
  O[!is.na(offence_code2) & offence_code2 == offence_code, offence_code2 := NA_character_]
  # Weapons (robbery subtype follows the weapon; firearm violence may add a possession charge)
  if (isTRUE(spec$weapons$enabled)) {
    cs_weapons(O, spec, OC, as.integer(spec$time$start_year), as.integer(spec$time$end_year))
  } else {
    O[, `:=`(weapon_type = NA_character_, p_handgun = NA_real_, firearm_modified = NA, firearm_discharged = NA,
             gunshot_injury = NA, firearm_recovered = NA, firearm_origin = NA_character_, weapon_cat = NA_character_,
             sec_weapon = FALSE, pc_eligible = FALSE)]
  }
  O[!is.na(offence_code2) & offence_code2 == offence_code, offence_code2 := NA_character_]
  O[class == "Crime", description := OC$description[match(offence_code, OC$offence_code)]]

  ## 13. MO text, timing ----------------------------------------------------
  for (cl in c("mh_flag", "alc_flag", "drg_flag", "ad_any", "cd_flag", "hl_flag", "sh_flag", "cp_flag", "oc_flag",
               "neg_flag", "dv_context", "firearm", "overlap_victim", "against_person"))
    set(O, which(is.na(O[[cl]])), cl, FALSE)
  O[, status := fifelse(class == "Non-crime", "Non-crime",
                        fifelse(is.na(person_id), "No offender identified", "Offender identified"))]
  want_extract <- spec$layout %in% c("extract", "both")
  want_flat <- spec$layout %in% c("flat", "both")
  if (isTRUE(spec$fields$mo_text) || want_extract) O[, mo_text := cs_mo_text(O)]
  nO <- nrow(O)
  O[, start_sec := as.numeric(as.POSIXct(as.Date(date), tz = "UTC")) + hour * 3600 + minute * 60]
  # Reporting delay in days (illustrative): long tails for sexual offences, discovery lags for property crime
  dl <- fifelse(O$class == "Non-crime", runif(nO, 0, 0.05),
        fifelse(O$code %in% "03", pmin(rlnorm(nO, log(10), 2), 365 * 30),
        fifelse(O$code %in% c("06", "07", "11"), rexp(nO, 1 / 0.7),
        fifelse(O$code %in% "08", rexp(nO, 1 / 10), rexp(nO, 1 / 0.05)))))
  hasend <- O$code %in% c("06", "07", "11") & runif(nO) < 0.5
  O[, end_sec := fifelse(hasend, start_sec + runif(.N, 1, 48) * 3600, NA_real_)]
  O[, reported_sec := pmax(start_sec + dl * 86400, fifelse(is.na(end_sec), -Inf, end_sec + 600))]

  ## Clean ground truth (before any data-quality problems are injected)
  truth <- O[, .(incident_id, class, person_id, co_offender_id, true_date = date, code, offence_code, offence_code2,
                 nc_code, place_idx, victim_id, victim_relationship, overlap_victim, offender_age, victim_age,
                 subject_id, party2_id, against_person, mh_flag, alc_flag, drg_flag, ad_any, cd_flag, hl_flag,
                 sh_flag, cp_flag, oc_flag, neg_flag, dv_context, area_type, weapon_cat, weapon_type, firearm,
                 p_handgun, firearm_modified, firearm_discharged, gunshot_injury, firearm_recovered, firearm_origin,
                 sec_weapon, pc_eligible)]

  ## 14. Person registry and home addresses -----------------------------------
  PERS <- rbindlist(list(
    P[, .(person_id, sex, dob, group, origin = "offender", chronic, onset_age, career_yrs, birth_year,
          mh_latent, cd_latent, hl_latent, sh_latent, cp_latent)],
    if (nrow(V)) V[, .(person_id = victim_id, sex, dob, group, origin = "victim", chronic = NA, onset_age = NA_real_,
          career_yrs = NA_real_, birth_year = year(dob), mh_latent = FALSE, cd_latent = FALSE,
          hl_latent = FALSE, sh_latent = FALSE, cp_latent = FALSE)],
    if (nrow(S)) S[, .(person_id, sex, dob, group, origin = "subject", chronic = NA, onset_age = NA_real_,
          career_yrs = NA_real_, birth_year = year(dob), mh_latent, cd_latent, hl_latent, sh_latent, cp_latent)]),
    use.names = TRUE)
  res <- which(PL$place_type == "Residential"); if (!length(res)) res <- seq_len(nrow(PL))
  PERS[, home1 := NA_integer_]
  io <- which(PERS$origin == "offender"); ie <- which(PERS$origin != "offender")
  if (length(io)) PERS[io, home1 := res[sample.int(length(res), length(io), TRUE, prob = exp(0.3 * (3 - PL$disadv_quintile[res])))]]
  if (length(ie)) PERS[ie, home1 := res[sample.int(length(res), length(ie), TRUE)]]
  dyv <- which(substr(PERS$person_id, 1, 2) %in% c("VP", "VF"))
  if (length(dyv)) {
    offid <- paste0("P", sub("_.*$", "", substring(PERS$person_id[dyv], 3)))
    shr <- runif(length(dyv)) < 0.6
    PERS[dyv[shr], home1 := PERS$home1[match(offid[shr], PERS$person_id)]]
  }
  PERS[, moved := runif(.N) < 0.25]
  PERS[, move_day := fifelse(moved, as.integer(start) + sample.int(nd, .N, TRUE) - 1L, NA_integer_)]
  PERS[, home2 := fifelse(moved, res[sample.int(length(res), .N, TRUE)], NA_integer_)]
  PERS[, from1 := start - sample.int(5L * 365L, .N, TRUE)]

  ## 15. Data-quality injection (with ground truth) -----------------------------
  dq <- spec$data_quality
  QA <- data.table(incident_id = character(0), person_id = character(0), error_type = character(0),
                   column = character(0), true_value = character(0))
  IDT <- data.table(person_id = character(0), true_person_id = character(0))
  idf <- (dq$id_fragmentation_pct %||% 0) / 100
  if (idf > 0) {
    ix <- which(!is.na(O$person_id) & runif(nO) < idf)
    if (length(ix)) {
      IDT <- data.table(person_id = sprintf("P9%05d", seq_along(ix)), true_person_id = O$person_id[ix])
      QA <- rbind(QA, data.table(incident_id = O$incident_id[ix], person_id = NA_character_, error_type = "id_fragmentation",
                                 column = "person_id", true_value = O$person_id[ix]))
      O[ix, person_id := IDT$person_id]
      ali <- PERS[IDT, on = c(person_id = "true_person_id")]
      ali[, `:=`(person_id = i.person_id, dob = dob + sample(-31:31, .N, TRUE), origin = "alias", moved = FALSE,
                 move_day = NA_integer_, home2 = NA_integer_)]
      ali[, i.person_id := NULL]
      ali[, c("chronic", "mh_latent", "cd_latent", "hl_latent", "sh_latent", "cp_latent") := NA]
      PERS <- rbind(PERS, ali[, names(PERS), with = FALSE])
    }
  }
  O[, coord_missing := FALSE]
  mp <- (dq$missing_pct %||% 0) / 100
  if (mp > 0) {
    for (cl in c("hour", "place_type", "victim_relationship", "victim_age", "offender_age", "lat")) {
      pm <- if (identical(dq$missing_mechanism, "MAR"))
        mp * fifelse(O$status == "Offender identified", 0.75, 2) else rep(mp, nO)
      ix <- which(!is.na(O[[cl]]) & runif(nO) < pm)
      if (!length(ix)) next
      QA <- rbind(QA, data.table(incident_id = O$incident_id[ix], person_id = NA_character_, error_type = "missing",
                                 column = cl, true_value = as.character(O[[cl]][ix])))
      set(O, ix, cl, NA)
      if (cl == "lat") { set(O, ix, "lon", NA); set(O, ix, "coord_missing", TRUE) }
      if (cl == "place_type") set(O, ix, "scene_keyword", NA)
    }
    pg <- which(runif(nrow(PERS)) < mp / 2)
    if (length(pg)) {
      QA <- rbind(QA, data.table(incident_id = NA_character_, person_id = PERS$person_id[pg], error_type = "missing",
                                 column = "sex", true_value = PERS$sex[pg]))
      PERS[pg, sex := NA_character_]
    }
  }
  O[, date_recorded := date]
  de <- (dq$date_error_pct %||% 0) / 100
  if (de > 0) {
    ix <- which(mday(O$date) <= 12L & mday(O$date) != month(O$date) & runif(nO) < de)
    if (length(ix)) {
      QA <- rbind(QA, data.table(incident_id = O$incident_id[ix], person_id = NA_character_, error_type = "date_error",
                                 column = "date", true_value = as.character(O$date[ix])))
      bad1900 <- runif(length(ix)) < 0.1
      O[ix, date_recorded := as.IDate(sprintf("%d-%02d-%02d", year(date), mday(date), month(date)))]
      O[ix[bad1900], date_recorded := as.IDate("1900-01-01")]
    }
  }
  O[, rec_start_sec := as.numeric(as.POSIXct(as.Date(date_recorded), tz = "UTC")) + fifelse(is.na(hour), 0, hour * 3600 + minute * 60)]
  dup <- (dq$duplicate_pct %||% 0) / 100
  dup_ix <- integer(0)
  if (dup > 0) {
    dup_ix <- which(runif(nO) < dup)
    if (length(dup_ix))
      QA <- rbind(QA, data.table(incident_id = O$incident_id[dup_ix], person_id = NA_character_,
                                 error_type = "duplicate_row", column = "(row)", true_value = "1 record"))
  }

  ## 16. Shared lookups -----------------------------------------------------
  dvall <- cs_divisions(); OCall <- cs_offences(); NCT <- cs_noncrime_types(); iccs_lab <- cs_iccs_labels()
  codes_ref <- rbind(
    OCall[, .(offence_code, description, offence_group_code = group,
              offence_group = dvall$label[match(group, dvall$code)],
              anzsoc2023_division = group, iccs_section = dvall$iccs[match(group, dvall$code)])],
    NCT[, .(offence_code = nc_code, description, offence_group_code = NA_character_, offence_group = "Non-crime",
            anzsoc2023_division = NA_character_, iccs_section = NA_character_)])
  codes_ref[, iccs_section_label := unname(iccs_lab[iccs_section])]
  O[, offence_group := dvall$label[match(code, dvall$code)]]
  fmt_dt <- function(x) fifelse(is.na(x), NA_character_, format(as.POSIXct(x, origin = "1970-01-01", tz = "UTC"), "%Y-%m-%d %H:%M:%S"))
  victim_set <- unique(c(O$victim_id[!is.na(O$victim_id)]))
  pop <- cs_population(spec, grp)
  sig_ev <- spec$signals$policy_events
  pev <- if (length(sig_ev)) rbindlist(lapply(sig_ev, function(ev) data.table(
    date = as.character(ev$date), end_date = as.character(ev$end_date %||% ""),
    label = as.character(ev$label %||% ""), effect = as.character(ev$effect %||% "level"),
    level_pct = as.numeric(ev$level_pct %||% 0), slope_pct = as.numeric(ev$slope_pct %||% 0),
    ramp_months = as.numeric(ev$ramp_months %||% 0),
    divisions = paste(sprintf("%02d", as.integer(unlist(ev$divisions))), collapse = ";")))) else NULL
  OU <- O                                  # one row per occurrence (before duplication)
  units <- unlist(spec$units)
  f <- spec$fields
  out <- list()

  ## 17. Flat, analysis-ready layout -------------------------------------------
  if (want_flat) {
    FI <- O[, .(incident_id, occurrence_class = class, occurrence_type = description, date = date_recorded,
                year = year(date_recorded), hour, offence_code, offence_group_code = code, offence_group,
                n_offences = fifelse(class == "Crime", 1L + !is.na(offence_code2), 0L), status,
                person_id, co_offender_id, offender_age,
                age_group = fifelse(is.na(offender_age), NA_character_, fifelse(offender_age < 18L, "Youth (<18)", "Adult (18+)")),
                offender_sex, offender_group, place_id, place_type, lat, lon, area_id, area_type, disadv_quintile, near_repeat_of,
                victim_id, victim_relationship, victim_age,
                victim_is_offender = !is.na(victim_id) & victim_id %chin% P$person_id, subject_id)]
    if (isTRUE(spec$weapons$enabled) && isTRUE(f$weapons %||% TRUE))
      FI <- cbind(FI, O[, .(weapon_type, firearm = fifelse(class == "Crime", firearm, NA), firearm_modified,
                            firearm_discharged, gunshot_injury, firearm_recovered, firearm_origin)])
    if ("mo_text" %in% names(O) && isTRUE(f$mo_text))
      FI <- cbind(FI, O[, .(mo_text, mh_flag, alc_flag, drg_flag, cd_flag, hl_flag, sh_flag, cp_flag, oc_flag, neg_flag, dv_context)])
    drop <- character(0)
    if (!isTRUE(f$time_of_day)) drop <- c(drop, "hour")
    if (!isTRUE(f$offence_type)) drop <- c(drop, "offence_code", "offence_group_code", "offence_group", "occurrence_type")
    if (!isTRUE(f$outcome)) drop <- c(drop, "status")
    if (!isTRUE(f$offender_demographics)) drop <- c(drop, "offender_age", "age_group", "offender_sex", "offender_group")
    if (!grp$enabled) drop <- c(drop, "offender_group")
    if (!isTRUE(f$location)) drop <- c(drop, "place_id", "place_type", "lat", "lon", "area_id", "area_type", "disadv_quintile", "near_repeat_of")
    if (!any(O$against_person)) drop <- c(drop, "victim_id", "victim_relationship", "victim_age", "victim_is_offender")
    if (!isTRUE(f$victim_relationship)) drop <- c(drop, "victim_relationship")
    if (!isTRUE(f$victim_demographics)) drop <- c(drop, "victim_age")
    if (!(coo$share %||% 0) > 0) drop <- c(drop, "co_offender_id")
    if (N_nc == 0) drop <- c(drop, "subject_id")
    drop <- intersect(unique(drop), names(FI)); if (length(drop)) FI[, (drop) := NULL]
    if (length(dup_ix)) { FI <- rbind(FI, FI[dup_ix]); setorder(FI, incident_id) }
    out$flat <- list(incidents = FI)
    roles <- rbind(OU[!is.na(person_id), .(person_id, incident_id, d = date_recorded, code)],
                   OU[!is.na(co_offender_id), .(person_id = co_offender_id, incident_id, d = date_recorded, code)])
    if ("offender" %in% units && nrow(roles)) {
      agg <- roles[, .(n_offences_recorded = .N, first_offence = min(d), last_offence = max(d),
                       n_offence_groups = uniqueN(code)), by = person_id]
      Off <- PERS[agg, on = "person_id"][, .(person_id, sex, dob, birth_year = year(dob), group,
                                             chronic_latent = chronic, n_offences_recorded, first_offence,
                                             last_offence, n_offence_groups, ever_victim = person_id %chin% victim_set)]
      if (!grp$enabled) Off[, group := NULL]
      if (!isTRUE(f$offender_demographics)) Off[, c("sex", "dob", "birth_year") := NULL]
      setorder(Off, person_id)
      out$flat$offenders <- Off
    }
    if ("victim" %in% units && length(victim_set)) {
      vr <- OU[!is.na(victim_id), .(n_victimisations = .N, first_victimisation = min(date_recorded),
                                    last_victimisation = max(date_recorded)), by = .(person_id = victim_id)]
      Vic <- PERS[vr, on = "person_id"][, .(person_id, sex, dob, birth_year = year(dob), group, n_victimisations,
                                             first_victimisation, last_victimisation, is_offender = person_id %chin% P$person_id)]
      if (!grp$enabled) Vic[, group := NULL]
      if (!isTRUE(f$victim_demographics)) Vic[, c("sex", "dob", "birth_year") := NULL]
      setorder(Vic, person_id)
      out$flat$victims <- Vic
    }
    if ("place" %in% units) {
      out$flat$places <- PL[, .(place_id, lat, lon, place_type, scene_keyword, area_id, area_type, suburb, district, region,
                                disadv_quintile, in_precinct)]
      yrs <- as.integer(spec$time$start_year):as.integer(spec$time$end_year)
      py <- truth[class == "Crime", .N, by = .(place_id = PL$place_id[place_idx], year = year(true_date))]
      py <- py[CJ(place_id = PL$place_id, year = yrs), on = c("place_id", "year")]
      py[is.na(N), N := 0L]; setnames(py, "N", "n_crimes")
      out$flat$place_year_counts <- py
      am <- truth[, .(n_crimes = sum(class == "Crime"), n_noncrime = sum(class == "Non-crime")),
                  by = .(area_id = PL$area_id[place_idx], year_month = format(true_date, "%Y-%m"))]
      am <- am[CJ(area_id = G$areas$area_id, year_month = unique(format(days, "%Y-%m"))), on = c("area_id", "year_month")]
      am[is.na(n_crimes), n_crimes := 0L]; am[is.na(n_noncrime), n_noncrime := 0L]
      out$flat$area_month_counts <- am
      out$flat$areas <- G$areas[, .(area_id, area_row, area_col, area_type, suburb, district, region, disadv_quintile)]
    }
    if ("population" %in% units) out$flat$population <- if (grp$enabled) pop else pop[, !"group"]
    out$flat$offence_codes <- codes_ref
  }

  ## 18. Relational police-extract layout ----------------------------------------
  if (want_extract) {
    OccId <- function(x) 10000000L + match(x, truth$incident_id)
    PerId <- function(x) 20000000L + match(x, PERS$person_id)
    rec <- as.numeric(spec$recording$flag_completeness %||% 0.6)
    yes <- function(x) fifelse(x & runif(length(x)) < rec, "Yes", NA_character_)
    Occ <- OU[, .(OccurrenceId = OccId(incident_id),
                  OccurrenceStartDate = fmt_dt(rec_start_sec),
                  OccurrenceEndDate = fmt_dt(end_sec),
                  ReportedDate = fmt_dt(reported_sec),
                  OccurrenceType = description,
                  FirearmInvolved = yes(firearm), AlcoholInvolved = yes(alc_flag),
                  DrugsInvolved = yes(drg_flag | code %in% "09"), DVIndicator = yes(dv_context),
                  RelatedtoLicencedPremises = fifelse(is.na(place_type), NA_character_,
                    fifelse(place_type == "Licensed venue" | (in_precinct & code %in% c("02", "12")), "Yes", "No or undetermined")),
                  SceneKeyword = scene_keyword,
                  OccurrenceOutcome = fifelse((status == "Offender identified" | (class == "Non-crime" & !is.na(subject_id))) &
                                                runif(.N) < rec, 1L, NA_integer_))]
    # Offences: primary + secondary offence, one row per offender (incl. co-offender)
    ORX <- rbind(OU[class == "Crime", .(incident_id, offence_code, offender = person_id, victim_id)],
                 OU[class == "Crime" & !is.na(offence_code2), .(incident_id, offence_code = offence_code2, offender = person_id, victim_id)])
    COI <- OU[!is.na(co_offender_id), .(incident_id, co = co_offender_id)]
    ORco <- merge(ORX[!is.na(offender)], COI, by = "incident_id", sort = FALSE)
    ORco[, `:=`(offender = co, co = NULL)]
    OFF <- rbind(ORX, ORco)
    OFF[, grpc := substr(offence_code, 1, 2)]
    OFF[, victim_id := fifelse(grpc %in% dvall$code[dvall$against_person], victim_id, NA_character_)]
    OFF[OU, d := i.date, on = "incident_id"]
    OFF[PERS, odob := i.dob, on = c(offender = "person_id")]
    OFF[, oage := cs_age(d, odob)]
    solved <- !is.na(OFF$offender); pers <- OFF$grpc %in% c("01", "02", "03", "04", "05"); u <- runif(nrow(OFF))
    OFF[, ClearedType := fifelse(solved, fifelse(pers & u < 0.05, "Crime: Withdrawn", "Crime: Solved"),
                         fifelse(pers & u < 0.08, "Crime: Withdrawn", fifelse(u > 0.93, "Crime: Unfounded", "Crime: Unsolved")))]
    act <- rep(NA_character_, nrow(OFF))
    sv <- OFF$ClearedType == "Crime: Solved"
    yth <- sv & OFF$oage %in% (0:17)
    trf <- sv & !yth & OFF$grpc %in% c("12", "13")
    drg <- sv & !yth & OFF$offence_code %in% c("0901", "0902")
    oth <- sv & !yth & !trf & !drg
    act[yth] <- sample(c("Caution - youth", "Restorative justice conference", "Notice to appear", "Arrested"), sum(yth), TRUE, prob = c(.35, .1, .3, .25))
    act[trf] <- sample(c("Infringement notice", "Notice to appear", "Arrested"), sum(trf), TRUE, prob = c(.55, .3, .15))
    act[drg] <- sample(c("Drug diversion", "Notice to appear", "Arrested"), sum(drg), TRUE, prob = c(.3, .45, .25))
    act[oth] <- sample(c("Notice to appear", "Arrested", "Caution - adult", "Warrant issued"), sum(oth), TRUE, prob = c(.5, .42, .05, .03))
    act[OFF$ClearedType == "Crime: Withdrawn"] <- "Victim withdrew complaint"
    OFF[, OffenderActionStatus := act]
    NCR <- OU[class == "Non-crime", .(incident_id, offence_code = nc_code)]
    NCR[, ClearedType := sample(c("Non-crime: finalised", "Non-crime: no further action", "Non-crime: unfounded"), .N, TRUE, prob = c(.8, .15, .05))]
    NCR[, OffenderActionStatus := NCT$action[match(offence_code, NCT$nc_code)]]
    OT <- rbind(OFF[, .(incident_id, offence_code, ClearedType, OffenderActionStatus, offender, victim_id)],
                NCR[, .(incident_id, offence_code, ClearedType, OffenderActionStatus, offender = NA_character_, victim_id = NA_character_)])
    OT[codes_ref, `:=`(Description = i.description, OffenceGroup = i.offence_group,
                       ANZSOC2023Division = i.anzsoc2023_division, ICCSSection = i.iccs_section), on = "offence_code"]
    setorder(OT, incident_id, offender, na.last = TRUE)
    OT <- OT[, .(OffenceId = 40000001L + .I - 1L, OccurrenceId = OccId(incident_id), OffenceCode = offence_code, Description,
                 OffenceGroup, ANZSOC2023Division, ICCSSection, ClearedType, OffenderActionStatus,
                 OffenderId = PerId(offender), VictimId = PerId(victim_id))]
    MOt <- OU[, .(incident_id, LocationType = fifelse(is.na(scene_keyword), NA_character_, location_type), MOText = mo_text)]
    if (length(dup_ix)) MOt <- rbind(MOt, MOt[dup_ix])
    setorder(MOt, incident_id)
    MOt <- MOt[, .(MOId = 50000001L + .I - 1L, OccurrenceId = OccId(incident_id), LocationType, MOText)]
    Pers <- PERS[, .(PersonId = PerId(person_id), BirthMonthYearDate = format(dob, "%Y-%m-01"),
                     Gender = fifelse(is.na(sex), "U", fifelse(sex == "Female", "F", "M")), PopulationGroup = group)]
    if (!grp$enabled) Pers[, PopulationGroup := NULL]
    Addr <- PL[, .(AddressId = 30000001L + .I - 1L, Latitude = lat, Longitude = lon, Suburb = suburb, District = district,
                   Region = region, AreaType = area_type, AreaDisadvantageQuintile = disadv_quintile,
                   InEntertainmentPrecinct = fifelse(in_precinct, "Y", "N"))]
    LOA <- OU[, .(incident_id, AddressId = 30000000L + place_idx, coord_missing)]
    um <- which(LOA$coord_missing)
    if (length(um)) {
      extra_addr <- Addr[LOA$AddressId[um] - 30000000L]
      extra_addr[, `:=`(AddressId = 30000001L + nrow(Addr) + seq_along(um) - 1L, Latitude = NA_real_, Longitude = NA_real_)]
      LOA[um, AddressId := extra_addr$AddressId]
      Addr <- rbind(Addr, extra_addr)
    }
    LOA <- LOA[, .(OccurrenceAddressInvId = 60000001L + .I - 1L, OccurrenceId = OccId(incident_id), AddressId)]
    LPA <- rbind(PERS[, .(person_id, AddressId = 30000000L + home1, from = from1,
                          to = fifelse(moved, as.IDate(move_day), as.IDate(NA)))],
                 PERS[moved == TRUE, .(person_id, AddressId = 30000000L + home2, from = as.IDate(move_day), to = as.IDate(NA))])
    setorder(LPA, person_id, from)
    LPA <- LPA[, .(PersonAddressAssocId = 70000001L + .I - 1L, PersonId = PerId(person_id), AddressId,
                   EffectiveFromDate = format(from), EffectiveToDate = format(to))]
    # Relationships between persons (mirrored, as in police systems)
    yrs_back <- function(d, lo, hi) d - as.integer(runif(length(d), lo, hi) * 365.25)
    RL <- list()
    if (nrow(V)) {
      ip <- V[!is.na(ipv_type)]
      if (nrow(ip)) RL$ipv <- data.table(p1 = paste0("P", sub("_.*$", "", substring(ip$victim_id, 3))), p2 = ip$victim_id,
                                        t12 = ip$ipv_type, t21 = ip$ipv_type, from = yrs_back(ip$first_date, 0.5, 8),
                                        to = fifelse(ip$ipv_type == "Ex-partner", yrs_back(ip$first_date, 0, 1), as.IDate(NA)))
      fm <- V[!is.na(family_type)]
      if (nrow(fm)) {
        inv <- c(Parent = "Child", Child = "Parent", Sibling = "Sibling", `Other family member` = "Other family member")
        RL$fam <- data.table(p1 = paste0("P", sub("_.*$", "", substring(fm$victim_id, 3))), p2 = fm$victim_id,
                             t12 = unname(inv[fm$family_type]), t21 = fm$family_type,
                             from = yrs_back(fm$first_date, 1, 15), to = as.IDate(NA))
      }
    }
    pair_rows <- function(a, b, typ, d) {
      if (!length(a)) return(NULL)
      x <- data.table(p1 = pmin(a, b), p2 = pmax(a, b), d = d)[order(d)][!duplicated(paste(p1, p2))]
      data.table(p1 = x$p1, p2 = x$p2, t12 = typ, t21 = typ, from = x$d, to = as.IDate(NA))
    }
    ct <- truth[!is.na(co_offender_id)]
    RL$co <- pair_rows(ct$person_id, ct$co_offender_id, "Associate", ct$true_date)
    aq <- truth[victim_relationship %in% "Acquaintance" & !is.na(person_id) & !is.na(victim_id)]
    RL$acq <- pair_rows(aq$person_id, aq$victim_id, "Acquaintance, social", yrs_back(aq$true_date, 0, 3))
    dd <- truth[class == "Non-crime" & !is.na(subject_id) & !is.na(party2_id) & startsWith(party2_id, "S")]
    RL$dom <- pair_rows(dd$subject_id, dd$party2_id, "Partner", yrs_back(dd$true_date, 0.5, 6))
    RLx <- rbindlist(RL, use.names = TRUE)
    if (nrow(RLx)) {
      RLm <- rbind(RLx[, .(p1, p2, type = t12, from, to)], RLx[, .(p1 = p2, p2 = p1, type = t21, from, to)])
      RLm <- RLm[!duplicated(RLm[, .(p1, p2, type)])]
      setorder(RLm, p1, p2, type)
      PR <- RLm[, .(PersonRelationshipId = 90000001L + .I - 1L, Person1Id = PerId(p1), Person2Id = PerId(p2),
                    RelationshipType = type, EffectiveFromDate = format(from), EffectiveToDate = format(to))]
    } else PR <- data.table(PersonRelationshipId = integer(0), Person1Id = integer(0), Person2Id = integer(0),
                            RelationshipType = character(0), EffectiveFromDate = character(0), EffectiveToDate = character(0))
    LOP <- rbind(OU[!is.na(person_id), .(incident_id, person_id, Victim = 0L, Offender = 1L, InvolvementType = "Offender")],
                 OU[!is.na(co_offender_id), .(incident_id, person_id = co_offender_id, Victim = 0L, Offender = 1L, InvolvementType = "Offender")],
                 OU[!is.na(victim_id), .(incident_id, person_id = victim_id, Victim = 1L, Offender = 0L, InvolvementType = "Victim")],
                 OU[!is.na(subject_id), .(incident_id, person_id = subject_id, Victim = 0L, Offender = 0L, InvolvementType = "Subject")],
                 OU[!is.na(party2_id), .(incident_id, person_id = party2_id, Victim = 0L, Offender = 0L, InvolvementType = "Party")])
    LOP[OU, sd := i.rec_start_sec, on = "incident_id"]
    setorder(LOP, incident_id, -Offender, person_id)
    LOP <- LOP[, .(OccurrencePersonInvId = 80000001L + .I - 1L, OccurrenceId = OccId(incident_id), PersonId = PerId(person_id),
                   Victim, Offender, InvolvementType, OccurrenceStartDate = fmt_dt(sd))]
    PopX <- pop[, .(Year = year, Age = age, Sex = fifelse(sex == "Female", "F", "M"), PopulationGroup = group, Population = population)]
    if (!grp$enabled) PopX[, PopulationGroup := NULL]
    yn <- function(x) fifelse(is.na(x), NA_character_, fifelse(x, "Y", "N"))
    Wpn <- if (isTRUE(spec$weapons$enabled))
      OU[!is.na(weapon_type) & weapon_type != "No weapon",
         .(incident_id, weapon_type, firearm, firearm_modified, firearm_discharged, gunshot_injury, firearm_recovered, firearm_origin)]
    else NULL
    if (!is.null(Wpn)) {
      setorder(Wpn, incident_id)
      Wpn <- Wpn[, .(WeaponId = 55000001L + .I - 1L, OccurrenceId = OccId(incident_id), WeaponType = weapon_type,
                     Firearm = yn(firearm), FirearmModified = yn(firearm_modified), Discharged = yn(firearm_discharged),
                     GunshotInjury = yn(gunshot_injury), Recovered = yn(firearm_recovered), FirearmOrigin = firearm_origin)]
    }
    out$extract <- list(Occurrence = Occ, OffenceType = OT, ModusOperandi = MOt, Weapon = Wpn, Person = Pers, Address = Addr,
                        PersonRelationship = PR, LinkOccurrencePerson = LOP, LinkOccurrenceAddress = LOA,
                        LinkPersonAddress = LPA, Population = PopX,
                        OffenceCode = codes_ref[, .(OffenceCode = offence_code, Description = description,
                                                    OffenceGroup = offence_group, ANZSOC2023Division = anzsoc2023_division,
                                                    ICCSSection = iccs_section, ICCSSectionLabel = iccs_section_label)])
    out$extract <- Filter(Negate(is.null), out$extract)
  }

  ## 19. Ground truth tables ------------------------------------------------------
  tr_out <- list()
  if ("mo_text" %in% names(O)) {
    lab <- truth[, .(incident_id, mh = mh_flag, alcohol = alc_flag, drugs = drg_flag, cognitive_disability = cd_flag,
                     homelessness = hl_flag, self_harm = sh_flag, child_protection = cp_flag,
                     older_confused = oc_flag, negated_mention = neg_flag, dv_context)]
    if (want_extract) lab[, OccurrenceId := 10000000L + .I]
    tr_out$mo_labels <- lab
  }
  pl <- PERS[, .(person_id, origin, chronic_latent = chronic, onset_age = round(onset_age, 2),
                 career_years = round(career_yrs, 2), birth_year, mh_latent, cd_latent, hl_latent, sh_latent, cp_latent)]
  if (want_extract) pl[, PersonId := 20000000L + .I]
  tr_out$person_latent <- pl
  if (!is.null(pev)) tr_out$policy_events <- pev
  if (nrow(QA)) {
    if (want_extract) QA[, `:=`(OccurrenceId = 10000000L + match(incident_id, truth$incident_id),
                                PersonId = 20000000L + match(person_id, PERS$person_id))]
    tr_out$qa_truth <- QA
  }
  if (nrow(IDT)) {
    if (want_extract) IDT[, `:=`(PersonId = 20000000L + match(person_id, PERS$person_id),
                                 TruePersonId = 20000000L + match(true_person_id, PERS$person_id))]
    tr_out$id_truth <- IDT
  }
  out$truth <- tr_out

  attr(out, "truth") <- list(incidents = truth, persons = P, pool = Q, places = PL, div = div, pi_all = pi_all,
                             days = days, gk = gk, N_target = N, N_nc = N_nc, calibrated = calibrated, bref = bref,
                             grp = grp, victims = V, registry = PERS, population = pop, sec_map = sec_map,
                             yage = yage, min_age = min_age)
  attr(out, "spec") <- spec
  attr(out, "log") <- log
  out
}

## ---------------------------------------------------------------------
## Verification: does the data show what the spec asked for?
## ---------------------------------------------------------------------
cs_verify <- function(out, spec = attr(out, "spec")) {
  # Tolerances widen with sampling error, so small datasets are not failed
  # for noise; checks that cannot be assessed are reported with pass = NA.
  tr <- attr(out, "truth"); TT <- tr$incidents; sig <- spec$signals
  CR <- TT[class == "Crime"]
  chk <- list()
  add <- function(check, target, observed, tol, note = "", pass = NULL) {
    if (is.null(pass)) pass <- if (is.na(tol) || is.na(target)) NA else abs(observed - target) <= tol
    chk[[length(chk) + 1L]] <<- data.table(check = check, target = round(target, 3), observed = round(observed, 3),
                                          tolerance = round(tol, 3), pass = pass, note = note)
  }
  ptol <- function(p, n, floor_) max(floor_, 3 * sqrt(max(p * (1 - p), 1e-6) / max(1, n)))
  add("Crime occurrences", tr$N_target, nrow(CR), 0)
  if (tr$N_nc > 0)
    add("Non-crime occurrences (share of all occurrences)", spec$noncrime$share, tr$N_nc / (tr$N_nc + nrow(CR)), 0.005)

  oc <- sig$offender_concentration
  chronic_ids <- tr$persons[chronic == TRUE, person_id]
  ns <- CR[!is.na(person_id), .N]
  if (length(chronic_ids)) {
    obs <- CR[!is.na(person_id), mean(person_id %chin% chronic_ids)]
    if (isTRUE(tr$calibrated))
      add("Share of solved crimes by chronic group", oc$offence_share, obs, ptol(oc$offence_share, ns, 0.03) + 0.02,
          sprintf("chronic group = %.1f%% of offenders; primary offender only", 100 * mean(tr$persons$chronic)))
    else add("Share of solved crimes by chronic group", oc$offence_share, obs, NA,
             "not calibrated: too few solved crimes per offender for this target")
  }

  pc <- sig$place_concentration
  if (isTRUE(pc$enabled)) {
    cnt <- sort(tabulate(CR$place_idx, nbins = nrow(tr$places)), decreasing = TRUE)
    pct_half <- 100 * which(cumsum(cnt) >= sum(cnt) / 2)[1] / length(cnt)
    sparse <- nrow(CR) / nrow(tr$places) < 8
    add("% of places holding 50% of crimes", pc$top_pct_for_half, pct_half,
        if (sparse) NA else max(1.5, 200 / nrow(tr$places)),
        if (sparse) "informational: fewer than 8 crimes per place, so observed concentration is inflated by sparse counts (Chalfin, Kaplan & Cuellar 2021)"
        else "sparse counts push observed concentration above the target (Chalfin, Kaplan & Cuellar 2021)")
  }

  yr <- CR[, .N, by = .(y = year(true_date))][order(y)]
  if (nrow(yr) >= 3) {
    fit <- glm(N ~ y, family = poisson, data = yr)
    b <- coef(fit)[["y"]]; se <- sqrt(vcov(fit)["y", "y"])
    has_ev <- length(sig$policy_events) > 0
    add("Annual % change (crimes, Poisson)", sig$trend$annual_pct_change %||% 0, 100 * (exp(b) - 1),
        if (has_ev) NA else max(1.5, 2.5 * 100 * exp(b) * se),
        if (has_ev) "informational: policy events also move the series (see event checks)" else "")
  }

  if (isTRUE(sig$seasonality$enabled) && (sig$seasonality$amplitude %||% 0) >= 0.03) {
    yrs <- unique(year(tr$days))
    dd <- CR[, .N, by = .(doy = yday(true_date))][data.table(doy = 1:366), on = "doy"]
    dd[is.na(N), N := 0L]
    dd[, expo := fifelse(doy == 366L, sum(yrs %% 4 == 0 & (yrs %% 100 != 0 | yrs %% 400 == 0)), length(yrs))]
    dd <- dd[expo > 0]
    dd[, `:=`(cc = cos(2 * pi * doy / 365.25), ss = sin(2 * pi * doy / 365.25))]
    fit <- glm(N ~ cc + ss + offset(log(expo)), family = poisson, data = dd)
    bc <- coef(fit)[["cc"]]; bs <- coef(fit)[["ss"]]; Vc <- vcov(fit)[c("cc", "ss"), c("cc", "ss")]
    amp <- sqrt(bc^2 + bs^2); g <- c(bc, bs) / amp; se_amp <- sqrt(drop(t(g) %*% Vc %*% g))
    peak_doy <- (atan2(bs, bc) * 365.25 / (2 * pi)) %% 365.25
    tgt_doy <- ((sig$seasonality$peak_month %||% 1) - 1) * 30.44 + 15
    dm <- abs(peak_doy - tgt_doy); dm <- min(dm, 365.25 - dm) / 30.44
    add("Seasonal peak: distance from requested peak (months)", 0, dm, max(1, 2.5 * (se_amp / amp) * 12 / (2 * pi)),
        sprintf("cosinor peak at day %.0f of the year; requested month %d", peak_doy, as.integer(sig$seasonality$peak_month)))
    add("Seasonal amplitude (cosinor, log scale)", sig$seasonality$amplitude, amp, max(0.03, 2.5 * se_amp))
  }

  for (ev in sig$policy_events) {
    codes <- sprintf("%02d", as.integer(unlist(ev$divisions)))
    if (!length(codes)) codes <- tr$div$code
    cols <- match(codes, tr$div$code); cols <- cols[!is.na(cols)]
    if (!length(cols)) next
    d0 <- as.IDate(ev$date)
    pre <- tr$days >= d0 - 365L & tr$days < d0; post <- tr$days >= d0 & tr$days < d0 + 365L
    if (!any(pre) || !any(post)) next
    wv <- tr$pi_all[cols]
    expct <- sum(tr$gk[post, cols, drop = FALSE] %*% wv) / sum(tr$gk[pre, cols, drop = FALSE] %*% wv)
    sub <- CR[code %in% tr$div$code[cols]]
    n_post <- sub[true_date >= d0 & true_date < d0 + 365L, .N]
    n_pre  <- sub[true_date >= d0 - 365L & true_date < d0, .N]
    add(sprintf("Event '%s': 12-month post/pre ratio", ev$label %||% ev$date), expct, n_post / max(1, n_pre),
        max(0.05, 2.5 * expct * sqrt(1 / max(1, n_pre) + 1 / max(1, n_post))),
        sprintf("expected ratio from the intensity function (includes trend and season); n_pre = %d, n_post = %d", n_pre, n_post))
  }

  vt <- CR[!is.na(victim_id), .N, by = victim_id]
  if (nrow(vt)) add("% of victims with 2+ victimisations", NA, 100 * mean(vt$N >= 2), NA,
                    sprintf("informational: these victims account for %.1f%% of victim-linked crimes",
                            100 * sum(vt$N[vt$N >= 2]) / sum(vt$N)))

  ## Victim-offender overlap (peer-aged victims who are themselves offenders)
  ov <- spec$overlap
  if (isTRUE(ov$enabled)) {
    pool <- CR[against_person & !is.na(person_id) & victim_relationship %in% c("Acquaintance", "Stranger", "Not stated")]
    if (nrow(pool)) {
      yv <- pool$offender_age < tr$yage
      for (y in c(TRUE, FALSE)) {
        x <- pool[yv == y]; if (!nrow(x)) next
        tg <- min(0.95, (ov$share %||% 0) * (if (y) (ov$youth_multiplier %||% 1) else 1))
        add(sprintf("Victim is also an offender: %s incidents", if (y) "youth" else "adult"), tg, mean(x$overlap_victim),
            ptol(tg, nrow(x), 0.02) + 0.01, sprintf("non-family person offences with an identified offender aged %s %d; n = %d",
                                                   if (y) "<" else ">=", as.integer(tr$yage), nrow(x)))
      }
      vo <- CR[!is.na(victim_id) & !is.na(victim_age)]
      if (nrow(vo)) {
        vo[, is_off := victim_id %chin% tr$persons$person_id]
        add("Share of victims aged <18 who are also offenders", NA, vo[victim_age < tr$yage, mean(is_off)], NA,
            sprintf("informational; adults: %.3f", vo[victim_age >= tr$yage, mean(is_off)]))
      }
    }
  }

  ## Co-offending
  coo <- spec$co_offending
  if ((coo$share %||% 0) > 0) {
    el <- CR[!is.na(person_id) & code %in% tr$div$code[tr$div$co_ok]]
    if (nrow(el)) for (y in c(TRUE, FALSE)) {
      x <- el[(offender_age < tr$yage) == y]; if (!nrow(x)) next
      tg <- min(0.9, coo$share * (if (y) (coo$youth_multiplier %||% 1) else 1))
      add(sprintf("Co-offended: %s incidents", if (y) "youth" else "adult"), tg, mean(!is.na(x$co_offender_id)),
          ptol(tg, nrow(x), 0.02) + 0.01, sprintf("eligible offence groups with an identified offender; n = %d", nrow(x)))
    }
  }

  ## Multiple offences per occurrence
  msh <- as.numeric(spec$offence$multi_offence_share %||% 0)
  if (msh > 0) {
    okg <- names(Filter(function(v) length(intersect(v, tr$div$code)) > 0, tr$sec_map))
    x <- CR[code %in% okg]
    if (nrow(x)) add("Crimes with a second offence", msh, mean(!is.na(x$offence_code2) & !x$sec_weapon), ptol(msh, nrow(x), 0.02) + 0.01,
                     "offence groups with an eligible secondary offence")
  }

  ## Group disparities (recorded offending and victimisation rate ratios)
  if (isTRUE(tr$grp$enabled) && nrow(tr$grp$tab) > 1) {
    gt <- tr$grp$tab; ref <- gt$label[1]
    oc_n <- tr$persons[, .N, by = group]
    vq <- tr$victims[startsWith(victim_id, "VQ"), .N, by = group]
    for (j in 2:nrow(gt)) {
      for (w in c("offending", "victimisation")) {
        cnt <- if (w == "offending") oc_n else vq
        n1 <- cnt[group == ref, N]; ng <- cnt[group == gt$label[j], N]
        if (!length(n1) || !length(ng) || n1 == 0 || ng == 0) next
        rr_t <- if (w == "offending") gt$orr[j] / gt$orr[1] else gt$vrr[j] / gt$vrr[1]
        rr_o <- (ng / gt$share[j]) / (n1 / gt$share[1])
        se <- sqrt(1 / ng + 1 / n1)        # SE of the log rate ratio (multinomial counts)
        add(sprintf("Recorded %s rate ratio: %s vs %s", w, gt$label[j], ref), rr_t, rr_o,
            rr_t * (exp(3 * se) - 1),
            sprintf("%s; pass if within 3 SE on the log scale (SE = %.3f)",
                    if (w == "offending") "offenders per head of population" else "victims of non-family person offences per head of population", se),
            pass = abs(log(rr_o / rr_t)) <= 3 * se)
      }
    }
  }

  ## Cohort trends
  co <- spec$cohort
  dc <- as.numeric(co$prevalence_change_pct %||% 0)
  if (dc != 0) {
    capped <- mean(tr$pool$pinc >= 1)
    q <- tr$pool[pinc < 1, .(n_sel = sum(selected), n_pool = .N), by = .(ayear, birth_year)][n_pool > 0]
    fit <- glm(n_sel ~ factor(ayear) + birth_year + offset(log(n_pool)), family = poisson, data = q)
    b <- coef(fit)[["birth_year"]]; se <- sqrt(vcov(fit)["birth_year", "birth_year"])
    add("Cohort effect: % change in offending per later birth year", dc, 100 * (exp(b) - 1),
        max(0.5, 2.5 * 100 * exp(b) * se),
        sprintf("selection within calendar-year strata, so period volume is unchanged (see README on APC identification); %.1f%% of candidates had inclusion capped at 1 and are excluded from this fit", 100 * capped))
    ma <- CR[!is.na(offender_age), .(m = mean(offender_age)), by = .(y = year(true_date))][order(y)]
    if (nrow(ma) >= 2) add("Mean age of identified offenders: last year minus first year", NA, ma$m[nrow(ma)] - ma$m[1], NA,
                           "informational: declining later cohorts shift offending toward older ages over time")
  }
  s_on <- as.numeric(co$onset_shift_per_decade %||% 0)
  if (s_on != 0) {
    p <- tr$persons
    fit <- lm(I(onset_age - onset0) ~ birth_year, data = p)
    add("Onset shift: years later onset per decade of birth", s_on, 10 * coef(fit)[["birth_year"]], 0.15,
        "applied shift relative to each offender's baseline onset")
    fo <- CR[!is.na(person_id)][, .(age1 = min(offender_age, na.rm = TRUE)), by = person_id]
    fo[p, by := i.birth_year, on = "person_id"]
    if (nrow(fo) > 10) {
      f2 <- lm(age1 ~ by, data = fo)
      add("Age at first recorded offence per decade of birth", NA, 10 * coef(f2)[["by"]], NA,
          "informational: left-truncated by the observation window, so not equal to the onset shift")
    }
  }
  fdc <- as.numeric(co$female_share_change_per_decade %||% 0)
  if (fdc != 0) {
    p <- tr$persons
    fit <- lm(I(100 * (sex == "Female")) ~ birth_year, data = p)
    b <- 10 * coef(fit)[["birth_year"]]; se <- 10 * sqrt(vcov(fit)["birth_year", "birth_year"])
    add("Female share of offenders: change per decade of birth (pp)", fdc, b, max(0.5, 2.5 * se))
  }

  ## MO-text signals
  ms <- sig$mo_signals
  if (isTRUE(spec$fields$mo_text) || spec$layout %in% c("extract", "both")) {
    solved <- CR[!is.na(person_id)]
    if (nrow(solved)) {
      npp <- solved[, .N, by = person_id]$N
      n_eff <- sum(npp)^2 / sum(npp^2)
      add("MH mention rate (solved crimes)", ms$mental_health %||% 0, mean(solved$mh_flag),
          ptol(ms$mental_health %||% 0, n_eff, 0.02),
          sprintf("offender-level latent indicator; tolerance uses effective n = %.0f offenders", n_eff))
      add("Alcohol/drug mention rate (solved crimes)", ms$alcohol_drugs %||% 0, mean(solved$ad_any),
          ptol(ms$alcohol_drugs %||% 0, nrow(solved), 0.02))
      for (v in list(c("cognitive_disability", "cd_flag", "Cognitive disability"), c("homelessness", "hl_flag", "Homelessness"),
                     c("self_harm", "sh_flag", "Self-harm risk"))) {
        r <- as.numeric(ms[[v[1]]] %||% 0)
        if (r > 0) add(sprintf("%s mention rate (solved crimes)", v[3]), r, mean(solved[[v[2]]]), ptol(r, n_eff, 0.02),
                       "offender-level latent indicator")
      }
      r <- as.numeric(ms$child_protection %||% 0)
      yy <- solved[offender_age < tr$yage]
      if (r > 0 && nrow(yy)) {
        n_eff_y <- { z <- yy[, .N, by = person_id]$N; sum(z)^2 / sum(z^2) }
        add("Child-protection mention rate (youth offender crimes)", r, mean(yy$cp_flag), ptol(r, n_eff_y, 0.03),
            "offender-level latent indicator, mentioned only when the offender is under the youth age")
      }
    }
  }

  ## Weapons and firearms
  wsp <- spec$weapons
  if (isTRUE(wsp$enabled)) {
    fs <- wsp$firearm_share
    for (k in c("homicide", "robbery", "serious_assault", "other_person")) {
      x <- CR[weapon_cat %in% k]
      tg <- as.numeric(fs[[k]] %||% 0)
      if (nrow(x)) add(sprintf("Firearm involved: %s", gsub("_", " ", k)), tg, mean(x$firearm), ptol(tg, nrow(x), 0.01) + 0.005,
                       sprintf("share of %s offences with a firearm; n = %d", gsub("_", " ", k), nrow(x)))
    }
    fa <- CR[firearm == TRUE & !(code %in% "10")]
    for (a in c("Urban", "Rural")) {
      x <- fa[area_type %in% a]
      if (nrow(x) >= 20) {
        pe <- mean(x$p_handgun)
        add(sprintf("Handgun share of firearms: %s areas", tolower(a)), pe, mean(x$weapon_type == "Handgun"),
            max(0.02, 3 * sqrt(sum(x$p_handgun * (1 - x$p_handgun))) / nrow(x)),
            sprintf("violent offences with a firearm; target averages any handgun trend over the years; n = %d", nrow(x)))
      }
    }
    nd <- fa[!(offence_code %in% c("0101", "0102", "0103"))]
    if (nrow(nd)) add("Firearm discharged (non-homicide violent offences)", as.numeric(wsp$discharged %||% 0), mean(nd$firearm_discharged),
                      ptol(as.numeric(wsp$discharged %||% 0), nrow(nd), 0.02) + 0.01, sprintf("n = %d", nrow(nd)))
    for (idn in c(TRUE, FALSE)) {
      x <- fa[!is.na(person_id) == idn]
      tg <- as.numeric(if (idn) wsp$recovered_identified %||% 0 else wsp$recovered_unidentified %||% 0)
      if (nrow(x)) add(sprintf("Firearm recovered: offender %s", if (idn) "identified" else "not identified"), tg,
                       mean(x$firearm_recovered), ptol(tg, nrow(x), 0.02) + 0.01, sprintf("n = %d", nrow(x)))
    }
    rc <- CR[firearm_recovered %in% TRUE]
    if (nrow(rc)) {
      tg <- as.numeric(wsp$stolen_if_recovered %||% 0)
      add("Recovered firearms reported stolen", tg, mean(rc$firearm_origin == "Stolen"), ptol(tg, nrow(rc), 0.02) + 0.01,
          "origin is known only for recovered firearms")
      tg <- as.numeric(wsp$privately_made_if_recovered %||% 0)
      add("Recovered firearms privately made", tg, mean(rc$firearm_origin == "Privately made (no serial number)"),
          ptol(tg, nrow(rc), 0.01) + 0.005)
    }
    wo <- CR[code %in% "10"]
    if (nrow(wo)) add("Firearm offences as a share of weapons offences", as.numeric(wsp$firearm_offence_share %||% 0),
                      mean(wo$offence_code %in% CS_FIREARM_CODES), ptol(as.numeric(wsp$firearm_offence_share %||% 0), nrow(wo), 0.02) + 0.01)
    pe <- CR[pc_eligible == TRUE]
    if (nrow(pe)) add("Possession charge added to firearm violence", as.numeric(wsp$possession_charge %||% 0), mean(pe$sec_weapon),
                      ptol(as.numeric(wsp$possession_charge %||% 0), nrow(pe), 0.02) + 0.01,
                      "firearm violence with an identified offender and no other second offence")
    if (tr$N_nc > 0) {
      tg <- min(0.9, max(0, as.numeric(wsp$shots_fired_share %||% 0)))
      add("Shots-fired calls as a share of non-crime occurrences", tg, TT[class == "Non-crime", mean(nc_code %in% "NC15")],
          ptol(tg, tr$N_nc, 0.005) + 0.003)
    }
  }

  ## Relational integrity of the police-style extract
  X <- out$extract
  if (length(X)) {
    orph <- function(a, b) sum(!is.na(a) & !(a %in% b))
    pid <- X$Person$PersonId; oid <- X$Occurrence$OccurrenceId; aid <- X$Address$AddressId
    n_orph <- orph(X$OffenceType$OccurrenceId, oid) + orph(X$OffenceType$OffenderId, pid) +
      orph(X$OffenceType$VictimId, pid) + orph(X$ModusOperandi$OccurrenceId, oid) +
      orph(X$LinkOccurrencePerson$OccurrenceId, oid) + orph(X$LinkOccurrencePerson$PersonId, pid) +
      orph(X$LinkOccurrenceAddress$OccurrenceId, oid) + orph(X$LinkOccurrenceAddress$AddressId, aid) +
      orph(X$LinkPersonAddress$PersonId, pid) + orph(X$LinkPersonAddress$AddressId, aid) +
      orph(X$PersonRelationship$Person1Id, pid) + orph(X$PersonRelationship$Person2Id, pid) +
      orph(X$Weapon$OccurrenceId, oid)
    add("Extract: foreign keys without a matching record", 0, n_orph, 0,
        "OffenceType, ModusOperandi, link tables and PersonRelationship against Occurrence, Person and Address")
    add("Extract: duplicated primary keys (Occurrence, Person, Address)", 0,
        anyDuplicated(oid) + anyDuplicated(pid) + anyDuplicated(aid), 0)
    PRr <- X$PersonRelationship
    if (nrow(PRr)) add("Extract: PersonRelationship rows without a mirrored row", 0,
                       nrow(PRr[!PRr, on = c(Person1Id = "Person2Id", Person2Id = "Person1Id")]), 0)
    add("Extract: occurrences without an OffenceType row", 0, sum(!oid %in% X$OffenceType$OccurrenceId), 0)
  }
  rbindlist(chk)
}

## ---------------------------------------------------------------------
## Codebook and writing
## ---------------------------------------------------------------------
cs_codebook_defs <- function() {
  d <- function(folder, table, ...) {
    x <- matrix(c(...), ncol = 3, byrow = TRUE)
    data.table(folder = folder, table = table, variable = x[, 1], type = x[, 2], description = x[, 3])
  }
  rbind(
    d("flat", "incidents",
      "incident_id", "character", "Occurrence identifier (chronological order)",
      "occurrence_class", "character", "Crime / Non-crime",
      "occurrence_type", "character", "Primary offence description, or the non-crime occurrence type",
      "date", "date", "Recorded occurrence date (may contain injected date errors; see truth/qa_truth)",
      "year", "integer", "Calendar year of the recorded date",
      "hour", "integer", "Hour of occurrence (0-23), from an offence-specific profile",
      "offence_code", "character", "Primary offence code (crimesynth generic catalogue; see offence_codes)",
      "offence_group_code", "character", "Offence group code (01-17, aligned with ANZSOC 2023 divisions)",
      "offence_group", "character", "Offence group label",
      "n_offences", "integer", "Number of offences recorded in the occurrence (0 for non-crime)",
      "status", "character", "Offender identified / No offender identified / Non-crime",
      "person_id", "character", "Primary offender identifier (P9xxxxx = fragmented alias, see truth/id_truth)",
      "co_offender_id", "character", "Second offender identifier, when the crime was co-offended",
      "offender_age", "integer", "Primary offender age in completed years",
      "age_group", "character", "Youth (<18) / Adult (18+)",
      "offender_sex", "character", "Primary offender sex",
      "offender_group", "character", "Primary offender population group (user-defined labels)",
      "place_id", "character", "Place identifier (see places)",
      "place_type", "character", "Place type",
      "lat", "numeric", "Latitude (WGS84); synthetic",
      "lon", "numeric", "Longitude (WGS84); synthetic",
      "area_id", "character", "Synthetic grid area (suburb) containing the place",
      "disadv_quintile", "integer", "Area disadvantage quintile (1 = most disadvantaged)",
      "near_repeat_of", "character", "Ground truth: the burglary this near repeat was generated from",
      "area_type", "character", "Urban / Suburban / Rural (synthetic, by distance from the centre of the box)",
      "weapon_type", "character", "Weapon used or present (person and weapons offences; generic categories)",
      "firearm", "logical", "A firearm was involved (crimes only)",
      "firearm_modified", "logical", "Firearm was fully automatic or sawn-off",
      "firearm_discharged", "logical", "Firearm was fired",
      "gunshot_injury", "logical", "A victim was struck by gunfire (incidents with a victim)",
      "firearm_recovered", "logical", "Firearm was recovered or seized by police",
      "firearm_origin", "character", "Stolen / Privately made (no serial number) / Other or unknown origin; known only when recovered",
      "victim_id", "character", "Victim identifier (person offences); may be an offender's person_id",
      "victim_relationship", "character", "Victim's relationship to the offender",
      "victim_age", "integer", "Victim age in completed years",
      "victim_is_offender", "logical", "Victim is also a recorded offender (victim-offender overlap)",
      "subject_id", "character", "Subject person of a non-crime occurrence",
      "mo_text", "character", "Synthetic police MO narrative",
      "mh_flag", "logical", "Ground truth: MO text mentions a mental-health indicator",
      "alc_flag", "logical", "Ground truth: MO text mentions alcohol",
      "drg_flag", "logical", "Ground truth: MO text mentions drugs",
      "cd_flag", "logical", "Ground truth: MO text mentions cognitive or intellectual disability",
      "hl_flag", "logical", "Ground truth: MO text mentions homelessness",
      "sh_flag", "logical", "Ground truth: MO text mentions self-harm risk",
      "cp_flag", "logical", "Ground truth: MO text mentions child-protection involvement",
      "oc_flag", "logical", "Ground truth: MO text mentions an older person who is confused (e.g. dementia)",
      "neg_flag", "logical", "Ground truth: MO text contains a negated (hard-negative) mention",
      "dv_context", "logical", "Ground truth: domestic or family context"),
    d("flat", "offenders",
      "person_id", "character", "Offender identifier", "sex", "character", "Sex", "dob", "date", "Date of birth",
      "birth_year", "integer", "Birth year (cohort)", "group", "character", "Population group",
      "chronic_latent", "logical", "Ground truth: member of the high-rate (chronic) latent group",
      "n_offences_recorded", "integer", "Occurrences as primary or co-offender",
      "first_offence", "date", "First recorded offence date", "last_offence", "date", "Last recorded offence date",
      "n_offence_groups", "integer", "Number of distinct offence groups", "ever_victim", "logical", "Also recorded as a victim"),
    d("flat", "victims",
      "person_id", "character", "Victim identifier (VP = partner dyad, VF = family dyad, VQ = pooled, P = an offender)",
      "sex", "character", "Sex", "dob", "date", "Date of birth", "birth_year", "integer", "Birth year",
      "group", "character", "Population group", "n_victimisations", "integer", "Recorded victimisations",
      "first_victimisation", "date", "First victimisation", "last_victimisation", "date", "Last victimisation",
      "is_offender", "logical", "Also a recorded offender"),
    d("flat", "places",
      "place_id", "character", "Place identifier", "lat", "numeric", "Latitude (WGS84)", "lon", "numeric", "Longitude (WGS84)",
      "place_type", "character", "Place type", "scene_keyword", "character", "Scene keyword",
      "area_id", "character", "Grid area", "area_type", "character", "Urban / Suburban / Rural", "suburb", "character", "Synthetic suburb", "district", "character", "Synthetic police district",
      "region", "character", "Synthetic police region", "disadv_quintile", "integer", "Area disadvantage quintile (1 = most disadvantaged)",
      "in_precinct", "logical", "Inside the entertainment precinct"),
    d("flat", "place_year_counts", "place_id", "character", "Place identifier", "year", "integer", "Calendar year (true date)",
      "n_crimes", "integer", "Crime occurrences (zeros included)"),
    d("flat", "area_month_counts", "area_id", "character", "Area identifier", "year_month", "character", "YYYY-MM (true date)",
      "n_crimes", "integer", "Crime occurrences", "n_noncrime", "integer", "Non-crime occurrences"),
    d("flat", "areas", "area_id", "character", "Area identifier", "area_row", "integer", "Grid row (0 = southern edge)",
      "area_col", "integer", "Grid column (0 = western edge)", "area_type", "character", "Urban / Suburban / Rural", "suburb", "character", "Synthetic suburb",
      "district", "character", "Synthetic police district", "region", "character", "Synthetic police region",
      "disadv_quintile", "integer", "Area disadvantage quintile"),
    d("flat", "population", "year", "integer", "Calendar year", "age", "integer", "Single year of age", "sex", "character", "Sex",
      "group", "character", "Population group", "population", "integer", "Synthetic resident population (denominator)"),
    d("flat", "offence_codes", "offence_code", "character", "Offence or non-crime type code", "description", "character", "Description",
      "offence_group_code", "character", "Offence group code", "offence_group", "character", "Offence group (or Non-crime)",
      "anzsoc2023_division", "character", "ANZSOC 2023 division", "iccs_section", "character", "ICCS section (approximate concordance)",
      "iccs_section_label", "character", "ICCS section label"),
    d("extract", "Occurrence",
      "OccurrenceId", "integer", "Unique occurrence identifier",
      "OccurrenceStartDate", "datetime", "Recorded start date and time (may contain injected errors)",
      "OccurrenceEndDate", "datetime", "Recorded end date and time (mostly missing; ranges for property crime)",
      "ReportedDate", "datetime", "Date and time reported to police (delays illustrative)",
      "OccurrenceType", "character", "Primary offence description or non-crime occurrence type",
      "FirearmInvolved", "character", "Yes when recorded; NULL otherwise (under-recorded by design)",
      "AlcoholInvolved", "character", "Yes when recorded; NULL otherwise",
      "DrugsInvolved", "character", "Yes when recorded; NULL otherwise",
      "DVIndicator", "character", "Yes when a domestic or family context was recorded; NULL otherwise",
      "RelatedtoLicencedPremises", "character", "Yes / No or undetermined",
      "SceneKeyword", "character", "Scene keyword for the location",
      "OccurrenceOutcome", "integer", "1 when an outcome was recorded; NULL otherwise"),
    d("extract", "OffenceType",
      "OffenceId", "integer", "Unique identifier per offence-offender row (an occurrence can have several)",
      "OccurrenceId", "integer", "Occurrence identifier",
      "OffenceCode", "character", "Offence code (generic catalogue) or non-crime type code (NCxx)",
      "Description", "character", "Offence description", "OffenceGroup", "character", "Offence group (or Non-crime)",
      "ANZSOC2023Division", "character", "ANZSOC 2023 division", "ICCSSection", "character", "ICCS section (approximate concordance)",
      "ClearedType", "character", "Clearance status, e.g. Crime: Solved / Crime: Unsolved / Non-crime: finalised",
      "OffenderActionStatus", "character", "Action taken (e.g. Notice to appear, Caution - youth)",
      "OffenderId", "integer", "Offender PersonId", "VictimId", "integer", "Victim PersonId"),
    d("extract", "ModusOperandi",
      "MOId", "integer", "Unique MO record identifier (an occurrence may have duplicate MO rows)",
      "OccurrenceId", "integer", "Occurrence identifier", "LocationType", "character", "Broad location type",
      "MOText", "character", "Synthetic MO narrative (labels in truth/mo_labels)"),
    d("extract", "Weapon",
      "WeaponId", "integer", "Unique weapon record identifier", "OccurrenceId", "integer", "Occurrence",
      "WeaponType", "character", "Weapon category (generic)", "Firearm", "character", "Y / N",
      "FirearmModified", "character", "Y = fully automatic or sawn-off (firearms only)",
      "Discharged", "character", "Y = firearm fired (firearms only)",
      "GunshotInjury", "character", "Y = a victim was struck (firearm incidents with a victim)",
      "Recovered", "character", "Y = firearm recovered or seized",
      "FirearmOrigin", "character", "Stolen / Privately made (no serial number) / Other or unknown origin; blank if not recovered"),
    d("extract", "Person",
      "PersonId", "integer", "Unique person identifier (offenders, victims and other involved persons)",
      "BirthMonthYearDate", "date", "Birth month and year (day set to 01)", "Gender", "character", "M / F / U",
      "PopulationGroup", "character", "Population group (user-defined labels)"),
    d("extract", "Address",
      "AddressId", "integer", "Unique address identifier", "Latitude", "numeric", "Latitude (synthetic; NULL when unplotted)",
      "Longitude", "numeric", "Longitude (synthetic; NULL when unplotted)", "Suburb", "character", "Synthetic suburb",
      "District", "character", "Synthetic police district", "Region", "character", "Synthetic police region",
      "AreaType", "character", "Urban / Suburban / Rural",
      "AreaDisadvantageQuintile", "integer", "Area disadvantage quintile (1 = most disadvantaged)",
      "InEntertainmentPrecinct", "character", "Y / N"),
    d("extract", "PersonRelationship",
      "PersonRelationshipId", "integer", "Unique relationship row identifier",
      "Person1Id", "integer", "First person", "Person2Id", "integer", "Second person",
      "RelationshipType", "character", "Relationship of Person1 to Person2 (rows are mirrored)",
      "EffectiveFromDate", "date", "Start of the relationship or when recorded",
      "EffectiveToDate", "date", "End of the relationship (NULL if current)"),
    d("extract", "LinkOccurrencePerson",
      "OccurrencePersonInvId", "integer", "Unique occurrence-person link", "OccurrenceId", "integer", "Occurrence",
      "PersonId", "integer", "Person", "Victim", "integer", "1 = involved as victim", "Offender", "integer", "1 = involved as offender",
      "InvolvementType", "character", "Offender / Victim / Subject / Party", "OccurrenceStartDate", "datetime", "Occurrence start"),
    d("extract", "LinkOccurrenceAddress",
      "OccurrenceAddressInvId", "integer", "Unique occurrence-address link", "OccurrenceId", "integer", "Occurrence",
      "AddressId", "integer", "Address"),
    d("extract", "LinkPersonAddress",
      "PersonAddressAssocId", "integer", "Unique person-address link", "PersonId", "integer", "Person",
      "AddressId", "integer", "Residential address", "EffectiveFromDate", "date", "From",
      "EffectiveToDate", "date", "To (NULL if current)"),
    d("extract", "Population", "Year", "integer", "Calendar year", "Age", "integer", "Single year of age", "Sex", "character", "F / M",
      "PopulationGroup", "character", "Population group", "Population", "integer", "Synthetic resident population (denominator)"),
    d("extract", "OffenceCode", "OffenceCode", "character", "Code", "Description", "character", "Description",
      "OffenceGroup", "character", "Offence group", "ANZSOC2023Division", "character", "ANZSOC 2023 division",
      "ICCSSection", "character", "ICCS section (approximate)", "ICCSSectionLabel", "character", "ICCS section label"),
    d("truth", "mo_labels", "incident_id", "character", "Occurrence (flat layout id)", "OccurrenceId", "integer", "Occurrence (extract id)",
      "mh", "logical", "Mental-health mention", "alcohol", "logical", "Alcohol mention", "drugs", "logical", "Drug mention",
      "cognitive_disability", "logical", "Cognitive disability mention", "homelessness", "logical", "Homelessness mention",
      "self_harm", "logical", "Self-harm risk mention", "child_protection", "logical", "Child-protection mention",
      "older_confused", "logical", "Older person confused / dementia mention", "negated_mention", "logical", "Negated mention",
      "dv_context", "logical", "Domestic or family context"),
    d("truth", "person_latent", "person_id", "character", "Person (flat layout id)", "PersonId", "integer", "Person (extract id)",
      "origin", "character", "offender / victim / subject / alias", "chronic_latent", "logical", "High-rate latent group",
      "onset_age", "numeric", "Age at onset of offending career", "career_years", "numeric", "Career length (years)",
      "birth_year", "integer", "Birth year", "mh_latent", "logical", "Latent mental-health indicator",
      "cd_latent", "logical", "Latent cognitive disability", "hl_latent", "logical", "Latent homelessness",
      "sh_latent", "logical", "Latent self-harm risk", "cp_latent", "logical", "Latent child-protection history"),
    d("truth", "policy_events", "date", "date", "Event start", "end_date", "date", "Event end (blank = permanent)",
      "label", "character", "Label", "effect", "character", "level / slope / both", "level_pct", "numeric", "Level change (%)",
      "slope_pct", "numeric", "Slope change (%/yr)", "ramp_months", "numeric", "Phase-in months",
      "divisions", "character", "Affected offence groups (; separated)"),
    d("truth", "qa_truth", "incident_id", "character", "Affected occurrence (flat id)", "person_id", "character", "Affected person (flat id)",
      "error_type", "character", "missing / date_error / duplicate_row / id_fragmentation", "column", "character", "Affected column",
      "true_value", "character", "Value before the error was injected", "OccurrenceId", "integer", "Affected occurrence (extract id)",
      "PersonId", "integer", "Affected person (extract id)"),
    d("truth", "id_truth", "person_id", "character", "Alias id (flat)", "true_person_id", "character", "True id (flat)",
      "PersonId", "integer", "Alias PersonId (extract)", "TruePersonId", "integer", "True PersonId (extract)"))
}

cs_codebook <- function(out, extra = NULL) {
  defs <- cs_codebook_defs()
  if (length(extra) && nrow(extra)) defs <- unique(rbind(extra, defs, fill = TRUE), by = c("folder", "table", "variable"))
  present <- rbindlist(lapply(c("flat", "extract", "truth"), function(fd)
    rbindlist(lapply(names(out[[fd]]), function(t) data.table(folder = fd, table = t, variable = names(out[[fd]][[t]]))))))
  if (!nrow(present)) return(defs[0])
  cb <- defs[present, on = c("folder", "table", "variable")]
  undoc <- cb[is.na(description)]
  if (nrow(undoc)) message("UNDOCUMENTED COLUMNS (add to cs_custom_codebook): ",
                           paste(undoc$folder, undoc$table, undoc$variable, sep = "/", collapse = ", "))
  cb
}

cs_write <- function(out, checks, dir = "output", codebook_extra = NULL) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  for (fd in c("flat", "extract", "truth")) {
    if (!length(out[[fd]])) next
    dir.create(file.path(dir, fd), showWarnings = FALSE)
    for (nm in names(out[[fd]])) fwrite(out[[fd]][[nm]], file.path(dir, fd, paste0(nm, ".csv")))
  }
  if (length(codebook_extra) && nrow(codebook_extra) && !"folder" %in% names(codebook_extra))
    codebook_extra[, folder := "flat"]
  fwrite(cs_codebook(out, codebook_extra), file.path(dir, "codebook.csv"))
  fwrite(checks, file.path(dir, "verification.csv"))
  spec <- attr(out, "spec")
  rows <- unlist(lapply(c("flat", "extract", "truth"), function(fd)
    if (length(out[[fd]])) sprintf("%s/%s(%d rows)", fd, names(out[[fd]]), vapply(out[[fd]], nrow, 1L))))
  info <- c(
    sprintf("engine_version: %s", CS_ENGINE_VERSION),
    sprintf("seed: %s", spec$seed),
    sprintf("r_version: %s", R.version.string),
    sprintf("platform: %s", R.version$platform),
    sprintf("data.table_version: %s", as.character(packageVersion("data.table"))),
    sprintf("rng_kind: %s", paste(RNGkind(), collapse = " / ")),
    sprintf("generated_at_utc: %s", format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")),
    sprintf("tables: %s", paste(rows, collapse = ", ")),
    sprintf("notes: %s", paste(attr(out, "log"), collapse = " | ")))
  files <- list.files(dir, pattern = "\\.csv$", full.names = TRUE, recursive = TRUE)
  md5 <- tools::md5sum(files)
  info <- c(info, sprintf("md5 %s: %s", sub(paste0("^", dir, "/"), "", files), unname(md5)))
  writeLines(info, file.path(dir, "run_info.txt"))
  invisible(md5)
}
