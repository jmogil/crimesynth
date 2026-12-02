// crimesynth: in-browser R runtime (webR). R runs as WebAssembly in a Web
// Worker inside the visitor's browser; nothing is sent to a server.
export const WEBR_VERSION = '0.6.0';
const WEBR_URL = `https://webr.r-wasm.org/v${WEBR_VERSION}/webr.mjs`;
export const WORK = '/home/web_user/work';

let webR = null;
let ready = null;
const enc = new TextEncoder(), dec = new TextDecoder();

export function rLoaded() { return !!webR; }

export async function ensureR(onStatus = () => {}) {
  if (ready) return ready;
  ready = (async () => {
    onStatus('Loading R in your browser (webR ' + WEBR_VERSION + ')…');
    const { WebR } = await import(WEBR_URL);
    webR = new WebR();
    await webR.init();
    onStatus('Installing data.table…');
    await webR.installPackages(['data.table'], { quiet: true });
    try { await webR.FS.mkdir(WORK); } catch (e) { /* exists */ }
    await webR.evalRVoid(`setwd("${WORK}")`);
    const info = await webR.evalRString(
      'paste0(R.version.string, " | data.table ", as.character(packageVersion("data.table")), " | ", R.version$platform)');
    onStatus('R ready');
    return { info, webr: WEBR_VERSION };
  })();
  try { return await ready; } catch (e) { ready = null; webR = null; throw e; }
}

// Stopping: the PostMessage channel (used on hosts without cross-origin
// isolation, e.g. a plain local server) cannot interrupt R, so we end the worker.
export function stopR() {
  try { webR && webR.close(); } catch (e) { /* ignore */ }
  webR = null; ready = null;
}

async function capture(code) {
  const shelter = await new webR.Shelter();
  try {
    const res = await shelter.captureR(code, { captureStreams: true, captureConditions: false, withAutoprint: false });
    return res.output.map(o => (o.type === 'stderr' ? o.data : o.data)).join('\n');
  } finally { await shelter.purge(); }
}

const rstr = s => JSON.stringify(String(s));
const clean = p => String(p).replace(/^\/+/, '').replace(/\.\.+/g, '.');

export async function writeText(path, text) {
  const full = `${WORK}/${clean(path)}`;
  const dir = full.slice(0, full.lastIndexOf('/'));
  if (dir !== WORK) await capture(`dir.create(${rstr(dir)}, recursive = TRUE, showWarnings = FALSE)`);
  await webR.FS.writeFile(full, enc.encode(text));
}
export async function removeFile(path) { await capture(`unlink(${rstr(clean(path))}, recursive = TRUE)`); }
export async function readBytes(path) { return await webR.FS.readFile(`${WORK}/${clean(path)}`); }
export async function readText(path) { return dec.decode(await readBytes(path)); }
export async function listFiles(dir = '.') {
  const out = await capture(`cat(list.files(${rstr(dir)}, recursive = TRUE), sep = "\\n")`);
  return out.split('\n').map(s => s.trim()).filter(Boolean);
}

// Run arbitrary R code in a scratch environment; errors are returned as text
export async function runR(code, limit = 8000) {
  await writeText('.scratch.R', code);
  const out = await capture(`local({
    .w <- character(0)
    withCallingHandlers(
      tryCatch(source(".scratch.R", local = new.env(), print.eval = TRUE, echo = FALSE),
               error = function(e) cat("ERROR:", conditionMessage(e), "\\n")),
      warning = function(w) { .w <<- c(.w, conditionMessage(w)); invokeRestart("muffleWarning") })
    if (length(.w)) cat("WARNINGS:", paste(unique(head(.w, 10)), collapse = " | "), "\\n")
  })`);
  return out.length > limit ? out.slice(0, limit) + `\n…[truncated ${out.length - limit} characters]` : out;
}

// Run generate.R twice from scratch; report output, checks and determinism
export async function runGenerator(genText, { twice = true } = {}) {
  await writeText('generate.R', genText);
  const t0 = performance.now();
  const out = await capture(`local({
    .once <- function(dir, quiet = FALSE) {
      unlink(dir, recursive = TRUE)
      Sys.setenv(CS_OUT = dir)
      e <- new.env()
      if (quiet) invisible(capture.output(sys.source("generate.R", envir = e)))
      else sys.source("generate.R", envir = e)
      f <- list.files(dir, pattern = "\\\\.csv$", full.names = TRUE, recursive = TRUE)
      tools::md5sum(f)
    }
    .w <- character(0)
    ok <- withCallingHandlers(
      tryCatch({ a <- .once("output"); TRUE },
               error = function(e) { cat("ERROR:", conditionMessage(e), "\\n"); if (!is.null(conditionCall(e))) cat("IN:", deparse(conditionCall(e))[1], "\\n"); FALSE }),
      warning = function(w) { .w <<- c(.w, conditionMessage(w)); invokeRestart("muffleWarning") },
      message = function(m) { cat("MESSAGE:", conditionMessage(m)); invokeRestart("muffleMessage") })
    if (length(.w)) cat("WARNINGS:", paste(unique(head(.w, 10)), collapse = " | "), "\\n")
    if (ok && ${twice ? 'TRUE' : 'FALSE'}) {
      b <- suppressWarnings(suppressMessages(.once("output_check", quiet = TRUE)))
      same <- identical(unname(a), unname(b)) && identical(sub("^[^/]+/", "", names(a)), sub("^[^/]+/", "", names(b)))
      cat("DETERMINISTIC:", same, "\\n")
      unlink("output_check", recursive = TRUE)
    }
    cat("STATUS:", if (ok) "OK" else "FAILED", "\\n")
  })`);
  const secs = (performance.now() - t0) / 1000;
  const status = /STATUS: OK/.test(out) ? 'ok' : 'failed';
  const det = /DETERMINISTIC: TRUE/.test(out) ? true : /DETERMINISTIC: FALSE/.test(out) ? false : null;
  let files = [];
  if (status === 'ok') files = (await listFiles('output')).map(f => 'output/' + f);
  let checksCsv = '';
  if (files.includes('output/verification.csv')) checksCsv = await readText('output/verification.csv');
  return { status, deterministic: det, stdout: out, files, checksCsv, secs };
}
