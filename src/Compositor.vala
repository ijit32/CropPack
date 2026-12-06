namespace CropPack {

/**
 * Stacks crop boxes vertically into one output image.
 *
 * Output width  = widest (clamped) box.
 * Output height = sum of clamped box heights, zero gaps.
 * Narrower boxes are padded on the left (align_left) or right.
 */
public class Compositor {

    /** Computes the output size without rasterising anything. */
    public static void measure (GLib.GenericArray<CropBox> boxes,
                                int source_w,
                                int source_h,
                                out int width,
                                out int height) {
        width = 0;
        height = 0;

        for (int i = 0; i < boxes.length; i++) {
            var box = boxes[i];
            int x0 = int.max (0, box.x);
            int y0 = int.max (0, box.y);
            int x1 = int.min (source_w, box.x + box.w);
            int y1 = int.min (source_h, box.y + box.h);
            int w = x1 - x0;
            int h = y1 - y0;

            if (w <= 0 || h <= 0) {
                continue;
            }

            width = int.max (width, w);
            height += h;
        }
    }

    /**
     * Rasterises the stack.
     *
     * @param max_pixels when > 0, the result is uniformly downscaled so it
     *                   does not exceed this pixel budget (used for the
     *                   live preview; pass 0 for full resolution).
     * @return null when there is nothing to compose.
     */
    public static Gdk.Pixbuf? compose (Gdk.Pixbuf source,
                                       GLib.GenericArray<CropBox> boxes,
                                       bool align_left,
                                       bool white_background,
                                       int max_pixels = 0) {
        if (boxes.length == 0) {
            return null;
        }

        int source_w = source.get_width ();
        int source_h = source.get_height ();

        int out_w;
        int out_h;
        measure (boxes, source_w, source_h, out out_w, out out_h);

        if (out_w <= 0 || out_h <= 0) {
            return null;
        }

        double scale = 1.0;
        if (max_pixels > 0) {
            int64 total = (int64) out_w * (int64) out_h;
            if (total > max_pixels) {
                scale = Math.sqrt ((double) max_pixels / (double) total);
            }
        }

        int canvas_w = int.max (1, (int) Math.round (out_w * scale));
        int canvas_h = int.max (1, (int) Math.round (out_h * scale));

        // Rounding can push the product a hair over the budget; shave pixels
        // until it fits (never below 1x1).
        if (max_pixels > 0) {
            while ((int64) canvas_w * (int64) canvas_h > max_pixels
                   && canvas_w > 1 && canvas_h > 1) {
                if (canvas_w >= canvas_h) {
                    canvas_w--;
                } else {
                    canvas_h--;
                }
            }
        }

        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, canvas_w, canvas_h);
        var cr = new Cairo.Context (surface);

        // Opaque white for JPEG targets, transparent otherwise.
        cr.set_operator (Cairo.Operator.SOURCE);
        if (white_background) {
            cr.set_source_rgb (1.0, 1.0, 1.0);
        } else {
            cr.set_source_rgba (0.0, 0.0, 0.0, 0.0);
        }
        cr.paint ();
        cr.set_operator (Cairo.Operator.OVER);

        int cursor_y = 0;

        for (int i = 0; i < boxes.length; i++) {
            var box = boxes[i];

            int x0 = int.max (0, box.x);
            int y0 = int.max (0, box.y);
            int x1 = int.min (source_w, box.x + box.w);
            int y1 = int.min (source_h, box.y + box.h);
            int w = x1 - x0;
            int h = y1 - y0;

            if (w <= 0 || h <= 0) {
                continue;
            }

            int dest_w = int.max (1, (int) Math.round (w * scale));
            int dest_h = int.max (1, (int) Math.round (h * scale));
            int dest_x = align_left ? 0 : canvas_w - dest_w;

            var sub = new Gdk.Pixbuf.subpixbuf (source, x0, y0, w, h);

            cr.save ();
            cr.rectangle (dest_x, cursor_y, dest_w, dest_h);
            cr.clip ();
            cr.translate (dest_x, cursor_y);
            cr.scale ((double) dest_w / (double) w, (double) dest_h / (double) h);
            Gdk.cairo_set_source_pixbuf (cr, sub, 0, 0);
            cr.paint ();
            cr.restore ();

            cursor_y += dest_h;
        }

        return Gdk.pixbuf_get_from_surface (surface, 0, 0, canvas_w, canvas_h);
    }
}

}
