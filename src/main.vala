int main (string[] args) {
    Gtk.init (ref args);

    var app = new CropPack.Application ();
    return app.run (args);
}
