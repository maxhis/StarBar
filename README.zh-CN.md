<p align="center">
  <img src="docs/images/starbar.png" width="104" alt="">
</p>

<h1 align="center">StarBar</h1>

<p align="center">
  在 Mac 菜单栏查看 App Store 和 Google Play 的评分与评论。
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/installation.zh-CN.md">安装指南</a> · <a href="LICENSE">MIT 许可证</a>
</p>

<p align="center">
  <img src="docs/images/inbox-zh.png" width="46%" alt="StarBar 评论收件箱，分别显示 App Store 和 Google Play 的评分">
  &nbsp;
  <img src="docs/images/trend-zh.png" width="46%" alt="深色模式下的近 30 天评分趋势和展开的未回复评论">
  <br>
  <sub>评论收件箱与评分趋势，截图使用示例数据</sub>
</p>

StarBar 按应用汇总两个商店的文字评论。你可以只监控 iOS 或 Android 应用，也可以把同一款应用的双平台评论放在一起看。应用在本机运行，通过命令行工具复用已有的商店账号。

## 主要功能

- **及时发现低星评论。** 菜单栏实心星表示有未读评论，感叹号表示有未读的一至二星评论。首次同步不发通知。
- **查看评分变化。** 点击评分卡查看近 30 天趋势和七日变化。点击国旗切换 App Store 评分地区，评论列表仍显示所有可用地区的评论。
- **筛选评论。** 可按未读、低星或未回复筛选。「全部标为已读」只影响当前列表。
- **逐条回复。** 草稿保存在本机，提交前会重新核实商店数据。右键自己的回复可以修改，App Store 还支持删除开发者回复，用户评论会保留。

## 快速开始

StarBar 支持 **macOS 14 或更高版本**，从源码构建需要 **Xcode 26 或更高版本**。App Store 使用 [asc](https://github.com/rorkai/App-Store-Connect-CLI)，Google Play 使用 [gplay](https://github.com/PollyGlot/google-play-cli)，按需安装即可。

首次使用请查看**[安装指南](docs/installation.zh-CN.md)**，了解账号授权、Google Play 报表配置和常见问题。如果已登录所需的命令行工具，运行以下命令即可构建并以只读模式启动。

```sh
git clone https://github.com/maxhis/StarBar.git
cd StarBar
./scripts/build-app.sh
open --env ASC_READ_ONLY=1 --env GPLAY_READONLY=1 .build/StarBar.app
```

点击菜单栏星标，打开「设置 → 应用」，填写 Apple 数字 App ID 或 Android 包名，也可以两项都填。在「数据源」核对账号后点「保存」。在「通用 → 语言」中可选择跟随系统、简体中文或 English。

> 只读模式允许编辑本地草稿和预览，禁用公开发布、修改和删除回复。只读开关仅对本次启动生效，切换模式前请先退出 StarBar。

## 数据与更新频率

| 数据 | 检查频率 | 显示内容 |
| --- | --- | --- |
| 文字评论 | 每 15 分钟 | App Store 可用评论和 Google Play 近期评论。连接报表后可导入 Google Play 历史评论。 |
| App Store 评分 | 每 6 小时 | 所选地区的平均分和评分数。有评分的地区列表每天更新。 |
| Google Play 评分 | 连接报表后每天检查 | 累计平均分和报表日期，可能与商店公开展示分不同。 |

StarBar 运行且 Mac 处于唤醒状态时才会定时检查。应用启动或 Mac 唤醒时会补查已到期的任务。没有合适的历史记录时，七日变化暂不显示。

## 本地数据与开发

配置、评论、草稿和评分快照保存在 `~/Library/Application Support/StarBar/`。商店凭证由各自的命令行工具管理。StarBar 还会从商店公开页面获取应用名称和图标。无需注册 StarBar 账号或部署服务器。

运行 `swift test` 执行测试。更多细节见[产品与技术方案](PRODUCT.md)。反馈问题前，请先从日志和截图中移除凭证、账号标识及不宜公开的评论内容。

[MIT 许可证](LICENSE) © 2026 iStar (maxhis)
