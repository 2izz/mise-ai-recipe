import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/tactile_press.dart';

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
    HapticFeedback.lightImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Server URL saved: ${app.backendUrl}'),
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
    HapticFeedback.lightImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          _apiKeyCtrl.text.trim().isEmpty
              ? 'API key cleared'
              : 'API key saved on this device',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 128),
      children: [
        Text('Settings', style: theme.textTheme.displaySmall),
        const SizedBox(height: 18),

        // Appearance Selector
        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.editorialCard(context, radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Appearance', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Choose warm alabaster light mode or charcoal dark mode.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('Light'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text('Dark'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                  ],
                  selected: {app.themeMode},
                  onSelectionChanged: (set) {
                    HapticFeedback.lightImpact();
                    app.setThemeMode(set.first);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Background Timer Push Alerts (iOS Home Screen PWA & Desktop)
        ListenableBuilder(
          listenable: app.timerManager,
          builder: (context, _) {
            final enabled = app.timerManager.isPushEnabled;
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: AppTheme.editorialCard(context, radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Background Timer Alerts',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      Text(
                        enabled ? 'Enabled' : 'Off',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: enabled
                              ? theme.colorScheme.secondary
                              : theme.colorScheme.onSurface
                                  .withValues(alpha: 0.45),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Receive push notifications and vibration when timers finish while using other apps. On iPhone, add Mise to your Home Screen first.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (_pushStatusText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _pushStatusText!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: _pushStatusOk == true
                            ? theme.colorScheme.secondary
                            : theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TactilePress(
                    onTap: _pushBusy ? null : _enableBackgroundAlerts,
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _pushBusy ? null : _enableBackgroundAlerts,
                        child: Text(
                          enabled
                              ? 'Reconnect Background Timer Alerts'
                              : 'Enable Background Timer Alerts',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TactilePress(
                    onTap: _pushBusy ? null : _sendTestPush,
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _pushBusy ? null : _sendTestPush,
                        child: const Text('Test Notification'),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 14),

        // Units Preference
        Container(
          decoration: AppTheme.editorialCard(context, radius: 16),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            title: Text(
              'Default to Metric (g)',
              style: theme.textTheme.titleMedium,
            ),
            subtitle: const Text('Show ingredient weights in grams by default'),
            value: app.defaultUseGrams,
            onChanged: (val) {
              HapticFeedback.lightImpact();
              app.setDefaultUseGrams(val);
            },
          ),
        ),
        const SizedBox(height: 14),

        // Recipe Extraction API Key
        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.editorialCard(context, radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Recipe Extraction Key',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  Text(
                    app.hasGeminiKey ? 'Configured' : 'Not set',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: app.hasGeminiKey
                          ? theme.colorScheme.secondary
                          : theme.colorScheme.onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Add your Google AI Studio key to parse video recipes and messy notes into structured ingredients and steps.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _apiKeyCtrl,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  hintText: 'AIzaSy...',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                    icon: Icon(
                      _obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TactilePress(
                  onTap: _saveApiKey,
                  child: FilledButton(
                    onPressed: _saveApiKey,
                    child: const Text('Save Key'),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Video Extractor Server URL
        Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.editorialCard(context, radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Video Extractor Server',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (_backendOnline != null)
                    Text(
                      _backendOnline! ? 'Online' : 'Offline',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: _backendOnline!
                            ? theme.colorScheme.secondary
                            : theme.colorScheme.error,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Used to stream recipe videos, extract frames, and schedule background timer alerts.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _backendUrlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Server URL',
                  hintText: 'https://mise-ai-recipe-backend.onrender.com',
                ),
              ),
              if (_backendStatusText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _backendStatusText!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: _backendOnline == true
                        ? theme.colorScheme.secondary
                        : theme.colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TactilePress(
                      onTap: _checkingBackend ? null : _testBackendConnection,
                      child: OutlinedButton(
                        onPressed:
                            _checkingBackend ? null : _testBackendConnection,
                        child: const Text('Test Server'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TactilePress(
                      onTap: _saveBackendUrl,
                      child: FilledButton(
                        onPressed: _saveBackendUrl,
                        child: const Text('Save URL'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
