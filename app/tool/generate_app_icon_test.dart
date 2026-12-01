// Draws the BNP Scorer logo as the app icon, the notification icon, the
// splash mark and the website's icons, and writes them into the Android
// project, the iOS project's AppIcon set and site/img.
// Not part of the test suite (it lives outside test/). Regenerate after
// changing the art with:
//
//   cd app && flutter test tool/generate_app_icon_test.dart
//
// The art itself is `paintLogo` in lib/widgets/logo_mark.dart, which the app
// also uses for its headers; this file only picks sizes and layers and writes
// the files.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bnp_scorer/widgets/logo_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _res = 'android/app/src/main/res';

/// Android density buckets and their pixels per dp.
const _densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};

/// Writes a PNG under the Android res folder, or wherever [path] points if it
/// starts with `../`.
Future<void> _write(String path, int size, void Function(Canvas canvas) draw, {double cornerRadius = 0}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (cornerRadius > 0) {
    canvas.clipRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Radius.circular(cornerRadius),
    ));
  }
  draw(canvas);
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(path.startsWith('../') ? path : '$_res/$path')..createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  // ignore: avoid_print
  print('wrote $path (${size}px)');
}

const _iosIcons = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';

/// The iOS app icon at every size its Contents.json lists: the full logo on
/// night, square (iOS rounds the corners), and with no alpha channel, which
/// App Store uploads refuse.
Future<void> _writeIosIcons() async {
  final contents = jsonDecode(File('$_iosIcons/Contents.json').readAsStringSync()) as Map<String, Object?>;
  final written = <String>{};
  for (final entry in (contents['images']! as List<Object?>).cast<Map<String, Object?>>()) {
    final filename = entry['filename'] as String?;
    if (filename == null || !written.add(filename)) continue;
    final points = double.parse((entry['size']! as String).split('x').first);
    final scale = double.parse((entry['scale']! as String).replaceAll('x', ''));
    final size = (points * scale).round();
    final recorder = ui.PictureRecorder();
    paintLogo(Canvas(recorder), size / 72, LogoLayer.full, crop: logoSafeZone);
    final image = await recorder.endRecording().toImage(size, size);
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    File('$_iosIcons/$filename').writeAsBytesSync(rgbPng(rgba!.buffer.asUint8List(), size, size));
    // ignore: avoid_print
    print('wrote ios $filename (${size}px)');
  }
}

/// A PNG of colour type 2 (RGB, 8 bits, no alpha) from RGBA pixels; any
/// see-through edge ends up over black, as the pixels come premultiplied.
Uint8List rgbPng(Uint8List rgba, int width, int height) {
  final rows = BytesBuilder();
  for (var y = 0; y < height; y++) {
    rows.addByte(0); // No filter.
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      rows.add([rgba[i], rgba[i + 1], rgba[i + 2]]);
    }
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // Bits per channel.
    ..setUint8(9, 2); // Colour type: RGB.
  final png = BytesBuilder()
    ..add([137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_chunk('IHDR', header.buffer.asUint8List()))
    ..add(_chunk('IDAT', Uint8List.fromList(zlib.encode(rows.takeBytes()))))
    ..add(_chunk('IEND', Uint8List(0)));
  return png.takeBytes();
}

Uint8List _chunk(String type, Uint8List data) {
  final typed = Uint8List.fromList([...ascii.encode(type), ...data]);
  final out = ByteData(12 + data.length)..setUint32(0, data.length);
  final bytes = out.buffer.asUint8List()..setRange(4, 4 + typed.length, typed);
  out.setUint32(8 + data.length, _crc32(typed));
  return bytes;
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(Uint8List bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}

void main() {
  testWidgets('generate the app icon and splash', (tester) async {
    await tester.runAsync(() async {
      for (final MapEntry(key: bucket, value: px) in _densities.entries) {
        // Adaptive layers: 108 dp each.
        final layerSize = (108 * px).round();
        for (final (name, layer) in [
          ('ic_launcher_background', LogoLayer.background),
          ('ic_launcher_foreground', LogoLayer.foreground),
          ('ic_launcher_monochrome', LogoLayer.monochrome),
        ]) {
          await _write('mipmap-$bucket/$name.png', layerSize, (c) => paintLogo(c, px, layer));
        }
        // Notification icon (match reminders): 24 dp, the white ball with
        // its letters cut out, which Android tints with the brand green.
        final status = (24 * px).round();
        await _write(
          'drawable-$bucket/ic_stat_bnp.png',
          status,
          (c) => paintLogo(c, status / 72, LogoLayer.monochrome, crop: logoSafeZone),
        );
        // Older launchers: 48 dp, the safe zone only, with rounded corners.
        final legacy = (48 * px).round();
        await _write(
          'mipmap-$bucket/ic_launcher.png',
          legacy,
          (c) => paintLogo(c, legacy / 72, LogoLayer.full, crop: logoSafeZone),
          cornerRadius: legacy * 0.22,
        );
      }

      // The website: the ball alone for the favicon and the header mark
      // (icon-64) and the link preview (logo, tool/build_site_assets.py),
      // and on night with rounded corners for the touch icon (icon-512).
      for (final (name, size) in [('icon-64', 64), ('logo', 512)]) {
        await _write(
          '../site/img/$name.png',
          size,
          (c) => paintLogo(c, size / 72, LogoLayer.foreground, crop: logoSafeZone),
        );
      }
      await _write(
        '../site/img/icon-512.png',
        512,
        (c) => paintLogo(c, 512 / 72, LogoLayer.full, crop: logoSafeZone),
        cornerRadius: 512 * 0.22,
      );

      // Splash: Android 12+ shows a 288 dp icon whose middle 192 dp circle is
      // visible, which is exactly the safe zone scaled up. One xxxhdpi image.
      const splash = 288 * 4;
      await _write('drawable-xxxhdpi/splash_icon.png', splash, (c) => paintLogo(c, splash / 108, LogoLayer.foreground));

      await _writeIosIcons();
    });
  });
}
