namespace CropPack {

public class Application : Gtk.Application {

    private MainWindow? window = null;

    public Application () {
        Object (
            application_id: "io.github.croppack.CropPack",
            flags: ApplicationFlags.HANDLES_OPEN
        );
    }

    private void ensure_window () {
        if (window == null) {
            window = new MainWindow (this);
            window.destroy.connect (() => { window = null; });
        }
        window.present ();
    }

    protected override void activate () {
        ensure_window ();
    }

    protected override void open (GLib.File[] files, string hint) {
        ensure_window ();

        var win = window;
        if (win == null) {
            return;
        }

        foreach (var file in files) {
            var path = file.get_path ();
            if (path != null && path.down ().has_suffix (".crop")) {
                win.open_project (path);
            } else {
                win.open_file (file);
            }
        }
    }
}

}
