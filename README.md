# crimesynth

**crimesynth generates synthetic police-recorded crime datasets.** You set dials for the kind of data you want and describe anything else in plain words. You get back a documented, reproducible dataset: CSV tables, a codebook, verification checks, a data card, and the R script that recreates every byte.

It runs as a static website on Cloudflare Pages (any static host works). The R code runs inside the visitor's browser with [webR](https://docs.r-wasm.org/webr/latest/), so the site needs no server.

## Three ways to generate

| Mode | What it does | Needs |
|---|---|---|
| **Generate in browser** | Builds `generate.R` (your spec + the base engine), runs it twice in webR, checks the output against the spec, and writes a data card. | Nothing: free, no account |
| **Generate with Claude** | Same as above, plus Claude implements your free-text features in the script's custom section and adds a verification check for each one. Claude's tool calls run against webR in your browser. | The visitor's own Anthropic API key |
| **Export for Claude** | A zip with `generate.R`, `spec.json`, `AGENT.md`, a prompt, and `tools/run_twice.R`, for Claude Code or the Claude app. | A Claude account (no API key) |

Every dataset contains:

- `generate.R`
- `spec.json`
- `output/*.csv`
- `output/codebook.csv`
- `output/verification.csv`
- `output/run_info.txt` (versions and MD5 checksums)
- `README.md` (the data card)
- `manifest.json`
- `tools/run_twice.R`
- `agent_log.json` (Claude runs only)

## Dials

- **Record types**: incidents (always), offenders, victims, places & areas. Place & area tables give latitude/longitude, place × year counts and area × month counts.
- **Fields**:
  - offence type (ANZSOC 2023 divisions)
  - time of day
  - outcome
  - offender and victim demographics
  - victim–offender relationship
  - location
  - police MO text with ground-truth labels for mental-health, alcohol/drug and domestic context, plus negated "hard negative" mentions
- **Signals**:
  - long-term trend
  - seasonality
  - weekend pattern
  - policy/legislation events (level and/or slope changes, temporary or permanent, with phase-in, for chosen divisions)
  - offender concentration (a chronic group)
  - place concentration and a disadvantage gradient
  - repeat victimisation, including repeat intimate-partner incidents
  - near-repeat burglary
- **Data-quality problems**: missing values (MCAR or MAR), duplicate rows, day/month swaps and offender-ID fragmentation. Every injected problem is logged with its true value in `qa_truth.csv` / `id_truth.csv`.
- **Size**: incidents, offenders, places, years, seed.
- **Free text**: anything else. Claude turns each feature into a spec change or custom code, plus a check.

### Where the defaults come from

Some defaults reproduce published regularities. The engine cites the source wherever it uses one:

- **Chronic group default**: 18% of offenders account for 52% of recorded offences. In the 1945 Philadelphia birth cohort, 6% of the sample (18% of offenders) were responsible for 52% of recorded juvenile offences (Wolfgang, Figlio & Sellin, 1972).
- **Place-concentration default**: about 4% of places hold half of all incidents. Weisburd (2015, *Criminology* 53(2)) found 50% of crime at 2.1–6% of street segments across eight cities.
- **Near-repeat burglary**: Townsley, Homel & Chaseling (2003, *British Journal of Criminology* 43(3)) found near repeats in Brisbane police data. The 14-day/400 m window is illustrative.
- **Age–crime curve shape**: the aggregate curve rises to a peak in the teens and then declines (Farrington, 1986, *Crime and Justice* 7).
- **Seasonality**: all major crime rates show seasonal cycles, but the cycles vary by place (McDowall, Loftin & Pate, 2012, *Journal of Quantitative Criminology* 28(3)). The amplitude and peak month are yours to set.
- **Offence classification**: ABS, ANZSOC 2023 (17 divisions).
- **Data card structure**: Datasheets for Datasets (Gebru et al., 2021, *Communications of the ACM* 64(12)).

All other parameters are **illustrative** placeholders and are labelled as such in the interface and the data card. These include the offence mix, unsolved shares, relationship mixes, victim demographics, time-of-day profiles and the male share. Calibrate them before treating results as realistic for a jurisdiction.

## Verification and replication

- Each run executes `generate.R` twice from scratch and compares MD5 checksums.
- `cs_verify()` checks that the data show what was asked for: chronic share, place concentration, trend, a cosinor seasonal peak and amplitude, each policy event's 12-month post/pre ratio against the ratio implied by the intensity function, and MO-signal rates. Tolerances scale with sampling error. MO-signal rates use an effective sample size, because mentions cluster within offenders.
- Engine test suite: 21 specification × seed combinations, plus a 30-seed sweep in development (0 false failures in 240 checks). Run it from the repository root with `Rscript tests/test_engine.R`; CI runs it on every engine change.
- **Cross-platform check.** In testing, the same `generate.R` produced byte-identical CSVs in webR 0.6.0 in Chrome (R 4.6.0, wasm32, data.table 1.18.6.1) and in native R 4.3.3 on x86_64 Linux (data.table 1.14.10). The engine fixes the RNG kinds, which made this possible. Identical bytes across every platform and version are still not guaranteed, because floating-point maths libraries can differ. Treat `run_info.txt` as the record of what produced a release.

Replicate any dataset with:

```sh
Rscript generate.R            # writes ./output
Rscript tools/run_twice.R     # runs twice, compares checksums
```

## Deploy (Cloudflare Pages)

The site is the `public/` folder. Everything else (tests, schema, examples, CI) stays in the repository but is not deployed.

1. In the Cloudflare dashboard, go to **Workers & Pages** → **Create application** → **Pages** → **Import an existing Git repository**.
2. Choose this repository and select **Begin setup**.
3. Use these settings:
   - Production branch: `main`
   - Framework preset: None
   - Build command: `exit 0`
   - Build output directory: `public`
4. Select **Save and Deploy**. Every later push to `main` redeploys automatically, and other branches get preview URLs.

`public/_headers` sets COOP/COEP, so the site is cross-origin isolated and webR uses its faster, interruptible SharedArrayBuffer channel. This was tested in Chrome: fonts, the CDN script and webR all load.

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
examples/*.json                example specifications (load them with "Load spec.json")
tests/test_engine.R            engine regression tests (CI: .github/workflows/test-engine.yml)
```

## Licence

Code: MIT (see `LICENSE`). Documentation and generated data cards: CC BY 4.0.

All data produced by crimesynth are synthetic and describe no real person, incident or place.
