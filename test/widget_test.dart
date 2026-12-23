import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mise_ai_recipe/data/sample_recipes.dart';
import 'package:mise_ai_recipe/main.dart';
import 'package:mise_ai_recipe/models/recipe.dart';
import 'package:mise_ai_recipe/screens/import_modal.dart';
import 'package:mise_ai_recipe/services/gemini_recipe_service.dart';
import 'package:mise_ai_recipe/services/local_storage_service.dart';
import 'package:mise_ai_recipe/services/timer_manager.dart';
import 'package:mise_ai_recipe/services/web_video_picker.dart';
import 'package:mise_ai_recipe/state/app_state.dart';
import 'package:mise_ai_recipe/theme/app_theme.dart';
import 'package:mise_ai_recipe/widgets/chip_assistant_sheet.dart';
import 'package:mise_ai_recipe/widgets/cookie_mascot.dart';
import 'package:mise_ai_recipe/widgets/inline_step_text.dart';
import 'package:mise_ai_recipe/widgets/recipe_cover_art.dart';
import 'package:mise_ai_recipe/widgets/tactile_press.dart';
import 'package:mise_ai_recipe/widgets/thumbnail_picker_modal.dart';

Future<void> _seedTestRecipes(AppState appState) async {
  for (final r in buildSampleRecipes().reversed) {
    await appState.addOrUpdateRecipe(r);
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    HttpOverrides.global = _TestImageHttpOverrides();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Recipe Data Schema, URL Validation & Extraction', () {
    test('formats culinary fractions and gram conversions accurately', () {
      const flour = RecipeIngredient(
        id: 'flour',
        name: 'All-purpose flour',
        quantity: 2.25,
        unit: 'cups',
        grams: 270,
      );

      expect(flour.formattedAmount(scale: 1.0, useGrams: false), '2 ¼ cups');
      expect(flour.formattedAmount(scale: 2.0, useGrams: false), '4 ½ cups');
      expect(flour.formattedAmount(scale: 1.0, useGrams: true), '270 g');
      expect(flour.formattedAmount(scale: 0.5, useGrams: true), '135 g');
    });

    test('InlineStepText scales and converts inline tokens dynamically', () {
      const template =
          'Whisk {{amt:1|cup|227|unsalted butter}} with {{amt:0.5|cup|100|sugar}}.';

      expect(
        InlineStepText.toPlainReadable(template, scale: 1.0, useGrams: false),
        'Whisk 1 cup unsalted butter with ½ cup sugar.',
      );
      expect(
        InlineStepText.toPlainReadable(template, scale: 2.0, useGrams: true),
        'Whisk 454 g unsalted butter with 200 g sugar.',
      );
    });

    test('local raw text parser extracts ingredients, grams, categories, and timers', () {
      final service = GeminiRecipeService();
      final recipe = service.parseRawTextLocally('''
Honey Garlic Chicken Bowls
Ingredients:
- 1 lb chicken thighs
- 2 tbsp honey
- 1/2 cup soy sauce
Instructions:
1. Sear chicken thighs in a hot pan for 6 minutes until crisp.
2. Add honey and soy sauce, then simmer for 3 minutes until glossy.
''');

      expect(recipe.title, 'Honey Garlic Chicken Bowls');
      expect(recipe.ingredients.length, 3);
      expect(recipe.ingredients.first.grams, greaterThan(400));
      expect(recipe.categories, contains('Chicken'));
      expect(recipe.steps.length, 2);
      expect(recipe.steps.first.timers.first.durationSeconds, 360);
      expect(recipe.steps.last.timers.first.durationSeconds, 180);
    });

    test('validates video URLs upfront and never fabricates fake fallback recipes', () async {
      expect(GeminiRecipeService.validateVideoUrl(''), isNotNull);
      expect(GeminiRecipeService.validateVideoUrl('hello world'), isNotNull);
      expect(GeminiRecipeService.validateVideoUrl('https://tiktok.com'), isNotNull);
      expect(
        GeminiRecipeService.validateVideoUrl('https://www.tiktok.com/@chef/video/987654'),
        isNull,
      );

      final failingClient = MockClient((_) async => http.Response('{"detail":"blocked"}', 422));
      final service = GeminiRecipeService(client: failingClient);

      await expectLater(
        () => service.importFromVideoUrl(
          url: 'https://www.tiktok.com/@chef/video/987654',
          apiKey: '',
          backendUrl: 'https://example.com',
          simulateLatency: false,
        ),
        throwsA(isA<RecipeImportException>()),
      );
    });

    test('detectStepTimersInText parses hyphenated and mixed-unit ranges accurately', () {
      final bakeTimers = detectStepTimersInText(
        'Bake at 185°C (365°F) for 10-12 minutes until golden.',
        'bake_step',
      );
      expect(bakeTimers, hasLength(1));
      expect(bakeTimers.first.durationSeconds, 660);
      expect(bakeTimers.first.label, 'Bake');

      final chillTimers = detectStepTimersInText(
        'Chill the dough for 30 minutes - 1 hour before scooping ~105g balls.',
        'chill_step',
      );
      expect(chillTimers, hasLength(1));
      expect(chillTimers.first.durationSeconds, 1800);
      expect(chillTimers.first.label, 'Chill');

      const legacyStep = RecipeStep(
        id: 'legacy_1',
        stepNumber: 3,
        title: 'Bake',
        instruction: 'Bake for 10-12 minutes at 185°C (365°F).',
        timers: [],
      );
      expect(legacyStep.effectiveTimers, hasLength(1));
      expect(legacyStep.effectiveTimers.first.durationSeconds, 660);
    });

    test('TimerManager persists endTimestampMs and recalculates accurately across backgrounding', () async {
      final storage = LocalStorageService();
      final manager = TimerManager(storage: storage);
      addTearDown(manager.dispose);

      await manager.initialize();
      final startMs = DateTime.now().millisecondsSinceEpoch;
      manager.startTimer(
        id: 'bg_timer_1',
        label: 'Bake Cookies',
        recipeTitle: 'Cookies',
        stepNumber: 4,
        durationSeconds: 660,
      );

      expect(manager.timers, hasLength(1));
      expect(manager.timers.first.endTimestampMs, isNotNull);

      manager.recalculateFromClock(nowOverrideMs: startMs + 200 * 1000);
      expect(manager.timers.first.remainingSeconds, inInclusiveRange(458, 461));

      final reloaded = TimerManager(storage: storage);
      addTearDown(reloaded.dispose);
      await reloaded.initialize();
      expect(reloaded.timers, hasLength(1));
      expect(reloaded.timers.first.id, 'bg_timer_1');

      reloaded.recalculateFromClock(
        nowOverrideMs: reloaded.timers.first.endTimestampMs! + 5000,
      );
      expect(reloaded.timers.first.isFinished, isTrue);
      expect(reloaded.timers.first.remainingSeconds, 0);
    });

    test('TimerManager subscribes to Web Push and schedules/cancels remote timer alerts', () async {
      final calls = <String>[];
      final mockClient = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path == '/push/vapid-public-key') {
          return http.Response(jsonEncode({'publicKey': 'TEST_VAPID_PUB_KEY'}), 200);
        }
        if (request.url.path == '/push/subscribe') {
          return http.Response(jsonEncode({'status': 'subscribed'}), 200);
        }
        if (request.url.path == '/timers/schedule') {
          return http.Response(jsonEncode({'status': 'scheduled'}), 200);
        }
        if (request.url.path.startsWith('/timers/')) {
          return http.Response(jsonEncode({'status': 'canceled'}), 200);
        }
        if (request.url.path == '/push/test') {
          return http.Response(jsonEncode({'status': 'sent'}), 200);
        }
        return http.Response('not found', 404);
      });

      final storage = LocalStorageService();
      final manager = TimerManager(
        storage: storage,
        backendUrlProvider: () => 'https://mise-ai-recipe-backend.onrender.com',
        httpClient: mockClient,
      );
      addTearDown(manager.dispose);
      await manager.initialize();

      final enableRes = await manager.enableBackgroundAlerts(
        mockSubscription: {
          'endpoint': 'https://web.push.apple.com/sub-1',
          'keys': {'p256dh': 'k1', 'auth': 'a1'},
        },
      );
      expect(enableRes.ok, isTrue);
      expect(manager.isPushEnabled, isTrue);

      final testRes = await manager.sendTestPushNotification();
      expect(testRes.ok, isTrue);

      manager.startTimer(
        id: 'bake_push_1',
        label: 'Bake Cookies',
        recipeTitle: 'Cookies',
        stepNumber: 4,
        durationSeconds: 600,
      );
      manager.addSeconds('bake_push_1', 60);
      manager.togglePause('bake_push_1');
      manager.togglePause('bake_push_1');
      manager.dismissTimer('bake_push_1');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(calls, contains('GET /push/vapid-public-key'));
      expect(calls, contains('POST /push/subscribe'));
      expect(calls, contains('POST /push/test'));
      expect(calls.where((c) => c == 'POST /timers/schedule').length, 3);
      expect(calls.where((c) => c == 'DELETE /timers/bake_push_1').length, 2);
    });

    test('calls FastAPI POST /extract-video backend and parses returned Recipe JSON', () async {
      Uri? capturedUri;
      Map<String, dynamic>? capturedPayload;

      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        capturedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'recipe': {
              'id': 'rec_backend_42',
              'title': 'Viral Crispy Rice Salmon Bowl',
              'subtitle': 'Extracted from TikTok audio & captions',
              'coverImageUrl': 'https://example.com/salmon.jpg',
              'accentGradientColors': [0xFFC85A32, 0xFF7D3418],
              'coverEmoji': '🍣',
              'sourceType': 'tiktok',
              'sourceUrl': 'https://www.tiktok.com/@chef/video/987654',
              'sourceCreator': '@chef',
              'prepMinutes': 10,
              'cookMinutes': 12,
              'difficulty': 'easy',
              'servings': 2,
              'servingUnit': 'bowls',
              'categories': ['Quick Meals', 'Seafood'],
              'ingredients': [
                {
                  'id': 'ing_1',
                  'name': 'Cooked jasmine rice',
                  'quantity': 2,
                  'unit': 'cups',
                  'grams': 320,
                  'aisle': 'Pantry',
                  'substitutions': [],
                },
              ],
              'steps': [
                {
                  'id': 'step_1',
                  'stepNumber': 1,
                  'title': 'Crisp the Rice',
                  'instruction':
                      'Pan-fry {{amt:2|cups|320|jasmine rice}} for 5 minutes until golden.',
                  'timestamp': {
                    'startSeconds': 4,
                    'endSeconds': 19,
                    'caption': 'Pressing rice flat in skillet',
                    'visualCue': 'Golden crispy edges form.',
                  },
                  'timers': [
                    {
                      'id': 't_1',
                      'label': 'Crisp Rice',
                      'durationSeconds': 300,
                    },
                  ],
                },
              ],
              'createdAt': '2026-12-22T00:00:00Z',
            },
            'metadata': {
              'platform': 'tiktok',
              'durationSeconds': 42,
              'hasSubtitles': true,
              'hasAudio': true,
              'extractorNote': 'Imported from TikTok',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = GeminiRecipeService(client: mockClient);
      final result = await service.importFromVideoUrl(
        url: 'https://www.tiktok.com/@chef/video/987654',
        apiKey: 'MY_KEY_123',
        backendUrl: 'http://192.168.1.42:8000/',
        simulateLatency: false,
      );

      expect(capturedUri.toString(), 'http://192.168.1.42:8000/extract-video');
      expect(capturedPayload?['url'], 'https://www.tiktok.com/@chef/video/987654');
      expect(capturedPayload?['api_key'], 'MY_KEY_123');
      expect(result.usedBackendExtractor, isTrue);
      expect(result.usedLiveGemini, isTrue);
      expect(result.recipe.title, 'Viral Crispy Rice Salmon Bowl');
      expect(result.recipe.ingredients.first.grams, 320);
      expect(result.recipe.steps.first.timestamp?.formattedRange, '0:04 – 0:19');
    });

    test('extractNonThoughtJsonText skips thought parts and surfaces finishReason when empty', () {
      final goodEnvelope = {
        'candidates': [
          {
            'finishReason': 'STOP',
            'content': {
              'parts': [
                {'thought': true, 'text': 'Internal reasoning text'},
                {'text': '{"title": "Garlic Noodles"}'},
              ],
            },
          },
        ],
      };

      expect(
        GeminiRecipeService.extractNonThoughtJsonText(
          goodEnvelope,
          jsonEncode(goodEnvelope),
        ),
        '{"title": "Garlic Noodles"}',
      );

      final emptyEnvelope = {
        'candidates': [
          {
            'finishReason': 'MAX_TOKENS',
            'content': {
              'parts': [
                {'thought': true, 'text': 'Only thought tokens returned'},
              ],
            },
          },
        ],
      };

      expect(
        () => GeminiRecipeService.extractNonThoughtJsonText(
          emptyEnvelope,
          jsonEncode(emptyEnvelope),
        ),
        throwsA(
          predicate<Object>(
            (e) =>
                e.toString().contains('empty recipe payload') &&
                e.toString().contains('finishReason=MAX_TOKENS'),
          ),
        ),
      );
    });

    test('auto-discovers flash models, retries 503, and falls back to next model', () async {
      var liteCalls = 0;
      Map<String, dynamic>? lastGenConfig;

      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.contains('/v1beta/models?')) {
          return http.Response(
            jsonEncode({
              'models': [
                {
                  'name': 'models/gemini-3.5-flash-lite',
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-2.5-flash',
                  'supportedGenerationMethods': ['generateContent'],
                },
              ],
            }),
            200,
          );
        }
        final reqBody = jsonDecode(request.body) as Map<String, dynamic>;
        lastGenConfig = Map<String, dynamic>.from(reqBody['generationConfig'] as Map);

        if (url.contains('gemini-3.5-flash-lite:generateContent')) {
          liteCalls++;
          return http.Response('{"error":{"message":"Unavailable"}}', 503);
        }
        if (url.contains('gemini-2.5-flash:generateContent')) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'finishReason': 'STOP',
                  'content': {
                    'parts': [
                      {'thought': true, 'text': 'Reasoning...'},
                      {
                        'text': jsonEncode({
                          'title': 'Butter Garlic Pasta',
                          'subtitle': 'Silky quick pasta',
                          'prepMinutes': 5,
                          'cookMinutes': 10,
                          'difficulty': 'easy',
                          'servings': 2,
                          'categories': ['Pasta', 'Quick Meals'],
                          'ingredients': [
                            {'name': 'Spaghetti', 'quantity': 8, 'unit': 'oz', 'grams': 225, 'aisle': 'Pantry'},
                          ],
                          'steps': [
                            {'stepNumber': 1, 'title': 'Boil', 'instruction': 'Boil pasta 9 minutes.'},
                          ],
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = GeminiRecipeService(
        client: mockClient,
        retryDelay: Duration.zero,
      );
      final result = await service.importFromRawText(
        rawText: 'Butter garlic pasta: 8 oz spaghetti, 2 tbsp butter. Boil 9 min.',
        apiKey: 'FAKE_KEY',
        simulateLatency: false,
      );

      expect(liteCalls, 3);
      expect(result.usedLiveGemini, isTrue);
      expect(result.modelUsed, 'gemini-2.5-flash');
      expect(result.recipe.title, 'Butter Garlic Pasta');
      expect(lastGenConfig?['maxOutputTokens'], 4096);
      expect(lastGenConfig?.containsKey('thinkingConfig'), isFalse);
      expect(lastGenConfig?.containsKey('responseSchema'), isFalse);
    });
  });

  group('Editorial Design, Empty Kitchen & Desktop Frame', () {
    testWidgets(
      'starts with empty library (no dummy recipes), shows editorial splash, and enforces inline invalid URL validation',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() => appState.initialize());
        addTearDown(appState.dispose);

        // Zero fake dummy recipes on initial load
        expect(appState.recipes, isEmpty);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: true,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Mise'), findsOneWidget);
        expect(find.text('Preheating your kitchen...'), findsOneWidget);
        expect(find.byType(CookieMascot), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 1700));
        await tester.pumpAndSettle();

        // Clean empty state with Chip mascot & single CTA
        expect(find.text('Your Kitchen Is Empty'), findsOneWidget);
        expect(find.text('Import Your First Recipe'), findsOneWidget);
        expect(find.byType(CookieMascot), findsWidgets);

        // Open Import sheet and verify calm editorial copy (zero AI clichés)
        await tester.tap(find.text('Import Your First Recipe'));
        await tester.pumpAndSettle();
        expect(find.text('Import Recipe'), findsWidgets);
        expect(find.text('Video Link'), findsOneWidget);
        expect(find.text('Upload Video'), findsOneWidget);
        expect(find.text('Paste Text'), findsOneWidget);
        expect(find.text('Smart AI Importer'), findsNothing);

        // Enter invalid URL -> stays on sheet, shows inline error, preserves input, saves NO fake recipe
        await tester.enterText(
          find.byKey(const Key('import_video_url_field')),
          'not-a-valid-link',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Import Recipe'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('import_inline_error_banner')), findsOneWidget);
        expect(
          find.text("Couldn't find a recipe at that link. Check the URL or switch to Paste Text."),
          findsOneWidget,
        );
        expect(find.text('not-a-valid-link'), findsOneWidget);
        expect(find.text('Crispy Chili-Oil Scallion Smash Noodles'), findsNothing);
        expect(appState.recipes, isEmpty);

        // Switch to Paste Text and import a real pasted recipe
        await tester.tap(find.text('Switch to Paste Text'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('import_raw_text_field')),
          'Lemon Butter Pasta\nIngredients:\n- 8 oz spaghetti\n- 2 tbsp butter\nInstructions:\n1. Boil spaghetti 9 minutes.\n2. Toss with butter.',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Format Recipe'));
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();

        expect(find.text('Lemon Butter Pasta'), findsOneWidget);
        await tester.tap(find.text('Save Recipe'));
        await tester.pumpAndSettle();

        expect(appState.recipes.length, 1);
        expect(appState.recipes.first.title, 'Lemon Butter Pasta');
      },
    );

    testWidgets(
      'wraps wide desktop viewports in 430px frame with Warm Alabaster (#FAF8F5) light & Warm Charcoal (#141210) dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() => appState.initialize());
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        final frameFinder = find.byKey(const Key('desktop_mobile_phone_frame'));
        expect(frameFinder, findsOneWidget);
        expect(tester.getSize(frameFinder).width, 430.0);

        final lightScaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(
          Theme.of(tester.element(find.byWidget(lightScaffold)))
              .scaffoldBackgroundColor,
          AppTheme.alabasterBg,
        );

        await appState.setThemeMode(ThemeMode.dark);
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(Scaffold).first))
              .scaffoldBackgroundColor,
          AppTheme.charcoalBg,
        );

        // Settings screen displays Background Timer Alerts & Test Notification
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Enable Background Timer Alerts'), findsOneWidget);
        expect(find.text('Test Notification'), findsOneWidget);
      },
    );
  });

  group('End-to-End Editorial Cooking Flow', () {
    testWidgets(
      'searches recipes, converts to Metric (g) & 2x, adds to Groceries, and runs Cook Mode with editorial recap',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() async {
          await appState.initialize();
          await _seedTestRecipes(appState);
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TactilePress), findsWidgets);

        // 1. Search by ingredient ("chocolate")
        await tester.enterText(find.byType(TextField).first, 'chocolate');
        await tester.pumpAndSettle();
        expect(
          find.text('Brown Butter Sea-Salt Chocolate Chip Cookies'),
          findsOneWidget,
        );

        // 2. Open Recipe Overview (Hero + CupertinoPageRoute)
        await tester.tap(
          find.text('Brown Butter Sea-Salt Chocolate Chip Cookies'),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 cup'), findsWidgets);

        // 3. Switch to Metric (g) and 2x Scaling
        await tester.tap(find.text('Metric (g)'));
        await tester.pumpAndSettle();
        expect(find.text('227 g'), findsOneWidget);

        await tester.tap(find.text('2x'));
        await tester.pumpAndSettle();
        expect(find.text('454 g'), findsOneWidget);

        // 4. Scroll ingredient row into view, check off & add remaining to Groceries
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -280));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Unsalted butter'));
        await tester.pumpAndSettle();
        expect(find.text('1/9 ready'), findsOneWidget);

        await tester.tap(find.text('Add 8 to List'));
        await tester.pumpAndSettle();
        expect(appState.uncheckedGroceryCount, 8);

        // 5. Start Cook Mode
        await tester.tap(find.text('Start Cooking'));
        await tester.pumpAndSettle();

        expect(find.text('Step 1 of 6'), findsOneWidget);
        expect(find.text('vol'), findsNothing);
        expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
        expect(find.byIcon(Icons.scale_rounded), findsOneWidget);

        // 6. Start Auto-Timer & verify deduplicated single Floating Timer Bar + PiP button
        final startTimerFinder = find.textContaining('Start Timer • Brown Butter');
        await tester.ensureVisible(startTimerFinder);
        await tester.pumpAndSettle();
        await tester.tap(startTimerFinder);
        await tester.pump(const Duration(milliseconds: 300));
        expect(appState.timerManager.timers.length, 1);
        expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsOneWidget);
        expect(find.text('Brown Butter'), findsOneWidget);

        // 7. Toggle "Show Me How" looping video clip
        final clipToggle = find.text('Show Me How (Loop Clip)');
        await tester.ensureVisible(clipToggle);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(clipToggle);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Hide Video Clip'), findsOneWidget);

        // 8. Advance through steps to editorial Dish Complete recap
        for (var i = 0; i < 6; i++) {
          final nextBtn = find.text('Next Step');
          final finishBtn = find.text('Finish Dish');
          if (nextBtn.evaluate().isNotEmpty) {
            await tester.tap(nextBtn);
          } else {
            await tester.tap(finishBtn);
          }
          await tester.pump(const Duration(milliseconds: 400));
        }

        expect(find.text('Dish Complete'), findsOneWidget);
        await tester.tap(find.text('Save Recap & Return'));
        await tester.pump(const Duration(milliseconds: 500));

        for (final t in List.of(appState.timerManager.timers)) {
          appState.timerManager.dismissTimer(t.id);
        }
        await tester.pump();
      },
    );

    testWidgets(
      'deletes a recipe with confirmation from both Home Library card and Recipe Overview header',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() async {
          await appState.initialize();
          await _seedTestRecipes(appState);
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(appState.recipes.length, 3);

        await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
        await tester.pumpAndSettle();
        expect(find.text('Delete Recipe?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(appState.recipes.length, 2);

        await tester.tap(find.text(appState.recipes.first.title));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Delete Recipe'));
        await tester.pumpAndSettle();
        expect(find.text('Delete Recipe?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(appState.recipes.length, 1);
      },
    );

    testWidgets(
      'supports Change Cover thumbnail picker modal from Recipe Overview & Editor and saves captured video frame',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() async {
          await appState.initialize();
          await _seedTestRecipes(appState);
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        final targetRecipe = appState.recipes.first;
        await tester.tap(find.text(targetRecipe.title));
        await tester.pumpAndSettle();

        expect(find.byTooltip('Change Cover'), findsOneWidget);
        await tester.tap(find.byTooltip('Change Cover'));
        await tester.pumpAndSettle();

        expect(find.text('Choose Thumbnail from Video'), findsOneWidget);
        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('25%'), findsOneWidget);
        expect(find.text('50%'), findsOneWidget);
        expect(find.text('75%'), findsOneWidget);
        expect(find.text('90%'), findsOneWidget);
        expect(find.text('Finished Dish'), findsOneWidget);
        expect(find.text('Use This Frame'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Edit Recipe'));
        await tester.pumpAndSettle();
        expect(find.text('Change Cover'), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        final fakePngB64 = base64Encode(_FakeHttpClient.transparentPng);
        final fakeDataUrl = 'data:image/png;base64,$fakePngB64';
        Uri? capturedFrameUri;
        final mockClient = MockClient((request) async {
          capturedFrameUri = request.url;
          return http.Response(
            jsonEncode({
              'dataUrl': fakeDataUrl,
              'timestampSeconds': 38.0,
              'bytes': _FakeHttpClient.transparentPng.length,
            }),
            200,
          );
        });

        final overviewContext = tester.element(find.byTooltip('Change Cover'));
        unawaited(
          showThumbnailPickerModal(
            overviewContext,
            recipe: targetRecipe,
            httpClient: mockClient,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('90%'));
        await tester.pump();
        await tester.tap(find.text('Use This Frame'));
        await tester.pumpAndSettle();

        expect(capturedFrameUri?.path, '/video-frame');
        expect(capturedFrameUri?.queryParameters['format'], 'data_url');
        final updated = appState.getRecipeById(targetRecipe.id);
        expect(updated?.coverImageUrl, fakeDataUrl);
        expect(find.byType(RecipeCoverArt), findsWidgets);
      },
    );

    testWidgets(
      'peeking Chip mascot opens Ask Chip chat sheet with suggestion pills and answers via Gemini',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final mockClient = MockClient((request) async {
          final url = request.url.toString();
          if (url.contains('/v1beta/models?')) {
            return http.Response(
              jsonEncode({
                'models': [
                  {
                    'name': 'models/gemini-3.5-flash-lite',
                    'supportedGenerationMethods': ['generateContent'],
                  },
                ],
              }),
              200,
            );
          }
          if (url.contains('gemini-3.5-flash-lite:generateContent')) {
            return http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'finishReason': 'STOP',
                    'content': {
                      'parts': [
                        {
                          'text': 'Swap 1 cup buttermilk with 1 cup milk plus 1 tbsp lemon juice and rest 5 minutes!',
                        },
                      ],
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('not found', 404);
        });

        final appState = AppState(
          geminiService: GeminiRecipeService(
            client: mockClient,
            retryDelay: Duration.zero,
          ),
        );
        await tester.runAsync(() async {
          await appState.initialize();
          await appState.setGeminiApiKey('TEST_CHIP_KEY');
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        // Peeking Chip is visible along right edge & vertically draggable
        final peekFinder = find.byKey(const Key('peeking_chip_button'));
        expect(peekFinder, findsOneWidget);
        await tester.drag(peekFinder, const Offset(0, -60));
        await tester.pumpAndSettle();

        // Tap peeking Chip to open "Ask Chip" bottom sheet
        await tester.tap(peekFinder);
        await tester.pumpAndSettle();

        expect(find.text('Ask Chip'), findsOneWidget);
        expect(find.text('Substitutes for an ingredient'), findsOneWidget);
        expect(find.text('Tips for my saved recipes'), findsOneWidget);
        expect(find.text('How do I use Mise?'), findsOneWidget);

        // Tap suggestion pill -> Gemini responds cleanly
        await tester.tap(find.text('Substitutes for an ingredient'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Swap 1 cup buttermilk'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Ask Chip attaches photos as inlineData and executes Gemini Function Calling tools with confirmation pills',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final capturedRequests = <Map<String, dynamic>>[];
        var generateTurn = 0;

        final mockClient = MockClient((request) async {
          final url = request.url.toString();
          if (url.contains('/v1beta/models?')) {
            return http.Response(
              jsonEncode({
                'models': [
                  {
                    'name': 'models/gemini-3.5-flash-lite',
                    'supportedGenerationMethods': ['generateContent'],
                  },
                ],
              }),
              200,
            );
          }

          if (url.contains('gemini-3.5-flash-lite:generateContent')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            capturedRequests.add(body);
            generateTurn++;

            // Turn 1: Gemini returns 3 parallel function calls (theme, create recipe, start timer)
            if (generateTurn == 1) {
              return http.Response(
                jsonEncode({
                  'candidates': [
                    {
                      'finishReason': 'STOP',
                      'content': {
                        'role': 'model',
                        'parts': [
                          {
                            'functionCall': {
                              'name': 'set_theme_mode',
                              'args': {'mode': 'dark'},
                            },
                          },
                          {
                            'functionCall': {
                              'name': 'create_and_save_recipe',
                              'args': {
                                'title': 'Classic Vanilla Cake',
                                'description': 'Fluffy sponge cake inspired by your photo.',
                                'prepMinutes': 15,
                                'cookMinutes': 25,
                                'yieldText': '8 slices',
                                'difficulty': 'easy',
                                'tags': ['Baking', 'Desserts'],
                                'ingredients': [
                                  {
                                    'name': 'All-purpose flour',
                                    'quantity': 2,
                                    'unit': 'cups',
                                    'grams': 240,
                                    'aisle': 'Baking',
                                  },
                                ],
                                'steps': [
                                  {
                                    'title': 'Bake Cake',
                                    'instruction': 'Bake at 175°C (350°F) for 25 minutes.',
                                    'timerSeconds': 1500,
                                  },
                                ],
                              },
                            },
                          },
                          {
                            'functionCall': {
                              'name': 'start_timer',
                              'args': {
                                'label': 'Bake Cake',
                                'durationSeconds': 720,
                              },
                            },
                          },
                        ],
                      },
                    },
                  ],
                }),
                200,
              );
            }

            // Turn 2: Gemini receives functionResponse parts and replies warmly
            return http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'finishReason': 'STOP',
                    'content': {
                      'role': 'model',
                      'parts': [
                        {
                          'text':
                              'Your sponge looks golden and springy! I switched to Dark Mode, saved Classic Vanilla Cake, and started your 12-minute timer.',
                        },
                      ],
                    },
                  },
                ],
              }),
              200,
            );
          }

          return http.Response('not found', 404);
        });

        final appState = AppState(
          geminiService: GeminiRecipeService(
            client: mockClient,
            retryDelay: Duration.zero,
          ),
        );
        await tester.runAsync(() async {
          await appState.initialize();
          await appState.setGeminiApiKey('TEST_TOOL_KEY');
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        // Open Ask Chip with a mocked photo picker returning a 1x1 PNG
        final hostContext = tester.element(find.byKey(const Key('peeking_chip_button')));
        unawaited(
          showChipAssistantSheet(
            hostContext,
            photoPickerOverride: (_) async =>
                Uint8List.fromList(_FakeHttpClient.transparentPng),
          ),
        );
        await tester.pumpAndSettle();

        // Attach a photo -> verify removable preview chip appears
        await tester.tap(find.byKey(const Key('chip_attach_photo_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('chip_photo_preview_chip')), findsOneWidget);

        // Type prompt and send
        await tester.enterText(
          find.byKey(const Key('chip_chat_input')),
          'Is this cake done? Switch to dark mode, save a vanilla cake recipe, and set a 12 minute timer.',
        );
        await tester.tap(find.byKey(const Key('chip_send_button')));
        await tester.pumpAndSettle();

        // Verify multimodal inlineData + tools declarations were sent on Turn 1
        expect(capturedRequests, hasLength(2));
        final firstReq = capturedRequests.first;
        expect(firstReq['tools'], isA<List<dynamic>>());
        final toolsList = (firstReq['tools'] as List).first as Map<String, dynamic>;
        final decls = toolsList['functionDeclarations'] as List;
        expect(decls.length, 10);

        final firstUserTurn = (firstReq['contents'] as List).last as Map<String, dynamic>;
        final firstParts = firstUserTurn['parts'] as List;
        expect(
          firstParts.any((p) => p is Map && p['inlineData'] is Map),
          isTrue,
        );

        // Verify Turn 2 sent functionResponse parts back to Gemini
        final secondReq = capturedRequests[1];
        final secondContents = secondReq['contents'] as List;
        final fnRespTurn = secondContents.last as Map<String, dynamic>;
        final fnRespParts = fnRespTurn['parts'] as List;
        expect(fnRespParts.length, 3);
        expect((fnRespParts.first as Map)['functionResponse'], isA<Map<String, dynamic>>());

        // Verify live AppState side effects executed
        expect(appState.themeMode, ThemeMode.dark);
        expect(appState.recipes.any((r) => r.title == 'Classic Vanilla Cake'), isTrue);
        expect(appState.timerManager.timers.length, 1);
        expect(appState.timerManager.timers.first.totalSeconds, 720);

        // Verify confirmation pills & Chip's reply rendered in chat bubble
        expect(find.text('Switched to Dark Mode'), findsOneWidget);
        expect(find.text('Saved "Classic Vanilla Cake" to Recipes'), findsOneWidget);
        expect(find.text('Started 12:00 Timer'), findsOneWidget);
        expect(find.textContaining('Your sponge looks golden'), findsOneWidget);

        // Dismiss timer so test tears down cleanly
        for (final t in List.of(appState.timerManager.timers)) {
          appState.timerManager.dismissTimer(t.id);
        }
        await tester.pump();
      },
    );

    testWidgets(
      'Upload Video tab uploads .mp4/.mov to POST /extract-video-file and saves recipe with synced clips',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Uri? capturedUploadUri;
        String? capturedContentType;

        final mockClient = MockClient((request) async {
          capturedUploadUri = request.url;
          capturedContentType = request.headers['content-type'];
          return http.Response(
            jsonEncode({
              'recipe': {
                'id': 'rec_uploaded_reel_1',
                'title': 'Instagram Matcha White Choc Cookies',
                'subtitle': 'Extracted from uploaded Reel video frames',
                'coverImageUrl':
                    'data:image/png;base64,${base64Encode(_FakeHttpClient.transparentPng)}',
                'accentGradientColors': [0xFF6BCB77, 0xFF2B6E5C],
                'coverEmoji': '🍪',
                'sourceType': 'webVideo',
                'sourceUrl': 'mise-upload://upload_abc12345',
                'sourceCreator': 'Uploaded Video',
                'prepMinutes': 12,
                'cookMinutes': 11,
                'difficulty': 'easy',
                'servings': 6,
                'servingUnit': 'cookies',
                'categories': ['Baking', 'Desserts'],
                'ingredients': [
                  {
                    'id': 'ing_1',
                    'name': 'All-purpose flour',
                    'quantity': 1.5,
                    'unit': 'cups',
                    'grams': 180,
                    'aisle': 'Baking',
                    'substitutions': [],
                  },
                ],
                'steps': [
                  {
                    'id': 'step_1',
                    'stepNumber': 1,
                    'title': 'Bake Matcha Cookies',
                    'instruction': 'Bake at 185°C (365°F) for 10-12 minutes.',
                    'timestamp': {
                      'startSeconds': 14,
                      'endSeconds': 26,
                      'caption': 'Baking until crisp edges',
                      'visualCue': 'Golden rim, soft green center',
                    },
                    'timerSeconds': 660,
                    'timers': [
                      {'id': 't0', 'label': 'Bake', 'durationSeconds': 660},
                    ],
                  },
                ],
                'createdAt': '2026-12-23T00:00:00Z',
              },
              'metadata': {
                'platform': 'webVideo',
                'durationSeconds': 32,
                'hasSubtitles': false,
                'hasDescription': false,
                'hasVideoStream': true,
                'cacheId': 'upload_abc12345',
                'modelUsed': 'gemini-3.5-flash-lite',
                'extractorNote': 'Extracted from uploaded video',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final appState = AppState(
          geminiService: GeminiRecipeService(
            client: mockClient,
            retryDelay: Duration.zero,
          ),
        );
        await tester.runAsync(() async {
          await appState.initialize();
          await appState.setGeminiApiKey('TEST_UPLOAD_KEY');
          await appState.setBackendUrl('https://mise-ai-recipe-backend.onrender.com');
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        final hostContext = tester.element(find.text('Import Your First Recipe'));
        unawaited(
          showRecipeImportModal(
            hostContext,
            videoPickerOverride: () async => PickedVideoFile(
              name: 'ig_matcha_reel.mov',
              bytes: Uint8List.fromList(List<int>.filled(2048, 42)),
              mimeType: 'video/quicktime',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Upload Video tab
        await tester.tap(find.text('Upload Video'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('import_pick_video_button')), findsOneWidget);

        // Pick video file
        await tester.tap(find.byKey(const Key('import_pick_video_button')));
        await tester.pumpAndSettle();
        expect(find.text('ig_matcha_reel.mov'), findsOneWidget);
        expect(find.text('Extract Recipe from Video'), findsOneWidget);

        // Upload & extract
        await tester.tap(find.text('Extract Recipe from Video'));
        await tester.pumpAndSettle();

        expect(capturedUploadUri?.path, '/extract-video-file');
        expect(capturedContentType, contains('multipart/form-data'));
        expect(find.text('Instagram Matcha White Choc Cookies'), findsOneWidget);

        // Save recipe and verify sourceUrl uses mise-upload://
        await tester.tap(find.text('Save Recipe'));
        await tester.pumpAndSettle();

        expect(appState.recipes, hasLength(1));
        expect(appState.recipes.first.sourceUrl, 'mise-upload://upload_abc12345');
        expect(appState.recipes.first.steps.first.effectiveTimers.first.durationSeconds, 660);
      },
    );

    testWidgets(
      'Ask Chip attaches up to 4 screenshots at once and sends all as inlineData parts',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Map<String, dynamic>? capturedRequest;
        final mockClient = MockClient((request) async {
          final url = request.url.toString();
          if (url.contains('/v1beta/models?')) {
            return http.Response(
              jsonEncode({
                'models': [
                  {
                    'name': 'models/gemini-3.5-flash-lite',
                    'supportedGenerationMethods': ['generateContent'],
                  },
                ],
              }),
              200,
            );
          }
          if (url.contains('gemini-3.5-flash-lite:generateContent')) {
            capturedRequest = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'finishReason': 'STOP',
                    'content': {
                      'role': 'model',
                      'parts': [
                        {
                          'text': 'Got all 3 screenshots! I combined the ingredients and steps for you.',
                        },
                      ],
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('not found', 404);
        });

        final appState = AppState(
          geminiService: GeminiRecipeService(
            client: mockClient,
            retryDelay: Duration.zero,
          ),
        );
        await tester.runAsync(() async {
          await appState.initialize();
          await appState.setGeminiApiKey('TEST_MULTI_IMG_KEY');
        });
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        final hostContext = tester.element(find.byKey(const Key('peeking_chip_button')));
        final pngBytes = Uint8List.fromList(_FakeHttpClient.transparentPng);
        unawaited(
          showChipAssistantSheet(
            hostContext,
            multiPhotoPickerOverride: (_, maxCount) async {
              expect(maxCount, 4);
              // Return 5 to verify hard cap at 4 (or return 3 screenshots)
              return [pngBytes, pngBytes, pngBytes];
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('chip_attach_photo_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('chip_photo_preview_chip')), findsOneWidget);
        expect(find.text('3/4 photos'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('chip_chat_input')),
          'Combine these Instagram Reel screenshots into one recipe.',
        );
        await tester.tap(find.byKey(const Key('chip_send_button')));
        await tester.pumpAndSettle();

        expect(capturedRequest, isNotNull);
        final lastUserTurn =
            (capturedRequest!['contents'] as List).last as Map<String, dynamic>;
        final parts = lastUserTurn['parts'] as List;
        final inlineDataParts =
            parts.where((p) => p is Map && p['inlineData'] is Map).toList();
        expect(inlineDataParts, hasLength(3));
        expect(find.textContaining('Got all 3 screenshots!'), findsOneWidget);
      },
    );
  });
}

class _TestImageHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  static const transparentPng = <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeHttpClientRequest(transparentPng);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  final List<int> bytes;
  _FakeHttpClientRequest(this.bytes);

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _FakeHttpClientResponse(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final List<int> bytes;
  _FakeHttpClientResponse(this.bytes);

  @override
  int get statusCode => 200;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
