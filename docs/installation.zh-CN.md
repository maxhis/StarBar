# 在 macOS 上安装 StarBar

[返回 StarBar](../README.zh-CN.md) · [English](installation.md)

从源码构建 StarBar，连接至少一个商店，然后点击菜单栏星标检查首次同步。整个配置过程都可以在只读模式下完成。

## 1. 准备环境

- StarBar 支持 macOS 14 或更高版本。构建时需要一台能运行 [Xcode 26 或更高版本](https://developer.apple.com/xcode/) 的 Mac。首次安装后请先打开 Xcode 完成初始化。
- 下方安装命令使用 [Homebrew](https://brew.sh/)。如果通过其他渠道安装命令行工具，请将可执行文件放在 `/opt/homebrew/bin` 或 `/usr/local/bin`。StarBar 只检查这两个目录。
- 请将私钥保存在仓库之外。StarBar 使用命令行工具保存的具名账号。从访达启动时，可能无法读取仅在终端环境变量或项目目录里配置的凭证。

在终端确认当前使用的开发工具。

```sh
xcodebuild -version
xcrun --find actool
xcrun --find xcstringstool
```

如果找不到工具，请在「Xcode → Settings → Locations → Command Line Tools」选择完整的 Xcode 安装版本。

## 2. 连接商店

只需配置自己使用的商店。已有可用账号时，运行对应的状态检查命令即可，无需重新登录。

### App Store

安装 [App Store Connect CLI](https://github.com/rorkai/App-Store-Connect-CLI)。下面以可读取目标应用评论的 [App Store Connect 团队 API 密钥](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/) 为例。请替换示例中的密钥 ID、发行方 ID 和文件路径，并使用未被占用的本地账号名称。

```sh
brew install asc
asc auth login --name studio \
  --key-id "YOUR_KEY_ID" \
  --issuer-id "YOUR_ISSUER_ID" \
  --private-key "$HOME/Keys/AuthKey_YOUR_KEY_ID.p8"
asc auth status
```

使用个人密钥时，将 `--issuer-id` 及其参数替换为 `--key-type individual`。如果命令行工具提示文件权限过宽，请将私钥文件限制为仅当前用户可读写。

### Google Play

安装 [Google Play CLI](https://github.com/PollyGlot/google-play-cli)。按照 [Google 的接入指南](https://developers.google.com/android-publisher/getting_started) 启用 Google Play Developer API 并创建服务账号。在 Play Console 中邀请该服务账号的邮箱，授予目标应用的访问权限。即使只读取评论，Google 的评论接口也要求服务账号拥有[回复评论权限](https://developers.google.com/android-publisher/reply-to-reviews)。

```sh
brew install --cask PollyGlot/tap/gplay
gplay auth login --name studio --service-account "$HOME/Keys/play-service-account.json"
gplay auth status
```

请将 JSON 路径替换为自己的服务账号密钥文件路径。账号名称由该工具单独管理。Google Play 报表存储桶可以暂时留空。

## 3. 构建并以只读模式启动

```sh
git clone https://github.com/maxhis/StarBar.git
cd StarBar
swift test
./scripts/build-app.sh
open --env ASC_READ_ONLY=1 --env GPLAY_READONLY=1 .build/StarBar.app
```

构建脚本会生成本机临时签名的 `.build/StarBar.app`。启动后请在菜单栏寻找星标，程序坞中不会出现图标。

**只读模式仅对本次启动生效。** 可以同步数据、保存本地草稿和预览回复。公开发布、修改和删除回复的最终确认按钮均被禁用。如果 StarBar 已在运行，请先退出再执行启动命令。从访达或登录项重新启动不会继承这些只读开关。

## 4. 添加应用

点击菜单栏星标，再点击齿轮。首次使用时也可以直接点「打开设置」。

<p align="center">
  <img src="images/apps-zh.png" width="536" alt="应用设置示例，第一款应用同时接入两个商店，第二款只接入 App Store">
</p>

1. 在「应用」填写 App Store Connect 中的 Apple 数字 App ID 和两位评分地区码，例如 `CN`。Google Play 填写 Android 包名，例如 `com.example.ridgeline`。未使用的平台留空即可。
2. 同一款应用的两个平台标识填在同一张卡片里。名称会自动从商店获取，也可以手动修改或在获取失败时自行填写。
3. 在「数据源」核对命令行工具的账号名称。绿色对勾表示与本机默认账号一致，实际应用访问权限会在同步时检查。
4. 在「通用」选择语言和评论通知范围。点「保存」后重新打开菜单栏面板，查看同步结果。首次同步的历史评论默认已读，不发送通知。

<p align="center">
  <img src="images/sources-zh.png" width="536" alt="数据源设置中的示例账号和可选的 Google Play 报表存储桶">
</p>

### 可选的 Google Play 报表

评论接口只返回最近一周新增或修改的文字评论。如需显示累计评分或导入更早的评论，请从 Play Console「下载报告 → 统计信息」页面复制 Cloud Storage URI。访问[批量报表](https://support.google.com/googleplay/android-developer/answer/6135870?hl=zh-Hans)需要为服务账号授予全局「查看应用信息」权限。若只希望授权单个应用，将存储桶留空即可。

在「数据源 → Google Play 报表 → 存储桶」中粘贴 URI 或桶名并保存。重新打开「数据源」，选择起始日期，点击「导入历史评论」。导入从所选月份开始，跳过没有文字的纯评分记录，不发送通知。截图中的账号和桶名仅为示例。

## 5. 使用回复功能或保持只读

如需启用公开回复操作，请先退出 StarBar，再从项目目录正常启动。

```sh
open .build/StarBar.app
```

展开一条未回复的评论，点击「回复 → 下一步：确认回复」。StarBar 会重新核实评论，确认后才会提交。Google Play 回复限 350 个字符。若结果显示「待核实」，请先查询状态，避免重复发送。可读取评论不代表拥有提交权限，目前两个商店都尚未验证真实提交。

如需保持只读，每次启动请使用第 3 步中的只读命令。

## 更新与常见问题

- **固定安装位置。** 如需正常启动并使用「登录时启动」，请先退出 StarBar，将 `.build/StarBar.app` 复制到「应用程序」，再开启登录项。更新源码后，退出 StarBar，重新运行 `./scripts/build-app.sh` 并替换已安装的副本。
- **未检测到账号。** 运行 `asc auth status` 或 `gplay auth status`，检查可执行文件路径，再到「数据源」点击「重新检测」。不使用的商店可以留空。
- **Google Play 没有评论或评分。** 检查包名、正式版文字评论和服务账号权限。即使商店已有评分，近期评论也可能为空。累计均分需要连接报表。
- **App Store 没有评分。** 检查数字 App ID 和地区码。国旗菜单只列出有评分的地区，评论列表覆盖所有可用地区。
- **本地历史记录。** 数据保存在 `~/Library/Application Support/StarBar/`。移除应用或替换商店标识会清除对应的本地历史和草稿。备份此目录前请先退出应用。
