import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:http/http.dart' as http;

import '../models/recipe.dart';

/// Calm progress phases surfaced during recipe import.
enum ImportStage {
  readingTranscript('Reading link...'),
  extractingIngredients('Extracting ingredients...'),
  mappingTimestamps('Structuring steps...');

  final String label;
  const ImportStage(this.label);
}

/// Thrown when a URL is invalid, does not contain a recipe, or extraction fails.
/// The Import sheet catches this, highlights the input in red, preserves input,
/// and displays a clear inline error — never generating a fake recipe.
class RecipeImportException implements Exception {
  final String message;
  final String? technicalDetail;
  final bool isInvalidUrl;
  final bool suggestPasteText;

  const RecipeImportException(
    this.message, {
    this.technicalDetail,
    this.isInvalidUrl = false,
    this.suggestPasteText = true,
  });

  @override
  String toString() => message;
}

class ExtractedVideoContext {
  final String url;
  final RecipeSourceType sourceType;
  final String titleHint;
  final String creatorHint;
  final String? thumbnailUrl;
  final String transcriptText;
  final String captionText;

  const ExtractedVideoContext({
    required this.url,
    required this.sourceType,
    required this.titleHint,
    required this.creatorHint,
    this.thumbnailUrl,
    required this.transcriptText,
    required this.captionText,
  });
}

class RecipeImportResult {
  final Recipe recipe;
  final bool usedLiveGemini;
  final bool usedBackendExtractor;
  final bool wasPlatformBlocked;
  final String? modelUsed;
  final String statusNote;

  const RecipeImportResult({
    required this.recipe,
    required this.usedLiveGemini,
    this.usedBackendExtractor = false,
    this.wasPlatformBlocked = false,
    this.modelUsed,
    required this.statusNote,
  });
}

/// Callback invoked when Gemini returns a `functionCall` inside Ask Chip.
typedef ChipToolExecutor
    = Future<({Map<String, dynamic> response, String? confirmationPill})>
        Function(String toolName, Map<String, dynamic> args);

class ChipImageAttachment {
  final String base64Data;
  final String mimeType;

  const ChipImageAttachment({
    required this.base64Data,
    this.mimeType = 'image/jpeg',
  });
}

class ChipChatTurn {
  final String role; // 'user' | 'model'
  final String text;
  final List<ChipImageAttachment> images;
  final String? imageBase64;
  final String? imageMimeType;

  const ChipChatTurn({
    required this.role,
    required this.text,
    this.images = const [],
    this.imageBase64,
    this.imageMimeType,
  });

  List<ChipImageAttachment> get allImages {
    if (images.isNotEmpty) return images;
    if (imageBase64 != null && imageBase64!.isNotEmpty) {
      return [
        ChipImageAttachment(
          base64Data: imageBase64!,
          mimeType: imageMimeType ?? 'image/jpeg',
        ),
      ];
    }
    return const [];
  }
}

class ChipAssistantResult {
  final String reply;
  final List<String> actionPills;
  final bool usedLiveGemini;
  final String? modelUsed;

  const ChipAssistantResult({
    required this.reply,
    this.actionPills = const [],
    required this.usedLiveGemini,
    this.modelUsed,
  });
}

/// Pluggable video metadata & transcript extractor hook.
/// Supports YouTube oEmbed directly and exposes [customTranscriptEndpoint]
/// for hooking up a server-side Whisper / yt-dlp / Apify transcript service.
class VideoTranscriptExtractor {
  final http.Client _client;
  final String? customTranscriptEndpoint;

  VideoTranscriptExtractor({
    http.Client? client,
    this.customTranscriptEndpoint,
  }) : _client = client ?? http.Client();

  Future<ExtractedVideoContext> extractFromUrl(String rawUrl) async {
    final url = rawUrl.trim();
    final sourceType = RecipeSourceTypeX.detectFromUrl(url);
    String titleHint = '';
    String creatorHint = '';
    String? thumbnailUrl;
    String transcriptText = '';
    String captionText = '';

    // 1. Optional custom backend extractor hook (e.g. Cloud Run / Whisper / yt-dlp)
    if (customTranscriptEndpoint != null && customTranscriptEndpoint!.isNotEmpty) {
      try {
        final res = await _client
            .post(
              Uri.parse(customTranscriptEndpoint!),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'url': url}),
            )
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          return ExtractedVideoContext(
            url: url,
            sourceType: sourceType,
            titleHint: (data['title'] ?? '').toString(),
            creatorHint: (data['author'] ?? '').toString(),
            thumbnailUrl: data['thumbnailUrl']?.toString(),
            transcriptText: (data['transcript'] ?? '').toString(),
            captionText: (data['caption'] ?? '').toString(),
          );
        }
      } catch (_) {
        // Fall through to lightweight oEmbed / local extraction
      }
    }

    // 2. Lightweight oEmbed lookup for YouTube / TikTok when network is available
    if (sourceType == RecipeSourceType.youtube) {
      try {
        final oembedUri = Uri.parse(
          'https://www.youtube.com/oembed?url=${Uri.encodeComponent(url)}&format=json',
        );
        final res = await _client.get(oembedUri).timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          titleHint = (data['title'] ?? '').toString();
          creatorHint = (data['author_name'] ?? '').toString();
          thumbnailUrl = data['thumbnail_url']?.toString();
        }
      } catch (_) {
        // Offline or blocked — continue cleanly
      }
    } else if (sourceType == RecipeSourceType.tiktok) {
      try {
        final oembedUri = Uri.parse(
          'https://www.tiktok.com/oembed?url=${Uri.encodeComponent(url)}',
        );
        final res = await _client.get(oembedUri).timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          titleHint = (data['title'] ?? '').toString();
          creatorHint = (data['author_name'] ?? '').toString();
          thumbnailUrl = data['thumbnail_url']?.toString();
        }
      } catch (_) {
        // Offline or blocked — continue cleanly
      }
    }

    if (creatorHint.isEmpty) {
      final handleMatch = RegExp(r'@([A-Za-z0-9._]+)').firstMatch(url);
      if (handleMatch != null) {
        creatorHint = '@${handleMatch.group(1)}';
      } else {
        creatorHint = switch (sourceType) {
          RecipeSourceType.tiktok => '@tiktok.kitchen',
          RecipeSourceType.youtube => 'YouTube Chef',
          RecipeSourceType.instagram => '@reels.cook',
          _ => 'Video Creator',
        };
      }
    }

    return ExtractedVideoContext(
      url: url,
      sourceType: sourceType,
      titleHint: titleHint,
      creatorHint: creatorHint,
      thumbnailUrl: thumbnailUrl,
      transcriptText: transcriptText,
      captionText: captionText,
    );
  }
}

/// Gemini API Structured Output service with full JSON Schema enforcement,
/// plus a smart offline/no-key heuristic extractor so every flow works out of the box.
class GeminiRecipeService {
  static const String _defaultCompileKey =
      String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');

  final http.Client _client;
  final VideoTranscriptExtractor _transcriptExtractor;
  final Duration retryDelay;

  static const List<String> _defaultFlashFallbacks = [
    'gemini-3.5-flash-lite',
    'gemini-2.5-flash-lite',
    'gemini-2.5-flash',
    'gemini-2.0-flash',
    'gemini-flash-latest',
  ];

  static const List<String> _excludedModelTokens = [
    'image',
    'audio',
    'tts',
    'live',
    'embedding',
    'aqa',
    'robotics',
    'computer-use',
    'banana',
    'veo',
    'imagen',
  ];

  final Map<String, ({DateTime fetchedAt, List<String> models})> _modelCache = {};

  GeminiRecipeService({
    http.Client? client,
    VideoTranscriptExtractor? transcriptExtractor,
    this.retryDelay = const Duration(seconds: 2),
  })  : _client = client ?? http.Client(),
        _transcriptExtractor =
            transcriptExtractor ?? VideoTranscriptExtractor(client: client);

  String resolveApiKey(String userConfiguredKey) {
    if (userConfiguredKey.trim().isNotEmpty) return userConfiguredKey.trim();
    return _defaultCompileKey.trim();
  }

  static String normalizeBackendBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return 'http://localhost:8000';
    if (trimmed.endsWith('/extract-video')) {
      return trimmed.substring(0, trimmed.length - '/extract-video'.length);
    }
    return trimmed;
  }

  static const String defaultLinkErrorMessage =
      "Couldn't find a recipe at that link. Check the URL or switch to Paste Text.";

  /// Validates that [rawUrl] is a well-formed http(s) URL with a real host
  /// before making any network requests. Returns null when valid, or an error message.
  static String? validateVideoUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return defaultLinkErrorMessage;
    }
    if (trimmed.contains(RegExp(r'\s'))) {
      return defaultLinkErrorMessage;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty ||
        !uri.host.contains('.')) {
      return defaultLinkErrorMessage;
    }
    final hostLower = uri.host.toLowerCase();
    // Reject bare homepages with no path or query (e.g. https://tiktok.com)
    final hasPath = uri.pathSegments.any((s) => s.trim().isNotEmpty);
    final hasQuery = uri.queryParameters.isNotEmpty;
    if (!hasPath && !hasQuery) {
      return defaultLinkErrorMessage;
    }
    // Reject obviously invalid hostnames like "http://a.b"
    final tld = hostLower.split('.').last;
    if (tld.length < 2) {
      return defaultLinkErrorMessage;
    }
    return null;
  }

  /// Checks whether the Python FastAPI yt-dlp backend is reachable.
  Future<({bool ok, String message})> checkBackendHealth(String backendUrl) async {
    final base = normalizeBackendBaseUrl(backendUrl);
    try {
      final res = await _client
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final ytdlp = data['yt_dlp_version']?.toString() ?? 'ready';
        return (ok: true, message: 'Connected (yt-dlp $ytdlp)');
      }
      return (ok: false, message: 'Server responded HTTP ${res.statusCode}');
    } catch (_) {
      return (
        ok: false,
        message: 'Could not reach $base. Check your server URL in Settings.',
      );
    }
  }

  /// Imports a recipe from a TikTok / YouTube / Instagram Reels / Video URL.
  /// Validates the URL upfront and never fabricates a fake fallback recipe.
  Future<RecipeImportResult> importFromVideoUrl({
    required String url,
    required String apiKey,
    String backendUrl = 'http://localhost:8000',
    void Function(ImportStage stage)? onStageChanged,
    bool simulateLatency = true,
  }) async {
    final cleanUrl = url.trim();
    final validationError = validateVideoUrl(cleanUrl);
    if (validationError != null) {
      throw RecipeImportException(
        validationError,
        isInvalidUrl: true,
        suggestPasteText: true,
      );
    }

    final effectiveKey = resolveApiKey(apiKey);
    final base = normalizeBackendBaseUrl(backendUrl);

    onStageChanged?.call(ImportStage.readingTranscript);

    // 1. Primary path: FastAPI yt-dlp + Gemini backend (POST /extract-video)
    String? backendFailureNote;
    var platformBlocked = false;
    if (base.isNotEmpty) {
      try {
        final endpoint = Uri.parse('$base/extract-video');
        final res = await _client
            .post(
              endpoint,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'url': cleanUrl,
                'api_key': effectiveKey,
              }),
            )
            .timeout(const Duration(seconds: 120));

        if (res.statusCode == 200) {
          onStageChanged?.call(ImportStage.extractingIngredients);
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final recipeMap =
              Map<String, dynamic>.from(body['recipe'] as Map<dynamic, dynamic>);
          final meta = body['metadata'] is Map
              ? Map<String, dynamic>.from(body['metadata'] as Map)
              : const <String, dynamic>{};

          onStageChanged?.call(ImportStage.mappingTimestamps);
          final recipe = Recipe.fromJson(recipeMap);
          if (recipe.title.trim().isEmpty ||
              recipe.ingredients.isEmpty ||
              recipe.steps.isEmpty) {
            throw const RecipeImportException(
              defaultLinkErrorMessage,
              technicalDetail: 'The link did not contain a complete recipe.',
            );
          }
          final modelUsed = meta['modelUsed']?.toString();
          return RecipeImportResult(
            recipe: recipe,
            usedLiveGemini: true,
            usedBackendExtractor: true,
            modelUsed: modelUsed,
            statusNote: 'Imported from ${recipe.sourceType.label}',
          );
        } else {
          String detail = 'HTTP ${res.statusCode}';
          try {
            final err = jsonDecode(res.body) as Map<String, dynamic>;
            if (err['detail'] != null) detail = err['detail'].toString();
          } catch (_) {}
          backendFailureNote = detail;
          if (res.statusCode == 422) {
            platformBlocked = true;
          }
        }
      } on RecipeImportException {
        rethrow;
      } catch (_) {
        backendFailureNote = 'Server at $base is unreachable.';
      }
    }

    if (platformBlocked) {
      throw RecipeImportException(
        defaultLinkErrorMessage,
        technicalDetail: backendFailureNote,
        suggestPasteText: true,
      );
    }

    // 2. Direct oEmbed + Gemini fallback ONLY if real metadata/transcript text exists
    final videoCtx = await _transcriptExtractor.extractFromUrl(cleanUrl);
    final hasRealVideoContent = videoCtx.titleHint.trim().isNotEmpty ||
        videoCtx.transcriptText.trim().isNotEmpty ||
        (videoCtx.captionText.trim().isNotEmpty &&
            !videoCtx.captionText.startsWith('Shared video link:'));

    if (effectiveKey.isNotEmpty && hasRealVideoContent) {
      onStageChanged?.call(ImportStage.extractingIngredients);
      try {
        final (recipe, modelUsed) = await _callGeminiStructuredOutput(
          apiKey: effectiveKey,
          prompt: _buildVideoExtractionPrompt(videoCtx),
          sourceType: videoCtx.sourceType,
          sourceUrl: videoCtx.url,
          sourceCreator: videoCtx.creatorHint,
          fallbackCoverUrl: videoCtx.thumbnailUrl,
          onMappingStage: () => onStageChanged?.call(ImportStage.mappingTimestamps),
        );
        return RecipeImportResult(
          recipe: recipe,
          usedLiveGemini: true,
          modelUsed: modelUsed,
          statusNote: 'Imported from ${videoCtx.sourceType.label}',
        );
      } catch (e) {
        throw RecipeImportException(
          defaultLinkErrorMessage,
          technicalDetail: '$e',
          suggestPasteText: true,
        );
      }
    }

    // Never fabricate a fake fallback recipe
    throw RecipeImportException(
      defaultLinkErrorMessage,
      technicalDetail: backendFailureNote,
      suggestPasteText: true,
    );
  }

  static const int maxUploadVideoBytes = 50 * 1024 * 1024;

  /// Uploads a local `.mp4` / `.mov` cooking video (up to 50 MB) directly to
  /// `POST /extract-video-file` on the FastAPI backend so Gemini extracts
  /// frames every 2 seconds + audio/visual cues and returns a full recipe with
  /// synced step video clips, gram weights, and timers.
  Future<RecipeImportResult> importFromVideoFile({
    required Uint8List videoBytes,
    required String fileName,
    required String apiKey,
    String backendUrl = 'http://localhost:8000',
    void Function(ImportStage stage)? onStageChanged,
  }) async {
    if (videoBytes.isEmpty) {
      throw const RecipeImportException(
        'Please choose a video file from your Photos or Files first.',
        suggestPasteText: false,
      );
    }
    if (videoBytes.length > maxUploadVideoBytes) {
      throw const RecipeImportException(
        'Video exceeds the 50 MB limit. Trim the clip or record just the recipe portion.',
        suggestPasteText: false,
      );
    }

    final effectiveKey = resolveApiKey(apiKey);
    final base = normalizeBackendBaseUrl(backendUrl);
    if (base.isEmpty) {
      throw const RecipeImportException(
        'Configure your Recipe Server URL in Settings before uploading videos.',
        suggestPasteText: false,
      );
    }

    onStageChanged?.call(ImportStage.readingTranscript);

    try {
      final endpoint = Uri.parse('$base/extract-video-file');
      final request = http.MultipartRequest('POST', endpoint)
        ..fields['api_key'] = effectiveKey
        ..files.add(
          http.MultipartFile.fromBytes(
            'file',
            videoBytes,
            filename: fileName.trim().isEmpty ? 'uploaded_video.mp4' : fileName.trim(),
          ),
        );

      final streamed =
          await _client.send(request).timeout(const Duration(seconds: 150));
      final res = await http.Response.fromStream(streamed);

      if (res.statusCode == 200) {
        onStageChanged?.call(ImportStage.extractingIngredients);
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final recipeMap =
            Map<String, dynamic>.from(body['recipe'] as Map<dynamic, dynamic>);
        final meta = body['metadata'] is Map
            ? Map<String, dynamic>.from(body['metadata'] as Map)
            : const <String, dynamic>{};

        onStageChanged?.call(ImportStage.mappingTimestamps);
        final recipe = Recipe.fromJson(recipeMap);
        if (recipe.title.trim().isEmpty ||
            recipe.ingredients.isEmpty ||
            recipe.steps.isEmpty) {
          throw const RecipeImportException(
            "Couldn't detect a complete recipe in that video. Try a clearer recording or Paste Text.",
            technicalDetail: 'Extracted recipe had missing title, ingredients, or steps.',
            suggestPasteText: true,
          );
        }

        return RecipeImportResult(
          recipe: recipe,
          usedLiveGemini: true,
          usedBackendExtractor: true,
          modelUsed: meta['modelUsed']?.toString(),
          statusNote: 'Extracted from uploaded video',
        );
      }

      String detail = 'HTTP ${res.statusCode}';
      try {
        final err = jsonDecode(res.body) as Map<String, dynamic>;
        if (err['detail'] != null) detail = err['detail'].toString();
      } catch (_) {}

      throw RecipeImportException(
        res.statusCode == 413
            ? 'Video exceeds the 50 MB server limit. Please trim the clip and try again.'
            : "Couldn't extract a recipe from that video file.",
        technicalDetail: detail,
        suggestPasteText: true,
      );
    } on RecipeImportException {
      rethrow;
    } catch (e) {
      throw RecipeImportException(
        "Couldn't reach the recipe server to process your video. Check your connection or try again.",
        technicalDetail: '$e',
        suggestPasteText: true,
      );
    }
  }

  /// Imports a recipe from raw messy text (notes, blogs, messages).
  Future<RecipeImportResult> importFromRawText({
    required String rawText,
    required String apiKey,
    void Function(ImportStage stage)? onStageChanged,
    bool simulateLatency = true,
  }) async {
    final cleanText = rawText.trim();
    if (cleanText.length < 12) {
      throw const RecipeImportException(
        'Paste a full recipe with ingredients and steps to format it.',
        suggestPasteText: false,
      );
    }

    final effectiveKey = resolveApiKey(apiKey);

    onStageChanged?.call(ImportStage.readingTranscript);
    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }

    onStageChanged?.call(ImportStage.extractingIngredients);
    if (effectiveKey.isNotEmpty) {
      try {
        final (recipe, modelUsed) = await _callGeminiStructuredOutput(
          apiKey: effectiveKey,
          prompt: _buildRawTextPrompt(cleanText),
          sourceType: RecipeSourceType.textPaste,
          onMappingStage: () => onStageChanged?.call(ImportStage.mappingTimestamps),
        );
        return RecipeImportResult(
          recipe: recipe,
          usedLiveGemini: true,
          modelUsed: modelUsed,
          statusNote: 'Formatted from pasted text',
        );
      } catch (_) {
        // Fall through to deterministic local parser for user's real pasted text
      }
    }

    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    onStageChanged?.call(ImportStage.mappingTimestamps);
    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    final parsed = parseRawTextLocally(cleanText);
    return RecipeImportResult(
      recipe: parsed,
      usedLiveGemini: false,
      statusNote: 'Formatted from pasted text',
    );
  }

  static String _stripJsonFences(String text) {
    var cleaned = text.trim();
    if (cleaned.startsWith('```')) {
      final lines = cleaned.split('\n');
      if (lines.isNotEmpty && lines.first.trim().startsWith('```')) {
        lines.removeAt(0);
      }
      if (lines.isNotEmpty && lines.last.trim() == '```') {
        lines.removeLast();
      }
      cleaned = lines.join('\n').trim();
    }
    if (cleaned.isNotEmpty && !cleaned.startsWith('{')) {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start != -1 && end > start) {
        cleaned = cleaned.substring(start, end + 1).trim();
      }
    }
    return cleaned;
  }

  static String _formatGeminiDiagnostic(
    Map<String, dynamic> envelope,
    String rawBody,
    String reason, {
    String? modelId,
  }) {
    final candidates = envelope['candidates'] as List<dynamic>? ?? [];
    final first = candidates.isNotEmpty && candidates.first is Map
        ? Map<String, dynamic>.from(candidates.first as Map)
        : const <String, dynamic>{};
    final finishReason = first['finishReason']?.toString() ?? 'UNKNOWN';
    final feedback = envelope['promptFeedback'] is Map
        ? Map<String, dynamic>.from(envelope['promptFeedback'] as Map)
        : const <String, dynamic>{};
    final blockReason = feedback['blockReason']?.toString();

    final details = <String>[
      if (modelId != null) 'model=$modelId',
      'finishReason=$finishReason',
    ];
    if (blockReason != null && blockReason.isNotEmpty) {
      details.add('blockReason=$blockReason');
    }
    final normalizedBody = rawBody.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalizedBody.isNotEmpty) {
      final snippet = normalizedBody.length > 300
          ? normalizedBody.substring(0, 300)
          : normalizedBody;
      details.add('body=$snippet');
    }
    return '$reason [${details.join(' | ')}]';
  }

  /// Extracts non-thought JSON text from candidates[0].content.parts.
  static String extractNonThoughtJsonText(
    Map<String, dynamic> envelope,
    String rawBody, {
    String? modelId,
  }) {
    final candidates = envelope['candidates'] as List<dynamic>? ?? [];
    if (candidates.isEmpty || candidates.first is! Map) {
      throw Exception(
        _formatGeminiDiagnostic(
          envelope,
          rawBody,
          'Gemini API returned no recipe candidates.',
          modelId: modelId,
        ),
      );
    }

    final first = Map<String, dynamic>.from(candidates.first as Map);
    final content = first['content'] is Map
        ? Map<String, dynamic>.from(first['content'] as Map)
        : const <String, dynamic>{};
    final parts = content['parts'] as List<dynamic>? ?? [];

    var jsonText = '';
    for (final rawPart in parts) {
      if (rawPart is! Map) continue;
      if (rawPart['thought'] == true) continue;
      final textVal = rawPart['text']?.toString();
      if (textVal != null && textVal.trim().isNotEmpty) {
        final cleaned = _stripJsonFences(textVal);
        if (cleaned.isNotEmpty) {
          jsonText = cleaned;
          break;
        }
      }
    }

    if (jsonText.isEmpty) {
      throw Exception(
        _formatGeminiDiagnostic(
          envelope,
          rawBody,
          'Gemini API returned an empty recipe payload.',
          modelId: modelId,
        ),
      );
    }
    return jsonText;
  }

  static int _rankFlashModel(String modelId) {
    const preferred = [
      'gemini-3.5-flash-lite',
      'gemini-3.5-flash',
      'gemini-3.0-flash-lite',
      'gemini-3.0-flash',
      'gemini-2.5-flash-lite',
      'gemini-2.5-flash',
      'gemini-2.0-flash-lite',
      'gemini-2.0-flash',
      'gemini-flash-lite-latest',
      'gemini-flash-latest',
    ];
    final lower = modelId.toLowerCase();
    final idx = preferred.indexOf(lower);
    if (idx != -1) return idx;
    if (lower.contains('flash-lite')) return 50;
    if (!lower.contains('preview') && !lower.contains('exp')) return 60;
    return 80;
  }

  /// Auto-discovers active `flash` models supporting `generateContent` for this key.
  Future<List<String>> discoverFlashModels(String apiKey) async {
    final cached = _modelCache[apiKey];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) < const Duration(minutes: 10)) {
      return List<String>.from(cached.models);
    }

    final discovered = <String>[];
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?key=${Uri.encodeQueryComponent(apiKey)}&pageSize=100',
      );
      final res = await _client.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawModels = data['models'] as List<dynamic>? ?? [];
        for (final item in rawModels) {
          if (item is! Map) continue;
          final methods = (item['supportedGenerationMethods'] as List<dynamic>? ?? [])
              .map((e) => e.toString())
              .toList();
          if (!methods.contains('generateContent')) continue;
          final rawName = (item['name'] ?? '').toString();
          final modelId = rawName.startsWith('models/')
              ? rawName.substring('models/'.length).trim()
              : rawName.trim();
          final lower = modelId.toLowerCase();
          if (!lower.contains('flash')) continue;
          if (_excludedModelTokens.any((tok) => lower.contains(tok))) continue;
          if (modelId.isNotEmpty && !discovered.contains(modelId)) {
            discovered.add(modelId);
          }
        }
      }
    } catch (_) {
      // Fall back to curated defaults cleanly
    }

    List<String> ordered;
    if (discovered.isNotEmpty) {
      discovered.sort((a, b) {
        final rankDiff = _rankFlashModel(a).compareTo(_rankFlashModel(b));
        return rankDiff != 0 ? rankDiff : a.compareTo(b);
      });
      ordered = discovered.take(6).toList();
    } else {
      ordered = List<String>.from(_defaultFlashFallbacks);
    }

    _modelCache[apiKey] = (fetchedAt: DateTime.now(), models: ordered);
    return List<String>.from(ordered);
  }

  Future<(Recipe, String)> _callGeminiStructuredOutput({
    required String apiKey,
    required String prompt,
    required RecipeSourceType sourceType,
    String? sourceUrl,
    String? sourceCreator,
    String? fallbackCoverUrl,
    void Function()? onMappingStage,
  }) async {
    final models = await discoverFlashModels(apiKey);
    final errors = <String>[];

    final body = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.2,
        'maxOutputTokens': 4096,
        'responseMimeType': 'application/json',
      },
    };
    final encodedBody = jsonEncode(body);
    final headers = {
      'Content-Type': 'application/json',
      'x-goog-api-key': apiKey,
    };

    for (final modelId in models) {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelId:generateContent',
      );

      for (var attempt = 0; attempt <= 2; attempt++) {
        http.Response response;
        try {
          response = await _client
              .post(uri, headers: headers, body: encodedBody)
              .timeout(const Duration(seconds: 45));
        } catch (e) {
          errors.add('$modelId attempt ${attempt + 1}: $e');
          if (attempt < 2) {
            if (retryDelay > Duration.zero) await Future<void>.delayed(retryDelay);
            continue;
          }
          break;
        }

        final status = response.statusCode;
        if (status == 401 || status == 403) {
          throw Exception('API key rejected (HTTP $status)');
        }

        if (status == 503 || status == 429) {
          errors.add('$modelId HTTP $status (attempt ${attempt + 1})');
          if (attempt < 2) {
            if (retryDelay > Duration.zero) await Future<void>.delayed(retryDelay);
            continue;
          }
          break;
        }

        if (status != 200) {
          final snippet = response.body.length > 160
              ? response.body.substring(0, 160)
              : response.body;
          errors.add('$modelId HTTP $status: $snippet');
          break; // Switch immediately to next fallback model (e.g. on 404/400)
        }

        try {
          final envelope = jsonDecode(response.body) as Map<String, dynamic>;
          final jsonText = extractNonThoughtJsonText(
            envelope,
            response.body,
            modelId: modelId,
          );
          final parsed = jsonDecode(jsonText) as Map<String, dynamic>;
          final title = (parsed['title'] ?? '').toString().trim();
          final rawIngs = parsed['ingredients'];
          final rawSteps = parsed['steps'];
          if (title.isEmpty ||
              rawIngs is! List ||
              rawIngs.isEmpty ||
              rawSteps is! List ||
              rawSteps.isEmpty) {
            errors.add('$modelId returned incomplete JSON (missing title/ingredients/steps)');
            break;
          }

          onMappingStage?.call();
          final recipe = _mapGeminiJsonToRecipe(
            parsed,
            sourceType: sourceType,
            sourceUrl: sourceUrl,
            sourceCreator: sourceCreator,
            fallbackCoverUrl: fallbackCoverUrl,
          );
          return (recipe, modelId);
        } catch (e) {
          errors.add('$modelId parse error: $e');
          break; // Try next fallback model
        }
      }
    }

    final summary = errors.length > 3 ? errors.sublist(errors.length - 3) : errors;
    throw Exception('All Gemini flash models failed (${summary.join(' ; ')})');
  }

  /// Gemini v1beta `functionDeclarations` giving Chip full control over Mise.
  static List<Map<String, dynamic>> get chipFunctionDeclarations => [
        {
          'name': 'set_theme_mode',
          'description':
              'Immediately switches and persists the app appearance theme.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'mode': {
                'type': 'STRING',
                'enum': ['light', 'dark', 'system'],
                'description': 'Target theme mode.',
              },
            },
            'required': ['mode'],
          },
        },
        {
          'name': 'set_default_metric',
          'description':
              'Toggles and persists the Default to Metric (g) setting for ingredient weights.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'enabled': {
                'type': 'BOOLEAN',
                'description': 'True to default to grams (g), false for cups & spoons.',
              },
            },
            'required': ['enabled'],
          },
        },
        {
          'name': 'create_and_save_recipe',
          'description':
              'Creates a complete structured recipe (with gram + volume ingredient amounts and timerSeconds on timed steps) and saves it directly into the Recipe Library.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'title': {'type': 'STRING', 'description': 'Recipe title.'},
              'description': {
                'type': 'STRING',
                'description': 'Short appetizing summary.',
              },
              'prepMinutes': {'type': 'INTEGER', 'description': 'Prep time in minutes.'},
              'cookMinutes': {'type': 'INTEGER', 'description': 'Cook/bake time in minutes.'},
              'yieldText': {
                'type': 'STRING',
                'description': 'Exact yield string, e.g. "6 large cookies" or "4 servings".',
              },
              'difficulty': {
                'type': 'STRING',
                'enum': ['easy', 'medium', 'hard'],
                'description': 'Difficulty level.',
              },
              'tags': {
                'type': 'ARRAY',
                'items': {'type': 'STRING'},
                'description': 'Category tags like Baking, Quick Meals, Chicken, Desserts.',
              },
              'ingredients': {
                'type': 'ARRAY',
                'items': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {'type': 'STRING'},
                    'quantity': {'type': 'NUMBER'},
                    'unit': {'type': 'STRING'},
                    'grams': {'type': 'NUMBER'},
                    'aisle': {'type': 'STRING'},
                    'prepNote': {'type': 'STRING'},
                  },
                  'required': ['name', 'quantity', 'unit', 'grams'],
                },
              },
              'steps': {
                'type': 'ARRAY',
                'items': {
                  'type': 'OBJECT',
                  'properties': {
                    'title': {'type': 'STRING'},
                    'instruction': {'type': 'STRING'},
                    'timerSeconds': {'type': 'INTEGER'},
                    'chefTip': {'type': 'STRING'},
                  },
                  'required': ['title', 'instruction'],
                },
              },
            },
            'required': ['title', 'ingredients', 'steps'],
          },
        },
        {
          'name': 'import_recipe_url',
          'description':
              'Imports a recipe from a public TikTok, YouTube, or Instagram Reels link and saves it to the Library.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'url': {
                'type': 'STRING',
                'description': 'Full http(s) TikTok, YouTube, or Instagram video URL.',
              },
            },
            'required': ['url'],
          },
        },
        {
          'name': 'update_recipe',
          'description':
              'Edits an existing saved recipe (title, description, yield, times, notes, ingredients, or steps).',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'recipeTitleOrId': {
                'type': 'STRING',
                'description': 'Title or ID of the saved recipe to edit.',
              },
              'updates': {
                'type': 'OBJECT',
                'properties': {
                  'title': {'type': 'STRING'},
                  'description': {'type': 'STRING'},
                  'yieldText': {'type': 'STRING'},
                  'prepMinutes': {'type': 'INTEGER'},
                  'cookMinutes': {'type': 'INTEGER'},
                  'difficulty': {
                    'type': 'STRING',
                    'enum': ['easy', 'medium', 'hard'],
                  },
                  'personalNotes': {'type': 'STRING'},
                  'ingredients': {
                    'type': 'ARRAY',
                    'items': {
                      'type': 'OBJECT',
                      'properties': {
                        'name': {'type': 'STRING'},
                        'quantity': {'type': 'NUMBER'},
                        'unit': {'type': 'STRING'},
                        'grams': {'type': 'NUMBER'},
                        'aisle': {'type': 'STRING'},
                      },
                      'required': ['name', 'quantity', 'unit'],
                    },
                  },
                  'steps': {
                    'type': 'ARRAY',
                    'items': {
                      'type': 'OBJECT',
                      'properties': {
                        'title': {'type': 'STRING'},
                        'instruction': {'type': 'STRING'},
                        'timerSeconds': {'type': 'INTEGER'},
                      },
                      'required': ['title', 'instruction'],
                    },
                  },
                },
              },
            },
            'required': ['recipeTitleOrId', 'updates'],
          },
        },
        {
          'name': 'delete_recipe',
          'description': 'Deletes a saved recipe from the user Recipe Library.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'recipeTitleOrId': {
                'type': 'STRING',
                'description': 'Title or ID of the recipe to delete.',
              },
            },
            'required': ['recipeTitleOrId'],
          },
        },
        {
          'name': 'toggle_favorite_recipe',
          'description': 'Favorites or unfavorites a saved recipe.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'recipeTitleOrId': {
                'type': 'STRING',
                'description': 'Title or ID of the recipe.',
              },
              'isFavorite': {
                'type': 'BOOLEAN',
                'description': 'True to favorite, false to unfavorite.',
              },
            },
            'required': ['recipeTitleOrId', 'isFavorite'],
          },
        },
        {
          'name': 'manage_groceries',
          'description':
              'Adds custom grocery items, adds all ingredients from a saved recipe to Groceries, or clears checked grocery items.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'action': {
                'type': 'STRING',
                'enum': ['add_items', 'add_from_recipe', 'clear_checked'],
                'description': 'Grocery list operation to perform.',
              },
              'items': {
                'type': 'ARRAY',
                'items': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {'type': 'STRING'},
                    'amount': {'type': 'STRING'},
                    'aisle': {'type': 'STRING'},
                  },
                  'required': ['name'],
                },
                'description': 'Items to add when action is add_items.',
              },
              'recipeTitleOrId': {
                'type': 'STRING',
                'description': 'Recipe title or ID when action is add_from_recipe.',
              },
            },
            'required': ['action'],
          },
        },
        {
          'name': 'start_timer',
          'description':
              'Starts a live countdown timer in Mise and schedules its background push notification if enabled.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'label': {
                'type': 'STRING',
                'description': 'Short timer label, e.g. "Bake Cookies" or "Simmer Sauce".',
              },
              'durationSeconds': {
                'type': 'INTEGER',
                'description': 'Timer duration in whole seconds (e.g. 720 for 12 minutes).',
              },
            },
            'required': ['label', 'durationSeconds'],
          },
        },
        {
          'name': 'navigate_app',
          'description':
              'Switches app tabs or opens a specific recipe overview or Cook Mode screen.',
          'parameters': {
            'type': 'OBJECT',
            'properties': {
              'destination': {
                'type': 'STRING',
                'enum': [
                  'recipes',
                  'favorites',
                  'groceries',
                  'settings',
                  'recipe_detail',
                  'cook_mode',
                ],
                'description': 'Destination tab or screen.',
              },
              'recipeTitleOrId': {
                'type': 'STRING',
                'description': 'Required when destination is recipe_detail or cook_mode.',
              },
            },
            'required': ['destination'],
          },
        },
      ];

  /// Sends a multimodal + function-calling turn to "Chip", Mise's kitchen
  /// assistant. Supports up to 4 uploaded JPEG/PNG photos (`inlineData`) and a
  /// full multi-turn Gemini `functionCall` -> `functionResponse` execution loop.
  Future<ChipAssistantResult> askChipKitchenAssistant({
    required String userMessage,
    required List<ChipChatTurn> history,
    required String apiKey,
    required List<Recipe> savedRecipes,
    Recipe? currentRecipe,
    List<ChipImageAttachment> images = const [],
    String? imageBase64,
    String imageMimeType = 'image/jpeg',
    ChipToolExecutor? onExecuteTool,
  }) async {
    final effectiveKey = resolveApiKey(apiKey);
    final trimmedMsg = userMessage.trim();
    final currentImages = <ChipImageAttachment>[
      ...images,
      if (images.isEmpty && imageBase64 != null && imageBase64.isNotEmpty)
        ChipImageAttachment(
          base64Data: imageBase64,
          mimeType: imageMimeType,
        ),
    ];

    if (effectiveKey.isEmpty) {
      return ChipAssistantResult(
        reply: _offlineChipReply(
          trimmedMsg,
          savedRecipes: savedRecipes,
          currentRecipe: currentRecipe,
          hasImage: currentImages.isNotEmpty,
        ),
        usedLiveGemini: false,
      );
    }

    final systemPrompt = _buildChipSystemPrompt(
      savedRecipes: savedRecipes,
      currentRecipe: currentRecipe,
    );

    final contents = <Map<String, dynamic>>[
      for (final turn in history.length > 10
          ? history.sublist(history.length - 10)
          : history)
        {
          'role': turn.role == 'user' ? 'user' : 'model',
          'parts': <Map<String, dynamic>>[
            for (final img in turn.allImages)
              {
                'inlineData': {
                  'mimeType': img.mimeType,
                  'data': img.base64Data,
                },
              },
            if (turn.text.trim().isNotEmpty) {'text': turn.text},
          ],
        },
      {
        'role': 'user',
        'parts': <Map<String, dynamic>>[
          for (final img in currentImages)
            {
              'inlineData': {
                'mimeType': img.mimeType,
                'data': img.base64Data,
              },
            },
          {
            'text': trimmedMsg.isNotEmpty
                ? trimmedMsg
                : (currentImages.length > 1
                    ? 'Please inspect these ${currentImages.length} photos and help me out!'
                    : 'Please take a look at this photo and help me out!'),
          },
        ],
      },
    ];

    final headers = {
      'Content-Type': 'application/json',
      'x-goog-api-key': effectiveKey,
    };

    final models = await discoverFlashModels(effectiveKey);
    final errors = <String>[];
    final actionPills = <String>[];

    for (final modelId in models) {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelId:generateContent',
      );
      final workingContents = List<Map<String, dynamic>>.from(contents);
      var modelFailed = false;

      // Multi-turn function-calling loop (up to 5 sequential tool rounds)
      for (var round = 0; round < 5; round++) {
        final payload = <String, dynamic>{
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt},
            ],
          },
          'contents': workingContents,
          'generationConfig': {
            'temperature': 0.55,
            'maxOutputTokens': 1536,
          },
          if (onExecuteTool != null)
            'tools': [
              {'functionDeclarations': chipFunctionDeclarations},
            ],
        };
        final encodedBody = jsonEncode(payload);

        http.Response? okResponse;
        for (var attempt = 0; attempt <= 2; attempt++) {
          http.Response response;
          try {
            response = await _client
                .post(uri, headers: headers, body: encodedBody)
                .timeout(const Duration(seconds: 40));
          } catch (e) {
            errors.add('$modelId: $e');
            if (attempt < 2) {
              if (retryDelay > Duration.zero) {
                await Future<void>.delayed(retryDelay);
              }
              continue;
            }
            break;
          }

          final status = response.statusCode;
          if (status == 401 || status == 403) {
            throw Exception(
              'Your Gemini API key was rejected (HTTP $status). Check it in Settings.',
            );
          }
          if (status == 503 || status == 429) {
            errors.add('$modelId HTTP $status');
            if (attempt < 2) {
              if (retryDelay > Duration.zero) {
                await Future<void>.delayed(retryDelay);
              }
              continue;
            }
            break;
          }
          if (status != 200) {
            errors.add('$modelId HTTP $status');
            break;
          }
          okResponse = response;
          break;
        }

        if (okResponse == null) {
          modelFailed = true;
          break;
        }

        try {
          final envelope = jsonDecode(okResponse.body) as Map<String, dynamic>;
          final candidates = envelope['candidates'] as List<dynamic>? ?? [];
          if (candidates.isEmpty || candidates.first is! Map) {
            modelFailed = true;
            break;
          }

          final first = Map<String, dynamic>.from(candidates.first as Map);
          final content = first['content'] is Map
              ? Map<String, dynamic>.from(first['content'] as Map)
              : const <String, dynamic>{};
          final rawParts = content['parts'] as List<dynamic>? ?? [];

          final functionCalls = <Map<String, dynamic>>[];
          final textBuffer = StringBuffer();

          for (final rawPart in rawParts) {
            if (rawPart is! Map) continue;
            final partMap = Map<String, dynamic>.from(rawPart);
            if (partMap['functionCall'] is Map) {
              functionCalls.add(
                Map<String, dynamic>.from(partMap['functionCall'] as Map),
              );
              continue;
            }
            if (partMap['thought'] == true) continue;
            final t = partMap['text']?.toString();
            if (t != null && t.trim().isNotEmpty) {
              if (textBuffer.isNotEmpty) textBuffer.write('\n');
              textBuffer.write(t.trim());
            }
          }

          // Execute requested tools and feed functionResponse back to Gemini
          if (functionCalls.isNotEmpty && onExecuteTool != null) {
            workingContents.add({
              'role': 'model',
              'parts': rawParts,
            });

            final responseParts = <Map<String, dynamic>>[];
            for (final fc in functionCalls) {
              final fnName = (fc['name'] ?? '').toString();
              final fnArgs = fc['args'] is Map
                  ? Map<String, dynamic>.from(fc['args'] as Map)
                  : <String, dynamic>{};

              final toolOutcome = await onExecuteTool(fnName, fnArgs);
              if (toolOutcome.confirmationPill != null &&
                  toolOutcome.confirmationPill!.trim().isNotEmpty) {
                actionPills.add(toolOutcome.confirmationPill!.trim());
              }
              responseParts.add({
                'functionResponse': {
                  'name': fnName,
                  'response': toolOutcome.response,
                },
              });
            }

            workingContents.add({
              'role': 'user',
              'parts': responseParts,
            });
            continue;
          }

          final reply = textBuffer.toString().trim();
          if (reply.isNotEmpty || actionPills.isNotEmpty) {
            return ChipAssistantResult(
              reply: reply.isNotEmpty ? reply : 'Done! ${actionPills.join(' · ')}',
              actionPills: List.unmodifiable(actionPills),
              usedLiveGemini: true,
              modelUsed: modelId,
            );
          }

          modelFailed = true;
          break;
        } catch (e) {
          errors.add('$modelId parse: $e');
          modelFailed = true;
          break;
        }
      }

      if (!modelFailed && actionPills.isNotEmpty) {
        return ChipAssistantResult(
          reply: 'All set! ${actionPills.join(' · ')}',
          actionPills: List.unmodifiable(actionPills),
          usedLiveGemini: true,
          modelUsed: modelId,
        );
      }
    }

    throw Exception(
      'Chip could not reach Gemini right now (${errors.isEmpty ? 'unknown error' : errors.last}).',
    );
  }

  String _buildChipSystemPrompt({
    required List<Recipe> savedRecipes,
    Recipe? currentRecipe,
  }) {
    final recipeSummaries = savedRecipes.isEmpty
        ? 'The user has not saved any recipes yet.'
        : savedRecipes.take(20).map((r) {
            final ings = r.ingredients
                .take(10)
                .map((i) => '${i.name} (${i.formattedAmount(scale: 1, useGrams: true)})')
                .join(', ');
            return '- [${r.id}] ${r.title} (${r.totalMinutes} min, ${r.servings} ${r.servingUnit}, fav=${r.isFavorite}): $ings';
          }).join('\n');

    final currentSection = currentRecipe == null
        ? ''
        : '''
Currently open recipe:
ID: ${currentRecipe.id}
Title: ${currentRecipe.title}
Servings: ${currentRecipe.servings} ${currentRecipe.servingUnit} | Prep: ${currentRecipe.prepMinutes}m | Cook: ${currentRecipe.cookMinutes}m
Ingredients: ${currentRecipe.ingredients.map((i) => '${i.formattedAmount(scale: 1, useGrams: false)} (${i.grams?.round() ?? ''}g) ${i.name}').join('; ')}
Steps: ${currentRecipe.steps.map((s) => '${s.stepNumber}. ${s.title}: ${s.instruction}').join(' | ')}
Notes: ${currentRecipe.personalNotes}
''';

    return '''
You are Chip, the warm, playful, super-helpful half-eaten chocolate chip cookie kitchen buddy inside the Mise recipe app.
Keep answers concise, practical, and friendly (2-5 short sentences or crisp bullet points). Avoid robotic jargon or excessive emojis.

IMPORTANT CAPABILITIES — YOU HAVE FULL PERMISSION TO ACT DIRECTLY:
1. **Visual Photo Inspection (Single & Multi-Screenshot):** Whenever the user attaches 1 to 4 photos or video screenshots, inspect ALL of them together! Evaluate bakes/cakes/cookies for doneness (crumb, edge browning, glossiness, rise), diagnose dough hydration/texture, identify ingredients in a fridge/counter photo, or combine multiple screenshots from an Instagram Reel / TikTok video into one complete structured recipe and save it directly using `create_and_save_recipe`.
2. **Direct App Control Tools:** Never say "I can't change settings", "I can't start a timer", or "I can't save recipes". You HAVE direct function-calling tools—USE THEM immediately whenever the user asks:
   - `set_theme_mode` (switch between light, dark, system)
   - `set_default_metric` (toggle Default to Metric (g))
   - `create_and_save_recipe` (create & save a complete structured recipe with both volume + grams, dual °C (°F) oven temps, portion gram weights, and `timerSeconds` on timed steps)
   - `import_recipe_url` (import any TikTok, YouTube, or Instagram Reels link straight into the Library)
   - `update_recipe` & `delete_recipe` (edit or delete saved recipes)
   - `toggle_favorite_recipe` (favorite/unfavorite a recipe)
   - `manage_groceries` (add custom items, add a recipe's ingredients to Groceries, or clear checked items)
   - `start_timer` (start a live countdown timer & background push alert)
   - `navigate_app` (switch tabs or open a recipe detail / Cook Mode)
3. **How to Use Mise:** Explain Video Link importing, the Upload Video tab (for saved Instagram Reels / screen recordings up to 50 MB), Paste Text, Cover Frame scrubbing (camera button on recipes), Metric (g) scaling, Cook Mode timers + floating PiP, iPhone Home Screen Background Timer Alerts, and Groceries whenever asked.

User's saved recipes (${savedRecipes.length} total):
$recipeSummaries
$currentSection
''';
  }

  String _offlineChipReply(
    String question, {
    required List<Recipe> savedRecipes,
    Recipe? currentRecipe,
    bool hasImage = false,
  }) {
    if (hasImage) {
      return 'I received your photo! Add your Gemini API key in Settings -> Recipe Extraction Key so I can inspect your dish, check doneness, or turn your ingredients into a saved recipe.';
    }
    final q = question.toLowerCase();
    if (q.contains('how') && (q.contains('mise') || q.contains('use') || q.contains('app'))) {
      return 'Here is a quick tour of Mise:\n'
          '• Import: Tap the terracotta + button to save a TikTok, YouTube, or Reels link, or switch to Paste Text.\n'
          '• Metric & Scaling: Toggle 0.5x / 1x / 2x and Cups / Metric (g) on any recipe.\n'
          '• Cover Frame Editor: Tap the camera icon on a recipe to scrub the video and pick your favorite finished-dish frame.\n'
          '• Background Timers: Add Mise to your Home Screen, then turn on Background Timer Alerts in Settings.';
    }
    if (q.contains('substit') || q.contains('swap') || q.contains('replace')) {
      return 'Common kitchen swaps:\n'
          '• Buttermilk (1 cup) -> 1 cup milk + 1 tbsp lemon juice or vinegar (rest 5 min).\n'
          '• Unsalted butter (baking) -> equal weight neutral oil (use 3/4 amount) or vegan butter 1:1.\n'
          '• Heavy cream -> full-fat coconut milk 1:1 or 3/4 cup milk + 1/4 cup melted butter.\n'
          '• Add your Gemini API key in Settings for custom swaps tailored to your exact dish!';
    }
    if (q.contains('saved') || q.contains('recipe') || q.contains('tip')) {
      if (currentRecipe != null) {
        return 'For ${currentRecipe.title}, switch to Metric (g) on the recipe page for consistent results and tap Start Cooking to activate one-tap timers. Add your Gemini API key in Settings so I can give custom tips and control timers for you!';
      }
      if (savedRecipes.isNotEmpty) {
        final names = savedRecipes.take(3).map((r) => r.title).join(', ');
        return 'You have ${savedRecipes.length} saved recipes (including $names). Open any recipe to scale portions, swap ingredients, or edit its video cover frame. Add your Gemini API key in Settings for live personalized coaching!';
      }
      return 'Your kitchen is ready for its first dish! Tap the terracotta + button to import a cooking video link or paste a recipe note, and add your Gemini API key in Settings so we can chat live.';
    }
    return 'I can inspect food photos, control Mise settings/timers/recipes, and help with baking fixes! Add your Gemini API key in Settings -> Recipe Extraction Key to unlock live multimodal chat.';
  }

  static const String _promptJsonContract = '''
Return ONLY a valid JSON object (no markdown fences, no commentary) with this exact structure:
{
  "title": "Dish Title",
  "subtitle": "One-sentence description",
  "coverEmoji": "🍳",
  "prepMinutes": 10,
  "cookMinutes": 15,
  "difficulty": "easy",
  "servings": 2,
  "servingUnit": "servings",
  "categories": ["Quick Meals", "Chicken"],
  "personalNotes": "Optional note",
  "ingredients": [
    {
      "name": "Ingredient name",
      "quantity": 1,
      "unit": "cup",
      "grams": 120,
      "aisle": "Pantry",
      "prepNote": "optional prep",
      "substitutions": [
        {"name": "Swap", "ratio": "1:1", "note": "Short tip"}
      ]
    }
  ],
  "steps": [
    {
      "stepNumber": 1,
      "title": "Step Headline",
      "instruction": "Cook {{amt:1|cup|120|ingredient}} for 5 minutes.",
      "chefTip": "Optional tip",
      "timestampStartSeconds": 0,
      "timestampEndSeconds": 15,
      "timestampCaption": "Short clip label",
      "visualCue": "Texture or color cue",
      "timerSeconds": 300,
      "timers": [
        {"label": "Cook", "durationSeconds": 300, "triggerCue": "5 minutes"}
      ]
    }
  ]
}
Strict rules:
- `title`, `ingredients` (non-empty array), and `steps` (non-empty array) are required.
- `difficulty` must be "easy", "medium", or "hard".
- Compute accurate `grams` equivalents for every ingredient.
- Normalize obvious ingredient typos or transcription mistakes (e.g. "chocolate chip cookies" listed as an ingredient -> "chocolate chips", "backing soda" -> "baking soda").
- Wrap inline ingredient amounts in step `instruction` as `{{amt:<number>|<unit>|<grams>|<short label>}}`.
- Detailed portioning & gram weights: for any shaping, scooping, dividing, or dough-rolling step, ALWAYS include the exact yield (e.g. "Makes 5–6 large cookies"), total dough/batter weight in grams, and exact gram weight per portion/ball (e.g. "~105g per cookie ball").
- Dual oven temperatures: format EVERY oven or baking temperature with BOTH Celsius and Fahrenheit, e.g. `185°C (365°F)`.
- Timers on EVERY timed step: detect EVERY waiting, resting, chilling, simmering, searing, boiling, frying, or baking duration into BOTH `timerSeconds` (integer seconds, or null if no duration) and `timers`. For hyphenated ranges, convert cleanly: e.g. `10-12 minutes` -> `660` sec (midpoint), `30 minutes - 1 hour` -> `1800` sec (minimum).
''';

  String _buildVideoExtractionPrompt(ExtractedVideoContext ctx) {
    return '''
You are an expert culinary AI assistant extracting a structured recipe from a social media cooking video.
Source platform: ${ctx.sourceType.label}
Video URL: ${ctx.url}
Title hint: ${ctx.titleHint.isEmpty ? '(derive from URL/content)' : ctx.titleHint}
Creator: ${ctx.creatorHint}
Transcript: ${ctx.transcriptText.isEmpty ? '(not provided)' : ctx.transcriptText}
Caption/Description: ${ctx.captionText}

$_promptJsonContract''';
  }

  String _buildRawTextPrompt(String rawText) {
    return '''
You are an expert culinary AI assistant converting messy raw recipe text into a crisp, structured recipe.
Raw input text:
"""
$rawText
"""

$_promptJsonContract''';
  }

  Recipe _mapGeminiJsonToRecipe(
    Map<String, dynamic> data, {
    required RecipeSourceType sourceType,
    String? sourceUrl,
    String? sourceCreator,
    String? fallbackCoverUrl,
  }) {
    final now = DateTime.now();
    final recipeId = 'rec_${now.millisecondsSinceEpoch}';
    final rawIngredients = (data['ingredients'] as List<dynamic>? ?? []);
    final ingredients = <RecipeIngredient>[];
    for (var i = 0; i < rawIngredients.length; i++) {
      final item = Map<String, dynamic>.from(rawIngredients[i] as Map);
      ingredients.add(
        RecipeIngredient(
          id: '${recipeId}_ing_$i',
          name: (item['name'] ?? 'Ingredient').toString(),
          quantity: (item['quantity'] is num)
              ? (item['quantity'] as num).toDouble()
              : 1,
          unit: (item['unit'] ?? '').toString(),
          grams: (item['grams'] is num) ? (item['grams'] as num).toDouble() : null,
          aisle: (item['aisle'] ?? 'Pantry').toString(),
          prepNote: item['prepNote']?.toString(),
          substitutions: (item['substitutions'] as List<dynamic>? ?? [])
              .map((s) => IngredientSubstitution.fromJson(
                  Map<String, dynamic>.from(s as Map)))
              .toList(),
        ),
      );
    }

    final rawSteps = (data['steps'] as List<dynamic>? ?? []);
    final steps = <RecipeStep>[];
    for (var i = 0; i < rawSteps.length; i++) {
      final item = Map<String, dynamic>.from(rawSteps[i] as Map);
      final startSec = item['timestampStartSeconds'];
      final endSec = item['timestampEndSeconds'];
      VideoTimestampClip? clip;
      if (startSec is num && endSec is num && endSec > startSec) {
        clip = VideoTimestampClip(
          startSeconds: startSec.toInt(),
          endSeconds: endSec.toInt(),
          caption: (item['timestampCaption'] ?? item['title'] ?? 'Step clip').toString(),
          visualCue: (item['visualCue'] ?? 'Watch texture & heat cues.').toString(),
        );
      }

      final rawTimers = (item['timers'] as List<dynamic>? ?? []);
      final timers = <StepTimerConfig>[];
      for (var t = 0; t < rawTimers.length; t++) {
        final tm = Map<String, dynamic>.from(rawTimers[t] as Map);
        final dur = (tm['durationSeconds'] is num)
            ? (tm['durationSeconds'] as num).toInt()
            : 0;
        if (dur > 0) {
          timers.add(
            StepTimerConfig(
              id: '${recipeId}_s${i}_t$t',
              label: (tm['label'] ?? 'Timer').toString(),
              durationSeconds: dur,
              triggerCue: (tm['triggerCue'] ?? 'Auto-detected').toString(),
            ),
          );
        }
      }

      final rawTimerSec = item['timerSeconds'];
      if (timers.isEmpty && rawTimerSec is num && rawTimerSec.toInt() > 0) {
        final dur = rawTimerSec.toInt();
        timers.add(
          StepTimerConfig(
            id: '${recipeId}_s${i}_t0',
            label: (item['title'] ?? 'Step Timer').toString(),
            durationSeconds: dur,
            triggerCue: 'Auto-detected (${dur >= 60 ? '${(dur / 60).round()} min' : '${dur}s'})',
          ),
        );
      }

      final instructionText = (item['instruction'] ?? '').toString();
      if (timers.isEmpty) {
        timers.addAll(
          detectStepTimersInText(instructionText, '${recipeId}_s$i'),
        );
      }

      steps.add(
        RecipeStep(
          id: '${recipeId}_step_$i',
          stepNumber: i + 1,
          title: (item['title'] ?? 'Step ${i + 1}').toString(),
          instruction: instructionText,
          timestamp: clip,
          timers: timers,
          chefTip: item['chefTip']?.toString(),
        ),
      );
    }

    final categories = (data['categories'] as List<dynamic>? ?? ['Quick Meals'])
        .map((e) => e.toString())
        .where((e) => e.trim().isNotEmpty)
        .toList();

    return Recipe(
      id: recipeId,
      title: (data['title'] ?? 'Imported Recipe').toString(),
      subtitle: (data['subtitle'] ?? 'Extracted with Mise AI').toString(),
      coverImageUrl: fallbackCoverUrl,
      accentGradientColors: _paletteForCategories(categories),
      coverEmoji: (data['coverEmoji'] ?? '🍽️').toString(),
      sourceType: sourceType,
      sourceUrl: sourceUrl,
      sourceCreator: sourceCreator,
      prepMinutes: (data['prepMinutes'] is num)
          ? (data['prepMinutes'] as num).toInt()
          : 10,
      cookMinutes: (data['cookMinutes'] is num)
          ? (data['cookMinutes'] as num).toInt()
          : 15,
      difficulty: RecipeDifficultyX.fromString(data['difficulty']?.toString()),
      servings: (data['servings'] is num) ? (data['servings'] as num).toInt() : 2,
      servingUnit: (data['servingUnit'] ?? 'servings').toString(),
      categories: categories.isEmpty ? ['Imported'] : categories,
      ingredients: ingredients,
      steps: steps,
      personalNotes: (data['personalNotes'] ?? '').toString(),
      createdAt: now,
    );
  }

  /// Smart local parser for messy pasted recipe text (notes, blogs, messages).
  /// Extracts title, ingredients with gram conversions, auto-categories,
  /// numbered steps with inline dynamic amount tokens, and auto-detected timers.
  Recipe parseRawTextLocally(String rawText) {
    final now = DateTime.now();
    final recipeId = 'rec_${now.millisecondsSinceEpoch}';
    final lines = rawText
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    String title = 'Quick Homemade Recipe';
    final ingredientLines = <String>[];
    final stepLines = <String>[];
    String mode = 'auto';

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();

      if (i == 0 &&
          !lower.startsWith('ingredients') &&
          !RegExp(r'^[-•*0-9]').hasMatch(line) &&
          line.length <= 75) {
        title = line.replaceAll(RegExp(r'^#+\s*'), '');
        continue;
      }

      if (lower.startsWith('ingredients') || lower == 'what you need:') {
        mode = 'ingredients';
        continue;
      }
      if (lower.startsWith('instructions') ||
          lower.startsWith('directions') ||
          lower.startsWith('steps') ||
          lower.startsWith('method')) {
        mode = 'steps';
        continue;
      }

      if (mode == 'ingredients') {
        ingredientLines.add(line);
      } else if (mode == 'steps') {
        stepLines.add(line);
      } else {
        // Auto-classify line
        final looksLikeIngredient = _looksLikeIngredientLine(line);
        if (looksLikeIngredient && stepLines.isEmpty) {
          ingredientLines.add(line);
        } else {
          stepLines.add(line);
        }
      }
    }

    // Parse ingredients with gram equivalents — never inject dummy ingredients
    final ingredients = <RecipeIngredient>[];
    for (var i = 0; i < ingredientLines.length; i++) {
      final parsed = _parseIngredientLine(ingredientLines[i], '${recipeId}_ing_$i');
      if (parsed != null) ingredients.add(parsed);
    }

    // Parse steps, inject inline dynamic amount tokens, and auto-detect timers
    final steps = <RecipeStep>[];
    if (stepLines.isEmpty) {
      stepLines.add(rawText.trim());
    }

    for (var i = 0; i < stepLines.length; i++) {
      final clean = stepLines[i].replaceFirst(RegExp(r'^\d+[.)]\s*'), '').trim();
      final tokenized = _injectInlineAmountTokens(clean, ingredients);
      final timers = detectTimersInText(clean, '${recipeId}_s${i + 1}');
      steps.add(
        RecipeStep(
          id: '${recipeId}_step_${i + 1}',
          stepNumber: i + 1,
          title: _inferStepTitle(clean, i + 1),
          instruction: tokenized,
          timers: timers,
        ),
      );
    }

    final categories = autoCategorizeRecipe(title, ingredients, rawText);
    final totalTimerMins = steps
        .expand((s) => s.timers)
        .fold<int>(0, (sum, t) => sum + (t.durationSeconds / 60).ceil());

    return Recipe(
      id: recipeId,
      title: title,
      subtitle: 'Formatted from pasted recipe notes.',
      accentGradientColors: _paletteForCategories(categories),
      coverEmoji: _emojiForCategories(categories),
      sourceType: RecipeSourceType.textPaste,
      prepMinutes: math.max(5, ingredients.length * 2),
      cookMinutes: totalTimerMins > 0 ? totalTimerMins : 15,
      difficulty: ingredients.length > 9 || steps.length > 6
          ? RecipeDifficulty.medium
          : RecipeDifficulty.easy,
      servings: _detectServings(rawText) ?? 2,
      categories: categories,
      ingredients: ingredients,
      steps: steps,
      createdAt: now,
    );
  }

  /// Auto-detects cooking durations in natural step prose, including hyphenated
  /// and mixed-unit ranges (e.g. `10-12 minutes` -> 660s, `30 minutes - 1 hour` -> 1800s).
  static List<StepTimerConfig> detectTimersInText(String text, String idPrefix) {
    return detectStepTimersInText(text, idPrefix);
  }

  static bool _looksLikeIngredientLine(String line) {
    final cleaned = line.replaceFirst(RegExp(r'^[-•*]\s*'), '');
    if (cleaned.length > 90) return false;
    return RegExp(
      r'^(\d+[./\d\s]*|[¼½¾⅓⅔⅛])\s*(cups?|tbsp|tablespoons?|tsp|teaspoons?|oz|ounces?|lbs?|pounds?|g|grams?|kg|ml|cloves?|stalks?|fillets?|eggs?|cans?|pinch)',
      caseSensitive: false,
    ).hasMatch(cleaned);
  }

  static RecipeIngredient? _parseIngredientLine(String rawLine, String id) {
    final cleaned = rawLine.replaceFirst(RegExp(r'^[-•*]\s*'), '').trim();
    if (cleaned.isEmpty) return null;

    final match = RegExp(
      r'^(\d+\s+\d/\d|\d+/\d|\d+(?:\.\d+)?|[¼½¾⅓⅔⅛])\s*(cups?|tbsp|tablespoons?|tsp|teaspoons?|oz|ounces?|lbs?|pounds?|g|grams?|kg|ml|l|cloves?|stalks?|fillets?|eggs?|slices?|cans?|pieces?)?\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(cleaned);

    double qty = 1;
    String unit = '';
    String name = cleaned;

    if (match != null) {
      qty = _parseFraction(match.group(1) ?? '1');
      unit = _normalizeUnit(match.group(2) ?? '');
      name = (match.group(3) ?? cleaned).trim();
    }

    final grams = estimateGrams(qty, unit, name);
    final aisle = inferAisle(name);

    return RecipeIngredient(
      id: id,
      name: name,
      quantity: qty,
      unit: unit,
      grams: grams,
      aisle: aisle,
      substitutions: suggestCommonSubstitutions(name),
    );
  }

  static double _parseFraction(String token) {
    final t = token.trim();
    const unicodeMap = {
      '¼': 0.25,
      '½': 0.5,
      '¾': 0.75,
      '⅓': 0.333,
      '⅔': 0.667,
      '⅛': 0.125,
    };
    if (unicodeMap.containsKey(t)) return unicodeMap[t]!;
    if (t.contains(' ') && t.contains('/')) {
      final parts = t.split(RegExp(r'\s+'));
      final whole = double.tryParse(parts.first) ?? 0;
      return whole + _parseFraction(parts.last);
    }
    if (t.contains('/')) {
      final parts = t.split('/');
      final num = double.tryParse(parts.first) ?? 1;
      final den = double.tryParse(parts.last) ?? 1;
      return den == 0 ? num : num / den;
    }
    return double.tryParse(t) ?? 1;
  }

  static String _normalizeUnit(String raw) {
    switch (raw.toLowerCase().trim()) {
      case 'tablespoon':
      case 'tablespoons':
        return 'tbsp';
      case 'teaspoon':
      case 'teaspoons':
        return 'tsp';
      case 'ounce':
      case 'ounces':
        return 'oz';
      case 'pound':
      case 'pounds':
      case 'lbs':
        return 'lb';
      case 'gram':
      case 'grams':
        return 'g';
      default:
        return raw.trim();
    }
  }

  /// Estimates accurate culinary gram equivalents based on unit & ingredient density.
  static double? estimateGrams(double qty, String unit, String ingredientName) {
    final u = unit.toLowerCase();
    final n = ingredientName.toLowerCase();

    if (u == 'g') return qty;
    if (u == 'kg') return qty * 1000;
    if (u == 'oz') return (qty * 28.35).roundToDouble();
    if (u == 'lb') return (qty * 453.6).roundToDouble();
    if (u == 'ml') return qty.roundToDouble();
    if (u == 'clove' || u == 'cloves') return (qty * 4).roundToDouble();
    if (u == 'egg' || u == 'eggs') return (qty * 50).roundToDouble();

    double perCup = 236; // default water/liquid
    if (n.contains('flour')) {
      perCup = 120;
    } else if (n.contains('brown sugar')) {
      perCup = 213;
    } else if (n.contains('powdered sugar') || n.contains('icing sugar')) {
      perCup = 120;
    } else if (n.contains('sugar')) {
      perCup = 200;
    } else if (n.contains('butter')) {
      perCup = 227;
    } else if (n.contains('honey') || n.contains('maple') || n.contains('syrup')) {
      perCup = 340;
    } else if (n.contains('oil')) {
      perCup = 218;
    } else if (n.contains('cornstarch') || n.contains('starch')) {
      perCup = 128;
    } else if (n.contains('parmesan') || n.contains('cheese')) {
      perCup = 90;
    } else if (n.contains('chocolate')) {
      perCup = 170;
    } else if (n.contains('spinach') || n.contains('kale') || n.contains('herb')) {
      perCup = 30;
    } else if (n.contains('rice') || n.contains('oats')) {
      perCup = 185;
    }

    if (u == 'cup' || u == 'cups') return (qty * perCup).roundToDouble();
    if (u == 'tbsp') return (qty * (perCup / 16)).roundToDouble();
    if (u == 'tsp') return (qty * (perCup / 48)).roundToDouble();
    return null;
  }

  static String _injectInlineAmountTokens(
    String stepText,
    List<RecipeIngredient> ingredients,
  ) {
    var result = stepText;
    for (final ing in ingredients) {
      final keyWord = ing.name.split(RegExp(r'[\s,(]')).firstWhere(
            (w) => w.length >= 4,
            orElse: () => ing.name,
          );
      if (keyWord.length < 3) continue;
      final alreadyTokenized = result.contains('{{amt:');
      final pattern = RegExp('\\b${RegExp.escape(keyWord)}\\b', caseSensitive: false);
      if (pattern.hasMatch(result) && !result.contains('|${ing.name}}}')) {
        // Avoid double-wrapping inside existing tokens
        final match = pattern.firstMatch(result);
        if (match != null) {
          final before = result.substring(0, match.start);
          final insideToken = alreadyTokenized &&
              before.lastIndexOf('{{amt:') > before.lastIndexOf('}}');
          if (!insideToken) {
            final gramsStr = ing.grams != null ? ing.grams!.round().toString() : '';
            final token =
                '{{amt:${formatCompactNumber(ing.quantity)}|${ing.unit}|$gramsStr|${ing.name}}}';
            result = result.replaceRange(match.start, match.end, token);
          }
        }
      }
    }
    return result;
  }

  static String _inferStepTitle(String text, int stepNumber) {
    final words = text.split(RegExp(r'\s+'));
    if (words.isEmpty) return 'Step $stepNumber';
    final take = words.take(4).join(' ').replaceAll(RegExp(r'[,.;:]$'), '');
    return take;
  }

  static int? _detectServings(String text) {
    final match = RegExp(r'(?:serves?|servings?|yield)\s*:?\s*(\d+)', caseSensitive: false)
        .firstMatch(text);
    return match != null ? int.tryParse(match.group(1)!) : null;
  }

  static List<String> autoCategorizeRecipe(
    String title,
    List<RecipeIngredient> ingredients,
    String fullText,
  ) {
    final blob =
        '$title ${ingredients.map((i) => i.name).join(' ')} $fullText'.toLowerCase();
    final tags = <String>{};

    if (blob.contains('chicken') || blob.contains('thigh') || blob.contains('wings')) {
      tags.add('Chicken');
    }
    if (blob.contains('salmon') ||
        blob.contains('shrimp') ||
        blob.contains('fish') ||
        blob.contains('tuna')) {
      tags.add('Seafood');
    }
    if (blob.contains('cookie') ||
        blob.contains('cake') ||
        blob.contains('brownie') ||
        blob.contains('chocolate') ||
        blob.contains('vanilla')) {
      tags.add('Desserts');
    }
    if (blob.contains('bake') ||
        blob.contains('oven') ||
        blob.contains('flour') ||
        blob.contains('baking soda') ||
        blob.contains('baking powder')) {
      tags.add('Baking');
    }
    if (blob.contains('pasta') ||
        blob.contains('rigatoni') ||
        blob.contains('spaghetti') ||
        blob.contains('noodle')) {
      tags.add('Pasta & Noodles');
    }
    if (blob.contains('soy sauce') ||
        blob.contains('gochujang') ||
        blob.contains('sesame') ||
        blob.contains('ginger')) {
      tags.add('Asian');
    }
    if (blob.contains('15-min') ||
        blob.contains('quick') ||
        blob.contains('10 min') ||
        ingredients.length <= 8) {
      tags.add('Quick Meals');
    }
    if (tags.isEmpty) tags.add('Homemade');
    return tags.take(4).toList();
  }

  static String inferAisle(String name) {
    final n = name.toLowerCase();
    if (n.contains('chicken') ||
        n.contains('beef') ||
        n.contains('pork') ||
        n.contains('salmon') ||
        n.contains('shrimp')) {
      return 'Meat & Seafood';
    }
    if (n.contains('milk') ||
        n.contains('butter') ||
        n.contains('cream') ||
        n.contains('cheese') ||
        n.contains('egg') ||
        n.contains('parmesan') ||
        n.contains('yogurt')) {
      return 'Dairy';
    }
    if (n.contains('garlic') ||
        n.contains('onion') ||
        n.contains('scallion') ||
        n.contains('spinach') ||
        n.contains('lemon') ||
        n.contains('lime') ||
        n.contains('tomato') ||
        n.contains('basil') ||
        n.contains('ginger')) {
      return 'Produce';
    }
    if (n.contains('flour') ||
        n.contains('sugar') ||
        n.contains('baking') ||
        n.contains('chocolate') ||
        n.contains('vanilla')) {
      return 'Baking';
    }
    if (n.contains('salt') ||
        n.contains('pepper') ||
        n.contains('chili') ||
        n.contains('paprika') ||
        n.contains('cumin')) {
      return 'Spices';
    }
    return 'Pantry';
  }

  static List<IngredientSubstitution> suggestCommonSubstitutions(String name) {
    final n = name.toLowerCase();
    if (n.contains('butter')) {
      return const [
        IngredientSubstitution(
          name: 'Olive oil or coconut oil',
          ratio: '¾ amount',
          note: 'Great dairy-free swap for sautéing or baking.',
        ),
      ];
    }
    if (n.contains('heavy cream')) {
      return const [
        IngredientSubstitution(
          name: 'Full-fat coconut milk',
          ratio: '1:1',
          note: 'Keeps the rich velvety texture dairy-free.',
        ),
      ];
    }
    if (n.contains('soy sauce')) {
      return const [
        IngredientSubstitution(
          name: 'Tamari or coconut aminos',
          ratio: '1:1',
          note: 'Gluten-free savory umami swap.',
        ),
      ];
    }
    if (n.contains('honey')) {
      return const [
        IngredientSubstitution(
          name: 'Maple syrup or agave',
          ratio: '1:1',
          note: 'Plant-based liquid sweetener equivalent.',
        ),
      ];
    }
    if (n.contains('buttermilk')) {
      return const [
        IngredientSubstitution(
          name: 'Milk + lemon juice',
          ratio: '1 cup milk + 1 tbsp lemon',
          note: 'Rest 5 minutes until lightly curdled.',
        ),
      ];
    }
    return const [];
  }

  static List<int> _paletteForCategories(List<String> categories) {
    final joined = categories.join(' ').toLowerCase();
    if (joined.contains('baking') || joined.contains('dessert')) {
      return const [0xFF9C6644, 0xFF4A2511];
    }
    if (joined.contains('seafood')) {
      return const [0xFF2B6E5C, 0xFF143A32];
    }
    if (joined.contains('asian') || joined.contains('chicken')) {
      return const [0xFFD94A27, 0xFF6E1D13];
    }
    return const [0xFF3F5E96, 0xFF1B2B4B];
  }

  static String _emojiForCategories(List<String> categories) {
    final joined = categories.join(' ').toLowerCase();
    if (joined.contains('dessert') || joined.contains('baking')) return '🧁';
    if (joined.contains('chicken')) return '🍗';
    if (joined.contains('seafood')) return '🐟';
    if (joined.contains('pasta')) return '🍝';
    if (joined.contains('asian')) return '🍜';
    return '🍲';
  }
}
