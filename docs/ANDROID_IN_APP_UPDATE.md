# Android 应用内更新与签名迁移
适用 GitHub Release 直装渠道（不适用于 Google Play 店内更新）。

## 用户流程
「我们 → 配对设置」滑到底部的「应用更新」：
1. 点击检查更新：读取官方 GitHub 最新非预览 Release，版本号必须高于当前安装版。
2. 点击下载更新：显示进度，可取消；下载到应用私有缓存，不依赖外部存储权限。
3. 下载后校验大小、SHA-256、系统解析的 packageName、versionName、递增 versionCode，以及与当前 APK 完全一致的签名证书。
4. 点击安装更新。首次可能需在 Android 系统设置允许 MeowFocus 安装应用，返回后再次点击。系统显示覆盖安装确认；用户确认后才安装。
5. 安装成功时 Android 保留同包同签名应用数据，重启即可使用。取消或校验失败不触碰原包，不自动卸载。
普通 Android 应用不能静默更新自身；系统安装确认不可跳过。

## 现有发行版的迁移
已比较正式 v1.0.3 和 v1.0.4 APK：包名均为 `com.wynxing.meow_focus`，版本号 12、13，签名证书不同。前序 CI 使用每次 runner 的临时 debug 签名。除非项目所有者持有目标旧 APK 的原始私钥，否则不能覆盖安装旧包，也不能在旧 APK 尚未包含更新器时远程加入。
不要为体验新版本直接卸载旧包。先确认在线数据已同步并记录服务器地址/登录所需信息；本地演示进度等本地数据可能随卸载清除。优先使用保留旧包的独立预览或有备份的测试机验证迁移。旧证书私钥若确实存在，可匹配指纹后复用。否则需一次经所有者确认的迁移，新稳定签名版安装后，后续版本才可以连续覆盖更新。

## 配置永久发行签名
签名密钥由仓库所有者保管，严禁发送私钥/密码到聊天、提交到 Git 或上传到公开 Release。使用受信任计算机生成并离线备份长期密钥；如有符合旧 APK 指纹的私钥应优先沿用。
可在可信本地终端用 JDK 的 keytool 交互创建（示例，密码通过安全提示录入）：
```sh
keytool -genkeypair -v -keystore meowfocus-release.jks -alias meowfocus -keyalg RSA -keysize 3072 -validity 10000
keytool -list -v -keystore meowfocus-release.jks -alias meowfocus
```

在仓库 Settings → Secrets and variables → Actions 配置且限制读取：
- Secret `ANDROID_KEYSTORE_BASE64`：keystore 的 base64 内容（非加密备份）。
- Secret `ANDROID_KEYSTORE_PASSWORD`：密钥库密码。
- Secret `ANDROID_KEY_ALIAS`：签名别名。
- Secret `ANDROID_KEY_PASSWORD`：私钥密码。
- Variable `ANDROID_RELEASE_CERT_SHA256`：上述 keytool 输出的证书 SHA-256（冒号可省略）。
密钥库和密码保存在独立安全的备份中；避免临时 runner 签名。GitHub Actions 此后会拒绝缺失签名配置、签名指纹不匹配或覆盖已有 Release，正式 APK 由 apksigner 重新签名并验证。每次发布递增 pubspec 的 versionName 和 versionCode，标签必须匹配 versionName。当前 v1.0.4 已发布，不修改其产物。一旦确定签名，先用两个同一私钥签名且递增版本的 APK 在测试设备执行下面的覆盖验收；通过才正式发行。

## 验收清单
- 当前版本/相同版本/降级/预览版、文件缺失、非法下载地址、网络失败都有明确提示；仅使用官方 Release。
- 下载取消/中断、大小不一致、SHA256 错误、非法 APK、不同包名、不同签名、非递增 versionCode 均不启动安装。
- 同签名递增版本：安装 v1.0.5 型测试 APK，创建本地状态；从 App 下载更高测试版本，允许来源后回 App 点击安装，系统确认覆盖，数据及配置保留。
- Android 8+ 首次授权安装来源、拒绝授权、取消安装、重新尝试；Android 低版本交由系统安装器。
- CI 执行 Flutter analyze/test 并编译原生 Android bridge。正式发布流程另行通过固定签名并验证。当前云环境依赖受限，未验证 Flutter 编译或实体机更新，不能宣称已正式上线。

参考：[Android app signing](https://developer.android.com/studio/publish/app-signing)、[FileProvider](https://developer.android.com/reference/androidx/core/content/FileProvider)、[APK signing tool](https://developer.android.com/tools/apksigner)。
