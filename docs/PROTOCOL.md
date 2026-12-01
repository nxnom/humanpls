# humanpls protocol

## CLI

```
humanpls pick --id ID --title T [--question Q] [--multi] [--recommend KEY]... [--default KEY]... [--no-preselect] [--optional]
              [--items FILE.json] [--slice auto|COLSxROWS] [--section TITLE OPTION...]... [--wait] [--timeout SECONDS] [--dump-job] [OPTION...]
humanpls show --title T [--id ID] [--compare] [--wait] [--dump-job] FILE_OR_FOLDER_OR_URL...
humanpls reopen [ID]      humanpls list      humanpls quit      humanpls install-cli [DIR]      humanpls serve      humanpls selftest
```

`--slice` takes exactly one image (the sheet) and turns its cells into the options. `auto` finds the grid from the empty space
between the marks (small cell numbers are ignored) and fails with a hint if the cells touch. `4x3` means 4 columns by 3 rows.
Every cell is an image option with `crop` (x, y, w, h as fractions, origin top-left), `cellRow` and `cellCol`, pointing into the one sheet.
In JSON a question can have `"slice": "auto"` or `"4x3"` and exactly one item with a `file`.

`show --compare` opens the first two images side by side (it needs at least two images).

An OPTION is `path`, `path::label`, `text:Aung` or `text:Aung::note`. A leading `*` marks it recommended (it starts picked).
Short text (up to 80 characters, one line) is shown as a big chip, longer text as a text card.
Kinds are chosen from the file extension: image, video, audio, markdown, code (language from the extension), html, pdf, text, model (`.glb`, `.gltf`, `.fbx`, `.blend`; the last two are converted to GLB with Blender by the app).
An unknown extension is text if the start of the file is UTF-8 text, else a generic file card.

Every question has a built-in **None of these: make new options** choice (key `0`). The answer then says `none of these: try again`.
Do not add your own "none of the above" or "try again" option: the command prints a note on stderr when an option looks like one.

Every question is **required**: Send and Copy answer do not work until each question has a pick or "None of these".
The questions without an answer are then marked in red. `--optional` (all questions) or `"optional": true` on a question in JSON
turns this off for questions where "no pick" is a valid answer. An answer the person edits by hand in the Answer box is sent as it is.

Exit codes: `0` answered or opened, `2` bad input, `3` popup closed without an answer (`--wait`), `4` timeout (`--wait`), `5` app problem.

If the command that waits ends before the person answers (its `--timeout` runs out, the agent's shell kills it, the terminal closes),
the popup **stays open** and switches to normal mode: **Send** now pastes the answer into the chat of the terminal that started it,
as if `--wait` had not been used. The answer is not lost. Closing the popup without an answer is exit code 3.

Popups that are open at the same time share one window, as tabs in the order they arrived. Send, Copy answer and cancel close
that tab only. Copy answer puts the answer on the clipboard; with `--wait` the command also gets it (status `copied`).

Without `--wait` the command prints `opened: ID (N items)` and returns. The answer is pasted into the terminal that ran the command.
With `--wait` the command prints the answer text and returns; nothing is pasted.

## Options JSON (`--items`)

A list, `{"items": [...]}` or `{"sections": [...]}`.

```json
{"sections": [
  {"id": "name", "title": "Name", "question": "What do we call him?", "multi": false, "recommend": "B",
   "items": [{"text": "Aung"}, {"text": "Maung"}]},
  {"id": "plates", "title": "Plates", "multi": true,
   "items": [{"file": "a.png", "label": "Wide", "recommended": true}, {"markdown": "# Notes"}, {"code": "let x = 1", "language": "swift"}]}
]}
```

Item keys: one of `file`, `text`, `markdown`, `code` (+ `language`), `html`, `url`; and `label`, `note`, `recommended`, `selected`. HTTP(S) URLs ending in a common image, video, or audio extension are previewed as remote media; other URLs are shown as links.
Relative `file` paths are relative to the JSON file. Question keys: `id`, `title`, `question`, `multi`, `recommend`, `default`, `preselect`, `slice`, `optional`.

## Answer text

One question:

```
[narrator-voice] picked: B "older, raspy" (take2.wav)
feedback: a bit slower
```

Several questions:

```
[ep02]
Name: B "Maung"
Voice: none of these: try again | note: all too young
Plates: A "Living room" (a.png); C "Garden" (c.png) | annotated: A "Living room" /path/a-annotated-251115-021000.png
feedback: same house as episode 1
```

The person can attach files to a note, to the feedback, and to the message in `show` (paperclip button, drop, or `⌘V` of a
copied file or image). They are listed as `attached:` with `; ` between paths. A file on disk keeps its path; a pasted image
(a screenshot) is saved in the app folder under `attachments/`. A path with spaces is in quotes.

```
[cover] none of these: try again | note: more like this | attached: /Users/me/Desktop/ref.png
feedback: same colors as the old site
attached: /Users/me/Library/Application Support/humanpls/attachments/attached-251115-021000.png
```

Without feedback text the line is `feedback: attached: PATH`. In `show` the `attached:` line comes after the message.

A picked cell of a sheet names its row and column, and the cut-out file follows (full resolution, in the app folder):

```
[logo] picked: G (sheet.png row 2 col 3) | crops: G /Users/me/Library/Application Support/humanpls/crops/sheet-r2c3-251115-021000.png
```

`show`:

```
[look]
clip.mp4: @0:02.4 "hand glitch"; @0:03.1
hero.glb: Walk f10 at mixamorig:LeftArm (0.120, 1.050, 0.020) rest (0.150, 1.300, 0.020) "torn here"; Idle f30 "head tilts"; Idle f0 area at mixamorig:Head (-0.025, 1.223, 0.216) rest (-0.007, 1.254, 0.215) size (0.107, 0.033, 0.016) "mouth"
face.png: annotated /path/face-annotated-251115-021000.png
landmarks: saved mouth, left_eye to /path/hero.landmarks.json
a message from the person
```

## Socket (for other clients)

Unix socket `~/Library/Application Support/humanpls/humanpls.sock` (`HUMANPLS_SOCKET` overrides, `HUMANPLS_HOME` moves all app data).
One JSON object per line, both ways.

Request: `{"cmd": "pick|show|reopen|list|quit|ping", "job": {...}, "env": {...}, "wait": false, "ref": "id"}`.
Response lines: `{"type": "accepted"}` then, with `wait`, `{"type": "answer", "status": "sent|copied|cancelled", "answer": "..."}`;
`{"type": "jobs", "jobs": [...]}` for `list`; `{"type": "error", "message": "..."}`.
`humanpls pick --dump-job` prints a valid `job`. `env` carries `tmuxPane`, `tmuxSocket`, `tmuxPath`, `bundleId`, `cwd` so the answer reaches the right chat.

## Test mode

`HUMANPLS_AUTOANSWER=send|copy|cancel` on the CLI makes the app answer at once with the default picks and open no window.
