import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import {
  WaveNoteIdentityProvider, WaveNoteOwnership, WaveNoteCompletion, WaveNoteControlCompletion,
  WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteError, WaveNoteErrorCode
} from '@wavenote/sdk';

export const DEMO_USER_IDENTIFIER = 'demo-user';
export const IDENTITY_LABEL = '本地真机联调 · 模拟设备归属';

interface LocalR202UserKeys {
  userIdentifier: string;
  userPublicKeySpkiBase64: string;
  userPrivateKeyPkcs8Base64: string;
}

interface LocalR202Identity extends LocalR202UserKeys {
  demoR202CloudPrivateKeyPkcs8B64: string;
}

const R202_CONFIG_FILE = 'wavenote-r202-debug.json';

export class BuildIdentityProvider implements WaveNoteIdentityProvider {
  private context:common.Context;
  private r202UserKeys: LocalR202UserKeys | undefined;
  constructor(context:common.Context) { this.context=context; }

  private hash(value:string):string {
    const digest=cryptoFramework.createMd('SHA256');
    digest.updateSync({data:new util.TextEncoder().encodeInto(value)});
    return Array.from(digest.digestSync().data).map(v=>v.toString(16).padStart(2,'0')).join('');
  }
  private store():preferences.Preferences { return preferences.getPreferencesSync(this.context,{name:'demo.ownership'}); }
  checkOwnership(serial:string,user:string,done:WaveNoteCompletion<WaveNoteOwnership>):void {
    try { const owner=this.store().getSync(this.hash(serial),'');const userHash=this.hash(user);
      done(owner===''?WaveNoteOwnership.UNBOUND:owner===userHash?WaveNoteOwnership.CURRENT_USER:WaveNoteOwnership.ANOTHER_USER,undefined);
    } catch { done(undefined,new WaveNoteError(1012,'demoOwnershipStorage')); }
  }
  async bind(serial:string,user:string,done:WaveNoteControlCompletion):Promise<void> {
    try { const store=this.store(),key=this.hash(serial),owner=store.getSync(key,''),userHash=this.hash(user);
      if(owner!==''&&owner!==userHash){done(new WaveNoteError(1004,'demoBind'));return;}
      store.putSync(key,userHash);await store.flush();done(undefined);
    } catch { done(new WaveNoteError(1012,'demoOwnershipStorage')); }
  }
  async unbind(serial:string,user:string,done:WaveNoteControlCompletion):Promise<void> {
    try { const store=this.store(),key=this.hash(serial),owner=store.getSync(key,'');
      if(owner!==''&&owner!==this.hash(user)){done(new WaveNoteError(1009,'demoUnbind'));return;}
      if(owner!=='')store.deleteSync(key);
      await store.flush();done(undefined);
    } catch { done(new WaveNoteError(1012,'demoOwnershipStorage')); }
  }

  fetchDeviceSignature(serial: string, user: string, done: WaveNoteCompletion<WaveNoteDeviceSignature>): void {
    this.r202UserKeys = undefined;
    if (!this.context.applicationInfo.debug || user !== DEMO_USER_IDENTIFIER || !/^R202\d{8}[0-9a-f]{6}$/.test(serial)) {
      done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'deviceSignature'));
      return;
    }
    let signature: string;
    try {
      const bytes = this.context.resourceManager.getRawFileContentSync(R202_CONFIG_FILE);
      const decoder = util.TextDecoder.create('utf-8', { fatal: true });
      const identity = JSON.parse(decoder.decodeToString(bytes)) as LocalR202Identity;
      if (identity.userIdentifier !== user ||
        typeof identity.demoR202CloudPrivateKeyPkcs8B64 !== 'string' || !identity.demoR202CloudPrivateKeyPkcs8B64 ||
        typeof identity.userPublicKeySpkiBase64 !== 'string' || !identity.userPublicKeySpkiBase64 ||
        typeof identity.userPrivateKeyPkcs8Base64 !== 'string' || !identity.userPrivateKeyPkcs8Base64) {
        throw new Error('R202 configuration mismatch');
      }
      signature = this.signSerial(serial, identity.demoR202CloudPrivateKeyPkcs8B64);
      this.r202UserKeys = {
        userIdentifier: user,
        userPublicKeySpkiBase64: identity.userPublicKeySpkiBase64,
        userPrivateKeyPkcs8Base64: identity.userPrivateKeyPkcs8Base64
      };
    } catch {
      done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'deviceSignature'));
      return;
    }
    done(new WaveNoteDeviceSignature(signature), undefined);
  }

  private signSerial(serial: string, keyBase64: string): string {
    const base64 = new util.Base64Helper();
    const bytes = base64.decodeSync(keyBase64);
    let privateKey: cryptoFramework.PriKey | undefined;
    try {
      privateKey = cryptoFramework.createAsyKeyGenerator('RSA2048').convertKeySync(null, { data: bytes }).priKey;
      const signer = cryptoFramework.createSign('RSA2048|PKCS1|SHA256');
      signer.initSync(privateKey);
      const signature = signer.signSync({ data: new util.TextEncoder().encodeInto(serial) }).data;
      if (signature.length !== 256) throw new Error('Invalid R202 signature size');
      return base64.encodeToStringSync(signature);
    } finally {
      bytes.fill(0);
      privateKey?.clearMem();
    }
  }

  fetchUserKeyPair(user: string, done: WaveNoteCompletion<WaveNoteUserKeyPair>): void {
    const identity = this.r202UserKeys;
    this.r202UserKeys = undefined;
    if (!identity || identity.userIdentifier !== user) {
      done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'userKeyPair'));
      return;
    }
    done(new WaveNoteUserKeyPair(identity.userPublicKeySpkiBase64, identity.userPrivateKeyPkcs8Base64), undefined);
  }
}
