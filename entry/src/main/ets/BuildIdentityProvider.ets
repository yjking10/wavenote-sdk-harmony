import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import {
  WaveNoteIdentityProvider, WaveNoteOwnership, WaveNoteCompletion, WaveNoteControlCompletion,
  WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteError, WaveNoteErrorCode
} from '@wavenote/sdk';

export const DEMO_USER_IDENTIFIER = 'demo-user';
export const IDENTITY_LABEL = '本地真机联调 · 模拟设备归属';

interface LocalR202Identity {
  serialNumber: string;
  userIdentifier: string;
  serialSignatureBase64: string;
  userPublicKeySpkiBase64: string;
  userPrivateKeyPkcs8Base64: string;
}

const R202_CONFIG_FILE = 'r202-local.json';
const R202_CONFIG_LIMIT = 8192;

export class BuildIdentityProvider implements WaveNoteIdentityProvider {
  private context:common.Context;
  private r202Identity: LocalR202Identity | undefined;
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
      if(owner!==this.hash(user)){done(new WaveNoteError(1009,'demoUnbind'));return;}
      store.deleteSync(key);await store.flush();done(undefined);
    } catch { done(new WaveNoteError(1012,'demoOwnershipStorage')); }
  }

  fetchDeviceSignature(serial: string, user: string, done: WaveNoteCompletion<WaveNoteDeviceSignature>): void {
    this.r202Identity = undefined;
    if (!this.context.applicationInfo.debug || user !== DEMO_USER_IDENTIFIER) {
      done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'deviceSignature'));
      return;
    }
    let identity: LocalR202Identity;
    try {
      const path = this.context.filesDir + '/' + R202_CONFIG_FILE;
      const text = fileIo.readTextSync(path, { length: R202_CONFIG_LIMIT + 1 });
      if (text.length > R202_CONFIG_LIMIT) throw new Error('R202 configuration too large');
      identity = JSON.parse(text) as LocalR202Identity;
      if (identity.serialNumber !== serial || identity.userIdentifier !== user ||
        typeof identity.serialSignatureBase64 !== 'string' || !identity.serialSignatureBase64 ||
        typeof identity.userPublicKeySpkiBase64 !== 'string' || !identity.userPublicKeySpkiBase64 ||
        typeof identity.userPrivateKeyPkcs8Base64 !== 'string' || !identity.userPrivateKeyPkcs8Base64) {
        throw new Error('R202 configuration mismatch');
      }
    } catch {
      done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'deviceSignature'));
      return;
    }
    this.r202Identity = identity;
    done(new WaveNoteDeviceSignature(identity.serialSignatureBase64), undefined);
  }

  fetchUserKeyPair(user: string, done: WaveNoteCompletion<WaveNoteUserKeyPair>): void {
    const identity = this.r202Identity;
    this.r202Identity = undefined;
    if (!identity || identity.userIdentifier !== user) {
      done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'userKeyPair'));
      return;
    }
    done(new WaveNoteUserKeyPair(identity.userPublicKeySpkiBase64, identity.userPrivateKeyPkcs8Base64), undefined);
  }
}
