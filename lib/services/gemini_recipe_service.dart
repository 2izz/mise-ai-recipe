import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

import '../models/recipe.dart';

/// Progress phases surfaced to the animated AI Import Loader pills.
enum ImportStage {
  readingTranscript('Reading transcript'),
  extractingIngredients('Extracting ingredients'),
  mappingTimestamps('Mapping timestamps');

  final String label;
  const ImportStage(this.label);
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
  final String statusNote;

  const RecipeImportResult({
    required this.recipe,
    required this.usedLiveGemini,
    this.usedBackendExtractor = false,
    required this.statusNote,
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

  GeminiRecipeService({
    http.Client? client,
    VideoTranscriptExtractor? transcriptExtractor,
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

  /// Checks whether the local Python FastAPI yt-dlp backend is reachable.
  Future<({bool ok, String message})> checkBackendHealth(String backendUrl) async {
    final base = normalizeBackendBaseUrl(backendUrl);
    try {
      final res = await _client
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final ytdlp = data['yt_dlp_version']?.toString() ?? 'ready';
        return (ok: true, message: 'Connected! yt-dlp $ytdlp ready ✨');
      }
      return (ok: false, message: 'Server responded HTTP ${res.statusCode}');
    } catch (_) {
      return (
        ok: false,
        message: 'Could not reach $base — double-click start_backend.bat first',
      );
    }
  }

  /// Imports a recipe from a TikTok / YouTube / Instagram Reels / Video URL.
  /// Calls the FastAPI `POST /extract-video` backend (yt-dlp + Gemini API) first,
  /// falling back cleanly to direct Gemini API or offline editable preview if
  /// the local backend isn't running.
  Future<RecipeImportResult> importFromVideoUrl({
    required String url,
    required String apiKey,
    String backendUrl = 'http://localhost:8000',
    void Function(ImportStage stage)? onStageChanged,
    bool simulateLatency = true,
  }) async {
    final effectiveKey = resolveApiKey(apiKey);
    final base = normalizeBackendBaseUrl(backendUrl);

    onStageChanged?.call(ImportStage.readingTranscript);

    // 1. Primary path: Real FastAPI yt-dlp + Gemini backend (POST /extract-video)
    String? backendFailureNote;
    if (base.isNotEmpty) {
      try {
        final endpoint = Uri.parse('$base/extract-video');
        final res = await _client
            .post(
              endpoint,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'url': url.trim(),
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
          return RecipeImportResult(
            recipe: recipe,
            usedLiveGemini: true,
            usedBackendExtractor: true,
            statusNote: (meta['extractorNote']?.toString().isNotEmpty == true)
                ? meta['extractorNote'].toString()
                : 'Extracted via yt-dlp backend & Gemini 3.5 Flash-Lite ✨',
          );
        } else {
          String detail = 'HTTP ${res.statusCode}';
          try {
            final err = jsonDecode(res.body) as Map<String, dynamic>;
            if (err['detail'] != null) detail = err['detail'].toString();
          } catch (_) {}
          backendFailureNote = detail;
        }
      } catch (_) {
        backendFailureNote =
            'Backend at $base unreachable (run start_backend.bat for real yt-dlp audio extraction)';
      }
    }

    // 2. Fallback path: Lightweight oEmbed + direct Gemini API (or offline preview)
    final videoCtx = await _transcriptExtractor.extractFromUrl(url);
    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 550));
    }

    onStageChanged?.call(ImportStage.extractingIngredients);
    if (effectiveKey.isNotEmpty) {
      try {
        final recipe = await _callGeminiStructuredOutput(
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
          statusNote: backendFailureNote != null
              ? 'Extracted with Gemini 3.5 Flash-Lite directly ($backendFailureNote).'
              : 'Extracted with Gemini 3.5 Flash-Lite structured output.',
        );
      } catch (e) {
        onStageChanged?.call(ImportStage.mappingTimestamps);
        if (simulateLatency) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        final fallback = _buildOfflineVideoRecipe(videoCtx);
        return RecipeImportResult(
          recipe: fallback,
          usedLiveGemini: false,
          statusNote:
              '${backendFailureNote ?? 'Gemini API unreachable ($e)'} — generated editable preview.',
        );
      }
    }

    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    onStageChanged?.call(ImportStage.mappingTimestamps);
    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 550));
    }

    final demoRecipe = _buildOfflineVideoRecipe(videoCtx);
    return RecipeImportResult(
      recipe: demoRecipe,
      usedLiveGemini: false,
      statusNote: backendFailureNote != null
          ? '$backendFailureNote. Showing editable preview — add your Gemini API key in Settings.'
          : 'Smart offline preview ready. Start start_backend.bat & add your Gemini API key in Settings for live video AI extraction.',
    );
  }

  /// Imports a recipe from raw messy text (notes, blogs, messages).
  Future<RecipeImportResult> importFromRawText({
    required String rawText,
    required String apiKey,
    void Function(ImportStage stage)? onStageChanged,
    bool simulateLatency = true,
  }) async {
    final effectiveKey = resolveApiKey(apiKey);

    onStageChanged?.call(ImportStage.readingTranscript);
    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    onStageChanged?.call(ImportStage.extractingIngredients);
    if (effectiveKey.isNotEmpty) {
      try {
        final recipe = await _callGeminiStructuredOutput(
          apiKey: effectiveKey,
          prompt: _buildRawTextPrompt(rawText),
          sourceType: RecipeSourceType.textPaste,
          onMappingStage: () => onStageChanged?.call(ImportStage.mappingTimestamps),
        );
        return RecipeImportResult(
          recipe: recipe,
          usedLiveGemini: true,
          statusNote: 'Structured with Gemini 3.5 Flash-Lite.',
        );
      } catch (e) {
        onStageChanged?.call(ImportStage.mappingTimestamps);
        final parsed = parseRawTextLocally(rawText);
        return RecipeImportResult(
          recipe: parsed,
          usedLiveGemini: false,
          statusNote:
              'Gemini API error ($e) — formatted locally with gram conversions & auto-timers.',
        );
      }
    }

    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    onStageChanged?.call(ImportStage.mappingTimestamps);
    if (simulateLatency) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    final parsed = parseRawTextLocally(rawText);
    return RecipeImportResult(
      recipe: parsed,
      usedLiveGemini: false,
      statusNote:
          'Formatted locally with gram conversions, inline amounts & auto-timers. Add a Gemini API key in Settings for AI extraction.',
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
    return cleaned;
  }

  static String _formatGeminiDiagnostic(
    Map<String, dynamic> envelope,
    String rawBody,
    String reason,
  ) {
    final candidates = envelope['candidates'] as List<dynamic>? ?? [];
    final first = candidates.isNotEmpty && candidates.first is Map
        ? Map<String, dynamic>.from(candidates.first as Map)
        : const <String, dynamic>{};
    final finishReason = first['finishReason']?.toString() ?? 'UNKNOWN';
    final feedback = envelope['promptFeedback'] is Map
        ? Map<String, dynamic>.from(envelope['promptFeedback'] as Map)
        : const <String, dynamic>{};
    final blockReason = feedback['blockReason']?.toString();

    final details = <String>['finishReason=$finishReason'];
    if (blockReason != null && blockReason.isNotEmpty) {
      details.add('blockReason=$blockReason');
    }
    final normalizedBody = rawBody.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalizedBody.isNotEmpty) {
      final snippet = normalizedBody.length > 350
          ? normalizedBody.substring(0, 350)
          : normalizedBody;
      details.add('body=$snippet');
    }
    return '$reason [${details.join(' | ')}]';
  }

  /// Extracts concatenated non-thought JSON text from candidates[0].content.parts.
  static String extractNonThoughtJsonText(
    Map<String, dynamic> envelope,
    String rawBody,
  ) {
    final candidates = envelope['candidates'] as List<dynamic>? ?? [];
    if (candidates.isEmpty || candidates.first is! Map) {
      throw Exception(
        _formatGeminiDiagnostic(
          envelope,
          rawBody,
          'Gemini API returned no recipe candidates.',
        ),
      );
    }

    final first = Map<String, dynamic>.from(candidates.first as Map);
    final content = first['content'] is Map
        ? Map<String, dynamic>.from(first['content'] as Map)
        : const <String, dynamic>{};
    final parts = content['parts'] as List<dynamic>? ?? [];

    final nonThoughtChunks = <String>[];
    for (final rawPart in parts) {
      if (rawPart is! Map) continue;
      if (rawPart['thought'] == true) continue;
      final textVal = rawPart['text']?.toString();
      if (textVal != null && textVal.trim().isNotEmpty) {
        nonThoughtChunks.add(textVal);
      }
    }

    final jsonText = _stripJsonFences(nonThoughtChunks.join());
    if (jsonText.isEmpty) {
      throw Exception(
        _formatGeminiDiagnostic(
          envelope,
          rawBody,
          'Gemini API returned an empty recipe payload.',
        ),
      );
    }
    return jsonText;
  }

  Future<Recipe> _callGeminiStructuredOutput({
    required String apiKey,
    required String prompt,
    required RecipeSourceType sourceType,
    String? sourceUrl,
    String? sourceCreator,
    String? fallbackCoverUrl,
    void Function()? onMappingStage,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent',
    );

    Map<String, dynamic> buildRequestBody({required bool includeThinking}) {
      final genConfig = <String, dynamic>{
        'temperature': 0.25,
        'maxOutputTokens': 8192,
        'responseMimeType': 'application/json',
        'responseSchema': _geminiRecipeJsonSchema(),
      };
      if (includeThinking) {
        genConfig['thinkingConfig'] = {'thinkingBudget': 0};
      }
      return {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': prompt},
            ],
          },
        ],
        'generationConfig': genConfig,
      };
    }

    final headers = {
      'Content-Type': 'application/json',
      'x-goog-api-key': apiKey,
    };

    var response = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode(buildRequestBody(includeThinking: true)),
        )
        .timeout(const Duration(seconds: 45));

    // Retry once without thinkingConfig if the model rejects that parameter
    if (response.statusCode == 400 &&
        (response.body.toLowerCase().contains('thinkingconfig') ||
            response.body.toLowerCase().contains('thinkingbudget'))) {
      response = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode(buildRequestBody(includeThinking: false)),
          )
          .timeout(const Duration(seconds: 45));
    }

    onMappingStage?.call();

    if (response.statusCode != 200) {
      final snippet = response.body.length > 300
          ? response.body.substring(0, 300)
          : response.body;
      throw Exception('HTTP ${response.statusCode}: $snippet');
    }

    final envelope = jsonDecode(response.body) as Map<String, dynamic>;
    final jsonText = extractNonThoughtJsonText(envelope, response.body);

    Map<String, dynamic> parsed;
    try {
      parsed = jsonDecode(jsonText) as Map<String, dynamic>;
    } catch (e) {
      throw Exception(
        _formatGeminiDiagnostic(
          envelope,
          response.body,
          'Gemini API returned invalid JSON ($e).',
        ),
      );
    }

    return _mapGeminiJsonToRecipe(
      parsed,
      sourceType: sourceType,
      sourceUrl: sourceUrl,
      sourceCreator: sourceCreator,
      fallbackCoverUrl: fallbackCoverUrl,
    );
  }

  String _buildVideoExtractionPrompt(ExtractedVideoContext ctx) {
    return '''
You are an expert culinary AI assistant extracting a structured recipe from a social media cooking video.
Source platform: ${ctx.sourceType.label}
Video URL: ${ctx.url}
Title hint: ${ctx.titleHint.isEmpty ? '(derive from URL/content)' : ctx.titleHint}
Creator: ${ctx.creatorHint}
Transcript: ${ctx.transcriptText.isEmpty ? '(not provided — infer realistic detailed recipe matching the title/URL)' : ctx.transcriptText}
Caption/Description: ${ctx.captionText}

Extract a complete, cookable recipe following the exact JSON schema:
- Compute accurate gram equivalents (`grams`) for every ingredient.
- Provide 1–2 practical `substitutions` for key ingredients.
- Auto-assign 2–4 concise `categories` (e.g., Quick Meals, Baking, Chicken, Desserts, Pasta, High-Protein, Vegetarian).
- Inside each step's `instruction`, wrap exact ingredient quantities using this exact inline token syntax:
  `{{amt:<number>|<unit>|<grams>|<short ingredient label>}}`
  Example: `Whisk {{amt:1.5|cups|180|all-purpose flour}} with {{amt:2|tbsp|25|sugar}}.`
- Map each step to realistic sequential video `timestampStartSeconds` and `timestampEndSeconds` with a short `visualCue`.
- Whenever a step mentions resting, simmering, searing, marinating, chilling, or baking durations, emit an entry in `timers`.
''';
  }

  String _buildRawTextPrompt(String rawText) {
    return '''
You are an expert culinary AI assistant converting messy raw recipe text into a crisp, structured recipe.
Raw input text:
"""
$rawText
"""

Rules:
- Extract title, appealing 1-line subtitle, prepMinutes, cookMinutes, difficulty (easy/medium/hard), servings.
- Auto-tag 2–4 concise categories (e.g., Baking, Quick Meals, Chicken, Desserts, Pasta, Seafood).
- List every ingredient with numeric quantity, unit, accurate `grams` equivalent, grocery `aisle`, and helpful `substitutions`.
- Write clean numbered steps. Inside each step's `instruction`, wrap exact ingredient amounts using:
  `{{amt:<number>|<unit>|<grams>|<short ingredient label>}}`
- Detect every waiting, simmering, resting, chilling, frying, or baking duration and include it in `timers` (in seconds).
''';
  }

  Map<String, dynamic> _geminiRecipeJsonSchema() => {
        'type': 'OBJECT',
        'properties': {
          'title': {'type': 'STRING'},
          'subtitle': {'type': 'STRING'},
          'coverEmoji': {'type': 'STRING'},
          'prepMinutes': {'type': 'INTEGER'},
          'cookMinutes': {'type': 'INTEGER'},
          'difficulty': {
            'type': 'STRING',
            'enum': ['easy', 'medium', 'hard'],
          },
          'servings': {'type': 'INTEGER'},
          'servingUnit': {'type': 'STRING'},
          'categories': {
            'type': 'ARRAY',
            'items': {'type': 'STRING'},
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
                'prepNote': {'type': 'STRING'},
                'substitutions': {
                  'type': 'ARRAY',
                  'items': {
                    'type': 'OBJECT',
                    'properties': {
                      'name': {'type': 'STRING'},
                      'ratio': {'type': 'STRING'},
                      'note': {'type': 'STRING'},
                    },
                    'required': ['name', 'ratio', 'note'],
                  },
                },
              },
              'required': ['name', 'quantity', 'unit', 'grams', 'aisle'],
            },
          },
          'steps': {
            'type': 'ARRAY',
            'items': {
              'type': 'OBJECT',
              'properties': {
                'stepNumber': {'type': 'INTEGER'},
                'title': {'type': 'STRING'},
                'instruction': {'type': 'STRING'},
                'chefTip': {'type': 'STRING'},
                'timestampStartSeconds': {'type': 'INTEGER'},
                'timestampEndSeconds': {'type': 'INTEGER'},
                'timestampCaption': {'type': 'STRING'},
                'visualCue': {'type': 'STRING'},
                'timers': {
                  'type': 'ARRAY',
                  'items': {
                    'type': 'OBJECT',
                    'properties': {
                      'label': {'type': 'STRING'},
                      'durationSeconds': {'type': 'INTEGER'},
                      'triggerCue': {'type': 'STRING'},
                    },
                    'required': ['label', 'durationSeconds'],
                  },
                },
              },
              'required': ['stepNumber', 'title', 'instruction'],
            },
          },
        },
        'required': [
          'title',
          'subtitle',
          'prepMinutes',
          'cookMinutes',
          'difficulty',
          'servings',
          'categories',
          'ingredients',
          'steps',
        ],
      };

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
            : 60;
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

      steps.add(
        RecipeStep(
          id: '${recipeId}_step_$i',
          stepNumber: i + 1,
          title: (item['title'] ?? 'Step ${i + 1}').toString(),
          instruction: (item['instruction'] ?? '').toString(),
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

    // Parse ingredients with gram equivalents
    final ingredients = <RecipeIngredient>[];
    for (var i = 0; i < ingredientLines.length; i++) {
      final parsed = _parseIngredientLine(ingredientLines[i], '${recipeId}_ing_$i');
      if (parsed != null) ingredients.add(parsed);
    }

    if (ingredients.isEmpty) {
      ingredients.addAll([
        RecipeIngredient(
          id: '${recipeId}_ing_0',
          name: 'Olive oil',
          quantity: 1,
          unit: 'tbsp',
          grams: 14,
          aisle: 'Pantry',
        ),
        RecipeIngredient(
          id: '${recipeId}_ing_1',
          name: 'Garlic cloves',
          quantity: 2,
          unit: 'cloves',
          grams: 8,
          aisle: 'Produce',
        ),
      ]);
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
      subtitle: 'Auto-formatted from pasted text with gram conversions & timers.',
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

  /// Generates a realistic timestamped video recipe preview when offline / without an API key.
  Recipe _buildOfflineVideoRecipe(ExtractedVideoContext ctx) {
    final now = DateTime.now();
    final id = 'rec_${now.millisecondsSinceEpoch}';
    final lowerUrl = '${ctx.url} ${ctx.titleHint}'.toLowerCase();

    if (lowerUrl.contains('pasta') ||
        lowerUrl.contains('vodka') ||
        lowerUrl.contains('rigatoni') ||
        ctx.sourceType == RecipeSourceType.instagram) {
      return Recipe(
        id: id,
        title: ctx.titleHint.isNotEmpty
            ? ctx.titleHint
            : 'Spicy Chili-Garlic Creamy Vodka Rigatoni',
        subtitle: 'Silky caramelized tomato-cream pasta imported from ${ctx.sourceType.label}.',
        coverImageUrl: ctx.thumbnailUrl ??
            'https://images.unsplash.com/photo-1621996346565-e3dbc646d9a9?auto=format&fit=crop&w=1000&q=80',
        accentGradientColors: const [0xFFD64531, 0xFF7B241C],
        coverEmoji: '🍝',
        sourceType: ctx.sourceType,
        sourceUrl: ctx.url,
        sourceCreator: ctx.creatorHint,
        prepMinutes: 8,
        cookMinutes: 16,
        difficulty: RecipeDifficulty.easy,
        servings: 2,
        categories: const ['Pasta', 'Quick Meals', 'Vegetarian'],
        createdAt: now,
        ingredients: [
          RecipeIngredient(
            id: '${id}_i1',
            name: 'Rigatoni pasta',
            quantity: 8,
            unit: 'oz',
            grams: 225,
            aisle: 'Pantry',
            substitutions: const [
              IngredientSubstitution(
                name: 'Penne or paccheri',
                ratio: '1:1',
                note: 'Any ridged tube pasta traps the creamy sauce.',
              ),
            ],
          ),
          RecipeIngredient(
            id: '${id}_i2',
            name: 'Double-concentrated tomato paste',
            quantity: 3,
            unit: 'tbsp',
            grams: 48,
            aisle: 'Pantry',
          ),
          RecipeIngredient(
            id: '${id}_i3',
            name: 'Heavy cream',
            quantity: 0.5,
            unit: 'cup',
            grams: 120,
            aisle: 'Dairy',
            substitutions: const [
              IngredientSubstitution(
                name: 'Mascarpone cheese',
                ratio: '⅓ cup + pasta water',
                note: 'Extra glossy restaurant finish.',
              ),
            ],
          ),
          RecipeIngredient(
            id: '${id}_i4',
            name: 'Unsalted butter',
            quantity: 2,
            unit: 'tbsp',
            grams: 28,
            aisle: 'Dairy',
          ),
          RecipeIngredient(
            id: '${id}_i5',
            name: 'Parmigiano-Reggiano (grated)',
            quantity: 0.5,
            unit: 'cup',
            grams: 45,
            aisle: 'Dairy',
          ),
          RecipeIngredient(
            id: '${id}_i6',
            name: 'Calabrian chili flakes',
            quantity: 1,
            unit: 'tsp',
            grams: 3,
            aisle: 'Spices',
          ),
        ],
        steps: [
          RecipeStep(
            id: '${id}_s1',
            stepNumber: 1,
            title: 'Boil Rigatoni to Al Dente',
            instruction:
                'Cook {{amt:8|oz|225|rigatoni pasta}} in heavily salted boiling water for 10 minutes until just shy of al dente. Reserve ½ cup starchy pasta water before draining.',
            timestamp: const VideoTimestampClip(
              startSeconds: 2,
              endSeconds: 14,
              caption: 'Salting pasta water & pulling rigatoni 1 min early',
              visualCue: 'Bite a tube — a tiny white hairline should remain inside.',
            ),
            timers: [
              StepTimerConfig(
                id: '${id}_t1',
                label: 'Boil Rigatoni',
                durationSeconds: 600,
                triggerCue: 'Boiling detected (10 min)',
              ),
            ],
          ),
          RecipeStep(
            id: '${id}_s2',
            stepNumber: 2,
            title: 'Caramelize Tomato Paste',
            instruction:
                'Melt {{amt:2|tbsp|28|butter}} over medium heat, add {{amt:3|tbsp|48|tomato paste}} and {{amt:1|tsp|3|chili flakes}}, and cook for 3 minutes until darkened to brick-red.',
            timestamp: const VideoTimestampClip(
              startSeconds: 15,
              endSeconds: 31,
              caption: 'Toasting tomato paste to unlock sweet umami',
              visualCue: 'Paste shifts from bright scarlet to deep rust-red.',
            ),
            timers: [
              StepTimerConfig(
                id: '${id}_t2',
                label: 'Caramelize Paste',
                durationSeconds: 180,
                triggerCue: 'Cooking duration detected (3 min)',
              ),
            ],
          ),
          RecipeStep(
            id: '${id}_s3',
            stepNumber: 3,
            title: 'Emulsify Cream & Toss',
            instruction:
                'Swirl in {{amt:0.5|cup|120|heavy cream}} and simmer 2 minutes. Toss in the rigatoni, {{amt:0.5|cup|45|grated parmesan}}, and splashes of pasta water until glossy.',
            timestamp: const VideoTimestampClip(
              startSeconds: 32,
              endSeconds: 51,
              caption: 'Emulsifying sauce with starchy pasta water',
              visualCue: 'Sauce clings tightly to every rigatoni ridge.',
            ),
            timers: [
              StepTimerConfig(
                id: '${id}_t3',
                label: 'Simmer Sauce',
                durationSeconds: 120,
                triggerCue: 'Simmering detected (2 min)',
              ),
            ],
          ),
        ],
      );
    }

    return Recipe(
      id: id,
      title: ctx.titleHint.isNotEmpty
          ? ctx.titleHint
          : 'Crispy Chili-Oil Scallion Smash Noodles',
      subtitle: '10-minute aromatic noodle bowl extracted from ${ctx.sourceType.label}.',
      coverImageUrl: ctx.thumbnailUrl ??
          'https://images.unsplash.com/photo-1569718212165-3a8278d5f624?auto=format&fit=crop&w=1000&q=80',
      accentGradientColors: const [0xFFCC4B24, 0xFF5A1D12],
      coverEmoji: '🍜',
      sourceType: ctx.sourceType,
      sourceUrl: ctx.url,
      sourceCreator: ctx.creatorHint,
      prepMinutes: 6,
      cookMinutes: 8,
      difficulty: RecipeDifficulty.easy,
      servings: 2,
      categories: const ['Quick Meals', 'Asian', 'Noodles'],
      createdAt: now,
      ingredients: [
        RecipeIngredient(
          id: '${id}_i1',
          name: 'Wide wheat knife-cut noodles',
          quantity: 7,
          unit: 'oz',
          grams: 200,
          aisle: 'International',
          substitutions: const [
            IngredientSubstitution(
              name: 'Udon or ramen noodles',
              ratio: '1:1',
              note: 'Rinse briefly only if starch feels too thick.',
            ),
          ],
        ),
        RecipeIngredient(
          id: '${id}_i2',
          name: 'Scallions (whites & greens separated)',
          quantity: 4,
          unit: 'stalks',
          grams: 60,
          aisle: 'Produce',
        ),
        RecipeIngredient(
          id: '${id}_i3',
          name: 'Neutral oil (for sizzling)',
          quantity: 3,
          unit: 'tbsp',
          grams: 42,
          aisle: 'Pantry',
        ),
        RecipeIngredient(
          id: '${id}_i4',
          name: 'Korean chili flakes (gochugaru)',
          quantity: 1.5,
          unit: 'tbsp',
          grams: 12,
          aisle: 'Spices',
        ),
        RecipeIngredient(
          id: '${id}_i5',
          name: 'Soy sauce + black vinegar',
          quantity: 3,
          unit: 'tbsp',
          grams: 45,
          aisle: 'International',
        ),
      ],
      steps: [
        RecipeStep(
          id: '${id}_s1',
          stepNumber: 1,
          title: 'Boil Noodles Until Chewy',
          instruction:
              'Boil {{amt:7|oz|200|knife-cut noodles}} for 5 minutes until springy and chewy, then drain cleanly into a heatproof serving bowl.',
          timestamp: const VideoTimestampClip(
            startSeconds: 3,
            endSeconds: 16,
            caption: 'Cooking wide ribbon noodles until bouncy',
            visualCue: 'Edges turn slightly translucent with a firm bite.',
          ),
          timers: [
            StepTimerConfig(
              id: '${id}_t1',
              label: 'Boil Noodles',
              durationSeconds: 300,
              triggerCue: 'Boiling detected (5 min)',
            ),
          ],
        ),
        RecipeStep(
          id: '${id}_s2',
          stepNumber: 2,
          title: 'Build Aromatics Pile & Sizzle',
          instruction:
              'Pile {{amt:4|stalks|60|chopped scallions}} and {{amt:1.5|tbsp|12|chili flakes}} right on top of the noodles. Heat {{amt:3|tbsp|42|neutral oil}} for 90 seconds until wispy hot, then pour directly over the pile to sizzle.',
          timestamp: const VideoTimestampClip(
            startSeconds: 17,
            endSeconds: 35,
            caption: 'Pouring smoking hot oil over chili & scallions',
            visualCue: 'Instant crackling aroma blooms as the chili oil turns crimson.',
          ),
          timers: [
            StepTimerConfig(
              id: '${id}_t2',
              label: 'Heat Sizzle Oil',
              durationSeconds: 90,
              triggerCue: 'Heating detected (90 sec)',
            ),
          ],
        ),
        RecipeStep(
          id: '${id}_s3',
          stepNumber: 3,
          title: 'Dress & Toss Rapidly',
          instruction:
              'Pour in {{amt:3|tbsp|45|soy sauce & black vinegar}} and toss thoroughly with chopsticks for 30 seconds until every ribbon gleams.',
          timestamp: const VideoTimestampClip(
            startSeconds: 36,
            endSeconds: 48,
            caption: 'Tossing glossy chili-oil ribbons to serve',
            visualCue: 'Serve immediately while fragrant and hot.',
          ),
        ),
      ],
    );
  }

  /// Auto-detects cooking durations in natural step prose (minutes/seconds/hours).
  static List<StepTimerConfig> detectTimersInText(String text, String idPrefix) {
    final timers = <StepTimerConfig>[];
    final regex = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:to\s*\d+\s*)?(hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)\b',
      caseSensitive: false,
    );
    final matches = regex.allMatches(text);
    var idx = 0;
    for (final m in matches) {
      final numVal = double.tryParse(m.group(1) ?? '') ?? 0;
      final unit = (m.group(2) ?? '').toLowerCase();
      if (numVal <= 0) continue;

      int seconds;
      if (unit.startsWith('h')) {
        seconds = (numVal * 3600).round();
      } else if (unit.startsWith('m')) {
        seconds = (numVal * 60).round();
      } else {
        seconds = numVal.round();
      }

      if (seconds < 10) continue;

      final label = _inferTimerLabel(text, m.start);
      timers.add(
        StepTimerConfig(
          id: '${idPrefix}_t$idx',
          label: label,
          durationSeconds: seconds,
          triggerCue: 'Detected "${m.group(0)}"',
        ),
      );
      idx++;
    }
    return timers;
  }

  static String _inferTimerLabel(String text, int matchStart) {
    final windowStart = math.max(0, matchStart - 36);
    final snippet = text.substring(windowStart, matchStart).toLowerCase();
    if (snippet.contains('bake')) return 'Bake';
    if (snippet.contains('simmer')) return 'Simmer';
    if (snippet.contains('rest')) return 'Rest';
    if (snippet.contains('chill') || snippet.contains('fridge')) return 'Chill';
    if (snippet.contains('fry') || snippet.contains('crisp')) return 'Fry';
    if (snippet.contains('sear')) return 'Sear';
    if (snippet.contains('boil')) return 'Boil';
    if (snippet.contains('roast')) return 'Roast';
    if (snippet.contains('marinat')) return 'Marinate';
    if (snippet.contains('saut')) return 'Sauté';
    return 'Step Timer';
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
