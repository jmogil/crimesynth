## =====================================================================
##  crimesynth base engine: synthetic police-recorded crime data
##  Engine version: 0.1.0
##  Requires R >= 4.1 and data.table (no other packages).
##
##  All randomness flows from spec$seed through cs_set_seed(), which fixes
##  the RNG kinds explicitly so results do not depend on session defaults.
##  Parameters marked "illustrative" in cs_defaults()/cs_divisions() are
##  plausible placeholders, not empirical estimates: set them for your
##  jurisdiction before treating the data as realistic.
## =====================================================================

suppressPackageStartupMessages(library(data.table))
CS_ENGINE_VERSION <- "0.1.0"

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

cs_set_seed <- function(seed) {
  RNGkind(kind = "Mersenne-Twister", normal.kind = "Inversion",
          sample.kind = "Rejection")
  set.seed(as.integer(seed))
}

## ---------------------------------------------------------------------
## Defaults (any element of `spec` overrides these via modifyList)
## ---------------------------------------------------------------------
cs_defaults <- function() list(
  seed  = 20261202L,
  units = list("incident", "offender", "victim", "place"),
  size  = list(n_incidents = 20000L, n_persons = 4000L, n_places = 2000L),
  time  = list(start_year = 2010L, end_year = 2024L),
  offence = list(
    classification = "ANZSOC 2023 divisions",
    divisions      = NULL,          # NULL = all 17 divisions
    weights        = NULL,          # named list, e.g. list(`02` = 14); illustrative defaults below
    specialisation = "moderate",    # versatile | moderate | specialised
    include_unsolved = TRUE),
  fields = list(
    offence_type = TRUE, victim_relationship = TRUE, offender_demographics = TRUE,
    victim_demographics = TRUE, location = TRUE, time_of_day = TRUE,
    mo_text = TRUE, outcome = TRUE),
  demographics = list(min_age = 10L, male_share = 0.75),       # illustrative
  geography = list(region = "brisbane", bbox = NULL, n_areas_side = 10L),
  signals = list(
    trend       = list(annual_pct_change = -2),
    seasonality = list(enabled = TRUE, amplitude = 0.12, peak_month = 1L),
    weekly      = list(enabled = TRUE, weekend_uplift = 0.30),
    policy_events = list(),
    # Wolfgang, Figlio & Sellin (1972): 18% of offenders -> 52% of offences
    offender_concentration = list(chronic_share = 0.18, offence_share = 0.52),
    # Weisburd (2015): 50% of crime at 2.1-6% of street segments
    place_concentration = list(enabled = TRUE, top_pct_for_half = 4,
                               disadvantage_effect = 0.3),
    repeat_victimisation = list(level = "moderate", ipv_same_partner = 0.85),
    near_repeat = list(enabled = TRUE, share = 0.10, max_days = 14L, max_metres = 400),
    mo_signals  = list(mental_health = 0.08, alcohol_drugs = 0.15, hard_negatives = TRUE)),
  data_quality = list(missing_pct = 0, missing_mechanism = "MCAR",
                      duplicate_pct = 0, date_error_pct = 0, id_fragmentation_pct = 0),
  free_text = "")

## ANZSOC 2023 divisions (ABS, released 30/11/2023). Weights, unsolved
## proportions and time-of-day profiles are illustrative.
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
          "evening", "evening", "night", "night", "evening", "day", "day", "day", "day"))

cs_region_bbox <- function(geo) {
  # (lat_min, lon_min, lat_max, lon_max); approximate metropolitan extents
  presets <- list(
    brisbane  = c(-27.62, 152.92, -27.33, 153.18),
    seq       = c(-28.20, 152.50, -26.45, 153.50),
    sydney    = c(-34.02, 150.92, -33.72, 151.28),
    melbourne = c(-37.95, 144.80, -37.65, 145.20),
    london    = c( 51.38,  -0.35,  51.62,   0.15),
    new_york  = c( 40.57, -74.05,  40.90, -73.75))
  bb <- as.numeric(unlist(geo$bbox))
  if (length(bb) == 4 && all(is.finite(bb))) return(bb)
  presets[[geo$region %||% "brisbane"]] %||% presets$brisbane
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

# Gamma shape such that the top p share of units hold half the expected mass
cs_gamma_shape_for <- function(p) {
  if (p >= 0.5) return(1e3)
  f <- function(lk) {
    k <- exp(lk); 1 - pgamma(qgamma(1 - p, k), k + 1) - 0.5
  }
  exp(uniroot(f, c(log(1e-3), log(1e3)))$root)
}

cs_metres <- function(lat1, lon1, lat2, lon2) {
  dy <- (lat2 - lat1) * 110574
  dx <- (lon2 - lon1) * 111320 * cos(lat1 * pi / 180)
  sqrt(dx^2 + dy^2)
}

## ---------------------------------------------------------------------
## Daily intensity by division: trend x season x weekday x policy events
## ---------------------------------------------------------------------
cs_intensity <- function(spec, days, div) {
  K <- nrow(div); nd <- length(days)
  sig <- spec$signals
  t_yrs <- as.numeric(days - days[1]) / 365.25
  base <- exp(log1p((sig$trend$annual_pct_change %||% 0) / 100) * t_yrs)
  if (isTRUE(sig$seasonality$enabled)) {
    peak_doy <- ((sig$seasonality$peak_month %||% 1) - 1) * 30.44 + 15
    base <- base * (1 + (sig$seasonality$amplitude %||% 0) *
                      cos(2 * pi * (yday(days) - peak_doy) / 365.25))
  }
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
## Places and areas
## ---------------------------------------------------------------------
cs_places <- function(spec, n_places) {
  bb <- cs_region_bbox(spec$geography)
  lat0 <- bb[1]; lon0 <- bb[2]; lat1 <- bb[3]; lon1 <- bb[4]
  n_cent <- max(3L, as.integer(round(n_places / 250)))
  c_lat <- runif(n_cent, lat0 + 0.15 * (lat1 - lat0), lat1 - 0.15 * (lat1 - lat0))
  c_lon <- runif(n_cent, lon0 + 0.15 * (lon1 - lon0), lon1 - 0.15 * (lon1 - lon0))
  clustered <- runif(n_places) < 0.7
  ci <- sample.int(n_cent, n_places, replace = TRUE)
  lat <- fifelse(clustered, rnorm(n_places, c_lat[ci], 0.06 * (lat1 - lat0)),
                 runif(n_places, lat0, lat1))
  lon <- fifelse(clustered, rnorm(n_places, c_lon[ci], 0.06 * (lon1 - lon0)),
                 runif(n_places, lon0, lon1))
  lat <- pmin(lat1, pmax(lat0, lat)); lon <- pmin(lon1, pmax(lon0, lon))
  ptypes <- c("Residential", "Commercial", "Public space", "Licensed venue", "Transport", "Other")
  P <- data.table(place_id = sprintf("L%05d", seq_len(n_places)),
                  lat = round(lat, 6), lon = round(lon, 6),
                  place_type = sample(ptypes, n_places, TRUE, prob = c(.55, .15, .15, .05, .05, .05)))
  # Areas: regular grid over the bounding box, with a smooth disadvantage surface
  ns <- as.integer(spec$geography$n_areas_side %||% 10L)
  P[, area_row := pmin(ns - 1L, as.integer((lat - lat0) / (lat1 - lat0) * ns))]
  P[, area_col := pmin(ns - 1L, as.integer((lon - lon0) / (lon1 - lon0) * ns))]
  P[, area_id := sprintf("A%03d", area_row * ns + area_col + 1L)]
  A <- CJ(area_row = 0:(ns - 1L), area_col = 0:(ns - 1L))
  A[, area_id := sprintf("A%03d", area_row * ns + area_col + 1L)]
  hr <- runif(3, 0, ns - 1); hc <- runif(3, 0, ns - 1)
  A[, score := Reduce(`+`, lapply(1:3, function(j)
    exp(-((area_row - hr[j])^2 + (area_col - hc[j])^2) / (2 * (ns / 4)^2)))) + rnorm(.N, 0, 0.1)]
  # SEIFA-style convention: quintile 1 = most disadvantaged
  A[, disadv_quintile := 6L - as.integer(cut(frank(score, ties.method = "first"),
                                             breaks = 5, labels = FALSE))]
  P[A, disadv_quintile := i.disadv_quintile, on = "area_id"]
  pc <- spec$signals$place_concentration
  k <- if (isTRUE(pc$enabled)) cs_gamma_shape_for((pc$top_pct_for_half %||% 4) / 100) else 50
  beta <- if (isTRUE(pc$enabled)) (pc$disadvantage_effect %||% 0) else 0
  P[, w := rgamma(.N, shape = k, rate = k) * exp(beta * (3 - disadv_quintile))]
  P[, c("area_row", "area_col") := NULL]
  A[, c("score") := NULL]
  list(places = P, areas = A, bbox = bb)
}

# Relative affinity of each division (rows, codes 01-17) for each place type (illustrative)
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

## ---------------------------------------------------------------------
## Police modus operandi (MO) narrative text with labelled signals
## ---------------------------------------------------------------------
cs_mo_text <- function(I) {
  n <- nrow(I)
  off <- fifelse(is.na(I$person_id), "Unknown offender(s)", "The offender")
  where <- c(Residential = "at a residential address", Commercial = "at a retail premises",
             `Public space` = "in a public area", `Licensed venue` = "outside a licensed venue",
             Transport = "at a transport hub", Other = "at a location")[I$place_type]
  where[is.na(where)] <- "at a location"
  when <- sprintf("at approx %02d%02dhrs", I$hour, I$minute)
  when[is.na(I$hour)] <- "at an unknown time"
  txt <- character(n)
  S <- function(pool) cs_sample_from(pool, n)
  money <- sprintf("$%s", format(round(rlnorm(n, 6, 1)), big.mark = ",", trim = TRUE))
  tpl <- list(
    `01` = sprintf("Police attended %s %s following a report of a deceased person. Investigation indicates the victim died from injuries inflicted by %s.",
                   where, when, tolower(off)),
    `02` = sprintf("%s assaulted the victim %s %s by %s. Victim sustained %s.", off, where, when,
                   S(c("punching them several times to the face", "pushing them to the ground",
                       "striking them with a bottle", "kicking them while they were on the ground",
                       "grabbing them by the throat", "slapping them across the face")),
                   S(c("minor bruising", "a laceration requiring treatment", "no visible injuries",
                       "swelling to the face", "injuries requiring hospital treatment"))),
    `03` = sprintf("Complainant reported a sexual offence committed %s. Statement obtained and matter referred to specialist investigators.",
                   S(c("at a private residence", "after a social event", "at a known address", "in a public area"))),
    `04` = sprintf("%s %s. %s", off,
                   S(c("sent the victim repeated threatening messages", "followed the victim on multiple occasions",
                       "threatened to harm the victim", "engaged in conduct that endangered members of the public")),
                   S(c("Victim fearful for their safety.", "Screenshots provided to police.", "Witness details obtained."))),
    `05` = sprintf("%s approached the victim %s %s, demanded %s and %s. Offender(s) fled on foot.", off, where, when,
                   S(c("their wallet", "their mobile phone", "cash", "their bag")),
                   S(c("threatened violence", "produced a knife", "pushed the victim", "made verbal threats"))),
    `06` = sprintf("%s entered the premises %s while unoccupied. %s removed. %s", off,
                   S(c("via an unlocked rear door", "by forcing a front window", "through an open garage",
                       "by smashing a glass sliding door", "by an unknown method")),
                   S(c("Jewellery and cash were", "A laptop and car keys were", "Power tools were",
                       "Electronic devices were", "Nothing was")),
                   S(c("No CCTV located.", "Scene examined by forensic officers.", "Neighbours canvassed with negative result.", ""))),
    `07` = sprintf("%s took %s %s %s without consent.", off,
                   S(c("a wallet", "groceries", "a bicycle", "a mobile phone", "fuel (drive-off)",
                       "a motor vehicle", "items from a parked vehicle")), where, when),
    `08` = sprintf("Victim reported unauthorised transactions totalling approx %s. %s", money,
                   S(c("Card details believed compromised online.", "Victim responded to a scam phone call.",
                       "Funds transferred after a fake invoice was received.", "Account accessed without authority."))),
    `09` = sprintf("During %s %s, police located %s in the possession of the offender.",
                   S(c("a street check", "a vehicle intercept", "the execution of a search warrant")), where,
                   S(c("a small quantity of cannabis", "a clip seal bag containing a crystalline substance",
                       "several unlabelled tablets", "drug utensils"))),
    `10` = sprintf("Police located %s in the possession of %s %s %s.",
                   S(c("a knife", "a knuckle duster", "an unregistered firearm", "a machete", "a replica pistol")),
                   tolower(off), where, when),
    `11` = sprintf("%s damaged %s %s %s. Estimated damage approx %s.", off,
                   S(c("a fence", "a vehicle window", "a shop front window", "public signage", "a wall with graffiti")),
                   where, when, money),
    `12` = sprintf("%s was observed %s %s %s.", off,
                   S(c("behaving in a disorderly manner", "using offensive language toward members of the public",
                       "fighting in a public place", "creating a disturbance")), where, when),
    `13` = sprintf("%s was intercepted driving a vehicle %s. %s", off, when,
                   S(c("Roadside breath test returned a positive reading.", "Driver was unlicensed.",
                       "Vehicle was unregistered and uninsured.", "Driver failed to stop for police."))),
    `14` = sprintf("%s breached the conditions of %s by %s.", off,
                   S(c("a domestic violence order", "bail", "a probation order", "a parole order")),
                   S(c("contacting the protected person", "failing to report as required",
                       "being found outside curfew hours", "attending a prohibited location"))),
    `15` = sprintf("%s %s.", off, S(c("provided false information to a government agency",
                                      "obstructed a government official", "hindered a public officer"))),
    `16` = sprintf("%s was observed %s.", off, S(c("illegally dumping household waste",
                                                   "clearing protected vegetation without a permit"))),
    `17` = sprintf("%s was dealt with for a miscellaneous regulatory offence %s.", off, where))
  for (cd in unique(I$code)) {
    ix <- which(I$code == cd)
    txt[ix] <- trimws(tpl[[cd]][ix])
  }
  dv <- I$victim_relationship %in% c("Intimate partner", "Family member")
  dv_s <- S(c("The parties are in a domestic relationship.",
              "The victim and offender were previously in a relationship.",
              "Police have attended the address previously for domestic matters."))
  txt[dv] <- paste(txt[dv], dv_s[dv])
  mh_s <- S(c("Offender presented as disoriented and was speaking incoherently.",
              "Family advised the offender has a history of mental illness and had stopped taking prescribed medication.",
              "Offender was transported to hospital for a mental health assessment.",
              "Offender expressed beliefs that they were being followed and watched.",
              "Witness stated the offender appeared to be experiencing a psychotic episode.",
              "Offender was detained under emergency mental health provisions."))
  ad_s <- S(c("Offender was heavily intoxicated at the time.", "Offender smelt strongly of liquor.",
              "Offender appeared affected by an unknown substance.",
              "Offender admitted to using methamphetamine earlier that day."))
  neg_s <- S(c("No mental health concerns were identified.", "Offender denied any history of mental illness.",
               "Offender did not appear affected by alcohol or drugs.", "Mental health screening completed; nil concerns noted."))
  txt[I$mh_flag] <- paste(txt[I$mh_flag], mh_s[I$mh_flag])
  txt[I$ad_flag] <- paste(txt[I$ad_flag], ad_s[I$ad_flag])
  txt[I$neg_flag] <- paste(txt[I$neg_flag], neg_s[I$neg_flag])
  txt
}

## ---------------------------------------------------------------------
## Main generator
## ---------------------------------------------------------------------
cs_generate <- function(spec) {
  spec <- cs_merge(cs_defaults(), spec)
  cs_set_seed(spec$seed)
  log <- character(0)
  note <- function(...) log <<- c(log, paste0(...))

  ## Offence divisions and mix ----------------------------------------
  div <- cs_divisions()
  sel <- unlist(spec$offence$divisions)
  if (length(sel)) div <- div[code %in% sprintf("%02d", as.integer(sel))]
  wts <- unlist(spec$offence$weights)
  if (length(wts)) {
    m <- match(sprintf("%02d", as.integer(names(wts))), div$code)
    div[m[!is.na(m)], w_default := as.numeric(wts[!is.na(m)])]
  }
  if (!isTRUE(spec$offence$include_unsolved)) div[, p_unsolved := 0]
  K <- nrow(div)
  pi_all <- div$w_default / sum(div$w_default)

  ## Calendar and intensity -------------------------------------------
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

  ## Offenders (persons) ----------------------------------------------
  n <- as.integer(spec$size$n_persons)
  if (n > N_s) { note("n_persons reduced from ", n, " to ", N_s, " (each offender needs >= 1 solved incident)"); n <- N_s }
  oc <- spec$signals$offender_concentration
  P <- data.table(person_id = sprintf("P%06d", seq_len(n)))
  P[, chronic := runif(.N) < (oc$chronic_share %||% 0.18)]
  P[, sex := fifelse(runif(.N) < (spec$demographics$male_share %||% 0.75), "Male", "Female")]
  min_age <- spec$demographics$min_age %||% 10
  # Onset: early and concentrated for the chronic group, later with a long
  # adult-onset tail otherwise; careers longer for the chronic group (illustrative)
  P[, onset_age := min_age + fifelse(chronic, rgamma(.N, 2.5, scale = 1.6), rgamma(.N, 1.5, scale = 10))]
  P[, career_yrs := fifelse(chronic, 3 + rgamma(.N, 2, scale = 6), rexp(.N, 1 / 4))]
  # Each career is anchored on a day drawn in proportion to the intensity, so
  # offender coverage over time follows the requested trend/season/events
  P[, anchor := cs_rday(G0s, rep(1L, .N), rep(nd, .N))]
  P[, cs_day := as.integer(round(anchor - 1L - runif(.N) * career_yrs * 365.25))]
  P[, a := pmax(1L, cs_day + 1L)]
  P[, b := pmin(nd, as.integer(round(cs_day + pmax(1, career_yrs * 365.25))) + 1L)]
  P[b < a, b := a]
  P[, dob := start + cs_day - as.integer(round(onset_age * 365.25))]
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

  # Latent mental-health indicator: mention rate ~ q*0.5 + (1-q)*0.01
  r_mh <- spec$signals$mo_signals$mental_health %||% 0
  q_mh <- min(1, max(0, (r_mh - 0.01) / 0.49))
  P[, mh_latent := runif(.N) < q_mh]

  # Person-specific offence mixes (Dirichlet around the solved mix)
  alpha <- switch(spec$offence$specialisation %||% "moderate",
                  versatile = 30, moderate = 6, specialised = 1, 6)
  Mx <- matrix(rgamma(n * K, shape = rep(alpha * pi_s, each = n)), n, K) + 1e-12

  ## Solved incidents --------------------------------------------------
  pidx <- rep(seq_len(n), P$n_offences)
  day  <- cs_rday(G0s, P$a[pidx], P$b[pidx])
  k    <- cs_rcat(Mx[pidx, , drop = FALSE] * gk[day, , drop = FALSE])
  I <- data.table(person_id = P$person_id[pidx], day = day, k = k)

  ## Unsolved incidents (no offender identified) ----------------------
  if (N_u > 0) {
    pi_u <- pi_all * div$p_unsolved; pi_u <- pi_u / sum(pi_u)
    G0u  <- c(0, cumsum(as.vector(gk %*% pi_u)))
    du   <- cs_rday(G0u, rep(1L, N_u), rep(nd, N_u))
    ku   <- cs_rcat(gk[du, , drop = FALSE] * matrix(pi_u, N_u, K, byrow = TRUE))
    I <- rbind(I, data.table(person_id = NA_character_, day = du, k = ku))
  }
  I[, code := div$code[k]]
  I[, offence_division := div$label[k]]
  I[, against_person := div$against_person[k]]

  ## Places -------------------------------------------------------------
  G <- cs_places(spec, as.integer(spec$size$n_places))
  PL <- G$places
  aff <- cs_affinity()
  I[, place_idx := NA_integer_]
  for (cd in unique(I$code)) {
    ix <- which(I$code == cd)
    pr <- PL$w * aff[cd, PL$place_type]
    I[ix, place_idx := sample.int(nrow(PL), length(ix), replace = TRUE, prob = pr)]
  }

  ## Near-repeat burglary (Townsley, Homel & Chaseling 2003) -----------
  I[, near_repeat_of := NA_integer_]
  nr <- spec$signals$near_repeat
  bix <- which(I$code == "06")
  if (isTRUE(nr$enabled) && length(bix) > 20) {
    # children are drawn from unsolved burglaries so offender careers stay intact
    bun <- bix[is.na(I$person_id[bix])]
    n_nr <- as.integer(round(min(0.5, nr$share %||% 0.1) * length(bix)))
    n_nr <- max(0L, min(n_nr, length(bun)))
  }
  if (isTRUE(nr$enabled) && length(bix) > 20 && n_nr > 0) {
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

  ## Dates and times ------------------------------------------------------
  I[, date := days[day]]
  tod_p <- list(night   = c(6,5,4,3,2,1,1,1,1,1,2,2,2,2,2,3,3,3,4,5,6,7,8,8),
                evening = c(3,2,2,1,1,1,1,2,2,3,3,4,4,4,4,5,5,6,7,7,7,6,5,4),
                day     = c(1,1,1,1,1,1,2,3,5,6,6,6,6,6,6,6,5,5,4,3,3,2,2,1))
  I[, tod := div$tod[k]]
  I[, hour := NA_integer_]
  for (tp in names(tod_p)) {
    ix <- which(I$tod == tp)
    if (length(ix)) I[ix, hour := sample.int(24L, length(ix), TRUE, prob = tod_p[[tp]]) - 1L]
  }
  I[, minute := sample.int(60L, .N, TRUE) - 1L]

  ## Sort chronologically and assign IDs ----------------------------------
  I[, row0 := .I]
  setorder(I, date, hour, minute, row0)
  I[, incident_id := sprintf("I%07d", .I)]
  remap <- integer(nrow(I)); remap[I$row0] <- seq_len(nrow(I))
  I[, near_repeat_of := fifelse(is.na(near_repeat_of), NA_character_,
                                sprintf("I%07d", remap[near_repeat_of]))]
  I[, c("place_id", "lat", "lon", "place_type", "area_id", "disadv_quintile") :=
        PL[place_idx, .(place_id, lat, lon, place_type, area_id, disadv_quintile)]]

  ## Victims and relationships (illustrative mixes) ----------------------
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
  I[, victim_id := NA_character_]
  rv <- spec$signals$repeat_victimisation
  ipv <- which(I$victim_relationship == "Intimate partner")
  if (length(ipv)) {
    rho <- rv$ipv_same_partner %||% 0.85
    tmp <- I[ipv, .(i = ipv, person_id)]
    tmp[, seq := seq_len(.N), by = person_id]
    tmp[, newp := seq == 1L | runif(.N) > rho]
    tmp[, partner := cumsum(newp), by = person_id]
    I[tmp$i, victim_id := paste0("VP", substring(tmp$person_id, 2), "_", tmp$partner)]
  }
  oth <- which(I$against_person & is.na(I$victim_id))
  if (length(oth)) {
    lev <- switch(rv$level %||% "moderate", none = c(50, 50), low = c(5, 5),
                  moderate = c(3, 0.5), high = c(2, 0.2), c(3, 0.5))
    M <- as.integer(ceiling(length(oth) * lev[1]))
    vw <- rgamma(M, shape = lev[2], rate = lev[2])
    I[oth, victim_id := sprintf("VQ%07d", sample.int(M, length(oth), TRUE, prob = vw))]
  }
  # Victim attributes (drawn once per victim at first victimisation; illustrative)
  V <- if (any(!is.na(I$victim_id)))
    I[!is.na(victim_id), .(first_date = min(date), last_date = max(date), n_victimisations = .N,
                           rel = victim_relationship[which.min(date)], code = code[which.min(date)]),
      by = victim_id] else data.table()
  if (nrow(V)) {
    fem <- c(`Intimate partner` = .75, `Family member` = .60, Acquaintance = .45, Stranger = .35, `Not stated` = .45)
    pf <- fem[V$rel]; pf[V$code == "03"] <- 0.85
    V[, sex := fifelse(runif(.N) < pf, "Female", "Male")]
    nv <- nrow(V)
    a_ipv <- 18 + rgamma(nv, 4, scale = 4); a_fam <- runif(nv, 0, 80)
    a_acq <- 12 + rgamma(nv, 3, scale = 6); a_oth <- 15 + rgamma(nv, 3, scale = 7)
    age <- fifelse(V$rel == "Intimate partner", a_ipv,
           fifelse(V$rel == "Family member", a_fam,
           fifelse(V$rel == "Acquaintance", a_acq, a_oth)))
    V[, dob := first_date - as.integer(round(pmin(95, age) * 365.25 + runif(.N, 0, 364)))]
    V[, c("rel", "code") := NULL]
    I[V, victim_age := as.integer(floor(cs_days_between(date, i.dob) / 365.25)), on = "victim_id"]
  } else I[, victim_age := NA_integer_]

  ## Offender age at offence ------------------------------------------------
  I[P, `:=`(offender_age = as.integer(floor(cs_days_between(date, i.dob) / 365.25)), offender_sex = i.sex,
            mh_latent = i.mh_latent), on = "person_id"]
  I[, age_group := fifelse(is.na(offender_age), NA_character_,
                           fifelse(offender_age < 18L, "Youth (<18)", "Adult (18+)"))]

  ## MO text signals ---------------------------------------------------------
  ms <- spec$signals$mo_signals
  I[, mh_flag := !is.na(person_id) & runif(.N) < fifelse(mh_latent %in% TRUE, 0.5, 0.01)]
  I[, ad_flag := !is.na(person_id) & runif(.N) < (ms$alcohol_drugs %||% 0)]
  I[, neg_flag := isTRUE(ms$hard_negatives) & !mh_flag & !ad_flag & !is.na(person_id) & runif(.N) < 0.05]
  I[, dv_context := victim_relationship %in% c("Intimate partner", "Family member")]
  I[, status := fifelse(is.na(person_id), "No offender identified", "Offender identified")]
  if (isTRUE(spec$fields$mo_text)) I[, mo_text := cs_mo_text(I)]

  # Clean ground truth (before any data-quality problems are injected)
  truth <- I[, .(incident_id, person_id, true_date = date, code, place_idx, victim_id, mh_flag, ad_flag)]

  ## Data-quality injection (with ground truth) --------------------------------
  dq <- spec$data_quality
  QA <- data.table(incident_id = character(0), error_type = character(0),
                   column = character(0), true_value = character(0))
  PA <- P[, .(person_id, sex, dob, chronic_latent = chronic, mh_latent)]
  IDT <- data.table(person_id = character(0), true_person_id = character(0))
  idf <- (dq$id_fragmentation_pct %||% 0) / 100
  if (idf > 0) {
    ix <- which(!is.na(I$person_id) & runif(nrow(I)) < idf)
    if (length(ix)) {
      IDT <- data.table(person_id = sprintf("P9%05d", seq_along(ix)), true_person_id = I$person_id[ix])
      QA <- rbind(QA, data.table(incident_id = I$incident_id[ix], error_type = "id_fragmentation",
                                 column = "person_id", true_value = I$person_id[ix]))
      I[ix, person_id := IDT$person_id]
      ali <- PA[IDT, on = c(person_id = "true_person_id"),
                .(person_id = i.person_id, sex, dob = dob + sample(-1:1, .N, TRUE),
                  chronic_latent = NA, mh_latent = NA)]
      PA <- rbind(PA, ali)
    }
  }
  mp <- (dq$missing_pct %||% 0) / 100
  if (mp > 0) {
    for (cl in c("hour", "place_type", "victim_relationship", "victim_age", "offender_age", "lat")) {
      pm <- if (identical(dq$missing_mechanism, "MAR"))
        mp * fifelse(I$status == "No offender identified", 2, 0.75) else rep(mp, nrow(I))
      ix <- which(!is.na(I[[cl]]) & runif(nrow(I)) < pm)
      if (!length(ix)) next
      QA <- rbind(QA, data.table(incident_id = I$incident_id[ix], error_type = "missing",
                                 column = cl, true_value = as.character(I[[cl]][ix])))
      set(I, ix, cl, NA)
      if (cl == "lat") set(I, ix, "lon", NA)          # geocode failure drops both coordinates
    }
  }
  I[, date_recorded := date]
  de <- (dq$date_error_pct %||% 0) / 100
  if (de > 0) {
    ix <- which(mday(I$date) <= 12L & mday(I$date) != month(I$date) & runif(nrow(I)) < de)
    if (length(ix)) {
      QA <- rbind(QA, data.table(incident_id = I$incident_id[ix], error_type = "day_month_swap",
                                 column = "date", true_value = as.character(I$date[ix])))
      I[ix, date_recorded := as.IDate(sprintf("%d-%02d-%02d", year(date), mday(date), month(date)))]
    }
  }
  dup <- (dq$duplicate_pct %||% 0) / 100
  if (dup > 0) {
    ix <- which(runif(nrow(I)) < dup)
    if (length(ix)) {
      QA <- rbind(QA, data.table(incident_id = I$incident_id[ix], error_type = "duplicate_row",
                                 column = "(row)", true_value = "1 record"))
      I <- rbind(I, I[ix])
      setorder(I, incident_id)
    }
  }

  ## Person and victim summaries (as recorded) ---------------------------------
  agg <- I[!is.na(person_id) & !duplicated(incident_id),
           .(n_offences_recorded = .N, first_offence = min(date_recorded),
             last_offence = max(date_recorded), n_divisions = uniqueN(code)), by = person_id]
  Off <- PA[agg, on = "person_id"]
  setorder(Off, person_id)
  Vic <- if (nrow(V)) V[, .(victim_id, sex, dob, n_victimisations, first_victimisation = first_date,
                            last_victimisation = last_date)] else data.table()

  ## Assemble output tables ------------------------------------------------------
  f <- spec$fields
  I[, year := year(date_recorded)]
  src <- c("incident_id", "date_recorded", "year")
  if (isTRUE(f$time_of_day)) src <- c(src, "hour")
  if (isTRUE(f$offence_type)) src <- c(src, "code", "offence_division")
  if (isTRUE(f$outcome)) src <- c(src, "status")
  src <- c(src, "person_id")
  if (isTRUE(f$offender_demographics)) src <- c(src, "offender_age", "age_group", "offender_sex")
  if (isTRUE(f$location)) src <- c(src, "place_id", "place_type", "lat", "lon", "area_id",
                                   "disadv_quintile", "near_repeat_of")
  if (any(I$against_person)) {
    src <- c(src, "victim_id")
    if (isTRUE(f$victim_relationship)) src <- c(src, "victim_relationship")
    if (isTRUE(f$victim_demographics)) src <- c(src, "victim_age")
  }
  if (isTRUE(f$mo_text)) src <- c(src, "mo_text", "mh_flag", "ad_flag", "neg_flag", "dv_context")
  Inc <- I[, ..src]
  setnames(Inc, c("date_recorded", "code"), c("date", "offence_code"), skip_absent = TRUE)

  units <- unlist(spec$units)
  out <- list(incidents = Inc)
  if ("offender" %in% units)
    out$offenders <- if (isTRUE(f$offender_demographics)) Off else Off[, !c("sex", "dob")]
  if ("victim" %in% units && nrow(Vic))
    out$victims <- if (isTRUE(f$victim_demographics)) Vic else Vic[, !c("sex", "dob")]
  if ("place" %in% units) {
    out$places <- PL[, .(place_id, lat, lon, place_type, area_id, disadv_quintile)]
    yrs <- as.integer(spec$time$start_year):as.integer(spec$time$end_year)
    py <- truth[, .N, by = .(place_id = PL$place_id[place_idx], year = year(true_date))]
    py <- py[CJ(place_id = PL$place_id, year = yrs), on = c("place_id", "year")]
    py[is.na(N), N := 0L]; setnames(py, "N", "n_incidents")
    out$place_year_counts <- py
    am <- truth[, .N, by = .(area_id = PL$area_id[place_idx], year_month = format(true_date, "%Y-%m"))]
    am <- am[CJ(area_id = G$areas$area_id, year_month = unique(format(days, "%Y-%m"))),
             on = c("area_id", "year_month")]
    am[is.na(N), N := 0L]; setnames(am, "N", "n_incidents")
    out$area_month_counts <- am
    out$areas <- G$areas[, .(area_id, area_row, area_col, disadv_quintile)]
  }
  sig_ev <- spec$signals$policy_events
  if (length(sig_ev)) {
    out$policy_events <- rbindlist(lapply(sig_ev, function(ev) data.table(
      date = as.character(ev$date), end_date = as.character(ev$end_date %||% ""),
      label = as.character(ev$label %||% ""), effect = as.character(ev$effect %||% "level"),
      level_pct = as.numeric(ev$level_pct %||% 0), slope_pct = as.numeric(ev$slope_pct %||% 0),
      ramp_months = as.numeric(ev$ramp_months %||% 0),
      divisions = paste(sprintf("%02d", as.integer(unlist(ev$divisions))), collapse = ";"))))
  }
  if (nrow(QA)) out$qa_truth <- QA
  if (nrow(IDT)) out$id_truth <- IDT

  attr(out, "truth") <- list(incidents = truth, persons = P, places = PL, div = div,
                             pi_all = pi_all, days = days, gk = gk, N_target = N,
                             chronic_calibrated = calibrated)
  attr(out, "spec") <- spec
  attr(out, "log") <- log
  out
}

## ---------------------------------------------------------------------
## Verification: does the data show what the spec asked for?
## ---------------------------------------------------------------------
cs_verify <- function(out, spec = attr(out, "spec")) {
  # Each check compares a requested property with what the data show.
  # Tolerances widen with sampling error, so small datasets are not failed
  # for noise; checks that cannot be assessed are reported with pass = NA.
  tr <- attr(out, "truth"); TT <- tr$incidents; sig <- spec$signals
  chk <- list()
  add <- function(check, target, observed, tol, note = "") {
    pass <- if (is.na(tol) || is.na(target)) NA else abs(observed - target) <= tol
    chk[[length(chk) + 1L]] <<- data.table(check = check, target = round(target, 3),
                                          observed = round(observed, 3), tolerance = round(tol, 3),
                                          pass = pass, note = note)
  }
  ptol <- function(p, n, floor_) max(floor_, 3 * sqrt(max(p * (1 - p), 1e-6) / max(1, n)))
  add("Total incidents (unique)", tr$N_target, nrow(TT), 0)

  oc <- sig$offender_concentration
  chronic_ids <- tr$persons[chronic == TRUE, person_id]
  ns <- TT[!is.na(person_id), .N]
  if (length(chronic_ids)) {
    obs <- TT[!is.na(person_id), mean(person_id %in% chronic_ids)]
    if (isTRUE(tr$chronic_calibrated))
      add("Share of solved incidents by chronic group", oc$offence_share, obs,
          ptol(oc$offence_share, ns, 0.03) + 0.02,
          sprintf("chronic group = %.1f%% of offenders", 100 * mean(tr$persons$chronic)))
    else add("Share of solved incidents by chronic group", oc$offence_share, obs, NA,
             "not calibrated: too few solved incidents per offender for this target")
  }

  pc <- sig$place_concentration
  if (isTRUE(pc$enabled)) {
    cnt <- sort(tabulate(TT$place_idx, nbins = nrow(tr$places)), decreasing = TRUE)
    pct_half <- 100 * which(cumsum(cnt) >= sum(cnt) / 2)[1] / length(cnt)
    sparse <- nrow(TT) / nrow(tr$places) < 5
    add("% of places holding 50% of incidents", pc$top_pct_for_half, pct_half,
        if (sparse) NA else max(1.5, 200 / nrow(tr$places)),
        if (sparse) "informational: fewer than 5 incidents per place, so observed concentration is inflated by sparse counts (Chalfin, Kaplan & Cuellar 2021)"
        else "sparse counts push observed concentration above the target (Chalfin, Kaplan & Cuellar 2021)")
  }

  yr <- TT[, .N, by = .(y = year(true_date))][order(y)]
  if (nrow(yr) >= 3) {
    fit <- glm(N ~ y, family = poisson, data = yr)
    b <- coef(fit)[["y"]]; se <- sqrt(vcov(fit)["y", "y"])
    has_ev <- length(sig$policy_events) > 0
    add("Annual % change (all incidents, Poisson)", sig$trend$annual_pct_change %||% 0,
        100 * (exp(b) - 1), if (has_ev) NA else max(1.5, 2.5 * 100 * exp(b) * se),
        if (has_ev) "informational: policy events also move the series (see event checks)" else "")
  }

  if (isTRUE(sig$seasonality$enabled) && (sig$seasonality$amplitude %||% 0) >= 0.03) {
    yrs <- unique(year(tr$days))
    dd <- TT[, .N, by = .(doy = yday(true_date))][data.table(doy = 1:366), on = "doy"]
    dd[is.na(N), N := 0L]
    dd[, expo := fifelse(doy == 366L, sum(yrs %% 4 == 0 & (yrs %% 100 != 0 | yrs %% 400 == 0)), length(yrs))]
    dd <- dd[expo > 0]
    dd[, `:=`(cc = cos(2 * pi * doy / 365.25), ss = sin(2 * pi * doy / 365.25))]
    fit <- glm(N ~ cc + ss + offset(log(expo)), family = poisson, data = dd)
    bc <- coef(fit)[["cc"]]; bs <- coef(fit)[["ss"]]; V <- vcov(fit)[c("cc", "ss"), c("cc", "ss")]
    amp <- sqrt(bc^2 + bs^2)
    g <- c(bc, bs) / amp; se_amp <- sqrt(drop(t(g) %*% V %*% g))
    peak_doy <- (atan2(bs, bc) * 365.25 / (2 * pi)) %% 365.25
    tgt_doy <- ((sig$seasonality$peak_month %||% 1) - 1) * 30.44 + 15
    dm <- abs(peak_doy - tgt_doy); dm <- min(dm, 365.25 - dm) / 30.44
    add("Seasonal peak: distance from requested peak (months)", 0, dm,
        max(1, 2.5 * (se_amp / amp) * 12 / (2 * pi)),
        sprintf("cosinor peak at day %.0f of the year; requested month %d", peak_doy,
                as.integer(sig$seasonality$peak_month)))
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
    sub <- TT[code %in% tr$div$code[cols]]
    n_post <- sub[true_date >= d0 & true_date < d0 + 365L, .N]
    n_pre  <- sub[true_date >= d0 - 365L & true_date < d0, .N]
    add(sprintf("Event '%s': 12-month post/pre ratio", ev$label %||% ev$date), expct,
        n_post / max(1, n_pre), max(0.05, 2.5 * expct * sqrt(1 / max(1, n_pre) + 1 / max(1, n_post))),
        sprintf("expected ratio from the intensity function (includes trend and season); n_pre = %d, n_post = %d", n_pre, n_post))
  }

  vt <- TT[!is.na(victim_id), .N, by = victim_id]
  if (nrow(vt)) add("% of victims with 2+ victimisations", NA, 100 * mean(vt$N >= 2), NA,
                    sprintf("informational: these victims account for %.1f%% of victim-linked incidents",
                            100 * sum(vt$N[vt$N >= 2]) / sum(vt$N)))
  ms <- sig$mo_signals
  if (isTRUE(spec$fields$mo_text) && ns > 0) {
    # MH mentions cluster within offenders: use the effective sample size
    npp <- TT[!is.na(person_id), .N, by = person_id]$N
    n_eff <- sum(npp)^2 / sum(npp^2)
    add("MH mention rate (solved incidents)", ms$mental_health %||% 0,
        TT[!is.na(person_id), mean(mh_flag)], ptol(ms$mental_health %||% 0, n_eff, 0.02),
        sprintf("offender-level latent indicator; tolerance uses effective n = %.0f offenders", n_eff))
    add("Alcohol/drug mention rate (solved incidents)", ms$alcohol_drugs %||% 0,
        TT[!is.na(person_id), mean(ad_flag)], ptol(ms$alcohol_drugs %||% 0, ns, 0.02))
  }
  rbindlist(chk)
}

## ---------------------------------------------------------------------
## Codebook and writing
## ---------------------------------------------------------------------
cs_codebook <- function(out) {
  d <- rbindlist(list(
    list("incidents", "incident_id", "character", "Unique incident identifier (chronological order)"),
    list("incidents", "date", "date", "Recorded offence date (YYYY-MM-DD); may contain injected day/month swaps, see qa_truth"),
    list("incidents", "year", "integer", "Calendar year of recorded date"),
    list("incidents", "hour", "integer", "Hour of offence (0-23), drawn from an offence-specific profile"),
    list("incidents", "offence_code", "character", "ANZSOC 2023 division code (01-17)"),
    list("incidents", "offence_division", "character", "ANZSOC 2023 division label"),
    list("incidents", "status", "character", "Offender identified / No offender identified"),
    list("incidents", "person_id", "character", "Offender identifier (NA when no offender identified); P9xxxxx = fragmented alias, see id_truth"),
    list("incidents", "offender_age", "integer", "Offender age in completed years at offence date"),
    list("incidents", "age_group", "character", "Youth (<18) / Adult (18+)"),
    list("incidents", "offender_sex", "character", "Offender sex"),
    list("incidents", "place_id", "character", "Place identifier (see places)"),
    list("incidents", "place_type", "character", "Place type"),
    list("incidents", "lat", "numeric", "Latitude (WGS84) of the place; synthetic, may fall on water or non-urban land"),
    list("incidents", "lon", "numeric", "Longitude (WGS84)"),
    list("incidents", "area_id", "character", "Synthetic grid area containing the place"),
    list("incidents", "disadv_quintile", "integer", "Area disadvantage quintile (1 = most disadvantaged, SEIFA-style)"),
    list("incidents", "near_repeat_of", "character", "Ground truth: incident this near-repeat burglary was generated from"),
    list("incidents", "victim_id", "character", "Victim identifier (offences against the person only)"),
    list("incidents", "victim_relationship", "character", "Relationship of victim to offender"),
    list("incidents", "victim_age", "integer", "Victim age in completed years at offence date"),
    list("incidents", "mo_text", "character", "Synthetic police MO narrative"),
    list("incidents", "mh_flag", "logical", "Ground truth: MO text contains a mental-health indicator"),
    list("incidents", "ad_flag", "logical", "Ground truth: MO text contains an alcohol/drug indicator"),
    list("incidents", "neg_flag", "logical", "Ground truth: MO text contains a negated (hard-negative) mention"),
    list("incidents", "dv_context", "logical", "Ground truth: intimate-partner or family relationship"),
    list("offenders", "person_id", "character", "Offender identifier"),
    list("offenders", "sex", "character", "Sex"),
    list("offenders", "dob", "date", "Date of birth"),
    list("offenders", "chronic_latent", "logical", "Ground truth: member of the high-rate (chronic) latent group"),
    list("offenders", "mh_latent", "logical", "Ground truth: latent mental-health indicator driving MO mentions"),
    list("offenders", "n_offences_recorded", "integer", "Number of incidents recorded in the window"),
    list("offenders", "first_offence", "date", "First recorded offence date in window"),
    list("offenders", "last_offence", "date", "Last recorded offence date in window"),
    list("offenders", "n_divisions", "integer", "Number of distinct ANZSOC divisions offended"),
    list("victims", "victim_id", "character", "Victim identifier (VP = intimate-partner dyad, VQ = pooled)"),
    list("victims", "sex", "character", "Sex"),
    list("victims", "dob", "date", "Date of birth"),
    list("victims", "n_victimisations", "integer", "Number of recorded victimisations"),
    list("victims", "first_victimisation", "date", "First victimisation date"),
    list("victims", "last_victimisation", "date", "Last victimisation date"),
    list("places", "place_id", "character", "Place identifier"),
    list("places", "lat", "numeric", "Latitude (WGS84)"),
    list("places", "lon", "numeric", "Longitude (WGS84)"),
    list("places", "place_type", "character", "Place type"),
    list("places", "area_id", "character", "Synthetic grid area"),
    list("places", "disadv_quintile", "integer", "Area disadvantage quintile (1 = most disadvantaged)"),
    list("place_year_counts", "place_id", "character", "Place identifier"),
    list("place_year_counts", "year", "integer", "Calendar year (true offence date)"),
    list("place_year_counts", "n_incidents", "integer", "Unique incidents (zeros included)"),
    list("area_month_counts", "area_id", "character", "Area identifier"),
    list("area_month_counts", "year_month", "character", "YYYY-MM (true offence date)"),
    list("area_month_counts", "n_incidents", "integer", "Unique incidents (zeros included)"),
    list("areas", "area_id", "character", "Area identifier"),
    list("areas", "area_row", "integer", "Grid row (0 = southern edge)"),
    list("areas", "area_col", "integer", "Grid column (0 = western edge)"),
    list("areas", "disadv_quintile", "integer", "Area disadvantage quintile (1 = most disadvantaged)"),
    list("policy_events", "date", "date", "Event start date"),
    list("policy_events", "end_date", "date", "Event end date (blank = permanent)"),
    list("policy_events", "label", "character", "Event label"),
    list("policy_events", "effect", "character", "level / slope / both"),
    list("policy_events", "level_pct", "numeric", "Level change (%) applied after the event"),
    list("policy_events", "slope_pct", "numeric", "Additional annual % change after the event"),
    list("policy_events", "ramp_months", "numeric", "Months over which the level change phases in"),
    list("policy_events", "divisions", "character", "Affected ANZSOC divisions (; separated)"),
    list("qa_truth", "incident_id", "character", "Incident with an injected data-quality problem"),
    list("qa_truth", "error_type", "character", "missing / day_month_swap / duplicate_row / id_fragmentation"),
    list("qa_truth", "column", "character", "Affected column"),
    list("qa_truth", "true_value", "character", "Value before the error was injected"),
    list("id_truth", "person_id", "character", "Alias offender identifier"),
    list("id_truth", "true_person_id", "character", "True offender identifier")))
  setnames(d, c("table", "variable", "type", "description"))
  present <- rbindlist(lapply(names(out), function(t) data.table(table = t, variable = names(out[[t]]))))
  d[present, on = c("table", "variable"), nomatch = NULL]
}

cs_write <- function(out, checks, dir = "output", codebook_extra = NULL) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  for (nm in names(out)) fwrite(out[[nm]], file.path(dir, paste0(nm, ".csv")))
  cb <- cs_codebook(out)
  if (length(codebook_extra) && nrow(codebook_extra)) cb <- unique(rbind(cb, codebook_extra, fill = TRUE),
                                                                   by = c("table", "variable"))
  undoc <- rbindlist(lapply(names(out), function(t) data.table(table = t, variable = names(out[[t]]))))
  undoc <- undoc[!cb, on = c("table", "variable")]
  if (nrow(undoc)) message("UNDOCUMENTED COLUMNS (add to cs_custom_codebook): ",
                           paste(undoc$table, undoc$variable, sep = ".", collapse = ", "))
  fwrite(cb, file.path(dir, "codebook.csv"))
  fwrite(checks, file.path(dir, "verification.csv"))
  spec <- attr(out, "spec")
  info <- c(
    sprintf("engine_version: %s", CS_ENGINE_VERSION),
    sprintf("seed: %s", spec$seed),
    sprintf("r_version: %s", R.version.string),
    sprintf("platform: %s", R.version$platform),
    sprintf("data.table_version: %s", as.character(packageVersion("data.table"))),
    sprintf("rng_kind: %s", paste(RNGkind(), collapse = " / ")),
    sprintf("generated_at_utc: %s", format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")),
    sprintf("tables: %s", paste(sprintf("%s(%d rows)", names(out), vapply(out, nrow, 1L)), collapse = ", ")),
    sprintf("notes: %s", paste(attr(out, "log"), collapse = " | ")))
  files <- list.files(dir, pattern = "\\.csv$", full.names = TRUE)
  md5 <- tools::md5sum(files)
  info <- c(info, sprintf("md5 %s: %s", basename(files), unname(md5)))
  writeLines(info, file.path(dir, "run_info.txt"))
  invisible(md5)
}
