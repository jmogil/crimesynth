# CLAUDE.md

This repository is **crimesynth**, a static website (deployed from `public/` as Cloudflare Workers static assets; any static host works) that generates synthetic police-recorded crime datasets in the browser with webR, optionally driven by Claude through the user's own API key.

## If you have been asked to generate a dataset

Follow `public/AGENT.md`. It is the same protocol the website's built-in agent uses. Work in a copy of the user's export bundle, or in a folder holding `generate.R`, `spec.json` and `tools/run_twice.R`. Check reproducibility with `Rscript tools/run_twice.R`.

## If you are developing the site

- `public/index.html`, `public/css/app.css`: the page. No build step and no framework.
- `public/js/spec.js`: the spec model and defaults, quick-start presets, sources, the JS-to-R serialiser, the preview intensity function, the predicted output schema and the warnings. `defaultSpec()` must stay in step with `cs_defaults()` in the engine, and `schema()` with the tables the engine writes (`out$flat`, `out$extract`, `out$truth`). After changing either, regenerate `examples/*.json` from `PRESETS` and check that `schema()` matches the engine's columns for every preset.
- `public/js/runtime.js`: webR loading, the file system, and running `generate.R` twice.
- `public/js/agent.js`: the Claude Messages API tool loop (read_file, edit_file, write_file, run_r, run_generator, finish).
- `public/js/bundle.js`: README, manifest and export-bundle builders.
- `public/generator/engine.R`: the base engine. Use base R, stats and data.table only, because it must run in webR. Any change to it must keep `Rscript tests/test_engine.R` passing (CI runs it). New output columns need an entry in `cs_codebook_defs()`; new checks go in `cs_verify()` with tolerances based on sampling error. Changing anything that consumes random numbers changes every dataset for a given seed, so bump `CS_ENGINE_VERSION`.
- Empirical defaults must cite a specific published source (add it to `SOURCES` in spec.js and cite it next to the parameter in the engine); anything else is labelled illustrative. Keep generated content generic: no real jurisdiction's offence codes, agency names, place names or addresses.
- `public/AGENT.md` is loaded at runtime as the agent's system prompt. Edit it with care.
- Only `public/` is deployed. Files the page fetches at runtime (`generator/engine.R`, `AGENT.md`, `tools/run_twice.R`) must stay inside it.

Never add a server component that would receive users' API keys.
