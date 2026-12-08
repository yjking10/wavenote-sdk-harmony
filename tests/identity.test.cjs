const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const crypto = require('node:crypto');
const ts = require(process.env.DEMO_TYPESCRIPT);
const source = fs.readFileSync('harmony/Demo/entry/src/debug/ets/BuildIdentityProvider.ets', 'utf8');
const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
const values = new Map();
let failStorage = false;
const prefs = { getSync: (key, fallback) => { if (failStorage) throw Error('I/O'); return values.get(key) ?? fallback; }, putSync: (key, value) => { if (failStorage) throw Error('I/O'); values.set(key, value); }, deleteSync: key => { if (failStorage) throw Error('I/O'); values.delete(key); }, flushSync: () => { if (failStorage) throw Error('I/O'); } };
class WaveNoteError extends Error { constructor(code, operation) { super(operation); this.code = code; this.operation = operation; } }
const sdk = { WaveNoteOwnership: { UNBOUND: 0, CURRENT_USER: 1, ANOTHER_USER: 2 }, WaveNoteError };
const deps = { '@wavenote/sdk': sdk, '@kit.ArkData': { preferences: { getPreferencesSync: () => prefs } }, '@kit.CryptoArchitectureKit': { cryptoFramework: { createMd: () => { const hash = crypto.createHash('sha256'); return { updateSync: input => hash.update(input.data), digestSync: () => ({ data: Uint8Array.from(hash.digest()) }) }; } } }, '@kit.ArkTS': { util: { TextEncoder: class { encodeInto(s) { return new TextEncoder().encode(s); } } } } };
const providerExports = {}; vm.runInNewContext(js, { exports: providerExports, require: name => { if (!(name in deps)) throw Error(name); return deps[name]; }, Uint8Array, Map });
const Provider = providerExports.BuildIdentityProvider;
function call(provider, method, serial, user) { let result; provider[method](serial, user, (...args) => { result = args; }); return result; }
test('绑定归属在重建 Provider 后仍属于原用户', () => {
  values.clear(); failStorage = false;
  assert.equal(call(new Provider({}), 'bind', 'device-a', 'user-a')[0], undefined);
  assert.equal(call(new Provider({}), 'checkOwnership', 'device-a', 'user-a')[0], 1);
  assert.equal(call(new Provider({}), 'checkOwnership', 'device-a', 'user-b')[0], 2);
  assert.equal([...values.keys(), ...values.values()].some(value => String(value).includes('device-a') || String(value).includes('user-a')), false);
});
test('存储失败时不能将设备判定为未绑定', () => {
  values.clear(); failStorage = true;
  const result = call(new Provider({}), 'checkOwnership', 'device-a', 'user-a');
  assert.equal(result[0], undefined); assert.ok(result[1]); failStorage = false;
});
test('其他用户不能绑定或解绑，原用户解绑后不再拥有', () => {
  values.clear(); failStorage = false;
  const provider = new Provider({});
  assert.equal(call(provider, 'bind', 'device-a', 'user-a')[0], undefined);
  assert.equal(call(provider, 'bind', 'device-a', 'user-b')[0].code, 1004);
  assert.equal(call(provider, 'unbind', 'device-a', 'user-b')[0].code, 1009);
  assert.equal(call(provider, 'unbind', 'device-a', 'user-a')[0], undefined);
  assert.equal(call(new Provider({}), 'checkOwnership', 'device-a', 'user-a')[0], 0);
});
