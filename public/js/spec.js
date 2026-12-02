// crimesynth: specification model, defaults, presets and serialisers.
// The spec mirrors cs_defaults() in generator/engine.R; keep the two in step.

export const APP_VERSION = '0.1.0';
export const SPEC_VERSION = '1.0';

// ANZSOC 2023 divisions (ABS, released 30/11/2023). Weights, unsolved shares
// and time-of-day profiles are illustrative and mirror cs_divisions().
export const DIVISIONS = [
  ['01', 'Homicide', true, 0.2, 0.10, 'night'],
  ['02', 'Assault', true, 14, 0.30, 'night'],
  ['03', 'Sexual offences', true, 3, 0.50, 'evening'],
  ['04', 'Harm or endanger persons', true, 3, 0.40, 'day'],
  ['05', 'Robbery, blackmail, and extortion', true, 1.5, 0.60, 'evening'],
  ['06', 'Burglary', false, 7, 0.85, 'day'],
  ['07', 'Theft', false, 25, 0.80, 'day'],
  ['08', 'Fraud and related offences', false, 6, 0.70, 'day'],
  ['09', 'Drug offences', false, 9, 0.03, 'evening'],
  ['10', 'Weapons and explosives offences', false, 2, 0.15, 'evening'],
  ['11', 'Property damage', false, 9, 0.85, 'night'],
  ['12', 'Public order, health, and safety offences', false, 6, 0.20, 'night'],
  ['13', 'Traffic and vehicle offences', false, 6, 0.05, 'evening'],
  ['14', 'Offences against justice procedures and orders', false, 7, 0.02, 'day'],
  ['15', 'Offences against government', false, 0.5, 0.30, 'day'],
  ['16', 'Environmental offences', false, 0.3, 0.60, 'day'],
  ['17', 'Miscellaneous offences', false, 1, 0.50, 'day'],
].map(([code, label, person, w, pu, tod]) => ({ code, label, person, w, pu, tod }));

export const REGIONS = {
  brisbane: ['Brisbane (metro)', [-27.62, 152.92, -27.33, 153.18]],
  seq: ['South East Queensland', [-28.20, 152.50, -26.45, 153.50]],
  sydney: ['Sydney (metro)', [-34.02, 150.92, -33.72, 151.28]],
  melbourne: ['Melbourne (metro)', [-37.95, 144.80, -37.65, 145.20]],
  london: ['London', [51.38, -0.35, 51.62, 0.15]],
  new_york: ['New York City', [40.57, -74.05, 40.90, -73.75]],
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
  chalfin: 'Chalfin, Kaplan & Cuellar (2021): observed crime concentration is partly a mechanical artefact of sparse counts.',
  gebru: 'Gebru et al. (2021), Datasheets for Datasets, Communications of the ACM 64(12): 86-92.',
};

export function defaultSpec() {
  return {
    spec_version: SPEC_VERSION,
    title: 'Synthetic crime dataset',
    seed: 20261202,
    units: ['incident', 'offender', 'victim', 'place'],
    size: { n_incidents: 20000, n_persons: 4000, n_places: 2000 },
    time: { start_year: 2010, end_year: 2024 },
    offence: {
      classification: 'ANZSOC 2023 divisions',
      divisions: DIVISIONS.map(d => d.code),
      weights: Object.fromEntries(DIVISIONS.map(d => [d.code, d.w])),
      specialisation: 'moderate',
      include_unsolved: true,
    },
    fields: {
      offence_type: true, victim_relationship: true, offender_demographics: true,
      victim_demographics: true, location: true, time_of_day: true, mo_text: true, outcome: true,
    },
    demographics: { min_age: 10, male_share: 0.75 },
    geography: { region: 'brisbane', bbox: null, n_areas_side: 10 },
    signals: {
      trend: { annual_pct_change: -2 },
      seasonality: { enabled: true, amplitude: 0.12, peak_month: 1 },
      weekly: { enabled: true, weekend_uplift: 0.3 },
      policy_events: [],
      offender_concentration: { chronic_share: 0.18, offence_share: 0.52 },
      place_concentration: { enabled: true, top_pct_for_half: 4, disadvantage_effect: 0.3 },
      repeat_victimisation: { level: 'moderate', ipv_same_partner: 0.85 },
      near_repeat: { enabled: true, share: 0.1, max_days: 14, max_metres: 400 },
      mo_signals: { mental_health: 0.08, alcohol_drugs: 0.15, hard_negatives: true },
    },
    data_quality: { missing_pct: 0, missing_mechanism: 'MCAR', duplicate_pct: 0, date_error_pct: 0, id_fragmentation_pct: 0 },
    free_text: '',
  };
}

export const PRESETS = [
  { id: 'default', label: 'Balanced default', apply: s => s },
  { id: 'teaching', label: 'Messy data for teaching', apply: s => {
      Object.assign(s.data_quality, { missing_pct: 8, missing_mechanism: 'MAR', duplicate_pct: 1, date_error_pct: 2, id_fragmentation_pct: 5 });
      s.title = 'Messy police records (teaching)'; return s; } },
  { id: 'its', label: 'Policy evaluation (ITS)', apply: s => {
      s.signals.trend.annual_pct_change = -1;
      s.signals.policy_events = [
        { label: 'Drug diversion reform', date: '2017-07-01', end_date: '', effect: 'level', level_pct: -30, slope_pct: 0, ramp_months: 3, divisions: ['09'] },
        { label: 'Pandemic restrictions', date: '2020-03-23', end_date: '2020-06-30', effect: 'level', level_pct: -35, slope_pct: 0, ramp_months: 0, divisions: [] }];
      s.title = 'Interrupted time series practice data'; return s; } },
  { id: 'place', label: 'Hot spots & near repeats', apply: s => {
      s.units = ['incident', 'place'];
      Object.assign(s.signals.place_concentration, { top_pct_for_half: 3, disadvantage_effect: 0.5 });
      Object.assign(s.signals.near_repeat, { enabled: true, share: 0.2 });
      s.size.n_places = 3000; s.title = 'Place-based crime data'; return s; } },
  { id: 'nlp', label: 'MO text classification', apply: s => {
      s.units = ['incident', 'offender'];
      Object.assign(s.signals.mo_signals, { mental_health: 0.1, alcohol_drugs: 0.2, hard_negatives: true });
      s.fields.mo_text = true; s.title = 'Police MO narratives with labelled signals'; return s; } },
  { id: 'careers', label: 'Criminal careers', apply: s => {
      s.units = ['incident', 'offender'];
      s.time = { start_year: 2000, end_year: 2024 };
      s.offence.specialisation = 'versatile';
      s.size = { n_incidents: 40000, n_persons: 6000, n_places: 2000 };
      s.title = 'Offender careers panel'; return s; } },
];

export const FREE_TEXT_EXAMPLES = [
  'A small chronic group (about 3% of offenders) responsible for at least 40% of assaults, mostly committed in their early twenties.',
  'Victimisation declines steadily over the whole period, but family-violence assaults rise after 2016.',
  'Offenders mostly commit offences within 2 km of a home location; add an offender home area.',
  'Youth offending (under 18) falls by half between 2012 and 2022 while adult offending is flat.',
  'Add a police district variable with 5 districts, one of which has a sharp increase in property damage from 2021.',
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
  return s;
}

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
## express are implemented here. cs_custom() receives the list of output
## tables (with attributes "truth", "spec", "log") and returns it;
## cs_custom_checks() returns one verification row per custom feature;
## cs_custom_codebook() documents any new columns.
cs_custom <- function(out, spec) {
  out
}
cs_custom_checks <- function(out, spec) {
  NULL  # data.table(check, target, observed, tolerance, pass, note)
}
cs_custom_codebook <- function() {
  NULL  # data.table(table, variable, type, description)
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
  const c = spec.signals.offender_concentration.chronic_share, s = spec.signals.offender_concentration.offence_share;
  const R = Ns > n ? (s * Ns - c * n) / (Ns - n) : NaN;
  const calibOK = Number.isFinite(R) && R > 0 && R < 1;
  const warnings = [];
  if (!divs.length) warnings.push('Select at least one offence division.');
  if (spec.time.end_year < spec.time.start_year) warnings.push('The last year is before the first year.');
  if (+spec.size.n_persons > Ns) warnings.push(`Only about ${Ns.toLocaleString()} incidents will have an identified offender, so the engine will cap offenders at that number.`);
  if (!calibOK && divs.length) warnings.push('The offender-concentration target cannot be met with these sizes: increase incidents or reduce offenders.');
  if (N / (+spec.size.n_places || 1) < 5 && spec.signals.place_concentration.enabled) warnings.push('Fewer than 5 incidents per place: observed concentration will exceed the target because of sparse counts.');
  if (!divs.some(d => d.person)) {
    if (spec.units.includes('victim')) warnings.push('No offences against the person are selected, so there will be no victims table.');
  }
  if (spec.signals.near_repeat.enabled && !divs.some(d => d.code === '06')) warnings.push('Near repeats apply to burglary, which is not selected.');
  for (const e of spec.signals.policy_events || []) {
    const y = +String(e.date).slice(0, 4);
    if (e.date && (y < spec.time.start_year || y > spec.time.end_year)) warnings.push(`Event "${e.label || e.date}" falls outside the time window.`);
  }
  if ((spec.free_text || '').trim()) warnings.push('Free-text features need Claude: use "Generate with Claude" or "Export for Claude". "Generate in browser" ignores them.');
  return { N, Ns, Nu, n, perOffender: n ? Ns / n : 0, divs, W, warnings };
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

// Output tables and columns implied by the spec (mirrors the engine's assembly step)
export function schema(spec) {
  const f = spec.fields, divs = selectedDivisions(spec), anyPerson = divs.some(d => d.person);
  const inc = ['incident_id', 'date', 'year'];
  if (f.time_of_day) inc.push('hour');
  if (f.offence_type) inc.push('offence_code', 'offence_division');
  if (f.outcome) inc.push('status');
  inc.push('person_id');
  if (f.offender_demographics) inc.push('offender_age', 'age_group', 'offender_sex');
  if (f.location) inc.push('place_id', 'place_type', 'lat', 'lon', 'area_id', 'disadv_quintile', 'near_repeat_of');
  if (anyPerson) { inc.push('victim_id'); if (f.victim_relationship) inc.push('victim_relationship'); if (f.victim_demographics) inc.push('victim_age'); }
  if (f.mo_text) inc.push('mo_text', 'mh_flag', 'ad_flag', 'neg_flag', 'dv_context');
  const t = [['incidents', inc]];
  const u = spec.units;
  if (u.includes('offender')) t.push(['offenders', [...(f.offender_demographics ? ['person_id', 'sex', 'dob'] : ['person_id']), 'chronic_latent', 'mh_latent', 'n_offences_recorded', 'first_offence', 'last_offence', 'n_divisions']]);
  if (u.includes('victim') && anyPerson) t.push(['victims', [...(f.victim_demographics ? ['victim_id', 'sex', 'dob'] : ['victim_id']), 'n_victimisations', 'first_victimisation', 'last_victimisation']]);
  if (u.includes('place')) {
    t.push(['places', ['place_id', 'lat', 'lon', 'place_type', 'area_id', 'disadv_quintile']]);
    t.push(['place_year_counts', ['place_id', 'year', 'n_incidents']]);
    t.push(['area_month_counts', ['area_id', 'year_month', 'n_incidents']]);
    t.push(['areas', ['area_id', 'area_row', 'area_col', 'disadv_quintile']]);
  }
  if ((spec.signals.policy_events || []).some(e => e.date)) t.push(['policy_events', ['date', 'end_date', 'label', 'effect', 'level_pct', 'slope_pct', 'ramp_months', 'divisions']]);
  const dq = spec.data_quality;
  if (dq.missing_pct > 0 || dq.duplicate_pct > 0 || dq.date_error_pct > 0 || dq.id_fragmentation_pct > 0) t.push(['qa_truth', ['incident_id', 'error_type', 'column', 'true_value']]);
  if (dq.id_fragmentation_pct > 0) t.push(['id_truth', ['person_id', 'true_person_id']]);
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
