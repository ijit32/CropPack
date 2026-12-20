croppack_sources = files(
  'main.vala',
  'Application.vala',
  'MainWindow.vala',
  'DocumentView.vala',
  'ImageDocument.vala',
  'CropBox.vala',
  'CropCanvas.vala',
  'PreviewPane.vala',
  'BoxListPane.vala',
  'Compositor.vala',
  'UndoStack.vala',
)

croppack_resources = gnome.compile_resources(
  'croppack-resources',
  'resources/CropPack.gresource.xml',
  source_dir: 'resources',
  c_name: 'croppack',
)

executable('croppack',
  croppack_sources,
  croppack_resources,
  dependencies: [gtk_dep, gdk_pixbuf_dep, json_glib_dep, m_dep],
  vala_args: ['--target-glib=2.50'],
  install: true,
)
