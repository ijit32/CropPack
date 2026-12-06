namespace CropPack {

/**
 * Main application window.
 */
public class MainWindow : Gtk.ApplicationWindow {

    private const string CSS_RESOURCE = "/io/github/croppack/CropPack/css/croppack.css";
    private const string SHORTCUTS_RESOURCE = "/io/github/croppack/CropPack/ui/shortcuts.ui";

    private static bool css_loaded = false;

    private ImageDocument? document = null;
    private UndoStack undo_stack;

    private CropCanvas canvas;
    private Gtk.Overlay canvas_overlay;
    private Gtk.Label empty_state;

    private PreviewPane preview_pane;
    private BoxListPane box_list_pane;

    private Gtk.Button open_button;
    private Gtk.Button save_button;
    private Gtk.Button save_project_button;
    private Gtk.Button undo_button;
    private Gtk.Button redo_button;
    private Gtk.Button zoom_out_button;
    private Gtk.Button zoom_in_button;
    private Gtk.Button fit_button;
    private Gtk.ToggleButton align_left_button;
    private Gtk.ToggleButton align_right_button;
    private Gtk.Label header_zoom_label;
    private Gtk.Label header_title;

    private Gtk.Box preview_container;
    private Gtk.Box boxlist_container;

    private Gtk.Label image_label;
    private Gtk.Label boxes_label;
    private Gtk.Label output_label;
    private Gtk.Label zoom_label;

    private ulong boxes_handler = 0;
    private Gtk.ShortcutsWindow? shortcuts_window = null;

    public MainWindow (Gtk.Application app) {
        Object (
            application: app,
            title: "CropPack",
            default_width: 1200,
            default_height: 800
        );

        load_css ();
        undo_stack = new UndoStack ();
        undo_stack.state_changed.connect (update_undo_redo_sensitivity);

        build_canvas ();
        var right_pane = build_right_pane ();
        var status_bar = build_status_bar ();
        var header_bar = build_header_bar ();
        set_titlebar (header_bar);

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        var paned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
        paned.set_position(820);
        paned.pack1 (canvas_overlay, true, false);
        paned.pack2 (right_pane, false, false);

        content.pack_start (paned, true, true, 0);
        content.pack_start (status_bar, false, false, 0);
        add (content);

        install_accelerators ();
        install_drag_and_drop ();

        canvas.zoom_changed.connect (update_zoom_label);
        delete_event.connect (on_delete_event);

        show_all ();
        sync_document_state ();
        update_zoom_label ();
    }

    private void load_css () {
        if (css_loaded) return;
        try {
            size_t size;
            uint32 flags;
            GLib.resources_get_info (CSS_RESOURCE, GLib.ResourceLookupFlags.NONE, out size, out flags);
            var provider = new Gtk.CssProvider ();
            provider.load_from_resource (CSS_RESOURCE);
            var screen = Gdk.Screen.get_default ();
            if (screen != null) {
                Gtk.StyleContext.add_provider_for_screen (screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
                css_loaded = true;
            }
        } catch (GLib.Error e) {
            warning ("Could not load stylesheet %s: %s", CSS_RESOURCE, e.message);
        }
    }

    private void build_canvas () {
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
        preview_container = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        preview_pane = new PreviewPane ();
        preview_container.pack_start (preview_pane, true, true, 0);

        preview_frame.add (preview_container);
        pane.pack_start (preview_frame, true, true, 0);

        var boxlist_frame = new Gtk.Frame ("Crop boxes");
        boxlist_frame.set_shadow_type (Gtk.ShadowType.IN);
        boxlist_container = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        box_list_pane = new BoxListPane ();
        box_list_pane.bind_canvas (canvas);
        boxlist_container.pack_start (box_list_pane, true, true, 0);

        boxlist_frame.add (boxlist_container);
        pane.pack_start (boxlist_frame, true, true, 0);

        return pane;
    }

    private Gtk.Widget build_status_bar () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        bar.get_style_context ().add_class ("croppack-statusbar");
        image_label = new Gtk.Label ("No image");
        boxes_label = new Gtk.Label ("0 boxes");
        output_label = new Gtk.Label ("Output: —");
        zoom_label = new Gtk.Label ("100%");
        image_label.set_xalign (0.0f);
        boxes_label.set_xalign (0.0f);
        output_label.set_xalign (0.0f);
        zoom_label.set_xalign (1.0f);
        bar.pack_start (image_label, false, false, 0);
        bar.pack_start (boxes_label, false, false, 0);
        bar.pack_start (output_label, false, false, 0);
        bar.pack_end (zoom_label, false, false, 0);
        return bar;
    }

    private Gtk.Widget build_header_bar () {
        var header_bar = new Gtk.HeaderBar ();
        header_bar.set_show_close_button (true);
        var title = new Gtk.Label ("CropPack");
        title.set_ellipsize (Pango.EllipsizeMode.END);
        header_title = title;
        header_bar.set_custom_title (title);

        open_button = make_icon_button ("document-open-symbolic", "Open image (Ctrl+O)");
        open_button.clicked.connect (show_open_dialog);

        var open_project_button = make_icon_button ("folder-symbolic", "Open project (Ctrl+Shift+O)");
        open_project_button.clicked.connect (show_open_project_dialog);

        save_button = make_icon_button ("document-save-symbolic", "Export image (Ctrl+E)");
        save_button.set_sensitive (false);
        save_button.clicked.connect (show_save_dialog);

        save_project_button = make_icon_button ("document-save-as-symbolic", "Save project (Ctrl+S)");
        save_project_button.set_sensitive (false);
        save_project_button.clicked.connect (show_save_project_dialog);

        undo_button = make_icon_button ("edit-undo-symbolic", "Undo (Ctrl+Z)");
        undo_button.set_sensitive (false);
        undo_button.clicked.connect (perform_undo);

        redo_button = make_icon_button ("edit-redo-symbolic", "Redo (Ctrl+Shift+Z)");
        redo_button.set_sensitive (false);
        redo_button.clicked.connect (perform_redo);

        header_bar.pack_start (open_button);
        header_bar.pack_start (open_project_button);
        header_bar.pack_start (save_project_button);
        header_bar.pack_start (save_button);
        header_bar.pack_start (undo_button);
        header_bar.pack_start (redo_button);

        align_left_button = new Gtk.ToggleButton ();
        align_left_button.set_image (new Gtk.Image.from_icon_name ("format-justify-left-symbolic", Gtk.IconSize.BUTTON));
        align_left_button.set_active (true);
        align_left_button.set_relief (Gtk.ReliefStyle.NONE);
        align_right_button = new Gtk.ToggleButton ();
        align_right_button.set_image (new Gtk.Image.from_icon_name ("format-justify-right-symbolic", Gtk.IconSize.BUTTON));
        align_right_button.set_relief (Gtk.ReliefStyle.NONE);
        align_left_button.toggled.connect (() => {
            if (align_left_button.get_active ()) {
                align_right_button.set_active (false);
                preview_pane.set_align_left (true);
            } else if (!align_right_button.get_active ()) align_left_button.set_active (true);
        });
        align_right_button.toggled.connect (() => {
            if (align_right_button.get_active ()) {
                align_left_button.set_active (false);
                preview_pane.set_align_left (false);
            } else if (!align_left_button.get_active ()) align_right_button.set_active (true);
        });
        header_bar.pack_start (align_left_button);
        header_bar.pack_start (align_right_button);

        zoom_out_button = make_icon_button ("zoom-out-symbolic", "Zoom out");
        zoom_out_button.clicked.connect (() => canvas.zoom_out ());
        header_zoom_label = new Gtk.Label ("100%");
        header_zoom_label.set_width_chars (5);
        header_zoom_label.set_xalign (0.5f);
        zoom_in_button = make_icon_button ("zoom-in-symbolic", "Zoom in");
        zoom_in_button.clicked.connect (() => canvas.zoom_in ());
        fit_button = make_icon_button ("zoom-fit-best-symbolic", "Fit to window (Ctrl+0)");
        fit_button.clicked.connect (() => canvas.fit_to_window ());

        header_bar.pack_end (build_menu_button ());
        header_bar.pack_end (fit_button);
        header_bar.pack_end (zoom_in_button);
        header_bar.pack_end (header_zoom_label);
        header_bar.pack_end (zoom_out_button);
        return header_bar;
    }

    private static Gtk.Button make_icon_button (string icon_name, string tooltip) {
        var button = new Gtk.Button ();
        button.set_image (new Gtk.Image.from_icon_name (icon_name, Gtk.IconSize.BUTTON));
        button.set_tooltip_text (tooltip);
        button.set_relief (Gtk.ReliefStyle.NONE);
        return button;
    }

    private Gtk.Widget build_menu_button () {
        var menu = new Gtk.Menu ();
        var shortcuts_item = new Gtk.MenuItem.with_label ("Keyboard Shortcuts");
        shortcuts_item.activate.connect (show_shortcuts);
        menu.append (shortcuts_item);
        menu.append (new Gtk.SeparatorMenuItem ());
        var about_item = new Gtk.MenuItem.with_label ("About CropPack");
        about_item.activate.connect (show_about);
        menu.append (about_item);
        var quit_item = new Gtk.MenuItem.with_label ("Quit");
        quit_item.activate.connect (request_quit);
        menu.append (quit_item);
        menu.show_all ();
        var button = new Gtk.MenuButton ();
        button.set_image (new Gtk.Image.from_icon_name ("open-menu-symbolic", Gtk.IconSize.BUTTON));
        button.set_tooltip_text ("Main menu");
        button.set_relief (Gtk.ReliefStyle.NONE);
        button.set_popup (menu);
        return button;
    }

    private void install_accelerators () {
        var accel = new Gtk.AccelGroup ();
        add_accel_group (accel);
        accel.connect (Gdk.Key.o, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_open_accel);
        accel.connect (Gdk.Key.s, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_save_project_accel);
        accel.connect (Gdk.Key.z, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_undo_accel);
        accel.connect (Gdk.Key.z, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK, Gtk.AccelFlags.VISIBLE, on_redo_accel);
        accel.connect (Gdk.Key.q, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_quit_accel);
        accel.connect (Gdk.Key.F1, (Gdk.ModifierType) 0, Gtk.AccelFlags.VISIBLE, on_shortcuts_accel);
        accel.connect (Gdk.Key.@0, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_fit_accel);
    }

    private bool on_open_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_open_dialog (); return true; }
    private bool on_save_project_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { if (document != null) show_save_project_dialog (); return true; }
    private bool on_undo_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { perform_undo (); return true; }
    private bool on_redo_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { perform_redo (); return true; }
    private bool on_quit_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { request_quit (); return true; }
    private bool on_shortcuts_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_shortcuts (); return true; }
    private bool on_fit_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { canvas.fit_to_window (); return true; }

    public void open_file (GLib.File file) {
        if (!confirm_discard ()) return;
        ImageDocument? loaded = null;
        try { loaded = ImageDocument.from_file (file); } catch (GLib.Error e) { show_open_error (e.message); return; }
        if (loaded == null) return;
        if (document != null && boxes_handler != 0) { GLib.SignalHandler.disconnect (document, boxes_handler); boxes_handler = 0; }
        document = loaded;
        undo_stack.clear ();
        boxes_handler = document.boxes_changed.connect (() => { undo_stack.push_snapshot (document.boxes, canvas.get_selected_box ()); update_status (); });
        canvas.load_document (document);
        preview_pane.document = document;
        box_list_pane.document = document;
        sync_document_state ();
        update_zoom_label ();
    }

    private void show_open_dialog () {
        var chooser = new Gtk.FileChooserDialog ("Open Image", this, Gtk.FileChooserAction.OPEN, "Cancel", Gtk.ResponseType.CANCEL, "Open", Gtk.ResponseType.ACCEPT);
        var image_filter = new Gtk.FileFilter (); image_filter.set_filter_name ("Images"); image_filter.add_pixbuf_formats ();
        chooser.add_filter (image_filter);
        var all_filter = new Gtk.FileFilter (); all_filter.set_filter_name ("All files"); all_filter.add_pattern ("*"); chooser.add_filter (all_filter);
        if (chooser.run () == Gtk.ResponseType.ACCEPT) { var file = chooser.get_file (); if (file != null) open_file (file); }
        chooser.destroy ();
    }

    private void show_open_project_dialog () {
        if (!confirm_discard ()) return;
        var chooser = new Gtk.FileChooserDialog ("Open Project", this, Gtk.FileChooserAction.OPEN, "Cancel", Gtk.ResponseType.CANCEL, "Open", Gtk.ResponseType.ACCEPT);
        var filter = new Gtk.FileFilter (); filter.add_pattern ("*.crop"); filter.set_filter_name ("CropPack Projects (*.crop)");
        chooser.add_filter (filter);
        if (chooser.run () == Gtk.ResponseType.ACCEPT) { var file = chooser.get_file (); if (file != null) open_project_from_path (file.get_path ()); }
        chooser.destroy ();
    }

    private void open_project_from_path (string path) {
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (path);
            var root = parser.get_root ().get_object ();
            string source_uri = root.get_string_member ("source");
            var source_file = GLib.File.new_for_uri (source_uri);
            var boxes = root.get_array_member ("boxes");
            open_file (source_file);
            var doc = document;
            if (doc != null) {
                doc.boxes.remove_range (0, doc.boxes.length);
                for (int i = 0; i < boxes.get_length (); i++) {
                    var obj = boxes.get_object_element (i);
                    var b = new CropBox ();
                    b.x = (int) obj.get_int_member ("x"); b.y = (int) obj.get_int_member ("y");
                    b.w = (int) obj.get_int_member ("w"); b.h = (int) obj.get_int_member ("h");
                    b.aspect = obj.get_double_member ("aspect"); doc.boxes.add (b);
                }
                doc.mark_boxes_changed ();
            }
        } catch (GLib.Error e) { warning ("Failed to open project: %s", e.message); }
    }

    private void show_save_project_dialog () {
        var doc = document;
        if (doc == null) return;
        var chooser = new Gtk.FileChooserDialog ("Save Project", this, Gtk.FileChooserAction.SAVE, "Cancel", Gtk.ResponseType.CANCEL, "Save", Gtk.ResponseType.ACCEPT);
        chooser.set_current_name (doc.base_name + ".crop");
        if (chooser.run () == Gtk.ResponseType.ACCEPT) { var file = chooser.get_file (); if (file != null) save_project_to_path (file.get_path ()); }
        chooser.destroy ();
    }

    private void save_project_to_path (string path) {
        var doc = document;
        if (doc == null) return;
        var root = new Json.Object ();
        root.set_string_member ("source", doc.file.get_uri ());
        var boxes = new Json.Array ();
        for (int i = 0; i < doc.boxes.length; i++) {
            var b = doc.boxes[i];
            var obj = new Json.Object ();
            obj.set_int_member ("x", b.x); obj.set_int_member ("y", b.y);
            obj.set_int_member ("w", b.w); obj.set_int_member ("h", b.h);
            obj.set_double_member ("aspect", b.aspect); boxes.add_object_element (obj);
        }
        root.set_array_member ("boxes", boxes);
        var node = new Json.Node (Json.NodeType.OBJECT);
        node.set_object (root);
        var gen = new Json.Generator ();
        gen.set_root (node);
        gen.set_pretty (true);
        gen.to_file (path);
        doc.dirty = false; update_title ();
    }

    private void show_save_dialog () {
        var doc = document;
        if (doc == null || doc.box_count == 0) return;
        var chooser = new Gtk.FileChooserDialog ("Export Image", this, Gtk.FileChooserAction.SAVE, "Cancel", Gtk.ResponseType.CANCEL, "Save", Gtk.ResponseType.ACCEPT);
        chooser.set_current_name (doc.base_name + "-cropped." + (doc.source_format == "jpeg" ? "jpg" : "png"));
        if (chooser.run () == Gtk.ResponseType.ACCEPT) { var file = chooser.get_file (); if (file != null) save_to_path (file.get_path ()); }
        chooser.destroy ();
    }

    private void save_to_path (string path) {
        var doc = document;
        if (doc == null || doc.box_count == 0) return;
        bool is_jpeg = path.down ().has_suffix (".jpg") || path.down ().has_suffix (".jpeg");
        var pixbuf = Compositor.compose (doc.pixbuf, doc.boxes, align_left_button.get_active (), is_jpeg, 0);
        if (pixbuf == null) return;
        try { string format = is_jpeg ? "jpeg" : "png"; if (is_jpeg) pixbuf.save (path, format, "quality", "92"); else pixbuf.save (path, format); } catch (GLib.Error e) { show_open_error (e.message); }
    }

    private void perform_undo () { apply_snapshot (undo_stack.undo ()); }
    private void perform_redo () { apply_snapshot (undo_stack.redo ()); }
    private void apply_snapshot (UndoStack.Snapshot? snap) {
        var doc = document;
        if (doc == null || snap == null) return;
        if (boxes_handler != 0) { GLib.SignalHandler.disconnect (document, boxes_handler); boxes_handler = 0; }
        doc.boxes.remove_range (0, doc.boxes.length);
        for (int i = 0; i < snap.boxes.length; i++) doc.boxes.add (snap.boxes[i]);
        doc.dirty = true; doc.mark_boxes_changed ();
        boxes_handler = document.boxes_changed.connect (() => { undo_stack.push_snapshot (document.boxes, canvas.get_selected_box ()); update_status (); });
        canvas.select_box (snap.selected_box); update_status ();
    }
    private void update_undo_redo_sensitivity () { undo_button.set_sensitive (undo_stack.can_undo); redo_button.set_sensitive (undo_stack.can_redo); }
    private void show_open_error (string message) { var dialog = new Gtk.MessageDialog (this, Gtk.DialogFlags.MODAL, Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, "Error"); dialog.format_secondary_text ("%s", message); dialog.run (); dialog.destroy (); }
    private void install_drag_and_drop () { Gtk.TargetEntry entry = { "text/uri-list", 0, 0 }; Gtk.TargetEntry[] targets = { entry }; Gtk.drag_dest_set (this, Gtk.DestDefaults.ALL, targets, Gdk.DragAction.COPY); drag_data_received.connect (on_drag_data_received); }
    private void on_drag_data_received (Gdk.DragContext c, int x, int y, Gtk.SelectionData d, uint i, uint t) { var u = d.get_uris (); if (u != null && u.length > 0) open_file (GLib.File.new_for_uri (u[0])); Gtk.drag_finish (c, true, false, t); }
    private void sync_document_state () {
        empty_state.set_visible (document == null);
        save_project_button.set_sensitive (document != null);
        update_status ();
    }
    private void update_status () {
        var current = document;
        if (current == null) { image_label.set_text ("No image"); boxes_label.set_text ("0 boxes"); output_label.set_text ("Output: —"); save_button.set_sensitive (false); }
        else {
            image_label.set_text ("%d × %d".printf (current.width, current.height));
            int count = current.box_count; boxes_label.set_text (count == 1 ? "1 box" : "%d boxes".printf (count)); save_button.set_sensitive (count > 0);
            int ow, oh; Compositor.measure (current.boxes, current.width, current.height, out ow, out oh);
            output_label.set_text (ow > 0 ? "Output: %d × %d".printf (ow, oh) : "Output: —");
        }
        update_title ();
    }
    private void update_title () {
        var current = document;
        if (current == null) { set_title ("CropPack"); header_title.set_text ("CropPack"); return; }
        var name = current.dirty ? "• " + current.display_name : current.display_name;
        set_title ("%s — CropPack".printf (name)); header_title.set_text (name);
    }
    private void update_zoom_label () { var text = "%d%%".printf (canvas.zoom_percent ()); if (header_zoom_label != null) header_zoom_label.set_text (text); if (zoom_label != null) zoom_label.set_text (text); }
    private bool on_delete_event (Gdk.EventAny event) { return !confirm_discard (); }
    private bool confirm_discard () {
        var current = document;
        if (current == null || !current.dirty) return true;
        var dialog = new Gtk.MessageDialog (this, Gtk.DialogFlags.MODAL, Gtk.MessageType.WARNING, Gtk.ButtonsType.CANCEL, "Discard unsaved changes?");
        dialog.format_secondary_text ("Image “%s” has unsaved crop boxes.", current.display_name);
        var discard_button = dialog.add_button ("Discard", Gtk.ResponseType.REJECT); discard_button.get_style_context ().add_class ("destructive-action");
        int response = dialog.run (); dialog.destroy (); return response == Gtk.ResponseType.REJECT;
    }
    private void show_shortcuts () { if (shortcuts_window == null) { try { var builder = new Gtk.Builder.from_resource (SHORTCUTS_RESOURCE); shortcuts_window = builder.get_object ("shortcuts_window") as Gtk.ShortcutsWindow; if (shortcuts_window != null) { shortcuts_window.set_transient_for (this); shortcuts_window.set_modal (true); shortcuts_window.destroy_with_parent = true; } } catch (GLib.Error e) { warning ("Shortcuts error: %s", e.message); } } if (shortcuts_window != null) shortcuts_window.present (); }
    private void show_about () { var about = new Gtk.AboutDialog (); about.set_transient_for (this); about.set_modal (true); about.program_name = "CropPack"; about.version = "0.1.0"; about.comments = "Crop multiple regions of an image and pack them into one"; about.license_type = Gtk.License.GPL_3_0; about.logo_icon_name = "io.github.croppack.CropPack"; about.run (); about.destroy (); }
    private void request_quit () { if (confirm_discard ()) destroy (); }
}
}
