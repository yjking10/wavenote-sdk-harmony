const test = require('node:test');
const assert = require('node:assert/strict');
const { DemoSync } = require(process.env.DEMO_SYNC_BUILD + '/DemoSync.js');

test('同步两个模式，复用完整缓存并续传缺失文件', () => {
  const calls = []; let finished = '';
  const adapter = {
    recording: cb => cb(1, null),
    list: (mode, cb) => cb([{ name: String(mode), size: 10, mode }], null),
    find: (file, cb) => cb(file.mode === 1 ? 10 : null, null),
    download: (file, cb) => { calls.push(file.mode); cb(null); return () => {}; },
    changed: () => {}, finished: message => { finished = message; }
  };
  new DemoSync(adapter).start();
  assert.deepEqual(calls, [2]); assert.match(finished, /2\/2/);
});

test('取消同步后忽略延迟回调，不启动下载', () => {
  let listCallback; let downloads = 0;
  const sync = new DemoSync({ recording: cb => cb(1, null), list: (_mode, cb) => { listCallback = cb; }, find: () => {}, download: () => { downloads++; return () => {}; }, changed: () => {}, finished: () => {} });
  sync.start(); sync.stop(); listCallback([{ name: 'a', size: 10, mode: 1 }], null);
  assert.equal(downloads, 0); assert.equal(sync.busy, false);
});

test('录音状态未知时不读取文件', () => {
  let lists = 0; let message = '';
  new DemoSync({ recording: cb => cb(0, null), list: () => { lists++; }, find: () => {}, download: () => () => {}, changed: () => {}, finished: value => { message = value; } }).start();
  assert.equal(lists, 0); assert.match(message, /录音状态/);
});

test('Wi-Fi 同步在读取列表后准备传输', () => {
  const steps = []; let prepare;
  const sync = new DemoSync({ recording: cb => cb(1, null), list: (mode, cb) => { steps.push('list'+mode); cb(mode === 1 ? [{ name:'a', size:1, mode:1 }] : [], null); }, prepare: cb => { steps.push('prepare'); prepare=cb; }, find: (_, cb) => cb(null, null), download: (_, cb) => { steps.push('download'); cb(null); return () => {}; }, changed: () => {}, finished: () => steps.push('finish') });
  sync.start(); assert.deepEqual(steps, ['list1','list2','prepare']); prepare(null);
  assert.deepEqual(steps, ['list1','list2','prepare','download','finish']);
});

test('录音计时暂停时冻结并在恢复后继续', () => {
  const { DemoRecordingClock } = require(process.env.DEMO_SYNC_BUILD + '/DemoClock.js');
  const clock = new DemoRecordingClock();
  clock.update(2, 'note', 1, 2000000000, 100);
  clock.update(3, 'note', 1, 2000000005, 105);
  assert.equal(clock.seconds(120), 5);
  clock.update(2, 'note', 1, 2000000020, 120);
  assert.equal(clock.seconds(125), 10);
});

test('文件逐项展示缓存、同步和完成状态', () => {
  const statuses = [];
  new DemoSync({ recording: cb => cb(1, null), list: (mode, cb) => cb(mode===1 ? [{name:'a',size:10,mode}] : [], null), find: (_, cb) => cb(null, null), download: (_, cb) => { cb(null); return () => {}; }, row: (_, status) => statuses.push(status), changed: () => {}, finished: () => {} }).start();
  assert.deepEqual(statuses, ['检查本地音频','正在同步','同步完成']);
});

test('重复列表回调不会再次启动文件操作', () => {
  let first; let downloads = 0;
  const sync = new DemoSync({ recording: cb => cb(1, null), list: (mode, cb) => { if(mode===1) first=cb; else cb([],null); }, find: (_,cb) => cb(null,null), download: () => { downloads++; return () => {}; }, changed: () => {}, finished: () => {} });
  sync.start(); first([{name:'a',size:1,mode:1}],null); first([{name:'a',size:1,mode:1}],null);
  assert.equal(downloads, 1);
});

test('空文件显示无法同步且不启动下载', () => {
  const statuses = []; let downloads = 0; let message = '';
  new DemoSync({ recording: cb => cb(1, null), list: (mode, cb) => cb(mode===1 ? [{name:'empty',size:0,mode}] : [], null), find: () => {}, download: () => { downloads++; return () => {}; }, row: (_, status) => statuses.push(status), changed: () => {}, finished: text => { message = text; } }).start();
  assert.equal(downloads, 0); assert.deepEqual(statuses, ['空文件，无法同步']); assert.match(message, /0\/1/);
});

test('切换快传等待下载停止确认后才结束原同步', () => {
  let complete, cancelCount=0, switched=[];
  const sync=new DemoSync({recording:cb=>cb(1,null),list:(mode,cb)=>cb(mode===1?[{name:'a',size:10,mode}]:[],null),find:(_,cb)=>cb(null,null),download:(_file,cb)=>{complete=cb;return ()=>cancelCount++;},changed:()=>{},finished:()=>{}});
  sync.start();sync.stopForSwitch(ok=>switched.push(ok));
  assert.equal(cancelCount,1);assert.equal(sync.busy,true);assert.deepEqual(switched,[]);
  complete('取消',true);assert.equal(sync.busy,false);assert.deepEqual(switched,[true]);
});

test('切换期间等待列表回调，停止失败不允许切换', () => {
  let listDone, results=[];
  const sync=new DemoSync({recording:cb=>cb(1,null),list:(_mode,cb)=>{listDone=cb;},find:()=>{},download:()=>()=>{},changed:()=>{},finished:()=>{}});
  sync.start();sync.stopForSwitch(ok=>results.push(ok));assert.deepEqual(results,[]);
  listDone(null,'列表失败');assert.deepEqual(results,[false]);
});

test('停止未确认不会进入 Wi-Fi 切换', () => {
  let complete, result;
  const sync=new DemoSync({recording:cb=>cb(1,null),list:(mode,cb)=>cb(mode===1?[{name:'a',size:10,mode}]:[],null),find:(_,cb)=>cb(null,null),download:(_file,cb)=>{complete=cb;return ()=>{};},changed:()=>{},finished:()=>{}});
  sync.start();sync.stopForSwitch(ok=>result=ok);complete('设备未确认停止',false);assert.equal(result,false);
});

test('切换等待中连接中断时忽略迟到的停止回调', () => {
  let complete, calls=0;
  const sync=new DemoSync({recording:cb=>cb(1,null),list:(mode,cb)=>cb(mode===1?[{name:'a',size:10,mode}]:[],null),find:(_,cb)=>cb(null,null),download:(_file,cb)=>{complete=cb;return ()=>{};},changed:()=>{},finished:()=>{}});
  sync.start();sync.stopForSwitch(()=>calls++);sync.stop();complete(null,true);assert.equal(calls,0);
});
