// crimesynth: user interface
import { APP_VERSION, REPO_URL, DIVISIONS, REGIONS, SOURCES, PRESETS, FREE_TEXT_EXAMPLES, LAYOUTS, UNITS, WEAPON_SETTINGS, weaponSetting, defaultSpec, clone, getPath, setPath,
  composeGenerateR, estimate, monthlySeries, schema, engineSpec, mergeSpec } from './spec.js';
import { ensureR, runGenerator, readBytes, readText, writeText, removeFile, stopR, WEBR_VERSION } from './runtime.js';
import { runAgent, MODELS } from './agent.js';
import { parseCSV, parseRunInfo, baseReadme, manifest, exportPrompt, exportReadme, zipFiles, downloadBlob, slug } from './bundle.js';

{
const $ = (s, r = document) => r.querySelector(s);
const H = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmt = n => Number(n || 0).toLocaleString('en-AU');
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const store = {
  get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } },
  set(k, v) { try { localStorage.setItem(k, v); } catch (e) { /* storage unavailable */ } },
  del(k) { try { localStorage.removeItem(k); } catch (e) { /* storage unavailable */ } },
};

let spec;
try { spec = mergeSpec(defaultSpec(), JSON.parse(store.get('crimesynth.spec') || 'null') || {}); } catch (e) { spec = defaultSpec(); }
let assets = null;          // { engine, protocol }
let result = null;          // last successful run: { files: Map(path -> Uint8Array), name }
let abort = null;
let activePreset = null;   // quick start last applied (highlight only)
let runCtx = null;         // what the last run did, for the "Report a problem" link

async function loadAssets() {
  if (assets) return assets;
  const get = async p => { const r = await fetch(p, { cache: 'no-cache' }); if (!r.ok) throw new Error(`Could not load ${p} (${r.status})`); return r.text(); };
  const [engine, protocol, runTwice] = await Promise.all([get('generator/engine.R'), get('AGENT.md'), get('tools/run_twice.R')]);
  assets = { engine, protocol, runTwice };
  return assets;
}

// ---------------------------------------------------------------- form config
const B = k => SOURCES[k].split(':')[0];
const pc = x => Math.round(+x * 100);
const SECTIONS = [
  { id: 'size', title: 'Size and time', open: true,
    sum: s => `${fmt(s.size.n_incidents)} crimes · ${fmt(s.size.n_persons)} offenders · ${fmt(s.size.n_places)} places · ${s.time.start_year}–${s.time.end_year} · seed ${s.seed}`,
    fields: [
      { p: 'title', t: 'text', l: 'Dataset title', wide: true },
      { p: 'size.n_incidents', t: 'int', l: 'Crime occurrences', min: 100, max: 500000, step: 100, h: 'Non-crime occurrences are added on top (see below)' },
      { p: 'size.n_persons', t: 'int', l: 'Offenders (people)', min: 10, max: 200000, step: 10 },
      { p: 'size.n_places', t: 'int', l: 'Places (addresses)', min: 10, max: 50000, step: 10 },
      { p: 'time.start_year', t: 'int', l: 'First year', min: 1980, max: 2040 },
      { p: 'time.end_year', t: 'int', l: 'Last year', min: 1980, max: 2040 },
      { p: 'seed', t: 'int', l: 'Random seed', min: 1, max: 2147483647, dice: true, h: 'Same specification + same seed = same files.' }] },
  { id: 'units', title: 'Output format and tables', open: true,
    sum: s => `${LAYOUTS.find(l => l[0] === s.layout)?.[1].split(':')[0].split(' (')[0]}${s.layout !== 'extract' ? ' · ' + s.units.map(u => UNITS.find(x => x[0] === u)?.[1]).join(', ') : ''}`,
    fields: [
      { p: 'layout', t: 'select', l: 'Layout', wide: true, opts: LAYOUTS,
        h: 'The relational extract follows the structure of a police records warehouse: occurrences, offences, MO narratives, persons, addresses and person relationships, joined by integer IDs. Both layouts describe the same simulated events.' },
      { t: 'units' }] },
  { id: 'fields', title: 'Fields (analysis-ready incidents)', open: false,
    sum: s => s.layout === 'extract' ? 'Not used by the relational extract, which always has the full set' : Object.entries(s.fields).filter(([, v]) => v).length + ' of 9 field groups',
    fields: [
      { p: 'fields.offence_type', t: 'bool', l: 'Offence type', s: 'Offence code and group (ANZSOC 2023 divisions, ICCS concordance)' },
      { p: 'fields.time_of_day', t: 'bool', l: 'Time of day', s: 'Hour, by offence-specific profile' },
      { p: 'fields.outcome', t: 'bool', l: 'Outcome', s: 'Offender identified or not' },
      { p: 'fields.offender_demographics', t: 'bool', l: 'Offender demographics', s: 'Age at offence, youth/adult, sex, date of birth, group' },
      { p: 'fields.victim_relationship', t: 'bool', l: 'Victim relationship', s: 'Intimate partner, family, acquaintance, stranger' },
      { p: 'fields.victim_demographics', t: 'bool', l: 'Victim demographics', s: 'Age at offence, sex, date of birth' },
      { p: 'fields.location', t: 'bool', l: 'Location', s: 'Place, place type, latitude/longitude, area, disadvantage' },
      { p: 'fields.mo_text', t: 'bool', l: 'Police MO text', s: 'Narratives with labelled signals' },
      { p: 'fields.weapons', t: 'bool', l: 'Weapons', s: 'Weapon type and firearm circumstances (set under Weapons and firearms)' }] },
  { id: 'offences', title: 'Offences', open: false,
    sum: s => `${s.offence.divisions.length} of 17 offence groups · ${s.offence.specialisation} specialisation · ${pc(s.offence.multi_offence_share)}% with a second offence`,
    fields: [
      { t: 'divisions' },
      { p: 'offence.specialisation', t: 'select', l: 'Offender specialisation', tag: 'illustrative', opts: [['versatile', 'Versatile'], ['moderate', 'Moderate'], ['specialised', 'Specialised']] },
      { p: 'offence.multi_offence_share', t: 'pct', l: 'Occurrences with a second offence', u: '%', min: 0, max: 80, tag: 'illustrative' },
      { p: 'offence.include_unsolved', t: 'bool', l: 'Include crimes with no offender identified', s: 'Shares by offence group are illustrative' }] },
  { id: 'noncrime', title: 'Non-crime occurrences', open: false,
    sum: s => s.noncrime.enabled ? `${pc(s.noncrime.share)}% of all occurrences · ${s.noncrime.annual_pct_change}%/yr` : 'Off: crimes only',
    fields: [
      { p: 'noncrime.enabled', t: 'bool', l: 'Include non-crime occurrences', s: 'Calls for service, lost and found property, traffic crashes, concern for welfare, mental health incidents, missing persons, domestic disturbances with no offence, move-on directions, referrals, warrants' },
      { p: 'noncrime.share', t: 'pct', l: 'Share of all occurrences', u: '%', min: 0, max: 90, tag: 'illustrative' },
      { p: 'noncrime.annual_pct_change', t: 'num', l: 'Trend in non-crime demand', u: '% a year', step: 0.5, min: -30, max: 30 },
      { t: 'note', x: 'Non-crime occurrences have subject persons where relevant (for example the person in a welfare check or a mental health incident), appear in the Occurrence, OffenceType and LinkOccurrencePerson tables, and carry their own MO narratives. Shares and type mix are illustrative.' }] },
  { id: 'time', title: 'Trend, season and policy events', open: true,
    sum: s => `${s.signals.trend.annual_pct_change}%/yr · ${s.signals.seasonality.enabled ? 'peak ' + MONTHS[s.signals.seasonality.peak_month - 1] : 'no season'} · ${s.signals.policy_events.length} event(s)`,
    fields: [
      { p: 'signals.trend.annual_pct_change', t: 'num', l: 'Long-term trend (crime)', u: '% a year', step: 0.5, min: -30, max: 30 },
      { p: 'signals.seasonality.enabled', t: 'bool', l: 'Seasonal cycle' },
      { p: 'signals.seasonality.amplitude', t: 'num', l: 'Seasonal amplitude', step: 0.01, min: 0, max: 0.9, h: '0.12 puts the peak about 12% above average', basis: 'mcdowall' },
      { p: 'signals.seasonality.peak_month', t: 'month', l: 'Peak month', h: 'January is southern-hemisphere summer' },
      { p: 'signals.weekly.enabled', t: 'bool', l: 'Weekend pattern', s: 'For night-time offence types' },
      { p: 'signals.weekly.weekend_uplift', t: 'pct', l: 'Weekend uplift', u: '%', step: 5, min: 0, max: 300, tag: 'illustrative' },
      { t: 'events' }] },
  { id: 'cohort', title: 'Cohorts and longitudinal trends', open: false,
    sum: s => { const c = s.cohort; const x = [];
      if (+c.prevalence_change_pct) x.push(`${c.prevalence_change_pct > 0 ? '+' : ''}${c.prevalence_change_pct}% offending per later birth year`);
      if (+c.onset_shift_per_decade) x.push(`onset ${c.onset_shift_per_decade > 0 ? '+' : ''}${c.onset_shift_per_decade} yrs/decade`);
      if (+c.female_share_change_per_decade) x.push(`female share ${c.female_share_change_per_decade > 0 ? '+' : ''}${c.female_share_change_per_decade} pp/decade`);
      return x.join(' · ') || 'No cohort effects'; },
    fields: [
      { p: 'cohort.prevalence_change_pct', t: 'num', l: 'Offending in later birth cohorts', u: '%/yr', step: 0.5, min: -10, max: 10, basis: 'farrell15',
        h: 'Change per later birth year. Negative = later cohorts contribute fewer offenders (−3 ≈ 26% fewer per decade of birth)' },
      { p: 'cohort.onset_shift_per_decade', t: 'num', l: 'Age of onset in later cohorts', u: 'yrs/decade', step: 0.5, min: -5, max: 5, basis: 'matthews',
        h: 'Years per decade of birth. Positive = later cohorts start offending at older ages' },
      { p: 'cohort.female_share_change_per_decade', t: 'num', l: 'Female share of offenders', u: 'pp/decade', step: 0.5, min: -10, max: 10, basis: 'lauritsen09',
        h: 'Percentage points per decade of birth. Positive = women make up a growing share of offenders in later cohorts' },
      { t: 'note', x: 'How it works: offenders are drawn from a larger candidate pool, weighted by birth cohort within each calendar year, so the overall crime trend above stays as set while who commits it changes. Age, period and cohort effects are not separately identified in the output, so an analyst can recover these effects only with the same assumptions used to build them. ' + B('fosse') + '.' }] },
  { id: 'people', title: 'Offenders and victims', open: false,
    sum: s => `${pc(s.signals.offender_concentration.chronic_share)}% of offenders → ${pc(s.signals.offender_concentration.offence_share)}% of solved crimes · repeat victimisation ${s.signals.repeat_victimisation.level} · co-offending ${pc(s.co_offending.share)}%`,
    fields: [
      { p: 'signals.offender_concentration.chronic_share', t: 'pct', l: 'Chronic group', u: '% of offenders', min: 1, max: 60, basis: 'wolfgang' },
      { p: 'signals.offender_concentration.offence_share', t: 'pct', l: 'Responsible for', u: '% of solved crimes', min: 5, max: 95 },
      { p: 'demographics.male_share', t: 'pct', l: 'Male offenders', u: '%', min: 0, max: 100, tag: 'illustrative', h: 'At the reference birth cohort; see cohort trends' },
      { p: 'demographics.min_age', t: 'int', l: 'Minimum age', u: 'years', min: 5, max: 18, h: 'Your jurisdiction’s minimum age of criminal responsibility' },
      { p: 'signals.repeat_victimisation.level', t: 'select', l: 'Repeat victimisation', tag: 'illustrative', basis: 'farrell', opts: [['none', 'None'], ['low', 'Low'], ['moderate', 'Moderate'], ['high', 'High']] },
      { p: 'signals.repeat_victimisation.ipv_same_partner', t: 'pct', l: 'IPV against the same partner', u: '%', min: 0, max: 100, tag: 'illustrative' },
      { p: 'co_offending.share', t: 'pct', l: 'Co-offended (adult offenders)', u: '% of eligible crimes', min: 0, max: 60, tag: 'illustrative', basis: 'reiss' },
      { p: 'co_offending.youth_multiplier', t: 'num', l: 'Co-offending: youth multiplier', u: '×', step: 0.5, min: 1, max: 5, tag: 'illustrative' }] },
  { id: 'overlap', title: 'Victim–offender overlap', open: false,
    sum: s => s.overlap.enabled ? `${pc(s.overlap.share)}% of adult incidents, ×${s.overlap.youth_multiplier} for under ${s.overlap.youth_age}s` : 'Off',
    fields: [
      { p: 'overlap.enabled', t: 'bool', l: 'Victims who are also offenders', s: 'In non-family person offences, some victims are drawn from the offender pool, at a similar age' },
      { p: 'overlap.share', t: 'pct', l: 'Share (adult offenders)', u: '% of incidents', min: 0, max: 60, tag: 'illustrative', basis: 'jennings' },
      { p: 'overlap.youth_multiplier', t: 'num', l: 'Youth multiplier', u: '×', step: 0.5, min: 1, max: 6, tag: 'illustrative', basis: 'lauritsen91' },
      { p: 'overlap.youth_age', t: 'int', l: 'Youth means under', u: 'years', min: 12, max: 25 }] },
  { id: 'weapons', title: 'Weapons and firearms', open: false,
    sum: s => s.weapons.enabled ? `${WEAPON_SETTINGS[s.weapons.setting]?.label || 'Custom'} · firearms in ${pc(s.weapons.firearm_share.homicide)}% of homicides, ${pc(s.weapons.firearm_share.robbery)}% of robberies` : 'Off: no weapon details',
    fields: [
      { p: 'weapons.enabled', t: 'bool', l: 'Weapon details', s: 'Weapon type for offences against the person and weapons offences, with firearm circumstances' },
      { p: 'weapons.setting', t: 'select', l: 'Setting', wide: true, opts: [...Object.entries(WEAPON_SETTINGS).map(([k, v]) => [k, v.label]), ['custom', 'Custom (your values)']],
        h: 'Choosing a setting fills the dials below; changing any dial makes it Custom. Labels are generic: no national weapon coding is used.' },
      { t: 'wnote' },
      { p: 'weapons.firearm_share.homicide', t: 'pct', l: 'Firearm: homicide', u: '%', min: 0, max: 100 },
      { p: 'weapons.firearm_share.robbery', t: 'pct', l: 'Firearm: robbery', u: '%', min: 0, max: 100 },
      { p: 'weapons.firearm_share.serious_assault', t: 'pct', l: 'Firearm: serious assault', u: '%', min: 0, max: 100, h: 'Assault causing bodily harm and serious assault' },
      { p: 'weapons.firearm_share.other_person', t: 'pct', l: 'Firearm: other person offences', u: '%', min: 0, max: 30, h: 'Common assault, sexual assault, threats' },
      { p: 'weapons.firearm_mix.urban.handgun', t: 'pct', l: 'Handguns (urban areas)', u: '% of firearms', min: 0, max: 100 },
      { p: 'weapons.firearm_mix.urban.long_gun', t: 'pct', l: 'Rifles or shotguns (urban)', u: '% of firearms', min: 0, max: 100 },
      { p: 'weapons.firearm_mix.rural.handgun', t: 'pct', l: 'Handguns (rural areas)', u: '% of firearms', min: 0, max: 100, h: 'Suburban areas take the average of urban and rural; the rest are other or unknown firearms' },
      { p: 'weapons.firearm_mix.rural.long_gun', t: 'pct', l: 'Rifles or shotguns (rural)', u: '% of firearms', min: 0, max: 100 },
      { p: 'weapons.rifle_share_of_long_guns', t: 'pct', l: 'Rifles among long guns', u: '%', min: 0, max: 100 },
      { p: 'weapons.modified_share', t: 'pct', l: 'Fully automatic or sawn-off', u: '% of firearms', min: 0, max: 50 },
      { p: 'weapons.handgun_change_pp_per_year', t: 'num', l: 'Trend in handgun share', u: 'pp/yr', step: 0.5, min: -5, max: 5 },
      { p: 'weapons.discharged', t: 'pct', l: 'Firearm fired', u: '% of gun incidents', min: 0, max: 100, h: 'Non-homicide violent offences; firearm homicides are always shootings' },
      { p: 'weapons.gunshot_injury', t: 'pct', l: 'Victim struck', u: '% when fired', min: 0, max: 100 },
      { p: 'weapons.recovered_identified', t: 'pct', l: 'Gun recovered: offender identified', u: '%', min: 0, max: 100 },
      { p: 'weapons.recovered_unidentified', t: 'pct', l: 'Gun recovered: no offender identified', u: '%', min: 0, max: 100 },
      { p: 'weapons.stolen_if_recovered', t: 'pct', l: 'Stolen', u: '% of recovered guns', min: 0, max: 100, h: 'Origin is known only for recovered guns, as in police data' },
      { p: 'weapons.privately_made_if_recovered', t: 'pct', l: 'Privately made (no serial number)', u: '% of recovered', min: 0, max: 100 },
      { p: 'weapons.firearm_offence_share', t: 'pct', l: 'Firearm share of weapons offences', u: '%', min: 0, max: 100, h: 'Unlawful possession, carrying, prohibited person, unsafe storage, trafficking, reckless discharge' },
      { p: 'weapons.possession_charge', t: 'pct', l: 'Possession charge added', u: '% of gun violence', min: 0, max: 100, h: 'When an offender is identified' },
      { p: 'weapons.shots_fired_share', t: 'pct', l: 'Shots-fired calls', u: '% of non-crime', min: 0, max: 50 }] },
  { id: 'groups', title: 'Population groups and disparities', open: false,
    sum: s => s.groups.enabled ? s.groups.labels.map((l, i) => `${l} ×${s.groups.offending_rr[i]}`).join(' · ') : 'Off: no group variable',
    fields: [
      { p: 'groups.enabled', t: 'bool', l: 'Add a population group variable', s: 'For social, ethnic or other groups you label yourself' },
      { t: 'groups' },
      { p: 'population.size', t: 'int', l: 'Population (first year)', min: 10000, max: 50000000, step: 10000, h: 'Synthetic denominators for rates' },
      { p: 'population.annual_growth_pct', t: 'num', l: 'Population growth', u: '% a year', step: 0.1, min: -5, max: 10 },
      { t: 'note', x: 'Rate ratios set recorded offending and victimisation relative to the first group, per head of population. In real police data, recorded disparities reflect policing and reporting as well as behaviour: ' + B('beckett') + '. Use neutral labels unless you have a reason to name groups, and say in any write-up that these are simulated parameters, not estimates.' }] },
  { id: 'place', title: 'Place', open: false,
    sum: s => `${REGIONS[s.geography.region]?.[0]} · ${s.signals.place_concentration.enabled ? s.signals.place_concentration.top_pct_for_half + '% of places hold half of crime' : 'no concentration'} · near repeats ${s.signals.near_repeat.enabled ? 'on' : 'off'}`,
    fields: [
      { p: 'geography.region', t: 'select', l: 'Coordinates (bounding box)', opts: Object.entries(REGIONS).map(([k, v]) => [k, v[0]]), h: 'Suburbs, districts and regions are synthetic names in every case' },
      { t: 'bbox' },
      { p: 'geography.n_areas_side', t: 'int', l: 'Area grid size', u: 'cells a side', min: 2, max: 40 },
      { p: 'signals.place_concentration.enabled', t: 'bool', l: 'Concentrate crime at few places' },
      { p: 'signals.place_concentration.top_pct_for_half', t: 'num', l: 'Places holding half of crime', u: '%', step: 0.5, min: 0.5, max: 50, basis: 'weisburd' },
      { p: 'signals.place_concentration.disadvantage_effect', t: 'num', l: 'Disadvantage gradient', step: 0.1, min: 0, max: 2, tag: 'illustrative', h: 'Change in log-risk per quintile' },
      { p: 'signals.near_repeat.enabled', t: 'bool', l: 'Near-repeat burglary' },
      { p: 'signals.near_repeat.share', t: 'pct', l: 'Share of burglaries', u: '%', min: 0, max: 50, basis: 'townsley' },
      { p: 'signals.near_repeat.max_days', t: 'int', l: 'Within', u: 'days', min: 1, max: 90, tag: 'illustrative' },
      { p: 'signals.near_repeat.max_metres', t: 'int', l: 'Within', u: 'metres', min: 50, max: 5000, step: 50, tag: 'illustrative' }] },
  { id: 'text', title: 'MO text and vulnerabilities', open: false,
    sum: s => (s.fields.mo_text || s.layout !== 'flat') ? `MH ${pc(s.signals.mo_signals.mental_health)}% · AOD ${pc(s.signals.mo_signals.alcohol_drugs)}% · CD ${pc(s.signals.mo_signals.cognitive_disability)}% · homeless ${pc(s.signals.mo_signals.homelessness)}% · self-harm ${pc(s.signals.mo_signals.self_harm)}% · CP ${pc(s.signals.mo_signals.child_protection)}%` : 'MO text field is off',
    fields: [
      { p: 'signals.mo_signals.mental_health', t: 'pct', l: 'Mental-health indicators', u: '% of offenders', min: 0, max: 60, tag: 'illustrative' },
      { p: 'signals.mo_signals.alcohol_drugs', t: 'pct', l: 'Alcohol/drug mentions', u: '% of solved', min: 0, max: 60, tag: 'illustrative' },
      { p: 'signals.mo_signals.cognitive_disability', t: 'pct', l: 'Cognitive disability', u: '% of offenders', min: 0, max: 40, tag: 'illustrative' },
      { p: 'signals.mo_signals.homelessness', t: 'pct', l: 'Homelessness', u: '% of offenders', min: 0, max: 40, tag: 'illustrative' },
      { p: 'signals.mo_signals.self_harm', t: 'pct', l: 'Self-harm risk', u: '% of offenders', min: 0, max: 40, tag: 'illustrative' },
      { p: 'signals.mo_signals.child_protection', t: 'pct', l: 'Child-protection history', u: '% of youth offenders', min: 0, max: 80, tag: 'illustrative' },
      { p: 'signals.mo_signals.hard_negatives', t: 'bool', l: 'Negated mentions', s: 'e.g. “no mental health concerns identified”, labelled as negatives' },
      { p: 'recording.flag_completeness', t: 'pct', l: 'Occurrence flags recorded', u: '% of true cases', min: 0, max: 100, tag: 'illustrative', h: 'Alcohol, drugs, firearm and DV flags are “Yes” or blank, as in many police systems' },
      { t: 'note', x: 'Person-level indicators are fixed per offender and mentioned in about half of that person’s narratives, so one person’s records agree with each other. Labels for every narrative are in truth/mo_labels. Narratives are generic and non-graphic.' }] },
  { id: 'quality', title: 'Data-quality problems', open: false,
    sum: s => { const d = s.data_quality; const n = [d.missing_pct, d.duplicate_pct, d.date_error_pct, d.id_fragmentation_pct].filter(x => +x > 0).length; return n ? `${n} problem type(s) injected, all logged in truth/qa_truth` : 'Clean data'; },
    fields: [
      { p: 'data_quality.missing_pct', t: 'num', l: 'Missing values', u: '% per field', step: 1, min: 0, max: 50 },
      { p: 'data_quality.missing_mechanism', t: 'select', l: 'Missingness', opts: [['MCAR', 'Completely at random'], ['MAR', 'More when no offender identified']] },
      { p: 'data_quality.duplicate_pct', t: 'num', l: 'Duplicate rows', u: '%', step: 0.5, min: 0, max: 20 },
      { p: 'data_quality.date_error_pct', t: 'num', l: 'Day/month swaps', u: '%', step: 0.5, min: 0, max: 20 },
      { p: 'data_quality.id_fragmentation_pct', t: 'num', l: 'Offender ID fragmentation', u: '%', step: 0.5, min: 0, max: 30, h: 'Some records get an alias person; truth in id_truth' }] },
  { id: 'features', title: 'Specific features (free text)', open: true,
    sum: s => (s.free_text || '').trim() ? (s.free_text.trim().slice(0, 90) + (s.free_text.trim().length > 90 ? '…' : '')) : 'Describe anything the dials cannot express',
    fields: [{ t: 'freetext' }] },
];

// ---------------------------------------------------------------- rendering
function fieldHTML(f) {
  const id = 'f-' + (f.p || f.t).replace(/\./g, '-');
  const v = f.p ? getPath(spec, f.p) : null;
  const tag = f.tag ? `<span class="tag">${H(f.tag)}</span>` : '';
  const basis = f.basis ? `<div class="basis"><b>Basis:</b> ${H(B(f.basis))}</div>` : '';
  const help = f.h ? `<div class="help">${H(f.h)}</div>` : '';
  const unit = x => (f.u ? `<div class="unit">${x}<span>${H(f.u)}</span></div>` : x);
  switch (f.t) {
    case 'text':
      return `<div class="field ${f.wide ? 'wide' : ''}"><label for="${id}">${H(f.l)}</label><input id="${id}" type="text" data-p="${f.p}" value="${H(v)}">${help}</div>`;
    case 'int': case 'num': case 'pct': {
      const shown = f.t === 'pct' ? +(v * 100).toFixed(2) : v;
      const dice = f.dice ? `<button type="button" class="inline-btn" data-dice aria-label="New random seed">New</button>` : '';
      const inp = `<input id="${id}" type="number" inputmode="decimal" data-p="${f.p}" data-t="${f.t}" value="${H(shown)}" ${f.min != null ? `min="${f.min}"` : ''} ${f.max != null ? `max="${f.max}"` : ''} step="${f.step || (f.t === 'num' ? 0.1 : 1)}">`;
      return `<div class="field"><label for="${id}">${H(f.l)}${tag}</label>${f.dice ? `<div class="unit">${inp}${dice}</div>` : unit(inp)}${help}${basis}</div>`;
    }
    case 'bool':
      return `<div class="field"><label class="check"><input type="checkbox" data-p="${f.p}" ${v ? 'checked' : ''}><span>${H(f.l)}${f.s ? `<small>${H(f.s)}</small>` : ''}</span></label></div>`;
    case 'select': case 'month': {
      const opts = f.t === 'month' ? MONTHS.map((m, i) => [i + 1, m]) : f.opts;
      return `<div class="field ${f.wide ? 'wide' : ''}"><label for="${id}">${H(f.l)}${tag}</label><select id="${id}" data-p="${f.p}" data-t="${f.t}">${opts.map(([k, lab]) => `<option value="${H(k)}" ${String(k) === String(v) ? 'selected' : ''}>${H(lab)}</option>`).join('')}</select>${help}${basis}</div>`;
    }
    case 'units': {
      if (spec.layout === 'extract') return '<p class="note wide">The relational extract always contains every table listed under “Tables and columns”. Switch the layout to choose analysis-ready tables.</p>';
      return `<div class="wide lbl" style="font-weight:600;font-size:14px">Analysis-ready tables</div>` + UNITS.map(([k, l, s]) => `<div class="field"><label class="check"><input type="checkbox" data-unit="${k}" ${spec.units.includes(k) ? 'checked' : ''} ${k === 'incident' ? 'disabled' : ''}><span>${l}<small>${s}</small></span></label></div>`).join('');
    }
    case 'note': return `<p class="note wide">${H(f.x)}</p>`;
    case 'wnote': {
      const ws = WEAPON_SETTINGS[spec.weapons.setting];
      const src = spec.weapons.setting === 'canada' ? SOURCES.statcan2024 : spec.weapons.setting === 'us' ? SOURCES.fbi2019 + ' ' + SOURCES.fbi2018 : '';
      return `<p class="note wide">${ws ? H(ws.note) : 'Custom values.'} Without a firearm, the weapon mix for homicide, robbery and serious assault follows US proportions (FBI 2018–2019) in every setting.${src ? `<br><small>${H(src)}</small>` : ''}</p>`;
    }
    case 'groups': {
      if (!spec.groups.enabled) return '';
      const g = spec.groups;
      const rows = g.labels.map((l, i) => `<tr>
        <td><input type="text" data-grp="labels" data-i="${i}" value="${H(l)}" aria-label="Label for group ${i + 1}"></td>
        <td><input type="number" step="1" min="0" max="100" data-grp="shares" data-i="${i}" value="${H(+(100 * g.shares[i]).toFixed(2))}" aria-label="Population share of ${H(l)} (%)"></td>
        <td><input type="number" step="0.1" min="0.05" data-grp="offending_rr" data-i="${i}" value="${H(g.offending_rr[i])}" aria-label="Offending rate ratio for ${H(l)}"></td>
        <td><input type="number" step="0.1" min="0.05" data-grp="victimisation_rr" data-i="${i}" value="${H(g.victimisation_rr[i])}" aria-label="Victimisation rate ratio for ${H(l)}"></td>
        <td>${g.labels.length > 2 ? `<button type="button" class="inline-btn" data-grpdel="${i}" aria-label="Remove ${H(l)}">✕</button>` : ''}</td></tr>`).join('');
      return `<div class="wide grp"><table class="grp-t"><thead><tr><th>Label</th><th>Population %</th><th>Offending rate ratio</th><th>Victimisation rate ratio</th><th></th></tr></thead><tbody>${rows}</tbody></table>
        ${g.labels.length < 6 ? '<button type="button" class="chip" id="add-group">Add a group</button>' : ''}<p class="note" style="margin-top:6px">Rate ratios are relative to the first group (keep it at 1). Shares are rescaled to 100%.</p></div>`;
    }
    case 'divisions':
      return `<div class="divs" role="group" aria-label="Offence divisions and relative weights">${DIVISIONS.map(d => `<label class="div-row"><input type="checkbox" data-div="${d.code}" ${spec.offence.divisions.includes(d.code) ? 'checked' : ''}><span><span class="code">${d.code}</span>${H(d.label)}</span><input type="number" min="0" step="0.1" data-weight="${d.code}" value="${H(spec.offence.weights[d.code])}" aria-label="Relative weight for ${H(d.label)}"></label>`).join('')}</div><p class="note wide">Relative weights set the offence mix (illustrative defaults). Basis for the classification: ${H(B('anzsoc'))}.</p>`;
    case 'bbox': {
      if (spec.geography.region !== 'custom') return '';
      const bb = spec.geography.bbox || [-0.15, -0.15, 0.15, 0.15];
      const L = ['Latitude min', 'Longitude min', 'Latitude max', 'Longitude max'];
      return L.map((l, i) => `<div class="field"><label for="bb${i}">${l}</label><input id="bb${i}" type="number" step="0.01" data-bbox="${i}" value="${bb[i]}"></div>`).join('');
    }
    case 'events': return `<div class="events wide"><div class="lbl" style="font-weight:600;margin:4px 0 8px">Policy and legislation events</div><div id="events"></div><button type="button" class="chip" id="add-event">Add an event</button><p class="note" style="margin-top:8px">Each event changes the level and/or slope of the selected divisions from its date, optionally ending (a temporary shock) or phasing in over some months.</p></div>`;
    case 'freetext':
      return `<div class="field wide"><label for="free-text">What else should the data show?</label><textarea id="free-text" data-p="free_text" placeholder="e.g. A small chronic group responsible for most assaults; victimisation declining over the long term…">${H(spec.free_text)}</textarea><div class="help">Claude turns each feature into code and a verification check. Needs “Generate with Claude” or “Export for Claude”.</div><div class="examples">${FREE_TEXT_EXAMPLES.map((x, i) => `<button type="button" class="chip" data-ex="${i}">${H(x.length > 64 ? x.slice(0, 62) + '…' : x)}</button>`).join('')}</div></div>`;
  }
  return '';
}

function renderEvents() {
  const host = $('#events'); if (!host) return;
  const evs = spec.signals.policy_events;
  host.innerHTML = evs.map((e, i) => `<div class="event" data-ev="${i}">
    <div class="field"><label for="ev${i}l">Label</label><input id="ev${i}l" type="text" data-evk="label" value="${H(e.label)}"></div>
    <div class="field"><label for="ev${i}d">Start date</label><input id="ev${i}d" type="date" data-evk="date" value="${H(e.date)}"></div>
    <div class="field"><label for="ev${i}e">End date <span class="tag">optional</span></label><input id="ev${i}e" type="date" data-evk="end_date" value="${H(e.end_date)}"></div>
    <div class="field"><label for="ev${i}t">Effect</label><select id="ev${i}t" data-evk="effect">${[['level', 'Level change'], ['slope', 'Slope change'], ['both', 'Both']].map(([k, l]) => `<option value="${k}" ${e.effect === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div>
    <div class="field"><label for="ev${i}v">Level change (%)</label><input id="ev${i}v" type="number" step="1" min="-99" data-evk="level_pct" value="${H(e.level_pct)}"></div>
    <div class="field"><label for="ev${i}s">Slope change (%/yr)</label><input id="ev${i}s" type="number" step="0.5" data-evk="slope_pct" value="${H(e.slope_pct)}"></div>
    <div class="field"><label for="ev${i}r">Phase in (months)</label><input id="ev${i}r" type="number" step="1" min="0" data-evk="ramp_months" value="${H(e.ramp_months)}"></div>
    <button type="button" class="inline-btn x" data-evdel="${i}" aria-label="Remove event">Remove</button>
    <div class="wide"><div class="lbl" style="font-size:14px;font-weight:600;margin-bottom:4px">Affects (none ticked = all divisions)</div><div class="div-picks">${spec.offence.divisions.map(c => `<label><input type="checkbox" data-evdiv="${c}" ${(e.divisions || []).includes(c) ? 'checked' : ''}>${c} ${H(DIVISIONS.find(d => d.code === c).label.split(',')[0])}</label>`).join('')}</div></div>
  </div>`).join('') || '<p class="note">No events yet.</p>';
}

let rendered = false;
function renderForm() {
  const wasOpen = rendered ? new Set([...document.querySelectorAll('details.sec[open]')].map(d => d.id)) : null;
  $('#presets').innerHTML = PRESETS.map(p => `<div class="qs${activePreset === p.id ? ' on' : ''}">
    <h3>${H(p.label)}</h3><p>${H(p.blurb)}</p>
    <div class="qs-b"><button type="button" class="chip" data-preset="${p.id}" aria-pressed="${activePreset === p.id}">Use settings</button><button type="button" class="chip solid" data-quickgen="${p.id}" data-run>Generate now</button></div></div>`).join('');
  $('#dials').innerHTML = SECTIONS.map(sec => `<details class="sec" id="sec-${sec.id}" ${sec.open ? 'open' : ''}><summary><h2>${H(sec.title)}</h2><span class="sum" data-sum="${sec.id}"></span></summary><div class="sec-body">${sec.fields.map(fieldHTML).join('')}</div></details>`).join('');
  if (wasOpen) for (const d of document.querySelectorAll('details.sec')) d.open = wasOpen.has(d.id);
  rendered = true;
  renderEvents();
  refresh();
}

function refresh() {
  for (const sec of SECTIONS) { const el = document.querySelector(`[data-sum="${sec.id}"]`); if (el) el.textContent = sec.sum(spec); }
  store.set('crimesynth.spec', JSON.stringify(spec));
  const est = estimate(spec);
  const sch = schema(spec);
  $('#figs').innerHTML = [
    [fmt(est.N), 'crimes'], [fmt(est.Nnc), 'non-crime'], [fmt(est.Ns), 'with offender'],
    [sch.length + 3, 'files']].map(([n, l]) => `<div><span class="fig-num">${n}</span><small>${l}</small></div>`).join('');
  const mix = est.divs.slice().sort((a, b) => b.w - a.w);
  $('#mix').innerHTML = mix.slice(0, 7).map(d => `<div class="mix-row"><span>${H(d.label.split(',')[0])}</span><span class="bar"><i style="width:${(100 * d.w / est.W / ((mix[0]?.w || 1) / est.W)).toFixed(1)}%"></i></span><span class="pct">${(100 * d.w / est.W).toFixed(1)}%</span></div>`).join('') +
    (mix.length > 7 ? `<p class="note">+ ${mix.length - 7} more offence groups (${(100 * mix.slice(7).reduce((a, d) => a + d.w, 0) / est.W).toFixed(1)}%)</p>` : '');
  $('#warnings').innerHTML = est.warnings.map(w => `<li>${H(w)}</li>`).join('');
  const FOLD = { flat: 'Analysis-ready (output/flat/)', extract: 'Relational police extract (output/extract/)', truth: 'Ground truth (output/truth/)' };
  let lastF = '';
  $('#schema').innerHTML = sch.map(([t, cols]) => { const [fd, tb] = t.split('/'); const head = fd !== lastF ? `<dt class="fold">${FOLD[fd]}</dt>` : ''; lastF = fd;
    return `${head}<dt>${H(tb)}.csv</dt><dd>${cols.map(H).join(', ')}</dd>`; }).join('') + '<dt class="fold">output/</dt><dt>codebook.csv · verification.csv · run_info.txt</dt><dd>variable definitions for every table, checks, versions and checksums</dd>';
  drawChart();
}

// ---------------------------------------------------------------- chart
const chartSvg = () => $('#chart');
function drawChart() {
  const svg = chartSvg(); if (!svg) return;
  const W = svg.clientWidth, Hh = svg.clientHeight; if (!W || !Hh) return;
  const { months, values, events } = monthlySeries(spec);
  if (!values.length) { svg.innerHTML = ''; return; }
  const shown = events.filter(e => months.includes(new Date(e.d0).getUTCFullYear() * 12 + new Date(e.d0).getUTCMonth()));
  const m = { l: 44, r: 10, t: 10 + 14 * shown.length, b: 24 };
  const max = Math.max(...values) * 1.08, min = 0;
  const x = i => m.l + (i / Math.max(1, values.length - 1)) * (W - m.l - m.r);
  const y = v => Hh - m.b - ((v - min) / (max - min || 1)) * (Hh - m.t - m.b);
  const path = values.map((v, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)},${y(v).toFixed(1)}`).join('');
  const area = `${path}L${x(values.length - 1).toFixed(1)},${y(0)}L${x(0)},${y(0)}Z`;
  const ticksY = [0, max / 2, max].map(v => `<g><line x1="${m.l}" x2="${W - m.r}" y1="${y(v)}" y2="${y(v)}" stroke="var(--line)" stroke-width="1"/><text x="${m.l - 6}" y="${y(v) + 4}" text-anchor="end" font-size="11" fill="var(--muted)">${Math.round(v)}</text></g>`).join('');
  const sy = +spec.time.start_year, ey = +spec.time.end_year, span = ey - sy + 1;
  const step = W < 520 ? Math.ceil(span / 4) : Math.ceil(span / 8);
  let ticksX = '';
  for (let yr = sy; yr <= ey; yr += step) {
    const i = months.indexOf(yr * 12); if (i < 0) continue;
    ticksX += `<text x="${x(i)}" y="${Hh - 6}" text-anchor="middle" font-size="11" fill="var(--muted)">${yr}</text>`;
  }
  // Event markers: labels sit in their own band above the plot, one row each
  let evs = '';
  shown.forEach((e, k) => {
    const d = new Date(e.d0); const i = months.indexOf(d.getUTCFullYear() * 12 + d.getUTCMonth());
    const lab = String(e.label || e.date).slice(0, W < 520 ? 18 : 30);
    const right = x(i) + 5 + lab.length * 6.3 > W - m.r, ly = 12 + 14 * k;
    evs += `<line x1="${x(i)}" x2="${x(i)}" y1="${ly + 3}" y2="${Hh - m.b}" stroke="var(--accent)" stroke-dasharray="4 3" stroke-width="1.5"/><text x="${x(i) + (right ? -5 : 5)}" y="${ly}" text-anchor="${right ? 'end' : 'start'}" font-size="11" fill="var(--accent)" font-weight="600">${H(lab)}</text>`;
  });
  svg.innerHTML = `${ticksY}<path d="${area}" fill="var(--ink)" opacity=".08"/><path d="${path}" fill="none" stroke="var(--ink)" stroke-width="1.8" stroke-linejoin="round"/>${evs}${ticksX}`;
}

// ---------------------------------------------------------------- events
function onInput(e) {
  const el = e.target;
  if (el.dataset.p) {
    let v;
    if (el.type === 'checkbox') v = el.checked;
    else if (el.dataset.t === 'int') v = Math.round(+el.value);
    else if (el.dataset.t === 'num') v = +el.value;
    else if (el.dataset.t === 'pct') v = +el.value / 100;
    else if (el.dataset.t === 'month') v = +el.value;
    else v = el.value;
    if (typeof v === 'number' && !Number.isFinite(v)) return;
    setPath(spec, el.dataset.p, v);
    if (el.dataset.p === 'geography.region') {
      if (v === 'custom' && !spec.geography.bbox) spec.geography.bbox = [-0.15, -0.15, 0.15, 0.15];
      renderForm(); return;
    }
    if (['layout', 'groups.enabled'].includes(el.dataset.p)) { renderForm(); return; }
    if (el.dataset.p === 'weapons.setting') {
      if (WEAPON_SETTINGS[spec.weapons.setting]) spec.weapons = { ...weaponSetting(spec.weapons.setting), enabled: spec.weapons.enabled };
      renderForm(); return;
    }
    if (el.dataset.p.startsWith('weapons.') && el.dataset.p !== 'weapons.enabled' && spec.weapons.setting !== 'custom') {
      spec.weapons.setting = 'custom';
      const sel = document.querySelector('[data-p="weapons.setting"]'); if (sel) sel.value = 'custom';
      const wn = document.querySelector('#sec-weapons .note.wide'); if (wn) wn.textContent = 'Custom values.';
    }
  } else if (el.dataset.unit) {
    const u = el.dataset.unit;
    spec.units = el.checked ? [...new Set([...spec.units, u])] : spec.units.filter(x => x !== u);
    spec.units = UNITS.map(x => x[0]).filter(x => spec.units.includes(x));
  } else if (el.dataset.div) {
    const c = el.dataset.div;
    spec.offence.divisions = DIVISIONS.map(d => d.code).filter(x => (x === c ? el.checked : spec.offence.divisions.includes(x)));
    renderEvents();
  } else if (el.dataset.weight) {
    spec.offence.weights[el.dataset.weight] = Math.max(0, +el.value || 0);
  } else if (el.dataset.bbox) {
    const bb = spec.geography.bbox || [-0.15, -0.15, 0.15, 0.15]; bb[+el.dataset.bbox] = +el.value; spec.geography.bbox = bb;
  } else if (el.dataset.grp) {
    const k = el.dataset.grp, i = +el.dataset.i;
    spec.groups[k][i] = k === 'labels' ? el.value : k === 'shares' ? Math.max(0, +el.value || 0) / 100 : Math.max(0.05, +el.value || 0);
  } else if (el.closest('[data-ev]')) {
    const i = +el.closest('[data-ev]').dataset.ev, ev = spec.signals.policy_events[i];
    if (el.dataset.evk) ev[el.dataset.evk] = ['level_pct', 'slope_pct', 'ramp_months'].includes(el.dataset.evk) ? +el.value : el.value;
    if (el.dataset.evdiv) { const c = el.dataset.evdiv; ev.divisions = el.checked ? [...new Set([...(ev.divisions || []), c])] : (ev.divisions || []).filter(x => x !== c); }
  } else return;
  refresh();
}

function onClick(e) {
  const t = e.target.closest('button'); if (!t) return;
  if (t.dataset.preset || t.dataset.quickgen) {
    const id = t.dataset.preset || t.dataset.quickgen, p = PRESETS.find(x => x.id === id);
    spec = p.apply(defaultSpec()); spec.seed = spec.seed || 20261202; activePreset = id; renderForm();
    if (t.dataset.quickgen) runBase();
    else $('#panel-msg').textContent = `Loaded “${p.label}”: adjust any dial, then generate.`;
    return;
  }
  if (t.id === 'add-group') {
    const g = spec.groups, k = g.labels.length;
    g.labels.push(`Group ${String.fromCharCode(65 + k)}`); g.shares.push(0.05); g.offending_rr.push(1); g.victimisation_rr.push(1);
    renderForm(); return;
  }
  if (t.dataset.grpdel != null) {
    const i = +t.dataset.grpdel;
    for (const k of ['labels', 'shares', 'offending_rr', 'victimisation_rr']) spec.groups[k].splice(i, 1);
    renderForm(); return;
  }
  if (t.hasAttribute('data-dice')) { spec.seed = 1 + Math.floor(Math.random() * 2147483646); renderForm(); return; }
  if (t.id === 'add-event') {
    const mid = Math.round((+spec.time.start_year + +spec.time.end_year) / 2);
    spec.signals.policy_events.push({ label: 'New policy', date: `${mid}-07-01`, end_date: '', effect: 'level', level_pct: -20, slope_pct: 0, ramp_months: 0, divisions: [] });
    renderEvents(); refresh(); return;
  }
  if (t.dataset.evdel != null) { spec.signals.policy_events.splice(+t.dataset.evdel, 1); renderEvents(); refresh(); return; }
  if (t.dataset.ex != null) {
    const ta = $('#free-text'); const x = FREE_TEXT_EXAMPLES[+t.dataset.ex];
    ta.value = (ta.value.trim() ? ta.value.trim() + '\n' : '') + x; spec.free_text = ta.value; refresh(); return;
  }
}

// ---------------------------------------------------------------- runs
const runEl = () => $('#run');
function setStatus(text, busy = true) { $('#run-status').innerHTML = `${busy ? '<span class="spin" aria-hidden="true"></span>' : ''}<span>${H(text)}</span>`; }
function log(text, cls = '') { const l = $('#run-log'); l.insertAdjacentHTML('beforeend', `<div class="${cls}">${H(text)}</div>`); l.scrollTop = l.scrollHeight; }
function busy(on) {
  for (const b of document.querySelectorAll('[data-run]')) b.disabled = on;
  $('#stop').hidden = !on;
}
function openRun(title) {
  runEl().hidden = false; $('#run-title').textContent = title;
  $('#run-log').innerHTML = ''; $('#run-checks').innerHTML = ''; $('#run-files').innerHTML = ''; $('#run-readme').textContent = '';
  $('#run-results').hidden = true; $('#usage').textContent = '';
  $('#run-report').hidden = true;
  runEl().scrollIntoView({ behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' });
}

// Pre-filled GitHub issue for the last run. Field names match .github/ISSUE_TEMPLATE/bug_report.yml.
// Opening the link sends nothing: the user reviews the form on GitHub before submitting.
function showReport() {
  if (!runCtx) return;
  const ri = runCtx.ri?.info || {};
  const failed = (runCtx.checks || []).filter(c => c.pass === 'FALSE').map(c => `- ${c.check}: target ${c.target}, observed ${c.observed}, tolerance ${c.tolerance}`);
  const what = [runCtx.error ? `Error: ${runCtx.error}` : '', $('#run-status').textContent.trim() ? `Status: ${$('#run-status').textContent.trim()}` : '',
    failed.length ? `Failed checks:\n${failed.join('\n')}` : ''].filter(Boolean).join('\n\n');
  const q = new URLSearchParams({
    template: 'bug_report.yml',
    title: `[run] ${runCtx.mode}: ${runCtx.error ? 'error' : failed.length ? failed.length + ' failed check(s)' : 'problem'}`,
    mode: runCtx.mode,
    version: `crimesynth ${APP_VERSION}; engine ${ri.engine_version || '?'}; seed ${spec.seed}; layout ${spec.layout}`,
    environment: `${ri.r_version || 'webR'} (${ri.platform || '?'}); ${navigator.userAgent}`.slice(0, 400),
    details: what.slice(0, 1500),
  });
  const a = $('#run-report');
  a.href = `${REPO_URL}/issues/new?${q}`;
  a.hidden = false;
}

async function collect({ genText, run, readmeText, agent }) {
  const files = new Map();
  files.set('generate.R', new TextEncoder().encode(genText));
  files.set('spec.json', new TextEncoder().encode(JSON.stringify(engineSpec(spec), null, 2)));
  for (const f of run.files) files.set(f, await readBytes(f));
  const ri = parseRunInfo(await readText('output/run_info.txt'));
  const rows = {};
  for (const m of (ri.info.tables || '').matchAll(/([\w/]+)\((\d+) rows\)/g)) rows[m[1]] = +m[2];
  const checks = parseCSV(run.checksCsv);
  const sizes = Object.fromEntries([...files].map(([k, v]) => [k, v.length]));
  const rt = await ensureR();
  const runtime = `webR ${WEBR_VERSION} in the browser (${rt.info})`;
  const readme = readmeText ?? baseReadme({ spec, checks, runInfo: ri, files: run.files, rows, runtimeLabel: runtime });
  files.set('README.md', new TextEncoder().encode(readme));
  files.set('tools/run_twice.R', new TextEncoder().encode(assets.runTwice));
  if (agent) files.set('agent_log.json', new TextEncoder().encode(JSON.stringify(agent.transcript, null, 1)));
  files.set('manifest.json', new TextEncoder().encode(manifest({ spec, runInfo: ri, files: [...files.keys()], sizes, runtime, deterministic: run.deterministic,
    agent: agent ? { model: agent.model, finished: agent.finished, summary: agent.summary, usage: agent.usage } : null })));
  return { files, checks, readme, ri };
}

function showResults({ files, checks, readme }) {
  $('#run-results').hidden = false;
  $('#run-checks').innerHTML = `<table class="vt stack"><thead><tr><th>Check</th><th>Target</th><th>Observed</th><th>Result</th></tr></thead><tbody>${checks.map(c =>
    `<tr><td>${H(c.check)}${c.note ? `<br><small class="na">${H(c.note)}</small>` : ''}</td><td class="n">${H(c.target === 'NA' ? '' : c.target)}</td><td class="n">${H(c.observed)}</td><td class="${c.pass === 'TRUE' ? 'pass' : c.pass === 'FALSE' ? 'fail' : 'na'}">${c.pass === 'TRUE' ? 'pass' : c.pass === 'FALSE' ? 'fail' : 'info'}</td></tr>`).join('')}</tbody></table>`;
  const kb = n => (n > 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round(n / 1024)) + ' KB');
  $('#run-files').innerHTML = [...files].map(([p, d]) => `<li><a href="#" data-file="${H(p)}">${H(p)}</a><span>${kb(d.length)}</span></li>`).join('');
  $('#run-readme').textContent = readme;
  result = { files, name: `${slug(spec.title)}-seed${spec.seed}` };
}

async function runBase() {
  openRun('Generate in browser'); busy(true);
  runCtx = { mode: 'Generate in browser' };
  try {
    if ((spec.free_text || '').trim()) log('Note: free-text features are not applied in this mode. Use Generate with Claude to include them.', 't');
    setStatus('Preparing…');
    const { engine } = await loadAssets();
    const genText = composeGenerateR(spec, engine, { siteUrl: location.origin + location.pathname });
    const rt = await ensureR(s => { setStatus(s); log(s); });
    log(rt.info);
    setStatus('Generating and checking (two runs)…'); log('Running generate.R twice from scratch…');
    const run = await runGenerator(genText);
    log(run.stdout);
    if (run.status !== 'ok') { setStatus('Generation failed: see the log', false); return; }
    log(`Done in ${run.secs.toFixed(1)} s. Runs identical: ${run.deterministic}`, 't');
    const res = await collect({ genText, run });
    Object.assign(runCtx, { checks: res.checks, ri: res.ri });
    showResults(res);
    setStatus(`Ready: ${res.files.size} files · ${run.deterministic ? 'two runs identical' : 'WARNING: runs differed'}`, false);
  } catch (err) {
    setStatus('Something went wrong', false); log(String(err?.message || err), 'fail');
    runCtx.error = String(err?.message || err);
  } finally { busy(false); showReport(); }
}

async function runClaude() {
  const key = $('#api-key').value.trim();
  if (!key) { $('#api-key').focus(); $('#key-msg').textContent = 'Enter an Anthropic API key first.'; return; }
  $('#key-msg').textContent = '';
  if ($('#remember-key').checked) store.set('crimesynth.key', key); else store.del('crimesynth.key');
  const model = $('#model').value.trim() || MODELS[0];
  const baseUrl = $('#api-base').value.trim() || 'https://api.anthropic.com';
  store.set('crimesynth.model', model);
  openRun('Generate with Claude'); busy(true);
  abort = new AbortController();
  runCtx = { mode: `Generate with Claude (${model})` };
  try {
    setStatus('Preparing…');
    const { engine, protocol } = await loadAssets();
    const genText = composeGenerateR(spec, engine, { siteUrl: location.origin + location.pathname });
    const rt = await ensureR(s => { setStatus(s); log(s); });
    log(rt.info);
    await writeText('generate.R', genText);
    for (const f of ['README.md', 'output']) await removeFile(f);
    const agent = await runAgent({ apiKey: key, model, baseUrl, spec: engineSpec(spec), genText, protocol, engineText: engine, signal: abort.signal,
      onEvent: ev => {
        if (ev.type === 'thinking') setStatus(`Claude is working (step ${ev.turn})…`);
        else if (ev.type === 'text') log('Claude: ' + ev.text);
        else if (ev.type === 'tool') log(`→ ${ev.name}${ev.input?.path ? ' ' + ev.input.path : ''}`, 't');
        else if (ev.type === 'tool_result') log(ev.text.length > 1500 ? ev.text.slice(0, 1500) + ' …' : ev.text);
        else if (ev.type === 'info') log(ev.text);
        else if (ev.type === 'usage') $('#usage').textContent = `Tokens: ${fmt(ev.usage.input_tokens)} input · ${fmt(ev.usage.cache_read_input_tokens)} cached · ${fmt(ev.usage.cache_creation_input_tokens)} cache-write · ${fmt(ev.usage.output_tokens)} output · ${ev.usage.turns} calls`;
      } });
    if (!agent.lastRun || agent.lastRun.status !== 'ok') { setStatus('Claude did not produce a successful run: see the log', false); return; }
    let readme = '';
    try { readme = await readText('README.md'); } catch (e) { /* none */ }
    const res = await collect({ genText: agent.genText, run: agent.lastRun, readmeText: readme.trim() ? readme : null, agent });
    Object.assign(runCtx, { checks: res.checks, ri: res.ri });
    showResults(res);
    if (agent.summary) log('Summary: ' + agent.summary, 't');
    setStatus(agent.finished ? `Ready: ${res.files.size} files · checks and README by Claude (${model})` : 'Claude stopped before finishing: files are from its last successful run', false);
  } catch (err) {
    setStatus(err?.name === 'AbortError' || /Stopped/.test(err?.message) ? 'Stopped' : 'Something went wrong', false); log(String(err?.message || err), 'fail');
    runCtx.error = String(err?.message || err);
  } finally { busy(false); abort = null; showReport(); }
}

async function exportBundle() {
  try {
    const { engine, protocol, runTwice } = await loadAssets();
    const genText = composeGenerateR(spec, engine, { siteUrl: location.origin + location.pathname });
    const blob = await zipFiles([
      { path: 'generate.R', data: genText }, { path: 'spec.json', data: JSON.stringify(engineSpec(spec), null, 2) },
      { path: 'AGENT.md', data: protocol }, { path: 'PROMPT.md', data: exportPrompt(spec) },
      { path: 'tools/run_twice.R', data: runTwice }, { path: 'README.md', data: exportReadme() }]);
    downloadBlob(blob, `${slug(spec.title)}-export.zip`);
  } catch (err) { alertBox(String(err?.message || err)); }
}
function alertBox(msg) { $('#panel-msg').textContent = msg; }

// ---------------------------------------------------------------- boot
renderForm();
document.addEventListener('input', onInput);
document.addEventListener('click', onClick);
new ResizeObserver(drawChart).observe(chartSvg());
$('#gen-browser').addEventListener('click', runBase);
$('#gen-claude').addEventListener('click', () => { const b = $('#claude-box'); b.hidden = !b.hidden; if (!b.hidden) $('#api-key').focus(); });
$('#run-agent').addEventListener('click', runClaude);
$('#export').addEventListener('click', exportBundle);
$('#copy-prompt').addEventListener('click', async e => {
  try { await navigator.clipboard.writeText(exportPrompt(spec)); e.target.textContent = 'Prompt copied'; setTimeout(() => (e.target.textContent = 'Copy prompt'), 2000); }
  catch (err) { alertBox('Copy failed: your browser blocked clipboard access.'); }
});
$('#save-spec').addEventListener('click', () => downloadBlob(new Blob([JSON.stringify(engineSpec(spec), null, 2)], { type: 'application/json' }), `${slug(spec.title)}-spec.json`));
$('#load-spec').addEventListener('change', async e => {
  const f = e.target.files[0]; if (!f) return;
  try { spec = mergeSpec(defaultSpec(), JSON.parse(await f.text())); activePreset = null; renderForm(); alertBox(`Loaded ${f.name}`); }
  catch (err) { alertBox('That file is not a valid spec.json'); }
  e.target.value = '';
});
$('#reset').addEventListener('click', () => { spec = defaultSpec(); activePreset = null; renderForm(); });
$('#stop').addEventListener('click', () => { if (abort) abort.abort(); stopR(); setStatus('Stopped: R session restarted', false); busy(false); log('Stopped by user; R will reload on the next run.'); });
$('#dl-all').addEventListener('click', async () => {
  if (!result) return;
  const blob = await zipFiles([...result.files].map(([path, data]) => ({ path: `${result.name}/${path}`, data })));
  downloadBlob(blob, `${result.name}.zip`);
});
$('#run-files').addEventListener('click', e => {
  const a = e.target.closest('a[data-file]'); if (!a || !result) return; e.preventDefault();
  const p = a.dataset.file; downloadBlob(new Blob([result.files.get(p)]), p.split('/').pop());
});
const savedKey = store.get('crimesynth.key');
if (savedKey) { $('#api-key').value = savedKey; $('#remember-key').checked = true; }
$('#model').value = store.get('crimesynth.model') || MODELS[0];
$('#models').innerHTML = MODELS.map(m => `<option value="${m}">`).join('');
$('#app-version').textContent = APP_VERSION;
$('#jump').addEventListener('click', () => $('.panel').scrollIntoView({ block: 'start' }));
$('#jump-gen').addEventListener('click', () => $('#gen-browser').click());
}
