import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Use the SDK that resolved this app, including on case-sensitive filesystems.
/// Optional fonts belong to the screenshot runner, never the Android package.
Future<void> loadScreenFonts() async {
  final config =
      jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
          as Map<String, dynamic>;
  final sdk = Directory.fromUri(Uri.parse(config['flutterRoot'] as String));
  final fonts = sdk.uri.resolve('bin/cache/artifacts/material_fonts/');

  Future<void> load(String family, List<File> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('Roboto', [
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black'])
      File.fromUri(fonts.resolve('Roboto-$weight.ttf')),
  ]);
  await load('MaterialIcons', [
    File.fromUri(fonts.resolve('MaterialIcons-Regular.otf')),
  ]);

  for (final (family, variable, windows, linux) in [
    (
      'EmojiFallback',
      'MESA_EMOJI_FONT',
      'seguiemj.ttf',
      'noto/NotoColorEmoji.ttf',
    ),
    (
      'ArabicFallback',
      'MESA_ARABIC_FONT',
      'segoeui.ttf',
      'dejavu/DejaVuSans.ttf',
    ),
  ]) {
    final path =
        Platform.environment[variable] ??
        (Platform.isWindows
            ? '${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/$windows'
            : '/usr/share/fonts/truetype/$linux');
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError('Set $variable to a local TrueType font. Missing $path');
    }
    await load(family, [file]);
  }
}
