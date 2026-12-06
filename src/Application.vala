namespace CropPack {

public class Application : Gtk.Application {

    public Application () {
        Object (
            application_id: "io.github.croppack.CropPack",
            flags: ApplicationFlags.HANDLES_OPEN
        );
    }

    protected override void activate () {
        var window = new MainWindow (this);
        window.present ();
    }

    protected override void open (GLib.File[] files, string hint) {
        var window = new MainWindow (this);
        window.present ();

        if (files.length > 0) {
            window.open_file (files[0]);
        }
    }
}

}
