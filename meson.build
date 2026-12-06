project('croppack', ['vala', 'c'],
  version: '0.1.0',
  license: 'GPL-3.0-or-later',
  meson_version: '>=0.59.0',
  default_options: [
    'warning_level=2',
    'buildtype=debugoptimized',
  ])

gnome = import('gnome')
cc = meson.get_compiler('c')

gtk_dep = dependency('gtk+-3.0', version: '>=3.24')
gdk_pixbuf_dep = dependency('gdk-pixbuf-2.0', version: '>=2.40')
json_glib_dep = dependency('json-glib-1.0', version: '>=1.6')
m_dep = cc.find_library('m', required: false)

subdir('src')

install_data('data' / 'io.github.croppack.CropPack.desktop',
  install_dir: get_option('datadir') / 'applications')

install_data('data' / 'io.github.croppack.CropPack.appdata.xml',
  install_dir: get_option('datadir') / 'metainfo')

install_data('data' / 'icons' / 'hicolor' / 'scalable' / 'apps' / 'io.github.croppack.CropPack.svg',
  install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'scalable' / 'apps')
