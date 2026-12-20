namespace CropPack {

/**
 * One tab in the tabbed workspace.
 *
 * A view owns its document (nullable: null means an empty "New Project"
 * tab), undo history, canvas, preview and box list. The shared header bar and
 * status bar live in MainWindow and follow the active view via
 * view_state_changed().
 */
public class DocumentView : Gtk.Box {

    public ImageDocument? document { get; private set; }

    private UndoStack undo_stack;
    private CropCanvas canvas;
    private Gtk.Overlay canvas_overlay;
    private Gtk.Label empty_state;
    private PreviewPane preview_pane;
    private BoxListPane box_list_pane;

    private ulong boxes_handler = 0;
    private bool _align_left = true;

    /** Emitted whenever anything the shell displays may have changed. */
    public signal void view_state_changed ();

    public DocumentView () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);

        undo_stack = new UndoStack ();
        undo_stack.state_changed.connect (() => { view_state_changed (); });

        build_workspace ();

        canvas.zoom_changed.connect (() => { view_state_changed (); });

        // Managed explicitly so show_all() on a fresh tab does not reveal it
        // when a document is already loaded.
        empty_state.set_no_show_all (true);
        empty_state.set_visible (true);
    }

    // ---- Construction ----------------------------------------------------

    private void build_workspace () {
        canvas = new CropCanvas ();
        canvas.hexpand = true;
        canvas.vexpand = true;
        canvas.get_style_context ().add_class ("croppack-canvas");

        canvas_overlay = new Gtk.Overlay ();
        canvas_overlay.add (canvas);

        empty_state = new Gtk.Label ("Open an image or drop one here\n\nJPG, PNG and anything GdkPixbuf can read");
        empty_state.set_justify (Gtk.Justification.CENTER);
        empty_state.set_halign (Gtk.Align.CENTER);
        empty_state.set_valign (Gtk.Align.CENTER);
        empty_state.set_can_focus (false);
        empty_state.get_style_context ().add_class ("croppack-empty-state");
        canvas_overlay.add_overlay (empty_state);

        var right_pane = build_right_pane ();

        var paned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
        paned.set_position (820);
        paned.hexpand = true;
        paned.vexpand = true;
        paned.pack1 (canvas_overlay, true, false);
        paned.pack2 (right_pane, false, false);

        pack_start (paned, true, true, 0);
    }

    private Gtk.Widget build_right_pane () {
        var pane = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        pane.width_request = 320;
        pane.set_margin_start (6);
        pane.set_margin_end (6);
        pane.set_margin_top (6);
        pane.set_margin_bottom (6);

        var preview_frame = new Gtk.Frame ("Output preview");
        preview_frame.set_shadow_type (Gtk.ShadowType.IN);
        var preview_container = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        preview_pane = new PreviewPane ();
        preview_container.pack_start (preview_pane, true, true, 0);

        preview_frame.add (preview_container);
        pane.pack_start (preview_frame, true, true, 0);

        var boxlist_frame = new Gtk.Frame ("Crop boxes");
        boxlist_frame.set_shadow_type (Gtk.ShadowType.IN);
        var boxlist_container = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        box_list_pane = new BoxListPane ();
        box_list_pane.bind_canvas (canvas);
        boxlist_container.pack_start (box_list_pane, true, true, 0);

        boxlist_frame.add (boxlist_container);
        pane.pack_start (boxlist_frame, true, true, 0);

        return pane;
    }

    // ---- Shell-facing state ---------------------------------------------

    public bool is_blank { get { return document == null; } }

    public bool align_left { get { return _align_left; } }

    public bool dirty {
        get {
            var doc = document;
            return doc != null && doc.dirty;
        }
    }

    public string display_name {
        owned get {
            var doc = document;
            return doc != null ? doc.display_name : "New Project";
        }
    }

    public string tab_title {
        owned get {
            var doc = document;
            if (doc == null) {
                return "New Project";
            }
            var name = doc.display_name;
            return doc.dirty ? "• " + name : name;
        }
    }

    public string window_title {
        owned get {
            var doc = document;
            if (doc == null) {
                return "CropPack";
            }
            var name = doc.display_name;
            if (doc.dirty) {
                name = "• " + name;
            }
            return "%s — CropPack".printf (name);
        }
    }

    public int width {
        get {
            var doc = document;
            return doc != null ? doc.width : 0;
        }
    }

    public int height {
        get {
            var doc = document;
            return doc != null ? doc.height : 0;
        }
    }

    public int box_count {
        get {
            var doc = document;
            return doc != null ? doc.box_count : 0;
        }
    }

    public bool can_save_project { get { return document != null; } }

    public bool can_export {
        get {
            var doc = document;
            return doc != null && doc.box_count > 0;
        }
    }

    public bool can_undo { get { return undo_stack.can_undo; } }
    public bool can_redo { get { return undo_stack.can_redo; } }

    public int zoom_percent { get { return canvas.zoom_percent (); } }

    public void get_output_size (out int out_width, out int out_height) {
        out_width = 0;
        out_height = 0;

        var doc = document;
        if (doc == null) {
            return;
        }
        Compositor.measure (doc.boxes, doc.width, doc.height,
                            out out_width, out out_height);
    }

    // ---- Loading ---------------------------------------------------------

    /** Loads an image into this view. On failure the view is left untouched. */
    public bool load_file (GLib.File file, out string error_message) {
        error_message = "";

        ImageDocument loaded;
        try {
            loaded = ImageDocument.from_file (file);
        } catch (GLib.Error e) {
            error_message = e.message;
            return false;
        }

        attach_document (loaded);
        view_state_changed ();
        return true;
    }

    /**
     * Loads a .crop project. The source image is loaded first, then the
     * stored boxes are applied and the undo history is reset to a single
     * baseline snapshot, matching the old single-window behaviour.
     */
    public bool load_project_file (string path, out string error_message) {
        error_message = "";

        string source_uri;
        var parsed = new GLib.GenericArray<CropBox> ();

        try {
            var parser = new Json.Parser ();
            parser.load_from_file (path);
            var root = parser.get_root ().get_object ();
            source_uri = root.get_string_member ("source");
            var boxes = root.get_array_member ("boxes");
            for (int i = 0; i < boxes.get_length (); i++) {
                var obj = boxes.get_object_element (i);
                var box = new CropBox ();
                box.x = (int) obj.get_int_member ("x");
                box.y = (int) obj.get_int_member ("y");
                box.w = (int) obj.get_int_member ("w");
                box.h = (int) obj.get_int_member ("h");
                box.aspect = obj.get_double_member ("aspect");
                parsed.add (box);
            }
        } catch (GLib.Error e) {
            error_message = e.message;
            return false;
        }

        ImageDocument loaded;
        try {
            var source_file = GLib.File.new_for_uri (source_uri);
            loaded = ImageDocument.from_file (source_file);
        } catch (GLib.Error e) {
            error_message = e.message;
            return false;
        }

        attach_document (loaded);

        loaded.boxes.remove_range (0, loaded.boxes.length);
        for (int i = 0; i < parsed.length; i++) {
            loaded.boxes.add (parsed[i]);
        }
        loaded.mark_boxes_changed ();

        // Reset history to the loaded state so undo starts disabled, exactly
        // like the old app did after opening a project.
        undo_stack.clear ();
        undo_stack.push_snapshot (loaded.boxes, canvas.get_selected_box ());

        view_state_changed ();
        return true;
    }

    private void attach_document (ImageDocument loaded) {
        if (document != null && boxes_handler != 0) {
            GLib.SignalHandler.disconnect (document, boxes_handler);
            boxes_handler = 0;
        }

        document = loaded;
        undo_stack.clear ();
        boxes_handler = loaded.boxes_changed.connect (on_boxes_changed);

        canvas.load_document (loaded);
        preview_pane.document = loaded;
        box_list_pane.document = loaded;
        preview_pane.set_align_left (_align_left);

        empty_state.set_visible (false);
    }

    private void on_boxes_changed () {
        var doc = document;
        if (doc == null) {
            return;
        }
        undo_stack.push_snapshot (doc.boxes, canvas.get_selected_box ());
        view_state_changed ();
    }

    // ---- Saving / exporting ---------------------------------------------

    public void show_save_project_dialog () {
        var doc = document;
        if (doc == null) {
            return;
        }

        var parent = get_toplevel () as Gtk.Window;
        var chooser = new Gtk.FileChooserDialog ("Save Project", parent,
            Gtk.FileChooserAction.SAVE,
            "Cancel", Gtk.ResponseType.CANCEL,
            "Save", Gtk.ResponseType.ACCEPT);
        chooser.set_current_name (doc.base_name + ".crop");

        if (chooser.run () == Gtk.ResponseType.ACCEPT) {
            var file = chooser.get_file ();
            if (file != null) {
                var path = file.get_path ();
                if (path != null) {
                    save_project_to_path (path);
                }
            }
        }
        chooser.destroy ();
    }

    private void save_project_to_path (string path) {
        var doc = document;
        if (doc == null) {
            return;
        }

        var root = new Json.Object ();
        root.set_string_member ("source", doc.file.get_uri ());

        var boxes = new Json.Array ();
        for (int i = 0; i < doc.boxes.length; i++) {
            var box = doc.boxes[i];
            var obj = new Json.Object ();
            obj.set_int_member ("x", box.x);
            obj.set_int_member ("y", box.y);
            obj.set_int_member ("w", box.w);
            obj.set_int_member ("h", box.h);
            obj.set_double_member ("aspect", box.aspect);
            boxes.add_object_element (obj);
        }
        root.set_array_member ("boxes", boxes);

        var node = new Json.Node (Json.NodeType.OBJECT);
        node.set_object (root);
        var gen = new Json.Generator ();
        gen.set_root (node);
        gen.set_pretty (true);

        try {
            gen.to_file (path);
        } catch (GLib.Error e) {
            show_error (e.message);
            return;
        }

        doc.dirty = false;
        view_state_changed ();
    }

    public void show_export_dialog () {
        var doc = document;
        if (doc == null || doc.box_count == 0) {
            return;
        }

        var parent = get_toplevel () as Gtk.Window;
        var chooser = new Gtk.FileChooserDialog ("Export Image", parent,
            Gtk.FileChooserAction.SAVE,
            "Cancel", Gtk.ResponseType.CANCEL,
            "Save", Gtk.ResponseType.ACCEPT);
        chooser.set_current_name (doc.base_name + "-cropped."
            + (doc.source_format == "jpeg" ? "jpg" : "png"));

        if (chooser.run () == Gtk.ResponseType.ACCEPT) {
            var file = chooser.get_file ();
            if (file != null) {
                var path = file.get_path ();
                if (path != null) {
                    save_to_path (path);
                }
            }
        }
        chooser.destroy ();
    }

    private void save_to_path (string path) {
        var doc = document;
        if (doc == null || doc.box_count == 0) {
            return;
        }

        var lower = path.down ();
        bool is_jpeg = lower.has_suffix (".jpg") || lower.has_suffix (".jpeg");
        var pixbuf = Compositor.compose (doc.pixbuf, doc.boxes,
                                         _align_left, is_jpeg, 0);
        if (pixbuf == null) {
            return;
        }

        try {
            string format = is_jpeg ? "jpeg" : "png";
            if (is_jpeg) {
                pixbuf.save (path, format, "quality", "92");
            } else {
                pixbuf.save (path, format);
            }
        } catch (GLib.Error e) {
            show_error (e.message);
        }
    }

    // ---- Discard / errors ------------------------------------------------

    /** Returns true when it is safe to close: blank or not dirty, or the
     *  user explicitly chose Discard. */
    public bool confirm_discard () {
        var doc = document;
        if (doc == null || !doc.dirty) {
            return true;
        }

        var parent = get_toplevel () as Gtk.Window;
        var dialog = new Gtk.MessageDialog (parent, Gtk.DialogFlags.MODAL,
            Gtk.MessageType.WARNING, Gtk.ButtonsType.CANCEL,
            "Discard unsaved changes?");
        dialog.format_secondary_text ("Image “%s” has unsaved crop boxes.",
                                      doc.display_name);
        var discard_button = dialog.add_button ("Discard", Gtk.ResponseType.REJECT);
        discard_button.get_style_context ().add_class ("destructive-action");
        int response = dialog.run ();
        dialog.destroy ();
        return response == Gtk.ResponseType.REJECT;
    }

    private void show_error (string message) {
        var parent = get_toplevel () as Gtk.Window;
        var dialog = new Gtk.MessageDialog (parent, Gtk.DialogFlags.MODAL,
            Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, "Error");
        dialog.format_secondary_text ("%s", message);
        dialog.run ();
        dialog.destroy ();
    }

    // ---- Actions ---------------------------------------------------------

    public void undo () {
        apply_snapshot (undo_stack.undo ());
    }

    public void redo () {
        apply_snapshot (undo_stack.redo ());
    }

    private void apply_snapshot (UndoStack.Snapshot? snap) {
        var doc = document;
        if (doc == null || snap == null) {
            return;
        }

        if (boxes_handler != 0) {
            GLib.SignalHandler.disconnect (doc, boxes_handler);
            boxes_handler = 0;
        }

        doc.boxes.remove_range (0, doc.boxes.length);
        for (int i = 0; i < snap.boxes.length; i++) {
            doc.boxes.add (snap.boxes[i]);
        }
        doc.dirty = true;
        doc.mark_boxes_changed ();

        boxes_handler = doc.boxes_changed.connect (on_boxes_changed);
        canvas.select_box (snap.selected_box);
        view_state_changed ();
    }

    public void zoom_in () {
        canvas.zoom_in ();
    }

    public void zoom_out () {
        canvas.zoom_out ();
    }

    public void fit_to_window () {
        canvas.fit_to_window ();
    }

    public void set_align_left (bool left) {
        if (_align_left == left) {
            return;
        }
        _align_left = left;
        preview_pane.set_align_left (left);
        view_state_changed ();
    }
}

}
