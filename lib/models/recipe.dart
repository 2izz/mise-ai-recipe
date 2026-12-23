import 'dart:math' as math;

enum RecipeDifficulty { easy, medium, hard }

extension RecipeDifficultyX on RecipeDifficulty {
  String get label => switch (this) {
        RecipeDifficulty.easy => 'Easy',
        RecipeDifficulty.medium => 'Medium',
        RecipeDifficulty.hard => 'Hard',
      };

  static RecipeDifficulty fromString(String? value) {
    switch (value?.toLowerCase().trim()) {
      case 'medium':
      case 'moderate':
      case 'intermediate':
        return RecipeDifficulty.medium;
      case 'hard':
      case 'advanced':
      case 'challenging':
        return RecipeDifficulty.hard;
      default:
        return RecipeDifficulty.easy;
    }
  }
}

enum RecipeSourceType { tiktok, youtube, instagram, webVideo, textPaste, manual }

extension RecipeSourceTypeX on RecipeSourceType {
  String get label => switch (this) {
        RecipeSourceType.tiktok => 'TikTok',
        RecipeSourceType.youtube => 'YouTube',
        RecipeSourceType.instagram => 'Instagram Reels',
        RecipeSourceType.webVideo => 'Video Link',
        RecipeSourceType.textPaste => 'Text Paste',
        RecipeSourceType.manual => 'Manual',
      };

  String get shortBadge => switch (this) {
        RecipeSourceType.tiktok => 'TikTok',
        RecipeSourceType.youtube => 'YouTube',
        RecipeSourceType.instagram => 'Reels',
        RecipeSourceType.webVideo => 'Video',
        RecipeSourceType.textPaste => 'Text',
        RecipeSourceType.manual => 'Custom',
      };

  static RecipeSourceType fromString(String? value) {
    return RecipeSourceType.values.firstWhere(
      (e) => e.name.toLowerCase() == value?.toLowerCase(),
      orElse: () => RecipeSourceType.textPaste,
    );
  }

  static RecipeSourceType detectFromUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('tiktok.com') || lower.contains('vm.tiktok')) {
      return RecipeSourceType.tiktok;
    }
    if (lower.contains('youtube.com') || lower.contains('youtu.be')) {
      return RecipeSourceType.youtube;
    }
    if (lower.contains('instagram.com') || lower.contains('instagr.am')) {
      return RecipeSourceType.instagram;
    }
    return RecipeSourceType.webVideo;
  }
}

class IngredientSubstitution {
  final String name;
  final String ratio;
  final String note;

  const IngredientSubstitution({
    required this.name,
    required this.ratio,
    required this.note,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'ratio': ratio,
        'note': note,
      };

  factory IngredientSubstitution.fromJson(Map<String, dynamic> json) {
    return IngredientSubstitution(
      name: (json['name'] ?? '').toString(),
      ratio: (json['ratio'] ?? '1:1').toString(),
      note: (json['note'] ?? '').toString(),
    );
  }
}

class RecipeIngredient {
  final String id;
  final String name;
  final double quantity;
  final String unit;
  final double? grams;
  final String aisle;
  final String? prepNote;
  final List<IngredientSubstitution> substitutions;
  final String? activeSubstitution;

  const RecipeIngredient({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unit,
    this.grams,
    this.aisle = 'Pantry',
    this.prepNote,
    this.substitutions = const [],
    this.activeSubstitution,
  });

  String get displayName => activeSubstitution ?? name;

  bool get isConvertibleToGrams => grams != null && grams! > 0;

  String formattedAmount({
    required double scale,
    required bool useGrams,
  }) {
    if (useGrams && isConvertibleToGrams) {
      final scaledGrams = grams! * scale;
      return '${formatCompactNumber(scaledGrams)} g';
    }
    final scaledQty = quantity * scale;
    final qtyStr = formatCulinaryQuantity(scaledQty);
    final trimmedUnit = unit.trim();
    if (trimmedUnit.isEmpty) return qtyStr;
    return '$qtyStr $trimmedUnit';
  }

  RecipeIngredient copyWith({
    String? id,
    String? name,
    double? quantity,
    String? unit,
    double? grams,
    bool clearGrams = false,
    String? aisle,
    String? prepNote,
    List<IngredientSubstitution>? substitutions,
    String? activeSubstitution,
    bool clearSubstitution = false,
  }) {
    return RecipeIngredient(
      id: id ?? this.id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      grams: clearGrams ? null : (grams ?? this.grams),
      aisle: aisle ?? this.aisle,
      prepNote: prepNote ?? this.prepNote,
      substitutions: substitutions ?? this.substitutions,
      activeSubstitution:
          clearSubstitution ? null : (activeSubstitution ?? this.activeSubstitution),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'grams': grams,
        'aisle': aisle,
        'prepNote': prepNote,
        'substitutions': substitutions.map((e) => e.toJson()).toList(),
        'activeSubstitution': activeSubstitution,
      };

  factory RecipeIngredient.fromJson(Map<String, dynamic> json) {
    return RecipeIngredient(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      quantity: (json['quantity'] is num)
          ? (json['quantity'] as num).toDouble()
          : double.tryParse('${json['quantity']}') ?? 1,
      unit: (json['unit'] ?? '').toString(),
      grams: (json['grams'] is num)
          ? (json['grams'] as num).toDouble()
          : double.tryParse('${json['grams']}'),
      aisle: (json['aisle'] ?? 'Pantry').toString(),
      prepNote: json['prepNote']?.toString(),
      substitutions: (json['substitutions'] as List<dynamic>? ?? [])
          .map((e) => IngredientSubstitution.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      activeSubstitution: json['activeSubstitution']?.toString(),
    );
  }
}

class VideoTimestampClip {
  final int startSeconds;
  final int endSeconds;
  final String caption;
  final String visualCue;

  const VideoTimestampClip({
    required this.startSeconds,
    required this.endSeconds,
    required this.caption,
    required this.visualCue,
  });

  int get durationSeconds => math.max(1, endSeconds - startSeconds);

  String get formattedRange =>
      '${formatTimestamp(startSeconds)} – ${formatTimestamp(endSeconds)}';

  VideoTimestampClip copyWith({
    int? startSeconds,
    int? endSeconds,
    String? caption,
    String? visualCue,
  }) {
    return VideoTimestampClip(
      startSeconds: startSeconds ?? this.startSeconds,
      endSeconds: endSeconds ?? this.endSeconds,
      caption: caption ?? this.caption,
      visualCue: visualCue ?? this.visualCue,
    );
  }

  Map<String, dynamic> toJson() => {
        'startSeconds': startSeconds,
        'endSeconds': endSeconds,
        'caption': caption,
        'visualCue': visualCue,
      };

  factory VideoTimestampClip.fromJson(Map<String, dynamic> json) {
    return VideoTimestampClip(
      startSeconds: (json['startSeconds'] is num)
          ? (json['startSeconds'] as num).toInt()
          : int.tryParse('${json['startSeconds']}') ?? 0,
      endSeconds: (json['endSeconds'] is num)
          ? (json['endSeconds'] as num).toInt()
          : int.tryParse('${json['endSeconds']}') ?? 15,
      caption: (json['caption'] ?? '').toString(),
      visualCue: (json['visualCue'] ?? '').toString(),
    );
  }
}

class StepTimerConfig {
  final String id;
  final String label;
  final int durationSeconds;
  final String triggerCue;

  const StepTimerConfig({
    required this.id,
    required this.label,
    required this.durationSeconds,
    this.triggerCue = 'Auto-detected',
  });

  String get formattedDuration => formatTimerDuration(durationSeconds);

  StepTimerConfig copyWith({
    String? id,
    String? label,
    int? durationSeconds,
    String? triggerCue,
  }) {
    return StepTimerConfig(
      id: id ?? this.id,
      label: label ?? this.label,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      triggerCue: triggerCue ?? this.triggerCue,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'durationSeconds': durationSeconds,
        'triggerCue': triggerCue,
      };

  factory StepTimerConfig.fromJson(Map<String, dynamic> json) {
    return StepTimerConfig(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? 'Timer').toString(),
      durationSeconds: (json['durationSeconds'] is num)
          ? (json['durationSeconds'] as num).toInt()
          : int.tryParse('${json['durationSeconds']}') ?? 60,
      triggerCue: (json['triggerCue'] ?? 'Auto-detected').toString(),
    );
  }
}

class RecipeStep {
  final String id;
  final int stepNumber;
  final String title;

  /// Instruction text supporting inline dynamic ingredient tokens:
  /// `{{amt:<quantity>|<unit>|<gramsOrEmpty>|<label>}}`
  /// When rendered, these appear as bolded inline ingredient amounts that
  /// scale dynamically with serving multipliers and gram unit conversion.
  final String instruction;
  final VideoTimestampClip? timestamp;
  final List<StepTimerConfig> timers;
  final String? chefTip;

  const RecipeStep({
    required this.id,
    required this.stepNumber,
    required this.title,
    required this.instruction,
    this.timestamp,
    this.timers = const [],
    this.chefTip,
  });

  RecipeStep copyWith({
    String? id,
    int? stepNumber,
    String? title,
    String? instruction,
    VideoTimestampClip? timestamp,
    bool clearTimestamp = false,
    List<StepTimerConfig>? timers,
    String? chefTip,
  }) {
    return RecipeStep(
      id: id ?? this.id,
      stepNumber: stepNumber ?? this.stepNumber,
      title: title ?? this.title,
      instruction: instruction ?? this.instruction,
      timestamp: clearTimestamp ? null : (timestamp ?? this.timestamp),
      timers: timers ?? this.timers,
      chefTip: chefTip ?? this.chefTip,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'stepNumber': stepNumber,
        'title': title,
        'instruction': instruction,
        'timestamp': timestamp?.toJson(),
        'timers': timers.map((e) => e.toJson()).toList(),
        'chefTip': chefTip,
      };

  factory RecipeStep.fromJson(Map<String, dynamic> json) {
    final stepId = (json['id'] ?? '').toString();
    final stepTitle = (json['title'] ?? '').toString();
    final stepInstruction = (json['instruction'] ?? '').toString();

    var parsedTimers = (json['timers'] as List<dynamic>? ?? [])
        .map((e) => StepTimerConfig.fromJson(Map<String, dynamic>.from(e as Map)))
        .where((t) => t.durationSeconds >= 10)
        .toList();

    // Honor single `timerSeconds` field if provided without `timers` array
    if (parsedTimers.isEmpty && json['timerSeconds'] is num) {
      final ts = (json['timerSeconds'] as num).toInt();
      if (ts >= 10) {
        parsedTimers = [
          StepTimerConfig(
            id: '${stepId}_t0',
            label: stepTitle.isNotEmpty ? stepTitle : 'Step Timer',
            durationSeconds: ts,
            triggerCue: 'AI timer',
          ),
        ];
      }
    }

    // Regex fallback so no timed step ever lacks a tappable timer pill
    if (parsedTimers.isEmpty) {
      parsedTimers = detectStepTimersInText(
        '$stepTitle. $stepInstruction',
        stepId.isEmpty ? 'step' : stepId,
      );
    }

    return RecipeStep(
      id: stepId,
      stepNumber: (json['stepNumber'] is num)
          ? (json['stepNumber'] as num).toInt()
          : int.tryParse('${json['stepNumber']}') ?? 1,
      title: stepTitle,
      instruction: stepInstruction,
      timestamp: json['timestamp'] is Map
          ? VideoTimestampClip.fromJson(
              Map<String, dynamic>.from(json['timestamp'] as Map),
            )
          : null,
      timers: parsedTimers,
      chefTip: json['chefTip']?.toString(),
    );
  }

  /// Always returns explicit timers OR regex-detected timers from step text.
  List<StepTimerConfig> get effectiveTimers {
    if (timers.isNotEmpty) return timers;
    return detectStepTimersInText(
      '$title. $instruction',
      id.isEmpty ? 'step_$stepNumber' : id,
    );
  }
}

class CookLogEntry {
  final String id;
  final DateTime cookedAt;
  final int rating;
  final String notes;
  final String? photoPath;

  const CookLogEntry({
    required this.id,
    required this.cookedAt,
    required this.rating,
    required this.notes,
    this.photoPath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'cookedAt': cookedAt.toIso8601String(),
        'rating': rating,
        'notes': notes,
        'photoPath': photoPath,
      };

  factory CookLogEntry.fromJson(Map<String, dynamic> json) {
    return CookLogEntry(
      id: (json['id'] ?? '').toString(),
      cookedAt: DateTime.tryParse('${json['cookedAt']}') ?? DateTime.now(),
      rating: (json['rating'] is num) ? (json['rating'] as num).toInt() : 5,
      notes: (json['notes'] ?? '').toString(),
      photoPath: json['photoPath']?.toString(),
    );
  }
}

class Recipe {
  final String id;
  final String title;
  final String subtitle;
  final String? coverImageUrl;
  final double? heroThumbnailSeconds;
  final List<int> accentGradientColors;
  final String coverEmoji;
  final RecipeSourceType sourceType;
  final String? sourceUrl;
  final String? sourceCreator;
  final int prepMinutes;
  final int cookMinutes;
  final RecipeDifficulty difficulty;
  final int servings;
  final String servingUnit;
  final List<String> categories;
  final List<RecipeIngredient> ingredients;
  final List<RecipeStep> steps;
  final String personalNotes;
  final double? rating;
  final List<CookLogEntry> cookLogs;
  final DateTime createdAt;
  final bool isFavorite;

  const Recipe({
    required this.id,
    required this.title,
    required this.subtitle,
    this.coverImageUrl,
    this.heroThumbnailSeconds,
    this.accentGradientColors = const [0xFFE85D2F, 0xFF8C2D19],
    this.coverEmoji = '🍳',
    this.sourceType = RecipeSourceType.textPaste,
    this.sourceUrl,
    this.sourceCreator,
    required this.prepMinutes,
    required this.cookMinutes,
    required this.difficulty,
    required this.servings,
    this.servingUnit = 'servings',
    required this.categories,
    required this.ingredients,
    required this.steps,
    this.personalNotes = '',
    this.rating,
    this.cookLogs = const [],
    required this.createdAt,
    this.isFavorite = false,
  });

  int get totalMinutes => prepMinutes + cookMinutes;

  bool get hasVideoClips => steps.any((s) => s.timestamp != null);

  Recipe copyWith({
    String? id,
    String? title,
    String? subtitle,
    String? coverImageUrl,
    double? heroThumbnailSeconds,
    List<int>? accentGradientColors,
    String? coverEmoji,
    RecipeSourceType? sourceType,
    String? sourceUrl,
    String? sourceCreator,
    int? prepMinutes,
    int? cookMinutes,
    RecipeDifficulty? difficulty,
    int? servings,
    String? servingUnit,
    List<String>? categories,
    List<RecipeIngredient>? ingredients,
    List<RecipeStep>? steps,
    String? personalNotes,
    double? rating,
    List<CookLogEntry>? cookLogs,
    DateTime? createdAt,
    bool? isFavorite,
  }) {
    return Recipe(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      heroThumbnailSeconds: heroThumbnailSeconds ?? this.heroThumbnailSeconds,
      accentGradientColors: accentGradientColors ?? this.accentGradientColors,
      coverEmoji: coverEmoji ?? this.coverEmoji,
      sourceType: sourceType ?? this.sourceType,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      sourceCreator: sourceCreator ?? this.sourceCreator,
      prepMinutes: prepMinutes ?? this.prepMinutes,
      cookMinutes: cookMinutes ?? this.cookMinutes,
      difficulty: difficulty ?? this.difficulty,
      servings: servings ?? this.servings,
      servingUnit: servingUnit ?? this.servingUnit,
      categories: categories ?? this.categories,
      ingredients: ingredients ?? this.ingredients,
      steps: steps ?? this.steps,
      personalNotes: personalNotes ?? this.personalNotes,
      rating: rating ?? this.rating,
      cookLogs: cookLogs ?? this.cookLogs,
      createdAt: createdAt ?? this.createdAt,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'coverImageUrl': coverImageUrl,
        'heroThumbnailSeconds': heroThumbnailSeconds,
        'accentGradientColors': accentGradientColors,
        'coverEmoji': coverEmoji,
        'sourceType': sourceType.name,
        'sourceUrl': sourceUrl,
        'sourceCreator': sourceCreator,
        'prepMinutes': prepMinutes,
        'cookMinutes': cookMinutes,
        'difficulty': difficulty.name,
        'servings': servings,
        'servingUnit': servingUnit,
        'categories': categories,
        'ingredients': ingredients.map((e) => e.toJson()).toList(),
        'steps': steps.map((e) => e.toJson()).toList(),
        'personalNotes': personalNotes,
        'rating': rating,
        'cookLogs': cookLogs.map((e) => e.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'isFavorite': isFavorite,
      };

  factory Recipe.fromJson(Map<String, dynamic> json) {
    return Recipe(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      coverImageUrl: (json['coverImageUrl'] ?? json['imageUrl'])?.toString(),
      heroThumbnailSeconds: (json['heroThumbnailSeconds'] is num)
          ? (json['heroThumbnailSeconds'] as num).toDouble()
          : double.tryParse('${json['heroThumbnailSeconds'] ?? ''}'),
      accentGradientColors: (json['accentGradientColors'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [0xFFE85D2F, 0xFF8C2D19],
      coverEmoji: (json['coverEmoji'] ?? '🍳').toString(),
      sourceType: RecipeSourceTypeX.fromString(json['sourceType']?.toString()),
      sourceUrl: json['sourceUrl']?.toString(),
      sourceCreator: json['sourceCreator']?.toString(),
      prepMinutes: (json['prepMinutes'] is num)
          ? (json['prepMinutes'] as num).toInt()
          : int.tryParse('${json['prepMinutes']}') ?? 10,
      cookMinutes: (json['cookMinutes'] is num)
          ? (json['cookMinutes'] as num).toInt()
          : int.tryParse('${json['cookMinutes']}') ?? 15,
      difficulty: RecipeDifficultyX.fromString(json['difficulty']?.toString()),
      servings: (json['servings'] is num)
          ? (json['servings'] as num).toInt()
          : int.tryParse('${json['servings']}') ?? 2,
      servingUnit: (json['servingUnit'] ?? 'servings').toString(),
      categories: (json['categories'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      ingredients: (json['ingredients'] as List<dynamic>? ?? [])
          .map((e) => RecipeIngredient.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      steps: (json['steps'] as List<dynamic>? ?? [])
          .map((e) => RecipeStep.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      personalNotes: (json['personalNotes'] ?? '').toString(),
      rating: (json['rating'] is num) ? (json['rating'] as num).toDouble() : null,
      cookLogs: (json['cookLogs'] as List<dynamic>? ?? [])
          .map((e) => CookLogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime.now(),
      isFavorite: json['isFavorite'] == true,
    );
  }
}

/// Formats decimal quantities into friendly cooking fractions (`1/4`, `1/2`, `3/4`, `1 1/2`).
String formatCulinaryQuantity(double value) {
  if (value <= 0) return '0';
  final whole = value.floor();
  final frac = value - whole;

  const fractions = <(double, String)>[
    (0.0, ''),
    (0.125, '⅛'),
    (0.25, '¼'),
    (0.333, '⅓'),
    (0.5, '½'),
    (0.667, '⅔'),
    (0.75, '¾'),
    (1.0, '1'),
  ];

  for (final (target, symbol) in fractions) {
    if ((frac - target).abs() < 0.045) {
      if (target == 1.0) return '${whole + 1}';
      if (symbol.isEmpty) return '$whole';
      return whole == 0 ? symbol : '$whole $symbol';
    }
  }
  return formatCompactNumber(value);
}

String formatCompactNumber(double value) {
  if ((value - value.roundToDouble()).abs() < 0.05) {
    return value.round().toString();
  }
  final s = value.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

String formatTimestamp(int totalSeconds) {
  final clamped = math.max(0, totalSeconds);
  final mins = clamped ~/ 60;
  final secs = clamped % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

String formatTimerDuration(int totalSeconds) {
  final clamped = math.max(0, totalSeconds);
  final hours = clamped ~/ 3600;
  final mins = (clamped % 3600) ~/ 60;
  final secs = clamped % 60;
  if (hours > 0) {
    return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

int _unitToSeconds(String unit) {
  final u = unit.toLowerCase().trim();
  if (u.startsWith('h')) return 3600;
  if (u.startsWith('m')) return 60;
  return 1;
}

String _inferStepTimerLabel(String text, int matchStart) {
  final windowStart = math.max(0, matchStart - 40);
  final snippet = text.substring(windowStart, matchStart).toLowerCase();
  if (snippet.contains('bake')) return 'Bake';
  if (snippet.contains('simmer')) return 'Simmer';
  if (snippet.contains('rest')) return 'Rest';
  if (snippet.contains('cool')) return 'Cool';
  if (snippet.contains('chill') || snippet.contains('fridge')) return 'Chill';
  if (snippet.contains('freeze')) return 'Freeze';
  if (snippet.contains('fry') || snippet.contains('crisp')) return 'Fry';
  if (snippet.contains('sear')) return 'Sear';
  if (snippet.contains('boil')) return 'Boil';
  if (snippet.contains('roast')) return 'Roast';
  if (snippet.contains('marinat')) return 'Marinate';
  if (snippet.contains('whip') || snippet.contains('cream')) return 'Whip';
  if (snippet.contains('saut')) return 'Sauté';
  return 'Step Timer';
}

/// Regex fallback that parses single durations, hyphenated ranges
/// (`10-12 minutes` -> 660 sec), and mixed-unit ranges
/// (`30 minutes - 1 hour` -> 1800 sec) so no timed step ever lacks a timer pill.
List<StepTimerConfig> detectStepTimersInText(String text, String idPrefix) {
  const unitPat = r'(?:hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)';
  final regex = RegExp(
    '(\\d+(?:\\.\\d+)?)\\s*($unitPat)\\s*(?:[-–—]|to)\\s*(\\d+(?:\\.\\d+)?)\\s*($unitPat)\\b'
    '|(\\d+(?:\\.\\d+)?)\\s*(?:[-–—]|to)\\s*(\\d+(?:\\.\\d+)?)\\s*($unitPat)\\b'
    '|(\\d+(?:\\.\\d+)?)\\s*($unitPat)\\b',
    caseSensitive: false,
  );

  final timers = <StepTimerConfig>[];
  final seenSeconds = <int>{};
  var idx = 0;

  for (final m in regex.allMatches(text)) {
    var seconds = 0;
    if (m.group(1) != null && m.group(2) != null) {
      // Mixed-unit range (e.g. "30 minutes - 1 hour" -> 1800s safe lower bound)
      final firstVal = double.tryParse(m.group(1)!) ?? 0;
      seconds = (firstVal * _unitToSeconds(m.group(2)!)).round();
    } else if (m.group(5) != null && m.group(6) != null && m.group(7) != null) {
      // Same-unit range (e.g. "10-12 minutes" -> 11 min = 660s)
      final lo = double.tryParse(m.group(5)!) ?? 0;
      final hi = double.tryParse(m.group(6)!) ?? 0;
      final avg = (lo + hi) / 2.0;
      seconds = (avg * _unitToSeconds(m.group(7)!)).round();
    } else if (m.group(8) != null && m.group(9) != null) {
      final val = double.tryParse(m.group(8)!) ?? 0;
      seconds = (val * _unitToSeconds(m.group(9)!)).round();
    }

    if (seconds < 10 || seenSeconds.contains(seconds)) continue;
    seenSeconds.add(seconds);

    timers.add(
      StepTimerConfig(
        id: '${idPrefix}_t$idx',
        label: _inferStepTimerLabel(text, m.start),
        durationSeconds: seconds,
        triggerCue: 'Detected "${m.group(0)!.trim()}"',
      ),
    );
    idx++;
  }
  return timers;
}
