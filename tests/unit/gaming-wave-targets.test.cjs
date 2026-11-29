const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { mutate } = require('../support/source-mutations.cjs');
const { GamingWaveTargets, NO_GAMING_WAVE } = require('../../entry/src/main/ets/common/GamingWaveTargets.ets');

const press = { id: 0, x: 0, y: 0, startedAt: 0, duration: 400, bandWidth: 40 };
const frame = (previous, now) => ({ presses: [press], previous, now, maxRadius: 200 });
const center = x => ({ x, y: 0 });

test('P67: only changed wave looks are delivered as the ring moves across keys', () => {
  const targets = new GamingWaveTargets();
  const near = [];
  const far = [];
  targets.register(center(25), look => near.push(look));
  targets.register(center(130), look => far.push(look));
  assert.deepEqual(near, []);
  assert.deepEqual(far, []);

  targets.publish(frame(0, 25));
  assert.equal(near[0].alpha, 96);
  targets.publish(frame(0, 25.001));
  assert.equal(near.length, 1);
  targets.publish(frame(25, 50));
  assert.equal(near[1].alpha, 255);
  targets.publish(frame(50, 100));
  assert.notEqual(near[1].darkRgb, near[2].darkRgb);
  assert.equal(near[2].alpha, 255);
  assert.deepEqual(far, []);

  targets.publish(frame(100, 200));
  assert.equal(near[3], NO_GAMING_WAVE);
  assert.deepEqual(far, []);
  targets.publish(frame(200, 250));
  assert.equal(near.length, 4);
  assert.equal(far.length, 1);
  assert.equal(far[0].alpha, 191);
});

test('P67: ending a wave clears each lit target once', () => {
  const targets = new GamingWaveTargets();
  const first = [];
  const second = [];
  const unlit = [];
  targets.register(center(0), look => first.push(look));
  targets.register(center(4), look => second.push(look));
  targets.register(center(80), look => unlit.push(look));
  targets.publish(frame(0, 0));
  targets.publish(undefined);
  targets.publish(undefined);
  for (const calls of [first, second]) {
    assert.equal(calls.length, 2);
    assert.ok(calls[0].alpha > 0);
    assert.equal(calls[1], NO_GAMING_WAVE);
  }
  assert.deepEqual(unlit, []);
});

test('P67: unregistered targets are silent and can register at a new center', () => {
  const targets = new GamingWaveTargets();
  const calls = [];
  const listener = look => calls.push(look);
  targets.register(center(0), listener);
  targets.publish(frame(0, 0));
  assert.equal(calls.length, 1);
  targets.unregister(listener);
  targets.publish(frame(0, 50));
  targets.publish(undefined);
  assert.equal(calls.length, 1);

  targets.register(center(130), listener);
  targets.publish(frame(0, 50));
  assert.equal(calls.length, 1);
  targets.register(center(25), listener);
  assert.equal(calls.length, 2);
  assert.equal(calls[1].alpha, 255);
  targets.register(center(130), listener);
  targets.register(center(130), listener);
  targets.publish(undefined);
  assert.deepEqual(calls.slice(2), [NO_GAMING_WAVE]);
});

const keyFiles = ['ConvertSpaceItem', 'DeleteItem', 'FlickKey', 'FlickMenu', 'KeyItem', 'KeyItemGray', 'KeyItemNumber',
  'KeyMenu', 'LayoutItem', 'ModeCycleItem', 'NumberFlickMenu', 'ReturnItem', 'SpaceItem'];

function sourceFor(file) {
  const source = readFileSync(resolve(__dirname, '../../entry/src/main/ets', file), 'utf8');
  const mutation = process.env.KANON_TEST_MUTATION;
  return mutation ? mutate(file, source, mutation) : source;
}

test('P67: keys do not subscribe to a shared wave clock', () => {
  for (const key of keyFiles) {
    assert.doesNotMatch(sourceFor(`components/${key}.ets`), /kanonGamingWaveTime|KANON_GAMING_WAVE_TIME/, key);
  }
  for (const file of ['common/AppStorageKeys.ets', 'common/GamingKeyFeedback.ets', 'components/GamingEffects.ets']) {
    assert.doesNotMatch(sourceFor(file), /kanonGamingWaveTime|KANON_GAMING_WAVE_TIME/, file);
  }
});

test('P67: each wave target registers on area change and unregisters on disappear', () => {
  for (const key of keyFiles) {
    const source = sourceFor(`components/${key}.ets`);
    const structs = source.split(/\bstruct\s+/).slice(1);
    const targets = structs.filter(component => component.includes('gamingKeyTint('));
    assert.ok(targets.length > 0, key);
    for (const target of targets) {
      assert.match(target, /@State private gamingWave: GamingWaveLook/, key);
      assert.match(target, /\.onAreaChange\([^\n]+\{\s*this\.\w+ = gamingKeyCenter\(area\);\s*gamingWaveTargets\.register\(this\.\w+, this\.onGamingWave\);/, key);
      assert.match(target, /aboutToDisappear\(\): void \{[^}]*gamingWaveTargets\.unregister\(this\.onGamingWave\);/, key);
    }
  }
});
