---
name: hpr-extension
description: Develop, edit, and debug Lua extensions for HPR (Human Pattern Recorder). Use whenever creating or modifying HPR extension scripts, backends, overrides, or analytics tools.
---

# HPR Lua Extension Field Manual

## Source of Truth
Read `./HPR_API.lua` before writing or modifying `HPR.*` calls, `HPR.overrides.*` hooks, or event payloads. It is a `---@meta` LuaLS stub matching the exact running HPR version — **never** `require`, execute, or edit it for runtime logic.

## Workflow & Debugging
1. Implement in the extension's `.lua` file using `./HPR_API.lua` for exact signatures.
2. Run and test:
   - `hpr run <extension-file>.lua` — loads along with installed extensions (matches real usage).
   - `hpr run <extension-file>.lua --only` — loads **only** this extension (isolated debugging).
   - Close any running HPR instance first (`hpr run` will exit with a message if one is running).
   - Use `HPR.log(HPR.extensionName, "msg")` for logging; avoid `print` spamming inside fast `onTick` loops.
   - `HPR.reloadMyself()` reloads the current extension; `HPR.getLoadedExtensions()` lists `{ authorName, extensionName }`.
   - After upgrading HPR, run `hpr refresh` in this folder to update `HPR_API.lua` and this skill.
  - If you manually set `HPR.useHPRTablePrefix = false` or `HPR.useLegacyAPISuffix = true` (or call `HPR.setUseHPRTablePrefix(false)` / `HPR.setLegacyAPISuffix(true)`), run `hpr refresh` so it auto-detects those flags and regenerates `HPR_API.lua` with matching IntelliSense aliases (`--no-prefix` / `--legacy` also work explicitly). Prefer `HPR.*` without `_E` for new extensions.

## Pure Lua vs Native DLL / `.so` Extensions
- **What pure Lua is great for:**
  - Tracking backends (`HPR.registerBackend`), `HPR.overrides.*` interceptors, event listeners, SQLite analytics (`dbQuery*`), limits/goals, insights, HTTP client & local HTTP server (`startServer`), JSON, sandboxed CSV storage, OS notifications, and two-button modal popups (`showUiPopup`).
  - Tweaking **existing** UI properties/callbacks (`setUiProperty`, `registerUiCallback`) — note this requires `UiRegistry` to be active (interpreted UI mode, `use-interpreter = true`).
- **What pure Lua cannot reliably do:**
  - Building new custom UI components, complex widgets, or separate windows — `setUiProperty`/`registerUiCallback` only target properties/callbacks that *already exist* in the `.slint` file, and `setUiImage` currently only pushes raw RGBA bytes to `"miscImage_S"`.
  - **Bottom line:** For real custom UI, build a native `.dll` (Windows) / `.so` (Linux) module instead of trying to hack it in pure Lua.

## Native DLL / `.so` Loading
- **Enable in config:** Users must enable **`allow-native-libraries`** in Settings (`config.csv`, default: `false`). This unlocks Lua's `package` library (`require`, `package.loadlib`). `io` and `os` remain disabled.
- **Loading from Lua:** Keep your `.lua` file as the loader/glue script and load the native module with `require(...)` or `package.loadlib("<path>", "luaopen_<name>")`.
- **Check gracefully first:** Check `HPR.getSystemConfig("allow-native-libraries") == "true"` (or `package ~= nil`) and log/notify clearly if disabled.
- **Slint thread safety:** HPR exports:
  ```c
  extern "C" void HPR_invokeOnSlintThread(void (*fn)(void *), void *userdata);
  ```
  Use this from your native module to dispatch UI creation/updates onto Slint's main event loop thread.
- **ABI warning:** If your native DLL/SO links against Slint directly, it **must** be built against the same Slint version HPR uses (otherwise it can fail to load or crash on version mismatch).

## Lifecycle, Threading & Timing Rules
- **Metadata fields** (set at top level): `HPR.authorName`, `HPR.extensionName`, `HPR.versionSupport` (leading `v`/`V` is stripped). Omitting author/name assigns random `anon_*` / `ext_*` IDs.
- **Event latency:** Events are queued and dispatched on the extension thread **right before `onTick(deltaMs)`**. Returning `60000` from `init()` delays `WINDOW_CHANGED` and other events by up to 60s. Use `250`–`1000` ms if you react to events.
- **`luaMutex` contention:** `onAction()`, `registerBackend` callbacks, and `registerUiCallback` handlers run under this extension's `luaMutex`. Never call `HPR.sleep()` or slow HTTP requests inside them — you will block window tracking or the UI.
- **Unload timeout:** Default config `extension-reload-timeout` is `450ms`. If `onTick`/`onExit` blocks past that during unload/reload, HPR detaches the thread and wipes `HPR`. Keep ticks short and use `HPR.sleep(ms)` (50ms chunks, exits early on stop).

## Critical Gotchas
- **Restricted Lua stdlib:** Only `base`, `string`, `table`, and `math` are loaded. Do **not** use `io`, `os`, or `require` (`package` is only enabled when config `allow-native-libraries` is `true`).
- **HTTP return vs override mismatch:**
  - Calling `HPR.httpGet/Post/Put/Delete` returns **two values**: `local body, status = HPR.httpGet(...)`.
  - Overriding `HPR.overrides.httpGet/Post/Put/Delete` must return a **table**: `{ body = "...", status = 200 }` (or `nil` to pass through).
- **Date & time formats:**
  - `DD-MM-YY` (e.g. `"20-12-26"`): `convertToDate_DDMMYY`, `parseDate_DDMMYY`, `extractMMYY_from_DDMMYY`, `getDbPathForDate`, `dbQueryRange`.
  - `MM-YY` (e.g. `"12-26"`): `convertToDate_MMYY`, `parseDate_MMYY`.
  - `formatTime_HHMMSS(ms)` returns human-readable **`"Xh Ym Zs"`** (NOT colon-separated `HH:MM:SS`).
  - `convertToTime_HHMMSS_12(ms)` returns lowercase `"HH:MM:SS am/pm"`.
- **Units:** Most APIs use **milliseconds**. `setLimit`/`getLimit` and `setGoal`/`getGoal` use **minutes** (returning `-1` when unset).
- **Sandboxed CSV paths:** `readCsv`, `writeCsv`, `deleteCsv` only accept relative paths inside HPR's extensions dir (or the script's parent dir during `hpr run`).
- **Events gap:** `HPR.disconnect` and `HPR.emit` currently do not map `LOAD_DATABASE_NUMBER` in C++.
- **Never call `HPR.crash()`** unless explicitly asked — it immediately terminates HPR with exit code `0`.

## SQLite Schema (Daily DB: `<HPR_DB>/<MM-YY>/<DD-MM-YY>.db`)
`dbQuery*` returns an array of `{ [columnName] = stringValue }`. `dbQueryNumber` / `dbQueryRange` time out at `7500ms` (returning `{}`). `dbQueryHistorical` waits up to `5s` for async load.
- `app_usage(name text unique, duration int)` — ms per app
- `tab_usage(name text unique, duration int)` — ms per browser tab
- `project_usage(name text unique, duration int)` — ms per project
- `switch_history(fromWindow text, toWindow text, timeStamp int unique)`
- `app_limits(name text unique, minutes int)` / `limit_bases(name text unique, base_ms int)`
- `app_goals(name text unique, minutes int)` / `goal_bases(name text unique, base_ms int)`
- `productivity_scores_daily(score int)`
- `productivity_scores_hourly(hour int unique, score int)`

## Event Payload Shapes
- `WINDOW_CHANGED`: `{ fromWindow = "...", toWindow = "..." }`
- `LOAD_DATABASE_SINGULAR`: `{ date = "DD-MM-YY" }`
- `LOAD_DATABASE_NUMBER`: `{ days = 7, mode = "..." }`
- `LOAD_DATABASE_RANGE`: `{ dateFrom = "DD-MM-YY", dateTo = "DD-MM-YY", mode = "..." }`
- `APP_ERROR`: `{ error = "..." }`
- `LOAD_LIVE_DATA`, `MIDNIGHT_ROLLOVER`, `UI_READY`, `UI_HIDDEN`, `UI_VISIBLE`, `HISTORY_LOADED_*`: `nil`

## Extension Archetypes

### 1. Override / Interceptor (`HPR.overrides.*`)
All 30 hooks are typed in `HPR_API.lua` under `HPROverrides`. Return `nil` to fall through to HPR's default behavior.
```lua
HPR.overrides.validateAndUpdateWindow_Cross = function(windowName)
	if windowName == "secret-app" then return "Private" end
	return nil
end

HPR.overrides.showNotification = function(title, msg)
	HPR.log(HPR.extensionName, "Intercepted: " .. title .. " - " .. msg)
	return true -- suppresses default OS notification
end
```

### 2. Custom Window-Tracking Backend
```lua
HPR.registerBackend(
	"my-backend",
	function(env) return env == "MyDE" end,
	function() HPR.log(HPR.extensionName, "Backend initialized") end,
	function() return "app-name" end,
	function() return "window-title" end,
	function() return "1234" end
)
```

### 3. Local HTTP Server / Integration
```lua
function init()
	HPR.startServer(8787, function(req)
		if req.path == "/window" then
			return { status = 200, body = HPR.toJSON({ app = HPR.getCurrentWindow() }) }
		end
		return "ok"
	end)
	return 1000
end
```

### 4. Historical SQLite Analytics
```lua
local rows = HPR.dbQueryNumber(7, "daily", "SELECT name, SUM(duration) AS total_ms FROM app_usage GROUP BY name ORDER BY total_ms DESC LIMIT 5")
for _, row in ipairs(rows) do
	HPR.log(HPR.extensionName, row.name .. ": " .. HPR.formatTime_HHMMSS(tonumber(row.total_ms) or 0))
end
```

### 5. Event Listener + Sandboxed CSV State
```lua
local subId = nil
function init()
	subId = HPR.connect("WINDOW_CHANGED", function(data)
		if data and data.toWindow then
			HPR.writeCsv("state.csv", "lastWindow", data.toWindow)
		end
	end)
	return 500
end
function onExit()
	if subId then HPR.disconnect("WINDOW_CHANGED", subId) end
end
```
