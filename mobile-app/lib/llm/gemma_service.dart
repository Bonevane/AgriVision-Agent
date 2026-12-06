import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart' show liteRtLmConstrainedDecoding;
import 'package:path_provider/path_provider.dart';

import 'resumable_downloader.dart';

/// Wraps on-device Gemma inference via LiteRT-LM.
///
/// Call [FlutterGemma.initialize] with the LiteRtLmEngine once in main()
/// before using this class. The model is downloaded once and cached on-device:
/// the team's text-only lite build of Gemma 4 E2B-it (1.14 GB; Google's file is
/// 2.59 GB), with vision/audio, unused decoder graphs and most of the
/// vocabulary removed (78,457 tokens kept). Same answers on the Advisor tests,
/// 1.35 GB less app memory on a Pixel 9 Pro. How it was made and measured:
/// gemma-shrink/ and https://huggingface.co/AgriVision-Agent/gemma-4-E2B-it-lite-litert-lm
class GemmaService {
  static const _modelFileName = 'gemma-4-E2B-it-lite.litertlm';

  /// Exact size and SHA-256 of the published file. The size rejects a
  /// truncated file on disk (without it, a partial download renamed into place
  /// is installed on every launch and fails at FFI init rather than
  /// re-downloading); the hash is checked once, right after a download.
  static const _expectedBytes = 1142376048;
  static const _expectedSha256 = '6c9e8709e99e484782b7fbd6e09235e785f6570523c6136b04a7cc6f14618868';
  static const modelUrl =
      'https://huggingface.co/AgriVision-Agent/gemma-4-E2B-it-lite-litert-lm/resolve/$_modelRevision/$_modelFileName';

  /// The repo commit the file was published in, so a later push to the repo
  /// can't change what an installed app downloads.
  static const _modelRevision = '17c7a5a12adbb01b0c747798352f6d66122f053c';

  /// Files earlier app versions downloaded (Google's full checkpoint); deleted
  /// once the current model is in place, to give the space back.
  static const _oldFileNames = ['gemma-4-E2B-it.litertlm'];

  /// Research builds only: an absolute path to another .litertlm on the phone
  /// (for example a trimmed one pushed with adb to the app's external files
  /// folder), used instead of the downloaded checkpoint. Set with
  /// `--dart-define=GEMMA_MODEL_PATH=/storage/emulated/0/Android/data/<app id>/files/x.litertlm`.
  static const overridePath = String.fromEnvironment('GEMMA_MODEL_PATH');

  InferenceChat? _chat;

  /// Downloads the model with real HTTP Range-based resume instead of
  /// flutter_gemma's built-in downloader — that downloader deliberately
  /// disables pause/resume for any huggingface.co URL
  /// (`allowPause = !isHuggingFaceUrl`, no public override), so combined
  /// with a hard connection timeout, a multi-GB HF download restarts from
  /// byte zero on every retry no matter how fast the connection is. This
  /// downloads to local storage ourselves (resuming a partial file across
  /// retries), then hands the finished file to flutter_gemma via
  /// `.fromFile()` instead of `.fromNetwork()`.
  /// Download size, for the warning shown before downloading (UX audit 10.1).
  static const downloadBytes = _expectedBytes;

  /// True when the full model file is already on the phone (no download needed).
  Future<bool> isModelDownloaded() async {
    if (overridePath.isNotEmpty) return File(overridePath).exists();
    final appDir = await getApplicationDocumentsDirectory();
    final f = File('${appDir.path}/downloads/$_modelFileName');
    return await f.exists() && await f.length() == _expectedBytes;
  }

  Future<void> ensureModelInstalled({
    void Function(ResumableDownloadProgress progress)? onProgress,
  }) async {
    // LiteRT-LM's tool-call constrained decoding only accepts Gemma's stock
    // vocabulary; the lite file (and every trimmed file from gemma-shrink/)
    // needs it off. All phone tests of the lite file ran with it off.
    liteRtLmConstrainedDecoding = false;
    if (overridePath.isNotEmpty) {
      if (!await File(overridePath).exists()) throw StateError('GEMMA_MODEL_PATH not found: $overridePath');
      await FlutterGemma.installModel(modelType: ModelType.gemma4, fileType: ModelFileType.litertlm)
          .fromFile(overridePath)
          .install();
      return;
    }
    final appDir = await getApplicationDocumentsDirectory();
    final downloadPath = '${appDir.path}/downloads/$_modelFileName';

    final existing = File(downloadPath);
    if (await existing.exists()) {
      final size = await existing.length();
      if (size != _expectedBytes) {
        // Truncated or corrupt from an earlier interrupted run. Existence
        // alone is not proof of a usable model, and keeping it would make the
        // failure permanent because the download is skipped every time.
        await existing.delete();
      }
    }

    if (!await File(downloadPath).exists()) {
      await ResumableDownloader().download(
        url: modelUrl,
        destinationPath: downloadPath,
        onProgress: onProgress,
      );
      // A wrong file (a proxy's error page saved under the right name, a
      // corrupt resume) would otherwise fail later at FFI init with no hint.
      final digest = await sha256.bind(File(downloadPath).openRead()).first;
      if (digest.toString() != _expectedSha256) {
        await File(downloadPath).delete();
        throw StateError('Downloaded model failed its checksum; it was deleted. Please try again.');
      }
    }
    for (final old in _oldFileNames) {
      for (final f in [File('${appDir.path}/downloads/$old'), File('${appDir.path}/downloads/$old.part')]) {
        if (await f.exists()) await f.delete();
      }
    }

    // Always call install(), even when the file is already on disk — do not
    // gate this on FlutterGemma.isModelInstalled(). flutter_gemma's own
    // active-model restore on a fresh app process only checks its canonical
    // per-model directory (getTargetPath), not the external_paths registry
    // our .fromFile() install uses, so on every cold start the in-memory
    // active model silently stays unset even though isModelInstalled()
    // correctly returns true. install() is safe to call every time: it
    // skips the download when the repository already has the file
    // registered (see inference_installation_builder.dart) and always
    // re-runs setActiveModel(), which is exactly what re-establishes the
    // pointer this process needs.
    //
    // fileType defaults to ModelFileType.task if not set explicitly, even
    // for a .litertlm file — it is NOT inferred from the file extension.
    // Getting this wrong leaves an unusable install: only LiteRtLmEngine is
    // registered (see main.dart) and it can't serve a model tagged
    // ModelFileType.task, so getActiveModel() fails with "No inference
    // engine can handle this model" even though the bytes are on disk.
    //
    // modelType must be gemma4, not gemmaIt, even though this model is also
    // used for the plain (non-agentic) Gemma Chat tab — this is the actual
    // FFI model's bound identity (createChat()'s own modelType param can't
    // override it later), and FfiInferenceModel.createSession() only
    // serializes tools into the native tool-calling grammar
    // `if (modelType == ModelType.gemma4 && tools.isNotEmpty)`. Installed as
    // gemmaIt, WheatAgentService's tools were silently never passed to the
    // native side at all — the model fell back to a legacy JSON-prompt-
    // injection path and its raw tool-call text leaked into chat output
    // instead of being parsed as a FunctionCallResponse.
    await FlutterGemma.installModel(
      modelType: ModelType.gemma4,
      fileType: ModelFileType.litertlm,
    ).fromFile(downloadPath).install();
  }

  Future<void> startChat({int maxTokens = 2048}) async {
    final model = await FlutterGemma.getActiveModel(maxTokens: maxTokens);
    _chat = await model.createChat();
  }

  /// Sends [prompt] (optionally with vision-pipeline context prepended)
  /// and returns the model's full text response.
  Future<String> ask(String prompt) async {
    final chat = _chat;
    if (chat == null) {
      throw StateError('startChat() must be called before ask()');
    }
    await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
    final response = await chat.generateChatResponse();
    if (response is TextResponse) {
      return response.token;
    }
    throw StateError('Expected a text response, got ${response.runtimeType}');
  }

  String buildDiagnosisPrompt({
    required bool isRust,
    required double confidence,
  }) {
    final finding = isRust
        ? 'wheat rust was detected with ${(confidence * 100).toStringAsFixed(1)}% confidence'
        : 'no wheat rust was detected (${(confidence * 100).toStringAsFixed(1)}% confidence in healthy tissue)';
    return 'A vision model just analyzed a wheat leaf image and found: $finding. '
        'Briefly explain what this means for the farmer and, if rust was found, '
        'suggest a general next step. Keep it to 3-4 sentences.';
  }
}
