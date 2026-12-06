namespace CropPack {

/**
 * Right panel top widget: live composited output preview.
 * Debounces updates via a 50ms idle source.
 */
public class PreviewPane : Gtk.Box {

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
                boxes_handler = _document.boxes_changed.connect (schedule_refresh);
            }
            refresh_now ();
        }
    }

    private ulong boxes_handler = 0;
    private Gtk.Image image_widget;
    private Gtk.Label empty_label;
    private uint refresh_idle_id = 0;
    private bool align_left = true;

    public PreviewPane () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);

        var scrolled = new Gtk.ScrolledWindow (null, null);
        scrolled.set_policy (Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC);
        scrolled.vexpand = true;
        scrolled.hexpand = true;

        var overlay = new Gtk.Overlay ();
        image_widget = new Gtk.Image ();
        image_widget.set_halign (Gtk.Align.CENTER);
        image_widget.set_valign (Gtk.Align.CENTER);
        overlay.add (image_widget);

        empty_label = new Gtk.Label ("Preview appears here");
        empty_label.set_halign (Gtk.Align.CENTER);
        empty_label.set_valign (Gtk.Align.CENTER);
        empty_label.get_style_context ().add_class ("dim-label");
        overlay.add_overlay (empty_label);

        scrolled.add (overlay);
        pack_start (scrolled, true, true, 0);

        size_allocate.connect (() => {
            schedule_refresh ();
        });
    }

    public void set_align_left (bool left) {
        if (align_left != left) {
            align_left = left;
            refresh_now ();
        }
    }

    private void schedule_refresh () {
        if (refresh_idle_id != 0) {
            return;
        }
        refresh_idle_id = Idle.add (() => {
            refresh_idle_id = 0;
            refresh_now ();
            return false;
        });
    }

    private void refresh_now () {
        var doc = _document;
        if (doc == null || doc.boxes.length == 0) {
            image_widget.clear ();
            empty_label.show ();
            return;
        }

        bool is_jpeg = doc.source_format == "jpeg";
        // Target max pixels for live preview widget (~2 million pixels max)
        var pixbuf = Compositor.compose (doc.pixbuf, doc.boxes, align_left, is_jpeg, 2000000);
        if (pixbuf != null) {
            image_widget.set_from_pixbuf (pixbuf);
            empty_label.hide ();
        } else {
            image_widget.clear ();
            empty_label.show ();
        }
    }
}

}
