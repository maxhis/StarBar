<p align="center">
  <img src="docs/images/starbar.png" width="104" alt="">
</p>

<h1 align="center">StarBar</h1>

<p align="center">
  App Store and Google Play ratings and reviews in your Mac menu bar.
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/installation.md">Installation guide</a> · <a href="LICENSE">MIT license</a>
</p>

<p align="center">
  <img src="docs/images/inbox-en.png" width="46%" alt="StarBar inbox with separate App Store and Google Play ratings and three reviews">
  &nbsp;
  <img src="docs/images/trend-en.png" width="46%" alt="Dark mode with a 30-day rating chart and an unanswered review expanded">
  <br>
  <sub>Review inbox and rating history with sample data</sub>
</p>

StarBar brings written reviews from both stores into one inbox for each app. Monitor an iOS app, an Android app, or both versions together. StarBar runs locally and uses your existing store credentials through the command-line tools.

## What you can do

- **Spot low ratings.** A filled star means unread reviews. An exclamation mark flags an unread one- or two-star review. The first sync is silent.
- **Track changes.** Click a rating card for a 30-day chart and seven-day change. Use the flag to switch App Store regions without filtering the review inbox.
- **Work through reviews.** Filter by unread, low rating, or unanswered. Marking all as read affects only the current list.
- **Reply individually.** Draft locally, review the latest store data, then confirm. Right-click your reply to edit it. On the App Store you can also delete your reply. The customer’s review stays in place.

## Quick start

StarBar runs on **macOS 14 or later**. Building from source requires **Xcode 26 or later**. Set up [asc](https://github.com/rorkai/App-Store-Connect-CLI) for the App Store or [gplay](https://github.com/PollyGlot/google-play-cli) for Google Play. Install only the tools you need.

**[Follow the installation guide](docs/installation.md)** for account setup, permissions, Google Play reports, and troubleshooting. If you are already signed in, use these commands to build StarBar and start it in read-only mode.

```sh
git clone https://github.com/maxhis/StarBar.git
cd StarBar
./scripts/build-app.sh
open --env ASC_READ_ONLY=1 --env GPLAY_READONLY=1 .build/StarBar.app
```

Click the star in the menu bar, open **Settings → Apps**, and enter a numeric Apple App ID, an Android package name, or both. Check **Sources** and click **Save**. Choose **General → Language** for English, Simplified Chinese, or the system default.

> Read-only mode allows drafts and previews while disabling public posting, editing, and deletion. It applies to that launch only. Quit StarBar before switching modes.

## How the data works

| Data | When StarBar checks | What you see |
| --- | --- | --- |
| Written reviews | Every 15 minutes | Available App Store reviews and recent Google Play reviews. Older Play reviews can be imported from reports. |
| App Store ratings | Every 6 hours | Average and rating count for the selected region. The list of regions with ratings refreshes daily. |
| Google Play ratings | Daily, with reports connected | Lifetime average and report date. The public Play Store rating can differ. |

Checks run while StarBar is open and your Mac is awake. On launch or wake, StarBar checks for overdue work. A missing seven-day change means there is no suitable comparison yet.

## Local data and development

Settings, reviews, drafts, and rating history are stored in `~/Library/Application Support/StarBar/`. The store tools manage authentication. StarBar also looks up app names and icons from public store listings. No StarBar account or hosted server is required.

Run `swift test` for the test suite. See the [product and technical notes](PRODUCT.md) in Chinese. When reporting an issue, remove credentials, account identifiers, and private review text from logs and screenshots.

[MIT License](LICENSE) © 2026 iStar (maxhis)
