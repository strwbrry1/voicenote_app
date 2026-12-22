import 'dart:isolate';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import 'model_manager.dart';

class SherpaOnnxEngine {
  SherpaOnnxEngine({ModelManager? modelManager})
    : _modelManager = modelManager ?? ModelManager();

  final ModelManager _modelManager;

  Future<String> recognizeTestAudio() async {
    final paths = await _modelManager.prepareModel();
    final audioPath = await _modelManager.prepareTestAudio();

    // Native model loading and decoding run in a background isolate.
    // sherpa-onnx bindings must be initialized separately in that isolate.
    return Isolate.run(
      () => _recognizeInBackground(
        encoderPath: paths.encoderPath,
        decoderPath: paths.decoderPath,
        joinerPath: paths.joinerPath,
        tokensPath: paths.tokensPath,
        audioPath: audioPath,
      ),
    );
  }

  Future<String> recognizeFile(String audioPath) async {
    final paths = await _modelManager.prepareModel();

    return Isolate.run(
      () => _recognizeInBackground(
        encoderPath: paths.encoderPath,
        decoderPath: paths.decoderPath,
        joinerPath: paths.joinerPath,
        tokensPath: paths.tokensPath,
        audioPath: audioPath,
      ),
    );
  }
}

Future<String> _recognizeInBackground({
  required String encoderPath,
  required String decoderPath,
  required String joinerPath,
  required String tokensPath,
  required String audioPath,
}) async {
  await sherpa_onnx.initBindingsAsync();

  final modelConfig = sherpa_onnx.OfflineModelConfig(
    transducer: sherpa_onnx.OfflineTransducerModelConfig(
      encoder: encoderPath,
      decoder: decoderPath,
      joiner: joinerPath,
    ),
    tokens: tokensPath,
    numThreads: 2,
    debug: false,
    provider: 'cpu',
  );

  final recognizerConfig = sherpa_onnx.OfflineRecognizerConfig(
    feat: const sherpa_onnx.FeatureConfig(sampleRate: 16000, featureDim: 80),
    model: modelConfig,
  );

  final recognizer = sherpa_onnx.OfflineRecognizer(recognizerConfig);
  sherpa_onnx.OfflineStream? stream;

  try {
    final wave = sherpa_onnx.readWave(audioPath);
    if (wave.samples.isEmpty) {
      throw FormatException('WAV-файл не содержит аудиоданных.');
    }

    stream = recognizer.createStream();
    stream.acceptWaveform(samples: wave.samples, sampleRate: wave.sampleRate);

    recognizer.decode(stream);
    return recognizer.getResult(stream).text.trim();
  } finally {
    stream?.free();
    recognizer.free();
  }
}
