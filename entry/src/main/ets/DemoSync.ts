export interface SyncFile { readonly name: string; readonly size: number; readonly mode: number; }
export interface SyncAdapter {
  recording(cb: (state: number, error: string | null) => void): void;
  list(mode: number, cb: (files: SyncFile[] | null, error: string | null) => void): void;
  prepare?(cb: (error: string | null) => void): void;
  find(file: SyncFile, cb: (size: number | null, error: string | null, durationMilliseconds?: number) => void): void;
  download(file: SyncFile, cb: (error: string | null, safeToSwitch?: boolean, durationMilliseconds?: number) => void): () => void;
  row?(file: SyncFile, status: string, durationMilliseconds?: number): void;
  listed?(files: SyncFile[]): void;
  changed(message: string): void;
  finished(message: string): void;
}
export class DemoSync {
  busy = false;
  private generation = 0;
  private request = 0;
  private cancel: (() => void) | undefined;
  private recordingCheck: { stopRequested: boolean } | undefined;
  private files: SyncFile[] = [];
  private completed = 0;
  private switchCompletion: ((safe: boolean) => void) | undefined;
  constructor(private adapter: SyncAdapter) {}
  start(): void {
    if (this.busy) return;
    this.busy = true; this.files = []; this.completed = 0;
    const token = ++this.generation;
    const recordingCheck = { stopRequested: false };
    this.recordingCheck = recordingCheck;
    this.update('正在确认录音状态…');
    const request = ++this.request;
    this.adapter.recording((state, error) => {
      const canList = !error && state === 1 && !recordingCheck.stopRequested;
      if (!this.accept(token, request, canList)) return;
      this.recordingCheck = undefined;
      if (!canList) { this.end(error || '录音状态未停止，文件同步已暂停'); return; }
      this.list(token, 1);
    });
  }
  stopAfterRecordingCheck(): boolean {
    if (!this.recordingCheck) return false;
    this.recordingCheck.stopRequested = true;
    return true;
  }
  stop(): void {
    if (!this.busy) return;
    this.switchCompletion = undefined;
    ++this.generation; const cancel = this.cancel; this.cancel = undefined;
    this.end('同步已停止，未完成文件保留断点');
    cancel?.();
  }
  stopForSwitch(completion: (safe: boolean) => void): void {
    if (!this.busy) { completion(true); return; }
    if (this.switchCompletion) return;
    this.switchCompletion = completion;
    this.update('正在停止同步并保存断点…');
    this.cancel?.();
  }
  private valid(token: number): boolean { return this.busy && this.generation === token; }
  private accept(token: number, request: number, safe = true): boolean {
    if (!this.valid(token) || request !== this.request) return false;
    this.request++;
    const completion = this.switchCompletion;
    if (completion) {
      this.switchCompletion = undefined;
      this.end(safe ? '同步已停止，断点已保留' : '停止同步失败，未切换 Wi-Fi');
      completion(safe);
      return false;
    }
    return true;
  }
  private update(message: string): void { this.adapter.changed(message); }
  private end(message: string): void { this.busy = false; this.cancel = undefined; this.recordingCheck = undefined; this.update(message); this.adapter.finished(message); }
  private list(token: number, mode: number, noteFiles: SyncFile[] = []): void {
    this.update(mode === 1 ? '正在读取 Note 文件…' : '正在读取 Call 文件…');
    const request = ++this.request;
    this.adapter.list(mode, (files, error) => {
      if (!this.accept(token, request, !error && !!files)) return;
      if (error || !files) { this.end(error || '读取文件列表失败'); return; }
      if (mode === 1) { this.list(token, 2, files); return; }
      this.files = noteFiles.concat(files);
      this.adapter.listed?.(this.files.slice());
      if (this.files.length && this.adapter.prepare) {
        const preparation = ++this.request;
        this.adapter.prepare(error => {
          if (!this.accept(token, preparation, !error)) return;
          if (error) this.end(error); else this.next(token, 0);
        });
      } else this.next(token, 0);
    });
  }
  private next(token: number, index: number): void {
    if (!this.valid(token)) return;
    if (index >= this.files.length) { this.end(`同步完成 ${this.completed}/${this.files.length} 个文件`); return; }
    const file = this.files[index];
    if (file.size <= 0) { this.adapter.row?.(file, '空文件，无法同步'); this.next(token, index + 1); return; }
    this.update(`正在同步 ${index + 1}/${this.files.length}`);
    this.adapter.row?.(file, '检查本地音频');
    const request = ++this.request;
    this.adapter.find(file, (size, error, cachedDuration) => {
      if (!this.accept(token, request, !error)) return;
      if (error) { this.adapter.row?.(file, '查询失败'); this.end(error); return; }
      if (size === file.size) { this.adapter.row?.(file, '同步完成', cachedDuration); this.completed++; this.next(token, index + 1); return; }
      this.adapter.row?.(file, '正在同步');
      let returned = false;
      const downloadRequest = ++this.request;
      const cancel = this.adapter.download(file, (failure, safeToSwitch, duration) => {
        returned = true;
        if (!this.accept(token, downloadRequest, safeToSwitch ?? !failure)) return;
        this.cancel = undefined;
        if (failure) { this.adapter.row?.(file, '同步失败，断点已保留'); this.end(failure); return; }
        this.adapter.row?.(file, '同步完成', duration); this.completed++; this.next(token, index + 1);
      });
      if (!returned && this.valid(token)) this.cancel = cancel;
    });
  }
}
