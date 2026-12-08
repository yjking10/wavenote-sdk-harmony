import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { WaveNoteIdentityProvider, WaveNoteOwnership, WaveNoteCompletion, WaveNoteControlCompletion, WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteError } from '@wavenote/sdk';
// This file is staged only by scripts/build-demo.sh debug. Never used by the release build.
export const IDENTITY_LABEL='Debug 本地身份模拟，不代表平台鉴权';
export class BuildIdentityProvider implements WaveNoteIdentityProvider {
  private context:common.Context;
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
  bind(serial:string,user:string,done:WaveNoteControlCompletion):void {
    try { const store=this.store(),key=this.hash(serial),owner=store.getSync(key,''),userHash=this.hash(user);
      if(owner!==''&&owner!==userHash){done(new WaveNoteError(1004,'demoBind'));return;}
      store.putSync(key,userHash);store.flushSync();done(undefined);
    } catch { done(new WaveNoteError(1012,'demoOwnershipStorage')); }
  }
  unbind(serial:string,user:string,done:WaveNoteControlCompletion):void {
    try { const store=this.store(),key=this.hash(serial),owner=store.getSync(key,'');
      if(owner!==this.hash(user)){done(new WaveNoteError(1009,'demoUnbind'));return;}
      store.deleteSync(key);store.flushSync();done(undefined);
    } catch { done(new WaveNoteError(1012,'demoOwnershipStorage')); }
  }
  fetchDeviceSignature(serial:string,user:string,done:WaveNoteCompletion<WaveNoteDeviceSignature>):void{done(undefined,new WaveNoteError(1012,'configureDebugR202Credentials'));}
  fetchUserKeyPair(user:string,done:WaveNoteCompletion<WaveNoteUserKeyPair>):void{done(undefined,new WaveNoteError(1012,'configureDebugR202Credentials'));}
}
