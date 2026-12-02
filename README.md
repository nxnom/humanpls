<p align="center">
  <img src="design/logo/humanpls-app-icon.png" alt="humanpls logo" width="150">
</p>

<h1 align="center">humanpls</h1>

<p align="center">
  <em>Human, please.</em><br>
  A native macOS popup that lets your AI agent ask you to pick between options, or just show you files.
</p>

<p align="center">
  macOS 14+ &nbsp;·&nbsp; Swift, no dependencies &nbsp;·&nbsp; one app, one command &nbsp;·&nbsp; MIT
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="humanpls: a popup with four questions for a website launch: hero photo, headline, intro voice and teaser clip" width="900">
</p>

## Why

Agents are good at making things and bad at asking which one you want.

- They give you **paths**, and you open every file yourself.
- They give you **one image with twelve logos**, and you cannot pick one of them.
- They ask in the chat, and you type "the third one, but bluer".

humanpls fixes this. The agent runs one command, a popup opens with the options, you click, and your answer goes straight back into the chat. No browser, no lost focus, no copying paths.

```
humanpls pick --id narrator --title "Narrator voice" --question "Which take fits?" a.wav::calm "*b.wav::older, raspy" c.wav
humanpls pick --id ep02 --title "Episode 2" --section Name text:Aung text:Maung --section Plates --multi a.png b.png c.png
humanpls pick --id logo --title "Logo" --slice auto logo-sheet.png     # one image with many logos: pick a cell
humanpls show --title "First cut" gen/ clip.mp4 notes.md   # just look at things (--title is required)
humanpls reopen                                         # open the last popup again
```

## What it looks like

The picture above is one popup with **four questions** for a website launch. The sidebar lists the questions (a check when answered) and keeps **your picks** with thumbnails. Every option is a card you can click: photos, headlines, audio with a waveform, video.

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/compare.png" alt="Two versions of a photo side by side with synced zoom"><br>
      <b>Compare.</b> Two versions of an image side by side with the same zoom and position, or flip between them with <code>F</code>.
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/rich-cards.png" alt="Two code options and a markdown note"><br>
      <b>Any content.</b> Code and markdown with colors, audio, video, images, PDF, text. Any other file gets a Quick Look card.
    </td>
  </tr>
</table>

## What it does

- **pick**: one popup for one or several questions. A **sidebar** shows the title, the questions (with a check when answered) and **your picks** so far, with thumbnails and a remove button. Each option is a card: text, audio (waveform), image (zoom), video, markdown and code (with syntax colors), HTML, PDF, and any other file (Quick Look thumbnail, Open, Reveal). Pick one or several, a note per question, a Recommended badge that starts picked, select all. **None of these: make new options** is built into every question, so the agent must not add its own "none" or "try again" option (the command tells it when it does).
- **Required questions**: every question needs an answer. If you press Send or Copy while a question has no pick (for example the agent recommended nothing), the popup does not close: it jumps to that question and marks it in red. Pick an option or "None of these". The agent can pass `--optional` when no pick is a valid answer.
- **Attach files**: every note field, the feedback field and the message field in `show` take files. Click the paperclip, drop files on the field, or press `⌘V` with a copied file or a screenshot. Good for "use this kind of style". The paths come back in the answer as `attached: ...`.
- **Image sheets**: `--slice auto` cuts one image (a logo grid, a contact sheet) into cells that you pick like separate options. The grid is found from the empty space between the marks. If it is wrong, use `--slice 4x3` (columns x rows) or the Grid steppers on the card. Each cell is trimmed to its content, so a logo is not a small mark in a big white cell. The picked cells are cut out at full resolution into `~/Library/Application Support/humanpls/crops/` and their paths go into the answer. The sheet itself is never copied or changed.
- **show**: a viewer with a file list. Images: pinch zoom, pen, rectangle, arrow, text, colors, undo; Info panel with the prompt and seed stored in PNG files; A/B compare (side by side with synced zoom, or flip with `F`). Video: J K L (backward, pause, forward, faster on repeat), frame step, `M` to mark a moment with a note. Audio: waveform, marks.
- **3D models** (`.glb`, `.gltf`, `.fbx`, `.blend`) in `show` and `pick`. `.fbx` and `.blend` are converted to GLB with headless Blender (`$BLENDER`, `/Applications/Blender.app`, or `blender` on PATH): the armature, the skinned meshes (no helper objects like bone shapes) and all Actions, textures packed. The GLB is cached by file hash in `~/Library/Application Support/humanpls/models/`, so a second show is instant. The viewer has a Blender-like layout: a **View** menu (Front `1`, Side `3`, Back `Ctrl+1`, Left `Ctrl+3`, Top `7`, Upper body `4`, Face `5`, Spin) and an **axis gizmo** (click an axis for that view; drag the hand to pan, the magnifier to zoom; Shift+scroll and the **Pan** tool `H` pan too); **4 shading modes** like Blender (Wireframe, Solid, Material, Unlit; `Z` cycles), **X-ray** (`X`, `Alt+Z`), **Overlays** (skeleton `S`, skin weights of one bone, light background); a **tool column** (Navigate, Pan, Note, Paint, Measure); a **timeline** with the Action list (Rest pose first), first/previous/play/next/last, a frame field, speed, and the notes of the Action as ticks and bars. An **image or video next to the models** has its own zoom: scroll or pinch over it zooms it around the mouse, drag pans it, double-click resets (the 3D view does not move). It opens **paused**; switching the Action keeps it playing or paused. A file whose animations move different things (a character and its props, exported one animation per object) gets **All animations together**, chosen at open. The **sidebar** (`I`) has **Notes** (every note: go to, edit, delete) and **Info** (file size and version hash, vertex, face and bone counts, Actions, textures, measurements). **Measure**: click two points for the distance (model units and % of the height); click joints for bone lengths in the rest pose and in this frame. **Notes** (in `show`): the **Note** tool (`N`): click a spot on a model to pin a note there; it follows the body when it moves. The **Paint** tool (`B`): paint an area with a brush (a face, a sleeve; only the visible surface), hold Alt to erase, `[` `]` brush size, Enter (Done) names it; **Repaint** on an area note paints more or erases. **Frame note** (`F`) notes the current frame; **Range note** (`R` at the start frame, `R` again at the end) notes a range (`Walk f10–f25`). `⌘Z` / `⇧⌘Z` undo and redo notes and paint strokes. **Bones** (`K`): the skeleton in the rest pose with draggable joints (drag moves a joint flat to the view; click selects; Shift+click adds a joint under the selected one; Delete removes an added one); moved and added joints go into the answer with their rest position in the file's coordinates (`joint RightHand moved (-7.0, 0.0, 0.0) cm to (…)`, `added joint index_tip under RightIndex2 at (…)`). **Move** (`G`): click a prop (an object that is not skinned: a bag, a strap) to move (`G`) or turn (`R`) it with a gizmo; the offset is in the prop's own axes and kept on every frame of the Action; the answer says `bag_body: move (x, y, z) m, rotate (x, y, z)° in its own axes`. **Pose** (`P`): in an Action, pause on a frame and drag a joint. Drag a **hand or foot** to where it should be: the arm or leg follows (two-bone IK; the bone lengths stay, the elbow or knee keeps bending to the same side); this gives two edits, one per bone, undone together. Drag any **other joint** to turn its bone at the joint above it (drag the elbow: the upper arm turns at the shoulder); **Shift+drag** on a hand or foot turns only one bone. The **Rotate bone** tool (or the Rotate button in the Pose bar): click a joint and turn its bone with a 3-ring gizmo (X red, Y green, Z blue), in its own (Local) or World axes; it turns around that joint, the joint does not move, the parent is not affected, the children and the mesh follow; **Reset bone** removes every correction on that bone in this Action. Turn, Move joint and Rotate are three tool buttons (like Blender's tools) and the same three buttons in the Pose bar. The **Move joint** tool moves a joint itself: it goes exactly where you drag, its parent and every other joint keep their place, and the bones touching it change length and direction (stretch); the mesh follows. Like Turn it is saved for this Action only (this frame with a fade, or the whole clip); the rest skeleton and other Actions do not change. **Smooth** (in the Pose bar) removes shake from your corrections in this Action, only when you click it: the selected bone, else every corrected bone. It smooths only your corrections (the original motion stays exact), only as much as needed to bring the shake back to the original clip's level, and says `already smooth` (and changes nothing) when there is no extra shake; a number next to it sets the strength by hand. It loops for looping Actions. One ⌘Z undoes it. Every pose correction is also saved at once next to the model as **`<model>.pose.json`** (no Send needed): exact numbers per Action, repeated tweaks of the same bone at the same frame merged into one, and for each correction the **before/after** positions of its joints (file coordinates), so a tool can apply it and check the result. The answer gives a short summary instead of every correction, for example `Walk: LeftHand ×11 (f0–f37, up to 60°), LeftArm ×12 ...` and where the file is. Frames are the source's frame numbers (Blender frame N). **This frame** fades the turn in and out over ± frames (default 6); **Whole clip** keeps it on every frame. The answer says `Wave f8±6: mixamorigRightArm turned 55.3° around (x, y, z)` (axis in the file's coordinates). All three are undoable and come back when the popup is reopened. Click a note to go to its frame and edit or delete it. Notes go into the answer, for example `hero.glb: Walk f10 at mixamorig:LeftArm (0.120, 1.050, 0.020) rest (0.150, 1.300, 0.020) "torn here"; Idle f30 "head tilts"`. The first point is the spot in that frame; `rest` is the same spot in the rest pose, the same for every Action (use it to compare notes, or to place things on the model, like eyes). An area note says `area` and adds its `size (x, y, z)` in the rest pose. **Landmarks**: `show --landmarks hero.landmarks.json hero.glb` saves every named point and painted area to that JSON file as a landmark named by its text (a name used again is saved as `name_2`, `name_3`, so nothing is overwritten; every note has a stable id, so a rename replaces its old entry) (`left eye` → `left_eye`, `mouth`, `belt buckle` → `belt_buckle`; nothing is guessed), at once, without Send (a green ⚑ label shows it; deleting the note takes it out again): bone, rest-pose center and size, the vertex numbers of the area, and (`rest_center_gltf`, `rest_points_gltf`) the rest position of the point and of every marked vertex in the file's own coordinates (glTF, Y up; in Blender `(x, -z, y)`), so later tools can find the eyes or the mouth without asking again, also in another export of the same model (the `.blend`, an FBX) by nearest position. The rest positions are the same whatever frame or view you marked in. New names merge into the file; if the model file changed (SHA-256), the old landmarks are dropped, because their vertex numbers would be wrong.
- **3D compare**: `show --compare input.png a.glb b.fbx c.blend` (or `⌘`-click items in the list) puts the models in one grid with one control bar: the same Action, the same time and the same camera for all, a label per panel. Images come first (the image the models were made from); a video plays along on the same clock. `↻ 180°` turns one model that faces the other way.
- URL assets in `--items` JSON and `show` are previewed directly when their URL ends in a known image, video, or audio extension; media is streamed or loaded by the native viewer instead of being downloaded to a project folder. Other URLs remain clickable links.
- **One window**: when several agents ask at the same time, the popups do not pile up. They are tabs of one window, in the order they arrived. A new popup never takes the place of the one you are working on. When you Send, Copy or cancel, that tab closes and the next one shows; the window closes with its last tab. `⌃⇥` and `⇧⌘]` `⇧⌘[` move between tabs. Hover a tab to see the folder of the agent that asked.
- **Send**: the answer is pasted into the terminal that ran the command and Enter is pressed. With tmux it goes to the exact pane, even if you switched apps. Otherwise it goes to the terminal app (needs the Accessibility permission). **Copy answer** (`⇧⌘C`) copies the answer text and closes the popup, like Send but without pasting. `--wait` prints the answer instead, for agents that can wait. If the waiting command gives up first (timeout, killed shell), the popup stays open and a later Send pastes the answer into the chat, so it is never lost. Paths with spaces are put in quotes in the answer.
- **Menu bar icon** with the history. Click a popup to open it again with your picks.
- **The popup** opens on the screen where your mouse is, is visible on every desktop (also over a full-screen terminal), and remembers its size.
- **Keyboard**: `A`-`Z` pick, `0` none of these, `[` `]` change question, `⌘Y` Quick Look (Space is left to the players: it plays and pauses 3D, video and audio), `⌘↩` send, `⇧⌘C` copy the answer, `⌃⇥` next popup. `Esc` never closes a popup (it belongs to the viewers: leave a tool, close a note); close with the window's close button. The letter shortcuts are off while you type in a text field, where `⌘A` `⌘C` `⌘V` `⌘X` `⌘Z` work as usual (the app has a hidden Edit menu for this).

Files are read from the path the agent gave. Nothing is copied. If the agent writes a file again at the same path (renders the video again, deletes it and makes a new one), the popup loads the new file: when it opens, and also while it is open (it looks once a second and waits until the file stops changing). The only new files are annotated images and cut-out cells: they are written to `~/Library/Application Support/humanpls/annotations/` and `.../crops/` and deleted after 14 days.

## Logo

A friendly dome-shaped body with a chunky white `h`, two little eyes and three coral sparks ("psst, human"). It was picked from AI logo sheets with humanpls itself (`pick --slice auto`) and rebuilt as clean vectors.

`scripts/make-logo.py` builds everything from one geometry: `design/logo/humanpls-mark.svg` (color), `humanpls-mark-on-dark.svg`, `humanpls-mark-mono.svg` (one color, no sparks), `humanpls-app-icon.svg/.png` (the black mark on a coral-to-orange sunset gradient; other backgrounds are in `ICON_OPTIONS` in the script, `python3 scripts/make-logo.py --options DIR` renders them all), `AppIcon.icns` (used by `build-app.sh`), and the menu bar icon, which is built into the binary (`Sources/humanpls/Assets.swift`) as a template image so macOS tints it for light and dark menu bars. It needs `rsvg-convert` (`brew install librsvg`).

## Install

**Download** (easiest): get `humanpls-<version>.dmg` from the [Releases](https://github.com/nxnom/humanpls/releases) page, open it, and drag **humanpls** to **Applications**. Open it once. A menu bar icon appears. Click it and choose **Install 'humanpls' command…**: this puts the `humanpls` command on your PATH (it may ask for your password once). The first time macOS may say the app is from an unidentified developer: right click the app, choose **Open**, then **Open** again. This is needed once, because the app is not notarized yet.

**Homebrew** (installs the app and the command in one step):

```
brew tap nxnom/humanpls https://github.com/nxnom/humanpls
brew install --cask humanpls
```

**From source** (needs Xcode, Swift 6, macOS 14+):

```
git clone https://github.com/nxnom/humanpls && cd humanpls
./scripts/install.sh      # builds the app into ~/Applications and links the command into ~/.local/bin
```

Then try: `humanpls pick --id test --title "Test" "text:Yes" "text:No"`. The agent's terminal needs the `humanpls` command on its PATH. In tmux the answer goes to the exact pane; otherwise it goes to the terminal app and macOS asks for the Accessibility permission once.

For developers: `swift build`, `swift test`, `./scripts/e2e.sh`, `./scripts/build-app.sh debug`. To make a release: `scripts/release.sh` (builds the universal app, the DMG and the Homebrew cask; it can sign with a Developer ID, see the script).

## Layout

```
Sources/HumanplsCore   job model, option parsing, answer text, history, marks, annotations, socket. No UI. Unit tested.
Sources/humanpls       the app and the CLI (one binary: no arguments = menu bar app)
Tests/                 unit tests for the core
scripts/               install, build-app, e2e, make-logo, gen-vendor, build-three; blender/to_glb.py (.fbx/.blend to GLB)
design/logo/           the logo: SVG and PNG of the mark, a dark version, the app icon (AppIcon.icns)
vendor/                marked and highlight.js, turned into Sources/humanpls/Vendor.swift by scripts/gen-vendor.py;
                       three.js (one bundle, made by scripts/build-three.sh), turned into Sources/humanpls/ModelAssets.swift
web/model-viewer.html  the 3D viewer page (also in ModelAssets.swift: run scripts/gen-vendor.py after a change)
docs/PROTOCOL.md       the CLI, the socket protocol, the JSON options format and the answer text
```

## Tests

- `swift test`: core logic (option parsing, answers, history, PNG text chunks, marks, annotation undo, image-sheet slicing, socket). 43 tests.
- `./scripts/e2e.sh`: CLI to socket to app to answer, with no window (`HUMANPLS_AUTOANSWER`), including slicing a sheet and exporting a crop. 17 checks. Run it on the built app with `BIN=build/humanpls.app/Contents/MacOS/humanpls ./scripts/e2e.sh`.
- `humanpls snapshot3d OUT.png [--js CODE] FILE...`: opens the 3D viewer for a moment, prints what loaded (counts, Actions) and saves a picture. For checking the viewer and the Blender conversion.
- `humanpls selftest`: draws annotations, exports a PNG and checks pixels, color profile and file locations; cuts a cell out of a sheet; checks the Edit menu shortcuts.

The visual parts (layout, clicks, zoom feel) are checked by hand.

## License

MIT, see `LICENSE`. The app includes marked (MIT) and highlight.js (BSD-3-Clause), see `THIRD_PARTY.md`.
