# Virtual Label Printer (macOS menu bar)

Virtual Label Printer lets you test and demo macOS label printer integrations without physical hardware. It emulates Zebra Browser Print and renders captured ZPL jobs as previews.

## What it emulates

- `GET /available`
- `GET /default`
- `POST /write`
- `GET /read` and `POST /read`

The app serves both HTTP and HTTPS on `127.0.0.1`:

- HTTP defaults to `9100`
- HTTPS defaults to `9101` (self-signed localhost certificate)

You can change both ports from the menu bar popover.

You can configure multiple emulated printers from the menu bar:

- Add/remove printers
- Set each printer name
- Set each printer paper size (persisted per printer)

Supported sizes:

- `10 x 5 cm` (default)
- `10 x 15 cm`
- `10 x 21 cm`

## Run

```bash
swift run VirtualLabelPrinter
```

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

To use HTTPS with certificate verification, click **Trust HTTPS Cert** in the menu bar popover and connect to `https://localhost:9101`. The app sets trust for `localhost` in your user Keychain.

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
