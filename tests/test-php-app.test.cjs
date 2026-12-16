const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const path = require('node:path');
const { test } = require('node:test');

const workflow = readFileSync(path.join(__dirname, '../.github/workflows/test-php-app.yml'), 'utf8');

// Execute the actual workflow shell, not a separately maintained implementation.
function stepShell(name) {
  const step = workflow.split(`      - name: ${name}\n`)[1]?.split('\n      - name: ')[0];
  assert.ok(step, `Missing workflow step: ${name}`);
  const run = step.match(/^        run: (.+)$/m);
  assert.ok(run, `Missing run command: ${name}`);
  if (run[1] !== '|') return run[1];
  return step.slice(run.index + run[0].length + 1).replace(/^ {10}/gm, '');
}

function runShell(script, env) {
  return spawnSync('bash', ['-e', '-c', script], {
    env: { ...process.env, ...env },
    encoding: 'utf8',
  });
}

test('existing callers retain the default script and test check name', () => {
  assert.match(workflow, /      composer_script:\n(?:        .*\n)*?        default: 'test'/);
  assert.match(workflow, /    name: Run Tests \(PHP \$\{\{ matrix.php_version \}\}\)/);
  assert.match(workflow, /    environment: testing/);
  assert.match(workflow, /        default: '\["8.4"\]'/);
  assert.match(workflow, /if: inputs.github_app_id != ''/);
  assert.match(workflow, /github_token: \$\{\{ steps.app-token.outputs.token \|\| github.token \}\}/);
});

test('App credentials are optional in the reusable workflow interface', () => {
  for (const name of ['github_app_id', 'github_app_private_key']) {
    const block = workflow.match(new RegExp(`      ${name}:\\n((?:        .*\\n)+)`));
    assert.ok(block, `Missing credential: ${name}`);
    assert.match(block[1], /required: false/);
  }
});

for (const [label, appId, privateKey, expected] of [
  ['no custom credentials', '', '', 0],
  ['complete App credentials', '123', 'fixture-private-key', 0],
  ['missing private key', '123', '', 1],
  ['missing App ID', '', 'fixture-private-key', 1],
]) {
  test(`App credential validation: ${label}`, () => {
    const result = runShell(stepShell('Validate GitHub App credentials'), {
      GH_APP_ID: appId,
      GH_APP_PRIVATE_KEY: privateKey,
    });
    assert.equal(result.status, expected);
    assert.ok(!`${result.stdout}${result.stderr}`.includes('fixture-private-key'));
  });
}

test('Composer receives the script as one argument and propagates failures', () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'php-workflow-test-'));
  try {
    const composer = path.join(dir, 'composer');
    writeFileSync(composer, '#!/bin/sh\nprintf "%s\\n" "$@"\nexit "${COMPOSER_EXIT_CODE:-0}"\n');
    chmodSync(composer, 0o700);
    const script = `ci; touch ${path.join(dir, 'must-not-exist')}`;
    const env = { PATH: `${dir}${path.delimiter}${process.env.PATH}`, COMPOSER_SCRIPT: script };
    const command = stepShell('Run Composer script');
    const success = runShell(command, env);
    assert.equal(success.status, 0);
    assert.deepEqual(success.stdout.trimEnd().split('\n'), ['run-script', '--', script]);
    const failure = runShell(command, { ...env, COMPOSER_EXIT_CODE: '7' });
    assert.equal(failure.status, 7);
    assert.throws(() => readFileSync(path.join(dir, 'must-not-exist')), { code: 'ENOENT' });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
