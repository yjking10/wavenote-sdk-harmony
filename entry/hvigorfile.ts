import { createHash, createPrivateKey, createPublicKey, randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { HvigorNode, hvigor } from '@ohos/hvigor';
import { hapTasks, OhosHapContext, OhosPluginId } from '@ohos/hvigor-ohos-plugin';

const credentialResource = 'wavenote-r202-debug.json';

function readCredentials(path: string): string | undefined {
  if (!existsSync(path)) return undefined;

  try {
    const source = JSON.parse(readFileSync(path, 'utf8'));
    const credentials = {
      userIdentifier: source.userIdentifier,
      demoR202CloudPrivateKeyPkcs8B64: source.demoR202CloudPrivateKeyPkcs8B64,
      userPublicKeySpkiBase64: source.userPublicKeySpkiBase64,
      userPrivateKeyPkcs8Base64: source.userPrivateKeyPkcs8Base64
    };
    const encodedKeys = [credentials.demoR202CloudPrivateKeyPkcs8B64, credentials.userPublicKeySpkiBase64,
      credentials.userPrivateKeyPkcs8Base64];
    if (credentials.userIdentifier !== 'demo-user' || encodedKeys.some(value =>
      typeof value !== 'string' || !value || value.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value))) {
      throw new Error();
    }
    const signingKey = createPrivateKey({
      key: Buffer.from(credentials.demoR202CloudPrivateKeyPkcs8B64, 'base64'), format: 'der', type: 'pkcs8'
    });
    const userKey = createPrivateKey({
      key: Buffer.from(credentials.userPrivateKeyPkcs8Base64, 'base64'), format: 'der', type: 'pkcs8'
    });
    const publicKey = Buffer.from(credentials.userPublicKeySpkiBase64, 'base64');
    if (signingKey.asymmetricKeyType !== 'rsa' || signingKey.asymmetricKeyDetails?.modulusLength !== 2048 ||
      publicKey.length !== 294 || !createPublicKey(userKey).export({ format: 'der', type: 'spki' }).equals(publicKey)) {
      throw new Error();
    }
    return JSON.stringify(credentials);
  } catch {
    throw new Error('Invalid R202 Debug local-credentials.json. Check the development signing key and user key pair.');
  }
}

export default {
  system: hapTasks,
  plugins: [{
    pluginId: 'wavenote-r202-debug-resources',
    apply(node: HvigorNode): void {
      hvigor.nodesEvaluated(() => {
        const context = node.getContext(OhosPluginId.OHOS_HAP_PLUGIN) as OhosHapContext;
        if (context.getBuildMode().toLowerCase() !== 'debug') return;

        const modulePath = node.getNodePath();
        const credentials = readCredentials(join(modulePath, '..', 'local-credentials.json'));
        if (!credentials) return;

        const digest = createHash('sha256').update(credentials).digest('hex');
        const generatedResources = join(modulePath, '.r202-debug', digest);
        const rawfile = join(generatedResources, 'rawfile');
        mkdirSync(rawfile, { recursive: true, mode: 0o700 });
        const resource = join(rawfile, credentialResource);
        if (!existsSync(resource)) {
          const temporary = resource + '.' + randomUUID();
          try {
            writeFileSync(temporary, credentials, { mode: 0o600, flag: 'wx' });
            renameSync(temporary, resource);
          } finally {
            rmSync(temporary, { force: true });
          }
        }

        const profile = context.getBuildProfileOpt();
        for (const target of profile.targets ?? []) {
          const directories = target.resource?.directories ?? [join(modulePath, 'src/main/resources')];
          target.resource = { directories: [...directories, generatedResources] };
        }
        context.setBuildProfileOpt(profile);
      });
    }
  }]
};
