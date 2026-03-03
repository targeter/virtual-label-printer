# PROJECT KNOWLEDGE BASE

Generated: 2026-03-02T00:00:00Z
Commit: 013a23f
Branch: main

## OVERVIEW

macOS menu bar Swift executable emulating Zebra Browser Print over local HTTPS. It captures ZPL print jobs and opens rendered previews instead of sending to hardware.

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
| HTTPS server + routes | `Core/Networking/ServerController.swift` | `/available`, `/default`, `/write`, `/read` |
| HTTP parsing primitives | `Core/Networking/HTTPTypes.swift` | request parse, response serialization |
| TLS identity handling | `Core/Security/TLSIdentityManager.swift` | self-signed cert generation/loading |
| ZPL render API | `Core/Rendering/ZPLRenderer.swift` | Labelary call with selected label dimensions |
| Preview window behavior | `App/PreviewWindowManager.swift` | monitor placement, no focus steal, payload collapse state |
| Packaging flow | `scripts/package-macos.sh`, `App/Resources/Info.plist` | `.app` + `.zip`, optional signing |

## CONVENTIONS

- Browser Print compatibility takes precedence over internal API preferences.
- Local endpoint is HTTPS on `127.0.0.1:<port>` with self-signed cert.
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

## NOTES

- Use `swift test` for the baseline regression suite; runtime smoke checks still matter for UI behavior.
- Packaging artifacts are emitted in `dist/` and ignored by git.
- See `App/AGENTS.md` for the runtime implementation map.
