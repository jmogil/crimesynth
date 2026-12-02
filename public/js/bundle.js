// crimesynth: documentation, manifests, export bundles and downloads.
import { APP_VERSION, SOURCES, REGIONS, engineSpec, selectedDivisions } from './spec.js';

const CITE = { wolfgang: 'Wolfgang, Figlio & Sellin, 1972', weisburd: 'Weisburd, 2015', townsley: 'Townsley, Homel & Chaseling, 2003',
  farrell: 'Farrell & Pease, 1993', farrington: 'Farrington, 1986', mcdowall: 'McDowall, Loftin & Pate, 2012', gebru: 'Gebru et al., 2021' };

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
  incidents: 'One row per recorded incident (the core event table; every other table derives from it).',
  offenders: 'One row per offender identifier, with latent ground-truth flags.',
  victims: 'One row per victim of an offence against the person.',
  places: 'One row per place (synthetic coordinates inside the region bounding box).',
  place_year_counts: 'Place x year panel of incident counts, zeros included.',
  area_month_counts: 'Area x month panel of incident counts, zeros included.',
  areas: 'Synthetic grid areas with a disadvantage quintile.',
  policy_events: 'Ground truth: the policy or legislative events built into the series.',
  qa_truth: 'Ground truth: every injected data-quality problem and the original value.',
  id_truth: 'Ground truth: alias offender IDs and the person they belong to.',
  codebook: 'Variable definitions for every table.',
  verification: 'Checks that the data show what the specification asked for.',
};

// Datasheet-style README for runs of the base engine (no agent)
export function baseReadme({ spec, checks, runInfo, files, rows, runtimeLabel }) {
  const s = engineSpec(spec), sig = s.signals, est = selectedDivisions(s);
  const region = s.geography.region === 'custom' ? `custom box ${JSON.stringify(s.geography.bbox)}` : (REGIONS[s.geography.region]?.[0] || s.geography.region);
  const evs = sig.policy_events;
  const lines = [];
  lines.push(`# ${s.title}`, '',
    '> **Synthetic data.** Every record was simulated by a computer program. No real person, incident or address is represented, and the data must not be used to make decisions about real people or places.', '',
    '## Summary', '',
    `${fmt(rows.incidents || s.size.n_incidents)} recorded incidents, ${s.time.start_year}–${s.time.end_year}, across ${est.length} ANZSOC 2023 divisions, located in a synthetic layout of ${fmt(s.size.n_places)} places inside the ${region} bounding box. Generated with crimesynth ${APP_VERSION} (engine ${runInfo.info.engine_version || ''}) from seed ${s.seed}.`, '',
    '## Motivation', '',
    'Created with the crimesynth base engine, without free-text features, for teaching, methods development and pipeline testing where real police records cannot be shared. Documentation follows the structure of Datasheets for Datasets (Gebru et al., 2021).', '',
    '## Composition', '', '| File | Rows | Contents |', '|---|---:|---|');
  for (const f of files.filter(f => f.endsWith('.csv'))) {
    const nm = f.replace(/^output\//, '').replace(/\.csv$/, '');
    lines.push(`| ${f} | ${rows[nm] != null ? fmt(rows[nm]) : ''} | ${TABLE_NOTES[nm] || ''} |`);
  }
  lines.push('', 'Keys: `incidents.person_id` → `offenders.person_id`; `incidents.victim_id` → `victims.victim_id`; `incidents.place_id` → `places.place_id`; `area_id` links places, areas and area counts.', '',
    '## How the data were generated', '',
    `- **Offenders.** ${fmt(s.size.n_persons)} offenders with criminal careers anchored over the window. A latent chronic group (${pct(sig.offender_concentration.chronic_share)} of offenders) is calibrated to account for ${pct(sig.offender_concentration.offence_share)} of incidents with an identified offender. The default follows the Philadelphia birth cohort, in which 18% of offenders accounted for 52% of recorded offences (${CITE.wolfgang}). Onset ages peak in mid-adolescence with a long adult tail, giving an aggregate age–crime curve that rises to the late teens and then declines (${CITE.farrington}). Offence mixes are ${s.offence.specialisation} (Dirichlet around the overall mix).`,
    `- **Offences.** ANZSOC 2023 divisions with relative weights ${est.map(d => `${d.code} ${d.w}`).join(', ')} (illustrative unless you set them).${s.offence.include_unsolved ? ' Division-specific shares of incidents have no identified offender (illustrative).' : ' Every incident has an identified offender.'}`,
    `- **Time.** Daily intensity = trend (${sig.trend.annual_pct_change}% a year) × ${sig.seasonality.enabled ? `seasonal cycle (amplitude ${sig.seasonality.amplitude}, peak month ${sig.seasonality.peak_month}; seasonal cycles are common but vary by place: ${CITE.mcdowall})` : 'no seasonality'} × ${sig.weekly.enabled ? `weekend uplift of ${pct(sig.weekly.weekend_uplift)} for night-time offence types` : 'no weekly pattern'}${evs.length ? ` × ${evs.length} policy event(s): ${evs.map(e => `${e.label} (${e.date}${e.end_date ? ' to ' + e.end_date : ''}; ${e.effect}${e.level_pct ? ' ' + e.level_pct + '%' : ''}${e.slope_pct ? ', slope ' + e.slope_pct + '%/yr' : ''}; divisions ${e.divisions.length ? e.divisions.join(', ') : 'all'})`).join('; ')}` : ''}.`,
    `- **Place.** ${sig.place_concentration.enabled ? `Place risk is gamma-distributed so that about ${sig.place_concentration.top_pct_for_half}% of places hold half of expected incidents (Weisburd found 50% of crime at 2.1–6% of street segments: ${CITE.weisburd}), with a disadvantage gradient of ${sig.place_concentration.disadvantage_effect} on the log scale.` : 'Place risk is near-uniform.'} Offence types prefer plausible place types (illustrative).${sig.near_repeat.enabled ? ` ${pct(sig.near_repeat.share)} of burglaries are near repeats within ${sig.near_repeat.max_metres} m and ${sig.near_repeat.max_days} days of an earlier burglary (${CITE.townsley}); \`near_repeat_of\` records the source incident.` : ''}`,
    `- **Victims.** Relationship mixes by division and victim demographics are illustrative. Repeat victimisation level: ${sig.repeat_victimisation.level}; intimate-partner incidents reuse the same partner with probability ${sig.repeat_victimisation.ipv_same_partner} (${CITE.farrell}).`,
    s.fields.mo_text ? `- **MO text.** Template narratives by division. Mental-health indicators are driven by a latent offender trait (target mention rate ${pct(sig.mo_signals.mental_health)}), alcohol/drug mentions occur in ${pct(sig.mo_signals.alcohol_drugs)} of solved incidents${sig.mo_signals.hard_negatives ? ', and about 5% carry negated mentions as hard negatives' : ''}. Flags \`mh_flag\`, \`ad_flag\`, \`neg_flag\` and \`dv_context\` are ground truth for text classifiers.` : '- **MO text.** Not requested.',
    `- **Data quality.** Missing values ${s.data_quality.missing_pct}% (${s.data_quality.missing_mechanism}), duplicate rows ${s.data_quality.duplicate_pct}%, day/month swaps ${s.data_quality.date_error_pct}%, offender ID fragmentation ${s.data_quality.id_fragmentation_pct}%. Every injected problem is listed in qa_truth.csv.`,
    '', '## Verification', '', '| Check | Target | Observed | Tolerance | Result |', '|---|---:|---:|---:|---|');
  for (const c of checks) lines.push(`| ${c.check} | ${c.target === 'NA' ? '' : c.target} | ${c.observed} | ${c.tolerance === 'NA' ? '' : c.tolerance} | ${c.pass === 'TRUE' ? 'pass' : c.pass === 'FALSE' ? 'FAIL' : 'info'} |`);
  lines.push('', 'Tolerances widen with sampling error; “info” rows are descriptive.', '',
    '## Replication', '',
    `- Seed: ${s.seed}; engine ${runInfo.info.engine_version || ''}; ${runtimeLabel}.`,
    `- Generated by: ${runInfo.info.r_version || ''} on ${runInfo.info.platform || ''}, data.table ${runInfo.info['data.table_version'] || ''}.`,
    '- Reproduce: `Rscript generate.R` (writes ./output). `Rscript tools/run_twice.R` runs it twice and compares checksums.',
    '- Checksums (MD5) of this release are in output/run_info.txt and manifest.json. The engine fixes the RNG kinds (Mersenne-Twister, Inversion, Rejection). In testing, webR in the browser and native R on Linux produced identical files, but identical bytes across platforms and R versions are not guaranteed, because floating-point maths libraries can differ.', '',
    '## Limitations', '',
    '- Parameters marked illustrative are plausible placeholders, not estimates for any jurisdiction. Calibrate them before treating results as realistic.',
    '- Coordinates are random points in a bounding box and can fall in water or non-urban land; areas are a regular grid, not real boundaries.',
    '- Recorded-crime processes (reporting, recording practice, police activity) are not modelled separately from offending.', '',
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
