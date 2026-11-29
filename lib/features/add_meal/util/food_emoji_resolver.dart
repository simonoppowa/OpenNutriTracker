/// Maps a food's head noun (first comma-separated token of the
/// description) to a representative emoji. Rendered as a Text widget so the
/// platform's color emoji font draws it — Apple Color Emoji on iOS, Noto
/// Color Emoji on Android.
///
/// Lookup is name-only — no category fallback. USDA descriptions follow
/// `Head noun, qualifier, qualifier, …`, so the first token is the
/// real identity of the food ("Milk, fluid, nonfat..." → "milk").
/// The only caller applies this to FDC base-food items; OFF products are
/// branded, so they keep their placeholder icon rather than risk a
/// misleading head-noun match.
///
/// Returns `null` when the head noun isn't in the curated map — callers
/// should fall back to their existing iconography. Keeping the map small
/// and curated avoids a long-tail with mismatched emoji ("seaweed" → 🌿
/// looks wrong; we'd rather show no emoji than a misleading one).
///
/// [languageCode] `de` adds a German lookup for the names the bundled basic
/// foods and the BLS records carry ("Hühnerei roh", "Weizen Mehl, Type
/// 405"), see [_resolveGermanFoodEmoji]. Any other language uses the English
/// head-noun map alone.
String? resolveFoodEmoji(String? name, {String? languageCode}) {
  if (name == null || name.isEmpty) return null;
  final head = name.split(',').first.trim().toLowerCase();
  if (head.isEmpty) return null;
  final english = _nounToEmoji[head];
  if (english != null || languageCode != 'de') return english;
  return _resolveGermanFoodEmoji(head);
}

/// German food names are compounds whose **last** part names the food:
/// Hühner**ei**, Weizen**mehl**, Voll**milch**, Kidney**bohne**. So each
/// word before the first comma is matched by its ending against
/// [_germanEndings], longest ending first ("knoblauch" before "lauch",
/// "kürbiskern" ends in "kern", not "kürbis"), and the first word that
/// matches decides. BLS names put the food first ("Hühnerei roh", "Rind
/// Hackfleisch, roh"), which is why the first match wins.
///
/// German only, on purpose: matched by ending, an English name would
/// misfire ("tamarind" ends in "rind", beef). The same rule as the English
/// map holds — no emoji rather than a misleading one — so the list is
/// curated, an ending that would catch the wrong food has its exception
/// listed as a longer ending ("brei" before "ei"), and a food with no
/// fitting emoji is listed under the empty one, which stops the search.
String? _resolveGermanFoodEmoji(String head) {
  for (final word in head.split(RegExp(r'[\s/\-()]+'))) {
    if (word.length < 2) continue;
    for (final (ending, emoji) in _germanEndingsLongestFirst) {
      if (word.endsWith(ending)) return emoji.isEmpty ? null : emoji;
    }
  }
  return null;
}

const Map<String, List<String>> _germanEndings = {
  // A food the list has no fitting emoji for, matched first so a later word
  // cannot give it a wrong one: "Hefe Flocken" is not a bowl of cereal.
  '': ['hefe', 'essig', 'tofu'],
  '🥚': ['ei', 'eier', 'eigelb', 'eiklar'],
  '🥣': ['brei', 'flocken', 'müsli'],
  '🌾': ['mehl', 'weizen', 'hafer', 'roggen', 'dinkel', 'couscous', 'bulgur', 'quinoa', 'grieß'],
  '🍚': ['reis'],
  '🍝': ['teigwaren', 'nudel', 'nudeln', 'spaghetti'],
  '🍞': ['brot', 'toast'],
  '🥖': ['brötchen', 'baguette'],
  '🥛': ['milch', 'sahne', 'rahm', 'drink'],
  '🍦': ['joghurt', 'quark', 'skyr'],
  '🧀': ['käse', 'gouda', 'emmentaler', 'mozzarella', 'parmesan', 'feta', 'camembert', 'halloumi'],
  '🧈': ['butter', 'margarine'],
  '🫒': ['öl', 'olive', 'oliven'],
  '🍅': ['tomate', 'tomaten'],
  '🥒': ['gurke', 'zucchini'],
  '🫑': ['paprika', 'gemüsepaprika'],
  '🧅': ['zwiebel', 'lauch', 'porree'],
  '🧄': ['knoblauch'],
  '🥕': ['karotte', 'möhre', 'möhren'],
  '🥦': ['broccoli', 'brokkoli', 'blumenkohl'],
  '🥬': ['salat', 'kohl', 'kohlrabi', 'sellerie'],
  '🍃': ['spinat', 'rucola'],
  '🍆': ['aubergine'],
  '🎃': ['kürbis'],
  '🎍': ['spargel'],
  '🫘': ['bohne', 'bohnen', 'linse', 'linsen', 'kichererbse'],
  '🟢': ['erbse', 'erbsen'],
  '🌽': ['mais'],
  '🍄': ['champignon', 'pilz', 'pilze'],
  '🥑': ['avocado'],
  '🥔': ['kartoffel', 'kartoffeln'],
  '🍠': ['süßkartoffel', 'batate'],
  '🍎': ['apfel', 'äpfel'],
  '🍌': ['banane', 'bananen'],
  '🍊': ['orange', 'mandarine', 'grapefruit'],
  '🍋': ['zitrone', 'limette'],
  '🍐': ['birne'],
  '🍓': ['erdbeere', 'himbeere'],
  '🫐': ['heidelbeere', 'blaubeere', 'brombeere'],
  '🍇': ['traube', 'rosine'],
  '🍒': ['kirsche'],
  '🍑': ['pfirsich', 'nektarine', 'aprikose'],
  '🍍': ['ananas'],
  '🥭': ['mango'],
  '🥝': ['kiwi'],
  '🍈': ['melone'],
  '🍉': ['wassermelone'],
  '🥥': ['kokosnuss'],
  '🥜': ['nuss', 'mandel', 'erdnuss'],
  '🌰': ['kern', 'samen', 'sesam'],
  '🍗': ['hähnchen', 'huhn'],
  '🦃': ['pute', 'puten', 'putenbrust'],
  '🥩': ['rind', 'hackfleisch'],
  '🥓': ['schwein', 'speck'],
  '🍖': ['schinken'],
  '🌭': ['wurst', 'würstchen', 'salami'],
  '🐟': ['fisch', 'lachs', 'dorsch', 'kabeljau', 'hering', 'seelachs', 'pollack'],
  '🦐': ['garnele', 'krabbe'],
  '💧': ['wasser'],
  '☕': ['kaffee'],
  '🍵': ['tee'],
  '🧃': ['saft'],
  '🍬': ['zucker'],
  '🍯': ['honig'],
  '🍫': ['schokolade', 'kakaopulver'],
  '🧂': ['salz'],
  '🥫': ['ketchup', 'senf', 'mayonnaise', 'tomatenmark'],
  '🌿': ['ingwer', 'basilikum', 'petersilie'],
};

final List<(String, String)> _germanEndingsLongestFirst = [
  for (final entry in _germanEndings.entries)
    for (final ending in entry.value) (ending, entry.key),
]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

/// Source of truth: each emoji owns the head nouns it should match.
/// Grouping by emoji makes duplicates obvious at a glance and keeps the
/// noun→emoji direction easy to extend (just append to the right list).
///
/// **Plural and spacing variants are generated automatically** by
/// [_variantsOf] when building [_nounToEmoji]: a regular `+s` plural and,
/// for multi-word nouns, the same forms with spaces collapsed
/// ("olive oil" → also matches "oliveoil" / "oliveoils"). So only list
/// the canonical singular here. Irregular plurals (-ies, -oes, fungus→fungi)
/// must still be listed explicitly because the variant generator only
/// handles regular cases.
const Map<String, List<String>> _emojiToNouns = {
  // dairy + eggs
  '🥛': ['milk', 'cream', 'buttermilk', 'almond milk', 'soy milk', 'coconut milk', 'rice milk', 'oat milk'],
  '🧀': ['cheese'],
  '🍦': ['yogurt', 'yoghurt', 'ice cream', 'frozen yogurt', 'milk dessert'],
  '🧈': ['butter', 'almond butter', 'sesame butter'],
  '🥚': ['egg'],

  // meat
  '🥩': ['beef', 'bison', 'venison', 'goat'],
  '🥓': ['pork', 'bacon'],
  '🍖': ['lamb', 'veal', 'game meat', 'ham'],
  '🍗': ['chicken'],
  '🦃': ['turkey'],
  '🦆': ['duck'],
  '🌭': ['sausage', 'hot dog'],

  // seafood
  '🐟': ['fish', 'salmon', 'tuna', 'sea bass', 'cod', 'herring', 'mackerel', 'sardine', 'fish oil'],
  '🦐': ['shrimp', 'crustacean'],
  '🦀': ['crab', 'crab meat', 'seafood'],
  '🦞': ['lobster'],
  '🦪': ['mollusk', 'oyster', 'scallop', 'clam'],
  '🦑': ['squid'],
  '🍤': ['fried shrimp', 'tempura'],

  // grains + bread
  '🍞': ['bread'],
  '🥖': ['baguette'],
  '🥯': ['bagel'],
  '🥐': ['croissant'],
  '🍚': ['rice', 'wild rice', 'rice flour'],
  '🍝': ['pasta', 'spaghetti'],
  '🍜': ['noodle', 'ramen'],
  '🥣': ['cereal', 'cereals ready-to-eat', 'oatmeal'],
  '🌾': ['wheat flour', 'oat', 'bulgur', 'couscous', 'quinoa', 'buckwheat', 'buckwheat flour'],
  '🥞': ['pancake', 'crepe'],
  '🧇': ['waffle'],
  '🫓': ['tortilla', 'flatbread'],

  // vegetables
  '🥔': ['potato', 'potatoes', 'potato flour'],
  '🍠': ['sweet potato', 'sweet potatoes', 'sweet potato flour'],
  '🌽': ['corn', 'maize', 'corn flour'],
  '🍅': ['tomato', 'tomatoes'],
  '🧅': ['onion', 'shallot', 'leek', 'onion powder', 'onion flake', 'onion ring'],
  '🧄': ['garlic', 'garlic powder'],
  '🥕': ['carrot'],
  '🥦': ['broccoli'],
  '🥬': ['cabbage', 'lettuce', 'salad green', 'greens', 'celery'],
  '🍃': ['spinach', 'kale', 'rucola', 'arugula', 'collard green'],
  '🥒': ['cucumber', 'pickle', 'zucchini', 'courgette'],
  '🌶️': ['pepper', 'chili'],
  '🍄': ['mushroom', 'fungus', 'fungi', 'truffle'],
  '🍆': ['eggplant', 'aubergine'],
  '🎃': ['squash', 'pumpkin', 'pumpkin flour'],
  '🥑': ['avocado', 'guacamole'],
  '🟢': ['pea', 'pod', 'edamame', 'fava bean', 'soybean', 'soybean flour', 'pea flour'],
  '🫘': ['bean', 'red bean', 'black bean', 'lima bean', 'chickpea', 'mung bean', 'lentil'],
  '🎍': ['bamboo shoot', 'asparagus'],
  '🌱': ['sprout', 'microgreen'],

  // fruit
  '🍎': ['apple', 'fruit salad'],
  '🍌': ['banana'],
  '🍊': ['orange', 'clementine', 'mandarin'],
  '🍋': ['lemon', 'lime'],
  '🍇': ['grape'],
  '🍓': ['strawberry', 'strawberries', 'raspberry', 'raspberries'],
  '🫐': ['blueberry', 'blueberries', 'blackberry', 'blackberries'],
  '🍒': ['cherry', 'cherries'],
  '🍉': ['watermelon'],
  '🍈': ['melon'],
  '🍍': ['pineapple'],
  '🥭': ['mango'],
  '🍑': ['peach', 'peaches', 'nectarine', 'apricot'],
  '🍐': ['pear'],
  '🥝': ['kiwi', 'kiwifruit'],
  '🥥': ['coconut', 'coconut water', 'coconut flour'],

  // nuts + seeds
  '🥜': ['nut', 'peanut', 'almond', 'walnut'],
  '🌰': ['seed', 'chestnut', 'chia seed', 'flaxseed', 'hemp seed', 'sesame seed', 'sunflower seed', 'pumpkin seed'],

  // sweets
  '🍬': ['candy', 'candies', 'sugar'],
  '🍫': ['chocolate', 'baking chocolate', 'cocoa', 'brownie'],
  '🍪': ['cookie', 'biscuit'],
  '🍰': ['cake', 'dessert', 'flan'],
  '🥧': ['pie', 'egg custard'],
  '🍩': ['donut', 'doughnut'],
  '🧁': ['cupcake', 'muffin'],
  '🍮': ['pudding'],
  '🍯': ['honey', 'syrup'],

  // fats + oils
  '🫒': ['oil', 'olive oil', 'olive'],

  // snacks
  '🍿': ['popcorn'],
  '🥨': ['pretzel', 'cracker'],
  '🍟': ['chip', 'fries', 'french fries', 'potato chip'],

  // composed dishes
  '🍕': ['pizza'],
  '🍔': ['burger', 'hamburger', 'fast food'],
  '🥪': ['sandwich', 'toast', 'french toast'],
  '🌮': ['taco'],
  '🌯': ['burrito', 'wrap', 'kebab', 'gyro', 'shawarma', 'doner', 'falafel wrap', 'döner', 'dürüm', 'doner kebab'],
  '🍛': ['curry', 'curry powder', 'butter chicken', 'biriyani'],
  '🧆': ['falafel'],
  '🍣': ['sushi', 'sashimi', 'nigiri', 'maki'],
  '🍙': ['rice ball', 'onigiri'],
  '🍘': ['rice cracker', 'senbei'],
  '🍲': ['soup', 'stew', 'chicken noodle'],
  '🥗': ['salad', 'salad dressing'],
  '🥟': ['dumpling', 'ravioli', 'pierogi'],
  '🍳': ['egg dish', 'omelette', 'frittata', 'quiche', 'fried egg'],

  // beverages
  '☕': ['coffee'],
  '🍵': ['tea'],
  '💧': ['water'],
  '🧃': [
    'juice', 'orange juice', 'apple juice', 'grape juice', 'grapefruit juice', 'vegetable juice',
    'lemon juice', 'lime juice', 'cherry juice', 'fruit juice', 'carrot juice', 'blackberry juice',
    'blueberry juice', 'strawberry juice', 'tomato juice', 'cranberry juice',
  ],
  '🥤': ['soda', 'milkshake', 'beverage'],
  '🍺': ['beer'],
  '🍷': ['wine'],
  '🍸': ['cocktail'],
  '🥃': ['whiskey'],

  // baby and other
  '🍼': ['infant formula', 'babyfood'],
  '🧬': ['protein', 'protein powder', 'amino acid', 'supplement', 'rennin'],

  // condiments + others
  '🧂': ['salt'],
  '🥫': ['sauce', 'condiment', 'ketchup'],
  '🌿': ['spice', 'cinnamon', 'nutmeg', 'clove', 'cardamom', 'cumin', 'coriander', 'paprika', 'turmeric', 'ginger'],
};

/// For each entry in [_emojiToNouns], yield the canonical noun plus its
/// regular `+s` plural; for multi-word nouns, also yield the no-space
/// form and its `+s` plural. This way "egg" auto-matches "eggs",
/// "olive oil" auto-matches "olive oils" / "oliveoil" / "oliveoils".
Iterable<String> _variantsOf(String noun) sync* {
  yield noun;
  yield '${noun}s';
  if (noun.contains(' ')) {
    final flat = noun.replaceAll(' ', '');
    yield flat;
    yield '${flat}s';
  }
}

/// Reverse-lookup table built once at module init. Marked `final` rather
/// than `const` because [_variantsOf] uses `sync*` which isn't
/// const-eligible. Build cost is a single pass at first use.
final Map<String, String> _nounToEmoji = {
  for (final entry in _emojiToNouns.entries)
    for (final noun in entry.value)
      for (final variant in _variantsOf(noun)) variant: entry.key,
};
