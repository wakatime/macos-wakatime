# macos-wakatime

Mac system tray app for automatic time tracking and metrics generated from your Xcode activity.

## Install

1. Download the [latest release](https://github.com/wakatime/macos-wakatime/releases/latest/download/macos-wakatime.zip).
2. Move `WakaTime.app` into your `Applications` folder, and run `WakaTime.app`.
3. Enter your [WakaTime API Key][api key], then press `Save`.
4. Use Xcode like normal and your coding activity will be displayed on your [WakaTime dashboard][dashboard]

## Usage

Keep the app running in your system tray, and your Xcode usage will show on your [WakaTime dashboard][dashboard].

## Building from Source

1. Run `xcodegen` to generate the project.
2. Open the project with Xcode.
3. Click Run (⌘+R).

If you run into Accessibility problems, try running `sudo tccutil reset Accessibility`.

### Local build and install

`bin/install-local.sh` builds this checkout without an Apple developer account:

```sh
bin/create-signing-identity.sh  # once per Mac: a self-signed "WakaTime Local Signing" identity
bin/install-local.sh            # xcodegen, tests, swiftlint, Release build into build/
bin/install-local.sh --install  # also install to /Applications and relaunch
```

It stamps the fork's own version from `VERSION`: `1.0.0` for the commit tagged `waka-v1.0.0`, `1.0.0+<commit>` for any other commit (`.dirty` with uncommitted changes; `--version` overrides it). On install it moves the previous app to `~/.wakatime/backup/`. To release, bump `VERSION` and tag that commit `waka-v<VERSION>`; the `waka-` prefix keeps fork tags apart from upstream's `v1.0.0`…`v5.x`. `--skip-tests` and `--dry-run` are available.

macOS ties the Accessibility permission to how the app is signed. Builds signed with the "WakaTime Local Signing" identity keep it from one install to the next; `bin/create-signing-identity.sh` creates it in the login keychain and asks for your password once to trust it for code signing (`SIGN_IDENTITY` picks another identity). Without it the build is ad-hoc signed, and after every install you have to open System Settings > Privacy & Security > Accessibility, remove WakaTime, add `/Applications/WakaTime.app` again and turn it on. The first install signed with the identity needs that once too.

The trade-off: codesign can use the identity's key without asking, so any program running as you could sign itself as `macos-wakatime.WakaTime` with that certificate and inherit WakaTime's Accessibility permission. Ad-hoc builds don't have this, because their signature matches only that exact build. To go back to ad-hoc, remove the identity with `security delete-identity -t -c "WakaTime Local Signing" ~/Library/Keychains/login.keychain-db` (and re-grant Accessibility after the next install).

### wakatime-cli version

The app installs wakatime-cli into `~/.wakatime/` from a pinned release of our fork [buluma/wakatime-cli](https://github.com/buluma/wakatime-cli) (`pinnedCLIRepository` and `pinnedCLIVersion` in `WakaTime/Helpers/Dependencies.swift`) and checks the download's SHA-256 before using it. It replaces any other installed version with the pinned one, leaves a source build (`--version` prints `<local-build>`) alone, and does not follow upstream's latest release. Fork releases are built and published by hand (`make build-darwin-{arm64,amd64} VERSION=v<version>`, zipped with `zip -j`, plus `checksums_sha256.txt`). To upgrade, set `pinnedCLIVersion` and `pinnedCLISHA256` from the new release's `checksums_sha256.txt`.

## Uninstall

To uninstall, move `WakaTime.app` into your mac Trash.

If you don’t use any other WakaTime plugins, run `rm -r ~/.wakatime*`.

## Supported Apps

WakaTime for Mac can track the time you spend in any app on your mac. It’s a catch-all when we don’t have a plugin for your IDE or app.

We add support for specific apps when a custom category, project, or entity type is necessary.
For example, when Slack needs the `communicating` category or Figma needs the `designing` category.
Only request support for a new app when it needs a custom category, or we can detect the project from the window title.

Before requesting support for a new app, first check the [list of supported apps][supported apps].

## Contributing

Pull requests and issues are welcome!
See [Contributing][contributing] for more details.
Many thanks to all [contributors][authors]!

Made with :heart: by the WakaTime Team.

[api key]: https://wakatime.com/api-key
[dashboard]: https://wakatime.com/
[contributing]: CONTRIBUTING.md
[authors]: AUTHORS
[supported apps]: https://github.com/wakatime/macos-wakatime/blob/main/WakaTime/Watchers/MonitoredApp.swift#L3
