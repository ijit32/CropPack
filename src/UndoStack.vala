namespace CropPack {

/**
 * Snapshot-based undo/redo stack for crop box state.
 */
public class UndoStack : Object {

    public struct Snapshot {
        public GLib.GenericArray<CropBox> boxes;
        public CropBox? selected_box;
    }

    private GLib.GenericArray<Snapshot?> history;
    private int current_index = -1;
    private bool in_undo_redo = false;

    public signal void state_changed ();

    public UndoStack () {
        history = new GLib.GenericArray<Snapshot?> ();
    }

    public bool can_undo { get { return current_index > 0; } }
    public bool can_redo { get { return current_index < (int) history.length - 1; } }

    public void push_snapshot (GLib.GenericArray<CropBox> boxes, CropBox? selected) {
        if (in_undo_redo) {
            return;
        }

        // Truncate any redo history
        while (history.length > current_index + 1) {
            history.remove_index (history.length - 1);
        }

        var copy_boxes = new GLib.GenericArray<CropBox> ();
        CropBox? copy_selected = null;

        for (int i = 0; i < boxes.length; i++) {
            var b = boxes[i].copy ();
            copy_boxes.add (b);
            if (boxes[i] == selected) {
                copy_selected = b;
            }
        }

        Snapshot snap = { copy_boxes, copy_selected };
        history.add (snap);
        current_index++;

        state_changed ();
    }

    public Snapshot? undo () {
        if (!can_undo) {
            return null;
        }
        in_undo_redo = true;
        current_index--;
        var snap = history[current_index];
        in_undo_redo = false;
        state_changed ();
        return snap;
    }

    public Snapshot? redo () {
        if (!can_redo) {
            return null;
        }
        in_undo_redo = true;
        current_index++;
        var snap = history[current_index];
        in_undo_redo = false;
        state_changed ();
        return snap;
    }

    public void clear () {
        history.remove_range (0, history.length);
        current_index = -1;
        state_changed ();
    }
}

}
