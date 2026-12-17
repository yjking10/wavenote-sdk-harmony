import { DemoRecordingClock } from './DemoClock';
import { SyncFile } from './DemoSync';

export interface SyncRow {
  readonly status: string;
  readonly received: number;
  readonly durationMilliseconds?: number;
}

export function syncFileKey(file: SyncFile): string {
  return `${file.mode}:${file.size}:${file.name}`;
}

export function reconcileSyncRows(files: SyncFile[], previous: Map<string, SyncRow>): Map<string, SyncRow> {
  const rows = new Map<string, SyncRow>();
  for (const file of files) {
    const key = syncFileKey(file);
    rows.set(key, previous.get(key) ?? { status: '等待同步', received: 0 });
  }
  return rows;
}

export function syncSizeText(bytes: number): string {
  const units = ['B', 'KB', 'MB', 'GB'];
  let size = bytes;
  let unit = 0;
  while (size > 900 && unit < units.length - 1) {
    size /= 1000;
    unit++;
  }
  return `${size.toFixed(unit === 0 || size >= 100 ? 0 : 2)} ${units[unit]}`;
}

export function syncDurationText(milliseconds: number | undefined): string {
  if (milliseconds === undefined) return '';
  return ` · 时长 ${DemoRecordingClock.text(Math.max(0, milliseconds) / 1000)}`;
}

export function parseGain(text: string): number | null {
  if (!/^\d+$/.test(text)) return null;
  const value = Number(text);
  return Number.isSafeInteger(value) && value >= 0 && value <= 255 ? value : null;
}
export function powerLabel(value: number | undefined): string {
  return value === undefined ? '未知' : value === 0 ? '永不' : `${value} 分钟`;
}
export function transferPercent(received: number, total: number): number {
  if (!Number.isFinite(received) || !Number.isFinite(total) || total <= 0) return 0;
  return Math.floor(Math.max(0, Math.min(1, received / total)) * 100);
}
export class DemoTransferRate {
  private anchorBytes: number | null = null;
  private anchorTime: number = 0;
  private rate: number | null = null;
  sample(bytes: number, now: number): number | null {
    if (this.anchorBytes === null || bytes < this.anchorBytes || now < this.anchorTime) {
      this.anchorBytes = bytes; this.anchorTime = now; this.rate = null; return null;
    }
    const elapsed = now - this.anchorTime;
    if (elapsed >= 0.5) {
      this.rate = (bytes - this.anchorBytes) / elapsed / 1024;
      this.anchorBytes = bytes; this.anchorTime = now;
    }
    return this.rate;
  }
}
export function transferSpeedText(status: string, rate: number | null): string {
  return status === '正在同步' || status === '继续下载' ? ` · ${rate === null ? '—' : rate.toFixed(1)} KB/s` : '';
}
export function fastTransferBlockReason(ready: boolean, recordingCode: number, recordingBusy: boolean, syncBusy: boolean): string {
  if (!ready || recordingCode !== 1 || recordingBusy) return '请先停止录音并等待设备就绪';
  if (syncBusy) return '请先停止同步并等待操作结束，再开启 Wi-Fi 快传';
  return '';
}
