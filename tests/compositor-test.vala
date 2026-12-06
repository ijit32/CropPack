namespace CropPack {

/**
 * Headless checks for Compositor. No display required.
 * Build: meson test -C build (or run ./build/tests/compositor-test).
 */
public class CompositorTest {

    private static int failures = 0;

    private static void check (bool ok, string message) {
        if (ok) {
            stdout.printf ("ok    %s\n", message);
        } else {
            stderr.printf ("FAIL  %s\n", message);
            failures++;
        }
    }

    private static void get_rgba (Gdk.Pixbuf pixbuf, int x, int y,
                                  out uint8 r, out uint8 g, out uint8 b, out uint8 a) {
        unowned uint8[] data = pixbuf.get_pixels ();
        int channels = pixbuf.get_n_channels ();
        int offset = y * pixbuf.get_rowstride () + x * channels;

        r = data[offset];
        g = data[offset + 1];
        b = data[offset + 2];
        a = channels == 4 ? data[offset + 3] : 255;
    }

    public static int main (string[] args) {
        // Source: 100x80 opaque red.
        var source = new Gdk.Pixbuf (Gdk.Colorspace.RGB, true, 8, 100, 80);
        source.fill ((uint32) 0xff0000ff);

        var boxes = new GLib.GenericArray<CropBox> ();
        boxes.add (new CropBox (10, 10, 30, 20));   // narrow
        boxes.add (new CropBox (40, 30, 60, 15));   // widest, flush to source edge

        int out_w;
        int out_h;
        Compositor.measure (boxes, source.get_width (), source.get_height (),
                            out out_w, out out_h);
        check (out_w == 60 && out_h == 35, "measure: 60x35 (got %dx%d)".printf (out_w, out_h));

        // ---- left aligned, transparent padding ---------------------
        var left = Compositor.compose (source, boxes, true, false);
        check (left != null, "compose left returns a pixbuf");
        if (left != null) {
            check (left.get_width () == 60 && left.get_height () == 35,
                   "left: 60x35 output");

            uint8 r, g, b, a;
            get_rgba (left, 0, 0, out r, out g, out b, out a);
            check (r > 200 && a == 255, "left: crop pixel at 0,0 is opaque red");

            get_rgba (left, 59, 0, out r, out g, out b, out a);
            check (a == 0, "left: right of narrow crop is transparent");

            get_rgba (left, 59, 34, out r, out g, out b, out a);
            check (r > 200 && a == 255, "left: wide crop fills last row to the edge");
        }

        // ---- right aligned, transparent padding --------------------
        var right = Compositor.compose (source, boxes, false, false);
        if (right != null) {
            uint8 r, g, b, a;
            get_rgba (right, 0, 0, out r, out g, out b, out a);
            check (a == 0, "right: left of narrow crop is transparent");

            get_rgba (right, 59, 0, out r, out g, out b, out a);
            check (r > 200 && a == 255, "right: narrow crop sits flush right");
        } else {
            check (false, "compose right returns a pixbuf");
        }

        // ---- white background for JPEG -----------------------------
        var white = Compositor.compose (source, boxes, false, true);
        if (white != null) {
            uint8 r, g, b, a;
            get_rgba (white, 0, 0, out r, out g, out b, out a);
            check (r == 255 && g == 255 && b == 255 && a == 255,
                   "jpeg: padding is opaque white");
        } else {
            check (false, "compose white returns a pixbuf");
        }

        // ---- preview downscale budget ------------------------------
        var small = Compositor.compose (source, boxes, true, false, 500);
        if (small != null) {
            int64 pixels = (int64) small.get_width () * small.get_height ();
            check (pixels <= 500, "preview: scaled within 500 px budget (got %lld)".printf (pixels));
            check (small.get_width () < 60, "preview: actually downscaled");
        } else {
            check (false, "compose scaled returns a pixbuf");
        }

        // ---- empty input -------------------------------------------
        var empty = new GLib.GenericArray<CropBox> ();
        check (Compositor.compose (source, empty, true, false) == null,
               "empty box list returns null");

        if (failures == 0) {
            stdout.printf ("\nall compositor checks passed\n");
            return 0;
        }
        stderr.printf ("\n%d compositor check(s) failed\n", failures);
        return 1;
    }
}

}
