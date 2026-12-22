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

  const ActiveTimer({
    required this.id,
    required this.label,
    required this.recipeTitle,
    required this.stepNumber,
    required this.totalSeconds,
    required this.remainingSeconds,
    required this.isRunning,
    required this.isFinished,
  });

  double get progress {
    if (totalSeconds <= 0) return 1.0;
    return (1.0 - (remainingSeconds / totalSeconds)).clamp(0.0, 1.0);
  }

  String get formattedRemaining => formatTimerDuration(remainingSeconds);

  ActiveTimer copyWith({
    String? id,
    String? label,
    String? recipeTitle,
    int? stepNumber,
    int? totalSeconds,
    int? remainingSeconds,
    bool? isRunning,
    bool? isFinished,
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
    );
  }
}
