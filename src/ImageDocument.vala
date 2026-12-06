namespace CropPack {

/**
 * An opened image plus everything derived from it.
 * Owns the source pixbuf; crop boxes live in the window.
 */
public class ImageDocument : Object {

    public Gdk.Pixbuf pixbuf { get; private set; }
    public GLib.File file { get; private set; }

    /** "png", "jpeg", or "" when the format cannot be saved by GdkPixbuf. */
    public string source_format { get; private set; }

    public bool dirty { get; set; default = false; }

    /** Crop regions in output order. Owned by the document so the canvas,
     *  sidebar, preview and save path all see the same list. */
    public GLib.GenericArray<CropBox> boxes { get; private set; }

    public signal void boxes_changed ();

    public ImageDocument (GLib.File file, Gdk.Pixbuf pixbuf, string source_format) {
        this.file = file;
        this.pixbuf = pixbuf;
        this.source_format = source_format;
        this.boxes = new GLib.GenericArray<CropBox> ();
    }

    /** Call after any mutation of the box list or a box's geometry. */
    public void mark_boxes_changed () {
        dirty = true;
        boxes_changed ();
    }

    public int box_count { get { return (int) boxes.length; } }

    public static ImageDocument from_file (GLib.File file) throws GLib.Error {
        var path = file.get_path ();
        if (path == null) {
            throw new GLib.FileError.NOENT ("Only local files can be opened");
        }

        var pixbuf = new Gdk.Pixbuf.from_file (path);
        return new ImageDocument (file, pixbuf, detect_format (path));
    }

    public int width { get { return pixbuf.get_width (); } }
    public int height { get { return pixbuf.get_height (); } }

    public string display_name { owned get { return file.get_basename (); } }

    public string base_name {
        owned get {
            var name = file.get_basename ();
            var dot = name.last_index_of_char ('.');
            return dot > 0 ? name.substring (0, dot) : name;
        }
    }

    private static string detect_format (string path) {
        var lower = path.down ();
        if (lower.has_suffix (".png")) {
            return "png";
        }
        if (lower.has_suffix (".jpg") || lower.has_suffix (".jpeg")) {
            return "jpeg";
        }
        return "";
    }
}

}
