import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class ModelPaths {
  const ModelPaths({
    required this.encoderPath,
    required this.decoderPath,
    required this.joinerPath,
    required this.tokensPath,
  });

  final String encoderPath;
  final String decoderPath;
  final String joinerPath;
  final String tokensPath;
}

class ModelManager {
  static const String _modelAssetDirectory = 'assets/models/ru_small';

  Future<ModelPaths> prepareModel() async {
    final appDirectory = await getApplicationSupportDirectory();
    final modelDirectory = Directory('${appDirectory.path}/models/ru_small');
    await modelDirectory.create(recursive: true);

    final encoderPath = await _copyAsset(
      '$_modelAssetDirectory/encoder.int8.onnx',
      '${modelDirectory.path}/encoder.int8.onnx',
    );
    final decoderPath = await _copyAsset(
      '$_modelAssetDirectory/decoder.onnx',
      '${modelDirectory.path}/decoder.onnx',
    );
    final joinerPath = await _copyAsset(
      '$_modelAssetDirectory/joiner.int8.onnx',
      '${modelDirectory.path}/joiner.int8.onnx',
    );
    final tokensPath = await _copyAsset(
      '$_modelAssetDirectory/tokens.txt',
      '${modelDirectory.path}/tokens.txt',
    );

    return ModelPaths(
      encoderPath: encoderPath,
      decoderPath: decoderPath,
      joinerPath: joinerPath,
      tokensPath: tokensPath,
    );
  }

  Future<String> prepareTestAudio() async {
    final appDirectory = await getApplicationSupportDirectory();
    final audioDirectory = Directory('${appDirectory.path}/test_audio');
    await audioDirectory.create(recursive: true);

    return _copyAsset(
      'assets/test_audio/1.wav',
      '${audioDirectory.path}/1.wav',
    );
  }

  Future<String> _copyAsset(String assetPath, String destinationPath) async {
    final destinationFile = File(destinationPath);

    if (await destinationFile.exists() &&
        await destinationFile.length() > 0) {
      return destinationFile.path;
    }

    final byteData = await rootBundle.load(assetPath);
    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );

    await destinationFile.parent.create(recursive: true);
    await destinationFile.writeAsBytes(bytes, flush: true);

    return destinationFile.path;
  }
}
