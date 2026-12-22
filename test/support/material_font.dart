import 'dart:io';

/// Where the Material Icons font lives, found rather than assumed.
///
/// These tests load the icon font so an icon draws instead of an empty box. The path used to be
/// written out in full (`~/alsrori/flutter335/bin/cache/...`), which made every one of them fail on
/// any machine whose Flutter lives somewhere else - a test that cannot start is a test that is not
/// there. The order here is: FLUTTER_ROOT, then the `flutter` on PATH, then any Flutter installed
/// under the home directory, newest path that actually has the file.
/// The directory the icon font lives in, for a test that loads more than one file from it.
String materialFontsDir() {
  final file = materialIconsFontPath();
  final cut = file.lastIndexOf('/');
  return cut == -1 ? file : file.substring(0, cut);
}

String materialIconsFontPath() {
  const tail = 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final candidates = <String>[];

  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) candidates.add('$root/$tail');

  final which = Process.runSync('which', ['flutter'], runInShell: true);
  if (which.exitCode == 0) {
    final bin = '${which.stdout}'.trim();
    if (bin.isNotEmpty) {
      final dir = File(bin).parent.path; // .../flutter/bin
      candidates.add('${Directory(dir).parent.path}/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    }
  }

  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    final installs = Directory('$home/alsrori');
    if (installs.existsSync()) {
      for (final entry in installs.listSync()) {
        if (entry is Directory) candidates.add('${entry.path}/$tail');
      }
    }
    candidates.add('$home/flutter/$tail');
  }

  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  /* nothing found: the first candidate is returned so the failure names the path that was tried */
  return candidates.isEmpty ? tail : candidates.first;
}
