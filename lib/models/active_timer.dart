import 'recipe.dart';

class ActiveTimer {
  final String id;
  final String label;
  final String recipeTitle;
  final int stepNumber;
  final int totalSeconds;
  final int remainingSeconds;
  final bool isRunning;
  final bool isFinished;

  /// Exact target completion epoch timestamp (milliseconds since epoch) while
  /// running so timers stay 100% accurate across backgrounding / app switching.
  final int? endTimestampMs;

  const ActiveTimer({
    required this.id,
    required this.label,
    required this.recipeTitle,
    required this.stepNumber,
    required this.totalSeconds,
    required this.remainingSeconds,
    required this.isRunning,
    required this.isFinished,
    this.endTimestampMs,
  });

  double get progress {
    if (totalSeconds <= 0) return 1.0;
    return (1.0 - (remainingSeconds / totalSeconds)).clamp(0.0, 1.0);
  }

  String get formattedRemaining => formatTimerDuration(remainingSeconds);

  /// Recalculates remaining seconds from [endTimestampMs] against [nowMs].
  int computeRemainingAt(int nowMs) {
    if (!isRunning || endTimestampMs == null) return remainingSeconds;
    final diffMs = endTimestampMs! - nowMs;
    if (diffMs <= 0) return 0;
    return (diffMs / 1000).ceil();
  }

  ActiveTimer copyWith({
    String? id,
    String? label,
    String? recipeTitle,
    int? stepNumber,
    int? totalSeconds,
    int? remainingSeconds,
    bool? isRunning,
    bool? isFinished,
    int? endTimestampMs,
    bool clearEndTimestamp = false,
  }) {
    return ActiveTimer(
      id: id ?? this.id,
      label: label ?? this.label,
      recipeTitle: recipeTitle ?? this.recipeTitle,
      stepNumber: stepNumber ?? this.stepNumber,
      totalSeconds: totalSeconds ?? this.totalSeconds,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      isRunning: isRunning ?? this.isRunning,
      isFinished: isFinished ?? this.isFinished,
      endTimestampMs:
          clearEndTimestamp ? null : (endTimestampMs ?? this.endTimestampMs),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'recipeTitle': recipeTitle,
        'stepNumber': stepNumber,
        'totalSeconds': totalSeconds,
        'remainingSeconds': remainingSeconds,
        'isRunning': isRunning,
        'isFinished': isFinished,
        'endTimestampMs': endTimestampMs,
      };

  factory ActiveTimer.fromJson(Map<String, dynamic> json) {
    return ActiveTimer(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? 'Timer').toString(),
      recipeTitle: (json['recipeTitle'] ?? '').toString(),
      stepNumber: (json['stepNumber'] is num)
          ? (json['stepNumber'] as num).toInt()
          : 1,
      totalSeconds: (json['totalSeconds'] is num)
          ? (json['totalSeconds'] as num).toInt()
          : 60,
      remainingSeconds: (json['remainingSeconds'] is num)
          ? (json['remainingSeconds'] as num).toInt()
          : 0,
      isRunning: json['isRunning'] == true,
      isFinished: json['isFinished'] == true,
      endTimestampMs: (json['endTimestampMs'] is num)
          ? (json['endTimestampMs'] as num).toInt()
          : null,
    );
  }
}
