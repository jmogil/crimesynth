// crimesynth: Claude agent loop (bring your own API key).
// The browser calls the Claude Messages API directly; Claude's tool calls are
// executed here, in the visitor's browser, against the webR session.
import { runR, runGenerator, readText, writeText } from './runtime.js';

export const MODELS = ['claude-sonnet-5-5', 'claude-opus-5-5', 'claude-haiku-5-5'];
const MAX_TURNS = 30;

const TOOLS = [
  { name: 'read_file', description: 'Read a text file from the workspace, e.g. "generate.R" or "output/verification.csv". Returns numbered lines; page with start_line and max_lines (default 200). SECTION 2 of generate.R is identical to the engine source in your instructions, so you rarely need to read it.',
    input_schema: { type: 'object', properties: { path: { type: 'string' }, start_line: { type: 'integer', minimum: 1 }, max_lines: { type: 'integer', minimum: 1, maximum: 800 } }, required: ['path'] } },
  { name: 'edit_file', description: 'Replace one exact, unique snippet of text in a workspace file. Fails if old_text is absent or appears more than once. Use for SECTION 1 values and SECTION 3 functions in generate.R.',
    input_schema: { type: 'object', properties: { path: { type: 'string' }, old_text: { type: 'string' }, new_text: { type: 'string' } }, required: ['path', 'old_text', 'new_text'] } },
  { name: 'write_file', description: 'Create or overwrite a text file in the workspace (e.g. README.md). Do not use it to rewrite generate.R wholesale; use edit_file.',
    input_schema: { type: 'object', properties: { path: { type: 'string' }, content: { type: 'string' } }, required: ['path', 'content'] } },
  { name: 'run_r', description: 'Run R code in a scratch environment (webR; base R, stats and data.table available; working directory holds generate.R and output/). Printed output is returned. Use it to inspect output/flat/*.csv, output/extract/*.csv or output/truth/*.csv, or test a snippet; the dataset itself must come from run_generator.',
    input_schema: { type: 'object', properties: { code: { type: 'string' } }, required: ['code'] } },
  { name: 'run_generator', description: 'Run generate.R twice from scratch, compare file checksums, and return the console output, verification.csv and whether the runs were identical.',
    input_schema: { type: 'object', properties: {} } },
  { name: 'finish', description: 'Call once, after README.md is written and the latest run_generator succeeded and was deterministic.',
    input_schema: { type: 'object', properties: { summary: { type: 'string', description: '2-4 sentences for the user: what was built and how each requested feature was verified.' } }, required: ['summary'] } },
];

function numbered(text, start = 1, max = 200) {
  const lines = text.split('\n');
  const s = Math.max(1, start), e = Math.min(lines.length, s + max - 1);
  const body = lines.slice(s - 1, e).map((l, i) => `${String(s + i).padStart(5)}  ${l}`).join('\n');
  return `${body}\n[lines ${s}-${e} of ${lines.length}]`;
}

export function buildSystem({ protocol, engineText }) {
  return [
    { type: 'text', text: protocol },
    { type: 'text', text: `<engine_source file="SECTION 2 of generate.R">\n${engineText}\n</engine_source>`, cache_control: { type: 'ephemeral' } },
  ];
}

export function buildFirstMessage({ spec, genText }) {
  const s1 = genText.slice(genText.indexOf('## ===== SECTION 1'), genText.indexOf('## ===== SECTION 2'));
  const s3 = genText.slice(genText.indexOf('## ===== SECTION 3'));
  return `Generate the dataset for this request.

<free_text_request>
${(spec.free_text || '').trim() || '(none: honour the dials only)'}
</free_text_request>

<spec_json>
${JSON.stringify(spec, null, 2)}
</spec_json>

The workspace already contains generate.R. Its SECTION 1 and SECTIONS 3-4 currently read:

<generate_R_section_1>
${s1.trim()}
</generate_R_section_1>

<generate_R_sections_3_4>
${s3.trim()}
</generate_R_sections_3_4>

Follow the protocol: plan the features, edit generate.R, run_generator until every check passes and the run is deterministic, write README.md, then finish.`;
}

async function callClaude({ apiKey, model, baseUrl, system, messages, signal, onEvent }) {
  const body = { model, max_tokens: 16000, system, tools: TOOLS, messages };
  for (let attempt = 0; attempt < 5; attempt++) {
    const res = await fetch(`${baseUrl.replace(/\/$/, '')}/v1/messages`, {
      method: 'POST', signal,
      headers: {
        'content-type': 'application/json', 'x-api-key': apiKey, 'anthropic-version': '2023-06-01',
        'anthropic-dangerous-direct-browser-access': 'true',
      },
      body: JSON.stringify(body),
    });
    if (res.ok) return await res.json();
    let detail = '';
    try { const j = await res.json(); detail = j.error?.message || JSON.stringify(j); } catch (e) { detail = res.statusText; }
    if ([429, 500, 502, 503, 529].includes(res.status) && attempt < 4) {
      const wait = (+res.headers.get('retry-after') || 0) * 1000 || 2000 * 2 ** attempt;
      onEvent({ type: 'info', text: `API busy (${res.status}); retrying in ${Math.round(wait / 1000)} s` });
      await new Promise(r => setTimeout(r, wait));
      continue;
    }
    const msg = res.status === 401 ? 'The API key was rejected (401). Check the key and try again.'
      : res.status === 404 ? `Model or endpoint not found (404): ${detail}`
      : `API error ${res.status}: ${detail}`;
    throw new Error(msg);
  }
  throw new Error('The API stayed busy after several retries. Try again shortly.');
}

// Mark the newest user turn for prompt caching (max 4 breakpoints in total)
function withCache(messages) {
  const m = messages.map(x => ({ ...x, content: Array.isArray(x.content) ? x.content.map(c => ({ ...c })) : x.content }));
  for (const x of m) if (Array.isArray(x.content)) for (const c of x.content) delete c.cache_control;
  const last = m[m.length - 1];
  if (Array.isArray(last.content) && last.content.length) last.content[last.content.length - 1].cache_control = { type: 'ephemeral' };
  else if (typeof last.content === 'string') last.content = [{ type: 'text', text: last.content, cache_control: { type: 'ephemeral' } }];
  return m;
}

async function execTool(name, input, state) {
  switch (name) {
    case 'read_file': {
      const txt = await readText(input.path);
      return numbered(txt, input.start_line || 1, input.max_lines || 200);
    }
    case 'edit_file': {
      const txt = await readText(input.path);
      const n = txt.split(input.old_text).length - 1;
      if (n === 0) return 'ERROR: old_text not found. Read the file and copy the snippet exactly.';
      if (n > 1) return `ERROR: old_text appears ${n} times; include more surrounding text.`;
      await writeText(input.path, txt.replace(input.old_text, () => input.new_text));
      if (input.path === 'generate.R') state.genText = await readText('generate.R');
      return 'OK: edited ' + input.path;
    }
    case 'write_file': {
      if (input.path === 'generate.R') return 'ERROR: use edit_file for generate.R.';
      await writeText(input.path, input.content);
      return `OK: wrote ${input.path} (${input.content.length} characters)`;
    }
    case 'run_r': return (await runR(input.code)) || '(no output)';
    case 'run_generator': {
      state.genText = await readText('generate.R');
      const r = await runGenerator(state.genText);
      state.lastRun = r;
      const out = r.stdout.length > 6000 ? r.stdout.slice(0, 6000) + '\n…[truncated]' : r.stdout;
      return `status: ${r.status}; deterministic: ${r.deterministic}; seconds: ${r.secs.toFixed(1)}\n--- console ---\n${out}\n--- output files ---\n${r.files.join('\n')}\n--- verification.csv ---\n${r.checksCsv}`;
    }
    case 'finish': {
      let readme = '';
      try { readme = await readText('README.md'); } catch (e) { /* not written */ }
      if (readme.trim().length < 200) return 'ERROR: README.md has not been written yet (or is too short). Write the data card first.';
      if (!state.lastRun || state.lastRun.status !== 'ok') return 'ERROR: run_generator has not succeeded yet.';
      if (state.lastRun.deterministic !== true) return 'ERROR: the last run was not deterministic; fix it first.';
      state.finished = true; state.summary = input.summary;
      return 'OK';
    }
    default: return `ERROR: unknown tool ${name}`;
  }
}

export async function runAgent({ apiKey, model, baseUrl = 'https://api.anthropic.com', spec, genText, protocol, engineText, onEvent = () => {}, signal }) {
  const system = buildSystem({ protocol, engineText });
  const messages = [{ role: 'user', content: buildFirstMessage({ spec, genText }) }];
  const state = { genText, lastRun: null, finished: false, summary: '' };
  const usage = { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0, turns: 0 };
  const transcript = [];
  let nudged = false;
  for (let turn = 0; turn < MAX_TURNS; turn++) {
    if (signal?.aborted) throw new Error('Stopped');
    onEvent({ type: 'thinking', turn: turn + 1 });
    const resp = await callClaude({ apiKey, model, baseUrl, system, messages: withCache(messages), signal, onEvent });
    usage.turns++;
    for (const k of ['input_tokens', 'output_tokens', 'cache_read_input_tokens', 'cache_creation_input_tokens']) usage[k] += resp.usage?.[k] || 0;
    onEvent({ type: 'usage', usage: { ...usage } });
    messages.push({ role: 'assistant', content: resp.content });
    transcript.push({ role: 'assistant', content: resp.content, usage: resp.usage, stop_reason: resp.stop_reason });
    for (const c of resp.content) if (c.type === 'text' && c.text.trim()) onEvent({ type: 'text', text: c.text });
    const calls = resp.content.filter(c => c.type === 'tool_use');
    if (!calls.length) {
      if (state.finished) break;
      if (resp.stop_reason === 'max_tokens') {
        messages.push({ role: 'user', content: 'Your reply hit the output limit. Continue with smaller edits.' });
        continue;
      }
      if (nudged) break;
      nudged = true;
      messages.push({ role: 'user', content: 'Continue with the protocol: run_generator until it passes, write README.md, then call finish.' });
      continue;
    }
    const results = [];
    for (const call of calls) {
      onEvent({ type: 'tool', name: call.name, input: call.input });
      let out;
      try { out = await execTool(call.name, call.input || {}, state); }
      catch (e) { out = 'ERROR: ' + (e?.message || String(e)); }
      onEvent({ type: 'tool_result', name: call.name, text: out });
      results.push({ type: 'tool_result', tool_use_id: call.id, content: out, ...(String(out).startsWith('ERROR') ? { is_error: true } : {}) });
    }
    messages.push({ role: 'user', content: results });
    transcript.push({ role: 'user', content: results });
    if (state.finished) break;
  }
  return { finished: state.finished, summary: state.summary, usage, transcript, genText: state.genText, lastRun: state.lastRun, model };
}
