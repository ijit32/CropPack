# CropPack

Crop several regions of one image and stack them into a single, gap-free image — aligned left or right. CropPack uses a tabbed, single-window interface, so several images can be open at once.

---

## Features

CropPack is fully implemented (Milestones 1 through 6 completed):

- [x] GTK3 application shell with a native window and header bar
- [x] Tabbed MDI in a single window — one tab per document, never a second top-level window
- [x] **New Project** (`Ctrl + N`) for a blank tab to open an image into or drop files onto
- [x] Open images via dialog, command-line arguments, or drag-and-drop (into a new tab)
- [x] Per-tab state: document, crop boxes, undo/redo history, alignment toggle, and zoom
- [x] Tab management: close (`Ctrl + W`), next (`Ctrl + Tab`), previous (`Ctrl + Shift + Tab`), discard confirmation for unsaved tabs
- [x] Zoom and pan canvas with smooth scrolling and fit-to-window (`Ctrl + 0`)
- [x] Draw multiple rectangular crop boxes with edge snapping and sizing handles
- [x] Resize, move, delete, and keyboard-nudge crop boxes (1px / 10px)
- [x] Vertical compositor with Left / Right alignment toggle
- [x] Transparent (PNG) or solid white (JPEG) padding for narrower crops
- [x] Live output preview pane updating in real-time
- [x] Crop list sidebar with quick selection and deletion
- [x] Snapshot-based Undo (`Ctrl + Z`) and Redo (`Ctrl + Shift + Z`)
- [x] Save the active project (`Ctrl + S`) or export the packed result (`Ctrl + E`) to PNG or JPEG with automatic naming defaults
- [x] Complete freedesktop integration (desktop entry, SVG icon, AppStream metainfo)

For a complete guide on how to use all features, please refer to the [User Manual](MANUAL.md).

---

## Requirements

Tested target is Ubuntu 24.04. Install the toolchain and development headers:

```sh
sudo apt install valac libgtk-3-dev libgdk-pixbuf-2.0-dev meson ninja-build
```

- Vala compiler `valac` >= 0.56
- GTK 3 development files (`libgtk-3-dev`, GTK >= 3.24)
- GdkPixbuf development files (`libgdk-pixbuf-2.0-dev`, >= 2.40)
- Meson >= 0.59 and Ninja

---

## Build & Run

From the repository root:

```sh
meson setup build
meson compile -C build
./build/src/croppack
```

To install system-wide (binary, desktop entry, AppStream metadata, and icon):

```sh
sudo meson install -C build
```

After installing, CropPack appears in the application grid and can open images from the file manager. To remove it again, run `sudo ninja -C build uninstall`.

---

## Usage

1. Launch `croppack` directly or pass one or more images:
   `./build/src/croppack tests/test-images/landscape.png`.
   Each image opens in its own tab inside the single window.
2. Click and drag on the canvas to create multiple crop boxes.
3. Use the right sidebar to preview the packed output and toggle left/right alignment.
4. Work on more images at once with **New Project** (`Ctrl + N`) or `Ctrl + O`; switch with
   `Ctrl + Tab` / `Ctrl + Shift + Tab` and close with `Ctrl + W`.
5. Save the active project via `Ctrl + S`, then export the packed image via `Ctrl + E`.

---

## Project layout

```
.
├── meson.build                  # top-level project, deps, install rules
├── MANUAL.md                    # detailed user manual
├── data/
│   ├── io.github.croppack.CropPack.desktop       # desktop entry
│   ├── io.github.croppack.CropPack.appdata.xml   # AppStream metainfo
│   └── icons/hicolor/scalable/apps/
│       └── io.github.croppack.CropPack.svg       # scalable app icon
├── tests/
│   └── test-images/             # sample PNG/JPEG test images
└── src/
    ├── meson.build              # executable target and GResource compilation
    ├── main.vala                # entry point, starts the application
    ├── Application.vala         # Gtk.Application, handles file open
    ├── MainWindow.vala          # application window, header bar, notebook tabs, file loading
    ├── DocumentView.vala        # per-tab workspace: canvas, preview, box list, undo, alignment
    ├── ImageDocument.vala       # pixbuf + path + format + boxes
    ├── CropBox.vala             # crop region model (x, y, w, h)
    ├── CropCanvas.vala          # interactive drawing area with zoom/pan/boxes
    ├── PreviewPane.vala         # live output preview panel
    ├── BoxListPane.vala         # crop box sidebar list
    ├── Compositor.vala          # stack rasteriser & layout engine
    ├── UndoStack.vala           # snapshot undo/redo history
    └── resources/               # CSS stylesheet and UI templates
```

---

## License

Distributed under the **GPL-3.0-or-later** license. See source headers for details.
