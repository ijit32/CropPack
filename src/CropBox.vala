namespace CropPack {

/**
 * A rectangular crop region in source-image pixel coordinates.
 * Coordinates are always image-space, never widget-space.
 */
public class CropBox {

    public int x;
    public int y;
    public int w;
    public int h;

    /** Locked aspect ratio (w / h). 0.0 means free-form. */
    public double aspect;

    public bool selected;

    public CropBox (int x = 0, int y = 0, int w = 0, int h = 0) {
        this.x = x;
        this.y = y;
        this.w = w;
        this.h = h;
        this.aspect = 0.0;
        this.selected = false;
    }

    public CropBox copy () {
        var box = new CropBox (x, y, w, h);
        box.aspect = aspect;
        box.selected = selected;
        return box;
    }

    public bool equals (CropBox other) {
        return x == other.x
            && y == other.y
            && w == other.w
            && h == other.h
            && aspect == other.aspect
            && selected == other.selected;
    }

    public int right { get { return x + w; } }
    public int bottom { get { return y + h; } }
}

}
