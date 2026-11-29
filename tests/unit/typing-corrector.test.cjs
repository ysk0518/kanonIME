const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { mkdtempSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join, resolve } = require('node:path');

function testNativeCorrector(t, source, successMessage) {
  const cwd = resolve(__dirname, '../..');
  const build = mkdtempSync(join(tmpdir(), 'kanon-typing-corrector-'));
  const binary = join(build, process.platform === 'win32' ? 'typing-corrector.exe' : 'typing-corrector');
  const options = { cwd, encoding: 'utf8', timeout: 20000 };
  try {
    for (const compiler of ['c++', 'g++', 'clang++']) {
      const compiled = spawnSync(compiler, ['-std=c++17', '-O1', '-I', 'native/bridge',
        `tests/native/${source}`, '-o', binary], options);
      if (compiled.error?.code === 'ENOENT') continue;
      if (compiled.error) throw compiled.error;
      assert.equal(compiled.status, 0, [compiled.stdout, compiled.stderr].join('\n'));

      const result = spawnSync(binary, [], options);
      if (result.error) throw result.error;
      assert.equal(result.status, 0, [result.stdout, result.stderr].join('\n'));
      assert.match(result.stdout, successMessage);
      return;
    }
    t.skip('No C++ compiler is available on PATH');
  } finally {
    rmSync(build, { recursive: true, force: true });
  }
}

test('P66: the native QWERTY model proposes corrections for invalid romaji', t => {
  testNativeCorrector(t, 'typing_corrector_test.cc', /^Typing corrector tests passed$/m);
});

test('P66: the native dictionary proposes corrections for valid romaji', t => {
  testNativeCorrector(t, 'dictionary_corrector_test.cc', /^Dictionary corrector tests passed$/m);
});
