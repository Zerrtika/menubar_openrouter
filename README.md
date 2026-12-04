# OpenRouter Credits — macOS menu bar

A tiny, dependency-free macOS menu-bar app that shows your remaining OpenRouter
credits, how much you have used, and when the balance was last refreshed.

## What it does

- Displays remaining credits as USD (for example `$74.75`) in the menu bar.
- Menu items: remaining balance, used/total, last updated time, **Refresh now**,
  **Open Dashboard** (https://openrouter.ai/), a refresh-interval picker
  (**1 min / 5 min / 30 min**), **Settings…** and **Quit**.
- The balance is `total_credits - total_usage` from
  `GET https://openrouter.ai/api/v1/credits` with an `Authorization: Bearer`
  header. The API key is never logged, printed, or sent anywhere except that
  endpoint.

## Requirements

- macOS 13 (Ventura) or later (`MenuBarExtra` and `SettingsLink` require it).
- Xcode command line tools: `xcode-select --install`.
- An OpenRouter API key. Reading credits may require a **management key** — a
  normal generation key can return 401/403. Create one in the OpenRouter
  dashboard if needed.

## Build and run

From macOS, in a Terminal:

```bash
cd /path/to/zerrtika_mac_openrouter
chmod +x build.sh      # only needed once
./build.sh
open dist/OpenRouterCredits.app
```

`build.sh` compiles `main.swift` with `swiftc`, assembles
`dist/OpenRouterCredits.app`, writes a minimal `Info.plist` with
`LSUIElement=1` (menu bar only, no Dock icon), copies the executable into
`Contents/MacOS`, and prints the command to open it. The
`dist/` folder is gitignored and can be deleted at any time.

There is no separate installation step: run the `.app` from wherever it was
built. To have it start at login, add it to **System Settings → General → Login
Items & Extensions**.

## Settings and storage

Open **Settings…** from the menu bar (or press ⌘,) to enter your API key in a
`SecureField` and choose the refresh interval.

- **API key:** stored in the macOS Keychain as a generic password item
  (service `com.zerrtika.openrouter-credits`, account `openrouter-api-key`),
  accessible only when unlocked on this device. **Remove Key** deletes it.
  The key is never written to `UserDefaults` or a log file.
- **Refresh interval:** stored in `UserDefaults` under
  `refreshIntervalMinutes` (default 5). Changing it re-schedules the timer
  immediately; the setting also appears in the menu.

## Status values

The menu bar shows a short status when there is no balance to display:

| Status | Meaning |
| --- | --- |
| `No key set` | Add a key in Settings, then Refresh now. |
| `Unauthorized` | 401/403 from OpenRouter; the key may need to be a management key. |
| `HTTP <code>` | Other HTTP error; the menu shows the code and detail. |
| `Offline` | Network/URLSession failure; check connectivity and try again. |
| `Error` | Unexpected response (for example, JSON could not be decoded). |

## Troubleshooting

- **401 / 403 (`Unauthorized`):** the key is wrong, revoked, or lacks
  management permission for the credits endpoint. Generate a management key in
  the OpenRouter dashboard, paste it into Settings, and press **Refresh now**.
- **"No key set":** the Keychain item is missing or empty. Save the key again in
  Settings.
- **"Offline":** check your network or proxy; the app uses `URLSession` with a
  15-second timeout and retries on the next interval or via Refresh now.
- **The menu never updates:** confirm a key is set and that the chosen interval
  has elapsed; hit **Refresh now** to force an update.
- **macOS refuses to open the app:** right-click the `.app` and choose **Open**,
  or rebuild locally with `./build.sh` (a locally built binary is not quarantined).

## Uninstall

1. Open **Settings… → Remove Key** to delete the Keychain item (or use Keychain
   Access and delete the item for service `com.zerrtika.openrouter-credits`).
2. Choose **Quit** in the menu bar.
3. Delete `dist/OpenRouterCredits.app` and remove it from your Login Items if
   you added it.
4. Optionally clear the saved interval with:
   `defaults delete com.zerrtika.openrouter-credits refreshIntervalMinutes`

## Files

- `main.swift` — the whole app: Keychain helper, model/timer, menu and settings.
- `build.sh` — compile and assemble the `.app` bundle.
- `.gitignore` — ignores `dist/`.
