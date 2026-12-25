import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/app_version.dart';

void main() {
  test('the version shown in the app is the version in pubspec', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'), orElse: () => '');
    expect(line, isNotEmpty, reason: 'pubspec has no version line');
    final v = line.split(':').last.trim(); // 2.2.106+3106
    final parts = v.split('+');
    expect(parts.first, kAppVersion);
    expect(parts.length > 1 ? parts[1] : '', kAppBuild);
  });
}
