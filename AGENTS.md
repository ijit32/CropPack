# CropPack — Agent Rules

## Project
- Vala + GTK3 image crop-packing app. App ID `io.github.croppack.CropPack`.
- Build: `meson setup build && meson compile -C build`
- Run: `./build/src/croppack [image]`
- Tests: `tests/run.sh`
- Vala 0.56 + no libgee: use `GLib.GenericArray`, `Gdk.Pixbuf` (not `GdkPixbuf`), `GLib.SignalHandler.disconnect`.

## graphify-fast
- Tool: `~/.local/bin/graphify-fast` (v0.9.130, uv tool). Headless knowledge graph CLI.
- `.vala` not in `CODE_EXTENSIONS`. Repo must have `.graphifyrc` with:
  `language.vala = csharp`
  Else Vala source is skipped and only md/json get indexed.
- C# parser is approximate on Vala (`[GtkChild]`, `construct {}`, `signal` may misparse). Treat graph edges as hints; grep/read for exact `file:line`.
- Build (no API key): `graphify-fast extract . --code-only`
- Build with docs: `graphify-fast extract . --backend gemini|ollama` or use `/graphify`.
- If `graphify-out/graph.json` exists, answer structural questions from it before grepping whole files:
  - `graphify-fast outline <file>`
  - `graphify-fast def <Name>`
  - `graphify-fast callers <Name>`
  - `graphify-fast callees <Name>`
  - `graphify-fast chain <From> <To>`
  - `graphify-fast query "<question>"`
  - `graphify-fast path "<A>" "<B>"`
  - `graphify-fast explain <Node>`
- Refresh after code edits: `graphify-fast update .`
- `graphify-out/` is generated output. Add to `.gitignore` unless sharing graph.
