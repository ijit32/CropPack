# CropPack User Manual

CropPack is a specialized utility designed to extract multiple regions from a single image and "pack" them into a single, gapless vertical stack. It is ideal for creating sprite sheets, assembling product details, or organizing photo fragments into a clean composition.

---

## 1. Getting Started

### Opening an Image
There are three ways to open an image in CropPack:
1.  **Toolbar**: Click the **Open** folder icon in the top-left.
2.  **Keyboard**: Press `Ctrl + O`.
3.  **Drag & Drop**: Drag an image file from your file manager directly into the CropPack window.

**Supported Formats**: PNG, JPEG, WebP, and any format supported by your system's `GdkPixbuf` library.

---

## 2. Navigating the Canvas

The main area shows your source image. Use these controls to move around:

*   **Zooming**: 
    *   Use the **Mouse Scroll Wheel** to zoom in and out. The zoom will center on your mouse pointer.
    *   Use the `+` and `-` buttons in the header bar.
    *   Press `Ctrl + Plus` or `Ctrl + Minus` on your keyboard.
*   **Panning (Moving the View)**:
    *   Hold the **Middle Mouse Button** and drag.
    *   Hold the **Spacebar** and drag with the **Left Mouse Button**.
*   **Reset View**:
    *   Press `Ctrl + 0` or click the **Fit** icon in the header bar to fit the entire image in the window.
    *   Press `Ctrl + 1` to view the image at 100% scale (actual pixels).

---

## 3. Working with Crop Boxes

Crop boxes are the regions you want to extract.

### Creating a Box
Simply **Click and Drag** on any empty area of the image to draw a new crop box.

### Selecting and Moving
*   **Select**: Click inside a box to select it. The selected box will show 8 white resize handles.
*   **Move**: Drag the center of a selected box to reposition it.
*   **Nudge**: Use the **Arrow Keys** to move a selected box by exactly 1 pixel. Hold **Shift** to move it by 10 pixels.

### Resizing
*   Drag any of the **8 handles** on the corners or edges to resize the box.
*   **Edge Snapping**: Boxes will automatically "snap" to the edges of the image and the edges of other boxes when you get close, helping you align them perfectly.

### Deleting
*   Select a box and press the **Delete** or **Backspace** key.
*   Alternatively, click the **Trash** icon next to the box in the sidebar list.

---

## 4. The Sidebar

The right-hand panel gives you a real-time look at your output.

### Output Preview
The top section shows the **Live Preview**. This is exactly how your final image will look. It updates instantly as you move or resize boxes.

### Alignment Toggle
Above the preview, you can choose the horizontal alignment:
*   **Left Align (Default)**: All crops are pushed to the left edge.
*   **Right Align**: All crops are pushed to the right edge.

*Note: If some crops are narrower than others, the empty space will be filled with transparency (for PNG) or white (for JPEG).*

### Box List
The bottom section lists every crop box you've created. Clicking a row in the list will select that box on the canvas.

---

## 5. Saving, Exporting, and Projects

CropPack distinguishes between saving your editing project and exporting the final composite image:

*   **Save Project (`Ctrl + S`)**: Saves your project layout (source image path and crop boxes with their exact order) to a `.crop` project file. You can reopen this file later to continue editing.
*   **Open Project (`Ctrl + Shift + O`)**: Loads an existing `.crop` project file.
*   **Export Image (`Ctrl + E`)**: Rasterises and saves your crop stack as a final PNG or JPEG image.

**Padding Behavior**:
*   **PNG**: Any padding added for alignment will be perfectly transparent.
*   **JPEG**: Since JPEG does not support transparency, padding will be filled with solid white.

---

## 6. Keyboard Shortcut Reference

| Action | Shortcut |
| :--- | :--- |
| **Open Image** | `Ctrl + O` |
| **Open Project** | `Ctrl + Shift + O` |
| **Save Project** | `Ctrl + S` |
| **Export Image** | `Ctrl + E` |
| **Undo** | `Ctrl + Z` |
| **Redo** | `Ctrl + Shift + Z` |
| **Zoom In** | `Ctrl + Plus` or `Scroll Up` |
| **Zoom Out** | `Ctrl + Minus` or `Scroll Down` |
| **Fit to Window** | `Ctrl + 0` |
| **Actual Size (100%)** | `Ctrl + 1` |
| **Nudge Box (1px)** | `Arrow Keys` |
| **Nudge Box (10px)** | `Shift + Arrow Keys` |
| **Delete Selected Box** | `Delete` or `Backspace` |
| **Cancel Drag / Deselect** | `Escape` |
| **Keyboard Shortcuts Help** | `F1` |
| **Quit** | `Ctrl + Q` |
