const test = require('node:test');
const assert = require('node:assert/strict');
const { playbackTarget, playbackFraction } = require(process.env.DEMO_SYNC_BUILD + '/DemoPlayerState.js');
test('跳转位置限制在音频范围内', () => {
  assert.equal(playbackTarget(-15000, 20000), 0);
  assert.equal(playbackTarget(30000, 20000), 20000);
  assert.equal(playbackTarget(3000, 0), 0);
});
test('播放进度对缺失或异常时长保持有效', () => {
  assert.equal(playbackFraction(10, 0), 0);
  assert.equal(playbackFraction(30, 20), 1);
  assert.equal(playbackFraction(-1, 20), 0);
  assert.equal(playbackFraction(5, 20), 0.25);
});
