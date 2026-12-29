const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const SCRIPT = path.join(__dirname, '..', 'scripts', 'check-secrets.js');
// Put together here, so that this file does not contain a match itself.
const FAKE_TOKEN = `ghp_${'a1B2'.repeat(9)}`;

// A git hook sets GIT_DIR and others. They must not reach the test repository.
const env = Object.fromEntries(Object.entries(process.env).filter(([key]) => !key.startsWith('GIT_')));

function createFolder(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gcpos-scan-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const git = (...args) => {
    const result = spawnSync('git', [
      '-C', root, '-c', 'user.name=Test', '-c', 'user.email=test@example.com',
      '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', '-c', 'core.hooksPath=none', ...args,
    ], { env });
    assert.equal(result.status, 0, String(result.stderr));
  };
  return {
    git,
    write: (name, content) => fs.writeFileSync(path.join(root, name), content),
    scan: (...options) => {
      const { status, stdout, stderr } = spawnSync(process.execPath, [SCRIPT, ...options, root], { env });
      return { status, output: `${stdout}${stderr}` };
    },
  };
}

test('secret scan: the staged content counts, not the file on disk', (t) => {
  const { git, write, scan } = createFolder(t);
  git('init', '-q');
  write('notes.txt', `line one\n${FAKE_TOKEN}\n`);
  git('add', '.');
  write('notes.txt', 'cleaned up, but not staged\n');
  const staged = scan('--staged');
  assert.equal(staged.status, 1);
  assert.match(staged.output, /notes\.txt:2: GitHub token/);
  assert.ok(!staged.output.includes(FAKE_TOKEN), 'the value is not printed');
  assert.equal(scan().status, 0);

  git('add', '.');
  write('notes.txt', FAKE_TOKEN);
  assert.equal(scan('--staged').status, 0);
  assert.equal(scan().status, 1);
});

test('secret scan: forbidden names, and text in UTF-16', (t) => {
  const { git, write, scan } = createFolder(t);
  git('init', '-q');
  write('.env', 'A=1\n');
  write('.env.example', 'A=1\n');
  write('shop.db', Buffer.from([0, 1, 2]));
  write('windows.txt', Buffer.from(`\ufeff${FAKE_TOKEN}`, 'utf16le'));
  git('add', '-f', '.');
  const { status, output } = scan('--staged');
  assert.equal(status, 1);
  assert.match(output, /Found 3 possible/);
  for (const name of [/\.env: /, /shop\.db: /, /windows\.txt:1: /]) assert.match(output, name);
});

test('secret scan: history keeps what a later commit removed', (t) => {
  const { git, write, scan } = createFolder(t);
  git('init', '-q');
  write('notes.txt', FAKE_TOKEN);
  git('add', '.');
  git('commit', '-q', '-m', 'one');
  write('notes.txt', 'clean\n');
  git('commit', '-q', '-a', '-m', 'two');
  assert.equal(scan('--staged').status, 0);
  assert.equal(scan('--history').status, 1);
});

test('secret scan: a check that cannot run is a failure', (t) => {
  const { write, scan } = createFolder(t);
  write('notes.txt', 'no repository here\n');
  assert.equal(scan().status, 0);
  assert.equal(scan('--staged').status, 2);
  assert.equal(scan('--stagedd').status, 2);
});
