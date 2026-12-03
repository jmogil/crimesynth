// crimesynth: specification model, defaults, presets and serialisers.
// The spec mirrors cs_defaults() in generator/engine.R; keep the two in step.

export const APP_VERSION = '0.3.0';
export const SPEC_VERSION = '2.0';
export const REPO_URL = 'https://github.com/jmogil/crimesynth';
export const SITE_URL = 'https://crimesynth.synthdata.workers.dev/';

// Offence groups follow the 17 ANZSOC 2023 divisions (ABS, released 30/11/2023);
// `iccs` is an approximate concordance to ICCS v1.0 sections (UNODC 2015) made
// for crimesynth. Weights, unsolved shares and time-of-day profiles are
// illustrative and mirror cs_divisions().
export const DIVISIONS = [
  ['01', 'Homicide', true, 0.2, 0.10, 'night', '01'],
  ['02', 'Assault', true, 14, 0.30, 'night', '02'],
  ['03', 'Sexual offences', true, 3, 0.50, 'evening', '03'],
  ['04', 'Harm or endanger persons', true, 3, 0.40, 'day', '02'],
  ['05', 'Robbery, blackmail, and extortion', true, 1.5, 0.60, 'evening', '04'],
  ['06', 'Burglary', false, 7, 0.85, 'day', '05'],
  ['07', 'Theft', false, 25, 0.80, 'day', '05'],
  ['08', 'Fraud and related offences', false, 6, 0.70, 'day', '07'],
  ['09', 'Drug offences', false, 9, 0.03, 'evening', '06'],
  ['10', 'Weapons and explosives offences', false, 2, 0.15, 'evening', '09'],
  ['11', 'Property damage', false, 9, 0.85, 'night', '05'],
  ['12', 'Public order, health, and safety offences', false, 6, 0.20, 'night', '08'],
  ['13', 'Traffic and vehicle offences', false, 6, 0.05, 'evening', '09'],
  ['14', 'Offences against justice procedures and orders', false, 7, 0.02, 'day', '08'],
  ['15', 'Offences against government', false, 0.5, 0.30, 'day', '08'],
  ['16', 'Environmental offences', false, 0.3, 0.60, 'day', '10'],
  ['17', 'Miscellaneous offences', false, 1, 0.50, 'day', '11'],
].map(([code, label, person, w, pu, tod, iccs]) => ({ code, label, person, w, pu, tod, iccs }));

// Bounding boxes for coordinates only: no real addresses, streets or boundaries are used.
export const REGIONS = {
  generic: ['Generic (synthetic box at 0°N 0°E)', [-0.15, -0.15, 0.15, 0.15]],
  brisbane: ['Brisbane (metro)', [-27.62, 152.92, -27.33, 153.18]],
  seq: ['South East Queensland', [-28.20, 152.50, -26.45, 153.50]],
  sydney: ['Sydney (metro)', [-34.02, 150.92, -33.72, 151.28]],
  melbourne: ['Melbourne (metro)', [-37.95, 144.80, -37.65, 145.20]],
  auckland: ['Auckland', [-37.05, 174.60, -36.75, 174.95]],
  london: ['London', [51.38, -0.35, 51.62, 0.15]],
  new_york: ['New York City', [40.57, -74.05, 40.90, -73.75]],
  toronto: ['Toronto', [43.58, -79.64, 43.86, -79.12]],
  custom: ['Custom bounding box', null],
};

export const SOURCES = {
  wolfgang: 'Wolfgang, Figlio & Sellin (1972), Delinquency in a Birth Cohort: 6% of the 1945 Philadelphia cohort (18% of its offenders) accounted for 52% of recorded offences.',
  weisburd: 'Weisburd (2015), Criminology 53(2): 133-157: 50% of crime at 2.1-6% of street segments across eight cities.',
  townsley: 'Townsley, Homel & Chaseling (2003), British Journal of Criminology 43(3): 615-633: near-repeat burglary in a Brisbane police division.',
  farrell: 'Farrell & Pease (1993), Once Bitten, Twice Bitten, Home Office Crime Prevention Unit Paper 46.',
  farrington: 'Farrington (1986), Age and crime, Crime and Justice 7: 189-250: prevalence peaks in the teenage years, then declines.',
  mcdowall: 'McDowall, Loftin & Pate (2012), Journal of Quantitative Criminology 28(3): 389-410: all major crime rates show seasonal cycles, which vary by place.',
  anzsoc: 'ABS (2023), Australian and New Zealand Standard Offence Classification (ANZSOC) 2023.',
  iccs: 'UNODC (2015), International Classification of Crime for Statistical Purposes (ICCS) version 1.0: 11 level-1 sections; crimesynth maps its offence groups to these approximately.',
  chalfin: 'Chalfin, Kaplan & Cuellar (2021): observed crime concentration is partly a mechanical artefact of sparse counts.',
  gebru: 'Gebru et al. (2021), Datasheets for Datasets, Communications of the ACM 64(12): 86-92.',
  farrell15: 'Farrell, Laycock & Tilley (2015), Crime Science 4: 16: US arrest data consistent with the crime drop working through fewer adolescent onsets (the debut crime hypothesis).',
  matthews: 'Matthews & Minton (2018), European Journal of Criminology 15(3): 296-320: in Scotland 1989-2011 convicted offending fell for young people but rose in the mid-twenties to mid-forties, relatively more for women.',
  lauritsen09: 'Lauritsen, Heimer & Lynch (2009), Criminology 47(2): 361-399: female-to-male offending ratios for aggravated assault, robbery and simple assault rose in US victimisation-survey data, 1973-2005 (contested by Schwartz et al. 2009, Criminology 47(2): 401-426).',
  fosse: 'Fosse & Winship (2019), Annual Review of Sociology 45: 467-492: linear age, period and cohort effects are not jointly identified without further assumptions.',
  jennings: 'Jennings, Piquero & Reingle (2012), Aggression and Violent Behavior 17(1): 16-26: review of 37 studies of the victim-offender overlap.',
  lauritsen91: 'Lauritsen, Sampson & Laub (1991), Criminology 29(2): 265-292: delinquent involvement raised adolescents’ risk of victimisation.',
  reiss: 'Reiss (1988), Co-offending and criminal careers, Crime and Justice 10: 117-170: co-offending is most common among young offenders and declines with age.',
  beckett: 'Beckett, Nyrop & Pfingst (2006), Criminology 44(1): 105-138: racial disparity in Seattle drug arrests reflected police organisational practices, not only differences in offending.',
  fbi2019: 'FBI (2020), Crime in the United States, 2019: firearms were used in 73.7% of murders, 36.4% of robberies and 27.6% of aggravated assaults; handguns were 62.1% of firearms used in murders (Expanded Homicide Data Table 8: 6,368 handguns, 364 rifles, 200 shotguns, 3,326 other or type not stated).',
  fbi2018: 'FBI (2019), Crime in the United States, 2018, aggravated assault: firearms 26.1%, personal weapons 25.2%, knives or cutting instruments 17.3%, other weapons 31.5%.',
  statcan2024: 'Perreault (2026), Firearms and violent crime in Canada, 2024, Juristat (Statistics Canada 85-002-X): firearms in 38% of homicides; handguns in 59% of firearm-related violent crime in the provincial urban south and about 16% in the provincial rural north (rifles or shotguns 33%); fully automatic or sawed-off firearms about 5% overall; discharge with intent 19%; 32% of illegally owned homicide firearms with a known origin were stolen from a legal Canadian owner.',
};

// Weapon settings. Values without a source in the note are illustrative in every setting.
export const WEAPON_SETTINGS = {
  low: { label: 'Low firearm prevalence (illustrative)', note: 'All values illustrative.',
    v: { firearm_share: { homicide: 0.15, robbery: 0.08, serious_assault: 0.05, other_person: 0.005 },
      firearm_mix: { urban: { handgun: 0.55, long_gun: 0.15 }, rural: { handgun: 0.25, long_gun: 0.45 } },
      rifle_share_of_long_guns: 0.6, modified_share: 0.03, handgun_change_pp_per_year: 0, discharged: 0.2, gunshot_injury: 0.35,
      recovered_identified: 0.5, recovered_unidentified: 0.05, stolen_if_recovered: 0.25, privately_made_if_recovered: 0.03,
      firearm_offence_share: 0.3, possession_charge: 0.3, shots_fired_share: 0.02 } },
  canada: { label: 'Canada-like', note: 'Sourced (Statistics Canada, 2024): firearm share of homicides; urban and rural handgun and long-gun shares (provincial urban south, provincial rural north); modified share; discharged (discharge-with-intent share); stolen among recovered (homicide firearms with a known illegal origin). Other values illustrative.',
    v: { firearm_share: { homicide: 0.38, robbery: 0.12, serious_assault: 0.04, other_person: 0.005 },
      firearm_mix: { urban: { handgun: 0.59, long_gun: 0.10 }, rural: { handgun: 0.16, long_gun: 0.33 } },
      rifle_share_of_long_guns: 0.6, modified_share: 0.053, handgun_change_pp_per_year: 0, discharged: 0.19, gunshot_injury: 0.35,
      recovered_identified: 0.5, recovered_unidentified: 0.05, stolen_if_recovered: 0.32, privately_made_if_recovered: 0.03,
      firearm_offence_share: 0.5, possession_charge: 0.4, shots_fired_share: 0.02 } },
  us: { label: 'US-like', note: 'Sourced (FBI Crime in the United States, 2019): firearm shares of homicide, robbery and aggravated (serious) assault; handgun and long-gun shares (national, used for urban areas); rifle share of long guns. Rural mix and other values illustrative.',
    v: { firearm_share: { homicide: 0.737, robbery: 0.364, serious_assault: 0.276, other_person: 0.01 },
      firearm_mix: { urban: { handgun: 0.621, long_gun: 0.055 }, rural: { handgun: 0.45, long_gun: 0.25 } },
      rifle_share_of_long_guns: 0.645, modified_share: 0.02, handgun_change_pp_per_year: 0, discharged: 0.3, gunshot_injury: 0.35,
      recovered_identified: 0.5, recovered_unidentified: 0.05, stolen_if_recovered: 0.2, privately_made_if_recovered: 0.05,
      firearm_offence_share: 0.7, possession_charge: 0.4, shots_fired_share: 0.05 } },
};
export const weaponSetting = (key) => ({ enabled: true, setting: key, ...JSON.parse(JSON.stringify(WEAPON_SETTINGS[key].v)) });

export const LAYOUTS = [
  ['both', 'Both: analysis-ready files and a relational police extract'],
  ['flat', 'Analysis-ready files (one row per incident, person, place)'],
  ['extract', 'Relational police extract (Occurrence, OffenceType, Person, …)'],
];

export function defaultSpec() {
  return {
    spec_version: SPEC_VERSION,
    title: 'Synthetic crime dataset',
    seed: 20261202,
    layout: 'both',
    units: ['incident', 'offender', 'victim', 'place', 'population'],
    size: { n_incidents: 20000, n_persons: 4000, n_places: 2000 },
    time: { start_year: 2010, end_year: 2024 },
    offence: {
      classification: 'ANZSOC 2023 divisions',
      divisions: DIVISIONS.map(d => d.code),
      weights: Object.fromEntries(DIVISIONS.map(d => [d.code, d.w])),
      specialisation: 'moderate',
      include_unsolved: true,
      multi_offence_share: 0.15,
    },
    fields: {
      offence_type: true, victim_relationship: true, offender_demographics: true,
      victim_demographics: true, location: true, time_of_day: true, mo_text: true, outcome: true, weapons: true,
    },
    noncrime: { enabled: true, share: 0.25, annual_pct_change: 0 },
    demographics: { min_age: 10, male_share: 0.75 },
    population: { size: 1000000, annual_growth_pct: 1 },
    cohort: { prevalence_change_pct: 0, onset_shift_per_decade: 0, female_share_change_per_decade: 0 },
    groups: { enabled: false, labels: ['Group A', 'Group B', 'Group C'], shares: [0.8, 0.15, 0.05],
      offending_rr: [1, 1, 1], victimisation_rr: [1, 1, 1] },
    overlap: { enabled: true, share: 0.1, youth_multiplier: 2.5, youth_age: 18 },
    co_offending: { share: 0.1, youth_multiplier: 2 },
    geography: { region: 'generic', bbox: null, n_areas_side: 10 },
    signals: {
      trend: { annual_pct_change: -2 },
      seasonality: { enabled: true, amplitude: 0.12, peak_month: 1 },
      weekly: { enabled: true, weekend_uplift: 0.3 },
      policy_events: [],
      offender_concentration: { chronic_share: 0.18, offence_share: 0.52 },
      place_concentration: { enabled: true, top_pct_for_half: 4, disadvantage_effect: 0.3 },
      repeat_victimisation: { level: 'moderate', ipv_same_partner: 0.85 },
      near_repeat: { enabled: true, share: 0.1, max_days: 14, max_metres: 400 },
      mo_signals: { mental_health: 0.08, alcohol_drugs: 0.15, cognitive_disability: 0.03, homelessness: 0.04,
        self_harm: 0.03, child_protection: 0.15, hard_negatives: true },
    },
    weapons: weaponSetting('low'),
    recording: { flag_completeness: 0.6 },
    data_quality: { missing_pct: 0, missing_mechanism: 'MCAR', duplicate_pct: 0, date_error_pct: 0, id_fragmentation_pct: 0 },
    free_text: '',
  };
}

// Quick starts: each sets the dials for a common need and can generate at once.
export const PRESETS = [
  { id: 'basic', label: 'Basic incident table',
    blurb: 'One CSV, one row per crime: offence, date and time, place and coordinates, offender age and sex. 5,000 rows.',
    apply: s => {
      s.layout = 'flat'; s.units = ['incident'];
      s.size = { n_incidents: 5000, n_persons: 1500, n_places: 500 };
      s.noncrime.enabled = false;
      Object.assign(s.fields, { mo_text: false, victim_relationship: false, victim_demographics: false });
      s.co_offending.share = 0;
      s.title = 'Basic incident table'; return s; } },
  { id: 'extract', label: 'Police records extract',
    blurb: 'Relational tables like a police data warehouse: Occurrence, OffenceType, ModusOperandi, Person, Address, PersonRelationship and link tables, including non-crime occurrences.',
    apply: s => {
      s.layout = 'extract'; s.noncrime.share = 0.3;
      s.title = 'Police records extract (relational)'; return s; } },
  { id: 'careers', label: 'Offender careers & cohorts',
    blurb: '25 years of records in which later birth cohorts offend less, start later, and include more women.',
    apply: s => {
      s.units = ['incident', 'offender', 'population'];
      s.time = { start_year: 2000, end_year: 2024 };
      s.offence.specialisation = 'versatile';
      s.size = { n_incidents: 40000, n_persons: 6000, n_places: 2000 };
      Object.assign(s.cohort, { prevalence_change_pct: -3, onset_shift_per_decade: 1, female_share_change_per_decade: 2 });
      s.title = 'Offender careers across birth cohorts'; return s; } },
  { id: 'disparities', label: 'Group disparities',
    blurb: 'Three population groups with different recorded offending and victimisation rates, plus population denominators for rates.',
    apply: s => {
      s.units = ['incident', 'offender', 'victim', 'population'];
      Object.assign(s.groups, { enabled: true, offending_rr: [1, 2.5, 1.5], victimisation_rr: [1, 2, 1.3] });
      Object.assign(s.overlap, { enabled: true, share: 0.12, youth_multiplier: 2.5 });
      s.title = 'Recorded offending and victimisation by population group'; return s; } },
  { id: 'nlp', label: 'MO text & vulnerabilities',
    blurb: 'Police narratives labelled for mental health, alcohol/drugs, cognitive disability, homelessness, self-harm risk and child protection, with negated mentions.',
    apply: s => {
      s.units = ['incident'];
      Object.assign(s.signals.mo_signals, { mental_health: 0.12, alcohol_drugs: 0.2, cognitive_disability: 0.06,
        homelessness: 0.08, self_harm: 0.05, child_protection: 0.25, hard_negatives: true });
      s.noncrime.share = 0.35; s.fields.mo_text = true;
      s.title = 'Police MO narratives with labelled vulnerabilities'; return s; } },
  { id: 'guns', label: 'Firearm violence (North America)',
    blurb: 'Violent crime with US-like gun involvement: gun types, shots fired, injuries, recovered and stolen guns, firearm offences and shots-fired calls. Switch to Canada-like under Weapons.',
    apply: s => {
      s.units = ['incident', 'victim', 'place'];
      s.offence.divisions = ['01', '02', '03', '04', '05', '10'];
      s.weapons = weaponSetting('us');
      s.signals.near_repeat.enabled = false;
      s.noncrime.share = 0.3;
      s.title = 'Firearm violence (US-like setting)'; return s; } },
  { id: 'place', label: 'Place & hot spots',
    blurb: 'Crime concentrated at few places, a disadvantage gradient and near-repeat burglary, with place-year and area-month panels.',
    apply: s => {
      s.layout = 'flat'; s.units = ['incident', 'place'];
      Object.assign(s.signals.place_concentration, { top_pct_for_half: 3, disadvantage_effect: 0.5 });
      Object.assign(s.signals.near_repeat, { enabled: true, share: 0.2 });
      s.size.n_places = 2000; s.title = 'Place-based crime data'; return s; } },
  { id: 'its', label: 'Policy evaluation (ITS)',
    blurb: 'A drug diversion reform and a temporary pandemic shock on a declining trend, for interrupted time series practice.',
    apply: s => {
      s.layout = 'flat'; s.units = ['incident', 'place'];
      s.signals.trend.annual_pct_change = -1;
      s.signals.policy_events = [
        { label: 'Drug diversion reform', date: '2017-07-01', end_date: '', effect: 'level', level_pct: -30, slope_pct: 0, ramp_months: 3, divisions: ['09'] },
        { label: 'Pandemic restrictions', date: '2020-03-23', end_date: '2020-06-30', effect: 'level', level_pct: -35, slope_pct: 0, ramp_months: 0, divisions: [] }];
      s.title = 'Interrupted time series practice data'; return s; } },
  { id: 'teaching', label: 'Messy data for teaching',
    blurb: 'Missing values, duplicates, day/month swaps and split offender IDs, each logged with its true value for marking.',
    apply: s => {
      Object.assign(s.data_quality, { missing_pct: 8, missing_mechanism: 'MAR', duplicate_pct: 1, date_error_pct: 2, id_fragmentation_pct: 5 });
      s.title = 'Messy police records (teaching)'; return s; } },
];

export const FREE_TEXT_EXAMPLES = [
  'A small chronic group (about 3% of offenders) responsible for at least 40% of assaults, mostly committed in their early twenties.',
  'Victimisation declines steadily over the whole period, but family-violence assaults rise after 2016.',
  'Offenders mostly commit offences within 2 km of a home location; add an offender home area.',
  'Youth offending (under 18) falls by half between 2012 and 2022 while adult offending is flat.',
  'One police district has a sharp increase in property damage from 2021.',
  'Domestic-violence occurrences rise 30% after a mandatory-reporting policy in 2018, without a change in other assaults.',
];

// ---------- path helpers ----------
export const clone = o => JSON.parse(JSON.stringify(o));
export function getPath(o, path) { return path.split('.').reduce((a, k) => (a == null ? a : a[k]), o); }
export function setPath(o, path, v) {
  const ks = path.split('.'); let a = o;
  for (let i = 0; i < ks.length - 1; i++) { if (a[ks[i]] == null || typeof a[ks[i]] !== 'object') a[ks[i]] = {}; a = a[ks[i]]; }
  a[ks[ks.length - 1]] = v;
}

// ---------- serialisers ----------
const esc = s => JSON.stringify(s).replace(/[\u007f-￿]/g, c => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));
const rname = k => (/^[A-Za-z][A-Za-z0-9._]*$/.test(k) ? k : '`' + String(k).replace(/`/g, '') + '`');
export function toR(x, ind = 0) {
  const pad = '  '.repeat(ind + 1), end = '  '.repeat(ind);
  if (x === null || x === undefined) return 'NULL';
  if (typeof x === 'boolean') return x ? 'TRUE' : 'FALSE';
  if (typeof x === 'number') return Number.isFinite(x) ? String(Number.isInteger(x) ? x : +x.toPrecision(10)) : 'NA';
  if (typeof x === 'string') return esc(x);
  if (Array.isArray(x)) {
    if (!x.length) return 'list()';
    if (x.every(v => v === null || typeof v !== 'object')) return 'list(' + x.map(v => toR(v)).join(', ') + ')';
    return 'list(\n' + x.map(v => pad + toR(v, ind + 1)).join(',\n') + '\n' + end + ')';
  }
  const ks = Object.keys(x);
  if (!ks.length) return 'list()';
  const flat = ks.every(k => x[k] === null || typeof x[k] !== 'object');
  const one = 'list(' + ks.map(k => `${rname(k)} = ${toR(x[k])}`).join(', ') + ')';
  if (flat && one.length + ind * 2 < 96) return one;
  return 'list(\n' + ks.map(k => `${pad}${rname(k)} = ${toR(x[k], ind + 1)}`).join(',\n') + '\n' + end + ')';
}

// The spec actually sent to the engine: drop UI-only keys, tidy events
export function engineSpec(spec) {
  const s = clone(spec);
  if (s.geography.region !== 'custom') s.geography.bbox = null;
  s.signals.policy_events = (s.signals.policy_events || []).filter(e => e.date).map(e => ({
    label: e.label || e.date, date: e.date, end_date: e.end_date || '', effect: e.effect || 'level',
    level_pct: +e.level_pct || 0, slope_pct: +e.slope_pct || 0, ramp_months: +e.ramp_months || 0,
    divisions: e.divisions || [] }));
  s.offence.weights = Object.fromEntries(s.offence.divisions.map(c => [c, +s.offence.weights[c] || 0]));
  const g = s.groups, k = g.labels.length;
  g.labels = g.labels.map((l, i) => String(l ?? '').trim() || `Group ${i + 1}`);
  for (const key of ['shares', 'offending_rr', 'victimisation_rr'])
    g[key] = Array.from({ length: k }, (_, i) => (Number.isFinite(+g[key][i]) && g[key][i] !== '' ? +g[key][i] : key === 'shares' ? 0 : 1));
  s.units = UNITS.map(u => u[0]).filter(u => u === 'incident' || s.units.includes(u));
  return s;
}

export const UNITS = [
  ['incident', 'Incidents', 'One row per occurrence (always included)'],
  ['offender', 'Offenders', 'Person-level table with career summaries'],
  ['victim', 'Victims', 'Person-level table for offences against the person'],
  ['place', 'Places & areas', 'Coordinates, place-year and area-month count panels'],
  ['population', 'Population', 'Synthetic denominators by year, age, sex and group'],
];

export function composeGenerateR(spec, engineText, { siteUrl = '' } = {}) {
  const s = engineSpec(spec);
  const ft = (s.free_text || '').trim();
  const ftComment = ft ? ft.split(/\r?\n/).map(l => '##   ' + l).join('\n') : '##   (none)';
  const now = new Date().toISOString().slice(0, 10);
  return `## =====================================================================
## generate.R: ${s.title.replace(/\n/g, ' ')}
## Created ${now} with crimesynth ${APP_VERSION}${siteUrl ? ' (' + siteUrl + ')' : ''}
## SYNTHETIC DATA: every record is simulated; none describes a real person.
##
## Reproduce:  Rscript generate.R      (R >= 4.1 with data.table)
## Output:     ./output  (or the folder named in the CS_OUT environment variable)
## Check:      Rscript tools/run_twice.R   (runs twice, compares checksums)
##
## Free-text request:
${ftComment}
## =====================================================================

## ===== SECTION 1: SPECIFICATION ======================================
spec <- ${toR(s)}

## ===== SECTION 2: BASE ENGINE ========================================
${engineText.trim()}

## ===== SECTION 3: CUSTOM FEATURES ====================================
## Features from the free-text request that the specification cannot
## express are implemented here. cs_custom() receives the nested output
## list(flat = , extract = , truth = ), each a named list of data.tables,
## with attributes "truth", "spec" and "log", and returns it.
## cs_custom_checks() returns one verification row per custom feature;
## cs_custom_codebook() documents any new columns.
cs_custom <- function(out, spec) {
  out
}
cs_custom_checks <- function(out, spec) {
  NULL  # data.table(check, target, observed, tolerance, pass, note)
}
cs_custom_codebook <- function() {
  NULL  # data.table(folder, table, variable, type, description); folder = flat | extract | truth
}

## ===== SECTION 4: RUN ================================================
if (!exists("CS_NO_RUN")) {
  out <- cs_generate(spec)
  out2 <- cs_custom(out, attr(out, "spec"))
  for (a in c("truth", "spec", "log")) if (is.null(attr(out2, a))) attr(out2, a) <- attr(out, a)
  out <- out2
  checks <- rbind(cs_verify(out), cs_custom_checks(out, attr(out, "spec")), fill = TRUE)
  cs_write(out, checks, dir = Sys.getenv("CS_OUT", "output"), codebook_extra = cs_custom_codebook())
  print(checks[, .(check, target, observed, tolerance, pass)])
}
`;
}

// ---------- estimates and warnings ----------
export function selectedDivisions(spec) {
  const sel = new Set(spec.offence.divisions);
  return DIVISIONS.filter(d => sel.has(d.code)).map(d => ({ ...d, w: +spec.offence.weights[d.code] || 0 }));
}

export function estimate(spec) {
  const divs = selectedDivisions(spec);
  const W = divs.reduce((a, d) => a + d.w, 0) || 1;
  const pu = d => (spec.offence.include_unsolved ? d.pu : 0);
  const N = +spec.size.n_incidents || 0;
  const Nu = Math.round(N * divs.reduce((a, d) => a + (d.w / W) * pu(d), 0));
  const Ns = N - Nu;
  const n = Math.min(+spec.size.n_persons || 0, Ns);
  const nc = spec.noncrime || {}, ncs = Math.min(0.9, Math.max(0, +nc.share || 0));
  const Nnc = nc.enabled ? Math.round(N * ncs / (1 - ncs)) : 0;
  const c = spec.signals.offender_concentration.chronic_share, s = spec.signals.offender_concentration.offence_share;
  const R = Ns > n ? (s * Ns - c * n) / (Ns - n) : NaN;
  const calibOK = Number.isFinite(R) && R > 0 && R < 1;
  const anyPerson = divs.some(d => d.person);
  const warnings = [];
  if (!divs.length) warnings.push('Select at least one offence group.');
  if (spec.time.end_year < spec.time.start_year) warnings.push('The last year is before the first year.');
  if (+spec.size.n_persons > Ns) warnings.push(`Only about ${Ns.toLocaleString()} crimes will have an identified offender, so the engine will cap offenders at that number.`);
  if (!calibOK && divs.length) warnings.push('The offender-concentration target cannot be met with these sizes: increase incidents or reduce offenders.');
  if (N / (+spec.size.n_places || 1) < 8 && spec.signals.place_concentration.enabled) warnings.push('Fewer than 8 crimes per place: observed concentration will exceed the target because of sparse counts, so that check is reported for information only.');
  if (!anyPerson) {
    if (spec.units.includes('victim') && spec.layout !== 'extract') warnings.push('No offences against the person are selected, so there will be no victims table.');
    if (spec.overlap.enabled) warnings.push('Victim-offender overlap needs offences against the person (groups 01-05).');
  }
  if (spec.signals.near_repeat.enabled && !divs.some(d => d.code === '06')) warnings.push('Near repeats apply to burglary, which is not selected.');
  for (const e of spec.signals.policy_events || []) {
    const y = +String(e.date).slice(0, 4);
    if (e.date && (y < spec.time.start_year || y > spec.time.end_year)) warnings.push(`Event "${e.label || e.date}" falls outside the time window.`);
  }
  const co = spec.cohort;
  if ((+co.prevalence_change_pct || +co.onset_shift_per_decade || +co.female_share_change_per_decade) && spec.time.end_year - spec.time.start_year < 9)
    warnings.push('Cohort effects need a long window to show: with under 10 years, successive birth cohorts overlap heavily.');
  if (spec.groups.enabled) {
    const sh = spec.groups.shares.map(Number);
    if (sh.some(x => !(x >= 0))) warnings.push('Group population shares must be zero or more.');
    else if (Math.abs(sh.reduce((a, b) => a + b, 0) - 1) > 0.005) warnings.push(`Group shares add to ${(100 * sh.reduce((a, b) => a + b, 0)).toFixed(1)}%: they will be rescaled to 100%.`);
    if ([...spec.groups.offending_rr, ...spec.groups.victimisation_rr].some(x => !(+x > 0))) warnings.push('Rate ratios must be greater than zero.');
    if (new Set(spec.groups.labels.map(l => String(l).trim())).size < spec.groups.labels.length) warnings.push('Group labels must be different from each other.');
  }
  if (+spec.overlap.youth_age <= +spec.demographics.min_age) warnings.push('The youth age cut-off is at or below the minimum age, so there are no youth offenders.');
  const wp = spec.weapons;
  if (wp.enabled) {
    if (!divs.some(d => ['01', '02', '03', '04', '05', '10'].includes(d.code))) warnings.push('Weapon details apply to offences against the person and weapons offences, and none are selected.');
    for (const a of ['urban', 'rural']) { const m = wp.firearm_mix[a]; if (+m.handgun + +m.long_gun > 1.0001) warnings.push(`The ${a} handgun and long-gun shares add to more than 100%.`); }
    if (+wp.stolen_if_recovered + +wp.privately_made_if_recovered > 1.0001) warnings.push('Stolen and privately made shares add to more than 100%.');
  }
  if ((spec.free_text || '').trim()) warnings.push('Free-text features need Claude: use "Generate with Claude" or "Export for Claude". "Generate in browser" ignores them.');
  return { N, Ns, Nu, Nnc, n, perOffender: n ? Ns / n : 0, divs, W, warnings };
}

// Expected monthly incident counts from the intensity function (mirrors cs_intensity)
export function monthlySeries(spec) {
  const divs = selectedDivisions(spec);
  const W = divs.reduce((a, d) => a + d.w, 0) || 1;
  const sig = spec.signals;
  const sy = +spec.time.start_year, ey = +spec.time.end_year;
  if (!(ey >= sy) || !divs.length) return { months: [], values: [], events: [] };
  const t0 = Date.UTC(sy, 0, 1), t1 = Date.UTC(ey, 11, 31), DAY = 864e5;
  const tr = Math.log1p((+sig.trend.annual_pct_change || 0) / 100);
  const peak = ((+sig.seasonality.peak_month || 1) - 1) * 30.44 + 15;
  const evs = (sig.policy_events || []).filter(e => e.date).map(e => ({
    ...e, d0: Date.parse(e.date + 'T00:00:00Z'), d1: e.end_date ? Date.parse(e.end_date + 'T00:00:00Z') : Infinity,
    set: new Set((e.divisions && e.divisions.length) ? e.divisions : divs.map(d => d.code)) }));
  const months = [], values = [];
  let key = -1, total = 0;
  for (let t = t0; t <= t1; t += DAY) {
    const dt = new Date(t), yrs = (t - t0) / DAY / 365.25;
    const doy = Math.floor((t - Date.UTC(dt.getUTCFullYear(), 0, 1)) / DAY) + 1;
    let base = Math.exp(tr * yrs);
    if (sig.seasonality.enabled) base *= 1 + (+sig.seasonality.amplitude || 0) * Math.cos(2 * Math.PI * (doy - peak) / 365.25);
    const wd = dt.getUTCDay();
    const wm = sig.weekly.enabled ? 1 + (+sig.weekly.weekend_uplift || 0) * ((wd === 5 || wd === 6) ? 1 : wd === 0 ? 0.5 : 0) : 1;
    let g = 0;
    for (const d of divs) {
      let v = base * (d.tod === 'night' ? wm : 1);
      for (const e of evs) {
        if (!e.set.has(d.code)) continue;
        const post = t >= e.d0 && t <= e.d1;
        if (!post) continue;
        const ys = Math.max(0, (t - e.d0) / DAY / 365.25), ramp = (+e.ramp_months || 0) / 12;
        const frac = ramp > 0 ? Math.min(1, ys / ramp) : 1;
        if (e.effect === 'level' || e.effect === 'both') v *= 1 + frac * Math.max(-99, +e.level_pct || 0) / 100;
        if (e.effect === 'slope' || e.effect === 'both') v *= Math.exp(Math.log1p((+e.slope_pct || 0) / 100) * ys);
      }
      g += (d.w / W) * v;
    }
    const k = dt.getUTCFullYear() * 12 + dt.getUTCMonth();
    if (k !== key) { key = k; months.push(k); values.push(0); }
    values[values.length - 1] += g; total += g;
  }
  const N = +spec.size.n_incidents || 0;
  return { months, values: values.map(v => (v / total) * N), events: evs };
}

// Output tables and columns implied by the spec (mirrors the engine's assembly step).
// Returns [[folder/table, [columns]], ...]
export function schema(spec) {
  const f = spec.fields, divs = selectedDivisions(spec), anyPerson = divs.some(d => d.person);
  const est = estimate(spec), u = spec.units, t = [], g = spec.groups.enabled;
  const flat = spec.layout !== 'extract', ext = spec.layout !== 'flat';
  if (flat) {
    const inc = ['incident_id', 'occurrence_class'];
    if (f.offence_type) inc.push('occurrence_type');
    inc.push('date', 'year');
    if (f.time_of_day) inc.push('hour');
    if (f.offence_type) inc.push('offence_code', 'offence_group_code', 'offence_group');
    inc.push('n_offences');
    if (f.outcome) inc.push('status');
    inc.push('person_id');
    if (+spec.co_offending.share > 0) inc.push('co_offender_id');
    if (f.offender_demographics) inc.push('offender_age', 'age_group', 'offender_sex', ...(g ? ['offender_group'] : []));
    if (f.location) inc.push('place_id', 'place_type', 'lat', 'lon', 'area_id', 'area_type', 'disadv_quintile', 'near_repeat_of');
    if (anyPerson) {
      inc.push('victim_id');
      if (f.victim_relationship) inc.push('victim_relationship');
      if (f.victim_demographics) inc.push('victim_age');
      inc.push('victim_is_offender');
    }
    if (est.Nnc > 0) inc.push('subject_id');
    if (spec.weapons.enabled && f.weapons) inc.push('weapon_type', 'firearm', 'firearm_modified', 'firearm_discharged', 'gunshot_injury', 'firearm_recovered', 'firearm_origin');
    if (f.mo_text) inc.push('mo_text', 'mh_flag', 'alc_flag', 'drg_flag', 'cd_flag', 'hl_flag', 'sh_flag', 'cp_flag', 'oc_flag', 'neg_flag', 'dv_context');
    t.push(['flat/incidents', inc]);
    const dem = d => (d ? ['sex', 'dob', 'birth_year'] : []);
    if (u.includes('offender')) t.push(['flat/offenders', ['person_id', ...dem(f.offender_demographics), ...(g ? ['group'] : []), 'chronic_latent', 'n_offences_recorded', 'first_offence', 'last_offence', 'n_offence_groups', 'ever_victim']]);
    if (u.includes('victim') && anyPerson) t.push(['flat/victims', ['person_id', ...dem(f.victim_demographics), ...(g ? ['group'] : []), 'n_victimisations', 'first_victimisation', 'last_victimisation', 'is_offender']]);
    if (u.includes('place')) {
      t.push(['flat/places', ['place_id', 'lat', 'lon', 'place_type', 'scene_keyword', 'area_id', 'area_type', 'suburb', 'district', 'region', 'disadv_quintile', 'in_precinct']]);
      t.push(['flat/place_year_counts', ['place_id', 'year', 'n_crimes']]);
      t.push(['flat/area_month_counts', ['area_id', 'year_month', 'n_crimes', 'n_noncrime']]);
      t.push(['flat/areas', ['area_id', 'area_row', 'area_col', 'area_type', 'suburb', 'district', 'region', 'disadv_quintile']]);
    }
    if (u.includes('population')) t.push(['flat/population', ['year', 'age', 'sex', ...(g ? ['group'] : []), 'population']]);
    t.push(['flat/offence_codes', ['offence_code', 'description', 'offence_group_code', 'offence_group', 'anzsoc2023_division', 'iccs_section', 'iccs_section_label']]);
  }
  if (ext) {
    t.push(['extract/Occurrence', ['OccurrenceId', 'OccurrenceStartDate', 'OccurrenceEndDate', 'ReportedDate', 'OccurrenceType', 'FirearmInvolved', 'AlcoholInvolved', 'DrugsInvolved', 'DVIndicator', 'RelatedtoLicencedPremises', 'SceneKeyword', 'OccurrenceOutcome']]);
    t.push(['extract/OffenceType', ['OffenceId', 'OccurrenceId', 'OffenceCode', 'Description', 'OffenceGroup', 'ANZSOC2023Division', 'ICCSSection', 'ClearedType', 'OffenderActionStatus', 'OffenderId', 'VictimId']]);
    t.push(['extract/ModusOperandi', ['MOId', 'OccurrenceId', 'LocationType', 'MOText']]);
    if (spec.weapons.enabled && divs.some(d => ['01', '02', '03', '04', '05', '10'].includes(d.code)))
      t.push(['extract/Weapon', ['WeaponId', 'OccurrenceId', 'WeaponType', 'Firearm', 'FirearmModified', 'Discharged', 'GunshotInjury', 'Recovered', 'FirearmOrigin']]);
    t.push(['extract/Person', ['PersonId', 'BirthMonthYearDate', 'Gender', ...(g ? ['PopulationGroup'] : [])]]);
    t.push(['extract/Address', ['AddressId', 'Latitude', 'Longitude', 'Suburb', 'District', 'Region', 'AreaType', 'AreaDisadvantageQuintile', 'InEntertainmentPrecinct']]);
    t.push(['extract/PersonRelationship', ['PersonRelationshipId', 'Person1Id', 'Person2Id', 'RelationshipType', 'EffectiveFromDate', 'EffectiveToDate']]);
    t.push(['extract/LinkOccurrencePerson', ['OccurrencePersonInvId', 'OccurrenceId', 'PersonId', 'Victim', 'Offender', 'InvolvementType', 'OccurrenceStartDate']]);
    t.push(['extract/LinkOccurrenceAddress', ['OccurrenceAddressInvId', 'OccurrenceId', 'AddressId']]);
    t.push(['extract/LinkPersonAddress', ['PersonAddressAssocId', 'PersonId', 'AddressId', 'EffectiveFromDate', 'EffectiveToDate']]);
    t.push(['extract/Population', ['Year', 'Age', 'Sex', ...(g ? ['PopulationGroup'] : []), 'Population']]);
    t.push(['extract/OffenceCode', ['OffenceCode', 'Description', 'OffenceGroup', 'ANZSOC2023Division', 'ICCSSection', 'ICCSSectionLabel']]);
  }
  if (f.mo_text || ext) t.push(['truth/mo_labels', ['incident_id', ...(ext ? ['OccurrenceId'] : []), 'mh', 'alcohol', 'drugs', 'cognitive_disability', 'homelessness', 'self_harm', 'child_protection', 'older_confused', 'negated_mention', 'dv_context']]);
  t.push(['truth/person_latent', ['person_id', 'origin', 'chronic_latent', 'onset_age', 'career_years', 'birth_year', 'mh_latent', 'cd_latent', 'hl_latent', 'sh_latent', 'cp_latent', ...(ext ? ['PersonId'] : [])]]);
  if ((spec.signals.policy_events || []).some(e => e.date)) t.push(['truth/policy_events', ['date', 'end_date', 'label', 'effect', 'level_pct', 'slope_pct', 'ramp_months', 'divisions']]);
  const dq = spec.data_quality;
  if (dq.missing_pct > 0 || dq.duplicate_pct > 0 || dq.date_error_pct > 0 || dq.id_fragmentation_pct > 0) t.push(['truth/qa_truth', ['incident_id', 'person_id', 'error_type', 'column', 'true_value', ...(ext ? ['OccurrenceId', 'PersonId'] : [])]]);
  if (dq.id_fragmentation_pct > 0) t.push(['truth/id_truth', ['person_id', 'true_person_id', ...(ext ? ['PersonId', 'TruePersonId'] : [])]]);
  return t;
}

// Light validation of an uploaded spec.json: merge onto defaults
export function mergeSpec(base, inc) {
  const out = clone(base);
  const walk = (o, i) => {
    for (const k of Object.keys(i || {})) {
      if (i[k] && typeof i[k] === 'object' && !Array.isArray(i[k]) && o[k] && typeof o[k] === 'object' && !Array.isArray(o[k])) walk(o[k], i[k]);
      else o[k] = i[k];
    }
  };
  walk(out, inc);
  return out;
}
