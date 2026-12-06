namespace CropPack {

/**
 * Canvas that displays the source image with zoom/pan and hosts the crop-box
 * editor.
 *
 * The view transform is widget = image * zoom + pan. All box geometry is
 * stored in image pixels; overlay chrome (borders, handles, labels) is drawn
 * in widget space so it keeps a constant size at any zoom level.
 */
public class CropCanvas : Gtk.DrawingArea {

    // ---- Fields ----------------------------------------------------------

    private const double MIN_ZOOM = 0.02;
    private const double MAX_ZOOM = 16.0;
    private const double ZOOM_STEP = 1.25;
    private const int FIT_MARGIN = 32;
    private const int CHECKER_SIZE = 8;
    private const int MIN_VISIBLE_PAN = 40;
    private const int MAX_CACHED_DIM = 12000;

    private const int MIN_BOX_SIZE = 8;
    private const double HANDLE_SIZE = 8.0;
    private const double HANDLE_RADIUS = 8.0;

    private const double ACCENT_R = 0.208;
    private const double ACCENT_G = 0.518;
    private const double ACCENT_B = 0.894;

    private enum DragMode {
        IDLE,
        CREATING,
        MOVING,
        RESIZING
    }

    public ImageDocument? document { get; private set; }

    /** 1.0 == 100%. */
    public double zoom { get; private set; default = 1.0; }

    public signal void zoom_changed ();

    /** Emitted whenever the single selected box changes (or is cleared). */
    public signal void selection_changed (CropBox? box);

    private double _default_aspect = 0.0;

    /** Aspect ratio inherited by newly created boxes. 0.0 means free-form. */
    public double default_aspect {
        get { return _default_aspect; }
        set { _default_aspect = value > 0.0 ? value : 0.0; }
    }

    private CropBox? selected_box;

    private double pan_x = 0.0;
    private double pan_y = 0.0;

    /** True once the image has been fitted at least once at a real size. */
    private bool ever_fitted = false;

    private bool space_down = false;
    private bool panning = false;
    private double drag_last_x = 0.0;
    private double drag_last_y = 0.0;

    private Gdk.Cursor? grabbing_cursor;

    /** Cache key of the cursor currently installed on the window. */
    private string last_cursor_key = "";

    private ulong boxes_handler_id = 0;

    private DragMode drag_mode = DragMode.IDLE;
    private int active_handle = -1;
    private CropBox? drag_box;
    private CropBox? drag_start;
    private double drag_anchor_x = 0.0;
    private double drag_anchor_y = 0.0;
    private double drag_start_ix = 0.0;
    private double drag_start_iy = 0.0;
    private bool drag_dirty = false;

    private Gdk.Pixbuf? scaled_cache;
    private double scaled_cache_zoom = -1.0;

    // ---- Construction ----------------------------------------------------

    public CropCanvas () {
        set_can_focus (true);
        add_events (Gdk.EventMask.BUTTON_PRESS_MASK
                  | Gdk.EventMask.BUTTON_RELEASE_MASK
                  | Gdk.EventMask.POINTER_MOTION_MASK
                  | Gdk.EventMask.SCROLL_MASK
                  | Gdk.EventMask.SMOOTH_SCROLL_MASK
                  | Gdk.EventMask.KEY_PRESS_MASK
                  | Gdk.EventMask.KEY_RELEASE_MASK);

        draw.connect (on_draw);
        button_press_event.connect (on_button_press);
        button_release_event.connect (on_button_release);
        motion_notify_event.connect (on_motion);
        scroll_event.connect (on_scroll);
        key_press_event.connect (on_key_press);
        key_release_event.connect (on_key_release);
        size_allocate.connect (on_size_allocate);
    }

    // ---- Document --------------------------------------------------------

    public void load_document (ImageDocument? doc) {
        // Drop a transient creation box before detaching from the old doc.
        var old = document;
        var transient = drag_box;
        if (old != null && drag_mode == DragMode.CREATING && transient != null) {
            old.boxes.remove (transient);
        }
        reset_drag_state ();

        if (old != null) {
            if (boxes_handler_id != 0) {
                old.disconnect (boxes_handler_id);
                boxes_handler_id = 0;
            }
            clear_selection_flags (old);
        }
        bool had_selection = selected_box != null;
        selected_box = null;

        document = doc;
        invalidate_scaled_cache ();

        if (doc == null) {
            zoom = 1.0;
            pan_x = 0.0;
            pan_y = 0.0;
            ever_fitted = false;
        } else {
            clear_selection_flags (doc);
            boxes_handler_id = doc.boxes_changed.connect (on_boxes_changed);
            ever_fitted = false;
            apply_fit ();
        }

        zoom_changed ();
        queue_draw ();
        if (had_selection) {
            selection_changed (null);
        }
    }

    public void fit_to_window () {
        var doc = document;
        if (doc == null) {
            return;
        }

        apply_fit ();
        zoom_changed ();
        queue_draw ();
    }

    /** Fits without emitting zoom_changed; callers do that themselves. */
    private void apply_fit () {
        var doc = document;
        if (doc == null) {
            return;
        }

        var width = get_allocated_width ();
        var height = get_allocated_height ();
        if (width <= FIT_MARGIN || height <= FIT_MARGIN) {
            return;
        }

        var pixbuf = doc.pixbuf;
        double img_w = pixbuf.get_width ();
        double img_h = pixbuf.get_height ();
        if (img_w <= 0.0 || img_h <= 0.0) {
            return;
        }

        double available_w = width - FIT_MARGIN;
        double available_h = height - FIT_MARGIN;
        if (available_w < 1.0) {
            available_w = 1.0;
        }
        if (available_h < 1.0) {
            available_h = 1.0;
        }

        zoom = clamp_zoom (double.min (available_w / img_w,
                                       available_h / img_h));
        pan_x = (width - img_w * zoom) / 2.0;
        pan_y = (height - img_h * zoom) / 2.0;
        ever_fitted = true;
        invalidate_scaled_cache ();
    }

    private void on_boxes_changed () {
        queue_draw ();
    }

    // ---- Selection -------------------------------------------------------

    public CropBox? get_selected_box () {
        var doc = document;
        CropBox? found = selected_box;
        if (doc == null || found == null) {
            return null;
        }

        var boxes = doc.boxes;
        int count = (int) boxes.length;
        for (int i = 0; i < count; i++) {
            if (boxes[i] == found) {
                return found;
            }
        }
        return null;
    }

    /** Enforces single selection, repaints and emits selection_changed once. */
    public void select_box (CropBox? box) {
        var doc = document;
        if (box != null && doc != null) {
            bool found = false;
            var boxes = doc.boxes;
            int count = (int) boxes.length;
            for (int i = 0; i < count; i++) {
                if (boxes[i] == box) {
                    found = true;
                    break;
                }
            }
            if (!found) {
                box = null;
            }
        } else if (box != null) {
            box = null;
        }

        bool already_selected = box != null && box.selected;
        if (selected_box == box && (box == null || already_selected)) {
            if (doc != null) {
                clear_selection_flags (doc);
                if (box != null) {
                    box.selected = true;
                }
            }
            queue_draw ();
            return;
        }

        if (doc != null) {
            clear_selection_flags (doc);
        }
        selected_box = box;
        if (box != null) {
            box.selected = true;
        }

        queue_draw ();
        selection_changed (box);
    }

    private void clear_selection_flags (ImageDocument doc) {
        var boxes = doc.boxes;
        int count = (int) boxes.length;
        for (int i = 0; i < count; i++) {
            boxes[i].selected = false;
        }
    }

    // ---- Zoom ------------------------------------------------------------

    private double clamp_zoom (double value) {
        return double.min (double.max (value, MIN_ZOOM), MAX_ZOOM);
    }

    public void zoom_in () {
        zoom_at (get_allocated_width () / 2.0,
                 get_allocated_height () / 2.0,
                 ZOOM_STEP);
    }

    public void zoom_out () {
        zoom_at (get_allocated_width () / 2.0,
                 get_allocated_height () / 2.0,
                 1.0 / ZOOM_STEP);
    }

    /** Back to 100%, centred in the widget. */
    public void zoom_reset () {
        zoom = 1.0;
        invalidate_scaled_cache ();

        var doc = document;
        if (doc != null) {
            center_image ();
        } else {
            pan_x = 0.0;
            pan_y = 0.0;
        }

        zoom_changed ();
        queue_draw ();
    }

    public int zoom_percent () {
        return (int) (zoom * 100.0 + 0.5);
    }

    /** Zooms around a widget-space anchor so that point stays put. */
    private void zoom_at (double anchor_x, double anchor_y, double factor) {
        if (document == null) {
            return;
        }

        var new_zoom = clamp_zoom (zoom * factor);
        if (new_zoom == zoom) {
            return;
        }

        double ix, iy;
        widget_to_image (anchor_x, anchor_y, out ix, out iy);

        zoom = new_zoom;
        pan_x = anchor_x - ix * zoom;
        pan_y = anchor_y - iy * zoom;

        invalidate_scaled_cache ();
        clamp_pan ();
        queue_draw ();
        zoom_changed ();
    }

    private void center_image () {
        var doc = document;
        if (doc == null) {
            return;
        }

        var pixbuf = doc.pixbuf;
        pan_x = (get_allocated_width () - pixbuf.get_width () * zoom) / 2.0;
        pan_y = (get_allocated_height () - pixbuf.get_height () * zoom) / 2.0;
    }

    // ---- Pan -------------------------------------------------------------

    private void begin_pan (double x, double y) {
        panning = true;
        drag_last_x = x;
        drag_last_y = y;

        grab_focus ();

        if (grabbing_cursor == null) {
            grabbing_cursor = make_pan_cursor ();
        }
        set_cursor (grabbing_cursor);
    }

    private void end_pan () {
        panning = false;
        set_cursor (null);
    }

    private Gdk.Cursor? make_pan_cursor () {
        var display = Gdk.Display.get_default ();
        if (display == null) {
            return null;
        }

        var cursor = new Gdk.Cursor.from_name (display, "grabbing");
        if (cursor != null) {
            return cursor;
        }
        return new Gdk.Cursor.for_display (display, Gdk.CursorType.FLEUR);
    }

    private void set_cursor (Gdk.Cursor? cursor) {
        // Any direct cursor change invalidates the cached key.
        last_cursor_key = "";
        var window = get_window ();
        if (window != null) {
            window.set_cursor (cursor);
        }
    }

    /** Installs a cursor only when it differs from the cached one. */
    private void ensure_cursor (string key, Gdk.CursorType type) {
        if (last_cursor_key == key) {
            return;
        }

        var window = get_window ();
        if (window == null) {
            return;
        }
        var display = Gdk.Display.get_default ();
        if (display == null) {
            return;
        }

        var cursor = new Gdk.Cursor.for_display (display, type);
        window.set_cursor (cursor);
        last_cursor_key = key;
    }

    /** Keeps at least MIN_VISIBLE_PAN pixels of the image visible per axis. */
    private void clamp_pan () {
        var doc = document;
        if (doc == null) {
            return;
        }

        var width = get_allocated_width ();
        var height = get_allocated_height ();
        if (width <= 0 || height <= 0) {
            return;
        }

        var pixbuf = doc.pixbuf;
        double scaled_w = pixbuf.get_width () * zoom;
        double scaled_h = pixbuf.get_height () * zoom;

        pan_x = clamp_axis (pan_x, scaled_w, width);
        pan_y = clamp_axis (pan_y, scaled_h, height);
    }

    private static double clamp_axis (double pan, double scaled_size, int widget_size) {
        double min_pan = MIN_VISIBLE_PAN - scaled_size;
        double max_pan = widget_size - MIN_VISIBLE_PAN;

        if (min_pan > max_pan) {
            // Image or widget is too small for the 40px rule; centre instead.
            return (widget_size - scaled_size) / 2.0;
        }
        return double.min (double.max (pan, min_pan), max_pan);
    }

    // ---- Box gestures ----------------------------------------------------

    private void begin_create (double ix, double iy) {
        var doc = document;
        if (doc == null) {
            return;
        }

        drag_anchor_x = clampd (ix, 0.0, (double) doc.width);
        drag_anchor_y = clampd (iy, 0.0, (double) doc.height);

        var box = new CropBox ();
        box.x = (int) Math.round (drag_anchor_x);
        box.y = (int) Math.round (drag_anchor_y);
        box.w = 0;
        box.h = 0;
        box.aspect = default_aspect;

        // Add last: GenericArray.add takes ownership of the reference.
        doc.boxes.add (box);

        int last = (int) doc.boxes.length - 1;
        var added = doc.boxes[last];

        drag_mode = DragMode.CREATING;
        active_handle = -1;
        drag_box = added;
        drag_start = added.copy ();
        drag_dirty = false;

        select_box (drag_box);
        ensure_cursor ("crosshair", Gdk.CursorType.CROSSHAIR);
        queue_draw ();
    }

    private void begin_move (CropBox box, double ix, double iy) {
        drag_mode = DragMode.MOVING;
        active_handle = -1;
        drag_box = box;
        drag_start = box.copy ();
        drag_start_ix = ix;
        drag_start_iy = iy;
        drag_dirty = false;

        ensure_cursor ("fleur", Gdk.CursorType.FLEUR);
    }

    private void begin_resize (CropBox box, int handle) {
        drag_mode = DragMode.RESIZING;
        active_handle = handle;
        drag_box = box;
        drag_start = box.copy ();
        drag_dirty = false;

        apply_handle_cursor (handle);
    }

    private void update_create (double wx, double wy) {
        var doc = document;
        var box = drag_box;
        if (doc == null || box == null) {
            return;
        }

        double W = doc.width;
        double H = doc.height;

        double ix, iy;
        widget_to_image (wx, wy, out ix, out iy);
        ix = clampd (ix, 0.0, W);
        iy = clampd (iy, 0.0, H);

        double cx = clampd (snap_edge_x (ix, box), 0.0, W);
        double cy = clampd (snap_edge_y (iy, box), 0.0, H);

        if (box.aspect > 0.0) {
            constrain_corner_rect (drag_anchor_x, drag_anchor_y,
                                   ref cx, ref cy, box.aspect, false);
        }

        double left = double.min (drag_anchor_x, cx);
        double right = double.max (drag_anchor_x, cx);
        double top = double.min (drag_anchor_y, cy);
        double bottom = double.max (drag_anchor_y, cy);

        assign_rect (box, left, top, right, bottom, false);
        queue_draw ();
    }

    private void update_move (double wx, double wy) {
        var doc = document;
        var box = drag_box;
        var start = drag_start;
        if (doc == null || box == null || start == null) {
            return;
        }

        double ix, iy;
        widget_to_image (wx, wy, out ix, out iy);

        double w = start.w;
        double h = start.h;
        double nx = start.x + (ix - drag_start_ix);
        double ny = start.y + (iy - drag_start_iy);

        // Snap whichever horizontal edge lands closest to a candidate.
        double left = nx;
        double right = nx + w;
        double sl = snap_edge_x (left, box);
        double sr = snap_edge_x (right, box);
        double dl = sl - left;
        double dr = sr - right;
        bool have_l = Math.fabs (dl) > 0.0001;
        bool have_r = Math.fabs (dr) > 0.0001;
        if (have_l && have_r) {
            nx += (Math.fabs (dl) <= Math.fabs (dr) ? dl : dr);
        } else if (have_l) {
            nx += dl;
        } else if (have_r) {
            nx += dr;
        }

        double top = ny;
        double bottom = ny + h;
        double st = snap_edge_y (top, box);
        double sb = snap_edge_y (bottom, box);
        double dt = st - top;
        double db = sb - bottom;
        bool have_t = Math.fabs (dt) > 0.0001;
        bool have_b = Math.fabs (db) > 0.0001;
        if (have_t && have_b) {
            ny += (Math.fabs (dt) <= Math.fabs (db) ? dt : db);
        } else if (have_t) {
            ny += dt;
        } else if (have_b) {
            ny += db;
        }

        nx = clampd (nx, 0.0, (double) (doc.width - start.w));
        ny = clampd (ny, 0.0, (double) (doc.height - start.h));

        int old_x = box.x;
        int old_y = box.y;
        box.x = (int) Math.round (nx);
        box.y = (int) Math.round (ny);

        if (box.x != old_x || box.y != old_y) {
            drag_dirty = true;
        }

        doc.mark_boxes_changed ();
        queue_draw ();
    }

    private void update_resize (double wx, double wy) {
        var doc = document;
        var box = drag_box;
        var start = drag_start;
        if (doc == null || box == null || start == null) {
            return;
        }

        double W = doc.width;
        double H = doc.height;
        double ix, iy;
        widget_to_image (wx, wy, out ix, out iy);

        int handle = active_handle;
        bool moves_left = handle == 0 || handle == 6 || handle == 7;
        bool moves_right = handle == 2 || handle == 3 || handle == 4;
        bool moves_top = handle == 0 || handle == 1 || handle == 2;
        bool moves_bottom = handle == 4 || handle == 5 || handle == 6;
        bool corner = (handle & 1) == 0;

        double left = start.x;
        double right = start.right;
        double top = start.y;
        double bottom = start.bottom;

        if (box.aspect > 0.0 && corner) {
            double ax = moves_left ? (double) start.right : (double) start.x;
            double ay = moves_top ? (double) start.bottom : (double) start.y;
            double px = clampd (snap_edge_x (ix, box), 0.0, W);
            double py = clampd (snap_edge_y (iy, box), 0.0, H);

            constrain_corner_rect (ax, ay, ref px, ref py, box.aspect, true);

            left = double.min (ax, px);
            right = double.max (ax, px);
            top = double.min (ay, py);
            bottom = double.max (ay, py);
        } else if (box.aspect > 0.0) {
            double aspect = box.aspect;
            if (handle == 3 || handle == 7) {
                bool move_left = handle == 7;
                double anchor = move_left ? (double) start.right : (double) start.x;
                double pointer = clampd (snap_edge_x (ix, box), 0.0, W);
                double max_w = move_left ? anchor : W - anchor;
                double cy = start.y + start.h / 2.0;
                double max_h = 2.0 * double.min (cy, H - cy);
                double limit = double.min (max_w, max_h * aspect);
                if (limit < 0.0) {
                    limit = 0.0;
                }
                double nw = Math.fabs (pointer - anchor);
                if (nw < MIN_BOX_SIZE) {
                    nw = MIN_BOX_SIZE;
                }
                double nh = nw / aspect;
                if (nh < MIN_BOX_SIZE) {
                    nh = MIN_BOX_SIZE;
                    nw = nh * aspect;
                }
                if (nw > limit) {
                    nw = limit;
                    nh = nw / aspect;
                }
                if (move_left) {
                    right = anchor;
                    left = anchor - nw;
                } else {
                    left = anchor;
                    right = anchor + nw;
                }
                top = cy - nh / 2.0;
                bottom = cy + nh / 2.0;
            } else {
                bool move_top = handle == 1;
                double anchor = move_top ? (double) start.bottom : (double) start.y;
                double pointer = clampd (snap_edge_y (iy, box), 0.0, H);
                double max_h = move_top ? anchor : H - anchor;
                double cx = start.x + start.w / 2.0;
                double max_w = 2.0 * double.min (cx, W - cx);
                double limit = double.min (max_h, max_w / aspect);
                if (limit < 0.0) {
                    limit = 0.0;
                }
                double nh = Math.fabs (pointer - anchor);
                if (nh < MIN_BOX_SIZE) {
                    nh = MIN_BOX_SIZE;
                }
                double nw = nh * aspect;
                if (nw < MIN_BOX_SIZE) {
                    nw = MIN_BOX_SIZE;
                    nh = nw / aspect;
                }
                if (nh > limit) {
                    nh = limit;
                    nw = nh * aspect;
                }
                if (move_top) {
                    bottom = anchor;
                    top = anchor - nh;
                } else {
                    top = anchor;
                    bottom = anchor + nh;
                }
                left = cx - nw / 2.0;
                right = cx + nw / 2.0;
            }
        } else {
            ix = clampd (ix, 0.0, W);
            iy = clampd (iy, 0.0, H);

            if (moves_left) {
                left = clampd (snap_edge_x (ix, box), 0.0, W);
            }
            if (moves_right) {
                right = clampd (snap_edge_x (ix, box), 0.0, W);
            }
            if (moves_top) {
                top = clampd (snap_edge_y (iy, box), 0.0, H);
            }
            if (moves_bottom) {
                bottom = clampd (snap_edge_y (iy, box), 0.0, H);
            }

            // A drag that crosses the opposite edge flips the rect but never
            // leaves it inverted.
            if (left > right) {
                double tmp = left;
                left = right;
                right = tmp;
            }
            if (top > bottom) {
                double tmp = top;
                top = bottom;
                bottom = tmp;
            }

            if (moves_left) {
                enforce_min_axis (ref left, ref right, start.right, W);
            } else if (moves_right) {
                enforce_min_axis (ref left, ref right, start.x, W);
            }
            if (moves_top) {
                enforce_min_axis (ref top, ref bottom, start.bottom, H);
            } else if (moves_bottom) {
                enforce_min_axis (ref top, ref bottom, start.y, H);
            }
        }

        int old_x = box.x;
        int old_y = box.y;
        int old_w = box.w;
        int old_h = box.h;

        assign_rect (box, left, top, right, bottom, true);

        if (box.x != old_x || box.y != old_y
            || box.w != old_w || box.h != old_h) {
            drag_dirty = true;
        }

        doc.mark_boxes_changed ();
        queue_draw ();
    }

    private void finish_drag () {
        var doc = document;
        var box = drag_box;
        if (doc != null && box != null) {
            switch (drag_mode) {
            case DragMode.CREATING:
                if (box.w >= MIN_BOX_SIZE && box.h >= MIN_BOX_SIZE) {
                    doc.mark_boxes_changed ();
                } else {
                    doc.boxes.remove (box);
                    if (selected_box == box) {
                        selected_box = null;
                        selection_changed (null);
                    }
                }
                break;
            case DragMode.MOVING:
            case DragMode.RESIZING:
                if (drag_dirty) {
                    doc.mark_boxes_changed ();
                }
                break;
            default:
                break;
            }
        }

        reset_drag_state ();
        queue_draw ();
    }

    /** Escape: discard a creation, otherwise restore the drag-start rect. */
    private void cancel_drag () {
        var doc = document;
        var box = drag_box;
        var start = drag_start;
        if (doc != null && box != null) {
            if (drag_mode == DragMode.CREATING) {
                doc.boxes.remove (box);
                if (selected_box == box) {
                    selected_box = null;
                    selection_changed (null);
                }
            } else if (start != null) {
                box.x = start.x;
                box.y = start.y;
                box.w = start.w;
                box.h = start.h;
                box.aspect = start.aspect;
                if (drag_dirty) {
                    doc.mark_boxes_changed ();
                }
                if (selected_box == box) {
                    select_box (null);
                }
            }
        }

        reset_drag_state ();
        queue_draw ();
    }

    private void reset_drag_state () {
        drag_mode = DragMode.IDLE;
        active_handle = -1;
        drag_box = null;
        drag_start = null;
        drag_anchor_x = 0.0;
        drag_anchor_y = 0.0;
        drag_start_ix = 0.0;
        drag_start_iy = 0.0;
        drag_dirty = false;
    }

    private void nudge_selected (int dx, int dy) {
        var doc = document;
        var box = get_selected_box ();
        if (doc == null || box == null) {
            return;
        }

        int nx = clamp_int (box.x + dx, 0, doc.width - box.w);
        int ny = clamp_int (box.y + dy, 0, doc.height - box.h);
        if (nx == box.x && ny == box.y) {
            return;
        }

        box.x = nx;
        box.y = ny;
        doc.mark_boxes_changed ();
        queue_draw ();
    }

    private void delete_selected () {
        var doc = document;
        var box = get_selected_box ();
        if (doc == null || box == null) {
            return;
        }

        box.selected = false;
        doc.boxes.remove (box);
        selected_box = null;
        selection_changed (null);
        doc.mark_boxes_changed ();
        queue_draw ();
    }

    private void apply_handle_cursor (int handle) {
        Gdk.CursorType type = Gdk.CursorType.LEFT_SIDE;
        switch (handle) {
        case 0:
            type = Gdk.CursorType.TOP_LEFT_CORNER;
            break;
        case 1:
            type = Gdk.CursorType.TOP_SIDE;
            break;
        case 2:
            type = Gdk.CursorType.TOP_RIGHT_CORNER;
            break;
        case 3:
            type = Gdk.CursorType.RIGHT_SIDE;
            break;
        case 4:
            type = Gdk.CursorType.BOTTOM_RIGHT_CORNER;
            break;
        case 5:
            type = Gdk.CursorType.BOTTOM_SIDE;
            break;
        case 6:
            type = Gdk.CursorType.BOTTOM_LEFT_CORNER;
            break;
        default:
            type = Gdk.CursorType.LEFT_SIDE;
            break;
        }
        ensure_cursor (@"h$handle", type);
    }

    // ---- Snapping --------------------------------------------------------

    private double snap_threshold () {
        return 6.0 / zoom;
    }

    private double snap_edge_x (double edge, CropBox? exclude) {
        var doc = document;
        if (doc == null) {
            return edge;
        }

        double best = snap_threshold ();
        double result = edge;

        double d = Math.fabs (edge - 0.0);
        if (d < best) {
            best = d;
            result = 0.0;
        }
        d = Math.fabs (edge - (double) doc.width);
        if (d < best) {
            best = d;
            result = (double) doc.width;
        }

        var boxes = doc.boxes;
        int count = (int) boxes.length;
        for (int i = 0; i < count; i++) {
            var box = boxes[i];
            if (box == exclude) {
                continue;
            }
            d = Math.fabs (edge - (double) box.x);
            if (d < best) {
                best = d;
                result = (double) box.x;
            }
            d = Math.fabs (edge - (double) box.right);
            if (d < best) {
                best = d;
                result = (double) box.right;
            }
        }
        return result;
    }

    private double snap_edge_y (double edge, CropBox? exclude) {
        var doc = document;
        if (doc == null) {
            return edge;
        }

        double best = snap_threshold ();
        double result = edge;

        double d = Math.fabs (edge - 0.0);
        if (d < best) {
            best = d;
            result = 0.0;
        }
        d = Math.fabs (edge - (double) doc.height);
        if (d < best) {
            best = d;
            result = (double) doc.height;
        }

        var boxes = doc.boxes;
        int count = (int) boxes.length;
        for (int i = 0; i < count; i++) {
            var box = boxes[i];
            if (box == exclude) {
                continue;
            }
            d = Math.fabs (edge - (double) box.y);
            if (d < best) {
                best = d;
                result = (double) box.y;
            }
            d = Math.fabs (edge - (double) box.bottom);
            if (d < best) {
                best = d;
                result = (double) box.bottom;
            }
        }
        return result;
    }

    // ---- Geometry helpers ------------------------------------------------

    private static double clampd (double v, double lo, double hi) {
        if (hi < lo) {
            return lo;
        }
        if (v < lo) {
            return lo;
        }
        if (v > hi) {
            return hi;
        }
        return v;
    }

    private static int clamp_int (int v, int lo, int hi) {
        if (hi < lo) {
            return lo;
        }
        if (v < lo) {
            return lo;
        }
        if (v > hi) {
            return hi;
        }
        return v;
    }

    /**
     * Forces a dragged corner to the given aspect ratio, anchored at
     * (ax, ay), and clamps it inside the image. When ensure_min is false the
     * rectangle may stay smaller than MIN_BOX_SIZE (used while creating).
     */
    private void constrain_corner_rect (double ax, double ay,
                                        ref double cx, ref double cy,
                                        double aspect, bool ensure_min) {
        if (aspect <= 0.0) {
            return;
        }
        var doc = document;
        if (doc == null) {
            return;
        }

        double dx = cx - ax;
        double dy = cy - ay;
        double sx = dx < 0.0 ? -1.0 : 1.0;
        double sy = dy < 0.0 ? -1.0 : 1.0;
        double aw = Math.fabs (dx);
        double ah = Math.fabs (dy);

        if (aw / aspect >= ah) {
            ah = aw / aspect;
        } else {
            aw = ah * aspect;
        }

        double min_size = (double) MIN_BOX_SIZE;
        if (ensure_min && (aw < min_size || ah < min_size)) {
            if (aspect >= 1.0) {
                ah = min_size;
                aw = ah * aspect;
            } else {
                aw = min_size;
                ah = aw / aspect;
            }
        }

        double W = (double) doc.width;
        double H = (double) doc.height;
        double max_w = sx > 0.0 ? W - ax : ax;
        double max_h = sy > 0.0 ? H - ay : ay;
        if (max_w < 0.0) {
            max_w = 0.0;
        }
        if (max_h < 0.0) {
            max_h = 0.0;
        }

        if (aw > max_w) {
            aw = max_w;
            ah = aw / aspect;
        }
        if (ah > max_h) {
            ah = max_h;
            aw = ah * aspect;
        }

        cx = ax + sx * aw;
        cy = ay + sy * ah;
    }

    /**
     * Grows an axis interval to MIN_BOX_SIZE while keeping the fixed anchor
     * edge (the edge the user is not dragging) in place.
     */
    private void enforce_min_axis (ref double lo, ref double hi,
                                   double anchor, double max_value) {
        double min_size = (double) MIN_BOX_SIZE;
        if (hi - lo >= min_size) {
            return;
        }

        if (hi <= anchor + 0.0001) {
            hi = anchor;
            lo = anchor - min_size;
        } else if (lo >= anchor - 0.0001) {
            lo = anchor;
            hi = anchor + min_size;
        } else {
            lo = anchor - min_size / 2.0;
            hi = anchor + min_size / 2.0;
        }

        if (lo < 0.0) {
            lo = 0.0;
            hi = double.min (max_value, min_size);
        }
        if (hi > max_value) {
            hi = max_value;
            lo = double.max (0.0, max_value - min_size);
        }
        if (lo < 0.0) {
            lo = 0.0;
        }
    }

    /** Rounds a double rect into image pixels and stores it on the box. */
    private void assign_rect (CropBox box,
                              double left, double top,
                              double right, double bottom,
                              bool ensure_min) {
        var doc = document;
        if (doc == null) {
            return;
        }
        int W = doc.width;
        int H = doc.height;

        int x0 = (int) Math.round (left);
        int y0 = (int) Math.round (top);
        int x1 = (int) Math.round (right);
        int y1 = (int) Math.round (bottom);

        if (x0 > x1) {
            int tmp = x0;
            x0 = x1;
            x1 = tmp;
        }
        if (y0 > y1) {
            int tmp = y0;
            y0 = y1;
            y1 = tmp;
        }

        x0 = clamp_int (x0, 0, W);
        x1 = clamp_int (x1, 0, W);
        y0 = clamp_int (y0, 0, H);
        y1 = clamp_int (y1, 0, H);

        if (ensure_min) {
            if (x1 - x0 < MIN_BOX_SIZE) {
                if (x0 + MIN_BOX_SIZE <= W) {
                    x1 = x0 + MIN_BOX_SIZE;
                } else {
                    x1 = W;
                    x0 = W - MIN_BOX_SIZE;
                    if (x0 < 0) {
                        x0 = 0;
                    }
                }
            }
            if (y1 - y0 < MIN_BOX_SIZE) {
                if (y0 + MIN_BOX_SIZE <= H) {
                    y1 = y0 + MIN_BOX_SIZE;
                } else {
                    y1 = H;
                    y0 = H - MIN_BOX_SIZE;
                    if (y0 < 0) {
                        y0 = 0;
                    }
                }
            }
        }

        box.x = x0;
        box.y = y0;
        box.w = x1 - x0;
        box.h = y1 - y0;
    }

    private void box_widget_rect (CropBox box,
                                  out double left, out double top,
                                  out double right, out double bottom) {
        image_to_widget ((double) box.x, (double) box.y, out left, out top);
        image_to_widget ((double) box.right, (double) box.bottom,
                         out right, out bottom);
    }

    private bool near_point (double px, double py,
                             double cx, double cy) {
        double dx = px - cx;
        double dy = py - cy;
        return dx * dx + dy * dy <= HANDLE_RADIUS * HANDLE_RADIUS;
    }

    /** Returns handle id 0-7 for a selected box, or -1. */
    private int handle_at_widget (CropBox box, double wx, double wy) {
        double left, top, right, bottom;
        box_widget_rect (box, out left, out top, out right, out bottom);
        double mid_x = (left + right) / 2.0;
        double mid_y = (top + bottom) / 2.0;

        if (near_point (wx, wy, left, top)) {
            return 0;
        }
        if (near_point (wx, wy, right, top)) {
            return 2;
        }
        if (near_point (wx, wy, right, bottom)) {
            return 4;
        }
        if (near_point (wx, wy, left, bottom)) {
            return 6;
        }
        if (near_point (wx, wy, mid_x, top)) {
            return 1;
        }
        if (near_point (wx, wy, right, mid_y)) {
            return 3;
        }
        if (near_point (wx, wy, mid_x, bottom)) {
            return 5;
        }
        if (near_point (wx, wy, left, mid_y)) {
            return 7;
        }
        return -1;
    }

    /** Topmost box under the pointer (boxes are tested in reverse order). */
    private CropBox? box_at_widget (double wx, double wy) {
        var doc = document;
        if (doc == null) {
            return null;
        }

        double ix, iy;
        widget_to_image (wx, wy, out ix, out iy);

        CropBox? found = null;
        var boxes = doc.boxes;
        int count = (int) boxes.length;
        for (int i = count - 1; i >= 0; i--) {
            var box = boxes[i];
            if (ix >= (double) box.x && ix <= (double) box.right
                && iy >= (double) box.y && iy <= (double) box.bottom) {
                found = box;
                break;
            }
        }
        return found;
    }

    private void update_cursor_at (double wx, double wy) {
        if (document == null) {
            set_cursor (null);
            return;
        }

        var selected = get_selected_box ();
        if (selected != null) {
            int handle = handle_at_widget (selected, wx, wy);
            if (handle >= 0) {
                apply_handle_cursor (handle);
                return;
            }
        }

        if (box_at_widget (wx, wy) != null) {
            ensure_cursor ("fleur", Gdk.CursorType.FLEUR);
        } else {
            ensure_cursor ("crosshair", Gdk.CursorType.CROSSHAIR);
        }
    }

    // ---- Painting --------------------------------------------------------

    private bool on_draw (Cairo.Context cr) {
        var width = get_allocated_width ();
        var height = get_allocated_height ();

        cr.set_source_rgb (0.118, 0.118, 0.125);
        cr.paint ();

        var doc = document;
        if (doc == null) {
            return true;
        }

        var pixbuf = doc.pixbuf;
        double rect_x, rect_y;
        image_to_widget (0.0, 0.0, out rect_x, out rect_y);
        double rect_w = pixbuf.get_width () * zoom;
        double rect_h = pixbuf.get_height () * zoom;

        draw_checkerboard (cr, rect_x, rect_y, rect_w, rect_h, width, height);

        bool drew_scaled = false;
        if (zoom < 1.0) {
            var scaled = get_scaled_pixbuf ();
            if (scaled != null) {
                cr.save ();
                Gdk.cairo_set_source_pixbuf (cr, scaled, rect_x, rect_y);
                cr.rectangle (rect_x, rect_y,
                              scaled.get_width (), scaled.get_height ());
                cr.clip ();
                cr.paint ();
                cr.restore ();
                drew_scaled = true;
            }
        }

        if (!drew_scaled) {
            cr.save ();
            cr.translate (rect_x, rect_y);
            cr.scale (zoom, zoom);
            Gdk.cairo_set_source_pixbuf (cr, pixbuf, 0.0, 0.0);
            cr.rectangle (0.0, 0.0,
                          pixbuf.get_width (), pixbuf.get_height ());
            cr.clip ();
            cr.paint ();
            cr.restore ();
        }

        if (rect_w >= 1.0 && rect_h >= 1.0) {
            cr.set_source_rgb (0.07, 0.07, 0.08);
            cr.set_line_width (1.0);
            cr.rectangle (rect_x + 0.5, rect_y + 0.5,
                          rect_w - 1.0, rect_h - 1.0);
            cr.stroke ();
        }

        draw_boxes (cr, doc, width, height);

        return true;
    }

    private void draw_boxes (Cairo.Context cr, ImageDocument doc,
                             int view_w, int view_h) {
        var selected = get_selected_box ();
        var boxes = doc.boxes;
        int count = (int) boxes.length;

        // Unselected boxes first, then the selected one so its handles sit on
        // top of everything else.
        for (int i = 0; i < count; i++) {
            var box = boxes[i];
            if (selected != null && box == selected) {
                continue;
            }
            draw_box (cr, box, i + 1, false, view_w, view_h);
        }

        if (selected != null) {
            int index = -1;
            for (int i = 0; i < count; i++) {
                if (boxes[i] == selected) {
                    index = i;
                    break;
                }
            }
            if (index >= 0) {
                draw_box (cr, selected, index + 1, true, view_w, view_h);
            }
        }
    }

    private void draw_box (Cairo.Context cr, CropBox box, int number,
                           bool selected, int view_w, int view_h) {
        double left, top, right, bottom;
        box_widget_rect (box, out left, out top, out right, out bottom);

        if (right < 0.0 || left > (double) view_w
            || bottom < 0.0 || top > (double) view_h) {
            return;
        }

        double w = right - left;
        double h = bottom - top;
        if (w < 0.0 || h < 0.0) {
            return;
        }

        cr.save ();

        cr.set_source_rgba (ACCENT_R, ACCENT_G, ACCENT_B,
                            selected ? 0.16 : 0.10);
        cr.rectangle (left, top, w, h);
        cr.fill ();

        cr.set_source_rgba (ACCENT_R, ACCENT_G, ACCENT_B, 1.0);
        cr.set_line_width (selected ? 2.0 : 1.5);
        cr.rectangle (left, top, w, h);
        cr.stroke ();

        if (w >= 1.0 && h >= 1.0) {
            cr.save ();
            cr.rectangle (left, top, w, h);
            cr.clip ();
            draw_badge (cr, left, top, number);
            draw_size_label (cr, left, top, right, bottom, box);
            cr.restore ();
        }

        if (selected) {
            draw_handles (cr, left, top, right, bottom);
        }

        cr.restore ();
    }

    private void draw_handles (Cairo.Context cr,
                               double left, double top,
                               double right, double bottom) {
        double mid_x = (left + right) / 2.0;
        double mid_y = (top + bottom) / 2.0;

        draw_handle (cr, left, top);
        draw_handle (cr, right, top);
        draw_handle (cr, right, bottom);
        draw_handle (cr, left, bottom);
        draw_handle (cr, mid_x, top);
        draw_handle (cr, right, mid_y);
        draw_handle (cr, mid_x, bottom);
        draw_handle (cr, left, mid_y);
    }

    private void draw_handle (Cairo.Context cr, double x, double y) {
        double half = HANDLE_SIZE / 2.0;
        cr.save ();
        cr.rectangle (x - half, y - half, HANDLE_SIZE, HANDLE_SIZE);
        cr.set_source_rgb (1.0, 1.0, 1.0);
        cr.fill_preserve ();
        cr.set_source_rgba (0.10, 0.10, 0.10, 0.90);
        cr.set_line_width (1.0);
        cr.stroke ();
        cr.restore ();
    }

    private void draw_badge (Cairo.Context cr, double box_left, double box_top,
                             int number) {
        string text = @"$number";

        cr.save ();
        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL,
                             Cairo.FontWeight.BOLD);
        cr.set_font_size (11.0);

        Cairo.TextExtents extents;
        cr.text_extents (text, out extents);

        double badge_h = 16.0;
        double badge_w = extents.width + 8.0;
        if (badge_w < 16.0) {
            badge_w = 16.0;
        }
        double badge_x = box_left + 4.0;
        double badge_y = box_top + 4.0;

        rounded_rect (cr, badge_x, badge_y, badge_w, badge_h, 3.0);
        cr.set_source_rgba (ACCENT_R, ACCENT_G, ACCENT_B, 0.95);
        cr.fill ();

        double text_x = badge_x + (badge_w - extents.width) / 2.0;
        double text_y = badge_y + (badge_h - extents.height) / 2.0
                        - extents.y_bearing;
        cr.move_to (text_x, text_y);
        cr.set_source_rgb (1.0, 1.0, 1.0);
        cr.show_text (text);
        cr.restore ();
    }

    private void draw_size_label (Cairo.Context cr,
                                  double left, double top,
                                  double right, double bottom,
                                  CropBox box) {
        string text = @"$(box.w)x$(box.h)";

        cr.save ();
        cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL,
                             Cairo.FontWeight.NORMAL);
        cr.set_font_size (10.0);

        Cairo.TextExtents extents;
        cr.text_extents (text, out extents);

        double pill_h = 16.0;
        double pill_w = extents.width + 8.0;
        // Leave room for both the number badge (top) and this pill (bottom).
        if ((right - left) < pill_w + 8.0
            || (bottom - top) < pill_h + 16.0 + 8.0) {
            cr.restore ();
            return;
        }

        double pill_x = right - 4.0 - pill_w;
        double pill_y = bottom - 4.0 - pill_h;

        rounded_rect (cr, pill_x, pill_y, pill_w, pill_h, 3.0);
        cr.set_source_rgba (0.0, 0.0, 0.0, 0.55);
        cr.fill ();

        double text_x = pill_x + (pill_w - extents.width) / 2.0;
        double text_y = pill_y + (pill_h - extents.height) / 2.0
                        - extents.y_bearing;
        cr.move_to (text_x, text_y);
        cr.set_source_rgb (0.95, 0.95, 0.95);
        cr.show_text (text);
        cr.restore ();
    }

    private static void rounded_rect (Cairo.Context cr,
                                      double x, double y,
                                      double w, double h, double radius) {
        double r = radius;
        if (r > w / 2.0) {
            r = w / 2.0;
        }
        if (r > h / 2.0) {
            r = h / 2.0;
        }
        if (r < 0.0) {
            r = 0.0;
        }

        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r,
                -Math.PI / 2.0, 0.0);
        cr.arc (x + w - r, y + h - r, r,
                0.0, Math.PI / 2.0);
        cr.arc (x + r, y + h - r, r,
                Math.PI / 2.0, Math.PI);
        cr.arc (x + r, y + r, r,
                Math.PI, 1.5 * Math.PI);
        cr.close_path ();
    }

    /** Alpha checkerboard anchored to the image's top-left corner. */
    private void draw_checkerboard (Cairo.Context cr, double x, double y,
                                    double rect_w, double rect_h,
                                    int widget_w, int widget_h) {
        if (rect_w <= 0.0 || rect_h <= 0.0) {
            return;
        }

        cr.save ();
        cr.rectangle (x, y, rect_w, rect_h);
        cr.clip ();

        double square = CHECKER_SIZE;
        int cols = (int) Math.ceil (rect_w / square);
        int rows = (int) Math.ceil (rect_h / square);

        int first_col = (int) Math.floor ((0.0 - x) / square);
        if (first_col < 0) {
            first_col = 0;
        }
        int last_col = (int) Math.ceil (((double) widget_w - x) / square);
        if (last_col > cols) {
            last_col = cols;
        }

        int first_row = (int) Math.floor ((0.0 - y) / square);
        if (first_row < 0) {
            first_row = 0;
        }
        int last_row = (int) Math.ceil (((double) widget_h - y) / square);
        if (last_row > rows) {
            last_row = rows;
        }

        for (int row = first_row; row < last_row; row++) {
            for (int col = first_col; col < last_col; col++) {
                if (((row + col) & 1) == 0) {
                    cr.set_source_rgb (0.169, 0.169, 0.169);   // #2b2b2b
                } else {
                    cr.set_source_rgb (0.137, 0.137, 0.137);   // #232323
                }
                cr.rectangle (x + col * square, y + row * square,
                              square, square);
                cr.fill ();
            }
        }

        cr.restore ();
    }

    // ---- Events ----------------------------------------------------------

    private bool on_button_press (Gdk.EventButton event) {
        grab_focus ();

        bool wants_pan = event.button == Gdk.BUTTON_MIDDLE
                      || (event.button == Gdk.BUTTON_PRIMARY && space_down);
        if (wants_pan && document != null) {
            begin_pan (event.x, event.y);
            return true;
        }

        if (event.button != Gdk.BUTTON_PRIMARY) {
            return false;
        }

        var doc = document;
        if (doc == null) {
            return false;
        }

        double ix, iy;
        widget_to_image (event.x, event.y, out ix, out iy);

        // 1. Handles of the selected box.
        var selected = get_selected_box ();
        if (selected != null) {
            int handle = handle_at_widget (selected, event.x, event.y);
            if (handle >= 0) {
                begin_resize (selected, handle);
                return true;
            }
        }

        // 2. Box bodies, topmost first.
        var box = box_at_widget (event.x, event.y);
        if (box != null) {
            select_box (box);
            begin_move (box, ix, iy);
            return true;
        }

        // 3. Empty canvas: start a new box inside the image, otherwise just
        //    clear the selection.
        if (ix >= 0.0 && iy >= 0.0
            && ix <= (double) doc.width && iy <= (double) doc.height) {
            begin_create (ix, iy);
        } else {
            select_box (null);
        }
        return true;
    }

    private bool on_button_release (Gdk.EventButton event) {
        if (panning) {
            end_pan ();
            return true;
        }

        if (drag_mode != DragMode.IDLE) {
            finish_drag ();
            update_cursor_at (event.x, event.y);
            return true;
        }

        return false;
    }

    private bool on_motion (Gdk.EventMotion event) {
        if (panning) {
            pan_x += event.x - drag_last_x;
            pan_y += event.y - drag_last_y;
            drag_last_x = event.x;
            drag_last_y = event.y;

            clamp_pan ();
            queue_draw ();
            return true;
        }

        switch (drag_mode) {
        case DragMode.CREATING:
            update_create (event.x, event.y);
            return true;
        case DragMode.MOVING:
            update_move (event.x, event.y);
            return true;
        case DragMode.RESIZING:
            update_resize (event.x, event.y);
            return true;
        default:
            break;
        }

        update_cursor_at (event.x, event.y);
        return false;
    }

    private bool on_scroll (Gdk.EventScroll event) {
        if (document == null) {
            return false;
        }

        double factor;
        switch (event.direction) {
        case Gdk.ScrollDirection.UP:
            factor = ZOOM_STEP;
            break;
        case Gdk.ScrollDirection.DOWN:
            factor = 1.0 / ZOOM_STEP;
            break;
        case Gdk.ScrollDirection.SMOOTH:
            return on_smooth_scroll (event);
        default:
            return false;
        }

        zoom_at (event.x, event.y, factor);
        return true;
    }

    /** GTK3 delivers touchpad deltas as a SMOOTH scroll event. */
    private bool on_smooth_scroll (Gdk.EventScroll event) {
        if (document == null) {
            return false;
        }

        double delta = event.delta_y;
        if (delta == 0.0) {
            return false;
        }

        // Negative delta_y is an upward scroll: zoom in.
        double steps = -delta;
        steps = double.min (double.max (steps, -4.0), 4.0);
        zoom_at (event.x, event.y, Math.pow (ZOOM_STEP, steps));
        return true;
    }

    private bool on_key_press (Gdk.EventKey event) {
        if (event.keyval == Gdk.Key.space) {
            space_down = true;
            return true;
        }

        bool ctrl = (event.state & Gdk.ModifierType.CONTROL_MASK) != 0;
        bool shift = (event.state & Gdk.ModifierType.SHIFT_MASK) != 0;

        if (!ctrl) {
            int step = shift ? 10 : 1;
            switch (event.keyval) {
            case Gdk.Key.Left:
                nudge_selected (-step, 0);
                return true;
            case Gdk.Key.Right:
                nudge_selected (step, 0);
                return true;
            case Gdk.Key.Up:
                nudge_selected (0, -step);
                return true;
            case Gdk.Key.Down:
                nudge_selected (0, step);
                return true;
            case Gdk.Key.Delete:
            case Gdk.Key.BackSpace:
                delete_selected ();
                return true;
            case Gdk.Key.Escape:
                if (drag_mode != DragMode.IDLE) {
                    cancel_drag ();
                } else {
                    select_box (null);
                }
                return true;
            default:
                break;
            }
        }

        if (!ctrl) {
            return false;
        }

        switch (event.keyval) {
        case Gdk.Key.@0:
            fit_to_window ();
            return true;
        case Gdk.Key.@1:
            zoom_reset ();
            return true;
        case Gdk.Key.plus:
        case Gdk.Key.KP_Add:
            zoom_in ();
            return true;
        case Gdk.Key.minus:
        case Gdk.Key.KP_Subtract:
            zoom_out ();
            return true;
        default:
            return false;
        }
    }

    private bool on_key_release (Gdk.EventKey event) {
        if (event.keyval == Gdk.Key.space) {
            space_down = false;
            return true;
        }
        return false;
    }

    private void on_size_allocate (Gtk.Allocation allocation) {
        // Fit the first time a real allocation is known; afterwards keep the
        // current zoom and scroll position and only repaint.
        if (document != null && !ever_fitted) {
            apply_fit ();
            zoom_changed ();
        }
        queue_draw ();
    }

    // ---- Helpers ---------------------------------------------------------

    private void image_to_widget (double ix, double iy,
                                  out double wx, out double wy) {
        wx = ix * zoom + pan_x;
        wy = iy * zoom + pan_y;
    }

    private void widget_to_image (double wx, double wy,
                                  out double ix, out double iy) {
        ix = (wx - pan_x) / zoom;
        iy = (wy - pan_y) / zoom;
    }

    /** Widget coordinates -> source-image pixel coordinates. */
    public void get_image_coords (double wx, double wy,
                                  out double ix, out double iy) {
        widget_to_image (wx, wy, out ix, out iy);
    }

    /**
     * Returns a bilinearly scaled pixbuf for zoomed-out drawing, or null when
     * the zoom is not cached or the scaled image would be absurdly large.
     */
    private Gdk.Pixbuf? get_scaled_pixbuf () {
        var doc = document;
        if (doc == null) {
            return null;
        }

        var pixbuf = doc.pixbuf;
        int target_w = (int) Math.round (pixbuf.get_width () * zoom);
        int target_h = (int) Math.round (pixbuf.get_height () * zoom);
        if (target_w < 1) {
            target_w = 1;
        }
        if (target_h < 1) {
            target_h = 1;
        }
        if (target_w > MAX_CACHED_DIM || target_h > MAX_CACHED_DIM) {
            return null;
        }

        var cached = scaled_cache;
        if (cached != null && scaled_cache_zoom == zoom
            && cached.get_width () == target_w
            && cached.get_height () == target_h) {
            return cached;
        }

        scaled_cache = pixbuf.scale_simple (target_w, target_h,
                                            Gdk.InterpType.BILINEAR);
        scaled_cache_zoom = zoom;
        return scaled_cache;
    }

    private void invalidate_scaled_cache () {
        scaled_cache = null;
        scaled_cache_zoom = -1.0;
    }
}

}
