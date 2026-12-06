namespace CropPack {

/**
 * Right panel bottom widget: list of crop boxes with dimensions,
 * selection, deletion, and aspect ratio controls.
 */
public class BoxListPane : Gtk.Box {

    private ImageDocument? _document;
    public ImageDocument? document {
        get { return _document; }
        set {
            if (_document == value) {
                return;
            }
            if (_document != null && boxes_handler != 0) {
                GLib.SignalHandler.disconnect (_document, boxes_handler);
                boxes_handler = 0;
            }
            _document = value;
            if (_document != null) {
                boxes_handler = _document.boxes_changed.connect (rebuild_list);
            }
            rebuild_list ();
        }
    }

    private ulong boxes_handler = 0;
    private Gtk.ListBox list_box;
    private Gtk.Label empty_label;
    private Gtk.ScrolledWindow scrolled;
    private CropCanvas? canvas;

    public BoxListPane () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);

        scrolled = new Gtk.ScrolledWindow (null, null);
        scrolled.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scrolled.vexpand = true;
        scrolled.hexpand = true;

        list_box = new Gtk.ListBox ();
        list_box.set_selection_mode (Gtk.SelectionMode.SINGLE);
        list_box.row_selected.connect (on_row_selected);
        scrolled.add (list_box);

        var overlay = new Gtk.Overlay ();
        overlay.add (scrolled);

        empty_label = new Gtk.Label ("No crop boxes yet");
        empty_label.set_halign (Gtk.Align.CENTER);
        empty_label.set_valign (Gtk.Align.CENTER);
        empty_label.get_style_context ().add_class ("dim-label");
        overlay.add_overlay (empty_label);

        pack_start (overlay, true, true, 0);
    }

    public void bind_canvas (CropCanvas c) {
        canvas = c;
        canvas.selection_changed.connect ((box) => {
            sync_row_selection (box);
        });
    }

    private void rebuild_list () {
        // Clear existing rows
        var children = list_box.get_children ();
        foreach (var child in children) {
            list_box.remove (child);
        }

        var doc = _document;
        if (doc == null || doc.boxes.length == 0) {
            scrolled.hide ();
            empty_label.show ();
            return;
        }

        scrolled.show ();
        empty_label.hide ();

        var boxes = doc.boxes;
        int count = (int) boxes.length;
        for (int i = 0; i < count; i++) {
            var box = boxes[i];
            var row = create_box_row (box, i + 1);
            list_box.add (row);
        }
        list_box.show_all ();
    }

    private Gtk.Widget create_box_row (CropBox box, int index) {
        var row = new Gtk.ListBoxRow ();
        row.set_data<CropBox> ("crop-box", box);

        var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        hbox.margin = 6;

        var num_label = new Gtk.Label ("#%d".printf (index));
        num_label.set_width_chars (3);
        num_label.set_xalign (0.0f);
        hbox.pack_start (num_label, false, false, 0);

        int w = int.max (0, box.w);
        int h = int.max (0, box.h);
        var dim_label = new Gtk.Label ("%d × %d px".printf (w, h));
        dim_label.hexpand = true;
        dim_label.set_xalign (0.0f);
        hbox.pack_start (dim_label, true, true, 0);

        var up_button = new Gtk.Button.from_icon_name ("go-up-symbolic", Gtk.IconSize.BUTTON);
        up_button.set_relief (Gtk.ReliefStyle.NONE);
        up_button.set_tooltip_text ("Move up");
        up_button.clicked.connect (() => { move_box_up (box); });
        hbox.pack_start (up_button, false, false, 0);

        var down_button = new Gtk.Button.from_icon_name ("go-down-symbolic", Gtk.IconSize.BUTTON);
        down_button.set_relief (Gtk.ReliefStyle.NONE);
        down_button.set_tooltip_text ("Move down");
        down_button.clicked.connect (() => { move_box_down (box); });
        hbox.pack_start (down_button, false, false, 0);

        var del_button = new Gtk.Button.from_icon_name ("edit-delete-symbolic", Gtk.IconSize.BUTTON);
        del_button.set_relief (Gtk.ReliefStyle.NONE);
        del_button.set_tooltip_text ("Delete box");
        del_button.clicked.connect (() => {
            var doc = _document;
            if (doc != null) {
                if (canvas != null && canvas.get_selected_box () == box) {
                    canvas.select_box (null);
                }
                box.selected = false;
                doc.boxes.remove (box);
                doc.mark_boxes_changed ();
            }
        });
        hbox.pack_end (del_button, false, false, 0);

        row.add (hbox);
        return row;
    }

    private void move_box_up (CropBox box) {
        var doc = _document;
        if (doc == null) return;
        
        int index = -1;
        for (int i = 0; i < doc.boxes.length; i++) {
            if (doc.boxes[i] == box) {
                index = i;
                break;
            }
        }
        
        if (index > 0) {
            var other = doc.boxes[index - 1];
            doc.boxes[index - 1] = box;
            doc.boxes[index] = other;
            doc.mark_boxes_changed ();
        }
    }

    private void move_box_down (CropBox box) {
        var doc = _document;
        if (doc == null) return;
        
        int index = -1;
        for (int i = 0; i < doc.boxes.length; i++) {
            if (doc.boxes[i] == box) {
                index = i;
                break;
            }
        }
        
        if (index >= 0 && index < doc.boxes.length - 1) {
            var other = doc.boxes[index + 1];
            doc.boxes[index + 1] = box;
            doc.boxes[index] = other;
            doc.mark_boxes_changed ();
        }
    }

    private void on_row_selected (Gtk.ListBoxRow? row) {
        if (row == null || canvas == null) {
            return;
        }
        var box = row.get_data<CropBox> ("crop-box");
        if (box != null && canvas.get_selected_box () != box) {
            canvas.select_box (box);
        }
    }

    private void sync_row_selection (CropBox? selected) {
        if (selected == null) {
            list_box.unselect_all ();
            return;
        }

        var children = list_box.get_children ();
        foreach (var child in children) {
            var row = child as Gtk.ListBoxRow;
            if (row != null) {
                var box = row.get_data<CropBox> ("crop-box");
                if (box == selected) {
                    list_box.select_row (row);
                    break;
                }
            }
        }
    }
}

}
