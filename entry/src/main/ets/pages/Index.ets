import { systemDateTime } from '@kit.BasicServicesKit';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import {
  WaveNoteSDK,
  WaveNoteSDKConfiguration,
  WaveNoteSDKDelegate,
  WaveNoteDiscoveredDevice,
  WaveNoteDevice,
  WaveNoteConnectionState,
  WaveNoteConnectionStage,
  WaveNoteError,
  WaveNoteSetting,
  WaveNoteRecordMode,
  WaveNoteFile,
  WaveNoteOperation,
  WaveNoteOperationState,
  WaveNoteTransferTransport,
  WaveNoteDeviceSettingsDelegate,
  WaveNoteDeviceSettings,
  WaveNoteSettingsSnapshot,
  WaveNoteRecordingDelegate,
  WaveNoteRecording,
  WaveNoteRecordingSnapshot,
  WaveNoteFilesDelegate,
  WaveNoteFiles,
  WaveNoteTransferProgress,
  WaveNoteLiveAudioDelegate,
  WaveNoteLiveAudio,
  WaveNoteAudioChunk,
  WaveNoteWiFiDelegate,
  WaveNoteWiFi,
  WaveNoteWiFiSnapshot,
  WaveNoteLocalAudio,
  WaveNoteMaintenanceDelegate,
  WaveNoteMaintenance,
  WaveNoteDiagnosticsConfiguration,
  WaveNoteBluetoothFirmwareUpdate,
  WaveNoteBluetoothFirmwareUpdateDelegate,
  WaveNoteOTAProgress,
  WaveNoteOTAState
} from '@wavenote/sdk';
import { NoiseSuppressionLevel, PlaybackState, PlayerEvent, WaveNoteAudioPlayer, WaveNoteAudioDenoiser } from '@wavenote/audio-engine';
import { playbackFraction, playbackTarget } from '../DemoPlayerState';
import { BuildIdentityProvider, DEMO_USER_IDENTIFIER, IDENTITY_LABEL } from '../BuildIdentityProvider';
import { HTTPIdentityProvider } from '../HTTPIdentityProvider';
import { DemoSync, SyncAdapter } from '../DemoSync';
import { DemoRecordingClock } from '../DemoClock';
import { DemoTransferRate, SyncRow, fastTransferBlockReason, parseGain, powerLabel, reconcileSyncRows,
  syncDurationText, syncFileKey, syncSizeText, transferPercent, transferSpeedText } from '../DemoPresentation';

function batterySummary(snapshot: WaveNoteSettingsSnapshot): string {
  const battery = snapshot.batteryLevel === undefined ? '未知' : `${snapshot.batteryLevel}%`;
  const charging = snapshot.charging === 1 ? '充电中' : snapshot.charging === 0 ? '未充电' : '未知';
  return `${battery} · ${charging}`;
}

@Entry
@Component
struct Index {
  @State @Watch('resetPageScroll') private page: string = 'home';
  @State private draft: string = '';
  @State private infoTitle: string = '';
  @State private infoText: string = '';
  @State private ready: boolean = false;
  @State private selecting: boolean = false;
  @State private configured: boolean = false;
  @State private saveLiveToFile: boolean = false;
  @State private status: string = '未配置';
  @State private devices: WaveNoteDiscoveredDevice[] = [];
  @State private fileList: WaveNoteFile[] = [];
  @State private localDownloads: WaveNoteLocalAudio[] = [];
  @State private localDownloadsStatus: string = '';
  private localDownloadsRequest: number = 0;
  @State private mode: number = 1;
  @State private settingIndex: number = 3;
  @State private gain: string = '10';
  @State private quality: string = '4';
  @State private bitrate: string = '32';
  @State private autoPowerOff: string = '10';
  @State private detail: string = '设备状态未知';
  @State private otaProgressLabel: string = '';
  @State private otaCanCancel: boolean = false;
  @State private otaStatus: string = '';
  @State private otaSelected: boolean = false;
  @State private otaSelecting: boolean = false;
  @State private otaBusy: boolean = false;
  private otaFile: string = '';
  private otaSelectionEpoch: number = 0;
  @State private settingsDetail: string = '设置字段未知';
  @State private recordingState: string = '未知';
  @State private recordingFile: string = '未知';
  @State private recordingTime: string = '00:00:00';
  @State private recordingEstimated: boolean = false;
  @State private recordMode: number = 1;
  @State private settingsSnapshot: WaveNoteSettingsSnapshot = new WaveNoteSettingsSnapshot();
  @State private settingBusy: boolean = false;
  @State private fastActive: boolean = false;
  @State private fastSwitchPending: boolean = false;
  @State private recordingCode: number = 0;
  @State private syncBusy: boolean = false;
  @State private recordingBusy: boolean = false;
  @State private syncMessage: string = '连接后检查录音状态';
  @State private syncFiles: WaveNoteFile[] = [];
  @State private syncRows: Map<string, SyncRow> = new Map();
  @State private activeFile: string = '';
  @State private syncSpeed: number | null = null;
  @State private transferState: string = '无传输';
  @State private wifiState: string = '关闭';
  @State private audioBytes: number = 0;
  @State private log: string = '';
  @State private debugLogEnabled: boolean = true;
  @State private savedPath: string = '';
  @State private currentSerial: string = '';
  @State private playerName: string = '';
  @State private playerMessage: string = '';
  @State private playerPosition: number = 0;
  @State private playerDuration: number = 0;
  @State private playerPreparing: boolean = false;
  @State private playerPlaying: boolean = false;
  @State private playerExporting: boolean = false;
  @State private playerExportProgress: number = 0;
  @State private playerNoise: NoiseSuppressionLevel = NoiseSuppressionLevel.BALANCED;
  private playerPath: string = '';
  private player: WaveNoteAudioPlayer | undefined;
  private playerGeneration: number = 0;
  private sdkDelegate: WaveNoteSDKDelegate = {
    didUpdateBluetoothState: (state): void => {
      this.bluetoothStatus = ['未知', '无权限', '不支持', '蓝牙关闭', '蓝牙开启', '重置中'][state] ?? '未知';
    },
    didChangeBindingState: (state): void => {
      this.append('绑定状态 ' + state);
    },
    didChangeUnbindingState: (state): void => {
      this.append('解绑状态 ' + state);
    },
    didChangeConnectionState: (state: WaveNoteConnectionState, device: WaveNoteDevice | undefined): void => {
      const wasReady = this.ready;
      this.ready = state === WaveNoteConnectionState.READY;
      if (this.fastActive) {
        if (this.ready) {
          this.finishFastIfRestored();
        }
        return;
      }
      this.status = ['已断开', '扫描中', '绑定中', '连接中', '发现服务', '已就绪', '重连中', '失败'][state];
      if (state === WaveNoteConnectionState.READY || state === WaveNoteConnectionState.FAILED ||
        state === WaveNoteConnectionState.DISCONNECTED) {
        this.selecting = false;
      }
      if (this.ready && !wasReady) {
        this.session++;
        this.currentSerial = device?.serialNumber ?? this.currentSerial;
        this.scheduleSync();
      } else if (!this.ready && wasReady) {
        this.session++;
        this.stopSync();
        this.closePlayer();
        this.recordingBusy = false;
        this.settingBusy = false;
        this.settingsSnapshot = new WaveNoteSettingsSnapshot();
        this.recordingCode = 0;
        this.clock.update(0, undefined, 1, Date.now() / 1000,
          systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) / 1000);
        this.syncFiles = [];
        this.syncRows = new Map();
      }
      if (!this.ready && this.page !== 'home' && this.page !== 'ota' && this.page !== 'localDownloads') {
        this.page = 'home';
      }
    },
    didUpdateConnectionStage: (stage: WaveNoteConnectionStage): void => {
      this.append('连接阶段 ' + stage);
    },
    didUpdateDiscoveredDevices: (devices: WaveNoteDiscoveredDevice[]): void => {
      this.devices = devices;
    },
    didUpdateDevice: (device: WaveNoteDevice): void => {
      this.currentSerial = device.serialNumber;
      this.detail = `电量 ${device.battery < 0 ? '未知' : device.battery + '%'} · 固件 ${device.firmware ?? '未知'}`;
    },
    didReceiveError: (error: WaveNoteError): void => {
      this.result(error);
    }
  };
  @State private bluetoothStatus: string = '未知';
  @State private pageIndex: string = '0';
  @State private fileCount: string = '未知';
  @State private diagnosticDays: string = '7';
  @State private diagnosticMegabytes: string = '2';
  private pageScroller: Scroller = new Scroller();
  private clock: DemoRecordingClock = new DemoRecordingClock();
  private clockTimer: number = -1;
  private fastFallback: ((error: string | null) => void) | undefined;
  private fastTimeout: number = -1;
  private fastCancelling: boolean = false;
  private fastDownloading: boolean = false;
  private transferRate: DemoTransferRate = new DemoTransferRate();
  private syncTransport: WaveNoteTransferTransport = WaveNoteTransferTransport.BLUETOOTH;
  private sync: DemoSync | undefined;
  private syncTimer: number = -1;
  private session: number = 0;
  private syncOperation: WaveNoteOperation | undefined;
  private filesDelegate: WaveNoteFilesDelegate = {
    didUpdate: (files: WaveNoteFiles, p: WaveNoteTransferProgress): void => {
      this.transferState =
        `状态 ${p.state} · 下载 ${p.receivedBytes}/${p.totalBytes} · 封装 ${p.convertedBytes}/${p.totalBytes}`;
      if (this.syncOperation?.identifier === p.operationID && this.activeFile) {
        const row = this.syncRows.get(this.activeFile);
        if (row) {
          let status = row.status;
          if (p.state === WaveNoteOperationState.PREPARING || p.state === WaveNoteOperationState.CHECKING_STORAGE) {
            status = '检查断点';
          } else if (p.state === WaveNoteOperationState.RESUMING) {
            status = '继续下载';
          } else if (p.state === WaveNoteOperationState.RUNNING) {
            status = '正在同步';
            this.syncSpeed = this.transferRate.sample(p.receivedBytes,
              systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) / 1000);
          } else if (p.state === WaveNoteOperationState.FINISHING) {
            status = `正在生成音频文件 ${transferPercent(p.convertedBytes, p.totalBytes)}%`;
            this.syncSpeed = null;
          } else if (p.state === WaveNoteOperationState.REPACKAGING) {
            status = '重新封装';
            this.syncSpeed = null;
          }
          this.updateSyncRow(this.activeFile, { status, received: Math.max(0, Math.min(p.receivedBytes, p.totalBytes)) });
        }
      }
    }
  };
  private liveOperation: WaveNoteOperation | undefined;
  private sdk: WaveNoteSDK = WaveNoteSDK.getInstance(getContext(this) as common.UIAbilityContext);
  private provider: HTTPIdentityProvider = new HTTPIdentityProvider(
    new BuildIdentityProvider(getContext(this) as common.UIAbilityContext));
  private operation: WaveNoteOperation | undefined;
  private otaDelegate: WaveNoteBluetoothFirmwareUpdateDelegate = {
    didUpdate: (_updater: WaveNoteBluetoothFirmwareUpdate, progress: WaveNoteOTAProgress): void => {
      this.applyOTAProgress(progress);
    }
  };

  private settingsDelegate: WaveNoteDeviceSettingsDelegate = {
    didUpdate: (settings: WaveNoteDeviceSettings, snapshot: WaveNoteSettingsSnapshot): void => {
      this.settingsSnapshot = snapshot;
      this.settingsDetail = `设备 ${snapshot.deviceName ?? '未知'} · 固件 ${snapshot.firmwareVersion ??
        '未知'} · Wi-Fi版本 ${snapshot.wifiVersion ?? '未知'}\n电量 ${snapshot.batteryLevel ??
        '未知'} · 充电 ${snapshot.charging ?? '未知'} · 激活 ${snapshot.activated ??
        '未知'}\n麦克风增益 ${snapshot.microphoneGain ?? '未知'} · 振动增益 ${snapshot.vibrationGain ??
        '未知'} · 码率 ${snapshot.bitrate ?? '未知'} · 质量 ${snapshot.quality ??
        '未知'}\n通话麦克风 ${snapshot.callMicrophone ?? '未知'} · 边录边传 ${snapshot.liveStreaming ??
        '未知'} · 设备日志 ${snapshot.deviceLog ?? '未知'}\n存储 ${snapshot.storageUsed ??
        '未知'}/${snapshot.storageTotal ?? '未知'}（固件单位） · 自动关机 ${snapshot.autoPowerOffMinutes ??
        '未知'} 分钟\nUSB功能 ${snapshot.usbEnabled ?? '未知'} · USB连接 ${snapshot.usbConnected ?? '未知'}`;
    }
  };
  private maintenanceDelegate: WaveNoteMaintenanceDelegate = {
    didFinish: (_maintenance: WaveNoteMaintenance, _operationID: string, error: WaveNoteError | undefined): void => {
      this.append(error ? '维护终态：失败或结果未确认' : '维护终态：已按接口约定确认');
    }
  };
  private recordingDelegate: WaveNoteRecordingDelegate = {
    didUpdate: (recording: WaveNoteRecording, snapshot: WaveNoteRecordingSnapshot): void => {
      const previous = this.recordingCode;
      this.clock.update(snapshot.state, snapshot.fileName, snapshot.mode, Date.now() / 1000,
        systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) / 1000);
      this.recordingEstimated = this.clock.estimated;
      this.recordMode = snapshot.mode;
      this.recordingCode = snapshot.state;
      this.recordingState = ['未知', '停止', '录音中', '暂停'][snapshot.state];
      this.recordingFile = snapshot.fileName ?? '未知';
      if (snapshot.state === 2 || snapshot.state === 3) {
        this.closePlayer();
        if (this.page === 'player') this.page = 'home';
      }
      if (snapshot.state !== 1 && this.syncBusy && !this.sync?.stopAfterRecordingCheck()) {
        this.stopSync();
      }
      if (this.ready && (previous === 2 || previous === 3) && snapshot.state === 1) {
        this.scheduleSync();
      }
    }
  };
  private liveDelegate: WaveNoteLiveAudioDelegate = {
    didReceive: (audio: WaveNoteLiveAudio, chunk: WaveNoteAudioChunk): void => {
      this.audioBytes += chunk.data.length;
    }, didUpdate: (audio: WaveNoteLiveAudio, p: WaveNoteTransferProgress): void => {
      this.append('实时流状态 ' + p.state);
      if (p.state === 3 && p.file) {
        this.savedPath = p.file;
        this.append('实时 Ogg 已完整保存，可导出');
      }
      if (p.error) {
        this.result(p.error);
      }
    }
  };
  private wifiDelegate: WaveNoteWiFiDelegate = {
    didUpdate: (wifi: WaveNoteWiFi, snapshot: WaveNoteWiFiSnapshot): void => {
      this.wifiState =
        ['关闭', '启用热点', '等待系统连接', '连接 TCP', 'TCP 就绪', '关闭中', '恢复蓝牙', '失败'][snapshot.state];
      if (this.fastActive && snapshot.state === 0) {
        this.finishFastIfRestored();
      }
      if (this.fastActive && snapshot.state === 7 && snapshot.error?.operation === 'restoreBluetooth') {
        this.failFast(
          '蓝牙恢复失败，请重新扫描连接');
      }
    }
  };

  aboutToAppear(): void {
    this.sdk.openLog(this.debugLogEnabled, message => this.appendSDKLog(message));
    this.setupSync();
    this.clockTimer = setInterval(() => {
      this.recordingTime =
        DemoRecordingClock.text(this.clock.seconds(systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) / 1000));
    }, 1000);
    this.bluetoothStatus =
      ['未知', '无权限', '不支持', '蓝牙关闭', '蓝牙开启', '重置中'][this.sdk.bluetoothState] ?? '未知';
    this.sdk.delegate = this.sdkDelegate;
    this.sdk.deviceSettings.delegate = this.settingsDelegate;
    this.sdk.recording.delegate = this.recordingDelegate;
    this.sdk.files.delegate = this.filesDelegate;
    this.sdk.liveAudio.delegate = this.liveDelegate;
    this.sdk.wifi.delegate = this.wifiDelegate;
    this.sdk.maintenance.delegate = this.maintenanceDelegate;
    this.sdk.bluetoothFirmwareUpdate.delegate = this.otaDelegate;
    this.applyOTAProgress(this.sdk.bluetoothFirmwareUpdate.snapshot);
    if (!this.configured) {
      this.configure();
    }
  }

  aboutToDisappear(): void {
    this.closePlayer();
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
    }
    this.session++;
    this.stopSync();
    this.sdk.delegate = undefined;
    this.sdk.deviceSettings.delegate = undefined;
    this.sdk.recording.delegate = undefined;
    this.sdk.files.delegate = undefined;
    this.sdk.liveAudio.delegate = undefined;
    this.sdk.wifi.delegate = undefined;
    this.sdk.maintenance.delegate = undefined;
    this.sdk.bluetoothFirmwareUpdate.delegate = undefined;
    this.discardOTASelection();
  }

  onBackPress(): boolean {
    if (this.page !== 'home') {
      this.back();
      return true;
    }
    return false;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        if (this.page !== 'home') {
          Button('返回')
            .type(ButtonType.Normal)
            .backgroundColor('#E7E7E7')
            .fontColor('#1C252E')
            .fontSize(14)
            .onClick(() => this.back())
        }
        Text(this.page === 'home' ? (this.ready && this.currentSerial ? this.currentSerial : 'WaveNote') :
          this.page === 'player' ? '播放器' : this.page === 'settings' ? '设备设置' : this.page === 'ota' ? '蓝牙固件升级' : this.page === 'recording' ? '当前录音' :
            this.page === 'files' ? '设备文件' : this.page === 'localDownloads' ? '本地下载' : this.page === 'mic' ? '麦克风增益' :
              this.page === 'vcs' ? '振动传感器增益' : this.page === 'power' ? '自动关机' :
                this.page === 'recordingDuration' ? '录音文件时长' :
                this.page === 'info' ? this.infoTitle :
                  this.page === 'advanced' ? '高级工具' : this.page === 'live' ? '实时音频' : '维护与诊断')
          .fontSize(this.page === 'home' && this.ready ? 14 : 20)
          .fontWeight(this.page === 'home' && this.ready ? FontWeight.Normal : FontWeight.Bold)
          .fontColor(this.page === 'home' && this.ready ? '#176C83' : '#1C252E')
          .layoutWeight(1)
          .onClick(() => {
            if (this.page === 'home') {
              this.openSettings();
            }
          })
        if (this.page === 'home') {
          Button('导出日志')
            .type(ButtonType.Normal)
            .backgroundColor('#EDF4F5')
            .fontColor('#176C83')
            .fontSize(14)
            .borderRadius(8)
            .height(40)
            .padding({ left: 14, right: 14 })
            .onClick(() => this.exportDiagnostics())
        }
      }
      .padding({
        left: 20,
        right: 20,
        top: 12,
        bottom: 12
      })
      .width('100%')
      .backgroundColor('#FFFFFF')

      Scroll(this.pageScroller) {
        Column({ space: 0 }) {
          if (this.page === 'home') {
            this.title('连接设备')
            this.listRow(this.status === '扫描中' ? '正在扫描…' : '开始扫描', '', () => {
              if (this.configured) {
                void this.scan();
              }
            }, this.configured && !this.selecting && !this.ready && this.status !== '扫描中')
            this.listRow('蓝牙：' + this.bluetoothStatus, '', () => {
            })
            Row({ space: 8 }) {
              Circle().width(7).height(7).fill(this.ready ? '#176C83' : '#95A2AB')
              Text(this.status).fontSize(13).fontColor('#5A6773').layoutWeight(1)
            }.width('100%').padding({ left: 20, right: 20, top: 12, bottom: 4 })
            Text(IDENTITY_LABEL).fontSize(12).fontColor('#738087').width('100%')
              .padding({ left: 35, right: 20, bottom: 12 })
            this.listRow('本地下载', '', () => {
              this.page = 'localDownloads';
              this.refreshLocalDownloads();
            })
            if (this.status === '扫描中') {
              this.listRow('停止扫描', '', () => this.sdk.stopScanning())
            }
            if (this.ready) {
              this.title('录音控制')
              if (this.recordingCode === 1 && !this.syncBusy && !this.recordingBusy && !this.fastActive) {
                this.listRow('开始录音', '设备空闲时开始录音', () => this.controlRecording(true), true)
              } else {
                this.listRow('开始录音', '设备空闲时开始录音', () => this.controlRecording(true), false)
              }
              if ((this.recordingCode === 2 || this.recordingCode === 3) && !this.syncBusy &&
                !this.recordingBusy && !this.fastActive) {
                this.listRow('停止录音', '结束正在进行或已暂停的录音', () => this.controlRecording(false), true, true)
              } else {
                this.listRow('停止录音', '结束正在进行或已暂停的录音', () => this.controlRecording(false), false, true)
              }
            }
            if (this.ready || this.fastActive) {
              if (!this.fastActive && (this.recordingCode === 2 || this.recordingCode === 3)) {
                this.title('当前录音')
                this.listRow(this.recordingCode === 3 ? '录音已暂停' : '正在录音',
                  '点击查看当前文件名和录音时长 · 文件同步已暂停', () => {
                    this.page = 'recording';
                  })
              } else {
                this.title('录音文件')
                this.syncRow()
                this.listRow(this.fastSwitchPending ? '正在切换 Wi-Fi 快传' :
                  this.fastActive ? '关闭 Wi-Fi 快传' : '使用 Wi-Fi 快传', this.wifiState, () => this.toggleFast())
                ForEach(this.syncFiles, (file: WaveNoteFile) => {
                  Row({ space: 12 }) {
                    Column({ space: 4 }) {
                      Text(file.name).fontSize(16).fontWeight(FontWeight.Medium).fontColor('#1C252E')
                        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                      Text(`${file.mode === 1 ? 'Note' : 'Call'} · ${this.syncRows.get(syncFileKey(file))?.status ??
                        '等待同步'} · ${transferPercent(this.syncRows.get(syncFileKey(file))?.received ?? 0, file.size)}%${
                        this.syncBusy && this.activeFile === syncFileKey(file) ?
                          transferSpeedText(this.syncRows.get(syncFileKey(file))?.status ?? '', this.syncSpeed) : ''}${
                        syncDurationText(this.syncRows.get(syncFileKey(file))?.durationMilliseconds)}`)
                        .fontSize(13)
                        .fontColor('#5A6773')
                        .width('100%')
                      Text(`${syncSizeText(this.syncRows.get(syncFileKey(file))?.received ?? 0)} / ${syncSizeText(file.size)}`)
                        .fontSize(13)
                        .fontColor('#5A6773')
                        .width('100%')
                    }.layoutWeight(1).alignItems(HorizontalAlign.Start)

                    if (this.syncRows.get(syncFileKey(file))?.status === '同步完成') {
                      Column({ space: 4 }) {
                        Button('播放').type(ButtonType.Normal).fontSize(14).fontColor('#FFFFFF')
                          .backgroundColor('#176C83').borderRadius(8).width(64).height(36)
                          .enabled(this.ready && !this.syncBusy).onClick(() => this.openPlayer(file))
                        Button('导出').type(ButtonType.Normal).fontSize(14).fontColor('#176C83')
                          .backgroundColor('#EDF4F5').borderRadius(8).width(64).height(36)
                          .enabled(this.ready && !this.syncBusy).onClick(() => this.exportLocalAudio(file))
                      }
                    } else {
                      Progress({
                        value: transferPercent(this.syncRows.get(syncFileKey(file))?.received ?? 0, file.size),
                        total: 100,
                        type: ProgressType.Linear
                      }).width(80).color('#176C83')
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 74 })
                  .padding({
                    left: 20,
                    right: 20,
                    top: 14,
                    bottom: 14
                  })
                  .backgroundColor('#FFFFFF')
                  .border({ width: { bottom: 1 }, color: '#E8ECEF' })
                  .gesture(LongPressGesture().onAction(() => {
                    if (this.ready && !this.syncBusy && this.syncRows.get(syncFileKey(file))?.status === '同步完成') {
                      this.deleteLocal(file);
                    }
                  }))
                }, (file: WaveNoteFile) => syncFileKey(file))
                if (!this.syncBusy && this.syncFiles.length === 0 && this.syncMessage.startsWith('同步完成')) {
                  Text('暂无录音文件').fontSize(14).fontColor('#738087').width('100%')
                    .backgroundColor('#FFFFFF').padding({ left: 20, right: 20, top: 18, bottom: 18 })
                }
                this.note(
                  '音频仅保存在本机。长按已完成文件可删除本地音频；停止同步会保留断点，如设备未确认停止，需重新连接。')
              }
              if (this.ready) {
                this.listRow('设备设置', this.detail, () => this.openSettings(), !this.syncBusy && !this.fastActive)
                this.listRow('设备文件与快传', this.transferState, () => {
                  this.page = 'files';
                  this.loadFiles();
                }, !this.syncBusy && !this.fastActive)
              }
            } else if (!this.selecting) {
              this.title('附近设备')
              if (this.devices.length === 0) {
                this.note('扫描后，附近的 Note 设备会显示在这里。')
              }
              ForEach(this.devices, (device: WaveNoteDiscoveredDevice) => {
                this.listRow(device.serialNumber, `${device.name ?? 'Note'} · ${device.rssi} dBm`,
                  () => this.bindConnect(device))
              }, (device: WaveNoteDiscoveredDevice) => device.serialNumber)
            }
            this.listRow('维护与诊断', '', () => {
              this.page = 'maintenance';
            })
          }
          if (this.page === 'localDownloads') {
            this.listRow('刷新', this.localDownloadsStatus, () => this.refreshLocalDownloads())
            ForEach(this.localDownloads, (audio: WaveNoteLocalAudio) => {
              this.listRow(audio.fileName,
                `${audio.serialNumber ?? ''} · ${audio.mode === 1 ? 'Note' : 'Call'} · ${syncSizeText(audio.oggBytes ?? 0)}${
                  syncDurationText(audio.durationMilliseconds)}\n${new Date(audio.completedMilliseconds ?? 0).toLocaleString()} · 点按删除`,
                () => this.removeLocalDownload(audio))
            }, (audio: WaveNoteLocalAudio) => audio.file)
          }
          if (this.page === 'ota') {
            Text(this.ready ? '业务蓝牙已就绪' : '业务蓝牙未就绪')
              .fontSize(13)
              .fontColor('#5A6773')
              .width('100%')
              .padding({ left: 20, right: 20, top: 12, bottom: 12 })
            this.note('请先确认固件适用于当前设备，升级过程中保持设备供电。')
            this.listRow('选择本地固件', this.otaSelected ? '已选择' : '', () => {
              void this.selectOTAFirmware();
            }, !this.otaBusy && !this.otaSelecting)
            if (this.otaProgressLabel) {
              Text(this.otaProgressLabel)
                .fontSize(13)
                .fontColor('#5A6773')
                .width('100%')
                .padding({ left: 20, right: 20, top: 12, bottom: 12 })
            }
            if (this.otaStatus) {
              Text(this.otaStatus)
                .fontSize(13)
                .fontColor('#5A6773')
                .width('100%')
                .padding({ left: 20, right: 20, top: 12, bottom: 12 })
            }
            Button('开始升级')
              .enabled(this.ready && this.otaSelected && !this.otaBusy && !this.otaSelecting)
              .onClick(() => this.confirm('确认使用所选固件升级当前设备', () => this.startOTA()))
            if (this.otaBusy) {
              Button('取消升级')
                .enabled(this.otaCanCancel)
                .onClick(() => this.sdk.bluetoothFirmwareUpdate.cancel(error => {
                  if (error) this.otaStatus = '取消请求未完成（' + error.code + '）';
                }))
            }
          }
          if (this.page === 'settings') {
            this.title('通用')
            this.listRow('刷新设备状态', '', () => this.sdk.refreshDeviceInformation(), !this.settingBusy)
            Text(this.status)
              .fontSize(13)
              .fontColor('#5A6773')
              .width('100%')
              .padding({
                left: 20,
                right: 20,
                top: 12,
                bottom: 12
              })
            this.listRow('设备名称', this.settingsSnapshot.deviceName ?? '未知', () => {
            })
            this.listRow('SN', this.currentSerial || '未知', () => {
            })
            this.listRow('模式', this.recordMode === 1 ? 'Note 模式' : 'Call 模式', () => this.showInfo('录音模式',
              `当前：${this.recordMode === 1 ? 'Note 模式' :
                'Call 模式'}\n\n请使用设备物理开关切换模式，页面随设备状态更新。`))
            this.listRow('电量', batterySummary(this.settingsSnapshot),
              () => this.showInfo('电量', batterySummary(this.settingsSnapshot)))
            Row({ space: 8 }) {
              Button('获取充电状态').layoutWeight(1)
                .onClick(() => this.queryBatterySetting(WaveNoteSetting.CHARGING))
              Button('获取电量').layoutWeight(1)
                .onClick(() => this.queryBatterySetting(WaveNoteSetting.BATTERY))
            }
            .width('100%')
            .padding({ left: 20, right: 20, bottom: 8 })
            .backgroundColor('#FFFFFF')
            .enabled(this.ready && !this.settingBusy && !this.syncBusy && !this.fastActive)
            this.listRow('存储',
              `${this.settingsSnapshot.storageUsed ?? '未知'} / ${this.settingsSnapshot.storageTotal ?? '未知'}`,
              () => this.showInfo('设备存储', '容量保留设备原始单位，此页面仅查看使用情况。'))
            this.listRow('固件版本', this.settingsSnapshot.firmwareVersion ?? '未知', () => {
            })
            this.listRow('蓝牙固件升级', '', () => { this.page = 'ota'; })
            this.listRow('自动关机', powerLabel(this.settingsSnapshot.autoPowerOffMinutes), () => {
              this.page = 'power';
            }, !this.settingBusy)
            this.title('隐私与安全')
            Row() {
              Text('USB 访问 · ' + (this.settingsSnapshot.usbEnabled === 1 ? '已开启' :
                this.settingsSnapshot.usbEnabled === 0 ? '已关闭' : '未知'))
                .fontSize(16)
                .fontColor('#1C252E')
                .layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.settingsSnapshot.usbEnabled === 1 })
                .enabled(!this.settingBusy &&
                  (this.settingsSnapshot.usbEnabled === 0 || this.settingsSnapshot.usbEnabled === 1))
                .onChange(v => this.settingControl(done => {
                  this.sdk.deviceSettings.setUSBEnabled(v, done)
                }))
            }.padding(20).width('100%').backgroundColor('#FFFFFF')

            this.note('开启后允许通过 USB 访问设备内容。此状态不表示线缆是否连接。')
            this.title('高级录音设置')
            this.listRow('录音文件时长', '1–5 小时', () => {
              this.page = 'recordingDuration';
            }, !this.settingBusy)
            this.listRow('麦克风增益', String(this.settingsSnapshot.microphoneGain ?? '未知'), () => {
              this.draft = this.settingsSnapshot.microphoneGain?.toString() ?? '';
              this.page = 'mic';
            }, !this.settingBusy)
            this.listRow('振动传感器增益', String(this.settingsSnapshot.vibrationGain ?? '未知'), () => {
              this.draft = this.settingsSnapshot.vibrationGain?.toString() ?? '';
              this.page = 'vcs';
            }, !this.settingBusy)
            this.note('原始整数 0–255，数值不代表分贝或百分比。')
            this.title('调试')
            Row() {
              Text('设备文件 Log · ' + (this.settingsSnapshot.deviceLog === 1 ? '打开' :
                this.settingsSnapshot.deviceLog === 0 ? '关闭' : '未知'))
                .fontSize(16)
                .fontColor('#1C252E')
                .layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.settingsSnapshot.deviceLog === 1 })
                .enabled(!this.settingBusy && this.settingsSnapshot.deviceLog !== undefined)
                .onChange(v => this.settingControl(done => {
                  this.sdk.maintenance.setDeviceLogEnabled(v, done)
                }))
            }.padding(20).width('100%').backgroundColor('#FFFFFF')

            this.note('设备日志与 SDK 调试日志独立。')
            this.title('连接管理')
            this.listRow('断开连接', '', () => this.sdk.disconnectDevice(), !this.settingBusy, true)
            this.listRow('解绑设备', '', () => this.confirmUnbind(false), !this.settingBusy, true)
            this.listRow('解绑设备并清空内容', 'R202 会清空设备内容',
              () => this.confirmUnbind(true), !this.settingBusy, true)
            this.note(IDENTITY_LABEL)
            this.listRow('高级工具', '', () => {
              this.page = 'advanced';
            })
          }
          if (this.page === 'mic' || this.page === 'vcs') {
            this.title('原始增益值')
            this.note('请输入 0–255 整数，点击保存后等待设备回读确认。')
            TextInput({ text: this.draft, placeholder: '0–255' })
              .type(InputType.Number)
              .fontSize(28)
              .margin({
                left: 20,
                right: 20,
                top: 16,
                bottom: 16
              })
              .enabled(!this.settingBusy)
              .onChange(v => this.draft = v)
            Row({ space: 8 }) {
              Button('−1').layoutWeight(1).enabled(!this.settingBusy).onClick(() => {
                this.draft = String(Math.max(0, (parseGain(this.draft) ?? 0) - 1));
              })
              Button('+1').layoutWeight(1).enabled(!this.settingBusy).onClick(() => {
                this.draft = String(Math.min(255, (parseGain(this.draft) ?? 0) + 1));
              })
            }.padding({ left: 20, right: 20 }).width('100%')

            this.listRow('保存', '', () => this.saveGain(), !this.settingBusy)
            Text(this.status)
              .fontSize(13)
              .fontColor('#5A6773')
              .width('100%')
              .padding({
                left: 20,
                right: 20,
                top: 12,
                bottom: 12
              })
          }
          if (this.page === 'power') {
            this.title('空闲等待时间')
            this.note('当前：' + powerLabel(this.settingsSnapshot.autoPowerOffMinutes))
            ForEach([1, 15, 30, 60, 300, 0], (minutes: number) => {
              this.listRow(powerLabel(minutes), this.settingsSnapshot.autoPowerOffMinutes === minutes ? '已选择' : '',
                () => this.settingControl(done => {
                  this.sdk.deviceSettings.setAutoPowerOff(minutes, done)
                }), !this.settingBusy)
            }, (minutes: number) => String(minutes))
            Text(this.status)
              .fontSize(13)
              .fontColor('#5A6773')
              .width('100%')
              .padding({
                left: 20,
                right: 20,
                top: 12,
                bottom: 12
              })
            this.listRow('立即关机', '将中断设备连接；结果可能未确认',
              () => this.confirm('立即关机', () => this.settingControl(done => {
                this.sdk.maintenance.shutdown(done)
              })), !this.settingBusy, true)
          }
          if (this.page === 'recordingDuration') {
            this.note('达到所选时长后，设备创建新文件并继续录音。')
            ForEach([1, 2, 3, 4, 5], (hours: number) => {
              this.listRow(`${hours} 小时`, hours === 5 ? '设备默认' : '', () => {
                this.settingControl(done => {
                  this.sdk.deviceSettings.setMaximumRecordingDuration(hours, done)
                }, `录音文件时长已设为 ${hours} 小时`)
              }, !this.settingBusy)
            }, (hours: number) => String(hours))
            this.note(this.status)
          }
          if (this.page === 'info') {
            this.note(this.infoText)
          }
          if (this.page === 'player') {
            this.title(this.playerName)
            this.note('实时播放可选择降噪等级；导出会在后台生成降噪 WAV，原始录音不会被修改。')
            Slider({ value: playbackFraction(this.playerPosition, this.playerDuration) * 1000, min: 0, max: 1000 })
              .enabled(!this.playerPreparing && this.playerDuration > 0)
              .onChange((value: number, mode: SliderChangeMode) => {
                if (mode === SliderChangeMode.End) this.seekPlayer(this.playerDuration * value / 1000);
              }).padding({ left: 20, right: 20, top: 16 })
            Row() {
              Text(DemoRecordingClock.text(Math.floor(this.playerPosition / 1000))).fontSize(14).fontColor('#5A6773').layoutWeight(1)
              Text(DemoRecordingClock.text(Math.floor(this.playerDuration / 1000))).fontSize(14).fontColor('#5A6773')
            }.width('100%').padding({ left: 20, right: 20 })
            Row({ space: 8 }) {
              Button('后退 15 秒').enabled(!this.playerPreparing).onClick(() => this.seekPlayer(this.playerPosition - 15000))
              Button(this.playerPlaying ? '暂停' : '播放').enabled(!this.playerPreparing && !this.playerExporting)
                .onClick(() => this.togglePlayer())
              Button('前进 15 秒').enabled(!this.playerPreparing).onClick(() => this.seekPlayer(this.playerPosition + 15000))
            }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 12, bottom: 12 })
            this.title('降噪等级')
            Row({ space: 4 }) {
              this.noiseButton('关闭', NoiseSuppressionLevel.OFF)
              this.noiseButton('轻度', NoiseSuppressionLevel.LIGHT)
              this.noiseButton('均衡', NoiseSuppressionLevel.BALANCED)
              this.noiseButton('强力', NoiseSuppressionLevel.STRONG)
            }.width('100%').justifyContent(FlexAlign.Center)
            Button(this.playerExporting ? '正在导出降噪音频…' : '导出降噪 WAV')
              .enabled(!this.playerPreparing && !this.playerExporting && this.playerNoise !== NoiseSuppressionLevel.OFF)
              .width('90%').margin({ top: 12 }).onClick(() => { void this.exportDenoised(); })
            if (this.playerExporting) {
              Progress({ value: this.playerExportProgress * 100, total: 100, type: ProgressType.Linear })
                .width('90%').color('#176C83')
            }
            Text(this.playerMessage).fontSize(13).fontColor('#5A6773').width('100%')
              .padding({ left: 20, right: 20, top: 12, bottom: 12 })
          }
          if (this.page === 'recording') {
            this.title('当前录音')
            this.listRow('状态', this.recordingState, () => {
            })
            this.listRow('文件名称', this.recordingFile, () => {
            })
            this.listRow(this.recordingEstimated ? '录音时长（估算）' : '本次连接已观察时长', this.recordingTime, () => {
            })
            this.note(
              '设备没有提供总时长字段。文件名含有效 Unix 秒时间戳时据此估算，并扣除本次连接观察到的暂停；连接前的暂停无法还原。停止录音后自动同步文件。')
            this.listRow('实时音频工具', '', () => {
              this.page = 'live';
            })
          }
          if (this.page === 'advanced') {
            Text(this.detail).width('100%')
            Text(this.settingsDetail).fontSize(13).width('100%')
            Button('刷新设备信息').onClick(() => this.sdk.refreshDeviceInformation())
            Select([{ value: '录音状态' }, { value: '通话麦克风' }, { value: '硬件信息' }, { value: '电量' },
              { value: '充电状态' }, { value: '麦克风增益' }, { value: '振动增益' }, { value: '码率' },
              { value: '质量' }, { value: '边录边传' }, { value: '设备日志' }, { value: '激活状态' }, { value: '存储' },
              { value: '自动关机' }, { value: 'Wi-Fi版本' }, { value: 'USB连接' }])
              .selected(3)
              .onSelect(index => this.settingIndex = index >= 11 ? index + 1 : index)
            Button('查询所选状态').onClick(() => {
              this.operation =
                this.sdk.deviceSettings.query(this.settingIndex as WaveNoteSetting, (_, e) => this.result(e));
            })
            Row() {
              TextInput({ text: this.gain, placeholder: '增益0–255' }).layoutWeight(1).onChange(v => this.gain = v);
              Button('麦克风').onClick(() => this.settingControl(done => {
                this.sdk.deviceSettings.setMicrophoneGain(Number(this.gain), done)
              }));
              Button('振动').onClick(() => this.settingControl(done => {
                this.sdk.deviceSettings.setVibrationGain(Number(this.gain), done)
              }))
            }

            Row() {
              TextInput({ text: this.bitrate, placeholder: '码率8–128' })
                .layoutWeight(1)
                .onChange(v => this.bitrate = v);
              Button('设置码率')
                .onClick(() => this.sdk.deviceSettings.setBitrate(Number(this.bitrate), e => this.result(e)))
            }

            Row() {
              TextInput({ text: this.quality, placeholder: '质量1–8' }).layoutWeight(1).onChange(v => this.quality = v);
              Button('设置质量')
                .onClick(() => this.sdk.deviceSettings.setQuality(Number(this.quality), e => this.result(e)))
            }

            Row() {
              TextInput({ text: this.autoPowerOff, placeholder: '自动关机分钟' })
                .layoutWeight(1)
                .onChange(v => this.autoPowerOff = v);
              Button('设置关机').onClick(() => this.settingControl(done => {
                this.sdk.deviceSettings.setAutoPowerOff(Number(this.autoPowerOff), done)
              }))
            }

            Text('自动关机预设（分钟）').fontSize(13).width('100%')
            Row({ space: 4 }) {
              ForEach([1, 15, 30, 60, 300, 0], (minutes: number) => {
                Button(minutes === 0 ? '关闭' : String(minutes))
                  .enabled(!this.settingBusy)
                  .onClick(() => this.settingControl(done => {
                    this.sdk.deviceSettings.setAutoPowerOff(minutes, done)
                  }))
              }, (minutes: number) => String(minutes))
            }

          }
          if (this.page === 'live') {
            this.title('实时 Opus')
            this.note(`接收原始流 ${this.audioBytes} 字节`)
            Button('刷新录音状态').onClick(() => {
              this.operation = this.sdk.recording.refresh((_, error) => this.result(error));
            })
            Row({ space: 8 }) {
              Button('开始').onClick(() => this.sdk.recording.start(e => this.result(e)));
              Button('暂停').onClick(() => this.sdk.recording.pause(e => this.result(e)));
              Button('恢复').onClick(() => this.sdk.recording.resume(e => this.result(e)));
              Button('停止').onClick(() => this.sdk.recording.stop(e => this.result(e)))
            }

            Row() {
              Text('接收时保存 Ogg（需从头接收）').layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.saveLiveToFile }).onChange(v => this.saveLiveToFile = v)
            }

            Text('命名录音自动保留断点；停止后选择对应文件下载，可复用已有数据。').fontSize(13).width('100%')
            Row({ space: 8 }) {
              Button('接收实时流').onClick(() => {
                if (this.saveLiveToFile) {
                  this.liveOperation =
                    this.sdk.liveAudio.start(this.sdk.privateStorageDirectory + '/live-' + Date.now() + '.ogg',
                      e => this.result(e));
                } else {
                  this.liveOperation = this.sdk.liveAudio.start(e => this.result(e));
                }
              });
              Button('停止接收').onClick(() => this.sdk.liveAudio.stop(e => this.result(e)))
            }

            Button('取消实时接收').onClick(() => this.liveOperation?.cancel())

          }
          if (this.page === 'files') {
            this.title('设备文件与快传')
            Text(this.wifiState).width('100%');
            Text(this.transferState).fontSize(13).width('100%')
            Row({ space: 8 }) {
              Button('Note文件').onClick(() => {
                this.mode = 1;
                this.loadFiles();
              });
              Button('Call文件').onClick(() => {
                this.mode = 2;
                this.loadFiles();
              });
              Button('取消操作').onClick(() => this.operation?.cancel())
            }

            Text(`当前模式 ${this.mode === 1 ? 'Note' : 'Call'} · 文件总数 ${this.fileCount}`).width('100%')
            Row() {
              Button('查询数量').onClick(() => this.queryFileCount());
              TextInput({ text: this.pageIndex, placeholder: '页索引0–200000' })
                .layoutWeight(1)
                .onChange(v => this.pageIndex = v);
              Button('查询分页').onClick(() => this.loadPage())
            }

            Row({ space: 8 }) {
              Button('开启Wi-Fi快传').onClick(() => {
                this.operation = this.sdk.wifi.open(e => this.result(e));
              });
              Button('退出快传').onClick(() => {
                this.operation = this.sdk.wifi.close(e => this.result(e));
              })
            }

            ForEach(this.fileList, (file: WaveNoteFile) => {
              Column({ space: 4 }) {
                Text(file.name).fontSize(16).width('100%');
                Text(`${file.size} 字节 · ${this.transferState}`).fontSize(13).fontColor('#738087').width('100%')
                Row({ space: 8 }) {
                  Button('下载').onClick(() => this.download(file, false, false));
                  Button('续传').onClick(() => this.download(file, true, false));
                  Button('删除设备文件')
                    .onClick(() => this.confirm('删除设备文件', () => this.sdk.files.delete(file, e => {
                      this.result(e);
                      if (!e) {
                        this.loadFiles();
                      }
                    })))
                }

                Button('下载后删除源文件')
                  .onClick(() => this.confirm('下载完成后删除设备源文件', () => this.download(file, false, true)))
                Row({ space: 8 }) {
                  Button('查找本地音频').onClick(() => this.localAudio(file));
                  Button('删除本地音频').onClick(() => this.deleteLocal(file))
                }
              }.padding(16).width('100%').backgroundColor('#ffffff').border({ width: { bottom: 1 }, color: '#e8ecef' })
            }, (file: WaveNoteFile) => `${file.mode}-${file.name}`)
            Button('导出已下载 Ogg').enabled(this.savedPath.length > 0).onClick(() => {
              void this.exportFile(this.savedPath, 'WaveNote.ogg');
            })
            Button('清除当前用户下载缓存及断点')
              .onClick(() => this.confirm('清除本地音频', () => this.sdk.files.clearLocalAudio(e => this.result(e))))
          }
          if (this.page === 'maintenance') {
            this.title('维护与诊断')
            Row({ space: 8 }) {
              Button('恢复设置')
                .onClick(
                  () => this.confirm('恢复设备设置', () => this.sdk.maintenance.restoreSettings(e => this.result(e))));
              Button('恢复并清空')
                .onClick(
                  () => this.confirm('恢复并清空设备', () => this.sdk.maintenance.restoreAndErase(e => this.result(e))))
            }

            Row({ space: 8 }) {
              Button('激活')
                .onClick(() => this.confirm('硬件激活', () => this.sdk.maintenance.activate(e => this.result(e))));
              Button('停用')
                .onClick(() => this.confirm('硬件停用', () => this.sdk.maintenance.deactivate(e => this.result(e))));
              Button('关机')
                .onClick(() => this.confirm('设备关机', () => this.sdk.maintenance.shutdown(e => this.result(e))))
            }

            Text('杰理 OTA 暂不支持；原始 Opus 不包含解码或播放。').fontSize(13).width('100%')
            Row({ space: 8 }) {
              Button('开启设备日志').onClick(() => this.sdk.maintenance.setDeviceLogEnabled(true, e => this.result(e)));
              Button('关闭设备日志').onClick(() => this.sdk.maintenance.setDeviceLogEnabled(false, e => this.result(e)))
            }

            Row() {
              Text('SDK 调试日志').layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: this.debugLogEnabled })
                .onChange(v => {
                  this.debugLogEnabled = v;
                  this.sdk.openLog(v, message => this.appendSDKLog(message));
                })
            }

            Row() {
              Text('本地生产诊断').layoutWeight(1);
              Toggle({ type: ToggleType.Switch, isOn: false }).onChange(v => {
                try {
                  this.sdk.setProductionDiagnosticsEnabled(v);
                } catch {
                  this.append('请先应用配置');
                }
              })
            }

            Row() {
              TextInput({ text: this.diagnosticDays, placeholder: '诊断保留天数' })
                .layoutWeight(1)
                .onChange(v => this.diagnosticDays = v);
              TextInput({ text: this.diagnosticMegabytes, placeholder: '诊断容量MiB' })
                .layoutWeight(1)
                .onChange(v => this.diagnosticMegabytes = v);
              Button('应用诊断策略').onClick(() => this.configureDiagnostics())
            }

            Row({ space: 8 }) {
              Button('导出日志').onClick(() => this.exportDiagnostics());
              Button('清除诊断').onClick(() => this.sdk.clearDiagnostics(e => this.result(e)))
            }

            Text(this.log).fontSize(12).fontColor('#415860').width('100%').copyOption(CopyOptions.LocalDevice)
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.align(Alignment.Top).width('100%').layoutWeight(1)
    }.width('100%').height('100%').backgroundColor('#F2F4F6')
  }

  private resetPageScroll(): void {
    setTimeout(() => {
      this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    }, 0);
  }

  private setupSync(): void {
    const adapter: SyncAdapter = {
      recording: (done): void => {
        this.traceFast('recording', `active=${this.fastActive}`);
        this.sdk.recording.refresh((value, error) => {
          this.traceFast('recordingComplete', `state=${value?.state ?? 0} code=${error?.code ?? 0}`);
          setTimeout(
            () => done(value?.state ?? 0, error ? `录音状态查询失败 ${error.code} · ${error.operation}` : null), 0)
        });
      },
      list: (mode, done): void => {
        this.traceFast('list', `mode=${mode}`);
        this.syncOperation = this.sdk.files.list(mode as WaveNoteRecordMode, (files, error) => {
          this.traceFast('listComplete', `mode=${mode} count=${files?.length ?? 0} code=${error?.code ?? 0}`);
          setTimeout(() => done(files ?? null, error ? `文件列表失败 ${error.code} · ${error.operation}` : null), 0)
        });
      },
      prepare: (done): void => {
        this.traceFast('prepare', `active=${this.fastActive}`);
        if (!this.fastActive) {
          done(null);
          return;
        }
        this.syncMessage = '正在开启 Wi-Fi 快传…';
        this.syncOperation = this.sdk.wifi.startFastTransfer(error => {
          this.traceFast('prepareComplete', `code=${error?.code ?? 0}`);
          this.syncOperation = undefined;
          if (!this.fastActive) {
            return;
          }
          if (this.fastCancelling) {
            setTimeout(() => this.closeFast(), 0);
            return;
          }
          if (!error) {
            setTimeout(() => done(null), 0);
            return;
          }
          if (error.code === 1206 &&
            (error.operation === 'hotspotDenied' || error.operation === 'hotspotJoinTimeout')) {
            this.fastFallback = done;
            this.syncMessage = '等待蓝牙恢复后继续同步…';
            this.armFastTimeout();
            this.finishFastIfRestored();
          } else {
            setTimeout(() => done(`Wi-Fi 快传失败 ${error.code} · ${error.operation}`), 0);
          }
        });
      },
      find: (file, done): void => {
        this.sdk.files.findLocalAudio(this.currentSerial, file.mode as WaveNoteRecordMode, file.name,
          (audio, error) => {
            done(audio?.rawBytes ?? null, error ? `本地查询失败 ${error.code} · ${error.operation}` : null,
              audio?.durationMilliseconds);
          });
      },
      download: (file, done): (() => void) => {
        const item = new WaveNoteFile(file.name, file.size, file.mode as WaveNoteRecordMode);
        this.fastDownloading = this.fastActive;
        this.activeFile = syncFileKey(file);
        this.transferRate = new DemoTransferRate();
        this.syncSpeed = null;
        const op = this.sdk.files.downloadToStorage(item, this.syncTransport, true, (audio, error) => {
          this.fastDownloading = false;
          this.activeFile = '';
          this.syncSpeed = null;
          if (audio) {
            this.savedPath = audio.file;
          }
          setTimeout(() => {
            if (this.fastCancelling) {
              this.closeFast();
            }
            done(error ? `同步失败 ${error.code} · ${error.operation}` : audio ? null : '下载未交付完整音频',
              !!audio || error?.code === 1017, audio?.durationMilliseconds);
          }, 0);
        }, false);
        this.syncOperation = op;
        return () => {
          this.traceFast('cancelDownload', `operationId=${op.identifier}`);
          op.cancel();
        };
      },
      row: (file, status, duration): void => {
        const key = syncFileKey(file);
        const row = this.syncRows.get(key);
        if (!row) return;
        const received = status === '同步完成' ? file.size : status === '检查本地音频' ? 0 : row.received;
        this.updateSyncRow(key, { status, received, durationMilliseconds: duration });
      },
      listed: (files): void => {
        this.syncRows = reconcileSyncRows(files, this.syncRows);
        this.syncFiles = files.map(file => new WaveNoteFile(file.name, file.size, file.mode as WaveNoteRecordMode));
      },
      changed: (message): void => {
        this.syncMessage = message;
        this.syncBusy = this.sync?.busy ?? false;
      },
      finished: (message): void => {
        this.syncBusy = false;
        this.syncOperation = undefined;
        if (this.fastActive) {
          if (this.sdk.wifi.snapshot.state === 0) {
            this.wifiState = this.syncFiles.length === 0 && message.startsWith('同步完成') ?
              '设备没有可同步的文件，未开启 Wi-Fi 快传' : message;
          }
          this.closeFast();
        }
      }
    };
    this.sync = new DemoSync(adapter);
  }

  private updateSyncRow(key: string, row: SyncRow): void {
    const rows = new Map(this.syncRows);
    rows.set(key, row);
    this.syncRows = rows;
  }

  private armFastTimeout(): void {
    if (this.fastTimeout >= 0) {
      clearTimeout(this.fastTimeout);
    }
    this.fastTimeout = setTimeout(() => this.failFast('蓝牙恢复超时，请重新扫描连接'), 60000);
  }

  private failFast(message: string): void {
    if (this.fastTimeout >= 0) {
      clearTimeout(this.fastTimeout);
    }
    this.fastTimeout = -1;
    this.fastFallback = undefined;
    this.fastActive = false;
    this.fastCancelling = false;
    this.syncTransport = WaveNoteTransferTransport.BLUETOOTH;
    this.sync?.stop();
    this.syncMessage = message;
  }

  private finishFastIfRestored(): void {
    if (!this.fastActive || !this.ready || this.sdk.wifi.snapshot.state !== 0) {
      return;
    }
    if (this.fastTimeout >= 0) {
      clearTimeout(this.fastTimeout);
    }
    this.fastTimeout = -1;
    const fallback = this.fastFallback;
    this.fastFallback = undefined;
    this.fastActive = false;
    this.fastCancelling = false;
    this.syncTransport = WaveNoteTransferTransport.BLUETOOTH;
    if (fallback) {
      this.syncMessage = '已恢复蓝牙，继续同步文件';
      fallback(null);
    } else {
      this.syncMessage += ' · 蓝牙已恢复';
    }
  }

  private closeFast(): void {
    if (!this.fastActive) {
      return;
    }
    this.armFastTimeout();
    const state = this.sdk.wifi.snapshot.state;
    if (state === 4 && (!this.fastCancelling || !this.fastDownloading)) {
      this.syncMessage += ' · 正在关闭 Wi-Fi';
      setTimeout(() => {
        if (this.fastActive && this.sdk.wifi.snapshot.state === 4) {
          this.sdk.wifi.stopFastTransfer(error => {
            if (error) {
              this.append(`关闭 Wi-Fi 失败 ${error.code} · ${error.operation}`);
            }
          });
        }
      }, 0);
    } else if (state === 0) {
      this.finishFastIfRestored();
    }
  }

  private toggleFast(): void {
    this.traceFast('click', `pending=${this.fastSwitchPending} active=${this.fastActive} syncBusy=${this.syncBusy} ready=${this.ready}`);
    if (this.fastSwitchPending) {
      return;
    }
    if (this.fastActive) {
      this.fastCancelling = true;
      this.stopSync();
      this.closeFast();
      return;
    }
    const reason = fastTransferBlockReason(this.ready, this.recordingCode, this.recordingBusy, false);
    if (reason) {
      this.status = reason;
      this.wifiState = reason;
      this.append(this.status);
      return;
    }
    if (this.syncBusy && this.sync) {
      const session = this.session;
      if (this.syncTimer >= 0) {
        clearTimeout(this.syncTimer);
        this.syncTimer = -1;
      }
      this.fastSwitchPending = true;
      this.wifiState = '正在保存当前下载断点，随后切换 Wi-Fi 快传…';
      this.sync.stopForSwitch(safe => {
        this.traceFast('stopConfirmed', `safe=${safe} ready=${this.ready} sameSession=${this.session === session}`);
        setTimeout(() => {
          if (!this.fastSwitchPending) return;
          this.fastSwitchPending = false;
          if (!safe || !this.ready || this.session !== session) {
            this.wifiState = '停止同步失败或连接已断开，未切换 Wi-Fi 快传';
            return;
          }
          this.toggleFast();
        }, 0);
      });
      return;
    }
    this.fastActive = true;
    this.fastCancelling = false;
    this.syncTransport = WaveNoteTransferTransport.WIFI;
    this.wifiState = '正在检查录音状态和文件列表…';
    this.traceFast('startSync');
    this.startSync();
  }

  private traceFast(stage: string, details: string = ''): void {
    if (this.debugLogEnabled) this.appendSDKLog(`WaveNote fastTransfer stage=${stage}${details ? ' ' + details : ''}`);
  }

  private scheduleSync(): void {
    if (this.syncTimer >= 0) {
      clearTimeout(this.syncTimer);
    }
    const session = this.session;
    this.syncTimer = setTimeout(() => {
      this.syncTimer = -1;
      if (!this.ready || this.session !== session || this.syncBusy) return;
      const state = this.sdk.recording.snapshot.state;
      if (state === 2 || state === 3) {
        this.syncMessage = state === 2 ? '正在录音，文件同步已暂停' : '录音已暂停，文件同步已暂停';
        return;
      }
      this.startSync();
    }, 1500);
  }

  private startSync(): void {
    if (!this.ready || this.syncBusy || this.recordingBusy || this.fastSwitchPending) {
      return;
    }
    this.syncBusy = true;
    this.sync?.start();
  }

  private stopSync(): void {
    this.traceFast('stopSync', `pending=${this.fastSwitchPending} active=${this.fastActive} syncBusy=${this.syncBusy}`);
    this.fastSwitchPending = false;
    if (this.syncTimer >= 0) {
      clearTimeout(this.syncTimer);
      this.syncTimer = -1;
    }
    const operation = this.syncOperation;
    this.traceFast('cancelSyncOperation', `operationId=${operation?.identifier ?? 'none'}`);
    operation?.cancel();
    this.sync?.stop();
    this.syncOperation = undefined;
    this.syncSpeed = null;
  }

  private controlRecording(start: boolean): void {
    if (!this.ready || this.syncBusy || this.recordingBusy) {
      return;
    }
    if (start && this.recordingCode !== 1) {
      return;
    }
    if (!start && this.recordingCode !== 2 && this.recordingCode !== 3) {
      return;
    }
    this.recordingBusy = true;
    const session = this.session;
    const done = (error: WaveNoteError | undefined): void => {
      if (session === this.session) {
        this.recordingBusy = false;
        this.result(error);
      }
    };
    if (start) {
      this.sdk.recording.start(done);
    } else {
      this.sdk.recording.stop(done);
    }
  }

  private queryBatterySetting(setting: WaveNoteSetting): void {
    this.settingControl(done => {
      this.sdk.deviceSettings.query(setting, (_, error) => done(error));
    }, '设备设置已更新', '正在读取设备设置…');
  }

  private settingControl(action: (done: (error: WaveNoteError | undefined) => void) => void,
    confirmation?: string, pendingMessage: string = '正在保存，等待设备确认…'): void {
    if (!this.ready || this.syncBusy || this.fastActive || this.settingBusy) {
      return;
    }
    this.settingBusy = true;
    if (confirmation !== undefined) this.status = pendingMessage;
    const session = this.session;
    action(error => {
      if (this.session === session) {
        this.settingBusy = false;
        this.result(error, confirmation);
      }
    });
  }

  private append(value: string): void {
    this.log = (value + '\n' + this.log).slice(0, 6000);
  }

  private appendSDKLog(message: string): void {
    console.info(message);
    this.append(message);
  }

  private result(error: WaveNoteError | undefined, confirmation: string = '已保存并确认设备状态'): void {
    this.status = error ? `操作未完成 ${error.code} · ${error.operation}` : confirmation;
    this.append(this.status);
  }

  private confirmUnbind(eraseDeviceFiles: boolean): void {
    const device = this.sdk.currentDevice;
    if (!this.ready || this.settingBusy || !device) return;
    const session = this.session;
    const clearsDeviceFiles = eraseDeviceFiles && device.serialNumber.startsWith('R202');
    this.confirm(clearsDeviceFiles ? '解绑并永久清空当前 R202 的内容' : '解绑当前设备，保留设备内容', () => {
      if (this.session !== session || !this.ready || this.settingBusy) return;
      this.settingBusy = true;
      this.status = clearsDeviceFiles ? '正在解绑并清空内容…' : '正在解绑…';
      this.sdk.unbindCurrentDevice(eraseDeviceFiles, error => {
        if (this.session !== session && (this.ready || this.session !== session + 1)) return;
        this.settingBusy = false;
        this.result(error, clearsDeviceFiles ? '已解绑，设备内容已清空。' : '已解绑，设备内容保留。');
      });
    });
  }

  private configure(): void {
    try {
      this.session++;
      this.stopSync();
      this.sdk.configure(new WaveNoteSDKConfiguration(DEMO_USER_IDENTIFIER, true, 2, this.provider, true));
      this.configured = true;
      this.currentSerial = '';
      this.savedPath = '';
      this.fileList = [];
      this.status = '已配置，请扫描并选择设备';
      this.page = 'home';
    } catch {
      this.status = '配置失败，请检查用户标识';
      this.append(this.status);
    }
  }

  private async scan(): Promise<void> {
    try {
      const permissions: Permissions[] = ['ohos.permission.ACCESS_BLUETOOTH'];
      const result = await abilityAccessCtrl.createAtManager()
        .requestPermissionsFromUser(getContext(this) as common.UIAbilityContext, permissions);
      if (result.authResults.some(v => v !== 0)) {
        this.status = '蓝牙权限被拒绝，请到系统设置授权';
        this.append(this.status);
        return;
      }
      this.bluetoothStatus =
        ['未知', '无权限', '不支持', '蓝牙关闭', '蓝牙开启', '重置中'][this.sdk.bluetoothState] ?? '未知';
      this.sdk.startScanning();
    } catch {
      this.status = '无法扫描，请检查蓝牙及权限';
      this.append(this.status);
    }
  }

  private bindConnect(device: WaveNoteDiscoveredDevice): void {
    if (this.selecting || this.ready) {
      return;
    }
    const latest = this.devices.find(d => d.serialNumber === device.serialNumber);
    if (!latest) {
      this.append('设备已过期，请重新扫描');
      return;
    }
    this.selecting = true;
    this.status = '正在绑定…';
    this.sdk.bind(latest, (bound: WaveNoteDiscoveredDevice | undefined, error: WaveNoteError | undefined) => {
      if (error) {
        this.selecting = false;
        this.status = '绑定失败';
        this.result(error);
        return;
      }
      if (bound) {
        this.status = '绑定完成，正在连接…';
        this.sdk.connect(bound);
      } else {
        this.selecting = false;
        this.status = '绑定失败';
      }
    });
  }

  private loadFiles(): void {
    this.operation = this.sdk.files.list(this.mode as WaveNoteRecordMode,
      (files: WaveNoteFile[] | undefined, error: WaveNoteError | undefined) => {
        if (error) {
          this.result(error);
        } else {
          this.fileList = files ?? [];
        }
      });
  }

  private download(file: WaveNoteFile, resume: boolean, deleteSource = false): void {
    const transport =
      this.sdk.wifi.snapshot.state === 4 ? WaveNoteTransferTransport.WIFI : WaveNoteTransferTransport.BLUETOOTH;
    this.operation = this.sdk.files.downloadToStorage(file, transport, resume,
      (audio: WaveNoteLocalAudio | undefined, error: WaveNoteError | undefined) => {
        if (error) {
          this.result(error);
        } else if (audio) {
          this.savedPath = audio.file;
          this.append(`已保存完整 Ogg · 原始 ${audio.rawBytes} 字节 · Ogg ${audio.oggBytes ??
            '未知'} 字节 · 时长 ${audio.durationMilliseconds ?? '未知'} ms`);
        }
      }, deleteSource);
  }

  private exportLocalAudio(file: WaveNoteFile): void {
    this.sdk.files.findLocalAudio(this.currentSerial, file.mode, file.name, (audio, error) => {
      if (error) {
        this.result(error);
      } else if (audio) {
        void this.exportFile(audio.file,
          file.name + '.ogg');
      } else {
        this.status = '尚无完整本地音频，可重新同步';
      }
    });
  }

  private refreshLocalDownloads(): void {
    const request = ++this.localDownloadsRequest;
    this.localDownloads = [];
    this.localDownloadsStatus = '正在读取…';
    this.sdk.files.listLocalAudio((items, error) => {
      if (this.page !== 'localDownloads' || request !== this.localDownloadsRequest) return;
      this.localDownloads = items ?? [];
      this.localDownloadsStatus = error ? `读取失败 · ${error.code} · ${error.operation}` :
        this.localDownloads.length === 0 ? '暂无已下载录音' : '';
    });
  }

  private removeLocalDownload(audio: WaveNoteLocalAudio): void {
    const serial = audio.serialNumber;
    if (!serial) return;
    this.confirm('删除本地音频及断点', () => {
      this.sdk.files.deleteLocalAudio(serial, audio.mode, audio.fileName, error => {
        if (this.page !== 'localDownloads') return;
        if (error) this.localDownloadsStatus = `删除失败 · ${error.code} · ${error.operation}`;
        else this.refreshLocalDownloads();
      });
    });
  }

  private localAudio(file: WaveNoteFile): void {
    this.sdk.files.findLocalAudio(this.currentSerial, file.mode, file.name, (audio, error) => {
      if (error) {
        this.result(error);
      } else if (audio) {
        this.savedPath = audio.file;
        this.append('找到已校验的本地 Ogg');
      } else {
        this.append('尚无完整本地音频，可下载或续传');
      }
    });
  }

  private deleteLocal(file: WaveNoteFile): void {
    this.confirm('删除本地音频及断点',
      () => this.sdk.files.deleteLocalAudio(this.currentSerial, file.mode, file.name, error => {
        this.result(error);
        if (!error) {
          this.savedPath = '';
          const key = syncFileKey(file);
          this.syncFiles = this.syncFiles.filter(f => syncFileKey(f) !== key);
          const rows = new Map(this.syncRows);
          rows.delete(key);
          this.syncRows = rows;
        }
      }));
  }

  private queryFileCount(): void {
    this.operation = this.sdk.files.count(this.mode as WaveNoteRecordMode, (count, error) => {
      if (error) {
        this.result(error);
      } else {
        this.fileCount = String(count ?? 0);
      }
    });
  }

  private loadPage(): void {
    this.operation = this.sdk.files.page(this.mode as WaveNoteRecordMode, Number(this.pageIndex), (files, error) => {
      if (error) {
        this.result(error);
      } else {
        this.fileList = files ?? [];
      }
    });
  }

  private configureDiagnostics(): void {
    this.sdk.configureProductionDiagnostics(new WaveNoteDiagnosticsConfiguration(true, Number(this.diagnosticDays),
      Number(this.diagnosticMegabytes) * 1048576), error => this.result(error));
  }

  private confirm(title: string, action: () => void): void {
    AlertDialog.show({
      title,
      message: '该操作会改变设备或删除数据，请确认。',
      primaryButton: {
        value: '取消', action: () => {
        }
      },
      secondaryButton: { value: '确认', action }
    });
  }

  @Builder
  private noiseButton(title: string, level: NoiseSuppressionLevel) {
    Button(title).type(ButtonType.Normal)
      .backgroundColor(this.playerNoise === level ? '#176C83' : '#E7E7E7')
      .fontColor(this.playerNoise === level ? '#FFFFFF' : '#1C252E')
      .enabled(!this.playerPreparing && !this.playerExporting)
      .onClick(() => { void this.setPlayerNoise(level); })
  }

  private closePlayer(): void {
    this.playerGeneration++;
    this.player?.close();
    this.player = undefined;
    this.playerPath = '';
    this.playerPlaying = false;
    this.playerPreparing = false;
    this.playerExporting = false;
  }

  private openPlayer(file: WaveNoteFile): void {
    this.closePlayer();
    const generation = this.playerGeneration;
    this.sdk.files.findLocalAudio(this.currentSerial, file.mode, file.name, (audio, error) => {
      if (generation !== this.playerGeneration) return;
      if (error || !audio) { this.status = '本地音频不存在，请重新同步。'; return; }
      this.playerName = file.name;
      this.playerPath = audio.file;
      this.playerPosition = 0;
      this.playerDuration = audio.durationMilliseconds ?? 0;
      this.playerPreparing = true;
      this.playerMessage = '正在准备播放…';
      this.page = 'player';
      const player = new WaveNoteAudioPlayer(getContext(this) as common.UIAbilityContext);
      this.player = player;
      player.onEvent((event: PlayerEvent) => {
        if (generation !== this.playerGeneration) return;
        if (event.type === 'stateChanged') {
          this.playerPlaying = event.state === PlaybackState.PLAYING;
          if (event.state === PlaybackState.FAILED) this.playerMessage = '音频播放失败。';
        } else if (event.type === 'position') {
          this.playerPosition = event.positionMilliseconds;
          this.playerDuration = event.durationMilliseconds;
        } else if (event.type === 'completed') this.playerMessage = '播放完成';
        else if (event.type === 'interrupted' || event.type === 'preemptedByAnotherPlayer') this.playerMessage = '播放已被系统中断';
        else if (event.type === 'noiseSuppressionPreparing') this.playerMessage = '正在应用降噪…';
        else if (event.type === 'noiseSuppressionReady') this.playerMessage = '降噪已启用';
        else if (event.type === 'noiseSuppressionBypassed') this.playerMessage = '当前音频暂不支持降噪，将按原音播放。';
        else if (event.type === 'noiseSuppressionRecovered') this.playerMessage = '降噪已恢复';
        else if (event.type === 'fatalError') this.playerMessage = '播放器发生错误，请重新打开该音频。';
      });
      void this.preparePlayer(player, audio.file, generation);
    });
  }

  private async preparePlayer(player: WaveNoteAudioPlayer, path: string, generation: number): Promise<void> {
    try {
      await player.prepare(path);
      if (generation !== this.playerGeneration) return;
      await player.setNoiseSuppressionLevel(this.playerNoise);
      if (generation === this.playerGeneration) this.playerMessage = '准备就绪';
    } catch (error) {
      if (generation === this.playerGeneration) this.playerMessage = '无法准备此音频，请检查文件完整性或剩余空间。';
    } finally {
      if (generation === this.playerGeneration) this.playerPreparing = false;
    }
  }

  private async togglePlayer(): Promise<void> {
    const player = this.player;
    const generation = this.playerGeneration;
    if (!player || this.playerPreparing || this.playerExporting) return;
    try { if (this.playerPlaying) await player.pause(); else await player.play(); }
    catch (error) { if (generation === this.playerGeneration) this.playerMessage = '无法开始播放，请重新打开该音频。'; }
  }

  private async seekPlayer(position: number): Promise<void> {
    const player = this.player;
    const generation = this.playerGeneration;
    if (!player || this.playerPreparing || this.playerDuration <= 0) return;
    const target = playbackTarget(position, this.playerDuration);
    try { await player.seek(target); if (generation === this.playerGeneration) this.playerPosition = target; }
    catch (error) { if (generation === this.playerGeneration) this.playerMessage = '无法跳转播放位置。'; }
  }

  private async setPlayerNoise(level: NoiseSuppressionLevel): Promise<void> {
    const player = this.player;
    const generation = this.playerGeneration;
    if (!player || this.playerExporting) return;
    try { await player.setNoiseSuppressionLevel(level); if (generation === this.playerGeneration) this.playerNoise = level; }
    catch (error) { if (generation === this.playerGeneration) this.playerMessage = '无法切换降噪等级。'; }
  }

  private async exportDenoised(): Promise<void> {
    if (!this.playerPath || this.playerExporting || this.playerNoise === NoiseSuppressionLevel.OFF) return;
    const generation = this.playerGeneration;
    const context = getContext(this) as common.UIAbilityContext;
    const source = this.playerPath;
    const level = this.playerNoise;
    let output = '';
    this.playerExporting = true;
    try {
      const name = this.playerName.replace(/\.[^.]*$/, '') + '-denoised.wav';
      const uris = await new picker.DocumentViewPicker(context).save({ newFileNames: [name] });
      if (!uris.length || generation !== this.playerGeneration) return;
      this.playerExportProgress = 0;
      this.playerMessage = '正在导出降噪音频…';
      output = `${context.cacheDir}/denoised-${Date.now()}-${Math.floor(Math.random() * 1000000)}.wav`;
      await new WaveNoteAudioDenoiser(context).denoise(source, output, level, (value: number) => {
        if (generation === this.playerGeneration) this.playerExportProgress = Math.max(0, Math.min(1, value));
      });
      if (generation !== this.playerGeneration) return;
      const file = await fs.open(uris[0], fs.OpenMode.READ_WRITE);
      try { await fs.copyFile(output, file.fd); } finally { await fs.close(file); }
      if (generation === this.playerGeneration) this.playerMessage = '降噪音频已导出为 WAV。';
    } catch (error) {
      if (generation === this.playerGeneration) this.playerMessage = '导出失败，请检查文件完整性和目标位置后重试。';
    } finally {
      if (output) { try { await fs.unlink(output); } catch (error) { console.error('清理降噪临时文件失败'); } }
      if (generation === this.playerGeneration) this.playerExporting = false;
    }
  }

  private async exportFile(path: string, name: string): Promise<void> {
    try {
      const view = new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const uris = await view.save({ newFileNames: [name] });
      if (!uris.length) {
        return;
      }
      const file = await fs.open(uris[0], fs.OpenMode.READ_WRITE);
      try {
        await fs.copyFile(path, file.fd);
      } finally {
        await fs.close(file);
      }
      this.append('已导出文件');
    } catch {
      this.append('文件导出失败或已取消');
    }
  }

  private exportDiagnostics(): void {
    this.sdk.exportDiagnostics((path: string | undefined, error: WaveNoteError | undefined) => {
      if (error) {
        this.result(error);
      } else if (path) {
        void this.exportFile(path, 'WaveNote-diagnostics.jsonl');
      }
    });
  }

  private applyOTAProgress(progress: WaveNoteOTAProgress | undefined): void {
    this.otaBusy = progress !== undefined && progress.state < WaveNoteOTAState.COMPLETED;
    this.otaCanCancel = progress?.canCancel === true;
    if (!progress) {
      this.otaProgressLabel = '';
      return;
    }
    const states = ['准备升级', '正在升级', '正在回连升级设备', '设备正在重启', '固件升级成功', '升级已取消', '升级失败'];
    const label = states[progress.state];
    this.otaProgressLabel = progress.state === WaveNoteOTAState.PREPARING ?
      label + '，正在检查设备或准备固件…' : label + ' · ' + progress.progress + '%';
    if (progress.error) {
      this.otaProgressLabel += '（' + progress.error.code + ' · ' + progress.error.operation +
        (progress.nativeErrorCode === undefined ? '' : ' · 杰理 ' + progress.nativeErrorCode) + '）';
    }
  }

  private removeOTAFirmware(path: string): void {
    if (path) void fs.unlink(path).catch(() => { this.append('升级临时文件清理失败'); });
  }

  private discardOTASelection(): void {
    this.otaSelectionEpoch++;
    this.otaSelecting = false;
    this.removeOTAFirmware(this.otaFile);
    this.otaFile = '';
    this.otaSelected = false;
  }

  private async selectOTAFirmware(): Promise<void> {
    if (this.otaBusy || this.otaSelecting) return;
    const epoch = ++this.otaSelectionEpoch;
    this.otaSelecting = true;
    this.otaStatus = '';
    let copy = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const selected = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 1 });
      if (!selected.length || epoch !== this.otaSelectionEpoch) return;
      copy = context.cacheDir + '/wavenote-ota-' + Date.now() + '-' + epoch;
      const source = await fs.open(selected[0], fs.OpenMode.READ_ONLY);
      try {
        const destination = await fs.open(copy, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try { await fs.copyFile(source.fd, destination.fd); }
        finally { await fs.close(destination); }
      } finally { await fs.close(source); }
      if (epoch !== this.otaSelectionEpoch) return;
      this.removeOTAFirmware(this.otaFile);
      this.otaFile = copy;
      copy = '';
      this.otaSelected = true;
      this.otaProgressLabel = '';
    } catch {
      if (epoch === this.otaSelectionEpoch) this.otaStatus = '无法读取或复制固件文件。';
    } finally {
      this.removeOTAFirmware(copy);
      if (epoch === this.otaSelectionEpoch) this.otaSelecting = false;
    }
  }

  private startOTA(): void {
    if (!this.ready || this.otaBusy || !this.otaFile) return;
    const path = this.otaFile;
    this.otaFile = '';
    this.otaSelected = false;
    this.otaBusy = true;
    this.otaStatus = '';
    this.otaProgressLabel = '';
    const updater = this.sdk.bluetoothFirmwareUpdate;
    const previous = updater.snapshot;
    updater.start(path, error => {
      this.removeOTAFirmware(path);
      const result = updater.snapshot;
      const terminal = result && result !== previous && result.state >= WaveNoteOTAState.COMPLETED ? result : undefined;
      if (terminal) {
        this.applyOTAProgress(terminal);
      } else {
        this.applyOTAProgress(undefined);
        if (error) this.otaStatus = '无法启动升级（' + error.code + ' · ' + error.operation + '）';
      }
      if (error) this.appendSDKLog('WaveNote OTA result=failed code=' + error.code +
        ' operation=' + error.operation + (terminal?.nativeErrorCode === undefined ? '' : ' nativeCode=' + terminal.nativeErrorCode));
    });
  }

  private back(): void {
    if (this.page === 'player') this.closePlayer();
    if (this.page === 'ota') this.discardOTASelection();
    if (['ota', 'mic', 'vcs', 'power', 'recordingDuration', 'info', 'advanced'].includes(this.page)) {
      this.page = 'settings';
    } else if (this.page === 'live') {
      this.page = 'recording';
    } else {
      this.page = 'home';
    }
  }

  private showInfo(title: string, text: string): void {
    this.infoTitle = title;
    this.infoText = text;
    this.page = 'info';
  }

  private saveGain(): void {
    const value = parseGain(this.draft);
    if (value === null) {
      this.status = '请输入 0–255 范围内的整数。';
      return;
    }
    const microphone = this.page === 'mic';
    this.settingControl(done => {
      if (microphone) {
        this.sdk.deviceSettings.setMicrophoneGain(value,
          done);
      } else {
        this.sdk.deviceSettings.setVibrationGain(value, done);
      }
    });
  }

  private openSettings(): void {
    if (!this.ready || this.syncBusy || this.fastActive) {
      return;
    }
    this.page = 'settings';
  }

  @Builder
  private listRow(title: string, detail: string, action: () => void, enabled: boolean = true,
    destructive: boolean = false) {
    Column({ space: 0 }) {
      Text(title)
        .fontSize(16)
        .fontColor(destructive ? '#A9262F' : '#1C252E')
        .width('100%')
        .padding({
          left: 20,
          right: 20,
          top: 12,
          bottom: detail ? 6 : 12
        })
      if (detail) {
        Text(detail).fontSize(14).fontColor('#5A6773').width('100%').padding({ left: 20, right: 20, bottom: 14 })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 58 })
    .backgroundColor('#FFFFFF')
    .border({ width: { bottom: 1 }, color: '#E8ECEF' })
    .opacity(enabled ? 1 : 0.55)
    .enabled(enabled)
    .onClick(action)
  }

  @Builder
  private syncRow() {
    Column({ space: 0 }) {
      Text(this.syncBusy ? '停止同步' : '重新同步文件')
        .fontSize(16)
        .fontColor('#1C252E')
        .width('100%')
        .padding({
          left: 20,
          right: 20,
          top: 12,
          bottom: 6
        })
      Text(`已完成同步 ${Array.from(this.syncRows.values()).filter(row => row.status === '同步完成').length}/${
        this.syncFiles.length} 个文件\n${this.syncMessage}`)
        .fontSize(14)
        .fontColor('#5A6773')
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 14 })
    }
    .width('100%')
    .constraintSize({ minHeight: 58 })
    .backgroundColor('#FFFFFF')
    .border({ width: { bottom: 1 }, color: '#E8ECEF' })
    .opacity(!this.fastSwitchPending && (!this.fastActive || this.syncBusy) ? 1 : 0.55)
    .enabled(!this.fastSwitchPending && (!this.fastActive || this.syncBusy))
    .onClick(() => {
      if (this.fastActive) {
        this.toggleFast();
      } else if (this.syncBusy) {
        this.stopSync();
      } else {
        this.startSync();
      }
    })
  }

  @Builder
  private title(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .fontColor('#176C83')
      .width('100%')
      .padding({
        left: 20,
        right: 20,
        top: 26,
        bottom: 8
      })
  }

  @Builder
  private note(text: string) {
    Text(text)
      .fontSize(13)
      .fontColor('#5A6773')
      .width('100%')
      .padding({
        left: 20,
        right: 20,
        top: 12,
        bottom: 12
      })
  }
}
