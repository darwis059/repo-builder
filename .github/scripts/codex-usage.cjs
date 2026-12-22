const { createReadStream } = require('node:fs');
const { appendFile, readdir } = require('node:fs/promises');
const { basename, join } = require('node:path');
const { createInterface } = require('node:readline');

const metrics = [
  ['total_tokens', 'Total tokens'],
  ['input_tokens', 'Input tokens'],
  ['cached_input_tokens', 'Cached input tokens (included in input)'],
  ['cache_write_input_tokens', 'Cache-write input tokens (included in input)'],
  ['output_tokens', 'Output tokens'],
  ['reasoning_output_tokens', 'Reasoning tokens (included in output)'],
];

async function latestUsage(file) {
  const lines = createInterface({ input: createReadStream(file), crlfDelay: Infinity });
  let latest;
  for await (const line of lines) {
    if (!line.includes('"token_count"')) continue;
    let event;
    try {
      event = JSON.parse(line);
    } catch {
      // A stopped Codex process can leave a partial final record.
      continue;
    }
    if (event?.type !== 'event_msg' || event.payload?.type !== 'token_count') continue;
    const usage = event.payload.info?.total_token_usage;
    if (Number.isSafeInteger(usage?.total_tokens) && usage.total_tokens >= 0) latest = usage;
  }
  return latest;
}

async function summarize() {
  const sessions = join(process.env.CODEX_USAGE_HOME, 'sessions');
  const files = await readdir(sessions, { recursive: true }).catch((error) => {
    if (error.code === 'ENOENT') return [];
    throw error;
  });
  const totals = {};
  let recorded = 0;
  for (const file of files) {
    if (!/^rollout-.*\.jsonl$/.test(basename(file))) continue;
    const usage = await latestUsage(join(sessions, file));
    if (!usage) continue;
    recorded++;
    for (const [field] of metrics) {
      const count = usage[field];
      if (Number.isSafeInteger(count) && count >= 0) totals[field] = (totals[field] ?? 0) + count;
    }
  }

  const rows = [
    '## Codex usage',
    '',
    '- Model: ' + process.env.CODEX_BUILD_MODEL,
    '- Codex step: ' + process.env.CODEX_STEP_OUTCOME,
    '',
  ];
  if (recorded) {
    rows.push('| Metric | Tokens |', '| --- | ---: |');
    for (const [field, label] of metrics) {
      if (totals[field] !== undefined) rows.push('| ' + label + ' | ' + totals[field].toLocaleString('en-US') + ' |');
    }
  } else {
    rows.push('Codex did not record token usage for this run.');
  }
  await appendFile(process.env.GITHUB_STEP_SUMMARY, rows.join('\n') + '\n\n');
}

summarize().catch(() => {
  console.error('Could not write the Codex usage summary.');
  process.exitCode = 1;
});
