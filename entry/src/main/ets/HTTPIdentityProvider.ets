import { util } from '@kit.ArkTS';
import {
  WaveNoteIdentityProvider, WaveNoteOwnership, WaveNoteCompletion, WaveNoteControlCompletion,
  WaveNoteDeviceSignature, WaveNoteUserKeyPair, WaveNoteError, WaveNoteErrorCode
} from '@wavenote/sdk';

export interface CredentialSnapshot { userIdentifier: string; bearerToken: string }
export interface BindingRequest {
  url: string;
  bearerToken: string;
  idempotencyKey: string | undefined;
  serialNumber: string;
  userIdentifier: string;
}
export interface BindingReply { status: number; code: string; ownership: string | undefined }

/** The host transport enforces TLS verification, no redirects/cache, a 64 KiB response cap and cancellation. */
export interface IdentityHTTPSClient {
  send(request: BindingRequest, done: (reply: BindingReply | undefined, error: WaveNoteError | undefined) => void): () => void;
}

export interface IdentityHTTPConfiguration {
  baseURL: string;
  snapshot: () => CredentialSnapshot;
  client: IdentityHTTPSClient;
}

type BindingAction = 'check' | 'bind' | 'unbind';

interface BindingError {
  status: number;
  code: number;
}

const BINDING_ERRORS = new Map<string, BindingError>([
  ['INVALID_ARGUMENT', { status: 400, code: 1201 }],
  ['INVALID_CREDENTIAL', { status: 401, code: 1012 }],
  ['USER_IDENTITY_MISMATCH', { status: 403, code: 1015 }],
  ['BINDING_REJECTED', { status: 403, code: 1007 }],
  ['DEVICE_NOT_OWNED', { status: 403, code: 1009 }],
  ['UNBIND_REJECTED', { status: 403, code: 1009 }],
  ['DEVICE_BOUND_TO_ANOTHER_USER', { status: 409, code: 1004 }],
  ['IDEMPOTENCY_KEY_REUSED', { status: 409, code: 1201 }],
  ['REQUEST_IN_PROGRESS', { status: 409, code: 1106 }],
  ['PAYLOAD_TOO_LARGE', { status: 413, code: 1201 }],
  ['UNSUPPORTED_MEDIA_TYPE', { status: 415, code: 1201 }],
  ['RATE_LIMITED', { status: 429, code: 1106 }],
  ['INTERNAL_ERROR', { status: 500, code: 1206 }],
  ['SERVICE_UNAVAILABLE', { status: 503, code: 1206 }]
]);

/** Like the Android Demo adapter, HTTP handles ownership only. */
export class HTTPIdentityProvider implements WaveNoteIdentityProvider {
  private readonly local: WaveNoteIdentityProvider;
  private readonly http: IdentityHTTPConfiguration | undefined;
  private readonly baseURL: string;
  private readonly pending = new Map<string, () => void>();

  constructor(local: WaveNoteIdentityProvider, http?: IdentityHTTPConfiguration) {
    if (http && !/^https:\/\/[^/?#@]+(?::\d+)?(?:\/[^?#]*)?$/.test(http.baseURL)) {
      throw new Error('HTTPS service URL required');
    }
    this.local = local;
    this.http = http;
    this.baseURL = http?.baseURL.replace(/\/+$/, '') ?? '';
  }

  checkOwnership(serial: string, user: string, done: WaveNoteCompletion<WaveNoteOwnership>): void {
    if (!this.http) {
      this.local.checkOwnership(serial, user, done);
      return;
    }
    this.request(this.http, 'check', serial, user, done);
  }

  bind(serial: string, user: string, done: WaveNoteControlCompletion): void {
    if (!this.http) {
      this.local.bind(serial, user, done);
      return;
    }
    this.request(this.http, 'bind', serial, user, (_, error) => done(error));
  }

  unbind(serial: string, user: string, done: WaveNoteControlCompletion): void {
    if (!this.http) {
      this.local.unbind(serial, user, done);
      return;
    }
    this.request(this.http, 'unbind', serial, user, (_, error) => done(error));
  }

  fetchDeviceSignature(serial: string, user: string, done: WaveNoteCompletion<WaveNoteDeviceSignature>): void {
    if (!this.http) {
      this.local.fetchDeviceSignature(serial, user, done);
      return;
    }
    done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'deviceSignature'));
  }

  fetchUserKeyPair(user: string, done: WaveNoteCompletion<WaveNoteUserKeyPair>): void {
    if (!this.http) {
      this.local.fetchUserKeyPair(user, done);
      return;
    }
    done(undefined, new WaveNoteError(WaveNoteErrorCode.IDENTITY_PROVIDER_UNAVAILABLE, 'userKeyPair'));
  }

  cancelAll(): void {
    const cancellations = Array.from(this.pending.values());
    this.pending.clear();
    cancellations.forEach(cancel => cancel());
  }

  private request(http: IdentityHTTPConfiguration, action: BindingAction, serial: string, user: string,
    done: WaveNoteCompletion<WaveNoteOwnership>): void {
    const operation = 'server.' + action;
    let credentials: CredentialSnapshot;
    try {
      credentials = http.snapshot();
    } catch {
      done(undefined, new WaveNoteError(1012, operation));
      return;
    }
    if (credentials.userIdentifier !== user || !credentials.bearerToken.trim()) {
      done(undefined, new WaveNoteError(1012, operation));
      return;
    }
    if (!serial || !user || /[\r\n]/.test(credentials.bearerToken)) {
      done(undefined, new WaveNoteError(1201, operation));
      return;
    }

    const id = util.generateRandomUUID();
    let finished = false;
    let cancelTransport = (): void => {};
    const finish = (owner: WaveNoteOwnership | undefined, errorCode?: number): void => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      this.pending.delete(id);
      done(owner, errorCode === undefined ? undefined : new WaveNoteError(errorCode, operation));
    };
    const cancel = (errorCode: number): void => {
      try {
        finish(undefined, errorCode);
      } finally {
        cancelTransport();
      }
    };
    const timer = setTimeout(() => cancel(1018), 10000);
    this.pending.set(id, () => cancel(1017));

    const request: BindingRequest = {
      url: this.baseURL + '/v1/device-bindings/' + action,
      bearerToken: credentials.bearerToken,
      idempotencyKey: action === 'check' ? undefined : id,
      serialNumber: serial,
      userIdentifier: user
    };
    try {
      cancelTransport = http.client.send(request, (reply, error) => {
        if (error || !reply) {
          finish(undefined, error?.code ?? 1103);
          return;
        }
        if (reply.status !== 200 || reply.code !== 'OK') {
          const mapped = BINDING_ERRORS.get(reply.code);
          finish(undefined, mapped?.status === reply.status ? mapped.code : 1103);
          return;
        }
        const owner = this.parseOwner(reply.ownership);
        if (owner === undefined || (action === 'bind' && owner !== WaveNoteOwnership.CURRENT_USER) ||
          (action === 'unbind' && owner !== WaveNoteOwnership.UNBOUND)) {
          finish(undefined, 1103);
          return;
        }
        finish(owner);
      });
      if (finished) cancelTransport();
    } catch {
      finish(undefined, 1206);
    }
  }

  private parseOwner(value: string | undefined): WaveNoteOwnership | undefined {
    switch (value) {
      case 'UNBOUND': return WaveNoteOwnership.UNBOUND;
      case 'CURRENT_USER': return WaveNoteOwnership.CURRENT_USER;
      case 'ANOTHER_USER': return WaveNoteOwnership.ANOTHER_USER;
      default: return undefined;
    }
  }
}
