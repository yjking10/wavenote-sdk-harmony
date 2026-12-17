const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const crypto = require('node:crypto');
const ts = require(process.env.DEMO_TYPESCRIPT);
const values = new Map();
let failStorage = false;
let failFlush = false;
const prefs = { getSync: (key, fallback) => { if (failStorage) throw Error('I/O'); return values.get(key) ?? fallback; }, putSync: (key, value) => { if (failStorage) throw Error('I/O'); values.set(key, value); }, deleteSync: key => { if (failStorage) throw Error('I/O'); values.delete(key); }, flush: async () => { if (failStorage || failFlush) throw Error('I/O'); } };
class WaveNoteError extends Error { constructor(code, operation) { super(operation); this.code = code; this.operation = operation; } }
class WaveNoteDeviceSignature { constructor(serialSignatureBase64) { this.serialSignatureBase64 = serialSignatureBase64; } }
class WaveNoteUserKeyPair {
  constructor(userPublicKeySpkiBase64, userPrivateKeyPkcs8Base64) {
    this.userPublicKeySpkiBase64 = userPublicKeySpkiBase64;
    this.userPrivateKeyPkcs8Base64 = userPrivateKeyPkcs8Base64;
  }
}
const sdk = { WaveNoteOwnership: { UNBOUND: 0, CURRENT_USER: 1, ANOTHER_USER: 2 }, WaveNoteError,
  WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteErrorCode: { IDENTITY_PROVIDER_UNAVAILABLE: 1013 } };
const deps = { '@wavenote/sdk': sdk, '@kit.ArkData': { preferences: { getPreferencesSync: () => prefs } }, '@kit.CryptoArchitectureKit': { cryptoFramework: { createMd: () => { const hash = crypto.createHash('sha256'); return { updateSync: input => hash.update(input.data), digestSync: () => ({ data: Uint8Array.from(hash.digest()) }) }; } } }, '@kit.ArkTS': { util: { TextEncoder: class { encodeInto(s) { return new TextEncoder().encode(s); } } } } };
deps['@kit.ArkTS'].util.generateRandomUUID = crypto.randomUUID;
deps['@kit.ArkTS'].util.Base64Helper = class {
  decodeSync(value) { return Uint8Array.from(Buffer.from(value, 'base64')); }
  encodeToStringSync(value) { return Buffer.from(value).toString('base64'); }
};
deps['@kit.CryptoArchitectureKit'].cryptoFramework.createAsyKeyGenerator = algorithm => {
  assert.equal(algorithm, 'RSA2048');
  return { convertKeySync(publicKey, privateKey) {
    assert.equal(publicKey, null);
    const key = crypto.createPrivateKey({ key: Buffer.from(privateKey.data), format: 'der', type: 'pkcs8' });
    return { priKey: { key, clearMem() { this.key = undefined; } } };
  } };
};
deps['@kit.CryptoArchitectureKit'].cryptoFramework.createSign = algorithm => {
  assert.equal(algorithm, 'RSA2048|PKCS1|SHA256');
  let privateKey;
  return {
    initSync(key) { privateKey = key; },
    signSync(input) {
      const signature = crypto.sign('sha256', input.data, {
        key: privateKey.key, padding: crypto.constants.RSA_PKCS1_PADDING
      });
      return { data: Uint8Array.from(signature) };
    }
  };
};
let deployedIdentity;
let reads = 0;
deps['@kit.ArkTS'].util.TextDecoder = {
  create(encoding, options) {
    return { decodeToString: data => new TextDecoder(encoding, options).decode(data) };
  }
};
function loadModule(name) {
  const source = fs.readFileSync('harmony/Demo/entry/src/main/ets/' + name + '.ets', 'utf8');
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
  const exports = {};
  vm.runInNewContext(js, { exports, require: name => { if (!(name in deps)) throw Error(name); return deps[name]; }, Uint8Array, Map, setTimeout, clearTimeout });
  return exports;
}
const { BuildIdentityProvider, DEMO_USER_IDENTIFIER } = loadModule('BuildIdentityProvider');
const { HTTPIdentityProvider } = loadModule('HTTPIdentityProvider');
function provider(http, debug = true) {
  const resourceManager = {
    getRawFileContentSync(name) {
      reads++;
      assert.equal(name, 'wavenote-r202-debug.json');
      if (!deployedIdentity) throw new Error('Resource not found');
      return new TextEncoder().encode(JSON.stringify(deployedIdentity));
    }
  };
  return new HTTPIdentityProvider(new BuildIdentityProvider({ applicationInfo: { debug }, resourceManager }), http);
}
function call(provider, method, ...inputs) {
  return new Promise(resolve => provider[method](...inputs, (...args) => resolve(args)));
}
test('绑定归属在重建 Provider 后仍属于原用户', async () => {
  values.clear(); failStorage = false;
  assert.equal((await call(provider(), 'bind', 'device-a', 'user-a'))[0], undefined);
  assert.equal((await call(provider(), 'checkOwnership', 'device-a', 'user-a'))[0], 1);
  assert.equal((await call(provider(), 'checkOwnership', 'device-a', 'user-b'))[0], 2);
  assert.equal([...values.keys(), ...values.values()].some(value => String(value).includes('device-a') || String(value).includes('user-a')), false);
});
test('存储失败时不能将设备判定为未绑定', async () => {
  values.clear(); failStorage = true;
  const result = await call(provider(), 'checkOwnership', 'device-a', 'user-a');
  assert.equal(result[0], undefined); assert.ok(result[1]); failStorage = false;
});
test('解绑只清除指定设备的归属，记录已不存在时仍可完成', async () => {
  values.clear(); failStorage = false;
  const demo = provider();
  assert.equal((await call(demo, 'bind', 'device-a', 'user-a'))[0], undefined);
  assert.equal((await call(demo, 'bind', 'device-b', 'user-a'))[0], undefined);
  assert.equal((await call(demo, 'bind', 'device-a', 'user-b'))[0].code, 1004);
  assert.equal((await call(demo, 'unbind', 'device-a', 'user-b'))[0].code, 1009);
  assert.equal((await call(demo, 'unbind', 'device-a', 'user-a'))[0], undefined);
  assert.equal((await call(provider(), 'checkOwnership', 'device-a', 'user-a'))[0], 0);
  assert.equal((await call(demo, 'unbind', 'device-a', 'user-a'))[0], undefined);
  assert.equal((await call(provider(), 'checkOwnership', 'device-b', 'user-a'))[0], 1);
});

test('模拟解绑只有在修改写入成功后才报告完成', async () => {
  values.clear();
  const demo = provider();
  assert.equal((await call(demo, 'bind', 'device-a', 'user-a'))[0], undefined);
  failFlush = true;
  try {
    assert.equal((await call(demo, 'unbind', 'device-a', 'user-a'))[0].operation, 'demoOwnershipStorage');
  } finally {
    failFlush = false;
  }
  assert.equal((await call(demo, 'unbind', 'device-a', 'user-a'))[0], undefined);
});

test('本地 R202 归属记录不能替代握手材料', async () => {
  values.clear();
  const serial = 'R20220260101000001';
  const demo = provider();
  assert.equal((await call(demo, 'bind', serial, DEMO_USER_IDENTIFIER))[0], undefined);
  assert.equal((await call(demo, 'checkOwnership', serial, DEMO_USER_IDENTIFIER))[0], 1);
  const [signature, signatureError] = await call(demo, 'fetchDeviceSignature', serial, DEMO_USER_IDENTIFIER);
  const [keys, keysError] = await call(demo, 'fetchUserKeyPair', DEMO_USER_IDENTIFIER);
  assert.equal(signature, undefined);
  assert.equal(keys, undefined);
  assert.equal(signatureError.code, 1013);
  assert.equal(signatureError.operation, 'deviceSignature');
  assert.equal(keysError.code, 1013);
  assert.equal(keysError.operation, 'userKeyPair');
});

test('Debug 为每台 R202 动态签名，Release 不读取联调私钥', async () => {
  const firstSerial = 'R20220260101000001';
  const secondSerial = 'R20220260101000002';
  const signing = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  const fixture = {
    userIdentifier: DEMO_USER_IDENTIFIER,
    demoR202CloudPrivateKeyPkcs8B64: signing.privateKey.export({ format: 'der', type: 'pkcs8' }).toString('base64'),
    userPublicKeySpkiBase64: 'test-public', userPrivateKeyPkcs8Base64: 'test-private'
  };
  deployedIdentity = fixture;
  try {
    const first = provider();
    assert.equal((await call(first, 'fetchDeviceSignature', firstSerial, 'another-user'))[1].code, 1013);
    assert.equal((await call(first, 'fetchUserKeyPair', DEMO_USER_IDENTIFIER))[1].code, 1013);
    const restarted = provider();
    const [signatureA] = await call(restarted, 'fetchDeviceSignature', firstSerial, DEMO_USER_IDENTIFIER);
    assert.equal((await call(restarted, 'fetchUserKeyPair', DEMO_USER_IDENTIFIER))[0].userPrivateKeyPkcs8Base64,
      fixture.userPrivateKeyPkcs8Base64);
    const [signatureB] = await call(restarted, 'fetchDeviceSignature', secondSerial, DEMO_USER_IDENTIFIER);
    const verify = (serial, signature) => crypto.verify('sha256', Buffer.from(serial, 'ascii'),
      { key: signing.publicKey, padding: crypto.constants.RSA_PKCS1_PADDING },
      Buffer.from(signature.serialSignatureBase64, 'base64'));
    assert.ok(verify(firstSerial, signatureA));
    assert.ok(verify(secondSerial, signatureB));
    assert.equal(verify(secondSerial, signatureA), false);
    const readsBeforeRelease = reads;
    assert.equal((await call(provider(undefined, false), 'fetchDeviceSignature', firstSerial, DEMO_USER_IDENTIFIER))[1].code, 1013);
    assert.equal(reads, readsBeforeRelease);
  } finally {
    deployedIdentity = undefined;
  }
});

test('HTTP 模式只向 Android 示例规定的归属路由发请求', async () => {
  values.clear();
  const requests = [];
  const demo = provider({
    baseURL: 'https://example.test/',
    snapshot: () => ({ userIdentifier: 'user-a', bearerToken: 'test-token' }),
    client: { send(request, done) {
      requests.push(request);
      const ownership = request.url.endsWith('/unbind') ? 'UNBOUND' : 'CURRENT_USER';
      done({ status: 200, code: 'OK', ownership });
      return () => {};
    } }
  });
  assert.equal((await call(demo, 'checkOwnership', 'device-a', 'user-a'))[0], 1);
  assert.equal((await call(demo, 'bind', 'device-a', 'user-a'))[0], undefined);
  assert.equal((await call(demo, 'unbind', 'device-a', 'user-a'))[0], undefined);
  assert.equal((await call(demo, 'fetchDeviceSignature', 'device-a', 'user-a'))[1].operation, 'deviceSignature');
  assert.equal((await call(demo, 'fetchUserKeyPair', 'user-a'))[1].operation, 'userKeyPair');
  assert.deepEqual(requests.map(request => request.url), ['check', 'bind', 'unbind'].map(action =>
    'https://example.test/v1/device-bindings/' + action));
  assert.equal(requests[0].idempotencyKey, undefined);
  assert.ok(requests[1].idempotencyKey);
  assert.ok(requests[2].idempotencyKey);
  assert.notEqual(requests[1].idempotencyKey, requests[2].idempotencyKey);
  assert.equal(values.size, 0);
});

test('HTTP 凭据失效时返回 Android 的错误语义并拒绝降级为本地归属', async () => {
  values.clear();
  assert.equal((await call(provider(), 'bind', 'device-a', 'user-a'))[0], undefined);
  let sent = 0;
  const demo = provider({
    baseURL: 'https://example.test',
    snapshot: () => ({ userIdentifier: 'user-a', bearerToken: '' }),
    client: { send() { sent++; return () => {}; } }
  });
  const [owner, error] = await call(demo, 'checkOwnership', 'device-a', 'user-a');
  assert.equal(owner, undefined);
  assert.equal(error.code, 1012);
  assert.equal(error.operation, 'server.check');
  assert.equal(sent, 0);
});
