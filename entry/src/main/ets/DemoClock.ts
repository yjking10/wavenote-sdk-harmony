export class DemoRecordingClock {
  private key = '';
  private state = 0;
  private elapsed = 0;
  private anchor = 0;
  estimated = false;
  update(state: number, name: string | undefined, mode: number, wall: number, uptime: number): void {
    if (state !== 2 && state !== 3) { this.key = ''; this.state = state; this.elapsed = 0; this.estimated = false; return; }
    const key = `${mode}:${name ?? ''}`;
    if (this.key !== key) {
      this.key = key; this.elapsed = 0;
      const text = (name ?? '').split('.')[0];
      const stamp = /^\d+$/.test(text) ? Number(text) : 0;
      this.estimated = stamp >= 1746057600 && stamp <= wall;
      if (this.estimated) this.elapsed = wall - stamp;
    } else if (this.state === 2) this.elapsed += Math.max(0, uptime - this.anchor);
    this.anchor = uptime; this.state = state;
  }
  seconds(uptime: number): number { return Math.floor(this.elapsed + (this.state === 2 ? Math.max(0, uptime - this.anchor) : 0)); }
  static text(seconds: number): string {
    const part = (value: number): string => Math.floor(value).toString().padStart(2, '0');
    return `${part(seconds / 3600)}:${part(seconds / 60 % 60)}:${part(seconds % 60)}`;
  }
}
