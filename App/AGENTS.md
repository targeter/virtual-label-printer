# MODULE KNOWLEDGE BASE

Generated: 2026-03-02T00:00:00Z
Parent: `../AGENTS.md`

## OVERVIEW

Runtime module for app lifecycle, local HTTP and HTTPS Browser Print emulation, ZPL rendering, and preview window behavior.

## WHERE TO LOOK

| Task | File | Notes |
|------|------|-------|
| App startup | `AppMain.swift` | `@main` app entry, `AppDelegate`, menu bar scene |
| Shared state + preferences | `AppState.swift` | persisted keys, server restart on port/size changes |
| Endpoint routing | `../Core/Networking/ServerController.swift` | Browser Print route contract + event emission |
| Request/response wire format | `../Core/Networking/HTTPTypes.swift` | HTTP parse + response serialization |
| TLS cert lifecycle | `../Core/Security/TLSIdentityManager.swift` | local CA and server certificate files, identity import, and Keychain trust |
| ZPL rendering | `../Core/Rendering/ZPLRenderer.swift` | Labelary URL + selected dimensions |
| Preview UI behavior | `PreviewWindowManager.swift` | active-monitor placement, focus behavior, payload collapse state |

## CONVENTIONS

- Keep route compatibility stable for `/available`, `/default`, `/write`, `/read`.
- Preserve persisted keys: `emulator.port`, `emulator.https-port`, `emulator.printers`, `emulator.label-size`, `preview.payload.expanded`.
- Label size mapping is canonical in `AppState`: `10x5`, `10x15`, `10x21`.
- `AppState` persists each printer's ID, name, and paper size, along with both ports. Printer edits restart the listeners. When changing request routing, verify targeting a non-default printer by its advertised UID.
- The menu shows server status and printer count. **Show Labels**, **Settings…**, and **Quit** are the quick actions. Settings contains printer management, connection ports, certificate trust, and request diagnostics.
- Reuse one preview window. Append new labels at the bottom with the receiving printer name and original ZPL. Each label has a native circular remove button, and **Show Labels** opens the window on demand.
- Store the loopback TLS identity under Application Support. **Trust HTTPS Certificate** adds its dedicated CA certificate to the current user's Keychain and sets SSL trust.

## ANTI-PATTERNS

- Do not alter `/available` response shape away from Browser Print-compatible payload.
- Do not activate the app from the label preview path or make preview windows steal focus.
- Do not break top-right active-monitor placement logic.

## QUICK VERIFY

```bash
swift build
swift run VirtualLabelPrinter
curl http://127.0.0.1:9100/available
curl -k https://localhost:9101/available
```

The `-k` probe checks the listener. After clicking **Trust HTTPS Certificate**, check `curl https://localhost:9101/available` with certificate verification enabled. See [the project verification checklist](../AGENTS.md#verification) for routing and preview checks.
