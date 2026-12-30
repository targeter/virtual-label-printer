# Virtual Label Printer (macOS menu bar)

Virtual Label Printer lets you test and demo macOS label printer integrations without physical hardware. It emulates Zebra Browser Print and renders captured ZPL jobs as previews.

## What it emulates

- `GET /available`
- `GET /default`
- `POST /write`
- `GET /read` and `POST /read`

The app serves both HTTP and HTTPS on `127.0.0.1`:

- HTTP defaults to `9100`
- HTTPS defaults to `9101` (localhost certificate issued by a local CA)

The menu bar shows server status and the number of configured printers. Use **Show Labels** to reopen the preview, or **Settings…** to manage printers and connections.

Open **Settings… → Printers** to configure multiple emulated printers:

- Add/remove printers
- Set each printer name
- Set each printer paper size (persisted per printer)

Supported sizes:

- `10 x 5 cm` (default)
- `10 x 15 cm`
- `10 x 21 cm`

## Install with Homebrew

The cask installs the signed and notarized app on Apple Silicon Macs running
macOS 13 or later. On Homebrew 6 and later, use `brew trust` to trust the tap
before installing.

```bash
brew tap targeter/virtual-label-printer https://github.com/targeter/virtual-label-printer.git
brew trust targeter/virtual-label-printer
brew install --cask targeter/virtual-label-printer/virtual-label-printer
```

On a Workbrew-managed Mac, an administrator can trust the tap or allow it
through policy.

For each published release, update the version and the published ZIP's SHA-256
in [the cask](Casks/virtual-label-printer.rb).

## Run

```bash
swift run VirtualLabelPrinter
```

## App updates

Open **About Virtual Label Printer** in the menu bar menu to see the running
app's version and build number and visit its GitHub repository.

Packaged release builds check for new GitHub releases automatically by default.
Change that preference under **Settings → General → Software Updates**.
Use **Check Now** there or **Check for Updates…** in the menu bar menu to check
manually. Sparkle verifies updates before installation and offers automatic
installation as a separate user option.
Install the first Sparkle-enabled release from GitHub or Homebrew to start
receiving updates.

## Open in Xcode (native app target)

The Xcode project is checked in. Open it directly:

```bash
open VirtualLabelPrinter.xcodeproj
```

Inside Xcode you can configure Signing & Capabilities and other app target properties.

The icon is generated to `App/Resources/AppIcon.icns`.

After launch, you will see a printer icon in the macOS menu bar. You can use Browser Print client code against either:

- `http://127.0.0.1:9100`
- `https://127.0.0.1:9101`

On a clean installation, the setup guide opens automatically. It helps you configure printers, trust the local HTTPS CA, and verify the connection. **Skip Setup** is available throughout the guide. You can reopen it from **Setup Guide…** in the menu bar. While the guide is open, clicking the printer icon brings its window forward.

Use **Open Browser Test** in the guide or menu bar to [test Browser Print in your browser](https://targeter.github.io/virtual-label-printer/). The test page discovers local printers and can send a sample label to the printer you choose. Look for its preview in Virtual Label Printer.

To use HTTPS with certificate verification, open **Settings… → Connection** and click **Trust HTTPS Certificate**. Then connect to `https://localhost:9101`. The app adds its dedicated local CA to your user Keychain for SSL. It issues a single server certificate for `localhost` and the loopback IP addresses, then deletes the CA's private key.

On a new installation, or when the app prompts you after an upgrade, click **Trust HTTPS Certificate** and approve the macOS prompt. If Firefox was running, quit it completely and reopen it. Make sure **Allow Firefox to automatically trust third-party root certificates you install** is enabled under **Settings → Privacy & Security → Certificates**.

If Firefox still shows `SEC_ERROR_UNKNOWN_ISSUER`, open **View Certificates → Authorities → Import** in those same settings. Select `~/Library/Application Support/VirtualLabelPrinter/localhost-tls-v3/localhost-ca.pem` and enable website trust for this CA.

Check the listeners and certificate trust with:

```bash
curl http://127.0.0.1:9100/available
curl https://localhost:9101/available
```

Before trusting the certificate, `curl -k https://localhost:9101/available` can check whether the HTTPS listener responds.

## Behavior

- Requests to `/write` with a ZPL body containing `^XA` are treated as print jobs.
- The emulator resolves the target printer from request hints (`uid` / `printer` / `device` / `name` in query/body/headers) and falls back to the first configured printer.
- The emulator sends ZPL to Labelary for rendering using that printer's configured paper size.
- A single preview window opens at the top right of the active display without taking focus. New labels append at the bottom with the receiving printer name and original ZPL. Remove individual labels with their circular close buttons or reopen the window with **Show Labels**.

## Simulate printer faults

Open the menu bar app and choose a printer under **Printers**. Active conditions appear next to its name. Click a checked menu item again to clear that condition.

| Control | Browser Print behavior |
| --- | --- |
| **Paused** | The printer accepts writes and holds jobs. `~HS` reports the pause flag. The menu or the standalone ZPL commands `~PP` and `~PS` can pause and resume printing. |
| **Cover Open** | The printer accepts writes and holds jobs. An unanswered `~HS` read returns HTTP 200 with an empty body after about 500 ms. `~HQES` reports the head-open bit. Closing the cover releases jobs when the printer is otherwise ready. |
| **Unreachable** | The printer remains discoverable. Reads and writes targeting it return the Browser Print connection error (HTTP 500). Failed writes do not enter the printer queue. Jobs already accepted can continue printing. |
| **Simulate Paper Out** | The printer accepts writes and holds jobs. `~HS` waits for the read timeout, and `~HQES` reports media out. Choose **Refill Paper**, then **Resume (FEED)** to release jobs. |

A printer resumes its queued jobs in arrival order when its printing holds are cleared. Each successful render produces one preview, and a client re-sending a job submits another copy. Faults and queued jobs are cleared when the emulator quits.

## Notes

- Rendering uses the public Labelary API.
- If rendering fails, the request still returns success so client code can continue while you debug requests.
- On macOS 15+, TLS identity import is memory-only to avoid repeated Keychain private-key permission prompts.

## Package for distribution

Create a distributable `.app` and zip archive:

```bash
./scripts/package-macos.sh
```

Artifacts are written to `dist/`:

- `dist/Virtual Label Printer.app`
- `dist/Virtual Label Printer.zip`

Optional signing before sharing:

```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/package-macos.sh
```

### Prepare a GitHub release

Use a Mac with Xcode selected, a valid **Developer ID Application** identity
and its private key in your Keychain, and GitHub CLI access to create releases
in the `origin` repository. Set up the notarization profile once. The command
prompts for your Apple ID, Team ID, and an app-specific password.

```bash
gh auth login --hostname github.com
xcrun notarytool store-credentials virtual-label-printer
```

Commit the release changes, including the updated packaging script. Once
that commit is on GitHub, check it out and run these commands to create a
version tag and prepare the release. The Sparkle signing key for
`nl.targeter.virtual-label-printer` must be available in the release Mac's
Keychain. Keep a secure backup of that key and import the same key when moving
the release workflow to another Mac. The public key is pinned in the app.

```bash
git tag -a v1.0.0 -m "Release v1.0.0"
git push origin refs/tags/v1.0.0
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  NOTARY_PROFILE=virtual-label-printer ./scripts/release-macos.sh v1.0.0
```

The script builds the tagged source in a temporary directory, runs the Swift
tests, and uses the tag and its first-parent commit count as the app version
and build number. The release build targets the build Mac's architecture.
The script signs with hardened runtime and a secure timestamp, waits for
Apple to accept the notarization, staples the ticket, and verifies the app
extracted from the final ZIP. Sparkle signs that ZIP and the `appcast.xml`
update feed. Both files are saved in `dist/` and attached to the draft GitHub
release with generated notes.

Review the draft and smoke-test the app on a test account. Publish the release
with both assets and mark it as **Latest** so Sparkle can find the feed. Keep
the app's build number increasing between releases, including after any Git
history rewrite.

If GitHub creates the draft but the upload fails, attach both verified assets
from `dist/` in GitHub. If Apple rejects notarization, the submission ID in
the script output lets you retrieve the log.

```bash
xcrun notarytool log SUBMISSION_ID --keychain-profile virtual-label-printer
```
