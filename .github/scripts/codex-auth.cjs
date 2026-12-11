const { createCipheriv, createDecipheriv, createHash, randomBytes } = require('node:crypto');
const { appendFileSync, mkdirSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { join } = require('node:path');
const { spawnSync } = require('node:child_process');

const original = process.env.CODEX_AUTH_JSON;
const mode = process.argv[2];

function validate(value) {
  try {
    const auth = JSON.parse(value);
    if (auth && typeof auth === 'object' && !Array.isArray(auth)) return;
  } catch {
    // JSON parse errors can include part of the input.
  }
  throw new Error('Expected a JSON object for Codex authentication.');
}

function rotationKey() {
  return createHash('sha256').update('repo-builder/codex-auth/v1\0').update(original).digest();
}

try {
  validate(original);

  if (mode === 'restore' || mode === 'seal') {
    const home = join(process.env.RUNNER_TEMP, 'repo-builder-codex');
    const file = join(home, 'auth.json');
    if (mode === 'restore') {
      mkdirSync(home, { recursive: true });
      writeFileSync(file, original, { flag: 'wx', mode: 0o600 });
    } else {
      try {
        const refreshed = readFileSync(file, 'utf8');
        validate(refreshed);
        if (refreshed !== original) {
          const iv = randomBytes(12);
          const cipher = createCipheriv('aes-256-gcm', rotationKey(), iv);
          const ciphertext = Buffer.concat([cipher.update(refreshed, 'utf8'), cipher.final()]);
          const envelope = Buffer.concat([iv, cipher.getAuthTag(), ciphertext]);
          appendFileSync(process.env.GITHUB_OUTPUT, `auth=${envelope.toString('base64')}\n`);
          console.log('Prepared refreshed Codex authentication for write-back.');
        } else {
          console.log('Codex authentication is unchanged.');
        }
      } finally {
        rmSync(file, { force: true });
      }
    }
  } else if (mode === 'save') {
    if (!process.env.GH_TOKEN) {
      throw new Error('Set CODEX_AUTH_WRITE_TOKEN with repository Secrets read/write permission.');
    }
    const envelope = Buffer.from(process.env.AUTH_ENVELOPE, 'base64');
    const decipher = createDecipheriv('aes-256-gcm', rotationKey(), envelope.subarray(0, 12));
    decipher.setAuthTag(envelope.subarray(12, 28));
    const refreshed = Buffer.concat([decipher.update(envelope.subarray(28)), decipher.final()]);
    validate(refreshed.toString('utf8'));
    const result = spawnSync('gh', [
      'secret', 'set', 'CODEX_AUTH_JSON', '--repo', process.env.GITHUB_REPOSITORY,
    ], {
      input: refreshed,
      stdio: ['pipe', 'ignore', 'ignore'],
      env: { PATH: process.env.PATH, HOME: process.env.HOME, GH_TOKEN: process.env.GH_TOKEN },
    });
    if (result.status !== 0) {
      throw new Error('gh secret set failed. Check CODEX_AUTH_WRITE_TOKEN and its repository permissions.');
    }
    console.log('Updated CODEX_AUTH_JSON.');
  } else {
    throw new Error('Unknown Codex authentication operation.');
  }
} catch (error) {
  // Only the intentional errors above are safe to print verbatim.
  const messages = [
    'Expected a JSON object for Codex authentication.',
    'Set CODEX_AUTH_WRITE_TOKEN with repository Secrets read/write permission.',
    'gh secret set failed. Check CODEX_AUTH_WRITE_TOKEN and its repository permissions.',
  ];
  console.error(messages.includes(error.message) ? error.message : 'Codex authentication operation failed.');
  process.exitCode = 1;
}
