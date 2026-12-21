---@meta
--[[
  HPR Lua Extension API Reference (LuaLS / lua-language-server stub)
  ===================================================================
  This file is NOT executed by HPR. It exists purely so editors with LuaLS
  (VS Code, Neovim, Zed, Helix, etc.) provide full autocomplete, hover docs,
  and type checking — even without HPR's website or C++ source code.

  Quick Reference:
  - Standard Lua libraries enabled: base, string, table, math
    (`package` is only enabled when config "allow-native-libraries" is true).
  - Date/time formats:
      * DD-MM-YY  (e.g. "20-12-26") — used by convertToDate_DDMMYY, parseDate_DDMMYY,
        extractMMYY_from_DDMMYY, getDbPathForDate, dbQueryRange.
      * MM-YY     (e.g. "12-26")    — used by convertToDate_MMYY, parseDate_MMYY.
      * 12h clock (e.g. "09:17:20 pm") — lowercase am/pm from convertToTime_HHMMSS_12.
      * Duration  (e.g. "1h 5m 3s") — human-readable from formatTime_HHMMSS (NOT HH:MM:SS).
  - Database query rows are returned as arrays of { [columnName] = stringValue }.
  - Daily SQLite schema (WAL mode; file path is <HPR_DB>/<MM-YY>/<DD-MM-YY>.db):
      * app_usage(name text unique, duration int)
      * tab_usage(name text unique, duration int)
      * project_usage(name text unique, duration int)
      * switch_history(fromWindow text, toWindow text, timeStamp int unique)
      * app_limits(name text unique, minutes int)
      * app_goals(name text unique, minutes int)
      * limit_bases(name text unique, base_ms int)
      * goal_bases(name text unique, base_ms int)
      * productivity_scores_daily(score int)
      * productivity_scores_hourly(hour int unique, score int)
  - Time values in API calls are generally milliseconds (ms), except setLimit/getLimit
    and setGoal/getGoal which use minutes.
  - Threading & timing rules:
      * Events are queued and dispatched right before `onTick(deltaMs)`.
      * `onAction`, `registerBackend`, and `registerUiCallback` callbacks run under `luaMutex`.
      * Default `extension-reload-timeout` is 450ms; blocking longer detaches the thread.
  - Pure Lua vs Native DLL/.so extensions:
      * Pure Lua cannot reliably build custom UI components or new windows; `setUiProperty`
        and `registerUiCallback` only target existing `.slint` properties/callbacks (when
        interpreted UI is active), and `setUiImage` currently targets `"miscImage_S"`.
      * For real custom UI, build a native `.dll` (Windows) / `.so` (Linux) module loaded
        via `require` or `package.loadlib` with config `allow-native-libraries = true`.
        Use the exported C symbol `HPR_invokeOnSlintThread(void (*fn)(void*), void *userdata)`
        to marshal UI work onto Slint's main thread. If linking Slint, match HPR's Slint version.
  - Files created with `HPR new <name>` are self-contained via `.luarc.json`.
  - If you copy this dev folder into HPR's extensions directory, HPR automatically
    skips `HPR_API.lua` when loading extensions.
]]

-- ============================================================================
-- Custom Types
-- ============================================================================

---@class HPRHttpRequest
---@field method string HTTP method (e.g. "GET", "POST")
---@field path string Request path (e.g. "/status")
---@field body string Raw request body
---@field headers table<string, string> Request headers

---@class HPRHttpResponse
---@field status? integer HTTP status code (defaults to 200)
---@field body? string Response body string
---@field headers? table<string, string> Response headers

---@class HPRLoadedExtension
---@field authorName string Extension author identifier
---@field extensionName string Extension display/name identifier

---@alias HPRDbRow table<string, string>
---@alias HPRCsvScalar string | number | boolean
---@alias HPRCsvValue HPRCsvScalar | HPRCsvScalar[]

---@class HPRWindowChangedData
---@field fromWindow string Previous active window name
---@field toWindow string New active window name

---@class HPRDatabaseDateSingular
---@field date string Date in DD-MM-YY format

---@class HPRDatabaseDateNumber
---@field days integer Number of days back starting from today
---@field mode string Query/load mode

---@class HPRDatabaseDateRange
---@field dateFrom string Start date in DD-MM-YY format
---@field dateTo string End date in DD-MM-YY format
---@field mode string Query/load mode

---@class HPRErrorGuiData
---@field error string Error message text

---@class HPRHttpOverrideResponse
---@field body? string Mock/filtered HTTP response body
---@field status? integer Mock/filtered HTTP status code (defaults to 200)

---@alias HPREventPayload
---| HPRWindowChangedData
---| HPRDatabaseDateSingular
---| HPRDatabaseDateNumber
---| HPRDatabaseDateRange
---| HPRErrorGuiData
---| table
---| nil

---@alias HPREventName
---| "LOAD_DATABASE_SINGULAR"
---| "HISTORY_LOADED_SINGULAR"
---| "LOAD_LIVE_DATA"
---| "APP_ERROR"
---| "MIDNIGHT_ROLLOVER"
---| "WINDOW_CHANGED"
---| "UI_READY"
---| "LOAD_DATABASE_NUMBER"
---| "LOAD_DATABASE_RANGE"
---| "HISTORY_LOADED_NUMBER"
---| "HISTORY_LOADED_RANGE"
---| "UI_HIDDEN"
---| "UI_VISIBLE"
---| string

-- ============================================================================
-- Global HPR Namespace & Extension Metadata Fields
-- ============================================================================

---All 30 overridable hooks supported via `HPR.overrides.<name>`.
---Return `nil` from an override to fall through to HPR's default implementation.
---@class HPROverrides
---@field validateAndUpdateWindow_Cross? fun(windowName: string): string? Normalize/filter raw window name
---@field showNotification? fun(title: string, msg: string): any Override OS notification display
---@field getAlias? fun(rawName: string): string? Override app alias lookup
---@field getAlias_Tab? fun(rawName: string): string? Override tab alias lookup
---@field getAlias_Project? fun(rawName: string): string? Override project alias lookup
---@field getReverseAlias? fun(aliasName: string): string? Override reverse app alias lookup
---@field getReverseAlias_Tab? fun(aliasName: string): string? Override reverse tab alias lookup
---@field getReverseAlias_Project? fun(aliasName: string): string? Override reverse project alias lookup
---@field dbQuery? fun(sql: string, params: string[]): HPRDbRow[]? Intercept active DB SELECT queries
---@field dbExecute? fun(sql: string, params: string[]): any Intercept DB write SQL
---@field dbQueryPath? fun(dbPath: string, sql: string, params: string[]): HPRDbRow[]? Intercept DB queries by path
---@field dbQueryHistorical? fun(sql: string, params: string[]): HPRDbRow[]? Intercept historical DB queries
---@field getLoadedHistDbPath? fun(): string? Override currently loaded historical DB path
---@field getDbPathForDate? fun(date: string): string? Override DB path resolution for DD-MM-YY
---@field getCurrentWindow_E? fun(): string? Spoof active window name
---@field getCurrentTitle_E? fun(): string? Spoof active window title
---@field getLiveTimeLogPerApp_E? fun(): table<string, number>? Override live app time log (ms)
---@field getLiveTimeLogPerTab_E? fun(): table<string, number>? Override live tab time log (ms)
---@field getLiveTimeLogPerProject_E? fun(): table<string, number>? Override live project time log (ms)
---@field httpGet? fun(host: string, path: string, secure: boolean, headers: table<string, string>): HPRHttpOverrideResponse?
---@field httpPost? fun(host: string, path: string, body: string, secure: boolean, headers: table<string, string>): HPRHttpOverrideResponse?
---@field httpPut? fun(host: string, path: string, body: string, secure: boolean, headers: table<string, string>): HPRHttpOverrideResponse?
---@field httpDelete? fun(host: string, path: string, secure: boolean, headers: table<string, string>): HPRHttpOverrideResponse?
---@field stopTracking? fun(): any Intercept/override tracking pause
---@field startTracking? fun(): any Intercept/override tracking resume
---@field getTime_MS? fun(): number? Mock epoch time (ms) returned to extensions only
---@field setUiProperty? fun(name: string, value: any): any Intercept Slint property updates
---@field registerUiCallback? fun(name: string): any Intercept Slint callback registration
---@field limitReached? fun(appName: string): any Custom handler when an app limit is reached
---@field createTray? fun(): any Intercept system tray creation

---@class HPR
---@field authorName? string Extension author name (defaults to random "anon_<14 chars>")
---@field extensionName? string Extension name (defaults to random "ext_<14 chars>")
---@field versionSupport? string[] Supported HPR version strings (leading "v"/"V" is stripped)
---@field useHPRTablePrefix? boolean If false, API functions are also exposed as globals (if changed manually, run `hpr refresh` to update IntelliSense)
---@field useLegacyAPISuffix? boolean If true, appends deprecated "_E" suffix to API names (if changed manually, run `hpr refresh` to update IntelliSense)
---@field overrides HPROverrides Table of override hooks for built-in HPR functions
---@field onAction? fun() Optional callback invoked when the user triggers this extension's action button
HPR = {}

-- ============================================================================
-- Extension Lifecycle Callbacks (define these globally in your extension)
-- ============================================================================

---Called once when the extension starts.
---Return an integer (milliseconds) to set the `onTick` sleep interval (default: 1000).
---@return integer? sleepIntervalMs
function init() end

---Called repeatedly on the extension thread after pending events are dispatched.
---@param deltaMs number Elapsed milliseconds since the previous tick
function onTick(deltaMs) end

---Called once when the extension is unloaded or HPR shuts down.
function onExit() end

---Called on a detached thread when the user triggers this extension's action button.
---HPR looks up global `onAction` first, then `HPR.onAction`.
function onAction() end

-- ============================================================================
-- 1. Configuration, Compatibility & Paths
-- ============================================================================

---Enables or disables the deprecated `_E` suffix on all API function names.
---Immediately re-registers all functions. If you change this manually, run `hpr refresh` to update IntelliSense.
---@param value boolean
function HPR.setLegacyAPISuffix(value) end

---Controls whether API functions live strictly under `HPR.*` or are also mirrored as globals.
---When `false`, functions are mirrored globally. Immediately re-registers all functions.
---If you change this manually, run `hpr refresh` to update IntelliSense.
---@param value boolean
function HPR.setUseHPRTablePrefix(value) end

---Sets supported HPR version strings (leading `v`/`V` is stripped) and re-checks compatibility.
---@param versions string[]
function HPR.setVersionSupport(versions) end

---Returns whether this extension is compatible with the running HPR version.
---@return boolean
function HPR.amICompatible() end

---Returns the running HPR version string.
---@return string
function HPR.getHPRVersion() end

---Reads a value from HPR's system configuration by key.
---Returns `""` if the key is not found.
---@param key string
---@return string
function HPR.getSystemConfig(key) end

---Returns the extension's directory relative to HPR's base extensions folder (with trailing slash).
---Returns `""` if the extension path is outside the base directory or at its root.
---@return string
function HPR.getExtensionDir() end

---Alias of `HPR.getExtensionDir()`.
---@return string
function HPR.getExtensionPath() end

---Returns the absolute path of the folder containing this extension `.lua` file (with trailing slash).
---@return string
function HPR.getExtensionAbsoluteDir() end

-- ============================================================================
-- 2. Date & Time
-- ============================================================================

---Returns the current Unix epoch time in milliseconds.
---Overridable via `HPR.overrides.getTime_MS`.
---@return integer
function HPR.getTime_MS() end

---Sleeps for up to `ms` milliseconds in 50ms chunks.
---Exits early if the extension is stopping/unloading.
---@param ms integer
function HPR.sleep(ms) end

---Parses an ISO-8601 timestamp (`YYYY-MM-DDTHH:MM:SS(.fff)`) as **UTC** epoch milliseconds.
---Returns `0` if parsing fails.
---@param str string
---@return integer
function HPR.parseISO8601(str) end

---Formats epoch milliseconds as local date string **`DD-MM-YY`** (e.g. `"20-12-26"`).
---Returns `""` on error.
---@param ms integer
---@return string
function HPR.convertToDate_DDMMYY(ms) end

---Formats epoch milliseconds as local month string **`MM-YY`** (e.g. `"12-26"`).
---Returns `""` on error.
---@param ms integer
---@return string
function HPR.convertToDate_MMYY(ms) end

---Formats epoch milliseconds as local 12-hour clock string **`HH:MM:SS am/pm`** (lowercase).
---Returns `""` on error.
---@param ms integer
---@return string
function HPR.convertToTime_HHMMSS_12(ms) end

---Formats a duration in milliseconds as a human-readable string:
---`"Xh Ym Zs"`, `"Ym Zs"`, or `"Zs"` (`"0s"` on error).
---Note: despite the name, this is NOT colon-separated `HH:MM:SS`.
---@param ms integer
---@return string
function HPR.formatTime_HHMMSS(ms) end

---Parses a **`DD-MM-YY`** date string to local midnight epoch milliseconds.
---Returns `0` if empty or invalid.
---@param dateStr string Date in `DD-MM-YY` format (e.g. `"20-12-26"`)
---@return integer
function HPR.parseDate_DDMMYY(dateStr) end

---Parses an **`MM-YY`** string to the 1st of that month at local midnight in epoch milliseconds.
---Returns `0` if empty or invalid.
---@param dateStr string Date in `MM-YY` format (e.g. `"12-26"`)
---@return integer
function HPR.parseDate_MMYY(dateStr) end

---Strictly validates an 8-character **`DD-MM-YY`** date string (leap-year aware)
---and extracts its **`MM-YY`** portion. Returns `""` if invalid.
---@param dateStr string Date in `DD-MM-YY` format (e.g. `"20-12-26"`)
---@return string
function HPR.extractMMYY_from_DDMMYY(dateStr) end

-- ============================================================================
-- 3. Networking & JSON
-- ============================================================================

---Starts a local HTTP server on `port`.
---The `handler` receives an `HPRHttpRequest` table and may return either a
---`string` body (sent with HTTP 200) or an `HPRHttpResponse` table.
---@param port integer
---@param handler fun(req: HPRHttpRequest): HPRHttpResponse | string
---@return boolean started
function HPR.startServer(port, handler) end

---Performs an HTTP/HTTPS GET request.
---Returns **two values**: `(responseBody, statusCode)`.
---@param host string Hostname (e.g. `"api.example.com"`)
---@param path string Request path (e.g. `"/v1/items"`)
---@param secure? boolean Use HTTPS (default: `true`)
---@param headers? table<string, string> Optional HTTP headers
---@return string body
---@return integer statusCode
function HPR.httpGet(host, path, secure, headers) end

---Performs an HTTP/HTTPS POST request.
---Returns **two values**: `(responseBody, statusCode)`.
---@param host string Hostname
---@param path string Request path
---@param body string Request body
---@param secure? boolean Use HTTPS (default: `true`)
---@param headers? table<string, string> Optional HTTP headers
---@return string body
---@return integer statusCode
function HPR.httpPost(host, path, body, secure, headers) end

---Performs an HTTP/HTTPS PUT request.
---Returns **two values**: `(responseBody, statusCode)`.
---@param host string Hostname
---@param path string Request path
---@param body string Request body
---@param secure? boolean Use HTTPS (default: `true`)
---@param headers? table<string, string> Optional HTTP headers
---@return string body
---@return integer statusCode
function HPR.httpPut(host, path, body, secure, headers) end

---Performs an HTTP/HTTPS DELETE request.
---Returns **two values**: `(responseBody, statusCode)`.
---@param host string Hostname
---@param path string Request path
---@param secure? boolean Use HTTPS (default: `true`)
---@param headers? table<string, string> Optional HTTP headers
---@return string body
---@return integer statusCode
function HPR.httpDelete(host, path, secure, headers) end

---Parses a JSON string into Lua values, or extracts a value at an optional `fieldPath`.
---@param jsonStr string
---@param fieldPath? string
---@return any
function HPR.parseJSON(jsonStr, fieldPath) end

---Serializes a Lua table or value into a JSON string.
---@param luaTable any
---@return string
function HPR.toJSON(luaTable) end

-- ============================================================================
-- 4. Tracking, Windows & Backends
-- ============================================================================

---Returns the current active window application/class name.
---@return string
function HPR.getCurrentWindow() end

---Returns the current active window title.
---@return string
function HPR.getCurrentTitle() end

---Resumes window activity tracking.
---Overridable via `HPR.overrides.startTracking`.
function HPR.startTracking() end

---Pauses window activity tracking.
---Overridable via `HPR.overrides.stopTracking`.
function HPR.stopTracking() end

---Registers a custom window-tracking backend.
---All callback functions are invoked while holding this extension's `luaMutex`.
---@param name string Unique backend name
---@param matchesEnvironment fun(env: string): boolean Returns true if this backend applies to `env`
---@param initialize fun() Called once when the backend is activated
---@param getCurrentWindow fun(): string Returns active app/class name
---@param getCurrentTitle fun(): string Returns active window title
---@param getCurrentPid fun(): string Returns active window PID as a string
function HPR.registerBackend(name, matchesEnvironment, initialize, getCurrentWindow, getCurrentTitle, getCurrentPid) end

---Returns the operating system name: `"Windows"`, `"Apple"`, or `"Linux"`.
---@return string
function HPR.getOsName() end

---Returns the desktop environment name (`$XDG_CURRENT_DESKTOP` on Linux, `""` on Windows).
---@return string
function HPR.getEnvironmentName() end

---Returns the last known PID string for the given raw app name (`""` if unknown).
---@param rawName string
---@return string
function HPR.getPid(rawName) end

-- ============================================================================
-- 5. Aliases, Limits & Goals
-- ============================================================================

---Returns the configured app alias for `command`.
---@param command string
---@return string
function HPR.getAlias(command) end

---Returns the configured tab alias for `command`.
---@param command string
---@return string
function HPR.getAlias_Tab(command) end

---Returns the configured project alias for `command`.
---@param command string
---@return string
function HPR.getAlias_Project(command) end

---Returns the raw app name matching `aliasName`.
---@param aliasName string
---@return string
function HPR.getReverseAlias(aliasName) end

---Returns the raw tab pattern matching `aliasName`.
---@param aliasName string
---@return string
function HPR.getReverseAlias_Tab(aliasName) end

---Returns the raw project pattern matching `aliasName`.
---@param aliasName string
---@return string
function HPR.getReverseAlias_Project(aliasName) end

---Sets a daily usage limit for `name` in **minutes**.
---@param name string App/target name
---@param minutes integer Daily limit in minutes
function HPR.setLimit(name, minutes) end

---Returns the daily usage limit for `name` in **minutes**, or `-1` if no limit is set.
---@param name string App/target name
---@return integer
function HPR.getLimit(name) end

---Sets a daily usage goal for `name` in **minutes**.
---@param name string App/target name
---@param minutes integer Daily goal in minutes
function HPR.setGoal(name, minutes) end

---Returns the daily usage goal for `name` in **minutes**, or `-1` if no goal is set.
---@param name string App/target name
---@return integer
function HPR.getGoal(name) end

-- ============================================================================
-- 6. Database & History
-- ============================================================================

---Queues a write SQL statement (`INSERT`, `UPDATE`, `DELETE`, `CREATE`, etc.) on the active DB.
---Overridable via `HPR.overrides.dbExecute`.
---@param sql string Parameterized SQL statement
---@param params? string[] Optional bound string parameters
function HPR.dbExecute(sql, params) end

---Executes a read SQL query against the active (today's) database.
---@param sql string Parameterized SQL query
---@param params? string[] Optional bound string parameters
---@return HPRDbRow[]
function HPR.dbQuery(sql, params) end

---Returns the filesystem path of the currently loaded historical database.
---@return string
function HPR.getLoadedHistDbPath() end

---Executes a SQL query against the currently loaded historical database.
---Waits up to 5 seconds for an in-flight async history load; returns `{}` if none is loaded.
---Overridable via `HPR.overrides.dbQueryHistorical`.
---@param sql string Parameterized SQL query
---@param params? string[] Optional bound string parameters
---@return HPRDbRow[]
function HPR.dbQueryHistorical(sql, params) end

---Returns the expected SQLite database file path for a **`DD-MM-YY`** date string.
---@param date string Date in `DD-MM-YY` format (e.g. `"20-12-26"`)
---@return string
function HPR.getDbPathForDate(date) end

---Executes a SQL query against a specific SQLite database path.
---@param dbPath string Path to SQLite `.db` file
---@param sql string Parameterized SQL query
---@param params? string[] Optional bound string parameters
---@return HPRDbRow[]
function HPR.dbQueryPath(dbPath, sql, params) end

---Queries the past `days` daily databases in parallel.
---Times out after **7500ms** and returns `{}` on timeout.
---@param days integer Number of days back (including today)
---@param mode string Query mode
---@param sql string Parameterized SQL query
---@param params? string[] Optional bound string parameters
---@return HPRDbRow[]
function HPR.dbQueryNumber(days, mode, sql, params) end

---Queries daily databases across the **`DD-MM-YY`** date range in parallel.
---Times out after **7500ms** and returns `{}` on timeout.
---@param dateFrom string Start date in `DD-MM-YY` format
---@param dateTo string End date in `DD-MM-YY` format
---@param mode string Query mode
---@param sql string Parameterized SQL query
---@param params? string[] Optional bound string parameters
---@return HPRDbRow[]
function HPR.dbQueryRange(dateFrom, dateTo, mode, sql, params) end

-- ============================================================================
-- 7. UI, Notifications & Themes
-- ============================================================================

---Sets a Slint UI image property from raw RGBA8 pixel bytes.
---Currently only handles `propertyName == "miscImage_S"`.
---Does nothing if `#rgbaBytes < width * height * 4`.
---@param propertyName string
---@param width integer
---@param height integer
---@param rgbaBytes string Binary string of RGBA8 pixels
function HPR.setUiImage(propertyName, width, height, rgbaBytes) end

---Sets a Slint UI property on the main event loop thread.
---Overridable via `HPR.overrides.setUiProperty`.
---@param name string
---@param value any
function HPR.setUiProperty(name, value) end

---Registers a Slint UI callback invoked under this extension's `luaMutex`.
---Overridable via `HPR.overrides.registerUiCallback`.
---@param name string
---@param luaCallback fun(...: any)
function HPR.registerUiCallback(name, luaCallback) end

---Shows the main HPR window.
function HPR.showUi() end

---Hides the main HPR window.
function HPR.hideUi() end

---Quits the HPR UI.
function HPR.quitUi() end

---Displays a modal two-button popup in the HPR UI.
---`callback` receives `0` for the left button or `1` for the right button.
---@param text string Popup message text
---@param leftText string Left button label
---@param rightText string Right button label
---@param luaCallback fun(button: integer) Callback invoked with clicked button index
function HPR.showUiPopup(text, leftText, rightText, luaCallback) end

---Logs and displays an operating system notification.
---@param title string
---@param message string
function HPR.showNotification(title, message) end

---Applies a theme by name (or `"Default"`/`"default"` to reset), reloads the Slint UI,
---and saves `"custom-theme"` in HPR config.
---@param themeName string
function HPR.applyTheme(themeName) end

---Returns an array of available theme names.
---@return string[]
function HPR.getThemeNames() end

---Returns the currently active theme name.
---@return string
function HPR.getCurrentThemeName() end

-- ============================================================================
-- 8. Events
-- ============================================================================

---Subscribes to a built-in HPR event or a custom signal name.
---Callbacks are queued and invoked on the extension's own thread right before `onTick`.
---@param eventName HPREventName
---@param callback fun(data: HPREventPayload)
---@return integer connectionId Use with `HPR.disconnect`
function HPR.connect(eventName, callback) end

---Unsubscribes from an event using the connection ID returned by `HPR.connect`.
---Note: currently `LOAD_DATABASE_NUMBER` is not mapped in HPR's C++ `disconnect`.
---@param eventName HPREventName
---@param id integer
function HPR.disconnect(eventName, id) end

---Emits a built-in HPR event or custom signal with optional payload data.
---Note: currently `LOAD_DATABASE_NUMBER` is not mapped in HPR's C++ `emit`.
---@param eventName HPREventName
---@param data? any
function HPR.emit(eventName, data) end

-- ============================================================================
-- 9. Sandboxed CSV Storage (secured within HPR's extensions directory)
-- ============================================================================

---Reads a key-value CSV file inside HPR's extensions directory.
---When `key` is provided: returns `""` if missing/no columns, a scalar (`boolean`/`number`/`string`)
---for 1 column, or an array table for 2+ columns.
---When `key` is omitted: returns a `{ [key] = value }` table for the whole file.
---@param userPath string Relative path inside the extensions directory
---@param key? HPRCsvScalar Optional key to look up
---@return HPRCsvValue | table<string, HPRCsvValue>
function HPR.readCsv(userPath, key) end

---Upserts a row in a CSV file inside HPR's extensions directory (creates parent dirs).
---@param userPath string Relative path inside the extensions directory
---@param key HPRCsvScalar Row key
---@param firstValue HPRCsvScalar First column value
---@param ... HPRCsvScalar Additional column values
---@return boolean success
function HPR.writeCsv(userPath, key, firstValue, ...) end

---Deletes a CSV file inside HPR's extensions directory.
---Returns `false` if the path is invalid or the file does not exist.
---@param userPath string Relative path inside the extensions directory
---@return boolean deleted
function HPR.deleteCsv(userPath) end

-- ============================================================================
-- 10. Insights, Live Logs & Productivity
-- ============================================================================

---Recomputes pattern analyzer insights under lock.
function HPR.generateInsights() end

---Returns the formatted most-used app insight string.
---@return string
function HPR.getMostUsed() end

---Returns the formatted total tracked time insight string.
---@return string
function HPR.getTotalTrackedTime() end

---Returns the formatted app switch count insight string.
---@return string
function HPR.getSwitchCount() end

---Returns the formatted most-switched-from app insight string.
---@return string
function HPR.getMostSwitchedFrom() end

---Returns the formatted most-switched-to app insight string.
---@return string
function HPR.getMostSwitchedTo() end

---Returns the formatted longest focused session insight string.
---@return string
function HPR.getMostFocusedSession() end

---Returns the formatted most productive hour insight string.
---@return string
function HPR.getMostProductiveHour() end

---Returns the formatted escape pattern insight string.
---@return string
function HPR.getEscapePattern() end

---Returns the formatted return rate insight string.
---@return string
function HPR.getReturnRate() end

---Returns the formatted average focus session insight string.
---@return string
function HPR.getAvgFocusSession() end

---Returns the formatted most distracted day insight string.
---@return string
function HPR.getMostDistractedDay() end

---Returns the formatted productive days this week insight string.
---@return string
function HPR.getProductiveDaysThisWeek() end

---Returns the formatted screen time vs average insight string.
---@return string
function HPR.getScreenTimeVsAverage() end

---Returns the formatted focus dip hour insight string.
---@return string
function HPR.getFocusDipHour() end

---Returns the formatted deep-work-before-noon insight string.
---@return string
function HPR.getDeepWorkRelativeNoon_Random() end

---Returns the formatted weekend vs weekday comparison insight string.
---@return string
function HPR.getWeekendVsWeekday() end

---Returns today's live tracked time map: `{ [appName] = milliseconds }`.
---@return table<string, integer>
function HPR.getLiveTimeLogPerApp() end

---Returns today's live tracked time map: `{ [tabName] = milliseconds }`.
---@return table<string, integer>
function HPR.getLiveTimeLogPerTab() end

---Returns today's live tracked time map: `{ [projectName] = milliseconds }`.
---@return table<string, integer>
function HPR.getLiveTimeLogPerProject() end

---Calculates and returns productivity scores as an integer array.
---@param todayOnly boolean
---@param forceRecalculation boolean
---@return integer[]
function HPR.getProductivityScores(todayOnly, forceRecalculation) end

---Calculates and returns hourly productivity scores as an integer array.
---@param today boolean
---@param forceRecalculation boolean
---@return integer[]
function HPR.getProductivityScores_Hourly(today, forceRecalculation) end

-- ============================================================================
-- 11. System & Extension Management
-- ============================================================================

---Writes `"[<name>] <msg>"` to HPR's log file.
---@param name string Tag/prefix (usually your extension name)
---@param msg string Log message
function HPR.log(name, msg) end

---Runs a shell command and returns its stdout output.
---@param command string
---@return string
function HPR.runSystemCommand(command) end

---Force-kills the given process ID (`kill -9` on Linux, `taskkill /F /PID` on Windows).
---@param pid string
function HPR.killPid(pid) end

---Logs an optional message and **immediately terminates the HPR process with exit code 0**.
---@param message? string
function HPR.crash(message) end

---Returns an array of currently loaded extensions.
---@return HPRLoadedExtension[]
function HPR.getLoadedExtensions() end

---Unloads the specified extension.
---@param authorName string
---@param extensionName string
function HPR.unloadExtension(authorName, extensionName) end

---Reloads this extension.
function HPR.reloadMyself() end

---Reloads the specified extension.
---@param authorName string
---@param extensionName string
function HPR.reloadExtension(authorName, extensionName) end

---Refreshes HPR's extension list.
function HPR.refreshExtensions() end
