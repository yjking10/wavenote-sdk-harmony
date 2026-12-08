import { common } from '@kit.AbilityKit';
import { WaveNoteIdentityProvider, WaveNoteOwnership, WaveNoteCompletion, WaveNoteControlCompletion, WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteError } from '@wavenote/sdk';
export const IDENTITY_LABEL='Release：请接入宿主真实 Identity Provider';
/** Explicit failure until replaced by the host's authenticated service adapter. */
export class BuildIdentityProvider implements WaveNoteIdentityProvider {
  constructor(_context:common.Context) {}
  checkOwnership(serial:string,user:string,done:WaveNoteCompletion<WaveNoteOwnership>):void{done(undefined,new WaveNoteError(1013,'hostIdentityProviderRequired'));}
  bind(serial:string,user:string,done:WaveNoteControlCompletion):void{done(new WaveNoteError(1013,'hostIdentityProviderRequired'));}
  unbind(serial:string,user:string,done:WaveNoteControlCompletion):void{done(new WaveNoteError(1013,'hostIdentityProviderRequired'));}
  fetchDeviceSignature(serial:string,user:string,done:WaveNoteCompletion<WaveNoteDeviceSignature>):void{done(undefined,new WaveNoteError(1013,'hostIdentityProviderRequired'));}
  fetchUserKeyPair(user:string,done:WaveNoteCompletion<WaveNoteUserKeyPair>):void{done(undefined,new WaveNoteError(1013,'hostIdentityProviderRequired'));}
}
