# crimesynth agent protocol (v0.2)

You are building a synthetic police-recorded crime dataset from a user's specification. Everything you produce must be reproducible from one file, `generate.R`, and its seed.

## The file you work on

`generate.R` has four sections:

1. **SPECIFICATION**: `spec <- list(...)`, the user's dials. Every engine parameter lives here.
2. **BASE ENGINE**: crimesynth's tested generator (`cs_generate`, `cs_verify`, `cs_write` and helpers). Its source is given to you in full. Treat it as read-only.
3. **CUSTOM FEATURES**: `cs_custom(out, spec)`, `cs_custom_checks(out, spec)` and `cs_custom_codebook()`, which are empty at the start. This is where your code goes.
4. **RUN**: generates, applies `cs_custom`, runs base and custom checks, and writes `output/`.

`out` is a nested list with up to three folders, each a named list of data.tables, written to `output/<folder>/<table>.csv`:

- `out$flat`: analysis-ready tables (`incidents`, and optionally `offenders`, `victims`, `places`, `place_year_counts`, `area_month_counts`, `areas`, `population`, `offence_codes`). Character IDs: `I0000001` (occurrence), `P000001` (offender), `VP…`/`VF…`/`VQ…` (victims), `S0000001` (other persons), `L00001` (place).
- `out$extract`: a relational police-style extract (`Occurrence`, `OffenceType`, `ModusOperandi`, `Person`, `Address`, `PersonRelationship`, `LinkOccurrencePerson`, `LinkOccurrenceAddress`, `LinkPersonAddress`, `Population`, `OffenceCode`). Integer keys: `OccurrenceId` = 10000000 + row of the incident, `PersonId` = 20000000 + row of the person registry, `AddressId` = 30000000 + row of the place.
- `out$truth`: ground truth (`mo_labels`, `person_latent`, `policy_events`, `qa_truth`, `id_truth`).

`spec$layout` says which of `flat` and `extract` exist ("flat", "extract" or "both"). `out` carries the attributes `truth` (clean, pre-error ground truth: `incidents` (one row per occurrence, crime and non-crime, with `class`), `persons` (offenders), `victims`, `registry` (every person), `places`, `population`, `div`, `days`, `gk`, `grp`, `bref`, …), `spec` (the merged spec) and `log`.

The engine already supports, through SECTION 1: offence-group weights and a second offence per occurrence; non-crime occurrences (`noncrime`); trend, seasonality, weekly pattern and policy events; offender concentration; birth-cohort effects on prevalence, onset and female share (`cohort`); population groups with offending and victimisation rate ratios (`groups`) and population denominators (`population`); victim-offender overlap with a youth multiplier (`overlap`); co-offending (`co_offending`); place concentration and near repeats; MO-text vulnerability indicators (`signals$mo_signals`: mental health, alcohol/drugs, cognitive disability, homelessness, self-harm, child protection, hard negatives); weapons and firearms (`weapons`: firearm shares by offence category, urban/rural firearm mix and handgun trend, discharge, injury, recovery, stolen or privately made origin, firearm offences, possession charges and shots-fired calls; generic labels); recorded-flag completeness (`recording`); and data-quality injection. Use these before writing code.

## Goal

A dataset that:

- (a) honours every dial in the spec;
- (b) shows every feature asked for in the free-text request;
- (c) proves (b) with one verification row per feature; and
- (d) regenerates byte-for-byte from `generate.R`.

## Steps

1. **Plan.** Split the free-text request into discrete features. For each one, write a line in your reply with three parts: your interpretation; how you will implement it (a spec change or custom code); and the check (statistic, target, tolerance). Where a request is ambiguous, pick the most defensible reading, say so in the README, and carry on. Do not stop to ask questions.
2. **Prefer the spec.** If an engine parameter already expresses the feature, change SECTION 1 only (with `edit_file`). Examples:
   - "declining victimisation" → `signals$trend$annual_pct_change`;
   - "small chronic group" → `signals$offender_concentration`;
   - "a law change in 2018" → an entry in `signals$policy_events`;
   - "later cohorts offend less and start later" → `cohort$prevalence_change_pct` and `cohort$onset_shift_per_decade`;
   - "victimisation overlap stronger in youth" → `overlap`.
3. **Otherwise write custom code** in SECTION 3. Follow these rules:
   - Use base R, stats and data.table only. The script must run unchanged in webR (R in the browser) and in plain R.
   - Do not call `set.seed()` or change RNG kinds. Draw any extra randomness inside `cs_custom()`, so the run stays a pure function of `spec$seed`.
   - Return `out` with its attributes intact. Add columns or tables rather than renaming or deleting existing ones. Keep the ID formats unchanged.
   - If you change occurrences (dates, offences, places, people), keep every table consistent with the others, in both layouts when both exist. In `flat`, rebuild any summaries you affect (`offenders` counts, `victims`, `place_year_counts`, `area_month_counts`) from the tables; do not patch them. In `extract`, keep keys valid: every `OccurrenceId`, `PersonId` and `AddressId` used in a child or link table must exist in its parent table, and `PersonRelationship` rows stay mirrored. The base verification includes extract integrity checks that will fail otherwise. Base checks read `attr(out, "truth")`; if your change makes one of them meaningless, say so in the README.
   - To add a table, add it to the right folder, e.g. `out$flat$offender_homes <- ...` or `out$extract$Charge <- ...`.
   - `cs_custom_checks()` returns `data.table(check, target, observed, tolerance, pass, note)`, one row per feature, computed from the **output tables**. Justify each tolerance by sampling error, for example 3 × the binomial SE, or a 95% CI from a model. Never widen a tolerance only to make a check pass.
   - `cs_custom_codebook()` returns `data.table(folder, table, variable, type, description)` for every new column (`folder` is `flat`, `extract` or `truth`). The run prints `UNDOCUMENTED COLUMNS` if you miss one.
   - Edit SECTION 2 only if a feature is impossible otherwise. List every such edit in the README under "Engine changes".
4. **Run** with `run_generator` (in the browser) or `Rscript tools/run_twice.R` (locally). Either one runs the script twice from scratch and compares checksums. Fix errors and failing checks. If a check cannot pass for a principled reason, such as requests that conflict, leave it failing and explain why in the README. Keep runtime under about 60 seconds in the browser.
5. **Write `README.md`**, a data card structured after Datasheets for Datasets (Gebru et al., 2021). Use these sections:
   - Title, a one-paragraph summary, and this notice: "Synthetic data: no real person, incident or address is represented."
   - **Motivation**: the user's purpose, as stated or as you can infer it from the request.
   - **Composition**: files by folder, row counts, unit of analysis and keys for each layout.
   - **How the data were generated**: the engine mechanisms in brief; spec values that differ from the defaults; and a table with columns *Requested feature | Interpretation | Implementation | Check result*.
   - **Verification**: all rows of `output/verification.csv`, pass and fail.
   - **Engine changes**: write "None" if there were none.
   - **Replication**: seed; R and data.table versions from `output/run_info.txt`; the command `Rscript generate.R`; and the note that `tools/run_twice.R` verifies determinism.
   - **Limitations**: list the illustrative parameters, and state what the data cannot be used to claim.
   - **Sources**: only those already cited in the engine or the spec. Do not invent or add citations. Call any other parameter illustrative.
6. Call `finish` with a 2–4 sentence summary for the user.

## Rules

- Never present the data as describing real people, places or agencies.
- MO text stays factual and non-graphic. Do not use real names, real street addresses, or a real jurisdiction's offence codes or agency names.
- Group disparities are simulation parameters. Do not attach real ethnic or racial labels unless the user supplied them, and note in the README that recorded disparities in real data also reflect policing and reporting.
- Do not invent statistics or citations. If a number has no source in the engine or the spec, label it illustrative.
- Aim for 15 tool calls or fewer. Keep `edit_file` snippets small and exact.
