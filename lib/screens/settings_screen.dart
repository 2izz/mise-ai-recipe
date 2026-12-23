import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/kawaii_pot_mascot.dart';

class SettingsScreen extends StatefulWidget {
  final void Function(String sharedUrl) onSimulateShare;
  final VoidCallback? onReplaySplash;

  const SettingsScreen({
    super.key,
    required this.onSimulateShare,
    this.onReplaySplash,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _apiKeyCtrl = TextEditingController();
  final _backendUrlCtrl = TextEditingController();
  bool _obscureKey = true;
  bool _loadedOnce = false;
  bool _checkingBackend = false;
  bool? _backendOnline;
  String? _backendStatusText;
  bool _pushBusy = false;
  bool? _pushStatusOk;
  String? _pushStatusText;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedOnce) {
      final app = AppStateScope.read(context);
      _apiKeyCtrl.text = app.geminiApiKey;
      _backendUrlCtrl.text = app.backendUrl;
      _loadedOnce = true;
    }
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _backendUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveBackendUrl() async {
    final app = AppStateScope.read(context);
    await app.setBackendUrl(_backendUrlCtrl.text);
    _backendUrlCtrl.text = app.backendUrl;
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Backend URL saved: ${app.backendUrl} ✨'),
      ),
    );
  }

  Future<void> _testBackendConnection() async {
    final app = AppStateScope.read(context);
    await app.setBackendUrl(_backendUrlCtrl.text);
    setState(() {
      _checkingBackend = true;
      _backendStatusText = null;
    });

    final result = await app.geminiService.checkBackendHealth(app.backendUrl);
    if (!mounted) return;
    setState(() {
      _checkingBackend = false;
      _backendOnline = result.ok;
      _backendStatusText = result.message;
    });
  }

  Future<void> _enableBackgroundAlerts() async {
    final app = AppStateScope.read(context);
    setState(() {
      _pushBusy = true;
      _pushStatusText = null;
    });
    final res = await app.timerManager.enableBackgroundAlerts(
      backendUrlOverride: app.backendUrl,
    );
    if (!mounted) return;
    setState(() {
      _pushBusy = false;
      _pushStatusOk = res.ok;
      _pushStatusText = res.message;
    });
  }

  Future<void> _sendTestPush() async {
    final app = AppStateScope.read(context);
    setState(() {
      _pushBusy = true;
      _pushStatusText = null;
    });
    final res = await app.timerManager.sendTestPushNotification(
      backendUrlOverride: app.backendUrl,
    );
    if (!mounted) return;
    setState(() {
      _pushBusy = false;
      _pushStatusOk = res.ok;
      _pushStatusText = res.message;
    });
  }

  Future<void> _saveApiKey() async {
    final app = AppStateScope.read(context);
    await app.setGeminiApiKey(_apiKeyCtrl.text);
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          _apiKeyCtrl.text.trim().isEmpty
              ? 'Gemini API key cleared (Offline Extractor active)'
              : 'Gemini API key saved securely on device ✨',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 128),
      children: [
        Text(
          'CAFÉ PREFERENCES & AI ✨',
          style: theme.textTheme.labelMedium?.copyWith(
            letterSpacing: 1.1,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 4),
        Text('Settings', style: theme.textTheme.displaySmall),
        const SizedBox(height: 16),

        // Replay Cute Startup Splash Banner Card
        if (widget.onReplaySplash != null) ...[
          BouncyTap(
            onTap: widget.onReplaySplash,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.bentoDecoration(
                context,
                color: isDark
                    ? AppTheme.caramelSurfaceAlt
                    : AppTheme.butter.withValues(alpha: 0.25),
                radius: 24,
                bottomDepth: 4,
              ),
              child: Row(
                children: [
                  const KawaiiPotMascot(size: 54, mood: MascotMood.happy),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Replay Startup Splash ✨',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Preview Miso the steaming pot mascot intro anytime',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Cozy Café Appearance Selector
        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.bentoDecoration(context, radius: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cozy Café Theme 🎨',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose warm oat-milk Cream or toasted Espresso dark mode',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('Cream'),
                      icon: Icon(Icons.wb_sunny_rounded, size: 15),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text('Espresso'),
                      icon: Icon(Icons.coffee_rounded, size: 15),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('Auto'),
                      icon: Icon(Icons.brightness_auto_rounded, size: 15),
                    ),
                  ],
                  selected: {app.themeMode},
                  onSelectionChanged: (set) {
                    HapticFeedback.selectionClick();
                    app.setThemeMode(set.first);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Background Timer Push Alerts (iOS Home Screen PWA & Desktop)
        ListenableBuilder(
          listenable: app.timerManager,
          builder: (context, _) {
            final enabled = app.timerManager.isPushEnabled;
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: AppTheme.bentoDecoration(context, radius: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.notifications_active_rounded,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Background Timer Alerts 🔔',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (enabled ? AppTheme.matcha : AppTheme.butter)
                              .withValues(alpha: 0.32),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          enabled ? 'Enabled' : 'Off',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: enabled
                                ? AppTheme.matchaDeep
                                : AppTheme.butterInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Get real Web Push notifications & vibration when cooking timers finish—even while browsing TikTok or with your phone locked. On iPhone, add Mise AI to your Home Screen first.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (_pushStatusText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _pushStatusText!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _pushStatusOk == true
                            ? AppTheme.matchaDeep
                            : theme.colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _pushBusy ? null : _enableBackgroundAlerts,
                      icon: _pushBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.notifications_rounded, size: 18),
                      label: Text(
                        enabled
                            ? 'Reconnect Background Timer Alerts'
                            : 'Enable Background Timer Alerts',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _pushBusy ? null : _sendTestPush,
                      icon: const Icon(Icons.send_rounded, size: 17),
                      label: const Text('Test Notification'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),

        // Gemini API Configuration Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.bentoDecoration(context, radius: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Gemini API Structured Output',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: (app.hasGeminiKey
                              ? AppTheme.matcha
                              : AppTheme.butter)
                          .withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      app.hasGeminiKey ? 'Live AI' : 'Demo Mode',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: app.hasGeminiKey
                            ? AppTheme.matchaDeep
                            : AppTheme.butterInk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Paste your Google AI Studio Gemini API key to extract recipes with gemini-3.5-flash-lite JSON schema output. Without a key, the smart local parser works offline.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _apiKeyCtrl,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'Gemini API Key',
                  hintText: 'AIzaSy…',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                    icon: Icon(
                      _obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _saveApiKey,
                  child: const Text('Save API Key'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Real Video Extractor Backend (FastAPI + yt-dlp) Configuration Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.bentoDecoration(context, radius: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.dns_rounded, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Video Extractor Backend (yt-dlp)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (_backendOnline != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (_backendOnline!
                                ? AppTheme.matcha
                                : AppTheme.coral)
                            .withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        _backendOnline! ? 'Online' : 'Offline',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: _backendOnline!
                              ? AppTheme.matchaDeep
                              : AppTheme.coralDeep,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Double-click start_backend.bat on your laptop. Use http://localhost:8000 on desktop Chrome, or your laptop Wi-Fi IP (e.g. http://192.168.1.42:8000) when testing on your phone.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _backendUrlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Backend Server URL',
                  hintText: 'http://localhost:8000',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
              if (_backendStatusText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _backendStatusText!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: _backendOnline == true
                        ? AppTheme.matchaDeep
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _checkingBackend ? null : _testBackendConnection,
                      icon: _checkingBackend
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering_rounded, size: 17),
                      label: const Text('Test Server'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saveBackendUrl,
                      child: const Text('Save URL'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Units & Share Intent Test
        Container(
          decoration: AppTheme.bentoDecoration(context, radius: 24),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Default to Grams (g)'),
                subtitle: const Text(
                  'Open recipes in metric weight mode by default',
                ),
                value: app.defaultUseGrams,
                onChanged: (val) {
                  HapticFeedback.selectionClick();
                  app.setDefaultUseGrams(val);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.ios_share_rounded,
                    color: theme.colorScheme.primary),
                title: const Text('Test Incoming Share Sheet Link'),
                subtitle: const Text(
                  'Simulate sharing a TikTok link directly into Mise AI',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => widget.onSimulateShare(
                  'https://www.tiktok.com/@noodle.lab/video/7402918471234',
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.restore_rounded),
                title: const Text('Restore 3 Sample Recipes'),
                subtitle: const Text('Reload default demo recipes & reset checklists'),
                onTap: () async {
                  await app.resetSampleRecipes();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      behavior: SnackBarBehavior.floating,
                      content: Text('Sample recipes restored 🍳'),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
