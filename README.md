# Virtual Label Printer (macOS menu bar)

Virtual Label Printer lets you test and demo macOS label printer integrations without physical hardware. It emulates Zebra Browser Print, renders captured ZPL jobs as previews, and lets you simulate printer faults and recovery.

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

## Get started

The setup guide opens automatically on a clean installation. Use it to add and name printers, select their label sizes, and choose a default with **Make Default**. The HTTPS step shows certificate trust and connection status separately. After you trust the local CA, the guide checks printer discovery at both `localhost` and `127.0.0.1` on your configured HTTPS port.

The emulator runs during setup. **Skip Setup** is available on every step, and saved printer settings stay in effect. If you close an unfinished first-run guide, it starts again from the overview on your next launch. Open **Setup Guide…** from the printer icon in the macOS menu bar to revisit it. While the guide is open, clicking the icon brings its window forward.

### Test from your browser

1. Choose **Open Browser Test** in the guide or menu bar. The app passes your configured HTTPS port to the [Browser Print test page](https://targeter.github.io/virtual-label-printer/).
2. Click **Find Printers**. The page lists the printers your browser can reach and marks the default. If your browser asks for local network access, allow it for the test page.
3. Choose a printer and click **Print Test Label**. The page confirms that the emulator received the sample ZPL. Check the rendered result in the app, or reopen it with **Show Labels**.

If GitHub Pages is unavailable, you can serve the same page from a local checkout with Python 3:

```bash
python3 -m http.server 8000 --bind 127.0.0.1 --directory BrowserTest
```

Open [the local test page](http://127.0.0.1:8000/) and enter your HTTPS port. The test still connects to the emulator over HTTPS and requires certificate trust.

## Printers and connections

In the menu bar, **Printers** lists each printer and its active faults. **Settings… → Printers** lets you add, remove, and rename printers and set each printer’s label size. Supported sizes are `10 x 5 cm` (default), `10 x 15 cm`, and `10 x 21 cm`. To change the default printer, use **Make Default** in the setup guide and save the list.

Browser Print clients can use these default addresses:

| Protocol | Address |
| --- | --- |
| HTTP | `http://127.0.0.1:9100` |
| HTTPS | `https://localhost:9101` or `https://127.0.0.1:9101` |

Use **Settings… → Connection** to change the ports, manage HTTPS trust, or inspect the last request.

### Trust the local HTTPS certificate

Choose **Trust HTTPS Certificate** in the guide or under **Settings… → Connection** and approve the macOS prompt. The app adds its dedicated local CA to your user Keychain for SSL. It issues a single server certificate for `localhost` and the loopback IP addresses, then deletes the CA's private key.

If **Set Up HTTPS Certificate…** appears in the menu bar after an upgrade, use it to open the HTTPS step and trust the current CA.

If Firefox was running when you trusted the CA, quit it completely and reopen it. Make sure **Allow Firefox to automatically trust third-party root certificates you install** is enabled under **Settings → Privacy & Security → Certificates**.

If Firefox still shows `SEC_ERROR_UNKNOWN_ISSUER`, open **View Certificates → Authorities → Import** in those same settings. Select `~/Library/Application Support/VirtualLabelPrinter/localhost-tls-v3/localhost-ca.pem` and enable website trust for this CA.

Check discovery on both listeners with:

```bash
curl http://127.0.0.1:9100/available
curl https://localhost:9101/available
```

## App updates

Open **About Virtual Label Printer** in the menu bar menu to see the running
app's version and build number and visit its GitHub repository.
Choose **Changelog…** to read the published GitHub release notes in the app.

Packaged release builds check for new GitHub releases automatically by default.
Change that preference under **Settings → General → Software Updates**.
Use **Check Now** there or **Check for Updates…** in the menu bar menu to check
manually. Sparkle verifies updates before installation and offers automatic
installation as a separate user option.
Install the first Sparkle-enabled release from GitHub or Homebrew to start
receiving updates.

## Build from source

```bash
swift run VirtualLabelPrinter
```

To use the native app target, open the checked-in Xcode project:

```bash
open VirtualLabelPrinter.xcodeproj
```

Inside Xcode you can configure Signing & Capabilities and other app target properties.

The icon is generated to `App/Resources/AppIcon.icns`.

## Browser Print behavior

The emulator supports `GET /available`, `GET /default`, `POST /write`, and `GET /read` or `POST /read`.

- Requests to `/write` with a ZPL body containing `^XA` are treated as print jobs.
- The emulator resolves the target printer from request hints (`uid` / `printer` / `device` / `name` in query/body/headers) and falls back to the first configured printer.
- The emulator sends ZPL to Labelary for rendering using that printer's configured paper size.
- A single preview window opens at the top right of the active display without taking focus. New labels append at the bottom with the receiving printer name and original ZPL. If a job contains multiple label formats or requests copies with `^PQ`, each label gets its own preview in print order, numbered within the job. Remove individual labels with their circular close buttons or reopen the window with **Show Labels**.

## Simulate printer faults

Open the menu bar app and choose a printer under **Printers**. You can combine faults on the same printer. Active conditions appear next to its name. Toggle **Paused**, **Cover Open**, and **Unreachable** independently. Paper-out recovery uses **Refill Paper** followed by **Resume (FEED)**.

| Control | Browser Print behavior |
| --- | --- |
| **Paused** | The printer accepts writes and holds jobs. `~HS` reports the pause flag. The menu or the standalone ZPL commands `~PP` and `~PS` can pause and resume printing. |
| **Cover Open** | The printer accepts writes and holds jobs. An unanswered `~HS` read returns HTTP 200 with an empty body after about 500 ms. `~HQES` reports the head-open bit. Closing the cover releases jobs when the printer is otherwise ready. |
| **Unreachable** | The printer remains discoverable. Reads and writes targeting it return the Browser Print connection error (HTTP 500). Failed writes do not enter the printer queue. Jobs already accepted can continue printing. |
| **Simulate Paper Out** | The printer accepts writes and holds jobs. `~HS` waits for the read timeout, and `~HQES` reports media out. Choose **Refill Paper**, then **Resume (FEED)** to release jobs. |

A printer resumes its queued jobs in arrival order when its printing holds are cleared. Each label rendered for a job produces one preview, and a client re-sending a job submits another copy of that job. Faults and queued jobs are cleared when the emulator quits.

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
