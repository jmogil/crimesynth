<p align="center"><img src="assets/banner-hotspots.svg" alt="crimesynth: synthetic police-recorded crime data" width="100%"></p>

# crimesynth

**crimesynth generates synthetic police-recorded crime datasets.** You set dials for the kind of data you want and describe anything else in plain words. You get back a documented, reproducible dataset: CSV tables, a codebook, verification checks, a data card, and the R script that recreates every byte.

It runs as a static website on Cloudflare (any static host works). The R code runs inside the visitor's browser with [webR](https://docs.r-wasm.org/webr/latest/), so the site needs no server.

**Live site: https://crimesynth.synthdata.workers.dev/**

## Quick start

Nine one-click starting points, each of which can be generated as it is or loaded into the dials for adjustment:

| Quick start | What you get |
|---|---|
| Basic incident table | One CSV, one row per crime, 5,000 rows |
| Police records extract | Relational tables in the shape of a police records system (below), with non-crime occurrences |
| Offender careers & cohorts | 25 years; later birth cohorts offend less, start later and include more women |
| Group disparities | Three population groups with different recorded offending and victimisation rates, plus denominators |
| MO text & vulnerabilities | Labelled narratives: mental health, alcohol/drugs, cognitive disability, homelessness, self-harm risk, child protection, negated mentions |
| Firearm violence (North America) | US-like gun involvement: gun types, shots fired, injuries, recovered and stolen guns, firearm offences, shots-fired calls (switch to Canada-like in the dials) |
| Place & hot spots | Concentration at few places, a disadvantage gradient, near-repeat burglary, count panels |
| Policy evaluation (ITS) | A reform and a temporary shock on a declining trend |
| Messy data for teaching | Missing values, duplicates, date swaps and split IDs, each logged with its true value |

## Three ways to generate

| Mode | What it does | Needs |
|---|---|---|
| **Generate in browser** | Builds `generate.R` (your spec + the base engine), runs it twice in webR, checks the output against the spec, and writes a data card. | Nothing: free, no account |
| **Generate with Claude** | Same as above, plus Claude implements your free-text features in the script's custom section and adds a verification check for each one. Claude's tool calls run against webR in your browser. | The visitor's own Anthropic API key |
| **Export for Claude** | A zip with `generate.R`, `spec.json`, `AGENT.md`, a prompt, and `tools/run_twice.R`, for Claude Code or the Claude app. | A Claude account (no API key) |

## Output

Every dataset contains `generate.R`, `spec.json`, `README.md` (the data card), `manifest.json`, `tools/run_twice.R`, `agent_log.json` (Claude runs only) and an `output/` folder:

- `output/flat/`: **analysis-ready tables**: `incidents` (one row per occurrence), `offenders`, `victims`, `places`, `place_year_counts`, `area_month_counts`, `areas`, `population` (denominators) and `offence_codes`.
- `output/extract/`: **a relational police-style extract**, structured like a police records warehouse:
  - `Occurrence`: start, end and reported date-times; type; Yes-or-blank flags for alcohol, drugs, firearm and DV; licensed premises; scene keyword; outcome.
  - `OffenceType`: one row per offence × offender, with clearance status and action taken (caution, notice to appear, arrest, diversion and so on).
  - `ModusOperandi`: narrative text and location type.
  - `Weapon`: one row per occurrence with a weapon, giving weapon type and, for firearms, modification, discharge, gunshot injury, recovery and origin.
  - `Person`: birth month and year, gender, population group.
  - `Address`: synthetic coordinates, suburb, district and region.
  - `PersonRelationship`: partners, ex-partners, family, associates and acquaintances; mirrored rows with effective dates.
  - Link tables: `LinkOccurrencePerson`, `LinkOccurrenceAddress` and `LinkPersonAddress` (residential history).
  - Lookups: `Population` and `OffenceCode`.

  Integer keys join all of these tables.
- `output/truth/`: what an analyst would not normally see: latent offender types and vulnerability indicators (`person_latent`), labels for every narrative (`mo_labels`), policy events, and the true value behind every injected error (`qa_truth`, `id_truth`).
- `output/codebook.csv` (every column of every table), `output/verification.csv`, `output/run_info.txt` (versions and MD5 checksums).

Both layouts describe the same simulated events, and you can ask for either or both. Everything is generic: offence codes and descriptions are crimesynth's own, aligned at division level with ANZSOC 2023 and mapped approximately to ICCS sections for international use. Suburb, district and region names are synthetic, and coordinates default to a synthetic box at 0°N 0°E (city bounding boxes are optional).

## Dials

- **Output format and tables**: analysis-ready, relational extract or both; which analysis-ready tables to write.
- **Fields** (analysis-ready incidents):
  - offence type
  - time of day
  - outcome
  - offender and victim demographics
  - victim–offender relationship
  - location
  - police MO text with ground-truth labels
- **Offences**:
  - 17 offence groups with relative weights
  - offender specialisation
  - share of occurrences with a second offence
  - crimes with no offender identified
- **Non-crime occurrences**: calls for service, lost and found property, traffic crashes, concern for welfare, mental health incidents, missing persons, domestic disturbances with no offence, move-on directions, referrals and warrants. Subject persons are included where relevant. You set the share of all occurrences and its own trend.
- **Trend, season and policy events**: long-term trend, seasonality, weekend pattern, and policy/legislation events (level and/or slope changes, temporary or permanent, with phase-in, for chosen offence groups).
- **Cohorts and longitudinal trends**: change in offending per later birth year; shift in age of onset per decade of birth; change in the female share of offenders per decade of birth.
- **Offenders and victims**: chronic group, male share, minimum age, repeat victimisation (including repeat intimate-partner incidents), and co-offending with a youth multiplier.
- **Victim–offender overlap**: some victims of non-family person offences are drawn from the offender pool at a similar age, with a multiplier for youth.
- **Population groups and disparities**: up to six groups you label, with population shares and recorded offending and victimisation rate ratios. Population denominators are included.
- **Weapons and firearms**: a weapon for every offence against the person, and firearm offences. Settings fill the dials: low firearm prevalence (illustrative), Canada-like or US-like; every dial can then be changed.
  - Firearm share for homicide, robbery, serious assault and other person offences.
  - Firearm type mix (handgun, rifle, shotgun, other or unknown) for urban and rural areas, with a trend in the handgun share.
  - Fully automatic or sawn-off firearms.
  - Discharge and gunshot injury.
  - Recovery by police, and origin for recovered guns: stolen, privately made, other.
  - Firearm offences (possession, carrying, prohibited person, unsafe storage, trafficking, reckless discharge) and possession charges added to gun violence.
  - Shots-fired calls among non-crime occurrences.

  Robbery is classed as armed or unarmed according to the weapon. Weapon categories are generic, not any national coding scheme.
- **Place**: coordinates box, area grid with urban, suburban and rural rings, place concentration, disadvantage gradient, near-repeat burglary.
- **MO text and vulnerabilities**: person-level indicators for mental health, cognitive disability, homelessness, self-harm risk and child-protection history (youth). Alcohol/drug mentions, negated mentions, and the completeness of recorded occurrence flags are also set here.
- **Data-quality problems**: missing values (MCAR or MAR), duplicate rows, day/month swaps and person-ID fragmentation. Every injected problem is logged with its true value.
- **Size**: crimes, offenders, places, years, seed.
- **Free text**: anything else. Claude turns each feature into a spec change or custom code, plus a check.

### Where the defaults come from

Some defaults reproduce published regularities, and the interface shows the basis beside each dial:

- **Chronic group default**: 18% of offenders account for 52% of recorded offences. In the 1945 Philadelphia birth cohort, 6% of the sample (18% of offenders) were responsible for 52% of recorded juvenile offences (Wolfgang, Figlio & Sellin, 1972).
- **Place-concentration default**: about 4% of places hold half of all crimes. Weisburd (2015, *Criminology* 53(2)) found 50% of crime at 2.1–6% of street segments across eight cities.
- **Near-repeat burglary**: Townsley, Homel & Chaseling (2003, *British Journal of Criminology* 43(3)) found near repeats in Brisbane police data. The 14-day/400 m window is illustrative.
- **Age–crime curve shape**: the aggregate curve rises to a peak in the teens and then declines (Farrington, 1986, *Crime and Justice* 7).
- **Seasonality**: all major crime rates show seasonal cycles, but the cycles vary by place (McDowall, Loftin & Pate, 2012, *Journal of Quantitative Criminology* 28(3)). The amplitude and peak month are yours to set.
- **Cohort dials** (off by default):
  - Fewer adolescent onsets as a route to the crime drop: Farrell, Laycock & Tilley (2015, *Crime Science* 4:16).
  - Falling youth and rising adult convicted offending in Scotland, relatively more for women: Matthews & Minton (2018, *European Journal of Criminology* 15(3)).
  - A narrowing gender gap in US violent offending: Lauritsen, Heimer & Lynch (2009, *Criminology* 47(2)), contested by Schwartz et al. (2009) in the same issue.
  - Age, period and cohort effects are not jointly identified (Fosse & Winship, 2019, *Annual Review of Sociology* 45). The cohort dials therefore change who offends within each calendar year and leave the period trend as set.
- **Victim–offender overlap**: Jennings, Piquero & Reingle (2012, *Aggression and Violent Behavior* 17(1)) reviewed 37 studies; Lauritsen, Sampson & Laub (1991, *Criminology* 29(2)) linked delinquency to adolescent victimisation risk. The youth multiplier is illustrative.
- **Co-offending**: concentrated among young offenders (Reiss, 1988, *Crime and Justice* 10). Rates are illustrative.
- **Firearms, US-like setting**: FBI, *Crime in the United States, 2019*. Firearms were used in 73.7% of murders, 36.4% of robberies and 27.6% of aggravated assaults. Handguns were 62.1% of firearms used in murders. Expanded Homicide Data Table 8 gives the rifle and shotgun counts, and the non-firearm homicide weapon mix.
  - The aggravated-assault weapon mix without a firearm follows *Crime in the United States, 2018*.
  - These US proportions set the non-firearm weapon mix in every setting.
- **Firearms, Canada-like setting**: Perreault (2026), *Firearms and violent crime in Canada, 2024* (Statistics Canada Juristat). Firearms were involved in 38% of homicides. Handguns were 59% of firearm-related violent crime in the provincial urban south and about 16% in the provincial rural north, where rifles or shotguns were 33%. Fully automatic or sawed-off firearms were about 5%, and discharge with intent was 19%. Among illegally owned homicide firearms with a known origin, 32% were stolen from a legal owner.
  - Robbery and assault firearm shares, recovery rates, privately made guns and shots-fired calls are illustrative in every setting.
- **Group disparities**: rate ratios are simulation parameters. The interface notes that recorded disparities in real data also reflect policing practices (Beckett, Nyrop & Pfingst, 2006, *Criminology* 44(1)).
- **Offence classification**:
  - ABS, ANZSOC 2023 (17 divisions). Traffic placements follow the 2023 revision: drink/drug driving and unsafe driving are in Division 13; driving causing serious injury is in Division 04.
  - UNODC (2015), ICCS v1.0 (11 sections). The crimesynth concordance to ICCS is approximate.
- **Data card structure**: Datasheets for Datasets (Gebru et al., 2021, *Communications of the ACM* 64(12)).

All other parameters are **illustrative** placeholders and are labelled as such in the interface and the data card. These include:

- offence mix, unsolved shares, relationship mixes, victim demographics, time-of-day profiles and the male share;
- non-crime mix, reporting delays, clearance and action categories;
- vulnerability mention rates and flag completeness;
- weapon details not covered by the firearm sources above.

Calibrate them before treating results as realistic for a jurisdiction.

## Verification and replication

- Each run executes `generate.R` twice from scratch and compares MD5 checksums.
- `cs_verify()` checks that the data show what was asked for. Tolerances scale with sampling error, and MO-signal rates use an effective sample size because mentions cluster within offenders. The checks cover:
  - crime and non-crime counts;
  - chronic share and place concentration;
  - trend, and a cosinor seasonal peak and amplitude;
  - each policy event's 12-month post/pre ratio against the ratio implied by the intensity function;
  - victim–offender overlap and co-offending, separately for youth and adults;
  - second-offence share;
  - group offending and victimisation rate ratios per head of population;
  - the cohort prevalence slope (a Poisson model within calendar-year strata), the onset shift and the female-share slope;
  - every vulnerability mention rate;
  - firearm shares by offence category, handgun shares in urban and rural areas, discharge, recovery, stolen and privately made origin, firearm offences, possession charges and shots-fired calls;
  - for the extract: foreign keys, primary keys, mirrored relationships and an offence row for every occurrence.
- Engine test suite: 14 specifications × 3 seeds (42 runs), covering the features behind every quick start plus edge cases. Run it from the repository root with `Rscript tests/test_engine.R`; CI runs it on every engine change. In development, a 90-run seed sweep is also used to measure false failures, and the interface's predicted tables and columns are compared with the engine's output for every quick start.
- **Cross-platform check.** In testing, the same `generate.R` (v0.3, relational extract) produced byte-identical CSVs in webR in Chrome (R 4.6.0, wasm32, data.table 1.18.6.1) and in native R 4.3.3 on x86_64 Linux (data.table 1.14.10). The engine fixes the RNG kinds, which made this possible. Identical bytes across every platform and version are still not guaranteed, because floating-point maths libraries can differ. Treat `run_info.txt` as the record of what produced a release.

Replicate any dataset with:

```sh
Rscript generate.R            # writes ./output
Rscript tools/run_twice.R     # runs twice, compares checksums
```

## Deployment

The live site is served by Cloudflare Workers (static assets) from the `public/` folder of this repository. Only `public/` is published; tests, schema, examples and CI stay in the repository. `public/_headers` sets COOP/COEP, so the site is cross-origin isolated and webR uses its faster, interruptible SharedArrayBuffer channel. This was checked on the live site in Chrome: `crossOriginIsolated` is true, and fonts, the CDN script and webR all load.

To deploy your own copy, point any static host at `public/`. No build step is needed. On Cloudflare Pages, use build command `exit 0` and build output directory `public`.

**Local development**

```sh
cd public && python3 -m http.server 8000   # then open http://localhost:8000
```

ES modules need an HTTP server; opening `index.html` as a file will not work. A plain local server does not send the `_headers`, so webR falls back to its PostMessage channel, which works but cannot be interrupted. The Stop button restarts R instead.

## Privacy and the API key

- There is no backend, no analytics and no account.
- The dials are kept in the visitor's `localStorage`.
- An API key typed into the page is sent only to the API base URL shown under *Advanced* (by default `https://api.anthropic.com`). It is sent with the `anthropic-dangerous-direct-browser-access` header, which the Claude API requires for browser calls.
- The key is stored only if the visitor ticks *Remember*.
- Any key typed into a web page is visible to browser extensions and dev tools. Visitors should use a dedicated key they can revoke.

## Repository layout

```
public/                        the deployed site
  index.html, css/app.css      page (no build step)
  js/spec.js                   spec model, R serialiser, preview intensity, schema, warnings
  js/runtime.js                webR: load, file system, run generate.R twice
  js/agent.js                  Claude tool loop (read/edit/write file, run_r, run_generator, finish)
  js/bundle.js                 data card, manifest, export bundle
  generator/engine.R           base engine (R + data.table only)
  AGENT.md                     agent protocol (system prompt for the web agent; guide for Claude Code)
  tools/run_twice.R            reproducibility check
  _headers                     Cloudflare Pages headers (cross-origin isolation)
CLAUDE.md                      orientation for Claude Code working in this repo
schema/spec.schema.json        JSON Schema for spec.json
examples/*.json                the quick-start specifications (load them with "Load spec.json")
tests/test_engine.R            engine regression tests (CI: .github/workflows/test-engine.yml)
.github/ISSUE_TEMPLATE/        issue forms (problem with a run; feature request)
```

## Feedback and issues

Found a bug, or want crimesynth to simulate something it cannot yet? [Open an issue](https://github.com/jmogil/crimesynth/issues/new/choose). There are two forms: one for a problem with a run or the site, and one for a feature or data-pattern request. For a problem with a dataset, attach its `spec.json` and `output/run_info.txt`, which are enough to reproduce the run. After each run, the site's **Report a problem with this run** link opens the form with the versions, seed and any failed checks already filled in. Nothing is sent until you submit the form on GitHub.

## Licence

Code: MIT (see `LICENSE`). Documentation and generated data cards: CC BY 4.0.

All data produced by crimesynth are synthetic and describe no real person, incident or place.
