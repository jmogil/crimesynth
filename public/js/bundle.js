// crimesynth: documentation, manifests, export bundles and downloads.
import { APP_VERSION, SOURCES, REGIONS, engineSpec, selectedDivisions } from './spec.js';

const CITE = { wolfgang: 'Wolfgang, Figlio & Sellin, 1972', weisburd: 'Weisburd, 2015', townsley: 'Townsley, Homel & Chaseling, 2003',
  farrell: 'Farrell & Pease, 1993', farrington: 'Farrington, 1986', mcdowall: 'McDowall, Loftin & Pate, 2012', gebru: 'Gebru et al., 2021',
  anzsoc: 'ABS, 2023', iccs: 'UNODC, 2015', chalfin: 'Chalfin, Kaplan & Cuellar, 2021', farrell15: 'Farrell, Laycock & Tilley, 2015',
  matthews: 'Matthews & Minton, 2018', lauritsen09: 'Lauritsen, Heimer & Lynch, 2009', fosse: 'Fosse & Winship, 2019',
  jennings: 'Jennings, Piquero & Reingle, 2012', lauritsen91: 'Lauritsen, Sampson & Laub, 1991', reiss: 'Reiss, 1988',
  beckett: 'Beckett, Nyrop & Pfingst, 2006', fbi2019: 'FBI, 2020', fbi2018: 'FBI, 2019', statcan2024: 'Perreault, 2026' };

export function parseCSV(text) {
  const rows = []; let row = [], f = '', q = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (q) {
      if (c === '"') { if (text[i + 1] === '"') { f += '"'; i++; } else q = false; }
      else f += c;
    } else if (c === '"') q = true;
    else if (c === ',') { row.push(f); f = ''; }
    else if (c === '\n' || c === '\r') { if (c === '\r' && text[i + 1] === '\n') i++; row.push(f); rows.push(row); row = []; f = ''; }
    else f += c;
  }
  if (f.length || row.length) { row.push(f); rows.push(row); }
  if (!rows.length) return [];
  const [h, ...rest] = rows;
  return rest.filter(r => r.length > 1 || r[0] !== '').map(r => Object.fromEntries(h.map((k, j) => [k, r[j] ?? ''])));
}

export function parseRunInfo(text) {
  const info = {}, md5 = {};
  for (const line of text.split('\n')) {
    const m = line.match(/^md5 (\S+): (\w+)/);
    if (m) { md5[m[1]] = m[2]; continue; }
    const k = line.indexOf(': ');
    if (k > 0) info[line.slice(0, k)] = line.slice(k + 2);
  }
  return { info, md5 };
}

const fmt = n => Number(n).toLocaleString('en-AU');
const pct = x => `${+(x * 100).toFixed(1)}%`;

const TABLE_NOTES = {
  'flat/incidents': 'One row per occurrence (crime and non-crime), with offender, victim, place and MO fields.',
  'flat/offenders': 'One row per offender identifier, with career summaries and a latent chronic flag.',
  'flat/victims': 'One row per victim of an offence against the person.',
  'flat/places': 'One row per place (synthetic coordinates inside the bounding box).',
  'flat/place_year_counts': 'Place x year panel of crime counts, zeros included.',
  'flat/area_month_counts': 'Area x month panel of crime and non-crime counts, zeros included.',
  'flat/areas': 'Synthetic grid areas (suburbs) with district, region and a disadvantage quintile.',
  'flat/population': 'Synthetic resident population by year, single year of age, sex (and group).',
  'flat/offence_codes': 'The generic offence and non-crime catalogue, with ANZSOC 2023 division and approximate ICCS section.',
  'extract/Occurrence': 'One row per occurrence: dates, type, recorded flags, scene, outcome.',
  'extract/OffenceType': 'One row per offence x offender within an occurrence (non-crime types included), with clearance and action.',
  'extract/ModusOperandi': 'MO narrative per occurrence (duplicates possible when duplicate injection is on).',
  'extract/Weapon': 'One row per occurrence with a weapon: type and, for firearms, modification, discharge, injury, recovery and origin.',
  'extract/Person': 'Every person involved: offenders, victims, subjects and other parties.',
  'extract/Address': 'Occurrence and residential addresses (synthetic).',
  'extract/PersonRelationship': 'Relationships between persons, mirrored (A to B and B to A).',
  'extract/LinkOccurrencePerson': 'Who was involved in each occurrence, and how.',
  'extract/LinkOccurrenceAddress': 'Where each occurrence happened.',
  'extract/LinkPersonAddress': 'Residential address history of each person.',
  'extract/Population': 'Synthetic denominators by year, age, sex (and group).',
  'extract/OffenceCode': 'Lookup for OffenceType.OffenceCode.',
  'truth/mo_labels': 'Ground truth: what each MO narrative mentions.',
  'truth/person_latent': 'Ground truth: latent offender type, onset, career length and vulnerability indicators per person.',
  'truth/policy_events': 'Ground truth: the policy or legislative events built into the series.',
  'truth/qa_truth': 'Ground truth: every injected data-quality problem and the original value.',
  'truth/id_truth': 'Ground truth: alias person IDs and the person they belong to.',
  codebook: 'Variable definitions for every table (folder, table, variable, type, description).',
  verification: 'Checks that the data show what the specification asked for.',
};

// Datasheet-style README for runs of the base engine (no agent)
export function baseReadme({ spec, checks, runInfo, files, rows, runtimeLabel }) {
  const s = engineSpec(spec), sig = s.signals, est = selectedDivisions(s);
  const region = s.geography.region === 'custom' ? `custom box ${JSON.stringify(s.geography.bbox)}` : (REGIONS[s.geography.region]?.[0] || s.geography.region);
  const evs = sig.policy_events, co = s.cohort, g = s.groups, ms = sig.mo_signals, ext = s.layout !== 'flat', flat = s.layout !== 'extract';
  const nInc = rows['flat/incidents'] ?? rows['extract/Occurrence'] ?? s.size.n_incidents;
  const lines = [];
  lines.push(`# ${s.title}`, '',
    '> **Synthetic data.** Every record was simulated by a computer program. No real person, incident or address is represented, and the data must not be used to make decisions about real people or places.', '',
    '## Summary', '',
    `${fmt(nInc)} recorded occurrences (${fmt(s.size.n_incidents)} crimes${s.noncrime.enabled ? ' plus non-crime occurrences' : ''}), ${s.time.start_year}–${s.time.end_year}, across ${est.length} offence groups aligned with the ANZSOC 2023 divisions (${CITE.anzsoc}), located at ${fmt(s.size.n_places)} synthetic places (coordinates: ${region}). Layout: ${flat && ext ? 'analysis-ready tables and a relational police-style extract' : flat ? 'analysis-ready tables' : 'relational police-style extract'}. Generated with crimesynth ${APP_VERSION} (engine ${runInfo.info.engine_version || ''}) from seed ${s.seed}.`, '',
    '## Motivation', '',
    'Created with the crimesynth base engine, without free-text features, for teaching, methods development and pipeline testing where real police records cannot be shared. Documentation follows the structure of Datasheets for Datasets (Gebru et al., 2021).', '',
    '## Composition', '', '| File | Rows | Contents |', '|---|---:|---|');
  for (const f of files.filter(f => f.endsWith('.csv'))) {
    const nm = f.replace(/^output\//, '').replace(/\.csv$/, '');
    lines.push(`| ${f} | ${rows[nm] != null ? fmt(rows[nm]) : ''} | ${TABLE_NOTES[nm] || ''} |`);
  }
  if (flat) lines.push('', 'Keys (flat/): `incidents.person_id` and `co_offender_id` → `offenders.person_id`; `incidents.victim_id` → `victims.person_id` (a victim who is also an offender keeps their offender ID); `incidents.place_id` → `places.place_id`; `area_id` links places, areas and area counts.');
  if (ext) lines.push('', 'Keys (extract/): `OccurrenceId` (10000001…), `PersonId` (20000001…) and `AddressId` (30000001…) join every table. `OffenceType.OffenderId` and `VictimId` → `Person.PersonId`. Link tables carry many-to-many joins. Recorded flags are “Yes” or blank, as in many police systems: blank means not recorded, not “No”. A missing time of day is recorded as 00:00:00.');
  if (flat && ext) lines.push('', 'The two layouts describe the same events: `truth/mo_labels` and `truth/person_latent` carry both identifiers, and row order matches (incident I0000001 = OccurrenceId 10000001).');
  lines.push('', '## How the data were generated', '',
    `- **Offenders.** ${fmt(s.size.n_persons)} offenders with criminal careers anchored over the window. A latent chronic group (${pct(sig.offender_concentration.chronic_share)} of offenders) is calibrated to account for ${pct(sig.offender_concentration.offence_share)} of crimes with an identified offender. The default follows the Philadelphia birth cohort, in which 18% of offenders accounted for 52% of recorded offences (${CITE.wolfgang}). Onset ages peak in mid-adolescence with a long adult tail, giving an aggregate age–crime curve that rises to the late teens and then declines (${CITE.farrington}). Offence mixes are ${s.offence.specialisation} (Dirichlet around the overall mix).`,
    `- **Birth cohorts.** ${(+co.prevalence_change_pct || +co.onset_shift_per_decade || +co.female_share_change_per_decade) ? `Offending changes by ${co.prevalence_change_pct}% per later birth year (selection within calendar-year strata, so the period trend is unchanged; cf. the debut crime hypothesis, ${CITE.farrell15}); onset shifts by ${co.onset_shift_per_decade} years per decade of birth (cf. ${CITE.matthews}); the female share of offenders changes by ${co.female_share_change_per_decade} percentage points per decade of birth (cf. ${CITE.lauritsen09}). Linear age, period and cohort effects are not jointly identified (${CITE.fosse}): recovering these parameters needs the same constraints used to build them.` : 'No cohort effects.'}`,
    `- **Offences.** A generic catalogue of offence codes within ${est.length} groups aligned with ANZSOC 2023 divisions, each with an approximate ICCS section (${CITE.iccs}); codes and descriptions are crimesynth's own, not any jurisdiction's legislation. Group weights ${est.map(d => `${d.code} ${d.w}`).join(', ')} (illustrative unless you set them). ${pct(s.offence.multi_offence_share)} of crimes carry a second offence (illustrative).${s.offence.include_unsolved ? ' Group-specific shares of crimes have no identified offender (illustrative).' : ' Every crime has an identified offender.'}`,
    s.noncrime.enabled ? `- **Non-crime occurrences.** ${pct(s.noncrime.share)} of all occurrences are non-crime police work (calls for service, lost and found property, traffic crashes, concern for welfare, mental health incidents, missing persons, domestic disturbances with no offence, move-on directions, referrals, warrants), trending at ${s.noncrime.annual_pct_change}% a year, with subject persons where relevant. Mix and shares are illustrative.` : '- **Non-crime occurrences.** Not included.',
    `- **Time.** Daily intensity = trend (${sig.trend.annual_pct_change}% a year) × ${sig.seasonality.enabled ? `seasonal cycle (amplitude ${sig.seasonality.amplitude}, peak month ${sig.seasonality.peak_month}; seasonal cycles are common but vary by place: ${CITE.mcdowall})` : 'no seasonality'} × ${sig.weekly.enabled ? `weekend uplift of ${pct(sig.weekly.weekend_uplift)} for night-time offence types` : 'no weekly pattern'}${evs.length ? ` × ${evs.length} policy event(s): ${evs.map(e => `${e.label} (${e.date}${e.end_date ? ' to ' + e.end_date : ''}; ${e.effect}${e.level_pct ? ' ' + e.level_pct + '%' : ''}${e.slope_pct ? ', slope ' + e.slope_pct + '%/yr' : ''}; groups ${e.divisions.length ? e.divisions.join(', ') : 'all'})`).join('; ')}` : ''}. Reporting delays and end dates are illustrative.`,
    `- **Place.** ${sig.place_concentration.enabled ? `Place risk is gamma-distributed so that about ${sig.place_concentration.top_pct_for_half}% of places hold half of expected crimes (50% of crime at 2.1–6% of street segments in eight cities: ${CITE.weisburd}), with a disadvantage gradient of ${sig.place_concentration.disadvantage_effect} on the log scale.` : 'Place risk is near-uniform.'} Offence types prefer plausible place types, and burglary and shop-theft subtypes follow the place (illustrative).${sig.near_repeat.enabled ? ` ${pct(sig.near_repeat.share)} of burglaries are near repeats within ${sig.near_repeat.max_metres} m and ${sig.near_repeat.max_days} days of an earlier burglary (${CITE.townsley})${flat ? '; `near_repeat_of` in flat/incidents records the source incident' : ''}.` : ''} Suburb, district and region names are synthetic.`,
    `- **Victims.** Relationship mixes by offence group and victim demographics are illustrative. Repeat victimisation level: ${sig.repeat_victimisation.level}; intimate-partner incidents reuse the same partner with probability ${sig.repeat_victimisation.ipv_same_partner} (${CITE.farrell}).${s.overlap.enabled ? ` Victim–offender overlap: in non-family person offences, ${pct(s.overlap.share)} of victims of adult offenders (×${s.overlap.youth_multiplier} when the offender is under ${s.overlap.youth_age}) are drawn from the offender pool at a similar age (${CITE.jennings}; ${CITE.lauritsen91}); the multiplier is illustrative.` : ''}`,
    `- **Co-offending.** ${+s.co_offending.share > 0 ? `${pct(s.co_offending.share)} of eligible crimes by adult offenders have a second, similar-aged offender (×${s.co_offending.youth_multiplier} for youth), reflecting the concentration of co-offending among young offenders (${CITE.reiss}); rates are illustrative.` : 'None.'}`,
    `- **Population groups.** ${g.enabled ? `${g.labels.map((l, i) => `${l} (${pct(g.shares[i] / g.shares.reduce((a, b) => a + b, 0))} of the population; offending RR ${g.offending_rr[i]}, victimisation RR ${g.victimisation_rr[i]})`).join('; ')}. Rate ratios are simulation parameters, not estimates. In real data, recorded disparities also reflect policing and reporting practices (${CITE.beckett}).` : 'None.'} Population denominators: ${fmt(s.population.size)} in the first year, growing ${s.population.annual_growth_pct}% a year, with a stylised age structure.`,
    `- **MO text.** Template narratives by offence and non-crime type. Person-level indicators (fixed per offender, mentioned in about half of that person's narratives; target mention rates): mental health ${pct(ms.mental_health)}, cognitive disability ${pct(ms.cognitive_disability)}, homelessness ${pct(ms.homelessness)}, self-harm risk ${pct(ms.self_harm)}, child-protection history ${pct(ms.child_protection)} of youth offenders. Alcohol/drug mentions in ${pct(ms.alcohol_drugs)} of solved crimes${ms.hard_negatives ? '; negated mentions are included as hard negatives' : ''}. All rates are illustrative. \`truth/mo_labels\` gives the labels for every narrative.`,
    s.weapons.enabled ? `- **Weapons and firearms.** Setting: ${s.weapons.setting === 'us' ? `US-like (firearm shares for homicide, robbery and aggravated assault, the national handgun and long-gun mix and the rifle share follow ${CITE.fbi2019}; other values illustrative)` : s.weapons.setting === 'canada' ? `Canada-like (firearm share of homicides, urban and rural firearm mixes, modified share, discharge share and stolen share follow ${CITE.statcan2024}; other values illustrative)` : s.weapons.setting === 'low' ? 'low firearm prevalence (illustrative)' : 'custom values'}. Firearms are involved in ${pct(s.weapons.firearm_share.homicide)} of homicides, ${pct(s.weapons.firearm_share.robbery)} of robberies, ${pct(s.weapons.firearm_share.serious_assault)} of serious assaults and ${pct(s.weapons.firearm_share.other_person)} of other person offences. Without a firearm, the weapon mix follows FBI proportions for homicide, robbery and aggravated assault (${CITE.fbi2019}; ${CITE.fbi2018}). Firearm type depends on area type (urban: ${pct(s.weapons.firearm_mix.urban.handgun)} handguns; rural: ${pct(s.weapons.firearm_mix.rural.handgun)}; suburban in between)${+s.weapons.handgun_change_pp_per_year ? `, with the handgun share changing ${s.weapons.handgun_change_pp_per_year} percentage points a year` : ''}. Robbery is armed or unarmed according to the weapon. Firearm origin (stolen, privately made, other) is recorded only for recovered guns. Firearm violence with an identified offender carries an added possession charge in ${pct(s.weapons.possession_charge)} of cases, and shots-fired calls are ${pct(s.weapons.shots_fired_share)} of non-crime occurrences. Area types are synthetic rings around the centre of the box. Weapon categories are generic, not any national coding scheme.` : '- **Weapons and firearms.** Not included.',
    ...(ext ? [`- **Recording.** Occurrence flags (alcohol, drugs, firearm, DV) are recorded “Yes” for ${pct(s.recording.flag_completeness)} of true cases and blank otherwise (illustrative). Clearance and action categories and their shares are illustrative.`] : []),
    `- **Data quality.** Missing values ${s.data_quality.missing_pct}% (${s.data_quality.missing_mechanism}), duplicate rows ${s.data_quality.duplicate_pct}%, day/month swaps ${s.data_quality.date_error_pct}%, person ID fragmentation ${s.data_quality.id_fragmentation_pct}%. Every injected problem is listed in truth/qa_truth.csv.`,
    '', '## Verification', '', '| Check | Target | Observed | Tolerance | Result |', '|---|---:|---:|---:|---|');
  for (const c of checks) lines.push(`| ${c.check} | ${c.target === 'NA' ? '' : c.target} | ${c.observed} | ${c.tolerance === 'NA' ? '' : c.tolerance} | ${c.pass === 'TRUE' ? 'pass' : c.pass === 'FALSE' ? 'FAIL' : 'info'} |`);
  lines.push('', 'Tolerances widen with sampling error; “info” rows are descriptive. Notes for each check are in output/verification.csv.', '',
    '## Replication', '',
    `- Seed: ${s.seed}; engine ${runInfo.info.engine_version || ''}; ${runtimeLabel}.`,
    `- Generated by: ${runInfo.info.r_version || ''} on ${runInfo.info.platform || ''}, data.table ${runInfo.info['data.table_version'] || ''}.`,
    '- Reproduce: `Rscript generate.R` (writes ./output). `Rscript tools/run_twice.R` runs it twice and compares checksums.',
    '- Checksums (MD5) of this release are in output/run_info.txt and manifest.json. The engine fixes the RNG kinds (Mersenne-Twister, Inversion, Rejection). In testing, webR in the browser and native R on Linux produced identical files, but identical bytes across platforms and R versions are not guaranteed, because floating-point maths libraries can differ.', '',
    '## Limitations', '',
    '- Parameters marked illustrative are plausible placeholders, not estimates for any jurisdiction. Calibrate them before treating results as realistic.',
    '- The offence and non-crime catalogues are generic. The ANZSOC alignment is at division level and the ICCS concordance is approximate (made for crimesynth, not an official correspondence).',
    '- Coordinates are random points in a bounding box and can fall in water or non-urban land; areas are a regular grid, not real boundaries.',
    '- Recorded-crime processes (reporting, recording practice, police activity) are not modelled separately from offending, so group differences in the data are differences in recorded events by construction.',
    '- Cohort, age and period effects are built in through specific mechanisms; other data-generating processes could produce the same aggregate patterns.', '',
    '## Sources', '', ...Object.values(SOURCES).map(x => `- ${x}`), '');
  return lines.join('\n');
}

export function manifest({ spec, runInfo, files, sizes, runtime, deterministic, agent }) {
  return JSON.stringify({
    generator: 'crimesynth', app_version: APP_VERSION, engine_version: runInfo.info.engine_version,
    spec_version: spec.spec_version, created_utc: new Date().toISOString(),
    runtime, r_version: runInfo.info.r_version, data_table_version: runInfo.info['data.table_version'],
    rng_kind: runInfo.info.rng_kind, deterministic_double_run: deterministic,
    files: Object.fromEntries(files.map(f => [f, { bytes: sizes[f] ?? null, md5: runInfo.md5[f.replace(/^output\//, '')] ?? null }])),
    agent: agent || null, spec: engineSpec(spec),
  }, null, 2);
}


export function exportPrompt(spec) {
  const ft = (spec.free_text || '').trim();
  return `I'm attaching a synthetic crime data generator (generate.R), its specification (spec.json) and an agent protocol (AGENT.md).

Please follow AGENT.md exactly. In short:
1. Implement the free-text features below, preferring changes to SECTION 1 (the spec) and otherwise adding code to SECTION 3 of generate.R, with one verification check per feature.
2. If you can run R, run generate.R twice and confirm identical checksums (tools/run_twice.R does this). If you cannot run R, say so clearly and give me the edited generate.R to run myself with: Rscript tools/run_twice.R
3. Write README.md as a data card (structure in AGENT.md).
4. Return the edited generate.R and README.md as files.

Free-text features:
${ft || '(none: just confirm the script runs and write the README)'}
`;
}

export function exportReadme() {
  return `# crimesynth export bundle

This bundle lets an AI agent (or you) build the dataset outside the browser.

Files
- generate.R: the generator (spec + base engine + empty custom section). \`Rscript generate.R\` writes ./output.
- spec.json: the specification, as chosen on the website.
- AGENT.md: the protocol the agent follows (also used by the website's built-in agent).
- PROMPT.md: a ready prompt.
- tools/run_twice.R: reproducibility check.

With Claude Code: unzip, open a terminal in the folder, run \`claude\`, and paste PROMPT.md. Claude Code can run R locally, so it can complete the run-twice check itself.

With Claude in the browser or app: attach generate.R, spec.json and AGENT.md, then paste PROMPT.md. If code execution with R is not available there, Claude edits the script and you run \`Rscript tools/run_twice.R\` yourself.

Requirements: R 4.1 or later with the data.table package.
`;
}

export async function zipFiles(entries) {
  // entries: [{ path, data: string | Uint8Array }]
  const zip = new window.JSZip();
  for (const e of entries) zip.file(e.path, e.data);
  return await zip.generateAsync({ type: 'blob', compression: 'DEFLATE', compressionOptions: { level: 6 } });
}

export function downloadBlob(blob, name) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = name; document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
}

export const slug = s => (String(s || 'crimesynth').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'crimesynth').slice(0, 60);
