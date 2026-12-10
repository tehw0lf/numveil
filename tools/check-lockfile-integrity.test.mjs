// Regression test for check-lockfile-integrity.mjs: runs the script as a child
// process on fixture lockfiles. Run with `npx nx test tools`.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';

const script = fileURLToPath(
  new URL('./check-lockfile-integrity.mjs', import.meta.url),
);
const directory = mkdtempSync(join(tmpdir(), 'check-lockfile-integrity-'));

after(() => rmSync(directory, { recursive: true, force: true }));

const resolved = 'https://registry.npmjs.org/x/-/x-1.0.0.tgz';
const integrity = 'sha512-fixture';
const complete = { version: '1.0.0', resolved, integrity };

let fixtures = 0;

function writeFixture(content) {
  const file = join(directory, `lock-${++fixtures}.json`);
  writeFileSync(file, content);
  return file;
}

function lockfile(packages) {
  return writeFixture(JSON.stringify({ lockfileVersion: 3, packages }));
}

function check(...files) {
  return spawnSync(process.execPath, [script, ...files], { encoding: 'utf8' });
}

// Offender lines are indented by two spaces below the summary line.
function assertOffender(result, line) {
  assert.equal(result.status, 1, result.stderr);
  assert.ok(
    result.stderr.split('\n').includes(`  ${line}`),
    `expected "${line}" in:\n${result.stderr}`,
  );
}

describe('check-lockfile-integrity', () => {
  it('fails on a top-level entry without integrity', () => {
    const file = lockfile({
      '': {},
      'node_modules/x': { version: '1.0.0', resolved },
    });

    assertOffender(check(file), 'node_modules/x (missing integrity)');
  });

  it('fails on a top-level entry without resolved', () => {
    const file = lockfile({
      '': {},
      'node_modules/x': { version: '1.0.0', integrity },
    });

    assertOffender(check(file), 'node_modules/x (missing resolved)');
  });

  it('fails on an entry nested under a workspace folder', () => {
    const file = lockfile({
      '': {},
      'packages/a': { version: '1.0.0' },
      'node_modules/a': { resolved: 'packages/a', link: true },
      'packages/a/node_modules/nested': { version: '1.0.0' },
    });

    assertOffender(
      check(file),
      'packages/a/node_modules/nested (missing resolved, integrity)',
    );
  });

  it('passes a lockfile whose entries are complete', () => {
    const file = lockfile({
      '': {},
      'node_modules/x': complete,
      'packages/a/node_modules/nested': complete,
    });

    const result = check(file);

    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /: ok \(3 entries\)$/m);
  });

  it('exempts the root, links, bundled dependencies and workspace folders', () => {
    const file = lockfile({
      '': {},
      'packages/a': { version: '1.0.0' },
      'node_modules/a': { link: true },
      'packages/a/node_modules/b': { link: true },
      'node_modules/bundled': { version: '1.0.0', inBundle: true },
      'packages/a/node_modules/bundled': { version: '1.0.0', inBundle: true },
    });

    const result = check(file);

    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /: ok \(6 entries\)$/m);
  });

  it('fails on a file that is not JSON', () => {
    const result = check(writeFixture('not json'));

    assert.equal(result.status, 1);
    assert.match(result.stderr, /: cannot read or parse: /);
  });

  it('fails on a missing file', () => {
    const result = check(join(directory, 'missing.json'));

    assert.equal(result.status, 1);
    assert.match(result.stderr, /: cannot read or parse: /);
  });

  it('fails on a lockfile without a packages object', () => {
    const result = check(
      writeFixture(JSON.stringify({ lockfileVersion: 1, dependencies: {} })),
    );

    assert.equal(result.status, 1);
    assert.match(result.stderr, /: no "packages" object$/m);
  });

  it('checks every file and fails if one of them is bad', () => {
    const bad = lockfile({ 'node_modules/x': { version: '1.0.0' } });
    const good = lockfile({ 'node_modules/x': complete });

    const result = check(bad, good);

    assertOffender(result, 'node_modules/x (missing resolved, integrity)');
    assert.match(result.stdout, /: ok \(1 entries\)$/m);
  });
});
