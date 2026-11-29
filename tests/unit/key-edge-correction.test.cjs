const test = require('node:test');
const assert = require('node:assert/strict');
const { correctKeyEdge, typingCorrectionActive } = require('../../entry/src/main/ets/kanon/KeyEdgeCorrection.ets');
const { continuesRomaji, trailingRomaji } = require('../../entry/src/main/ets/kanon/RomajiContinuation.ets');

test('P66: typing correction requires enabled Japanese QWERTY in a sentence field', () => {
  for (const pattern of [-1, 0, 1]) { // NONE, TEXT, MULTILINE
    assert.equal(typingCorrectionActive('JP', 'jp_qwerty', pattern, true), true, String(pattern));
  }
  assert.equal(typingCorrectionActive('JP', 'jp_flick', 0, true), false);
  assert.equal(typingCorrectionActive('EN', 'jp_qwerty', 0, true), false);
  assert.equal(typingCorrectionActive('JP', 'jp_qwerty', 0, false), false);
  for (const pattern of [2, 3, 5, 6, 7, 8, 9, 11]) { // Includes email, URL and passwords.
    assert.equal(typingCorrectionActive('JP', 'jp_qwerty', pattern, true), false, String(pattern));
  }
});

const left = { x: 0.05, y: 0.5 };
function correct(letter, position = left, preedit = 'かｋ', mode = 'JP', layout = 'jp_qwerty',
  field = 0, enabled = true) {
  return correctKeyEdge(letter, position, preedit, mode, layout, field, enabled);
}

test('P65: the default Mozc rules recognize prefixes, completed entries and syllable boundaries', () => {
  for (const [pending, letter] of [
    ['k', 'a'], ['k', 'y'], ['ky', 'a'], ['s', 'h'], ['c', 'h'], ['t', 's'], ['ts', 'u'],
    ['k', 'k'], ['s', 's'], ['t', 't'], ['p', 'p'], ['n', 'n'], ['n', 'k'], ['n', 'q'],
    ['x', 'a'], ['lt', 'u'], ['', '-'], ['', 'q'], ['q', 'a'], ['z', 'h']
  ]) {
    assert.equal(continuesRomaji(pending, letter), true, pending + letter);
  }
  for (const [pending, letter] of [['k', 's'], ['k', 'q'], ['k', 'z'], ['s', 'k']]) {
    assert.equal(continuesRomaji(pending, letter), false, pending + letter);
  }
  assert.equal(trailingRomaji('かk'), 'k');
  assert.equal(trailingRomaji('かｋｙ'), 'ky');
  assert.equal(trailingRomaji('かな'), '');
});

test('P65: a left edge can replace an invalid key with a valid neighbor', () => {
  assert.equal(correct('s'), 'a');
  assert.equal(correct('s', left, 'かk'), 'a');
  assert.equal(correct('s', { x: 0.25, y: 0.5 }), 'a');
  assert.equal(correct('s', { x: 0.26, y: 0.5 }), 's');
  assert.equal(correct('s', left, 'ｋ', 'JP', 'jp_qwerty', -1), 'a');
  assert.equal(correct('s', left, 'ｋ', 'JP', 'jp_qwerty', 1), 'a');
});

test('P65: a valid or centered press keeps its original letter', () => {
  assert.equal(correct('k', { x: 0.5, y: 0.05 }), 'k');
  assert.equal(correct('s', { x: 0.5, y: 0.5 }), 's');
  assert.equal(correct('s', { x: 0.5, y: 0.21 }), 's');
  assert.equal(correct('s', { x: NaN, y: 0 }), 's');
  assert.equal(correct('q', left, ''), 'q');
});

test('P65: only neighbors in the touched direction can replace a key', () => {
  assert.equal(correct('s', { x: 0.95, y: 0.5 }), 's');
  assert.equal(correct('s', { x: 0.5, y: 0.95 }), 's');
  assert.equal(correct('z', left), 'z');
  assert.equal(correct('z', { x: 0.5, y: 0.05 }, 'ｓ'), 's');
  assert.equal(correct('w', { x: 0.5, y: 0.95 }, 'ｃ'), 'a');
});

test('P65: the closest valid neighbor wins at row edges and corners', () => {
  assert.equal(correct('s', { x: 0.2, y: 0.05 }), 'w');
  assert.equal(correct('s', { x: 0.05, y: 0.2 }), 'a');
  assert.equal(correct('s', { x: 0.7, y: 0.05 }), 'e');
});

test('P65: correction is limited to enabled Japanese QWERTY in sentence fields', () => {
  assert.equal(correct('s', left, 'ｋ', 'EN'), 's');
  assert.equal(correct('s', left, 'ｋ', 'JP', 'jp_flick'), 's');
  for (const field of [2, 3, 5, 6, 7, 8, 9, 11]) {
    assert.equal(correct('s', left, 'ｋ', 'JP', 'jp_qwerty', field), 's', String(field));
  }
  assert.equal(correct('s', left, 'ｋ', 'JP', 'jp_qwerty', 0, false), 's');
  assert.equal(correct('S'), 'S');
  assert.equal(correct('1'), '1');
  assert.equal(correct('-'), '-');
});
