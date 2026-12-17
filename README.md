# WaveNote HarmonyOS SDK Demo

本项目展示如何在 HarmonyOS 应用中集成 WaveNote SDK，完成设备扫描、绑定、连接、录音控制、设备设置、音频文件同步和播放。本文面向应用开发者；服务端鉴权与账户归属由接入方实现。

Demo 使用 `WaveNoteSDK 0.3.0` 候选版 HAR，面向 Note R201 / R202 Opus。可运行参考代码：[Demo 页面](entry/src/main/ets/pages/Index.ets) · [同步控制器](entry/src/main/ets/DemoSync.ts) · [身份 Provider 适配](entry/src/main/ets/HTTPIdentityProvider.ets)。

精确 API20 软件构建已验证；API12/20 运行兼容、真实身份和硬件功能仍待独立验收。已有 Mate 70 启动和扫描记录；这些记录不代表全部功能验收通过。

## 集成前提

- 最低 HarmonyOS 5.0.0 / API12，目标 HarmonyOS 6.0.0 / API20。
- SDK 公共调用、Completion 和 Delegate 在 UI 主线程使用。宿主须强持有 Delegate；SDK 对 Delegate 使用弱引用。
- 蓝牙功能需声明并在运行时请求 `ohos.permission.ACCESS_BLUETOOTH`。Wi-Fi 快传还需声明 `ohos.permission.INTERNET`、`GET_NETWORK_INFO`、`GET_WIFI_INFO` 和 `SET_WIFI_INFO`；完整权限名称及声明方式见 Demo 的 [module.json5](entry/src/main/module.json5)。
- 将 HAR 放入应用模块的 `libs/`，并在该模块的 `oh-package.json5` 中添加：

```json5
{
  dependencies: {
    "@wavenote/sdk": "file:./libs/wavenote-sdk-0.3.0.har",
    "@wavenote/audio-engine": "file:./libs/wavenote-audio-engine-1.0.0.har",
  },
}
```

在 Demo 根目录执行 `ohpm install --all`，或在 DevEco 中同步依赖。设备 SDK HAR 包含 arm64-v8a 和 x86_64 原生密码库；音频引擎 HAR 仅提供 arm64-v8a，Demo 音频播放需要 arm64 设备。使用蓝牙和 Wi-Fi 前仍须处理系统授权、蓝牙状态和选网确认；SDK 不代替宿主展示业务授权页面。

## Demo 设备归属与重连

DevEco 直接运行与命令行 Debug、Release 构建共用 [HTTPIdentityProvider](entry/src/main/ets/HTTPIdentityProvider.ets)。未配置 HTTP 服务时，Demo 使用 `demo-user` 和应用私有偏好持久化模拟归属。有 HTTP 配置时，Provider 从宿主登录会话取凭据，通过同一套设备绑定接口查询、绑定和解绑。

当前用户没有成功连接记录时，请手动扫描并选择设备。连接就绪后，SDK 按当前用户保存设备 SN。下次启动时，SDK 从新扫描结果中匹配该 SN 并再次检查归属。有本地绑定记录但还没有成功连接过时，仍需手动选择。

R201 使用本地模拟归属即可联调。R202 的本地 Debug 联调按下节设置；如配置了 HTTP 归属服务，HTTP 分支和 Android 示例一样只处理归属，R202 握手仍需由宿主身份服务提供材料。

## R202 本地真机配置

1. 将 [example-credentials.json](example-credentials.json) 复制为 Harmony Demo 根目录下的 `local-credentials.json`。使用 `demo-user`，将 Android Demo 本机 `local.properties` 中的开发联调值填入 `demoR202CloudPrivateKeyPkcs8B64`，并填写配对的开发用户公私钥（SPKI / PKCS#8，均用 Base64）。如果设备已固定用户公钥，使用与之匹配的密钥对。
2. 在 DevEco 选择 Debug 构建并运行，也可从 Harmony 工程根目录执行 `bash scripts/build-demo.sh debug`。Hvigor 构建时直接读取该 JSON。修改本地文件后，重新构建并安装 Debug HAP。
3. 首次连接手动扫描并选择设备。Demo 按所选 R202 的 SN 生成 RSA-2048 PKCS#1 v1.5 / SHA-256 签名，设备用自身 SN 验证。连接成功后，SDK 可在下次启动时自动重连。信任同一开发签名公钥且使用匹配用户密钥的测试设备可共用这份配置。

`local.properties` 的 `sdk.dir` 用于定位本机 SDK。实际 JSON 和生成的资源由 Git 忽略。配置了联调材料的 Debug HAP 含开发私钥，只用于受控本地真机测试，请勿分发。Release 构建不会读取本地凭据文件，也不会将联调密钥打入 HAP。发布应用应由宿主身份服务提供签名。

## 初始化与连接

宿主实现并持有 `WaveNoteIdentityProvider`，使用当前登录用户的稳定标识配置 SDK。没有 Provider 时可以扫描，但绑定和连接需要 Provider。`configure` 在允许自动重连且当前用户有成功连接记录时可能恢复连接。

```typescript
import { common } from "@kit.AbilityKit";
import {
  WaveNoteSDK,
  WaveNoteSDKConfiguration,
  WaveNoteSDKDelegate,
  WaveNoteIdentityProvider,
  WaveNoteReconnectPolicy,
  WaveNoteConnectionState,
  WaveNoteDiscoveredDevice,
} from "@wavenote/sdk";

// 扫描前由宿主申请蓝牙权限，并将此控制器作为页面或应用的属性持有。
class NoteManager {
  private sdk: WaveNoteSDK;
  private provider: WaveNoteIdentityProvider;
  private delegate: WaveNoteSDKDelegate = {
    didUpdateDiscoveredDevices: (devices) => {
      // 展示最新扫描结果，用户选择后调用 selectDevice。
    },
    didChangeConnectionState: (state, device) => {
      if (state === WaveNoteConnectionState.READY) {
        // 设备已就绪，可启用设备操作。
      } else if (state === WaveNoteConnectionState.RECONNECTING) {
        // 更新重连状态。
      }
    },
    didReceiveError: (error) => {
      // 使用 error.code 处理错误。
    },
  };

  constructor(context: common.Context, provider: WaveNoteIdentityProvider) {
    this.sdk = WaveNoteSDK.getInstance(context);
    this.provider = provider;
  }

  start(userIdentifier: string): void {
    this.sdk.delegate = this.delegate;
    this.sdk.configure(
      new WaveNoteSDKConfiguration(
        userIdentifier,
        true,
        WaveNoteReconnectPolicy.DEFAULT,
        this.provider,
      ),
    );
    this.sdk.startScanning();
  }

  selectDevice(device: WaveNoteDiscoveredDevice): void {
    this.sdk.bind(device, (bound, error) => {
      if (!error && bound) this.sdk.connect(bound);
      // 失败时按 error.code 提示用户。
    });
  }
}
```

使用最近一次扫描回调中的设备调用 `bind`。绑定会先检查账户归属，成功后仍须显式调用 `connect`。只有连接状态为 `READY` 时才调用依赖 BLE 的设备设置、录音和文件接口。需要停止扫描时调用 `stopScanning()`，主动断开时调用 `disconnectDevice()`。

配置参数依次为用户标识、自动重连开关、重连策略、Provider、实时音频开关和文件传输自动重试开关。实时音频默认关闭。参数和接口以 HAR 包内的类型声明为准。

## 自动重连

开启自动重连后，SDK 可根据当前用户保存的成功连接记录恢复连接。策略 `NONE` 不重试，`CONSERVATIVE` 等待 30/30 秒（2 次），`DEFAULT` 等待 0/3/10 秒（3 次），`AGGRESSIVE` 在前台每 3 秒一次（最多 5 次）。宿主应在前后台切换时调用 `setForeground`，并根据连接状态更新界面，不要在错误回调中自行循环连接。

用户主动重试可调用 `reconnectLastDevice()`。重连不会重放录音、删除或维护等业务操作。用户登出或切换会话时调用 `clearConfiguration()`，再取消宿主网络请求并清理宿主的安全缓存。

## 导出 SDK 生产日志

生产诊断与 `openLog` 独立。先完成 SDK 配置，再通过 `setProductionDiagnosticsEnabled(true)` 启用；可用 `configureProductionDiagnostics` 调整保留策略，默认最多 7 天、2 MiB。`exportDiagnostics` 返回应用私有 JSONL 路径，断连后仍可使用；导出文件由宿主管理，SDK 不上传。Demo 通过系统文档选择器保存日志。

## 设备设置与录音

连接就绪后可查询设置或控制录音。设置接口对可回读的设置会在回读一致后完成；录音操作应先检查或刷新录音状态，非法状态会被本地拒绝。

```typescript
import { WaveNoteSDK, WaveNoteSetting } from "@wavenote/sdk";

function refreshDevice(sdk: WaveNoteSDK): void {
  sdk.deviceSettings.query(WaveNoteSetting.BATTERY, (snapshot, error) => {
    if (!error && snapshot) {
      // 使用查询结果更新界面。
    }
  });
  sdk.recording.refresh((snapshot, error) => {
    // 根据最新状态决定是否允许开始、暂停、恢复或停止。
  });
}

function startRecording(sdk: WaveNoteSDK): void {
  sdk.recording.start((error) => {
    if (error) {
      // 按 error.code 提示用户。
    }
  });
}
```

`sdk.recording.delegate` 可接收状态更新；设置还支持麦克风增益、振动、自动关机、码率、质量和 USB 开关。未知电量为 `-1`，其他未知字段可能为 `undefined` 或 `UNKNOWN`，不要当作有效设备状态。

## 文件同步与实时音频

首页的「本地下载」在 SDK 配置后即可离线查看当前用户的已完成托管录音，按完成时间倒序显示文件名、设备、模式、音频大小和时长。解绑后仍可查询。点按条目可确认删除，仅影响本机托管音频及其断点。

设备空闲且连接就绪后，使用 `count`、`page` 或 `list` 查询 Note / Call 文件。托管下载由 SDK 管理当前用户的本地音频；成功回调返回完整的私有 Ogg 文件。

```typescript
import {
  WaveNoteSDK,
  WaveNoteFile,
  WaveNoteOperation,
  WaveNoteRecordMode,
  WaveNoteTransferTransport,
} from "@wavenote/sdk";

function loadFiles(sdk: WaveNoteSDK): void {
  sdk.files.page(WaveNoteRecordMode.NOTE, 0, (files, error) => {
    if (!error && files) {
      // 展示文件；由用户选择后传入 downloadFile。
    }
  });
}

function downloadFile(
  sdk: WaveNoteSDK,
  selectedFile: WaveNoteFile,
): WaveNoteOperation {
  return sdk.files.downloadToStorage(
    selectedFile,
    WaveNoteTransferTransport.BLUETOOTH,
    true,
    (audio, error) => {
      if (!error && audio) {
        // audio.file 是已完成的应用私有 Ogg 路径。
      }
    },
  );
}
// 宿主持有返回的操作；用户需要取消时调用 operation.cancel()，并等待最终回调。
```

`resume=true` 在没有断点时从头下载；已有断点会校验身份和文件信息后续传。失败或取消保留断点，不应将不完整文件当作音频导出。`findLocalAudio`、`deleteLocalAudio` 和 `clearLocalAudio` 用于管理本地缓存；删除设备源文件需要明确的用户操作。

Demo 首页连接就绪后会在录音停止时依次同步 Note 和 Call 文件；完整且大小一致的本地音频会复用，其余从断点续传；自动同步保留设备源文件。首页列表以设备当前文件为准，不枚举设备上已删除的本地历史音频。选择 Wi-Fi 快传时，Demo 先等待当前操作结束或确认停止下载并保存断点，再连接热点；退出后等待 BLE 恢复。

Wi-Fi 快传需先完成系统选网和 TCP 连接，再使用 `WaveNoteTransferTransport.WIFI`；退出后等待 BLE 恢复。Harmony 当前将热点连接失败统一归为 `wifiConnect`，不能区分用户拒绝和其他连接故障。

配置中开启实时音频后，可通过 `sdk.liveAudio` 接收带位置的 Opus 数据，或选择从录音开头保存为 Ogg。数据回调不保证是完整 Opus 包；SDK 不负责解码或播放。落盘成功须等待流结束确认及文件提交。下载完成后才可将生成的 Ogg 文件用于导出。

## 解绑与退出登录

用户请求解绑时调用 `unbindCurrentDevice` 并处理结果；支持 `eraseDeviceFiles` 重载。R202 会先执行相应设备停用或清空并回读，再调用 Provider 解绑；R201 保持云端解绑。普通维护操作不会隐式解除账户绑定。清空和解绑等操作应先让用户确认。

使用本地模拟归属时，两个解绑入口只删除当前设备的模拟绑定，再清理 SDK 的重连记录。若模拟绑定已不存在，解绑仍会完成。

## 服务端与 `WaveNoteIdentityProvider`

Provider 是 SDK 与接入方账户服务之间的适配层。每次调用必须恰好完成一次；SDK 会忽略重复或过期结果，身份流程总期限为 10 秒。宿主负责登录授权、网络请求和安全存储。

| 方法                   | 职责                                                           |
| ---------------------- | -------------------------------------------------------------- |
| `checkOwnership`       | 校验设备归属，返回 `UNBOUND`、`CURRENT_USER` 或 `ANOTHER_USER` |
| `bind` / `unbind`      | 经用户授权后维护设备与账户的绑定关系                           |
| `fetchDeviceSignature` | 为 R202 当前连接从可信服务获取设备签名                         |
| `fetchUserKeyPair`     | 提供当前用户稳定且匹配的 RSA-2048 用户密钥对                   |

服务端应基于当前登录会话鉴权，不以客户端传入的用户标识代替授权；绑定和解绑应具备幂等保护。R202 每次连接都需要取得签名及用户密钥。用户公钥为 X.509 SPKI DER 的 Base64，私钥为 PKCS#8 DER 的 Base64。生产云端私钥不得打包到应用；签名、私钥、登录凭据及原始身份数据不得写入日志或仓库。配置 [HTTPIdentityProvider.ets](entry/src/main/ets/HTTPIdentityProvider.ets) 的网络分支时，宿主须提供登录会话与安全 HTTPS 客户端，负责 TLS 验证、禁止重定向和缓存、限制响应大小及取消请求。

## 蓝牙固件升级与本地音频处理

当前 Harmony 设备 SDK 不提供蓝牙固件升级入口。Demo 另行集成音频引擎 HAR：已同步的完整 Ogg 可播放、拖动进度、前后跳转 15 秒，并可选择关闭、轻度、均衡或强力降噪。降噪音频可通过系统文档选择器导出为 WAV，原始录音不变；原始 Ogg 导出仍可使用。不要将文件传输完成当作固件升级成功。

## 构建与运行 Demo

1. 安装支持 HarmonyOS 6.0.0 / API20 的 DevEco Studio，并用 DevEco 打开本 Demo 目录。确认 `entry/libs/wavenote-sdk-0.3.0.har` 和 `entry/libs/wavenote-audio-engine-1.0.0.har` 已放入 Demo，依赖声明见 [entry/oh-package.json5](entry/oh-package.json5)。
2. 如果根目录没有 `build-profile.json5`，将 [build-profile.example.json5](build-profile.example.json5) 复制为 `build-profile.json5`。在 DevEco 中选择 `default` 产品及 Debug 模式，配置适用于目标包名和设备的调试证书与 Profile。
3. 在 DevEco 中同步依赖，连接设备后构建并运行。
4. 授予蓝牙权限，扫描并选择设备，绑定成功后连接。Wi-Fi 快传按系统提示完成选网。

本地签名配置和证书不得提交或分发。Release 需使用正式宿主签名并接入真实身份服务；未签名 HAP 不能直接部署。构建输出位于 `entry/build/default/outputs/default/`。真机功能须在目标设备上单独验收。

## 杰理蓝牙固件升级

设备就绪后，从 **设备设置 → 蓝牙固件升级** 选择本地固件，确认适用型号后开始。Demo 管理所选固件的沙盒副本，并分别显示固件进度与业务连接是否恢复。当前杰理版本在刷写期间不提供可确认的取消能力。蓝牙授权沿用宿主现有声明。
