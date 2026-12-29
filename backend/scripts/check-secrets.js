/**
 * Looks for files and text that must not be committed.
 *
 *   node check-secrets.js             files on disk, except ignored and generated ones
 *   node check-secrets.js --staged    the content in the git index: what a commit will hold
 *   node check-secrets.js --history   every file version in every commit
 *
 * Exits with 1 on a finding and with 2 if the check itself could not run.
 */
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const args = process.argv.slice(2);
const mode = args.find((arg) => arg.startsWith('--')) ?? '--files';
const ROOT = path.resolve(args.find((arg) => !arg.startsWith('--')) ?? path.join(__dirname, '..', '..'));
const SKIPPED_DIRS = new Set(['.git', 'node_modules', 'build', '.dart_tool', 'ephemeral', 'dist']);
const MAX_TEXT_BYTES = 2_000_000;

const FORBIDDEN_FILES = [
  [/(^|\/)\.env(\.(?!example$).*)?$/, 'environment file'],
  [/\.(db|sqlite3?|db-wal|db-shm|bak|dump)$/i, 'database or backup'],
  [/\.(pem|key|pfx|p12|jks|keystore)$/i, 'key file'],
  [/keys?\.private|private[-_.]?keys?\.(json|txt)$/i, 'private key file'],
  [/(^|\/)licen[cs]e(_state)?\.(txt|json|dat)$/i, 'license data file'],
];
const FORBIDDEN_TEXT = [
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----/, 'private key'],
  [/\bgh[pousr]_[A-Za-z0-9]{30,}|\bgithub_pat_[A-Za-z0-9_]{30,}/, 'GitHub token'],
  [/\bAKIA[0-9A-Z]{16}\b/, 'AWS key'],
  [/\bsk-[A-Za-z0-9_-]{24,}/, 'API key'],
  [/\$2[aby]\$\d{2}\$[./A-Za-z0-9]{53}/, 'bcrypt hash'],
  [/(?:password|passwd|secret|api_?key|token)["']?\s*[:=]\s*["'][^"'\s$]{8,}["']/i, 'hardcoded credential'],
];
// Tests use throwaway passwords for throwaway in-memory databases.
const CREDENTIAL_TEXT_ALLOWED = /(^|\/)test\//;

const git = (gitArgs, options) =>
  execFileSync('git', ['-C', ROOT, ...gitArgs], { maxBuffer: Infinity, stdio: ['pipe', 'pipe', 'pipe'], ...options });

function filesOnDisk() {
  const read = (file) => ({ file, content: fs.readFileSync(path.join(ROOT, file)) });
  try {
    const top = git(['rev-parse', '--show-toplevel']).toString().trim();
    // The real path, because Windows may hand out a shortened one such as RUNNER~1.
    if (fs.realpathSync.native(top) === fs.realpathSync.native(ROOT)) {
      return git(['ls-files', '--cached', '--others', '--exclude-standard', '-z'])
        .toString().split('\0').filter((file) => file && fs.existsSync(path.join(ROOT, file))).map(read);
    }
  } catch {
    // Not a git repository, or git is not installed.
  }
  const files = [];
  (function walk(dir) {
    for (const entry of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
      const relative = dir ? `${dir}/${entry.name}` : entry.name;
      if (entry.isDirectory() && !SKIPPED_DIRS.has(entry.name)) walk(relative);
      else if (entry.isFile()) files.push(relative);
    }
  })('');
  return files.map(read);
}

/** Adds the stored content to a list of { file, id }. One git process reads them all. */
function readObjects(entries) {
  if (entries.length === 0) return [];
  const output = git(['cat-file', '--batch'], { input: entries.map((entry) => `${entry.id}\n`).join('') });
  let position = 0;
  const objects = [];
  for (const { file, id } of entries) {
    const headerEnd = output.indexOf(10, position);
    const [, type, size] = output.toString('utf8', position, headerEnd).split(' ');
    if (!Number.isInteger(Number(size))) throw new Error(`git could not read ${file}`);
    const start = headerEnd + 1;
    position = start + Number(size) + 1;
    if (type === 'blob') objects.push({ file, id, content: output.subarray(start, start + Number(size)) });
  }
  return objects;
}

function filesInIndex() {
  const entries = git(['ls-files', '--stage', '-z']).toString().split('\0').filter(Boolean).map((line) => {
    const [info, file] = line.split('\t');
    const [fileMode, id] = info.split(' ');
    return { fileMode, id, file };
  });
  // 160000 is a link to another repository. It has no content here.
  return readObjects(entries.filter((entry) => entry.fileMode !== '160000'));
}

function filesInHistory() {
  if (git(['rev-parse', '--is-shallow-repository']).toString().trim() === 'true') {
    throw new Error('this clone does not hold the full history');
  }
  const seen = new Map();
  // Read per commit, so one content under two names is checked under both.
  for (const commit of git(['rev-list', '--all']).toString().split('\n').filter(Boolean)) {
    for (const line of git(['ls-tree', '-r', '-z', commit]).toString().split('\0').filter(Boolean)) {
      const [info, file] = line.split('\t');
      const [, type, id] = info.split(' ');
      if (type === 'blob') seen.set(`${id}\t${file}`, { id, file });
    }
  }
  return readObjects([...seen.values()]);
}

/** Text of a file, or null for a binary or very large one. */
function textOf(content) {
  if (content.length > MAX_TEXT_BYTES) return null;
  // Windows tools often write UTF-16, which would otherwise look binary.
  if (content[0] === 0xff && content[1] === 0xfe) return content.toString('utf16le');
  return content.includes(0) ? null : content.toString('utf8');
}

function scan(files) {
  const findings = [];
  const nameOnly = [];
  for (const { file, id, content } of files) {
    const name = mode === '--history' ? `${file} (${id.slice(0, 10)})` : file;
    for (const [pattern, label] of FORBIDDEN_FILES) {
      if (pattern.test(file)) findings.push(`${name}: ${label}`);
    }
    const text = textOf(content);
    if (text === null) {
      nameOnly.push(name);
      continue;
    }
    text.split('\n').forEach((line, index) => {
      for (const [pattern, label] of FORBIDDEN_TEXT) {
        if (label === 'hardcoded credential' && CREDENTIAL_TEXT_ALLOWED.test(file)) continue;
        // The value itself is not printed: logs should not contain it either.
        if (pattern.test(line)) findings.push(`${name}:${index + 1}: ${label}`);
      }
    });
  }
  return { findings, nameOnly };
}

const sources = { '--files': filesOnDisk, '--staged': filesInIndex, '--history': filesInHistory };
try {
  if (!sources[mode]) throw new Error(`unknown option ${mode}`);
  const files = sources[mode]();
  const { findings, nameOnly } = scan(files);
  if (findings.length > 0) {
    console.error(`Found ${findings.length} possible secret(s):\n  ${findings.join('\n  ')}`);
    process.exitCode = 1;
  } else {
    console.log(`No secrets found in ${files.length} files (${nameOnly.length} binary or large, checked by name only).`);
  }
} catch (err) {
  // Never report "no secrets" when nothing was checked.
  console.error(`The secret check could not run: ${err.message.split('\n')[0]}`);
  process.exitCode = 2;
}
