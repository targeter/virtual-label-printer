# PROJECT KNOWLEDGE BASE

Generated: 2026-03-02T00:00:00Z
Commit: 013a23f
Branch: main

## OVERVIEW

macOS menu bar Swift executable emulating Zebra Browser Print over local HTTP and HTTPS. It captures ZPL print jobs and opens rendered previews instead of sending to hardware.

## STRUCTURE

```text
virtual-label-printer/
├── App/                                 # menu bar app shell + UI resources
├── Core/                                # HTTP/TLS/rendering/runtime logic
├── Tests/                               # unit tests
├── scripts/                             # packaging + icon generation
├── README.md
├── Package.swift
└── AGENTS.md
```

## WHERE TO LOOK

| Task | Location | Notes |
|------|----------|-------|
| App entry + lifecycle | `App/AppMain.swift` | `@main`, `AppDelegate`, menu bar scene |
| Stateful config + restarts | `App/AppState.swift` | persisted port/label size, server restart wiring |
| HTTP/HTTPS listeners + routes | `Core/Networking/ServerController.swift` | `/available`, `/default`, `/write`, `/read` |
| HTTP parsing primitives | `Core/Networking/HTTPTypes.swift` | request parse, response serialization |
| TLS identity handling | `Core/Security/TLSIdentityManager.swift` | local CA and server certificate generation, identity import, and user-domain trust |
| ZPL render API | `Core/Rendering/ZPLRenderer.swift` | Labelary call with selected label dimensions |
| Preview window behavior | `App/PreviewWindowManager.swift` | monitor placement, no focus steal, payload collapse state |
| Packaging flow | `scripts/package-macos.sh`, `App/Resources/Info.plist` | `.app` + `.zip`, optional signing |

## CONVENTIONS

- Browser Print compatibility takes precedence over internal API preferences.
- Default loopback ports are HTTP `9100` and HTTPS `9101`. The app trusts a dedicated local CA for SSL in the user Keychain. The CA issues only the loopback server certificate and the app discards the CA private key after signing.
- Keep the `/available` response envelope as `{"printer":[...]}`. `/default` returns the first configured printer, and `/write` and `/read` must stay compatible with existing clients.
- Persisted settings keys are stable: `emulator.port`, `emulator.https-port`, `emulator.printers`, `emulator.label-size`, `preview.payload.expanded`.
- Label sizes exposed in UI map to Labelary dimensions: `10x5`, `10x15`, `10x21`.

## ANTI-PATTERNS (THIS PROJECT)

- Do not change endpoint contracts (`/available`, `/default`, `/write`, `/read`) unless explicitly requested.
- Do not make preview windows steal focus.
- Do not break top-right active-monitor placement behavior for preview popups.

## COMMANDS

```bash
swift run VirtualLabelPrinter
swift build
./scripts/package-macos.sh
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/package-macos.sh
```

## VERIFICATION

- Run `swift test` for HTTP request parsing, request completeness, and response serialization. Use a running app to verify listeners, printer targeting, previews, and Keychain trust. Check signed distribution separately.
- Check `/available` and `/default` over both listeners. Configure two printers with distinct names and paper sizes. Send a synthetic ZPL job to each by its advertised UID and confirm the receiving names, sizes, and preview order. A successful `/write` can still be followed by a rendering failure.
- Use only synthetic ZPL in smoke tests because the app forwards label data to the public Labelary API.
- When changing certificate trust, use a test macOS account to verify the first and repeated clicks on **Trust HTTPS Cert**. Verify trust with `curl https://localhost:9101/available` without `-k`.

## NOTES

- Older references to `Sources/VirtualLabelPrinter/` predate the `App/` and `Core/` split.
- Packaging artifacts are emitted in `dist/` and ignored by git.
- See `App/AGENTS.md` for the runtime implementation map.
