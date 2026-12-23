import 'package:flutter/material.dart';

import 'screens/main_shell.dart';
import 'screens/splash_screen.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'widgets/kawaii_pot_mascot.dart';
import 'widgets/mobile_phone_frame.dart';

/// App-wide iOS-style rubber-band bouncing scroll behavior.
class _EditorialScrollBehavior extends MaterialScrollBehavior {
  const _EditorialScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState();
  await appState.initialize();
  runApp(MiseAiRecipeApp(appState: appState));
}

class MiseAiRecipeApp extends StatefulWidget {
  final AppState appState;

  /// Controls whether the editorial launch screen plays on startup.
  /// Defaults to true in production; widget tests can toggle it as needed.
  final bool showSplashOnStart;

  /// Controls ambient animations (disabled in headless widget tests).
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
              title: 'Mise — Recipe & Cooking Companion',
              debugShowCheckedModeBanner: false,
              scrollBehavior: const _EditorialScrollBehavior(),
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: widget.appState.themeMode,
              builder: (context, child) {
                return ScrollConfiguration(
                  behavior: const _EditorialScrollBehavior(),
                  child: MobilePhoneFrame(
                    child: child ?? const SizedBox.shrink(),
                  ),
                );
              },
              home: AnimatedSwitcher(
                duration: const Duration(milliseconds: 360),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  return FadeTransition(opacity: animation, child: child);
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
