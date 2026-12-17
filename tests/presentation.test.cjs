const test = require('node:test');
const assert = require('node:assert/strict');
const { parseGain, powerLabel } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');

test('按模式、大小和文件名复用旧行，顺序变化不影响进度与时长', () => {
  const { reconcileSyncRows, syncFileKey } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');
  const note = { name: 'same', size: 2000, mode: 1 };
  const call = { ...note, mode: 2 };
  const resized = { ...note, size: 2100 };
  const complete = { status: '同步完成', received: 2000, durationMilliseconds: 74000 };
  const partial = { status: '同步已停止', received: 250 };
  const old = new Map([[syncFileKey(note), complete], [syncFileKey(call), partial]]);
  const refreshed = reconcileSyncRows([call, note], old);
  assert.deepEqual([...refreshed.values()], [partial, complete]);
  assert.deepEqual([...reconcileSyncRows([resized], old).values()], [{ status: '等待同步', received: 0 }]);
});

test('显示下载大小与已知录音时长', () => {
  const { syncSizeText, syncDurationText } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');
  assert.equal(`${syncSizeText(800)} / ${syncSizeText(1250000)}`, '800 B / 1.25 MB');
  assert.equal(syncDurationText(74500), ' · 时长 00:01:14');
  assert.equal(syncDurationText(undefined), '');
});
test('增益仅接受 0–255 的整数', () => {
  assert.equal(parseGain('0'), 0); assert.equal(parseGain('255'), 255);
  for (const value of ['', '256', '-1', '1.5', ' 5']) assert.equal(parseGain(value), null);
});
test('自动关机值与 Android 展示一致', () => {
  assert.equal(powerLabel(undefined), '未知'); assert.equal(powerLabel(0), '永不'); assert.equal(powerLabel(15), '15 分钟');
});

test('文件进度在空文件与异常字节数下保持有效范围', () => {
  const { transferPercent } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');
  assert.equal(transferPercent(0, 0), 0); assert.equal(transferPercent(5, 10), 50);
  assert.equal(transferPercent(50, 10), 100); assert.equal(transferPercent(-1, 10), 0);
});

test('传输速度以续传位置为基线并按 0.5 秒采样', () => {
  const { DemoTransferRate } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');
  const rate = new DemoTransferRate();
  assert.equal(rate.sample(8192, 1), null);
  assert.equal(rate.sample(8704, 1.25), null);
  assert.equal(rate.sample(9216, 1.5), 2);
  assert.equal(rate.sample(10000, 1.6), 2);
  assert.equal(rate.sample(0, 2), null);
  assert.equal(rate.sample(1024, 2.5), 2);
});

test('仅下载阶段显示传输速度', () => {
  const { transferSpeedText } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');
  assert.equal(transferSpeedText('正在同步', null), ' · — KB/s');
  assert.equal(transferSpeedText('继续下载', 2.05), ' · 2.0 KB/s');
  assert.equal(transferSpeedText('同步完成', 2), '');
});

test('Wi-Fi 快传不能启动时给出明确的行内原因', () => {
  const { fastTransferBlockReason } = require(process.env.DEMO_SYNC_BUILD + '/DemoPresentation.js');
  assert.equal(fastTransferBlockReason(true, 1, false, true), '请先停止同步并等待操作结束，再开启 Wi-Fi 快传');
  assert.equal(fastTransferBlockReason(true, 2, false, false), '请先停止录音并等待设备就绪');
  assert.equal(fastTransferBlockReason(true, 1, false, false), '');
});
