# Install StarBar on macOS

[StarBar](../README.md) · [简体中文](installation.zh-CN.md)

Build StarBar from source, connect at least one store, then open the menu bar star to check your first sync. You can do the entire setup in read-only mode.

## 1. Prepare your Mac

- StarBar runs on macOS 14 or later. To build it, use a Mac that can run [Xcode 26 or later](https://developer.apple.com/xcode/). Open Xcode once to finish setup.
- The installation commands below use [Homebrew](https://brew.sh/). If you install a CLI another way, put its executable in `/opt/homebrew/bin` or `/usr/local/bin`. These are the two locations StarBar checks.
- Keep private keys outside the repository. StarBar uses named accounts saved by the tools. Shell-only credentials and repository-local profiles may be unavailable when launching from Finder.

Check the selected developer tools in Terminal.

```sh
xcodebuild -version
xcrun --find actool
xcrun --find xcstringstool
```

If a tool is missing, choose the full Xcode installation in **Xcode → Settings → Locations → Command Line Tools**.

## 2. Connect your store

Choose the section for your platform, or complete both. If a CLI already has the account you want, run its status command and skip login.

### App Store

Install [App Store Connect CLI](https://github.com/rorkai/App-Store-Connect-CLI). The example uses an [App Store Connect team API key](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/) with access to your app’s reviews. Replace the sample identifiers and file path with your own. Use a unique profile name.

```sh
brew install asc
asc auth login --name studio \
  --key-id "YOUR_KEY_ID" \
  --issuer-id "YOUR_ISSUER_ID" \
  --private-key "$HOME/Keys/AuthKey_YOUR_KEY_ID.p8"
asc auth status
```

For an individual key, replace the `--issuer-id` option and its value with `--key-type individual`. If the CLI rejects the file permissions, restrict access to the key file to your user account.

### Google Play

Install [Google Play CLI](https://github.com/PollyGlot/google-play-cli). Follow [Google’s API setup](https://developers.google.com/android-publisher/getting_started) to enable the Google Play Developer API and create a service account. In Play Console, invite its email address and grant access to the apps you manage. Google requires the [Reply to reviews permission](https://developers.google.com/android-publisher/reply-to-reviews) for the reviews API, including reads.

```sh
brew install --cask PollyGlot/tap/gplay
gplay auth login --name studio --service-account "$HOME/Keys/play-service-account.json"
gplay auth status
```

Replace the sample JSON path with the location of your service account key. The account name is local to this tool. A Google Play reports bucket is optional.

## 3. Build and launch in read-only mode

```sh
git clone https://github.com/maxhis/StarBar.git
cd StarBar
swift test
./scripts/build-app.sh
open --env ASC_READ_ONLY=1 --env GPLAY_READONLY=1 .build/StarBar.app
```

The build script creates a locally signed app in `.build/StarBar.app`. Look for a star in the menu bar. StarBar has no Dock icon.

**Read-only mode lasts for this launch.** You can sync data, save local drafts, and preview replies. StarBar disables the final actions for posting, editing, and deleting replies. Quit any running instance before using the command. Reopening the app from Finder or at login does not carry over these flags.

## 4. Add an app

Click the star, then the gear button. On first launch you can also choose **Open Settings**.

<p align="center">
  <img src="images/apps-en.png" width="536" alt="Apps settings with one app on both stores and a second app on the App Store only">
</p>

1. In **Apps**, enter the numeric Apple App ID from App Store Connect and a two-letter rating region, such as `US`. For Google Play, enter the Android package name, such as `com.example.ridgeline`. Leave unused platforms blank.
2. For a cross-platform app, put both IDs on one card. StarBar looks up the name automatically. You can edit it or enter it manually if the lookup fails.
3. In **Sources**, confirm the CLI account names. The green check means the name matches the local default. Access to the app is checked during sync.
4. In **General**, choose the language and notification preferences. Click **Save**, then reopen the menu bar panel. Existing reviews arrive as read, without notifications.

<p align="center">
  <img src="images/sources-en.png" width="536" alt="Sources settings with sample account names and the optional Google Play reports bucket">
</p>

### Optional Google Play reports

The reviews API returns written feedback added or updated in the last week. For the lifetime rating and older reviews, copy the Cloud Storage URI from **Download reports → Statistics** in Play Console. For [bulk reports](https://support.google.com/googleplay/android-developer/answer/6135870?hl=en), the service account needs **View app information** at the global level. If you prefer to keep access limited to individual apps, leave the bucket blank.

Paste the URI or bucket name into **Sources → Google Play Reports → Bucket** and save. Reopen **Sources**, choose a start date, and select **Import Past Reviews**. Imports start with the selected month, skip ratings without text, and do not send alerts. The names and bucket in the screenshots are examples.

## 5. Use replies or stay read-only

To enable public reply actions, quit StarBar and launch it normally from the project directory.

```sh
open .build/StarBar.app
```

Open an unanswered review and choose **Reply → Review Reply**. StarBar rechecks the review and asks for confirmation before posting. Google Play replies are limited to 350 characters. If the result is unverified, check the status before trying again. Successful reads do not guarantee permission to post. Live submissions have not yet been verified on either store.

To stay read-only, use the launch command in step 3 each time.

## Updates and troubleshooting

- **Keep the app in a stable location.** For normal launches, quit StarBar and copy `.build/StarBar.app` to Applications before enabling **Open at Login**. After updating the source, quit StarBar, rerun `./scripts/build-app.sh`, and replace the installed copy.
- **Account missing.** Run `asc auth status` or `gplay auth status`, check the executable path, then click **Recheck** in **Sources**. An unused store can remain unconfigured.
- **No Play reviews or rating.** Check the package name, production reviews, and service account permissions. The recent review list can be empty even for an app with ratings. The lifetime average requires the optional report.
- **No App Store rating.** Check the numeric ID and region. The flag menu lists only regions with ratings. The review inbox spans available regions.
- **Local history.** StarBar stores data under `~/Library/Application Support/StarBar/`. Removing a listing or replacing its store identifier clears its local history and drafts. Quit the app before backing up this folder.
