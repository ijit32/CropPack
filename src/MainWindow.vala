namespace CropPack {

/**
 * Main application window: a single top-level window with a shared header
 * bar, shared status bar and a Gtk.Notebook of DocumentView tabs.
 */
public class MainWindow : Gtk.ApplicationWindow {

    private const string CSS_RESOURCE = "/io/github/croppack/CropPack/css/croppack.css";
    private const string SHORTCUTS_RESOURCE = "/io/github/croppack/CropPack/ui/shortcuts.ui";

    private static bool css_loaded = false;

    private Gtk.Notebook notebook;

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

    private Gtk.Label image_label;
    private Gtk.Label boxes_label;
    private Gtk.Label output_label;
    private Gtk.Label zoom_label;

    private bool syncing_align = false;
    private Gtk.ShortcutsWindow? shortcuts_window = null;

    private Gtk.MenuItem? menu_save_project_item = null;
    private Gtk.MenuItem? menu_export_item = null;
    private Gtk.MenuItem? menu_undo_item = null;
    private Gtk.MenuItem? menu_redo_item = null;
    private Gtk.MenuItem? menu_close_tab_item = null;

    public MainWindow (Gtk.Application app) {
        Object (
            application: app,
            title: "CropPack",
            default_width: 1200,
            default_height: 800
        );

        load_css ();

        build_notebook ();
        var header_bar = build_header_bar ();
        set_titlebar (header_bar);
        var status_bar = build_status_bar ();

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        content.pack_start (notebook, true, true, 0);
        content.pack_start (status_bar, false, false, 0);
        add (content);

        install_accelerators ();
        install_drag_and_drop ();
        delete_event.connect (on_delete_event);

        new_project ();

        show_all ();
        sync_shell ();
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

    // ---- Shell construction ---------------------------------------------

    private void build_notebook () {
        notebook = new Gtk.Notebook ();
        notebook.set_scrollable (true);
        notebook.set_show_border (false);
        notebook.hexpand = true;
        notebook.vexpand = true;
        notebook.get_style_context ().add_class ("croppack-notebook");
        notebook.switch_page.connect (on_switch_page);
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

        var new_button = make_icon_button_with_fallback ("tab-new-symbolic", "list-add-symbolic", "New project (Ctrl+N)");
        new_button.clicked.connect (() => { new_project (); });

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

        header_bar.pack_start (new_button);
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
        align_left_button.toggled.connect (on_align_left_toggled);
        align_right_button.toggled.connect (on_align_right_toggled);
        header_bar.pack_start (align_left_button);
        header_bar.pack_start (align_right_button);

        zoom_out_button = make_icon_button ("zoom-out-symbolic", "Zoom out");
        zoom_out_button.clicked.connect (() => { zoom_out_active (); });
        header_zoom_label = new Gtk.Label ("100%");
        header_zoom_label.set_width_chars (5);
        header_zoom_label.set_xalign (0.5f);
        zoom_in_button = make_icon_button ("zoom-in-symbolic", "Zoom in");
        zoom_in_button.clicked.connect (() => { zoom_in_active (); });
        fit_button = make_icon_button ("zoom-fit-best-symbolic", "Fit to window (Ctrl+0)");
        fit_button.clicked.connect (() => { fit_active (); });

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

    private static Gtk.Button make_icon_button_with_fallback (string icon_name, string fallback, string tooltip) {
        string chosen = icon_name;
        var theme = Gtk.IconTheme.get_default ();
        if (theme != null && !theme.has_icon (icon_name)) {
            chosen = fallback;
        }
        return make_icon_button (chosen, tooltip);
    }

    private static Gtk.MenuItem make_menu_item (string label, uint accel_key, Gdk.ModifierType accel_mods) {
        var item = new Gtk.MenuItem ();
        var accel_label = new Gtk.AccelLabel (label);
        accel_label.set_use_underline (true);
        accel_label.set_xalign (0.0f);
        if (accel_key != 0) {
            accel_label.set_accel (accel_key, accel_mods);
        }
        item.add (accel_label);
        return item;
    }

    private Gtk.Widget build_menu_button () {
        var menu = new Gtk.Menu ();
        var ctrl = Gdk.ModifierType.CONTROL_MASK;
        var ctrl_shift = Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK;

        var new_item = make_menu_item ("_New Project", Gdk.Key.n, ctrl);
        new_item.activate.connect (() => { new_project (); });
        menu.append (new_item);

        var open_image_item = make_menu_item ("Open _Image…", Gdk.Key.o, ctrl);
        open_image_item.activate.connect (show_open_dialog);
        menu.append (open_image_item);

        var open_project_item = make_menu_item ("Open _Project…", Gdk.Key.o, ctrl_shift);
        open_project_item.activate.connect (show_open_project_dialog);
        menu.append (open_project_item);
        menu.append (new Gtk.SeparatorMenuItem ());

        menu_save_project_item = make_menu_item ("_Save Project", Gdk.Key.s, ctrl);
        menu_save_project_item.activate.connect (show_save_project_dialog);
        menu.append (menu_save_project_item);

        menu_export_item = make_menu_item ("_Export Image…", Gdk.Key.e, ctrl);
        menu_export_item.activate.connect (show_save_dialog);
        menu.append (menu_export_item);
        menu.append (new Gtk.SeparatorMenuItem ());

        menu_undo_item = make_menu_item ("_Undo", Gdk.Key.z, ctrl);
        menu_undo_item.activate.connect (perform_undo);
        menu.append (menu_undo_item);

        menu_redo_item = make_menu_item ("_Redo", Gdk.Key.z, ctrl_shift);
        menu_redo_item.activate.connect (perform_redo);
        menu.append (menu_redo_item);
        menu.append (new Gtk.SeparatorMenuItem ());

        menu_close_tab_item = make_menu_item ("_Close Tab", Gdk.Key.w, ctrl);
        menu_close_tab_item.activate.connect (close_active_tab);
        menu.append (menu_close_tab_item);
        menu.append (new Gtk.SeparatorMenuItem ());

        var shortcuts_item = make_menu_item ("_Keyboard Shortcuts", Gdk.Key.F1, 0);
        shortcuts_item.activate.connect (show_shortcuts);
        menu.append (shortcuts_item);

        var about_item = make_menu_item ("_About CropPack", 0, 0);
        about_item.activate.connect (show_about);
        menu.append (about_item);
        menu.append (new Gtk.SeparatorMenuItem ());

        var quit_item = make_menu_item ("_Quit", Gdk.Key.q, ctrl);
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

    // ---- Tabs ------------------------------------------------------------

    private DocumentView? active_view () {
        if (notebook == null) {
            return null;
        }
        int page = notebook.get_current_page ();
        if (page < 0) {
            return null;
        }
        return notebook.get_nth_page (page) as DocumentView;
    }

    private void new_project () {
        var view = new DocumentView ();

        var label = new Gtk.Label (view.tab_title);
        label.get_style_context ().add_class ("croppack-tab-title");
        label.set_ellipsize (Pango.EllipsizeMode.END);
        label.set_width_chars (16);
        label.set_max_width_chars (28);
        label.set_xalign (0.0f);

        var tab_label = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        tab_label.pack_start (label, true, true, 0);

        var close_button = new Gtk.Button ();
        close_button.set_image (new Gtk.Image.from_icon_name ("window-close-symbolic", Gtk.IconSize.MENU));
        close_button.set_relief (Gtk.ReliefStyle.NONE);
        close_button.set_can_focus (false);
        close_button.set_tooltip_text ("Close tab (Ctrl+W)");
        close_button.get_style_context ().add_class ("croppack-tab-close");
        close_button.clicked.connect (() => { close_view (view); });
        tab_label.pack_start (close_button, false, false, 0);

        view.view_state_changed.connect (() => {
            label.set_text (view.tab_title);
            if (view == active_view ()) {
                sync_shell ();
            }
        });

        notebook.append_page (view, tab_label);
        notebook.set_tab_reorderable (view, true);
        view.show_all ();
        tab_label.show_all ();

        int page = notebook.page_num (view);
        if (page >= 0) {
            notebook.set_current_page (page);
        }

        sync_shell ();
    }

    private void close_view (DocumentView view) {
        int page = notebook.page_num (view);
        if (page < 0) {
            return;
        }

        if (!view.is_blank && !view.confirm_discard ()) {
            return;
        }

        notebook.remove_page (page);
        if (notebook.get_n_pages () == 0) {
            new_project ();
        } else {
            sync_shell ();
        }
    }

    private void close_active_tab () {
        var view = active_view ();
        if (view != null) {
            close_view (view);
        }
    }

    private void switch_tab (int delta) {
        int count = (int) notebook.get_n_pages ();
        if (count <= 1) {
            return;
        }

        int current = notebook.get_current_page ();
        if (current < 0) {
            current = 0;
        }
        int next = (current + delta) % count;
        if (next < 0) {
            next += count;
        }
        notebook.set_current_page (next);
    }

    private void on_switch_page (Gtk.Widget page, uint page_num) {
        // switch-page is emitted before the notebook updates its current page,
        // so use the page widget passed with the signal instead of querying
        // the notebook.
        sync_shell_for (page as DocumentView);
    }

    private bool confirm_all_tabs () {
        int count = (int) notebook.get_n_pages ();
        for (int i = 0; i < count; i++) {
            var view = notebook.get_nth_page (i) as DocumentView;
            if (view != null && !view.is_blank && !view.confirm_discard ()) {
                return false;
            }
        }
        return true;
    }

    // ---- Open flows ------------------------------------------------------

    public void open_file (GLib.File file) {
        var current = active_view ();
        if (current != null && current.is_blank) {
            string error_message;
            if (!current.load_file (file, out error_message)) {
                show_open_error (error_message);
            }
            return;
        }

        var previous = current;
        new_project ();
        var created = active_view ();
        if (created == null) {
            return;
        }

        string error_message;
        if (!created.load_file (file, out error_message)) {
            show_open_error (error_message);
            remove_failed_tab (created, previous);
        }
    }

    public void open_project (string path) {
        var current = active_view ();
        if (current != null && current.is_blank) {
            string error_message;
            if (!current.load_project_file (path, out error_message)) {
                show_open_error (error_message);
            }
            return;
        }

        var previous = current;
        new_project ();
        var created = active_view ();
        if (created == null) {
            return;
        }

        string error_message;
        if (!created.load_project_file (path, out error_message)) {
            show_open_error (error_message);
            remove_failed_tab (created, previous);
        }
    }

    private void remove_failed_tab (DocumentView created, DocumentView? previous) {
        if (!created.is_blank) {
            return;
        }

        int page = notebook.page_num (created);
        if (page < 0) {
            return;
        }
        notebook.remove_page (page);

        if (notebook.get_n_pages () == 0) {
            new_project ();
        } else if (previous != null) {
            int previous_page = notebook.page_num (previous);
            if (previous_page >= 0) {
                notebook.set_current_page (previous_page);
            } else {
                sync_shell ();
            }
        } else {
            sync_shell ();
        }
    }

    private void show_open_dialog () {
        var chooser = new Gtk.FileChooserDialog ("Open Image", this,
            Gtk.FileChooserAction.OPEN,
            "Cancel", Gtk.ResponseType.CANCEL,
            "Open", Gtk.ResponseType.ACCEPT);
        var image_filter = new Gtk.FileFilter ();
        image_filter.set_filter_name ("Images");
        image_filter.add_pixbuf_formats ();
        chooser.add_filter (image_filter);
        var all_filter = new Gtk.FileFilter ();
        all_filter.set_filter_name ("All files");
        all_filter.add_pattern ("*");
        chooser.add_filter (all_filter);

        if (chooser.run () == Gtk.ResponseType.ACCEPT) {
            var file = chooser.get_file ();
            if (file != null) {
                open_file (file);
            }
        }
        chooser.destroy ();
    }

    private void show_open_project_dialog () {
        var chooser = new Gtk.FileChooserDialog ("Open Project", this,
            Gtk.FileChooserAction.OPEN,
            "Cancel", Gtk.ResponseType.CANCEL,
            "Open", Gtk.ResponseType.ACCEPT);
        var filter = new Gtk.FileFilter ();
        filter.add_pattern ("*.crop");
        filter.set_filter_name ("CropPack Projects (*.crop)");
        chooser.add_filter (filter);

        if (chooser.run () == Gtk.ResponseType.ACCEPT) {
            var file = chooser.get_file ();
            if (file != null) {
                var path = file.get_path ();
                if (path != null) {
                    open_project (path);
                }
            }
        }
        chooser.destroy ();
    }

    // ---- Shell sync ------------------------------------------------------

    private void sync_shell () {
        sync_shell_for (active_view ());
    }

    private void sync_shell_for (DocumentView? view) {
        if (view == null) {
            set_title ("CropPack");
            if (header_title != null) header_title.set_text ("CropPack");
            image_label.set_text ("No image");
            boxes_label.set_text ("0 boxes");
            output_label.set_text ("Output: —");
            zoom_label.set_text ("100%");
            header_zoom_label.set_text ("100%");
            save_project_button.set_sensitive (false);
            save_button.set_sensitive (false);
            undo_button.set_sensitive (false);
            redo_button.set_sensitive (false);
            if (menu_save_project_item != null) menu_save_project_item.set_sensitive (false);
            if (menu_export_item != null) menu_export_item.set_sensitive (false);
            if (menu_undo_item != null) menu_undo_item.set_sensitive (false);
            if (menu_redo_item != null) menu_redo_item.set_sensitive (false);
            if (menu_close_tab_item != null) menu_close_tab_item.set_sensitive (false);
            syncing_align = true;
            align_left_button.set_active (true);
            align_right_button.set_active (false);
            syncing_align = false;
            return;
        }

        set_title (view.window_title);
        header_title.set_text (view.tab_title);

        if (view.is_blank) {
            image_label.set_text ("No image");
        } else {
            image_label.set_text ("%d × %d".printf (view.width, view.height));
        }

        int count = view.box_count;
        boxes_label.set_text (count == 1 ? "1 box" : "%d boxes".printf (count));

        int out_width, out_height;
        view.get_output_size (out out_width, out out_height);
        if (out_width > 0 && out_height > 0) {
            output_label.set_text ("Output: %d × %d".printf (out_width, out_height));
        } else {
            output_label.set_text ("Output: —");
        }

        var zoom_text = "%d%%".printf (view.zoom_percent);
        zoom_label.set_text (zoom_text);
        header_zoom_label.set_text (zoom_text);

        save_project_button.set_sensitive (view.can_save_project);
        save_button.set_sensitive (view.can_export);
        undo_button.set_sensitive (view.can_undo);
        redo_button.set_sensitive (view.can_redo);

        if (menu_save_project_item != null) menu_save_project_item.set_sensitive (view.can_save_project);
        if (menu_export_item != null) menu_export_item.set_sensitive (view.can_export);
        if (menu_undo_item != null) menu_undo_item.set_sensitive (view.can_undo);
        if (menu_redo_item != null) menu_redo_item.set_sensitive (view.can_redo);
        if (menu_close_tab_item != null) {
            menu_close_tab_item.set_sensitive (!(view.is_blank && notebook.get_n_pages () == 1));
        }

        syncing_align = true;
        align_left_button.set_active (view.align_left);
        align_right_button.set_active (!view.align_left);
        syncing_align = false;
    }

    private void on_align_left_toggled () {
        if (syncing_align) return;
        var view = active_view ();
        if (view == null) return;

        if (align_left_button.get_active ()) {
            if (align_right_button.get_active ()) {
                syncing_align = true;
                align_right_button.set_active (false);
                syncing_align = false;
            }
            view.set_align_left (true);
        } else if (!align_right_button.get_active ()) {
            syncing_align = true;
            align_right_button.set_active (true);
            syncing_align = false;
            view.set_align_left (false);
        }
    }

    private void on_align_right_toggled () {
        if (syncing_align) return;
        var view = active_view ();
        if (view == null) return;

        if (align_right_button.get_active ()) {
            if (align_left_button.get_active ()) {
                syncing_align = true;
                align_left_button.set_active (false);
                syncing_align = false;
            }
            view.set_align_left (false);
        } else if (!align_left_button.get_active ()) {
            syncing_align = true;
            align_left_button.set_active (true);
            syncing_align = false;
            view.set_align_left (true);
        }
    }

    // ---- Dispatch to the active tab --------------------------------------

    private void show_save_project_dialog () {
        var view = active_view ();
        if (view != null) {
            view.show_save_project_dialog ();
        }
    }

    private void show_save_dialog () {
        var view = active_view ();
        if (view != null) {
            view.show_export_dialog ();
        }
    }

    private void perform_undo () {
        var view = active_view ();
        if (view != null) {
            view.undo ();
        }
    }

    private void perform_redo () {
        var view = active_view ();
        if (view != null) {
            view.redo ();
        }
    }

    private void zoom_in_active () {
        var view = active_view ();
        if (view != null) {
            view.zoom_in ();
        }
    }

    private void zoom_out_active () {
        var view = active_view ();
        if (view != null) {
            view.zoom_out ();
        }
    }

    private void fit_active () {
        var view = active_view ();
        if (view != null) {
            view.fit_to_window ();
        }
    }

    // ---- Accelerators ----------------------------------------------------

    private void install_accelerators () {
        var accel = new Gtk.AccelGroup ();
        add_accel_group (accel);
        accel.connect (Gdk.Key.n, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_new_accel);
        accel.connect (Gdk.Key.w, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_close_tab_accel);
        accel.connect (Gdk.Key.o, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_open_accel);
        accel.connect (Gdk.Key.o, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK, Gtk.AccelFlags.VISIBLE, on_open_project_accel);
        accel.connect (Gdk.Key.s, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_save_project_accel);
        accel.connect (Gdk.Key.e, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_export_accel);
        accel.connect (Gdk.Key.z, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_undo_accel);
        accel.connect (Gdk.Key.z, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK, Gtk.AccelFlags.VISIBLE, on_redo_accel);
        accel.connect (Gdk.Key.q, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_quit_accel);
        accel.connect (Gdk.Key.F1, (Gdk.ModifierType) 0, Gtk.AccelFlags.VISIBLE, on_shortcuts_accel);
        accel.connect (Gdk.Key.@0, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_fit_accel);

        accel.connect (Gdk.Key.Page_Down, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_next_tab_accel);
        accel.connect (Gdk.Key.Page_Up, Gdk.ModifierType.CONTROL_MASK, Gtk.AccelFlags.VISIBLE, on_prev_tab_accel);

        // Ctrl+Tab / Ctrl+Shift+Tab are intercepted by GTK focus handling
        // before the accelerator group sees them, so handle them directly.
        key_press_event.connect (on_key_press_event);
    }

    private bool on_key_press_event (Gdk.EventKey event) {
        var mods = event.state & Gtk.accelerator_get_default_mod_mask ();
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0;
        bool shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;

        if (ctrl && (event.keyval == Gdk.Key.Tab
                     || event.keyval == Gdk.Key.ISO_Left_Tab)) {
            bool backward = shift || event.keyval == Gdk.Key.ISO_Left_Tab;
            switch_tab (backward ? -1 : 1);
            return true;
        }
        return false;
    }

    private bool on_new_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { new_project (); return true; }
    private bool on_close_tab_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { close_active_tab (); return true; }
    private bool on_next_tab_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { switch_tab (1); return true; }
    private bool on_prev_tab_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { switch_tab (-1); return true; }
    private bool on_open_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_open_dialog (); return true; }
    private bool on_open_project_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_open_project_dialog (); return true; }
    private bool on_save_project_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_save_project_dialog (); return true; }
    private bool on_export_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_save_dialog (); return true; }
    private bool on_undo_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { perform_undo (); return true; }
    private bool on_redo_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { perform_redo (); return true; }
    private bool on_quit_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { request_quit (); return true; }
    private bool on_shortcuts_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { show_shortcuts (); return true; }
    private bool on_fit_accel (Gtk.AccelGroup g, GLib.Object o, uint k, Gdk.ModifierType m) { fit_active (); return true; }

    // ---- Drag and drop ---------------------------------------------------

    private void install_drag_and_drop () {
        Gtk.TargetEntry entry = { "text/uri-list", 0, 0 };
        Gtk.TargetEntry[] targets = { entry };
        Gtk.drag_dest_set (this, Gtk.DestDefaults.ALL, targets, Gdk.DragAction.COPY);
        drag_data_received.connect (on_drag_data_received);
    }

    private void on_drag_data_received (Gdk.DragContext context, int x, int y,
                                        Gtk.SelectionData data, uint info, uint time) {
        var uris = data.get_uris ();
        if (uris != null) {
            foreach (var uri in uris) {
                var file = GLib.File.new_for_uri (uri);
                var path = file.get_path ();
                if (path != null && path.down ().has_suffix (".crop")) {
                    open_project (path);
                } else {
                    open_file (file);
                }
            }
        }
        Gtk.drag_finish (context, true, false, time);
    }

    // ---- Window lifecycle ------------------------------------------------

    private bool on_delete_event (Gdk.EventAny event) {
        return !confirm_all_tabs ();
    }

    private void show_open_error (string message) {
        var dialog = new Gtk.MessageDialog (this, Gtk.DialogFlags.MODAL,
            Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, "Error");
        dialog.format_secondary_text ("%s", message);
        dialog.run ();
        dialog.destroy ();
    }

    private void show_shortcuts () {
        if (shortcuts_window == null) {
            try {
                var builder = new Gtk.Builder ();
                builder.add_from_resource (SHORTCUTS_RESOURCE);
                shortcuts_window = builder.get_object ("shortcuts_window") as Gtk.ShortcutsWindow;
                if (shortcuts_window != null) {
                    shortcuts_window.set_transient_for (this);
                    shortcuts_window.set_modal (true);
                    shortcuts_window.destroy_with_parent = true;
                }
            } catch (GLib.Error e) {
                warning ("Shortcuts error: %s", e.message);
            }
        }
        if (shortcuts_window != null) {
            // Builder-created sections default to hidden until show_all();
            // present() alone leaves the window stuck on its internal
            // search-results page.
            shortcuts_window.show_all ();
            shortcuts_window.present ();
        }
    }

    private void show_about () {
        var about = new Gtk.AboutDialog ();
        about.set_transient_for (this);
        about.set_modal (true);
        about.program_name = "CropPack";
        about.version = "0.1.0";
        about.comments = "Crop multiple regions of an image and pack them into one";
        about.license_type = Gtk.License.GPL_3_0;
        about.logo_icon_name = "io.github.croppack.CropPack";
        about.run ();
        about.destroy ();
    }

    private void request_quit () {
        if (confirm_all_tabs ()) {
            destroy ();
        }
    }
}

}
