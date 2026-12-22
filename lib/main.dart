import 'package:flutter/material.dart';

import 'screens/main_shell.dart';
import 'screens/splash_screen.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'widgets/kawaii_pot_mascot.dart';
import 'widgets/mobile_phone_frame.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState();
  await appState.initialize();
  runApp(MiseAiRecipeApp(appState: appState));
}

class MiseAiRecipeApp extends StatefulWidget {
  final AppState appState;

  /// Controls whether the animated startup splash screen plays on launch.
  /// Defaults to true in production; widget tests can toggle it as needed.
  final bool showSplashOnStart;

  /// Controls ambient looping mascot/confetti animations.
  final bool enableAmbientAnimations;

  const MiseAiRecipeApp({
    super.key,
    required this.appState,
    this.showSplashOnStart = true,
    this.enableAmbientAnimations = true,
  });

  @override
  State<MiseAiRecipeApp> createState() => _MiseAiRecipeAppState();
}

class _MiseAiRecipeAppState extends State<MiseAiRecipeApp> {
  late bool _showingSplash;

  @override
  void initState() {
    super.initState();
    _showingSplash = widget.showSplashOnStart;
  }

  void _replaySplash() {
    setState(() => _showingSplash = true);
  }

  @override
  Widget build(BuildContext context) {
    return AmbientAnimationConfig(
      enabled: widget.enableAmbientAnimations,
      child: AppStateScope(
        state: widget.appState,
        child: ListenableBuilder(
          listenable: widget.appState,
          builder: (context, _) {
            return MaterialApp(
              title: 'Mise AI — Cozy Recipe Companion',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: widget.appState.themeMode,
              builder: (context, child) {
                return MobilePhoneFrame(
                  child: child ?? const SizedBox.shrink(),
                );
              },
              home: AnimatedSwitcher(
                duration: const Duration(milliseconds: 520),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.96, end: 1.0).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutBack,
                        ),
                      ),
                      child: child,
                    ),
                  );
                },
                child: _showingSplash
                    ? SplashScreen(
                        key: const ValueKey('mise_splash_screen'),
                        onFinished: () {
                          if (mounted) {
                            setState(() => _showingSplash = false);
                          }
                        },
                      )
                    : MainShell(
                        key: const ValueKey('mise_main_shell'),
                        onReplaySplash: _replaySplash,
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}
