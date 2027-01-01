import 'package:opennutritracker/core/utils/supported_language.dart';
import 'package:opennutritracker/features/add_meal/util/query_script.dart';

/// Constants for the Supabase multi-source food backend.
///
/// The app reads exactly two relations from the backend schema
/// (opennutritracker-backend/sql/schema.sql):
///  * [foodSummaryTable] — materialized view with one flat row per food:
///    identity (source, source_code), display names, brand + barcode,
///    default serving, image URLs, tags and the 24 canonical per-100g
///    nutrient columns (mirroring MealNutrimentsDBO).
///  * [foodTranslationTable] — per-locale food names, used both to search
///    and to label foods in non-English locales.
class SPConst {
  static const maxNumberOfItems = 20;

  // Relations
  static const foodSummaryTable = 'food_summary';
  static const foodTranslationTable = 'food_translation';

  // food_summary columns
  static const foodId = 'food_id';
  static const foodSource = 'source';
  static const foodSourceCode = 'source_code';
  static const foodName = 'name';
  static const foodShortTitle = 'short_title';
  static const foodBrands = 'brands';
  static const foodBarcode = 'barcode';
  static const foodCategory = 'category';
  static const servingQuantity = 'serving_quantity';
  static const servingUnit = 'serving_unit';
  static const servingSize = 'serving_size';
  static const servingGramWeight = 'serving_gram_weight';
  static const thumbnailUrl = 'thumbnail_url';
  static const mainImageUrl = 'main_image_url';
  static const tags = 'tags';

  /// Whether the backend holds a deliverable portion for the food —
  /// `food_has_deliverable_portion(food_id)`, the predicate the search
  /// RPCs already order by, sent as a column so the app's cut of the
  /// hundred rows to twenty can read it (#1190; the backend's
  /// `2026-09-13_food_summary_has_portion` migration). Absent from a
  /// backend that predates that migration, and the DTO reads absence as
  /// null: unknown, not false.
  static const foodHasPortion = 'has_portion';

  // food_translation columns
  static const translationFoodId = 'food_id';
  static const translationLocale = 'locale';
  static const translationDescription = 'description';
  static const translationSource = 'source';

  /// [foodHasPortion] on a `search_food_translation` row, for the same
  /// reader: the translation cut. Absent before that migration, read as
  /// null.
  static const translationHasPortion = 'has_portion';

  /// food_translation.source value for unreviewed machine translations
  /// (DeepL/LLM). The app shows a small disclosure hint for these; the
  /// other values (native, community, verified) involve a human and don't.
  static const translationSourceMachine = 'machine';

  // Postgres functions the app searches through, rather than filtering the
  // relations above over the URL.
  //
  // PostgREST issues a table query as a GET, so a search term travels in the
  // query string and the Supabase API gateway log keeps it beside the
  // caller's IP address, city, postal code, ISP and TLS fingerprint. An RPC
  // is a POST with a JSON body, and the gateway log records no body. #882.
  //
  // The text-search configs these used to be called with — 'english' for
  // food_summary.name, 'simple' for the many-language food_translation —
  // now live inside the functions, next to the indexes that have to agree
  // with them. See sql/schema.sql section 6b in the backend repo.
  static const searchFoodSummaryFn = 'search_food_summary';
  static const searchFoodTranslationFn = 'search_food_translation';
  static const foodSummaryByIdsFn = 'food_summary_by_ids';

  /// [searchFoodTranslationFn] over a list of locales, one row per food.
  /// Absent from a backend without its
  /// `2026-12-24_search_translation_substring_multi` migration, which
  /// answers [functionNotFoundCode].
  static const searchFoodTranslationMultiFn = 'search_food_translation_multi';

  /// PostgREST's error code for an RPC the database does not have.
  static const functionNotFoundCode = 'PGRST202';

  /// A food's default portion label in the reader's language, and only
  /// where a human has verified the translation. The `verified` filter is
  /// server-side, so this app cannot show machine output by forgetting to
  /// ask for it. #864.
  static const portionLabelsByFoodIdsFn = 'portion_labels_by_food_ids';

  /// Every usable portion a food has, so the unit dropdown can offer a
  /// choice rather than the one `food_summary` picked. #864.
  static const portionsByFoodIdsFn = 'portions_by_food_ids';

  /// food_source.code prefix shared by the USDA FDC sources
  /// (fdc_foundation, fdc_sr_legacy, fdc_survey). Only these foods have a
  /// public detail page to link to.
  static const fdcSourcePrefix = 'fdc';

  /// food_source.code of the Bundeslebensmittelschlüssel.
  static const blsSourceCode = 'bls';

  /// BLS food-group letters (first character of the BLS code) that denote
  /// beverages: N = alkoholfreie Getränke, P = alkoholische Getränke.
  /// Used to default drinks to millilitre entry in the app.
  static const blsBeverageGroups = {'N', 'P'};

  /// Human-readable names of the backend food sources, keyed by
  /// food_source.code. Proper nouns — shown as-is in every app language.
  static const foodSourceDisplayNames = <String, String>{
    'fdc_foundation': 'FoodData Central (Foundation Foods)',
    'fdc_sr_legacy': 'FoodData Central (SR Legacy)',
    'fdc_survey': 'FoodData Central (FNDDS Survey)',
    'fdc_branded': 'FoodData Central (Branded Foods)',
    'bls': 'Bundeslebensmittelschlüssel (BLS)',
    'indb': 'Indian Nutrient Databank (INDB)',
    'tbca': 'Tabela Brasileira de Composição de Alimentos (TBCA)',
    'ciqual': 'Table de composition nutritionnelle Ciqual (ANSES)',
    'fineli': 'Fineli – Finnish Food Composition Database (THL)',
    'frida': 'Danish Food Composition Database (DTU)',
    'mvt': 'Matvaretabellen (Mattilsynet)',
    'slv': 'Livsmedelsdatabasen (Livsmedelsverket)',
    'tfda': 'Taiwan Food Nutrient Composition Dataset (TFDA)',
    'taco': 'Tabela Brasileira de Composição de Alimentos (TACO)',
  };

  /// Compact source labels for chips on list items, where the full
  /// [foodSourceDisplayNames] would not fit.
  static const foodSourceShortNames = <String, String>{
    'fdc_foundation': 'FDC Foundation',
    'fdc_sr_legacy': 'FDC SR Legacy',
    'fdc_survey': 'FDC Survey',
    'fdc_branded': 'FDC Branded',
    'bls': 'BLS',
    'indb': 'INDB',
    'tbca': 'TBCA',
    'ciqual': 'CIQUAL',
    'fineli': 'Fineli',
    'frida': 'DTU FCDB',
    'mvt': 'Matvaretabellen',
    'slv': 'Livsmedelsverket',
    'tfda': 'TFDA',
    'taco': 'TACO',
  };

  /// Sources offered in Settings → Food databases. INDB and TBCA exist in
  /// the schema but carry no data yet, so they are not selectable until
  /// their imports land — add them here once they do. The same holds for
  /// CIQUAL, Fineli, the Danish FCDB, Matvaretabellen and Livsmedelsverket,
  /// whose importers
  /// live in the backend repo (OpenNutriTracker-Backend) and whose rows
  /// reach the hosted database only when the maintainer runs them.
  static const settingsSelectableFoodSources = [
    'fdc_foundation',
    'fdc_sr_legacy',
    'fdc_survey',
    'fdc_branded',
    'bls',
  ];

  /// Public website per backend source: the "learn more" link in Settings →
  /// Food databases and the info-button fallback for foods without a
  /// per-item detail page (only FDC foods have one).
  static const foodSourceWebsites = <String, String>{
    'fdc_foundation': 'https://fdc.nal.usda.gov',
    'fdc_sr_legacy': 'https://fdc.nal.usda.gov',
    'fdc_survey': 'https://fdc.nal.usda.gov',
    'fdc_branded': 'https://fdc.nal.usda.gov',
    'bls': 'https://www.blsdb.de',
    'indb': 'https://www.anuvaad.org.in',
    'tbca': 'https://www.tbca.net.br',
    'ciqual': 'https://ciqual.anses.fr',
    'fineli': 'https://fineli.fi',
    'frida': 'https://fcdb.fooddata.dk',
    'mvt': 'https://www.matvaretabellen.no',
    'slv': 'https://soknaringsinnehall.livsmedelsverket.se',
    'tfda': 'https://data.gov.tw/dataset/8543',
    'taco': 'https://www.nepa.unicamp.br/publicacoes/tabela-taco-pdf/',
  };

  /// Sources the app can name but leaves out of the list a search sends
  /// while any selectable database is off. Without this, an entry in
  /// [foodSourceDisplayNames] would add the source to those searches. A
  /// search without a list still gets every source the backend holds. Remove
  /// a code when it joins [settingsSelectableFoodSources].
  static const foodSourcesNotRequested = {'tfda', 'taco'};

  /// Statements a source's licence asks to be shown with its foods, keyed by
  /// food_source.code. Legal text: shown as-is in every app language.
  ///
  /// TFDA: "Exhibit - Attribution" of the Open Government Data License 1.0
  /// (https://data.gov.tw/license, section 3.2). The year and the version
  /// date are those of the imported release, so keep them equal to
  /// food_source.license_note in the backend.
  ///
  /// TACO may be reproduced provided the source is cited (pages ii and iii of
  /// the printed table). Same citation as food_source.license_note in the
  /// backend.
  static const foodSourceAttributions = <String, String>{
    'tfda':
        'Taiwan Food and Drug Administration, Ministry of Health and Welfare '
        '(衛生福利部食品藥物管理署) 2026 食品營養成分資料集 '
        '(food nutrient composition dataset), data.gov.tw no. 8543, '
        'version of 2026-10-05. The Open Data is made available to the '
        'public under the Open Government Data License, User can make use of '
        'it when complying to the condition and obligation of its terms. '
        'Open Government Data License: https://data.gov.tw/license',
    'taco':
        'Tabela Brasileira de Composição de Alimentos – TACO. 4ª edição '
        'revisada e ampliada. Campinas: NEPA/UNICAMP, 2011.',
  };

  /// The food_translation locales a term in [script] can be written in.
  ///
  /// Not derived from [translationLocaleOf]: that says which language the
  /// app's reader gets, and returns null for one without rows because each
  /// costs a request. These travel in one request together, where a locale
  /// without rows adds none, so Russian, Spanish and Hungarian are listed
  /// ahead of their rows.
  static List<String> translationLocalesOf(QueryScript script) =>
      switch (script) {
        QueryScript.han => const ['zh'],
        QueryScript.cyrillic => const ['uk', 'ru'],
        QueryScript.latin => const [
          'de',
          'pl',
          'cs',
          'it',
          'sk',
          'tr',
          'es',
          'hu',
        ],
        QueryScript.other => const [],
      };

  /// BCP 47 locale used in food_translation for [language], or null when
  /// the base (English) food_summary.name applies directly.
  static String? translationLocaleOf(SupportedLanguage language) {
    switch (language) {
      case SupportedLanguage.en:
        return null;
      case SupportedLanguage.de:
        return 'de';
      case SupportedLanguage.pl:
        return 'pl';
      case SupportedLanguage.zh:
        return 'zh';
      case SupportedLanguage.cs:
        return 'cs';
      case SupportedLanguage.it:
        return 'it';
      case SupportedLanguage.sk:
        return 'sk';
      case SupportedLanguage.tr:
        return 'tr';
      case SupportedLanguage.uk:
        return 'uk';
      case SupportedLanguage.hu:
      case SupportedLanguage.es:
      case SupportedLanguage.ru:
      case SupportedLanguage.fr:
        // food_translation has no Hungarian or Spanish rows yet, and
        // Russian and French were added (#1326) without rows known to
        // exist. Returning the code would cost every search in these
        // languages a guaranteed-empty translation RPC before the English
        // one, plus an empty portion-label request, for no result. Flip to
        // the language code once the backend carries the rows.
        return null;
    }
  }
}
