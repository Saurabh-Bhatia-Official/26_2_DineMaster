import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ResponsiveTestAssetBundle extends CachingAssetBundle {
  static const _logoPath = 'assets/images/logo.jpg';
  static final _manifest = const StandardMessageCodec().encodeMessage({
    _logoPath: [
      {'asset': _logoPath, 'dpr': null},
    ],
  })!;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') return _manifest;
    if (key == _logoPath) {
      return ByteData.sublistView(await File(key).readAsBytes());
    }
    throw FlutterError('Test asset not found: $key');
  }
}
