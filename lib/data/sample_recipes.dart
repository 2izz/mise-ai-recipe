import '../models/recipe.dart';

/// Pre-loaded realistic sample recipes with working timers, gram equivalents,
/// dynamic inline step amounts, tap-to-substitute suggestions, and mock video
/// timestamp clips so the entire user journey works immediately out of the box.
List<Recipe> buildSampleRecipes() {
  final now = DateTime.now();

  return [
    // 1. TikTok Viral Video — Chicken / Quick Meals
    Recipe(
      id: 'sample_gochujang_chicken',
      title: 'Crispy Honey-Garlic Gochujang Chicken',
      subtitle: 'Shatteringly crisp chicken bites tossed in glossy sweet-heat Korean chili glaze.',
      coverImageUrl:
          'https://images.unsplash.com/photo-1567620832903-9fc6debc209f?auto=format&fit=crop&w=1000&q=80',
      accentGradientColors: const [0xFFD94A27, 0xFF6E1D13],
      coverEmoji: '🍗',
      sourceType: RecipeSourceType.tiktok,
      sourceUrl: 'https://www.tiktok.com/@chef.kaito/video/7391827461928',
      sourceCreator: '@chef.kaito',
      prepMinutes: 15,
      cookMinutes: 18,
      difficulty: RecipeDifficulty.easy,
      servings: 2,
      servingUnit: 'servings',
      categories: const ['Quick Meals', 'Chicken', 'Asian', 'High-Protein'],
      personalNotes:
          'Double-frying for the last 2 minutes makes the crust stay crunchy even after glazing.',
      rating: 4.9,
      createdAt: now.subtract(const Duration(days: 2)),
      isFavorite: true,
      ingredients: const [
        RecipeIngredient(
          id: 'ing_gc_1',
          name: 'Boneless skinless chicken thighs',
          quantity: 1,
          unit: 'lb',
          grams: 454,
          aisle: 'Meat & Seafood',
          prepNote: 'cut into 1-inch bite-sized pieces',
          substitutions: [
            IngredientSubstitution(
              name: 'Chicken breast',
              ratio: '1:1',
              note: 'Fry 1 minute less so it stays juicy.',
            ),
            IngredientSubstitution(
              name: 'Extra-firm tofu (pressed)',
              ratio: '1:1',
              note: 'Tear into craggy chunks for maximum crispiness.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_2',
          name: 'Cornstarch',
          quantity: 0.5,
          unit: 'cup',
          grams: 64,
          aisle: 'Pantry',
          substitutions: [
            IngredientSubstitution(
              name: 'Potato starch',
              ratio: '1:1',
              note: 'Produces an even lighter, glassier crunch.',
            ),
            IngredientSubstitution(
              name: 'All-purpose flour + baking powder',
              ratio: '1:1 + ½ tsp baking powder',
              note: 'Slightly thicker crust but crisps nicely.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_3',
          name: 'Gochujang (Korean chili paste)',
          quantity: 2,
          unit: 'tbsp',
          grams: 36,
          aisle: 'International',
          substitutions: [
            IngredientSubstitution(
              name: 'Sriracha + miso paste',
              ratio: '1½ tbsp sriracha + ½ tbsp miso',
              note: 'Captures the fermented heat and umami depth.',
            ),
            IngredientSubstitution(
              name: 'Calabrian chili paste',
              ratio: '1:1',
              note: 'Brighter fruity spice; add 1 tsp extra honey.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_4',
          name: 'Raw honey',
          quantity: 3,
          unit: 'tbsp',
          grams: 63,
          aisle: 'Pantry',
          substitutions: [
            IngredientSubstitution(
              name: 'Pure maple syrup',
              ratio: '1:1',
              note: 'Slightly thinner glaze — simmer 30 sec longer.',
            ),
            IngredientSubstitution(
              name: 'Brown sugar + warm water',
              ratio: '3 tbsp sugar + 1 tbsp water',
              note: 'Caramelizes fast on medium-low heat.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_5',
          name: 'Low-sodium soy sauce',
          quantity: 2,
          unit: 'tbsp',
          grams: 30,
          aisle: 'International',
          substitutions: [
            IngredientSubstitution(
              name: 'Tamari (gluten-free)',
              ratio: '1:1',
              note: 'Richer flavor and naturally gluten-free.',
            ),
            IngredientSubstitution(
              name: 'Coconut aminos',
              ratio: '1:1 + pinch of salt',
              note: 'Slightly sweeter; dial back honey by 1 tsp.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_6',
          name: 'Rice vinegar',
          quantity: 1,
          unit: 'tbsp',
          grams: 15,
          aisle: 'Pantry',
          substitutions: [
            IngredientSubstitution(
              name: 'Apple cider vinegar',
              ratio: '1:1',
              note: 'Very close acidity and subtle sweetness.',
            ),
            IngredientSubstitution(
              name: 'Fresh lime juice',
              ratio: '1:1',
              note: 'Adds bright citrus lift at the end.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_7',
          name: 'Garlic cloves',
          quantity: 4,
          unit: 'cloves',
          grams: 16,
          aisle: 'Produce',
          prepNote: 'finely minced',
          substitutions: [
            IngredientSubstitution(
              name: 'Garlic powder',
              ratio: '1 tsp',
              note: 'Whisk straight into the glaze mixture.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_8',
          name: 'Toasted sesame oil',
          quantity: 1,
          unit: 'tsp',
          grams: 5,
          aisle: 'International',
          substitutions: [
            IngredientSubstitution(
              name: 'Neutral oil + toasted sesame seeds',
              ratio: '1 tsp oil + 1 tbsp seeds',
              note: 'Finish with extra seeds for nutty aroma.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_gc_9',
          name: 'Green onions & sesame seeds',
          quantity: 2,
          unit: 'stalks',
          grams: 30,
          aisle: 'Produce',
          prepNote: 'thinly sliced for garnish',
          substitutions: [
            IngredientSubstitution(
              name: 'Fresh chives',
              ratio: '2 tbsp chopped',
              note: 'Delicate onion finish.',
            ),
          ],
        ),
      ],
      steps: const [
        RecipeStep(
          id: 'step_gc_1',
          stepNumber: 1,
          title: 'Dry & Coat the Chicken',
          instruction:
              'Pat {{amt:1|lb|454|chicken thighs}} thoroughly dry with paper towels, season with salt and cracked pepper, then toss in {{amt:0.5|cup|64|cornstarch}} until every piece has a powdery, craggy coat.',
          timestamp: VideoTimestampClip(
            startSeconds: 4,
            endSeconds: 18,
            caption: 'Pressing cornstarch firmly into thigh chunks',
            visualCue: 'Look for dry, matte edges — shake off any loose dust before frying.',
          ),
          chefTip: 'Let the coated chicken rest 2 minutes so the starch hydrates slightly and clings.',
          timers: [
            StepTimerConfig(
              id: 'tmr_gc_rest',
              label: 'Starch Rest',
              durationSeconds: 120,
              triggerCue: 'Resting detected (2 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_gc_2',
          stepNumber: 2,
          title: 'Whisk the Sweet-Heat Glaze',
          instruction:
              'In a small bowl, whisk together {{amt:2|tbsp|36|gochujang}}, {{amt:3|tbsp|63|raw honey}}, {{amt:2|tbsp|30|soy sauce}}, {{amt:1|tbsp|15|rice vinegar}}, and {{amt:1|tsp|5|toasted sesame oil}} until completely smooth and ruby-red.',
          timestamp: VideoTimestampClip(
            startSeconds: 19,
            endSeconds: 31,
            caption: 'Whisking gochujang glaze until glossy',
            visualCue: 'Smooth ribbon texture with no dark chili paste lumps left.',
          ),
        ),
        RecipeStep(
          id: 'step_gc_3',
          stepNumber: 3,
          title: 'First Crisp Shallow-Fry',
          instruction:
              'Heat neutral oil in a wide skillet over medium-high heat until shimmering (350°F / 175°C). Fry the chicken in a single uncrowded layer for 6 minutes, turning halfway until pale golden and cooked through.',
          timestamp: VideoTimestampClip(
            startSeconds: 32,
            endSeconds: 52,
            caption: 'Shallow-frying chicken without crowding the pan',
            visualCue: 'Steady active sizzle around every piece; golden edges on the underside.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_gc_fry1',
              label: 'First Fry (Flip at 3m)',
              durationSeconds: 360,
              triggerCue: 'Frying duration detected (6 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_gc_4',
          stepNumber: 4,
          title: 'Flash Double-Crisp',
          instruction:
              'Rest the chicken on a wire rack for 2 minutes while bringing the oil up slightly, then return the pieces to the skillet for 2 minutes until deep golden and audibly crunchy.',
          timestamp: VideoTimestampClip(
            startSeconds: 53,
            endSeconds: 67,
            caption: 'Second high-heat flash fry for crunch',
            visualCue: 'Tap a piece with tongs — it should sound crisp and hollow.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_gc_fry2',
              label: 'Double-Crisp Flash',
              durationSeconds: 120,
              triggerCue: 'Crisping duration detected (2 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_gc_5',
          stepNumber: 5,
          title: 'Bubble Garlic & Reduce Glaze',
          instruction:
              'Pour off excess oil leaving just a thin film. Over medium-low heat, sauté {{amt:4|cloves|16|minced garlic}} for 30 seconds until fragrant, then pour in the glaze and simmer for 90 seconds until thickened and syrupy.',
          timestamp: VideoTimestampClip(
            startSeconds: 68,
            endSeconds: 83,
            caption: 'Simmering glaze to sticky-glossy consistency',
            visualCue: 'Large glossy bubbles form across the pan and coat the back of a spoon.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_gc_garlic',
              label: 'Sauté Garlic',
              durationSeconds: 30,
              triggerCue: 'Sauté detected (30 sec)',
            ),
            StepTimerConfig(
              id: 'tmr_gc_simmer',
              label: 'Simmer Glaze',
              durationSeconds: 90,
              triggerCue: 'Simmering detected (90 sec)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_gc_6',
          stepNumber: 6,
          title: 'Toss, Garnish & Serve Hot',
          instruction:
              'Kill the heat, add the crispy chicken immediately, and toss rapidly for 20 seconds so every ridge is lacquered. Plate over steamed rice and shower with {{amt:2|stalks|30|green onions & sesame seeds}}.',
          timestamp: VideoTimestampClip(
            startSeconds: 84,
            endSeconds: 96,
            caption: 'Off-heat lacquer toss & sesame finish',
            visualCue: 'Every bite gleams evenly without pooling sauce at the bottom.',
          ),
        ),
      ],
    ),

    // 2. YouTube Video — Baking / Desserts (Showcases Volume -> Grams & Scaling)
    Recipe(
      id: 'sample_brown_butter_cookies',
      title: 'Brown Butter Sea-Salt Chocolate Chip Cookies',
      subtitle: 'Toffee-scented browned butter, crisp caramelized rims, and puddles of dark chocolate.',
      coverImageUrl:
          'https://images.unsplash.com/photo-1499636136210-6f4ee915583e?auto=format&fit=crop&w=1000&q=80',
      accentGradientColors: const [0xFF8C5A2B, 0xFF3E2212],
      coverEmoji: '🍪',
      sourceType: RecipeSourceType.youtube,
      sourceUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      sourceCreator: 'Claire Bakes Lab',
      prepMinutes: 20,
      cookMinutes: 12,
      difficulty: RecipeDifficulty.medium,
      servings: 12,
      servingUnit: 'cookies',
      categories: const ['Baking', 'Desserts', 'Sweet', 'Weekend'],
      personalNotes:
          'Switch to Grams (g) mode for bakery accuracy! Pull cookies when centers still look slightly underbaked.',
      rating: 5.0,
      createdAt: now.subtract(const Duration(days: 5)),
      isFavorite: true,
      ingredients: const [
        RecipeIngredient(
          id: 'ing_cc_1',
          name: 'Unsalted butter',
          quantity: 1,
          unit: 'cup',
          grams: 227,
          aisle: 'Dairy',
          prepNote: 'cut into 8 even pieces',
          substitutions: [
            IngredientSubstitution(
              name: 'Salted butter',
              ratio: '1:1',
              note: 'Reduce added kosher salt by ¼ tsp.',
            ),
            IngredientSubstitution(
              name: 'Plant-based baking butter',
              ratio: '1:1',
              note: 'Melt gently instead of browning (no milk solids).',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_2',
          name: 'Dark brown sugar (packed)',
          quantity: 1,
          unit: 'cup',
          grams: 213,
          aisle: 'Baking',
          substitutions: [
            IngredientSubstitution(
              name: 'Light brown sugar + molasses',
              ratio: '1 cup + 1 tbsp molasses',
              note: 'Preserves that deep chew and toffee note.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_3',
          name: 'Granulated white sugar',
          quantity: 0.5,
          unit: 'cup',
          grams: 100,
          aisle: 'Baking',
          substitutions: [
            IngredientSubstitution(
              name: 'Cane sugar',
              ratio: '1:1',
              note: 'Slightly coarser edge crunch.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_4',
          name: 'All-purpose flour',
          quantity: 2.25,
          unit: 'cups',
          grams: 270,
          aisle: 'Baking',
          substitutions: [
            IngredientSubstitution(
              name: 'Bread flour (chewier)',
              ratio: '1:1 by weight',
              note: 'Gives extra bakery chew — best measured in grams.',
            ),
            IngredientSubstitution(
              name: '1:1 Gluten-Free baking blend',
              ratio: '1:1',
              note: 'Chill dough full 30 minutes to hydrate flour.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_5',
          name: 'Large eggs (room temp)',
          quantity: 2,
          unit: 'eggs',
          grams: 100,
          aisle: 'Dairy',
          substitutions: [
            IngredientSubstitution(
              name: 'Flax eggs',
              ratio: '2 tbsp ground flax + 6 tbsp warm water',
              note: 'Let gel for 5 minutes before mixing.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_6',
          name: 'Baking soda',
          quantity: 1,
          unit: 'tsp',
          grams: 5,
          aisle: 'Baking',
        ),
        RecipeIngredient(
          id: 'ing_cc_7',
          name: 'Pure vanilla extract',
          quantity: 2,
          unit: 'tsp',
          grams: 10,
          aisle: 'Baking',
          substitutions: [
            IngredientSubstitution(
              name: 'Vanilla bean paste',
              ratio: '1:1',
              note: 'Adds gorgeous real vanilla specks.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_8',
          name: '70% dark chocolate chunks',
          quantity: 1.5,
          unit: 'cups',
          grams: 255,
          aisle: 'Baking',
          prepNote: 'roughly chopped from a baking bar',
          substitutions: [
            IngredientSubstitution(
              name: 'Semi-sweet chocolate chips',
              ratio: '1:1',
              note: 'Holds shape instead of melting into flat puddles.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_cc_9',
          name: 'Flaky sea salt',
          quantity: 1,
          unit: 'tsp',
          grams: 4,
          aisle: 'Spices',
          prepNote: 'for topping straight out of the oven',
        ),
      ],
      steps: const [
        RecipeStep(
          id: 'step_cc_1',
          stepNumber: 1,
          title: 'Brown the Butter to Hazelnut Aroma',
          instruction:
              'Melt {{amt:1|cup|227|unsalted butter}} in a light-colored saucepan over medium heat, swirling continuously for 5 minutes as it foams, crackles, and turns deep amber with toasted nutty milk solids at the bottom.',
          timestamp: VideoTimestampClip(
            startSeconds: 18,
            endSeconds: 62,
            caption: 'Swirling butter past the foam stage into amber brown',
            visualCue: 'As soon as crackling quiets and toasted flecks appear, pull off the stove.',
          ),
          chefTip: 'Transfer immediately to a heatproof mixing bowl (scrape every brown speck!) so carryover heat doesn’t burn it.',
          timers: [
            StepTimerConfig(
              id: 'tmr_cc_brown',
              label: 'Brown Butter',
              durationSeconds: 300,
              triggerCue: 'Browning duration detected (5 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_cc_2',
          stepNumber: 2,
          title: 'Cool Butter & Beat in Sugars',
          instruction:
              'Let the browned butter cool for 8 minutes until warm, not hot. Whisk in {{amt:1|cup|213|dark brown sugar}} and {{amt:0.5|cup|100|granulated sugar}} vigorously for 1 minute until glossy like wet sand.',
          timestamp: VideoTimestampClip(
            startSeconds: 63,
            endSeconds: 98,
            caption: 'Emulsifying cooled brown butter with sugars',
            visualCue: 'Bowl should feel comfortably warm to the palm before adding eggs.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_cc_cool',
              label: 'Cool Brown Butter',
              durationSeconds: 480,
              triggerCue: 'Cooling rest detected (8 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_cc_3',
          stepNumber: 3,
          title: 'Whip Eggs Until Ribbon-Thick',
          instruction:
              'Add {{amt:2|eggs|100|large eggs}} and {{amt:2|tsp|10|vanilla extract}}. Whisk briskly for 2 minutes until pale caramel-colored and thick — this creates the crackly shiny top.',
          timestamp: VideoTimestampClip(
            startSeconds: 99,
            endSeconds: 132,
            caption: 'Aerating eggs into sugar-butter base',
            visualCue: 'Batter lightens by two shades and falls in thick ribbons.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_cc_whip',
              label: 'Whip Eggs',
              durationSeconds: 120,
              triggerCue: 'Mixing duration detected (2 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_cc_4',
          stepNumber: 4,
          title: 'Fold Dry Ingredients & Chocolate',
          instruction:
              'Sift in {{amt:2.25|cups|270|all-purpose flour}}, {{amt:1|tsp|5|baking soda}}, and ½ tsp salt. Fold gently until just a few flour streaks remain, then fold in {{amt:1.5|cups|255|dark chocolate chunks}}.',
          timestamp: VideoTimestampClip(
            startSeconds: 133,
            endSeconds: 168,
            caption: 'Gentle spatula fold to prevent tough cookies',
            visualCue: 'Stop mixing the exact moment dry streaks vanish.',
          ),
        ),
        RecipeStep(
          id: 'step_cc_5',
          stepNumber: 5,
          title: 'Scoop & Chill Dough',
          instruction:
              'Scoop generous 3-tablespoon mounds onto a parchment-lined sheet and chill in the fridge for 20 minutes while preheating your oven to 350°F (175°C).',
          timestamp: VideoTimestampClip(
            startSeconds: 169,
            endSeconds: 194,
            caption: 'Portioning tall dough balls for thick centers',
            visualCue: 'Press 2–3 extra chocolate shards onto the top of each dough ball.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_cc_chill',
              label: 'Chill Dough',
              durationSeconds: 1200,
              triggerCue: 'Chilling duration detected (20 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_cc_6',
          stepNumber: 6,
          title: 'Bake, Pan-Bang & Sea Salt',
          instruction:
              'Bake for 11 minutes until edges are deep golden and centers still look softly set. Immediately top with {{amt:1|tsp|4|flaky sea salt}} and rest on the hot tray for 5 minutes to finish setting.',
          timestamp: VideoTimestampClip(
            startSeconds: 195,
            endSeconds: 224,
            caption: 'Golden edges, soft centers & flaky salt finish',
            visualCue: 'Gently tap the sheet pan on the counter once for signature ripples.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_cc_bake',
              label: 'Bake Cookies',
              durationSeconds: 660,
              triggerCue: 'Baking duration detected (11 min)',
            ),
            StepTimerConfig(
              id: 'tmr_cc_panrest',
              label: 'Tray Set Rest',
              durationSeconds: 300,
              triggerCue: 'Resting duration detected (5 min)',
            ),
          ],
        ),
      ],
    ),

    // 3. Instagram Reels — Quick Meals / Seafood
    Recipe(
      id: 'sample_tuscan_salmon',
      title: '15-Minute Creamy Tuscan Garlic Salmon',
      subtitle: 'Golden pan-seared salmon fillets nestled in velvety sun-dried tomato & parmesan spinach cream.',
      coverImageUrl:
          'https://images.unsplash.com/photo-1519708227418-c8fd9a32b7a2?auto=format&fit=crop&w=1000&q=80',
      accentGradientColors: const [0xFF2B6E5C, 0xFF143A32],
      coverEmoji: '🐟',
      sourceType: RecipeSourceType.instagram,
      sourceUrl: 'https://www.instagram.com/reel/C8xK9p2L1mN/',
      sourceCreator: '@weeknight.table',
      prepMinutes: 5,
      cookMinutes: 12,
      difficulty: RecipeDifficulty.easy,
      servings: 2,
      servingUnit: 'fillets',
      categories: const ['Quick Meals', 'Seafood', 'High-Protein', 'One-Pan'],
      personalNotes:
          'Serve with crusty sourdough to mop up the garlic parmesan sauce.',
      rating: 4.8,
      createdAt: now.subtract(const Duration(days: 1)),
      isFavorite: false,
      ingredients: const [
        RecipeIngredient(
          id: 'ing_ts_1',
          name: 'Skin-on salmon fillets',
          quantity: 2,
          unit: 'fillets',
          grams: 340,
          aisle: 'Meat & Seafood',
          prepNote: 'patted bone-dry',
          substitutions: [
            IngredientSubstitution(
              name: 'Jumbo shrimp (peeled)',
              ratio: '340 g',
              note: 'Sear 90 seconds per side instead of 4 minutes.',
            ),
            IngredientSubstitution(
              name: 'Chicken cutlets',
              ratio: '2 cutlets (340 g)',
              note: 'Sear 4–5 minutes per side until 165°F.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_ts_2',
          name: 'Olive oil',
          quantity: 1,
          unit: 'tbsp',
          grams: 14,
          aisle: 'Pantry',
        ),
        RecipeIngredient(
          id: 'ing_ts_3',
          name: 'Garlic cloves',
          quantity: 4,
          unit: 'cloves',
          grams: 16,
          aisle: 'Produce',
          prepNote: 'thinly sliced',
        ),
        RecipeIngredient(
          id: 'ing_ts_4',
          name: 'Sun-dried tomatoes in oil',
          quantity: 0.33,
          unit: 'cup',
          grams: 55,
          aisle: 'Pantry',
          prepNote: 'drained and julienned',
          substitutions: [
            IngredientSubstitution(
              name: 'Halved cherry tomatoes',
              ratio: '1 cup (150 g)',
              note: 'Blister 3 minutes until jammy before adding cream.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_ts_5',
          name: 'Heavy whipping cream',
          quantity: 0.75,
          unit: 'cup',
          grams: 180,
          aisle: 'Dairy',
          substitutions: [
            IngredientSubstitution(
              name: 'Full-fat coconut milk',
              ratio: '1:1',
              note: 'Dairy-free option — add an extra squeeze of lemon.',
            ),
            IngredientSubstitution(
              name: 'Half-and-half + 1 tsp cornstarch',
              ratio: '¾ cup',
              note: 'Lighter body while keeping silky thickness.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_ts_6',
          name: 'Fresh baby spinach',
          quantity: 2,
          unit: 'cups',
          grams: 60,
          aisle: 'Produce',
          substitutions: [
            IngredientSubstitution(
              name: 'Baby kale',
              ratio: '2 cups',
              note: 'Simmer 1 extra minute to soften leaves.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_ts_7',
          name: 'Freshly grated Parmigiano-Reggiano',
          quantity: 0.5,
          unit: 'cup',
          grams: 45,
          aisle: 'Dairy',
          substitutions: [
            IngredientSubstitution(
              name: 'Pecorino Romano',
              ratio: '⅓ cup (30 g)',
              note: 'Saltier and sharper — taste before adding extra salt.',
            ),
          ],
        ),
        RecipeIngredient(
          id: 'ing_ts_8',
          name: 'Fresh lemon juice',
          quantity: 1,
          unit: 'tbsp',
          grams: 15,
          aisle: 'Produce',
        ),
      ],
      steps: const [
        RecipeStep(
          id: 'step_ts_1',
          stepNumber: 1,
          title: 'Crisp-Sear the Salmon',
          instruction:
              'Season {{amt:2|fillets|340|salmon fillets}} with salt and black pepper. Heat {{amt:1|tbsp|14|olive oil}} in a skillet over medium-high heat and sear skin-side down for 4 minutes without moving, then flip for 2 minutes and transfer to a warm plate.',
          timestamp: VideoTimestampClip(
            startSeconds: 3,
            endSeconds: 22,
            caption: 'Pressing salmon gently with spatula for flat crispy skin',
            visualCue: 'Opaque pink rises two-thirds up the side before you flip.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_ts_skin',
              label: 'Sear Skin Side',
              durationSeconds: 240,
              triggerCue: 'Searing detected (4 min)',
            ),
            StepTimerConfig(
              id: 'tmr_ts_flip',
              label: 'Sear Top Side',
              durationSeconds: 120,
              triggerCue: 'Searing detected (2 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_ts_2',
          stepNumber: 2,
          title: 'Bloom Garlic & Sun-Dried Tomatoes',
          instruction:
              'Lower heat to medium. Toss in {{amt:4|cloves|16|sliced garlic}} and {{amt:0.33|cup|55|sun-dried tomatoes}}, stirring for 1 minute until the oil turns warm ruby and aromatic.',
          timestamp: VideoTimestampClip(
            startSeconds: 23,
            endSeconds: 34,
            caption: 'Blooming garlic and julienned tomatoes in salmon drippings',
            visualCue: 'Keep garlic pale gold — never browned.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_ts_aromatics',
              label: 'Bloom Aromatics',
              durationSeconds: 60,
              triggerCue: 'Sauté detected (1 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_ts_3',
          stepNumber: 3,
          title: 'Simmer the Parmesan Cream',
          instruction:
              'Pour in {{amt:0.75|cup|180|heavy cream}} and bring to a gentle bubble. Simmer for 3 minutes until lightly thickened, then whisk in {{amt:0.5|cup|45|grated parmesan}} until velvety smooth.',
          timestamp: VideoTimestampClip(
            startSeconds: 35,
            endSeconds: 49,
            caption: 'Melting parmesan off the rapid boil for silky emulsion',
            visualCue: 'Gentle perimeter bubbles only so the cream never splits.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_ts_simmer',
              label: 'Reduce Cream Sauce',
              durationSeconds: 180,
              triggerCue: 'Simmering detected (3 min)',
            ),
          ],
        ),
        RecipeStep(
          id: 'step_ts_4',
          stepNumber: 4,
          title: 'Wilt Spinach & Brighten',
          instruction:
              'Fold in {{amt:2|cups|60|baby spinach}} until just wilted (about 45 seconds), then stir in {{amt:1|tbsp|15|fresh lemon juice}} to lift the richness.',
          timestamp: VideoTimestampClip(
            startSeconds: 50,
            endSeconds: 58,
            caption: 'Folding spinach into warm garlic cream',
            visualCue: 'Leaves should stay vivid emerald green.',
          ),
        ),
        RecipeStep(
          id: 'step_ts_5',
          stepNumber: 5,
          title: 'Nestle Salmon & Spoon Sauce',
          instruction:
              'Return the seared salmon skin-side up into the skillet for 1 minute so it warms through while keeping the skin crisp. Spoon glossy sauce over the edges and serve immediately.',
          timestamp: VideoTimestampClip(
            startSeconds: 59,
            endSeconds: 68,
            caption: 'Plating skillet-to-table with crisp skin intact',
            visualCue: 'Leave the top skin uncovered so it stays crackly.',
          ),
          timers: [
            StepTimerConfig(
              id: 'tmr_ts_warm',
              label: 'Warm Through',
              durationSeconds: 60,
              triggerCue: 'Finishing detected (1 min)',
            ),
          ],
        ),
      ],
    ),
  ];
}
