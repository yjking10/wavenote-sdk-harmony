# Harmony 独立功能 Demo

消费entry/libs/wavenote-sdk-0.2.8.har，不引用SDK源码模块。演示默认身份初始化、扫描选择、绑定连接、设置、录音、实时流计数、可选 Ogg 落盘及托管断点复用、Note/Call文件、BLE/Wi-Fi下载/续传、取消、Ogg导出、维护及诊断导出。没有音频播放器。

在harmony/运行：

~~~bash
bash scripts/package.sh
bash scripts/build-demo.sh debug
bash scripts/build-demo.sh release
~~~

无精确API20 SDK时默认失败；临时候选构建可显式附加--allow-newer-sdk。首次ohpm安装需要写入用户元数据。用DevEco打开Demo前，先运行对应build-demo生成当前Provider。签名由宿主配置，不提交证书。

### Mate 70 本机手动运行

直接用DevEco打开`harmony/Demo`，选择`default`产品和Debug模式。首次使用前先构建SDK HAR及Debug Demo；构建脚本会从`build-profile.example.json5`生成缺失的本地`build-profile.json5`。在DevEco的签名配置中为`default`产品配置适用于包名和目标设备的调试证书及Profile。未签名HAP部署会报9568320（no signature file）。

`build-profile.json5`包含本机签名配置，已由Git忽略，请勿提交或分发；公共工程配置保存在不含签名材料的`build-profile.example.json5`。本机已配置Mate 70调试签名；更换机器或设备后须自行配置对应签名。Release应使用正式宿主签名及Release身份配置。

## 身份

启动后自动以用户标识 `demo-user` 和当前构建的身份 Provider 初始化，之后即可扫描、选择、绑定连接；边录边传默认关闭。Debug 将设备和用户标识的 SHA-256 摘要保存在应用私有偏好中以模拟账户归属，卸载后记录消失；这不代表平台鉴权。升级自旧版内存模拟 Provider 后，需要重新选择设备绑定一次。Release 的默认 Provider 在未接入真实宿主服务时会明确失败。

R201无需R202材料。R202从可信开发服务取得当前设备签名及开发用户密钥后，将example-credentials.json复制为local-credentials.json并填写。用户须与页面一致，SN须精确匹配。脚本只注入被忽略的生成文件，不输出材料。不得填入生产私钥或提交本地配置。

Release脚本只选用src/release Provider；未接入真实宿主服务时明确失败1013。HTTPIdentityProvider.ets演示绑定契约适配；宿主注入登录会话及安全HTTPS客户端，负责TLS验证、禁止重定向/缓存、响应上限及取消。R202签名/密钥通过宿主接口提供，不猜测不存在的云端端点。

构建模式由脚本选择。在DevEco切换Debug/Release前必须重新运行对应脚本；正式分发使用脚本生成并验证的Release包，不分发Debug包。

## 操作

- 扫描时请求蓝牙权限；Wi-Fi保留系统确认，保持前台。权限拒绝/蓝牙关闭有错误提示。
- 完成后通过系统文档选择器导出Ogg，原始断点不作为完整音频导出。
- 日志导出从SDK取得JSONL，再保存到系统文档选择器，断连仍可使用。
- 删除、解绑、恢复/清空、停用和关机均需确认。真机验收须另行指定手机和Note，不自动执行破坏性操作。

实时页面勾选“接收时保存 Ogg”，须从录音开头接收；308确认并写盘完成后可导出。具名实时录音自动保存原始断点，停止录音后在文件页下载相应文件即可复用完整流或续传残缺流。失败和取消保留断点，清除缓存需二次确认。

功能核对补齐：全部强类型设置结果、设备信息/录音刷新、数量与分页、完整本地音频查找/删除、下载后删除源文件（二次确认）、R202停用/清空后解绑、设备日志开关、实时取消令牌及诊断保留策略。蓝牙关闭/无权限、绑定/解绑阶段和维护终态在界面展示。详见 ../docs/Parity-Audit.md。

同名设备文件大小变化时，继续使用“下载/续传”入口。SDK保留旧本地录音，将候选完整校验后自动替换，无需先点击删除本地音频；失败或提交前取消保留旧版本。

真机启动与扫描记录见 ../docs/Hardware-Mate70-2026-12-02.md。Demo增加型号和只读身份详情，以区分同末四位的R201/R202；完整序列号不写SDK日志。API26手机测试不替代API12/20运行验收。

首页在连接就绪后检查录音状态，并在录音停止时依次同步 Note 和 Call 文件；已有完整且大小一致的本地音频会复用，其他文件从断点续传。录音中、暂停或状态未知时不启动同步；同步可在首页停止。首页文件行可查找本地音频，系统导出仍在文件页面。首页选择 Wi-Fi 快传时，若蓝牙同步正在进行，会先等待当前操作结束或确认停止下载并保存断点，再读取文件列表并连接热点，完成后等待蓝牙恢复；停止未确认或连接中断时不会切换。播放、降噪和 OTA 暂不支持。Harmony SDK 将热点连接失败归为 wifiConnect，无法区分用户拒绝与其他连接故障；此时显示失败并等待蓝牙恢复，不自动按 Android 的拒绝场景回退同步。

同步控制器测试（使用已配置的 Harmony 工具链）：

~~~bash
source scripts/toolchain.sh
"$NODE_HOME/bin/node" "$WAVENOTE_HVIGOR_DIR/hvigor/node_modules/typescript/lib/tsc.js" --target ES2020 --module commonjs --outDir /tmp/wavenote-demo-test Demo/entry/src/main/ets/{DemoSync,DemoClock,DemoPresentation}.ts
DEMO_SYNC_BUILD=/tmp/wavenote-demo-test DEMO_TYPESCRIPT="$WAVENOTE_HVIGOR_DIR/hvigor/node_modules/typescript" "$NODE_HOME/bin/node" --test Demo/tests/*.test.cjs
~~~
