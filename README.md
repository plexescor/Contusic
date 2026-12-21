# Contusic

*Contextual Music* — plays music based on which app you're currently using.

Hardcodes a coding playlist and plays it through `mpv` (via `yt-dlp`) whenever your active window is VS Code. Stops after you've been away from VS Code for long enough.

## Requirements

- `mpv` installed and on PATH
- `yt-dlp` installed and on PATH (mpv shells out to it for YouTube resolution)
- Unmodified `aliases.csv`

## How it works

- Polls the current window every tick (via `HPR.getCurrentWindow()` / `HPR.getAlias()`).
- If the active window is VS Code and nothing's playing, kicks off `playCodingSongs()` — launches a single backgrounded `mpv --shuffle` instance with the whole `CodingSongs` playlist.
- If you leave VS Code, starts a buffer timer (`BUFFER_TIME`, default 30s, configurable). If you come back before it expires, playback keeps going. If not, kills mpv.
- `onAction()` (triggered via the extension's action hotkey/button) pops a yes/no dialog to manually stop or resume music.

## Known limitations

- `CodingSongs` is a hardcoded personal playlist. Swap the URLs in the Lua file for your own if you want different music.
- Playlist order with `--shuffle` is mpv's own internal shuffle — no custom shuffle/weighting logic.
- Only has one context rule right now: VS Code → coding playlist. Everything else = silence.
- `killMPV()` uses `pkill -x mpv`, which kills **all** mpv processes system-wide, not just ones Contusic started. If you're playing something else in mpv manually, this will kill that too.
- No volume control, no skip-track, no pause/resume — it's binary play/kill only.
- No persistent playback across HPR restarts — a crash/dev-reload leaves orphaned mpv processes that only die via `onExit` or next manual kill.

## TODOs

- [ ] Per-project music support (different playlists per workspace/folder, not just per-app)
- [ ] Per-app playlists beyond just VS Code (e.g. different music for a terminal, a game, Blender, etc.)
- [ ] Config file support — load `CodingSongs` from user config instead of hardcoding in the Lua source
- [ ] Track-skip / pause-resume via mpv's IPC socket (`--input-ipc-server`) instead of blind kill-and-restart
- [ ] Proper playlist position memory — resume where you left off instead of restarting shuffle from scratch
- [ ] Volume control / fade-in-fade-out instead of hard kill
- [ ] Scope `killMPV()` to only PIDs spawned by Contusic (track PID at launch) instead of `pkill -x mpv` nuking all mpv instances
- [ ] Optional: cache resolved stream URLs briefly to reduce yt-dlp resolution lag on track start
- [ ] Optional: local file support (not just YouTube URLs) for offline playback
- [ ] Optional: "focus mode" toggle — silence during meetings/calls regardless of active window
- [ ] UI for editing playlist without touching the Lua file directly

## Config

`constusic.csv` in Extension directory with configurable timeout
None yet for playlist — playlist is hardcoded in `Contusic.lua` under `CodingSongs`. Edit directly to change songs.
