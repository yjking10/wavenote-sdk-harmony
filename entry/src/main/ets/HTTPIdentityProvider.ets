import { WaveNoteIdentityProvider, WaveNoteOwnership, WaveNoteCompletion, WaveNoteControlCompletion, WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteError } from '@wavenote/sdk';
import { util } from '@kit.ArkTS';
export interface CredentialSnapshot {userIdentifier:string;bearerToken:string}
export interface BindingRequest {url:string;bearerToken:string;idempotencyKey:string|undefined;serialNumber:string;userIdentifier:string}
export interface BindingReply {status:number;code:string;ownership:string|undefined}
/** The host transport must enforce HTTPS, TLS verification, no redirects/cache, a 64KiB response cap and cancellation. */
export interface IdentityHTTPSClient {send(request:BindingRequest,done:(reply:BindingReply|undefined,error:WaveNoteError|undefined)=>void):()=>void}
export interface HostIdentitySession {
  snapshot():CredentialSnapshot;
  fetchDeviceSignature(serial:string,user:string,done:WaveNoteCompletion<WaveNoteDeviceSignature>):void;
  fetchUserKeyPair(user:string,done:WaveNoteCompletion<WaveNoteUserKeyPair>):void;
}
/** Adapts the repository binding contract. It does not invent R202 cloud endpoints. */
export class HTTPIdentityProvider implements WaveNoteIdentityProvider {
  private baseURL:string;private session:HostIdentitySession;private client:IdentityHTTPSClient;private pending:Map<string,()=>void>=new Map();
  constructor(baseURL:string,session:HostIdentitySession,client:IdentityHTTPSClient){if(!/^https:\/\/[^/?#@]+(?::\d+)?(?:\/[^?#]*)?$/.test(baseURL))throw new Error('HTTPS service URL required');this.baseURL=baseURL.replace(/\/$/,'');this.session=session;this.client=client;}
  checkOwnership(serial:string,user:string,done:WaveNoteCompletion<WaveNoteOwnership>):void{this.request('check',serial,user,done);}
  bind(serial:string,user:string,done:WaveNoteControlCompletion):void{this.request('bind',serial,user,(_,e)=>done(e));}
  unbind(serial:string,user:string,done:WaveNoteControlCompletion):void{this.request('unbind',serial,user,(_,e)=>done(e));}
  fetchDeviceSignature(serial:string,user:string,done:WaveNoteCompletion<WaveNoteDeviceSignature>):void{this.session.fetchDeviceSignature(serial,user,done);}
  fetchUserKeyPair(user:string,done:WaveNoteCompletion<WaveNoteUserKeyPair>):void{this.session.fetchUserKeyPair(user,done);}
  cancelAll():void{const actions=Array.from(this.pending.values());this.pending.clear();actions.forEach(cancel=>cancel());}
  private request(action:string,serial:string,user:string,done:WaveNoteCompletion<WaveNoteOwnership>):void{let credentials:CredentialSnapshot;try{credentials=this.session.snapshot();}catch{done(undefined,new WaveNoteError(1012,'credential'));return;}if(credentials.userIdentifier!==user||!credentials.bearerToken||/[\r\n]/.test(credentials.bearerToken)){done(undefined,new WaveNoteError(1012,'credential'));return;}
    const id=util.generateRandomUUID();let finished=false;let timer:number=-1;let cancelTransport=():void=>{};const finish=(owner:WaveNoteOwnership|undefined,error:WaveNoteError|undefined):void=>{if(finished)return;finished=true;clearTimeout(timer);this.pending.delete(id);done(owner,error);};const cancel=():void=>{cancelTransport();finish(undefined,new WaveNoteError(1017,'identityCancelled'));};this.pending.set(id,cancel);timer=setTimeout(()=>{cancelTransport();finish(undefined,new WaveNoteError(1018,'identityHTTP'));},10000);
    const request:BindingRequest={url:this.baseURL+'/v1/device-bindings/'+action,bearerToken:credentials.bearerToken,idempotencyKey:action==='check'?undefined:id,serialNumber:serial,userIdentifier:user};
    try{cancelTransport=this.client.send(request,(reply,error)=>{if(error){finish(undefined,error);return;}if(!reply){finish(undefined,new WaveNoteError(1103,'identityHTTPResponse'));return;}if(reply.status!==200||reply.code!=='OK'){const codes:Map<string,number>=new Map([['INVALID_CREDENTIAL',1012],['USER_IDENTITY_MISMATCH',1015],['DEVICE_BOUND_TO_ANOTHER_USER',1004],['BINDING_REJECTED',1007],['DEVICE_NOT_OWNED',1009],['UNBIND_REJECTED',1009],['RATE_LIMITED',1106],['SERVICE_UNAVAILABLE',1206],['INVALID_ARGUMENT',1201]]);finish(undefined,new WaveNoteError(codes.get(reply.code)??1103,'identityHTTP'));return;}const owner=reply.ownership,n=owner==='UNBOUND'?WaveNoteOwnership.UNBOUND:owner==='CURRENT_USER'?WaveNoteOwnership.CURRENT_USER:owner==='ANOTHER_USER'?WaveNoteOwnership.ANOTHER_USER:undefined;if(n===undefined||(action==='bind'&&n!==WaveNoteOwnership.CURRENT_USER)||(action==='unbind'&&n!==WaveNoteOwnership.UNBOUND)){finish(undefined,new WaveNoteError(1103,'ownership'));return;}finish(n,undefined);});if(finished)cancelTransport();}catch{finish(undefined,new WaveNoteError(1206,'identityHTTP'));}
  }
}
