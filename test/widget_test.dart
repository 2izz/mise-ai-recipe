import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mise_ai_recipe/main.dart';
import 'package:mise_ai_recipe/models/recipe.dart';
import 'package:mise_ai_recipe/services/gemini_recipe_service.dart';
import 'package:mise_ai_recipe/services/local_storage_service.dart';
import 'package:mise_ai_recipe/services/timer_manager.dart';
import 'package:mise_ai_recipe/state/app_state.dart';
import 'package:mise_ai_recipe/theme/app_theme.dart';
import 'package:mise_ai_recipe/widgets/inline_step_text.dart';
import 'package:mise_ai_recipe/widgets/kawaii_pot_mascot.dart';
import 'package:mise_ai_recipe/widgets/recipe_cover_art.dart';
import 'package:mise_ai_recipe/widgets/thumbnail_picker_modal.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    HttpOverrides.global = _TestImageHttpOverrides();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Recipe Data Schema & Local AI Extraction', () {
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

      // RecipeStep.effectiveTimers falls back to regex even when timers list is empty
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

      // Simulate returning from background 200 seconds later
      manager.recalculateFromClock(nowOverrideMs: startMs + 200 * 1000);
      expect(manager.timers.first.remainingSeconds, inInclusiveRange(458, 461));

      // Verify persistence in SharedPreferences restores remaining time cleanly
      final reloaded = TimerManager(storage: storage);
      addTearDown(reloaded.dispose);
      await reloaded.initialize();
      expect(reloaded.timers, hasLength(1));
      expect(reloaded.timers.first.id, 'bg_timer_1');
      expect(reloaded.timers.first.endTimestampMs, isNotNull);

      // Simulate advancing past endTimestampMs -> marks finished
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

      // Start, +1m, pause (DELETE), resume (POST), dismiss (DELETE)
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
              'accentGradientColors': [0xFFFF6B6B, 0xFFB83B3B],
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
              'extractorNote': 'Extracted via yt-dlp (audio + subtitles) & Gemini 3.5 Flash-Lite!',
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

  group('Visual Makeover, Splash Screen & Desktop Frame', () {
    testWidgets(
      'plays animated startup splash with mascot and transitions smoothly into Kawaii Café Home',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() => appState.initialize());
        addTearDown(appState.dispose);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: true,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        // Verify cute splash screen mascot & branding
        expect(find.text('Mise AI'), findsOneWidget);
        expect(find.text('Your Cozy AI Cooking Buddy ✨'), findsOneWidget);
        expect(find.byType(KawaiiPotMascot), findsOneWidget);

        // Advance past splash duration (2400ms + transition)
        await tester.pump(const Duration(milliseconds: 2200));
        await tester.pumpAndSettle();

        // Home greeting banner & stats pill are visible
        expect(find.text('What are we cooking today? 🍳'), findsOneWidget);
        expect(find.text('3 Saved Recipes ✨'), findsOneWidget);

        // Open Settings and tap Replay Startup Splash
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Replay Startup Splash ✨'), findsOneWidget);
        expect(find.text('Enable Background Timer Alerts'), findsOneWidget);
        expect(find.text('Test Notification'), findsOneWidget);

        await tester.tap(find.text('Replay Startup Splash ✨'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Your Cozy AI Cooking Buddy ✨'), findsOneWidget);

        // Tap to skip back cleanly
        await tester.tap(find.text('Mise AI'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'wraps wide desktop web viewports in a 430px rounded mobile phone frame and supports Cozy Cream/Espresso themes',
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

        // Default theme is Cozy Cream (#FFF9F2)
        final lightScaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(
          Theme.of(tester.element(find.byWidget(lightScaffold)))
              .scaffoldBackgroundColor,
          AppTheme.creamBg,
        );

        // Switch to Cozy Espresso dark theme (#1E1916)
        await appState.setThemeMode(ThemeMode.dark);
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(Scaffold).first))
              .scaffoldBackgroundColor,
          AppTheme.espressoBg,
        );
      },
    );
  });

  group('End-to-End UI Flow', () {
    testWidgets(
      'loads 3 sample recipes, filters by ingredient, scales/converts to grams, adds to grocery list, and runs Cook Mode with Celebration Recap',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appState = AppState();
        await tester.runAsync(() => appState.initialize());
        addTearDown(appState.dispose);

        expect(appState.recipes.length, 3);

        await tester.pumpWidget(
          MiseAiRecipeApp(
            appState: appState,
            showSplashOnStart: false,
            enableAmbientAnimations: false,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Verify Cozy Home Greeting & Sample Bento Recipes
        expect(find.text('What are we cooking today? 🍳'), findsOneWidget);
        expect(
          find.text('Crispy Honey-Garlic Gochujang Chicken'),
          findsOneWidget,
        );
        expect(
          find.text('Brown Butter Sea-Salt Chocolate Chip Cookies'),
          findsOneWidget,
        );

        // 2. Test Ingredient Search ("chocolate")
        await tester.enterText(find.byType(TextField).first, 'chocolate');
        await tester.pumpAndSettle();
        expect(
          find.text('Brown Butter Sea-Salt Chocolate Chip Cookies'),
          findsOneWidget,
        );
        expect(
          find.text('Crispy Honey-Garlic Gochujang Chicken'),
          findsNothing,
        );

        // 3. Open Recipe Overview (Hero transition)
        await tester.tap(
          find.text('Brown Butter Sea-Salt Chocolate Chip Cookies'),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 cup'), findsWidgets);

        // 4. Switch to Grams (g) and 2x Scaling
        await tester.tap(find.text('Grams (g)'));
        await tester.pumpAndSettle();
        expect(find.text('227 g'), findsOneWidget);

        await tester.tap(find.text('2x'));
        await tester.pumpAndSettle();
        expect(find.text('454 g'), findsOneWidget);

        // 5. Scroll ingredient row into view, check off & add remaining to Grocery List
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -280));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Unsalted butter'));
        await tester.pumpAndSettle();
        expect(find.text('1/9 ready'), findsOneWidget);

        await tester.tap(find.text('Add 8 to List'));
        await tester.pumpAndSettle();
        expect(appState.uncheckedGroceryCount, 8);

        // 6. Start Step-by-Step Cook Mode
        await tester.tap(find.text('Start Cooking'));
        await tester.pumpAndSettle();

        expect(find.text('Step 1 of 6'), findsOneWidget);
        expect(find.text('Brown the Butter to Hazelnut Aroma'), findsOneWidget);
        // Raw 'vol' button replaced with speaker + scale icons
        expect(find.text('vol'), findsNothing);
        expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
        expect(find.byIcon(Icons.scale_rounded), findsOneWidget);

        // 7. Start Auto-Timer & verify deduplicated single Floating Timer Bar + PiP button
        final startTimerFinder = find.textContaining('Start Timer • Brown Butter');
        await tester.ensureVisible(startTimerFinder);
        await tester.pumpAndSettle();
        await tester.tap(startTimerFinder);
        await tester.pump(const Duration(milliseconds: 300));
        expect(appState.timerManager.timers.length, 1);
        expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsOneWidget);
        // Deduplicated: timer label appears only once inside the bar (not stacked twice)
        expect(find.text('Brown Butter'), findsOneWidget);

        // 8. Toggle "Show Me How" looping video clip
        final clipToggle = find.text('Show Me How (Loop Clip)');
        await tester.ensureVisible(clipToggle);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(clipToggle);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Hide Video Clip'), findsOneWidget);

        // 9. Advance through steps to Dish Complete Celebration Recap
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

        expect(find.text('Dish Complete!'), findsOneWidget);
        expect(find.text("Chef's Kiss!"), findsOneWidget);

        // Tap a rating sticker and save recap
        await tester.tap(find.text('So Good!'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Save Recap & Return'));
        await tester.pump(const Duration(milliseconds: 500));

        // Clean up active timer so test exits cleanly
        for (final t in List.of(appState.timerManager.timers)) {
          appState.timerManager.dismissTimer(t.id);
        }
        await tester.pump();
      },
    );

    testWidgets(
      'imports a TikTok recipe video link through the floating capsule + Import button with bouncing-ingredient loader',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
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

        // Open Import Modal via glowing center + Import button
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();
        expect(find.text('Smart AI Importer'), findsOneWidget);

        // Tap sample TikTok link pill & trigger extraction
        await tester.tap(find.text('TikTok: Chili Oil Noodles'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Extract Recipe & Timestamps'));
        await tester.pump(const Duration(milliseconds: 200));

        // Shimmer progress pills + cute loader header are visible during extraction
        expect(find.text('Cooking up your recipe… ✨'), findsOneWidget);
        expect(find.text('Reading transcript'), findsOneWidget);
        expect(find.text('Extracting ingredients'), findsOneWidget);
        expect(find.text('Mapping timestamps'), findsOneWidget);

        // Let extraction complete
        await tester.pump(const Duration(milliseconds: 2500));
        await tester.pumpAndSettle();

        // Fallback preview shows an amber warning icon (never a green checkmark)
        expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
        expect(find.text('Offline Fallback Preview'), findsOneWidget);

        expect(find.text('Save & Open Recipe'), findsOneWidget);
        await tester.tap(find.text('Save & Open Recipe'));
        await tester.pumpAndSettle();

        expect(appState.recipes.length, 4);
        expect(find.text('Crispy Chili-Oil Scallion Smash Noodles'), findsOneWidget);
      },
    );

    testWidgets(
      'deletes a recipe with confirmation from both Recipe Overview header and Home Library card',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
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
        expect(appState.recipes.length, 3);

        // 1. Delete from Home Library card
        await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
        await tester.pumpAndSettle();
        expect(find.text('Delete Recipe?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(appState.recipes.length, 2);

        // 2. Open remaining recipe & delete from Recipe Overview header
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

        final targetRecipe = appState.recipes.first;
        // Open Recipe Overview
        await tester.tap(find.text(targetRecipe.title));
        await tester.pumpAndSettle();

        // Verify Change Cover button is in Recipe Detail top-right action bar
        expect(find.byTooltip('Change Cover'), findsOneWidget);
        await tester.tap(find.byTooltip('Change Cover'));
        await tester.pumpAndSettle();

        // Modal shows timeline scrubber, presets, and Use This Frame CTA
        expect(find.text('Choose Thumbnail from Video'), findsOneWidget);
        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('25%'), findsOneWidget);
        expect(find.text('50%'), findsOneWidget);
        expect(find.text('75%'), findsOneWidget);
        expect(find.text('90%'), findsOneWidget);
        expect(find.textContaining('Finished Dish'), findsOneWidget);
        expect(find.text('Use This Frame'), findsOneWidget);
        expect(find.text('Upload Photo Instead'), findsOneWidget);

        // Close modal and verify Change Cover button also exists inside Edit Recipe
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Edit Recipe'));
        await tester.pumpAndSettle();
        expect(find.text('Change Cover'), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        // Verify server-side GET /video-frame capture saves base64 cover to local storage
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

        // Verify RecipeCoverArt renders inline base64 data URLs via Image.memory
        expect(find.byType(RecipeCoverArt), findsWidgets);
      },
    );
  });
}

/// Returns a valid 1x1 transparent PNG for network images during widget tests.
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
