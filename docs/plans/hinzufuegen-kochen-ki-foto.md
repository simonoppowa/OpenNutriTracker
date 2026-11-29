# Plan: Einfacher Hinzufügen-Screen, Kochen-Modus, KI-Foto → Rezept

Begleitdokument zur Umsetzung. Jede Phase ist ein eigener Branch / PR und wird hier abgehakt.
Stand: 2026-11-29.

## Ziel

1. **Hinzufügen-Screen vereinfachen:** Suchfeld, darunter Kacheln mit *Zuletzt* und *Favoriten*.
   Unten ein **Kochen**-Button, der ein neues Rezept startet. Sonst nur Barcode-Scan und KI-Foto.
2. **Basislebensmittel schnell finden:** Mehl, Eier, Milch, Tomaten … erscheinen sofort und oben,
   vor Markenprodukten.
3. **KI-Foto erstellt ein Rezept oder eine Mahlzeit,** statt nur Suchbegriffe zu liefern.

## Entscheidungen

| Datum | Entscheidung |
|---|---|
| 2026-11-29 | KI liefert **Zutaten + geschätzte Gramm**, nie Nährwerte. Nährwerte kommen weiter aus BLS / USDA / OFF. Geschätzte Mengen sind sichtbar markiert und werden vor dem Speichern bestätigt. |
| 2026-11-29 | Auf dem Hinzufügen-Screen bleiben nur **Barcode-Scan** und **KI-Foto**. Raus: Quellen-Chips (Zuletzt/Favoriten/Alle/Produkte/Lebensmittel), Schnell-Eintrag, „Eigene Mahlzeit +“, Beschreiben-Panel. |
| 2026-11-29 | Basislebensmittel: **eingebaute Offline-Liste (~200 Einträge aus BLS) + neues Ranking**, Referenzdaten vor OFF, ohne auf OFF zu warten. |
| 2026-11-29 | Daten der Basisliste aus der offiziellen BLS-4.0-Datei (blsdb.de), nicht aus dem Backend. Folge: keine Backend-IDs, Abgleich mit Backend-Treffern über den Namen. |
| 2026-11-29 | Neues Ranking nur auf dem Such-Screen (`referenceFirst`), die KI-Auflösung behält ihr bisheriges Ranking. Bei Markennamen (ein Suchwort, das in keinem Referenz-Lebensmittel vorkommt) gilt das alte Verhalten. |
| 2026-11-29 | Phase 2 baut auf Phase 1 auf (`feat/add-screen-tiles` von `feat/basic-food-search`), weil beide den Add-Screen ändern. |
| 2026-11-29 | Schnelles Tracking und Beschreiben bleiben erreichbar, im ⋯-Menü der AppBar. Die Liste „To log“ steht als Chip-Zeile unten statt oben (Simulatortest). |
| 2026-11-29 | Vorerst keine Standardportionen (1 Ei = x g) in der Basisliste: Der BLS liefert keine, und erfundene Gewichte wollten wir nicht einbauen. Das Format unterstützt sie schon. |

## Ist-Zustand (Ausgangspunkt)

- **Hinzufügen-Screen:** [`add_meal_screen.dart`](../../lib/features/add_meal/presentation/add_meal_screen.dart)
  (≈1150 Zeilen). Oben Suchfeld + `AddFoodMethodTiles` (Barcode, Foto, Beschreiben), dann fünf
  Quellen-Chips, darunter eine Liste. AppBar: „Schnell hinzufügen“ und „+“ für eigene Mahlzeit.
  Mehrfachauswahl läuft über die `LogTray` mit „Eintragen“-Button unten.
- **Suche „Alle“** wartet, bis **beide** Quellen geantwortet haben (OFF *und* Supabase-Backend),
  siehe `_productsPending(ps) || _foodPending(fs)` in `_buildResults`. OFF ist meist die langsamere,
  deshalb kommen auch BLS-Treffer spät.
- **Ranking:** `mergeAndRankMeals` in [`meal_relevance_ranker.dart`](../../lib/features/add_meal/util/meal_relevance_ranker.dart)
  sortiert eigene Einträge zuerst, danach OFF und Backend gemischt nach Textrelevanz. Für „Milch“
  gewinnen damit oft Markenprodukte.
- **BLS** ist im Backend nur für DE/AT/CH aktiv (`locale_units.dart`), Lizenz CC BY 4.0
  (Max Rubner-Institut, Namensnennung).
- **KI-Foto:** `BulkAddScreen` → `ReadMealPhotoUseCase` → [`model_meal_photo_interpreter.dart`](../../lib/features/add_meal/data/model_meal_photo_interpreter.dart).
  Der Prompt erlaubt nur **Stückzahlen**, `_countsOnly` verwirft jede Menge mit Einheit.
  Ergebnis sind Suchzeilen, die einzeln eingetragen werden, kein Rezept.
- **Schema:** ein einziges `mealItemsToolSchema` in [`meal_items_api.dart`](../../lib/features/add_meal/domain/meal_items_api.dart),
  `MealItemsApi.requestItems` kennt kein anderes Schema. Vier Anbieter hängen daran
  (Anthropic, OpenAI, OpenAI-kompatibel, Gemini).
- **Rezept-Builder:** `RecipeBuilderScreen`, Route `NavigationOptions.recipeBuilderRoute`,
  Argumente nur `RecipeBuilderArguments(existing:)`.

---

## Phase 0 – Vorbereitung

- [x] Branch je Phase von `main` (Fork hat kein `develop`): `feat/basic-food-search`,
      `feat/add-screen-tiles`, `feat/cook-mode`, `feat/ai-photo-recipe`.
- [x] Baseline: Flutter 3.44.6 lokal unter `~/development/flutter` (ohne `just`). Volle Testsuite: 3.623 grün, 1 rot (`plaintext_destination_guard_test`, nur auf macOS, weil dort die Netzwerkschnittstelle `lo0` existiert; unabhängig von diesen Änderungen).
- [ ] Messung vorher (offen, braucht Gerät/Simulator mit `.env` fürs Backend): Zeit bis zum ersten Treffer für „Mehl“, „Eier“, „Milch“, „Tomate“ und
      Position des ersten BLS-Eintrags (Debug-Log oder Stoppuhr). Werte hier eintragen:

| Suchbegriff | Erster Treffer nach | Position erster BLS-Treffer |
|---|---|---|
| Mehl | | |
| Eier | | |
| Milch | | |
| Tomate | | |

## Phase 1 – Basislebensmittel schnell finden

Unabhängig von den anderen Phasen, größter Nutzen pro Aufwand, daher zuerst.

### 1a Ergebnisse schrittweise anzeigen
- [x] In `_buildResults` (Quelle „Alle“) nicht mehr auf beide Quellen warten: Backend-Treffer
      sofort zeigen, OFF-Treffer **unten anhängen**, sobald sie da sind (keine Umsortierung oberhalb,
      damit nichts unter dem Finger springt).
- [x] Spinner nur noch als kleine Zeile „Weitere Produkte werden geladen …“ unter der Liste.

### 1b Ranking: Referenzdaten vor Markenprodukten
- [x] `mergeAndRankMeals(referenceFirst: true)`: Reihenfolge **eigene Einträge/Rezepte → Referenz
      (Basisliste +0,04, BLS +0,02 als Gleichstand-Brecher) → OFF**. Eigene Einträge bleiben oben,
      abweichend vom ersten Entwurf.
- [x] Ausnahme: enthält die Suche eine Marke oder einen Barcode-artigen String, OFF nicht nach
      hinten schieben. Umgesetzt als `referenceFoodsLead`: Jedes Suchwort muss in einem
      Referenz-Namen vorkommen (auch in Komposita, Plural erlaubt), sonst altes Verhalten.
- [x] Unit-Tests in `test/unit_test/reference_first_ranking_test.dart`: „Milch“ → BLS-Vollmilch
      vor OFF-Produkt; „Milka“ → OFF bleibt oben.

### 1c Eingebaute Basisliste (offline)
- [x] Skript `tool/generate_basic_foods.py` (nur Python-Standardbibliothek) liest die BLS-4.0-xlsx
      und schreibt `assets/data/basic_foods.json` (193 Einträge, Namen de/en, 23 Nährwerte pro 100 g).
      Auswahl und Suchbegriffe in `tool/basic_foods_selection.json`. Prüft Spalten-Einheiten und
      rechnet Vitamin B6 von µg in mg um.
- [x] Einträge als `MealEntity` mit `source: fdc`, `backendSource: 'bls'` und `code: 'bls:<BLS-Code>'`
      laden (`MealEntity.isBasicFood`). **Kein neuer `MealSourceEntity`-Wert**, damit Hive, Favoriten, Export und
      Dedup-Logik ohne Migration funktionieren. Backend-BLS-Treffer mit gleichem Namen werden
      ausgeblendet, die Basis-Variante bleibt.
- [x] `dataVersion`: wird beim Speichern über `MealDBO.fromMealEntity` automatisch gesetzt.
- [x] Suche in der Liste lokal ab dem **ersten** Zeichen (Präfix + Synonyme wie „Ei/Eier“,
      „Tomate/Tomaten“), Ergebnis sofort anzeigen.
- [x] Namensnennung: Info-Button jedes Basis-Lebensmittels zeigt „Bundeslebensmittelschlüssel (BLS)“
      mit Link auf blsdb.de, wie bei Backend-Treffern. Quelle, DOI und Lizenz stehen in der JSON.
- [x] Sprachen: Deutsch und Englisch (beide Namen aus dem BLS). Andere App-Sprachen bekommen die
      Liste nicht.

### Fertig, wenn
- „Mehl“, „Eier“, „Milch“, „Tomate“ zeigen sofort (< 100 ms, offline) einen BLS-Eintrag an Position 1.
- Messwerte aus Phase 0 sind erneut gemessen und hier eingetragen. **(offen)**
- Bestehende Tests `add_meal_screen_search_states_test.dart` und
  `add_meal_screen_provider_failure_test.dart` angepasst und grün. **(erledigt, plus drei neue
  Widget-Tests und Tests gegen die echte Liste: „Mehl“, „Eier“, „Milch“, „Tomaten“ … landen auf Platz 1)**

### Simulatortest 2026-11-29 (iPhone 17, iOS 27.2, Demodaten, ohne Backend-Zugang)
- [x] „mehl“ zeigt beim Tippen sofort Weizenmehl 405/550/1050, Roggenmehl, Vollkornmehle (BLS).
- [x] „Eier“ zeigt Hühnerei roh/gekocht/gebraten vor Eierteigwaren. **Gefundener Fehler, behoben:**
      Der Screen sortierte die Basis-Treffer nach reiner Namensähnlichkeit um, dadurch rutschte
      „Eierteigwaren“ vor „Hühnerei“. Basis-Treffer behalten jetzt die Reihenfolge der Basisliste.
- [x] Detailansicht: 100 g Hühnerei roh = 135 kcal (BLS), Tagessumme rechnet korrekt.
- **Fehler, schon vorher vorhanden (nicht durch Phase 1), inzwischen behoben (siehe unten):** Die Open-Food-Facts-Suche
  (search.openfoodfacts.org) liefert das Feld `nutriments` nicht mehr. `ProductsRepository`
  verwirft jeden Treffer ohne Nährwerte (`products_repository.dart:54`), deshalb bleibt die
  OFF-Textsuche komplett leer (Tab „Produkte“: „Keine Ergebnisse“, obwohl OFF 645 Treffer liefert).
- Beobachtung: Fällt eine Quelle aus, erscheint der Hinweis „One food source didn't respond“
  nachträglich über der Liste und verschiebt sie. Der Text ist außerdem nicht übersetzt.
- Build-Hinweis: Flutter 3.44.6 + Xcode 27.2 scheitert beim universellen Simulator-Build an
  `lipo -verify_arch arm64 x86_64`. Lokal gebaut mit `xcodebuild … ARCHS=arm64
  IPHONEOS_DEPLOYMENT_TARGET=15.5 FLUTTER_TARGET=lib/dev/main_dev.dart`.

### OFF-Suche ohne Nährwerte (behoben 2026-11-29)
- [x] Treffer ohne `nutriments` werden als „dünne“ Treffer behalten statt verworfen
      (`products_repository.dart`). Detailansicht und „+“ laden den vollständigen Datensatz über
      den v2-Produkt-Endpunkt nach (`fetchDetailedOffMeal`, gab es schon). Fehlen danach Energie
      oder Makros, trägt „+“ nichts ein und die Detailansicht sperrt „Hinzufügen“ (beides gab es
      schon). Treffer mit Nährwerten (Legacy-Fallback) werden weiter auf Plausibilität geprüft.
- [x] Marken-Präfix `xx:` aus Search-a-licious-Taxonomie-Einträgen entfernt
      („xx:Belbake, xx:Lidl“ → „Belbake, Lidl“).
- [x] Tests: `products_repository_thin_hits_test.dart` (echte Antwortform),
      `off_product_dto_test.dart` (Präfix).
- [x] Simulator: „Mehl“ im Tab „Produkte“ zeigt wieder OFF-Produkte; Weizenmehl 405 öffnet mit
      344 kcal und Bild; „Milka“ zeigt Markenprodukte; „+“ auf „Milka oreo“ lädt nach und legt
      „1 Portion · 112 kcal“ in die Liste.
- Verworfen: ein zweiter Aufruf pro Suche, um Nährwerte für alle Treffer zu holen
  (`api/v2/search?code=…`): OFF drosselt die Such-Endpunkte, der Aufruf kam mit 503 zurück.
- Offen (kosmetisch): Search-a-licious liefert auch keine Bilder mehr in der Trefferliste,
  viele Karten haben daher kein Vorschaubild, bis man sie öffnet.

## Phase 2 – Neuer Hinzufügen-Screen mit Kacheln

### Layout (umgesetzt)
```
┌──────────────────────────────┐
│ ← Frühstück               ⋯  │  ⋯ = Schnelles Tracking, Beschreiben
│ [🔍 Suchen        ▦ 📷] [🔍] │  ▦ = Barcode, 📷 = KI-Foto (nur wenn KI aktiv)
│ ( Kürzlich | Favoriten )     │  SegmentedButton, nur bei leerer Suche
│ ┌────┐ ┌────┐ ┌────┐         │
│ │ 🥚 ☆│ │ 🍞 ☆│ │ 🥛 ☆│      │  Kachel: Bild/Emoji, Name (2 Zeilen), Marke/Quelle,
│ │Ei  │ │Brot│ │Milch│        │  kcal · Standardmenge. Tap = in die Liste, lang = Detail
│ └────┘ └────┘ └────┘         │
│ …                            │
├──────────────────────────────┤
│ [Apple 100 g ✕] [Reis ✕]  🗑 │  Liste als Chip-Zeile, nur wenn sie Einträge hat
│ [🍳] [✓ 2 Einträge  175 kcal]│  ohne Liste: [🍳 Kochen] über die ganze Breite
└──────────────────────────────┘
```

- [x] `FoodTileGrid` und `FoodTile` in `lib/features/add_meal/presentation/widgets/food_tile_grid.dart`.
      Das Raster ist ein Sliver (`SliverGrid` mit `SliverGridDelegateWithMaxCrossAxisExtent`,
      124 px, mit großer Schrift breiter). Die Kachelhöhe wird aus der Textgröße berechnet, nicht aus
      einem festen Seitenverhältnis.
- [x] `FoodTile`: Bild (`localImagePath` / `thumbnailImageUrl`), sonst Emoji (`food_emoji_resolver.dart`)
      oder Symbol. Name `AutoSizeText`, 2 Zeilen. Darunter Marke oder Quelle (BLS, Open Food Facts,
      Rezept) und „kcal · Standardmenge“ wie beim bisherigen „+“. Tap = wie „+“, langes Drücken =
      Detailansicht. Kleiner Stern oben rechts (`FavouriteToggleButton(compact: true)`). Zähler-Badge
      und grüner Rand, wenn das Lebensmittel schon in der Liste ist. Spinner, während ein dünner
      OFF-Treffer nachgeladen wird.
- [x] Suchergebnisse ebenfalls als Kacheln.
- [x] Entfernt: Quellen-Chips (Alle/Produkte/Lebensmittel), `AddFoodMethodTiles`, `DescribeMealPanel`,
      AppBar-„+“ (eigene Mahlzeit). Schnelles Tracking und Beschreiben liegen jetzt im ⋯-Menü
      (offener Punkt entschieden, siehe unten). „Eigene Mahlzeit erstellen“ bleibt nur im
      Keine-Treffer-Zustand. Die Klassen `AddFoodMethodTiles` und `DescribeMealPanel` sind noch im
      Code, aber ungenutzt (Aufräumen in Phase 5, um Merge-Konflikte mit upstream klein zu halten).
- [x] Barcode- und Kamera-Icon im `MealSearchBar` (neuer Parameter `onPhotoPressed`).
- [x] Untere Leiste: `Kochen` immer; mit Einträgen schrumpft es aufs Symbol, daneben
      `LogTrayLogButton`, darüber die Liste als Chip-Zeile (`LogTrayChips`). Bei offener Tastatur
      schwebt nur der Speichern-Button darüber (#1520 wie bisher).
- [x] **Abweichung vom Entwurf:** Die Liste „To log“ stand oben über den Kacheln. Im Simulator hat
      der erste Tipp die Liste eingeblendet und alle Kacheln nach unten geschoben, der zweite Tipp an
      derselben Stelle traf dann die Kachel darunter. Deshalb jetzt die Chip-Zeile unten.
- [x] **Abweichung vom Entwurf:** Der ganze Inhalt (Suchfeld, Tabs/Überschrift, Kacheln) ist ein
      `CustomScrollView`. Mit Tabs fest über dem Raster blieb im Querformat nur ~48 px für die
      Kacheln (Überlauf). Das Suchfeld ist ab 480 px Höhe oben fixiert (`PinnedHeaderSliver`),
      darunter scrollt es mit.
- [x] Semantics-IDs: `add-meal-tab-recent`, `add-meal-tab-favourites`, `add-meal-cook-mode`,
      `add-meal-more`, `add-meal-quick-add`, `add-meal-describe`, `meal-search-photo`. Barcode behält
      `meal-search-barcode`, die Raster behalten `add-meal-recent-list`, `add-meal-favourites-list`,
      `add-meal-all-list` (statt eines neuen `add-meal-tiles`), damit bestehende Treiber passen.
- [x] Neue Strings in `intl_en.arb` (`addMealCookLabel`, `addMealTileDetailsHint`), Deutsch in
      `intl_de.arb`, dazu die bisher fehlenden deutschen Texte für Favoriten, Beschreiben und
      Mahlzeit fotografieren.
- [x] Overflow: Widget-Tests mit Textgröße 2,0 bei 640×360 und 360×780 sowie Querformat 780×360,
      jeweils mit Einträgen in der Liste.

### Tests
- [x] Angepasst: `add_meal_screen_methods_test.dart` (neu geschrieben: Suchfeld-Icons, Menü, Kochen,
      Tabs, Overflow), `add_meal_screen_recent_search_test.dart` (Sticky-Recent #576 entfällt: Tippen
      sucht immer überall), `favourites_tab_test.dart` (Tippen sucht überall, Leeren führt zurück zu
      Favoriten), `log_tray_test.dart`, `add_meal_screen_search_states_test.dart`,
      `add_meal_screen_provider_failure_test.dart`.
- [x] Neu: Kachel zeigt Standardmenge und Zähler; zweimal Tippen trifft dieselbe Kachel (Regression
      aus dem Simulator); Overflow bei großer Schrift und Querformat.
- Volle Suite: 3.638 grün, 1 rot (bekannter macOS-Test `plaintext_destination_guard_test`).

### Simulatortest 2026-11-29 (iPhone 17, Demodaten)
- [x] Leere Suche zeigt Kürzlich als Kacheln mit Fotos und kcal; Favoriten-Tab schaltet um.
- [x] Zweimal Tippen auf „Apple“: Zähler 2, Chips unten, „2 Einträge speichern · 104 kcal“ in einer Zeile.
- [x] „eier“: Hühnerei roh/gekocht/gebraten (BLS) zuerst, dann OFF-Produkte mit Marke.
- [x] ⋯-Menü mit Schnelles Tracking und Beschreiben.
- Beobachtung: Deutsche BLS-Namen bekommen kein Emoji (`resolveFoodEmoji` kennt nur englische
  Kopfwörter), die Kachel zeigt dann das Besteck-Symbol.
- Nicht geprüft: Querformat und große Schrift am Gerät (nur Widget-Tests), Android.

### Fertig, wenn
- Leere Suche zeigt Zuletzt-Kacheln, Umschalten auf Favoriten funktioniert. **(erledigt)**
- Kein Chip und kein Beschreiben-Panel mehr auf dem Screen. **(erledigt)**

## Phase 3 – Kochen-Modus (umgesetzt)

Ablauf: Hinzufügen → **Kochen** → Rezept-Builder („Speichern & eintragen“) → Detailansicht des
neuen Rezepts mit Mengenwahl → **Hinzufügen** trägt ins Tagebuch ein (bei leerer Liste direkt,
sonst landet es in der Liste „To log“ und wird mit ihr gespeichert).

- [x] `RecipeBuilderArguments(saveAndLog: true)`: Speichern-Button heißt „Speichern & eintragen“
      (`recipe-builder-save-and-log`), über dem Gewichtsfeld steht der Hinweis, das fertige Gericht
      zu wiegen. Der Builder gibt nach jedem Speichern das gespeicherte Rezept per `pop` zurück
      (`RecipeBuilderState.savedRecipe`, das vom Use Case tatsächlich gespeicherte Objekt).
- [x] **Abweichung vom Entwurf:** kein eigenes `logAfterSave` und kein neuer Portionsdialog. Der
      Add-Screen öffnet nach dem Speichern die vorhandene Detailansicht für `recipe.toMealEntity()`
      mit seiner Liste. Die hat Menge/Einheit, Portionen (wenn angegeben), 100 g und neu
      **„Ganzes Gericht“** (`quickServingOptionsFor(wholeRecipeLabel:)`, Chip
      `meal-detail-chip-whole-recipe`). Sie trägt bei leerer Liste direkt ein und kehrt zum
      Tagebuch zurück, sonst hängt sie an die Liste an. So gibt es nur einen Weg zum Eintragen.
- [x] `prefillIngredients` / `prefillName` noch nicht gebaut: Erst Phase 4 braucht sie, dort mit
      Tests.
- [x] Zutatensuche im Builder (`food_search_tab_view.dart`) neu: dieselbe Suche wie der
      Add-Screen (Kacheln, Kürzlich/Favoriten, Basisliste zuerst, alle Quellen zusammen). Die
      gemeinsamen Teile liegen in `lib/features/add_meal/presentation/widgets/food_search_slivers.dart`
      (`FoodHomeTabs`, `RecentFoodsSliver`, `FavouriteFoodsSliver`, `FoodSearchResultsSliver`),
      der Add-Screen nutzt sie ebenfalls. Semantics-Präfix `recipe-ingredient-…`.
- [x] **Gefundener Fehler, behoben:** Seit dem OFF-Fix (Phase 1) kamen dünne OFF-Treffer ohne
      Nährwerte in die Zutatensuche und wären mit 0 kcal ins Rezept gegangen. Die Suche lädt jetzt
      vor der Auswahl den vollständigen Datensatz nach. Fehlt danach die Energie, erscheint
      „Fehlt: Energie“ und nichts wird übernommen. Fehlende Makros blockieren nicht
      (Schnell-Einträge haben nur kcal).
- [x] Gesamtgewicht bleibt überschreibbar (gab es schon), Hinweis zum Wiegen ergänzt.
- [x] Deutsche Texte für „Zur Liste hinzufügen“ und die übrigen Listen-Meldungen ergänzt (waren
      englisch).

### Tests
- [x] Bloc: erfolgreiches Speichern liefert `savedRecipe` (das gespeicherte Objekt).
- [x] Builder-Screen: im Kochen-Modus „Speichern & eintragen“ + Wiege-Hinweis, Speichern gibt das
      Rezept zurück; sonst unverändert.
- [x] Add-Screen: Kochen öffnet den Builder mit `saveAndLog`; ein zurückgegebenes Rezept öffnet die
      Detailansicht mit Mahlzeit und Liste; Zurück ohne Speichern öffnet nichts.
- [x] `quick_serving_option_test.dart`: „Ganzes Gericht“ nur für Rezepte mit Gewicht und Label.
- [x] Neu `test/features/recipes/presentation/widgets/food_search_tab_view_test.dart`: Kürzlich als
      Kacheln, Basisliste vor Produkten, dünner OFF-Treffer wird vollständig übernommen, ohne
      Energie wird nichts übernommen.
- Volle Suite: 3.650 grün, 1 rot (bekannter macOS-Test).

### Simulatortest 2026-11-29
- [x] Hinzufügen → Kochen → Name „Ei“ → Zutat suchen „ei“ (BLS-Eier vorne, als Kacheln) →
      Hühnerei roh 120 g → „Speichern & eintragen“ → Detailansicht „Ei“ mit „Ganzes Gericht“
      (120 g, 162 kcal). Eingetragen habe ich nicht; das Testrezept „Ei“ liegt in den Demodaten.

### Fertig, wenn
- Hinzufügen → Kochen → Zutaten → Speichern trägt das Rezept in die gewählte Mahlzeit ein und es
  erscheint danach unter Zuletzt. **(Ablauf bis zur Detailansicht im Simulator geprüft; das
  Eintragen selbst ist der bestehende, getestete Weg der Detailansicht.)**

## Phase 4 – KI-Foto erstellt Rezept oder Mahlzeit (umgesetzt, ohne Gerätetest)

Ablauf: Hinzufügen → Kamera-Symbol im Suchfeld → (Hinweis, Kamera, Kodierung wie bisher im
Prüf-Screen) → Modell liest das Foto als Gericht → Zutaten werden Lebensmitteln zugeordnet →
- **Gericht:** Rezept-Builder öffnet sich vorbelegt (Name, Zutaten mit Gramm, jede Menge
  „Geschätzt“, Hinweis auf nicht gefundene Zutaten) → „Speichern & eintragen“ → Detailansicht mit
  „Ganzes Gericht“ → Hinzufügen (wie Phase 3).
- **Einzelnes Lebensmittel:** Detailansicht startet bei der geschätzten Menge (g, bei Getränken
  ml), darüber der Hinweis „Menge aus dem Foto geschätzt. Bitte prüfen.“
- **Nichts zugeordnet:** Snackbar „Zu dem Foto wurde kein Lebensmittel gefunden …“.

### Modell-Seite
- [x] `MealItemsApi.requestToolInput({content, system, tool})` neben `requestItems`; alle drei
      Clients (Anthropic, OpenAI, OpenAI-kompatibel für OpenRouter und eigene Server) rendern
      `MealTool` (Name, Beschreibung, Schema) in ihrem Format und geben die Tool-Eingabe roh
      zurück. `requestItems` baut darauf auf, Verhalten unverändert. `MealPhotoContent.prompt`
      ersetzt den fest verdrahteten Foto-Text.
- [x] `photoDishTool` / `photoDishToolSchema` in `lib/features/add_meal/domain/photo_dish.dart`:
      `{dishName, kind: single|dish, items: [{query, grams}]}`. **Keine Nährwertfelder.**
- [x] `ModelMealDishPhotoInterpreter` mit eigenem Prompt (generische Basis-Lebensmittel in der
      App-Sprache, Gramm wie serviert, Gewürze weglassen, nie Nährwerte).
- [x] Validierung in Dart (`photoDishFromJson`): unbekannte Felder ignoriert, `grams` 1–2000 je
      Zutat (sonst Zahl weg, Zutat bleibt), Summe > 3000 g → alle Schätzungen weg, max. 25
      Zutaten, leere `query` raus, `kind` fehlt → aus der Anzahl abgeleitet, alles verworfen →
      Exception statt „kein Essen“.
- [x] Datenschutz-Pfad unverändert: Aufnahme, Kodierung, Cache-Löschung und Fehlertexte bleiben
      im Prüf-Screen (`BulkAddScreenArguments(photoDish: true)`).
- [ ] Eigene Server: Die Foto-Probe prüft weiter nur das bisherige Schema. Ein Server, der das
      Dish-Tool nicht schafft, meldet beim ersten Foto „nicht unterstützt“ (wie bisher), und die
      Kamera wird für ihn zurückgezogen. Eigene Probe für das Dish-Tool: offen.

### App-Seite
- [x] `ReadMealPhotoUseCase.readDish` (gleiche Fehlerbehandlung, Ergebnis `MealDishPhotoRead`).
- [x] `ResolvePhotoDishUseCase`: Basisliste zuerst, sonst `ResolveParsedMealsUseCase`; nur
      Lebensmittel mit Energiewert werden genommen (dünne OFF-Treffer fallen raus).
- [x] **Abweichung vom Entwurf:** kein eigener Prüf-Screen mit Kandidatenwechsel. Der Rezept-Builder
      ist der Prüf-Screen (Name, Zutaten bearbeiten/entfernen/ergänzen, Gesamtgewicht), die
      Markierung „Geschätzt“ verschwindet pro Zutat beim Bearbeiten. Eine falsch zugeordnete Zutat
      wird entfernt und über die Suche neu hinzugefügt.
- [x] `kind: single` mit genau einer zugeordneten Zutat → Detailansicht mit geschätzter Menge
      (`MealDetailScreenArguments.estimatedGrams`), keine eigene Mahlzeit angelegt.
- [ ] Umschalter Gericht/Einzeln: nicht gebaut. Mehrere Zutaten werden immer zum Rezept, auch wenn
      das Modell „single“ sagt.
- [x] Semantics: `recipe-ingredient-estimated`, `recipe-builder-photo-hint`,
      `meal-detail-estimated-hint`.

### Dokumentation
- [x] `docs/ai-architecture.md`: Abschnitt „A photo read as a dish“, zwei neue Zeilen in den
      Guardrails, Code-Map ergänzt. Die Grundregel „kein Nährwert vom Modell“ bleibt.

### Tests
- [x] `photo_dish_test.dart`: korrekte Antwort, `calories`-Feld ohne Wirkung, absurde Gramm,
      Summenregel, leere/kaputte Zutaten, `kind` fehlt, leere Liste, Interpreter (Tool, Prompt,
      Sprache), Schema ohne Nährwertfelder, Zuordnung (Basisliste zuerst, ohne Energie nicht).
- [x] `meal_items_api_contract_test.dart`: je Anbieter landet das Dish-Tool mit Schema und
      Foto-Text im Body; ein Aufruf des falschen Tools wird abgelehnt.
- [x] `read_meal_photo_usecase_test.dart`, `bulk_add_bloc_test.dart`: `readDish` und der
      Gerichtsmodus im Bloc (fertig, leer, Fehler, ohne Resolver).
- [x] Widget-Tests: Hinzufügen-Screen (Gericht → Builder mit Vorbelegung, Einzeln → Detail mit
      Schätzung, nichts zugeordnet), Builder (Vorbelegung, Markierung verschwindet beim Bearbeiten),
      Detailansicht (Schätzung vor Portion, ml bei Getränken, bleibt nach dem Nachladen, imperial
      nicht).
- Volle Suite: 3.687 grün, 1 rot (bekannter macOS-Test).

### Nicht geprüft
- **Kein echter Modellaufruf und kein Gerätetest:** Der Simulator hat keine Kamera, und in der
  Demo ist kein KI-Schlüssel hinterlegt. Ob das Modell die Zutaten und Gramm sinnvoll schätzt
  („Spaghetti Bolognese“ → ~6 Zutaten, Apfel → BLS-Apfel), ist noch am Gerät mit eigenem
  Schlüssel zu prüfen.

### Fertig, wenn
- Foto von Spaghetti Bolognese ergibt einen Prüf-Screen mit ~6 Zutaten aus BLS, „Speichern &
  eintragen“ legt Rezept + Tagebucheintrag an. **(Ablauf in Widget-Tests abgedeckt, am Gerät offen)**
- Foto eines Apfels trägt direkt einen BLS-Apfel ein. **(Detailansicht mit geschätzter Menge;
  Bestätigung durch „Hinzufügen“ bleibt bewusst nötig)**

## Phase 5 – Abschluss (erledigt 2026-11-29)

Branch `chore/add-screen-wrap-up` (auf Phase 4).

- [x] CI-Schritte einzeln ausgeführt (`just` ist lokal nicht installiert): AGENTS.md-Größe
      (30.235 / 31.000 Byte), `check_l10n`, `build_runner` (keine Änderungen), `flutter analyze`
      (sauber), volle Suite (3.691 grün, 1 rot: bekannter macOS-Test
      `plaintext_destination_guard_test`), `test_dst` unter `TZ=Europe/Berlin` (grün).
      Format: 337 Dateien weichen mit der lokalen Dart-Version ab, mit und ohne diese Änderungen
      gleich viele. Das ist Format-Drift gegenüber der in der CI fixierten Version, nicht neu.
- [x] Simulator (iPhone 17): hell und dunkel, Bedienungshilfen-Schriftgröße
      (`accessibility-extra-large`), Querformat. Der neue Screen zeigt keinen Überlauf: zwei Spalten
      bei großer Schrift, die ganze Seite scrollt im Querformat.
      **Gefunden, nicht Teil dieser Arbeit:** Auf dem Startbildschirm laufen bei dieser Schriftgröße
      der Fasten-Chip (rechts, 49 px) und die Beschriftung der unteren Navigation (6 px) über.
- [ ] Android: nicht geprüft (kein Gerät/Emulator eingerichtet).
- [x] Screenshot `docs/screenshots/2_en-US.png` ersetzt (neuer Screen statt Chips), Alt-Text im
      README angepasst. Die übrigen fünf zeigen andere Screens.
- [x] README: Basisliste (offline, BLS 4.0, Namensnennung mit DOI und CC BY 4.0, eigene
      Bearbeitung benannt), Kacheln, Kochen, Schnell-Eintrag im ⋯-Menü, Foto-Knopf im Suchfeld,
      und **richtiggestellt:** das Versprechen „ein Foto wird nur gezählt, nie gewogen“ gilt nur
      noch für den Prüf-Screen; der Foto-Knopf im Suchfeld schätzt Gramm (markiert, bestätigt).
- [x] AGENTS.md: Beschreibung von `add_meal/` (Basisliste, Asset, Generator) und `recipes/`.
- [x] Aufgeräumt: `AddFoodMethodTiles` und `DescribeMealPanel` samt ihrem Test entfernt. Das
      Diktieren bleibt im Prüf-Screen (dort getestet), den „Beschreiben“ jetzt öffnet.
- [x] Emojis für deutsche BLS-Namen (`resolveFoodEmoji(languageCode: 'de')`), über alle 193
      Einträge der Basisliste geprüft.
- [x] iOS/Xcode 27: Podfile hebt alle Pods auf iOS 15.5 (eigener Commit). Team, Bundle-IDs und
      Scheme für das eigene iPhone sind lokale Änderungen und werden nicht committet.
- [ ] Messung aus Phase 0: weiter offen, weil das Backend lokal nicht erreichbar ist
      (`.env` mit Platzhaltern).

### Release-Notiz (Entwurf, Englisch wie `fastlane/metadata/android/en-US/changelogs/`)
```
- New add screen: Recent and Favourites as tiles, one search across all sources
- Basic foods (flour, eggs, milk …) from the German BLS show first, even offline
- Cook: build a recipe and log it in one go, with a whole-dish amount
- Meal photo: read as a dish, saved as a recipe with estimated amounts you confirm
- Recipe ingredients picked from the same search, basic foods first
- Fixed: Open Food Facts search showed no products
```
Bewusst nicht als `70.txt` angelegt: Versionsnummer und Build gehören zum Release-Vorgang.

---

## Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| `add_meal_screen.dart` ändert sich upstream häufig → Merge-Konflikte im Fork | Neue Teile in eigene Widgets auslagern, den Screen selbst nur verdrahten. |
| Upstream-Philosophie „nur Stückzahlen vom Foto“ | Neuer Pfad ist getrennt vom alten, Grundregel „kein Nährwert vom Modell“ bleibt. Falls ein Upstream-PR gewünscht ist, vorher als Issue/RFC vorschlagen. |
| BLS-Daten im App-Bundle | CC BY 4.0 erlaubt das mit Namensnennung; Acknowledgments prüfen. |
| Geschätzte Gramm sind ungenau | „geschätzt“-Chip, Bestätigung nötig, Gesamtgewicht editierbar. |
| Wegfall von Schnell-Eintrag/Beschreiben | Siehe offene Punkte. |

## Offene Punkte

- [x] Schnell-Eintrag (nur kcal) und Beschreiben (Text/Sprache): liegen im ⋯-Menü der AppBar
      (Phase 2). Beschreiben öffnet direkt den Prüf-Screen mit Texteingabe.
- [ ] Sollen Suchergebnisse wirklich Kacheln sein, oder bei vielen Treffern eine kompakte Liste?
      Umgesetzt als Kacheln; am eigenen Gerät beurteilen.
- [x] Emojis für deutsche BLS-Namen (Phase 5).

## Fortschritt

| Phase | Branch | Status | PR |
|---|---|---|---|
| 0 Vorbereitung | – | erledigt (Messung offen) | – |
| 1 Basislebensmittel | `feat/basic-food-search` | umgesetzt, im Simulator getestet, committet | |
| 2 Kachel-Screen | `feat/add-screen-tiles` (auf Phase 1) | umgesetzt, im Simulator getestet, committet | |
| 3 Kochen-Modus | `feat/cook-mode` (auf Phase 2) | umgesetzt, im Simulator getestet, committet | |
| 4 KI-Foto → Rezept | `feat/ai-photo-recipe` (auf Phase 3) | umgesetzt, Tests grün, auf dem iPhone installiert | |
| 5 Abschluss | `chore/add-screen-wrap-up` (auf Phase 4) | erledigt, Android und Phase-0-Messung offen | |
