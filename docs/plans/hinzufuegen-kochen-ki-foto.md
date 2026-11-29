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

### Layout
```
┌──────────────────────────────┐
│ ← Frühstück                  │
│ [🔍 Lebensmittel suchen  ▦ 📷]│  ▦ = Barcode, 📷 = KI-Foto (nur wenn KI aktiv)
│ ( Zuletzt | Favoriten )      │  SegmentedButton, nur bei leerer Suche
│ ┌────┐ ┌────┐ ┌────┐         │
│ │ 🥚 │ │ 🍞 │ │ 🥛 │         │  Kachel: Foto/Emoji, Name (2 Zeilen),
│ │Ei  │ │Brot│ │Milch│        │  kcal der Standardportion, Tap = in die Liste
│ └────┘ └────┘ └────┘         │
│ …                            │
├──────────────────────────────┤
│ [🍳 Kochen]   [3 eintragen]  │  „eintragen“ nur, wenn die LogTray Einträge hat
└──────────────────────────────┘
```

- [ ] Neues Widget `FoodTileGrid` (`lib/features/add_meal/presentation/widgets/food_tile_grid.dart`):
      `GridView.builder` mit `SliverGridDelegateWithMaxCrossAxisExtent` (≈120 px), damit Telefon,
      Querformat und Tablet ohne Sonderfälle passen.
- [ ] Neues Widget `FoodTile`: Bild (`localImagePath` / `thumbnailImageUrl`), sonst Emoji aus
      `food_emoji_resolver.dart`. Name `maxLines: 2`, Ellipsis. Tap = wie heutiges „+“ (LogTray),
      Long-Press = Meal-Detail. Favoriten-Stern klein in der Ecke.
- [ ] Suchergebnisse ebenfalls als Kacheln, damit der Screen eine einzige Darstellung hat.
- [ ] Entfernen: `_buildSourceChips`, `AddFoodMethodTiles`, `DescribeMealPanel`, AppBar-Aktionen
      Schnell-Eintrag und „+“. Code von `QuickAddBottomSheet` und Beschreiben bleibt erhalten
      (wird ggf. später in ein ⋮-Menü gelegt, siehe offene Punkte).
- [ ] Barcode- und Kamera-Icon als `suffixIcon` im `MealSearchBar`.
- [ ] Untere Leiste: `Kochen` (`FilledButton.tonalIcon`) immer, `LogTrayLogButton` daneben, wenn die
      Liste Einträge hat. Verhalten über der Tastatur wie heute (#1520) beibehalten.
- [ ] Semantics-IDs: `add-meal-tab-recent`, `add-meal-tab-favourites`, `add-meal-tiles` (Parent
      des Grids), `add-meal-cook-mode`, `add-meal-barcode`, `add-meal-ai-photo`.
- [ ] Neue Strings nur in `lib/l10n/intl_en.arb` (+ `just gen_l10n`). Da der Fork keine
      Weblate-PRs bekommt: deutsche Texte für den Eigengebrauch separat in `intl_de.arb` committen.
- [ ] Overflow-Regeln aus AGENTS.md beachten: lange deutsche Namen, große Systemschrift, Querformat.

### Tests
- [ ] Bestehende Widget-Tests anpassen: `add_meal_screen_methods_test.dart`,
      `add_meal_screen_recent_search_test.dart`, `favourites_tab_test.dart`, `log_tray_test.dart`.
- [ ] Neuer Widget-Test: Kachel-Tap legt Eintrag in die LogTray, „eintragen“ erscheint.
- [ ] Neuer Widget-Test: Text-Skalierung 2.0 und 640×360 ohne Overflow.

### Fertig, wenn
- Leere Suche zeigt Zuletzt-Kacheln, Umschalten auf Favoriten funktioniert.
- Kein Chip und kein Beschreiben-Panel mehr auf dem Screen.

## Phase 3 – Kochen-Modus

- [ ] `RecipeBuilderArguments` erweitern: `prefillIngredients`, `prefillName`,
      `logAfterSave: ({IntakeTypeEntity type, DateTime day})?`.
- [ ] „Kochen“ öffnet den Builder mit `logAfterSave` für die aktuelle Mahlzeit. Nach dem Speichern:
      Portionsdialog (ganzes Rezept / Portionen / Gramm) → Eintrag ins Tagebuch → zurück zum
      Tagebuch.
- [ ] Zutatensuche im Builder (`food_search_tab_view.dart`) nutzt dieselbe Suche und Basisliste
      aus Phase 1 und dieselben Kacheln aus Phase 2 (Zuletzt/Favoriten als Schnellauswahl).
- [ ] Gesamtgewicht nach dem Kochen bleibt überschreibbar (gibt es schon), Hinweistext „nach dem
      Kochen wiegen“ ergänzen.
- [ ] Semantics: `recipe-builder-save-and-log`.
- [ ] Tests: Bloc-Test für Speichern + Eintragen, Widget-Test Kochen-Button → Builder.

### Fertig, wenn
- Hinzufügen → Kochen → 3 Zutaten → Speichern trägt das Rezept in die gewählte Mahlzeit ein und es
  erscheint danach unter Zuletzt.

## Phase 4 – KI-Foto erstellt Rezept oder Mahlzeit

Hängt von Phase 3 ab (Speichern + Eintragen).

### Modell-Seite
- [ ] Neues Schema `photoDishToolSchema` neben `mealItemsToolSchema`:
      `{ dishName, kind: "single" | "dish", items: [{ query, grams, portion? }] }`.
      **Keine Nährwertfelder.** `grams` ist ausdrücklich eine Schätzung.
- [ ] `MealItemsApi.requestItems` um Tool-Name/Schema-Parameter erweitern und in allen vier
      Anbietern durchreichen (Anthropic, OpenAI, OpenAI-kompatibel, Gemini). Standard bleibt das
      alte Schema, damit Text-Eingabe und Probe unverändert laufen.
- [ ] Neuer Interpreter `ModelMealDishPhotoInterpreter` mit eigenem Prompt (Entwurf):
      > Identify the dish in the photo. If it is a single food (an apple, a glass of milk),
      > set kind "single". Otherwise set kind "dish" and list each visible or typical ingredient
      > as a basic food in the user's language, with your best estimate of its weight in grams as
      > served. Prefer generic names ("Weizenmehl", "Ei", "Tomate") over brands. Never return
      > nutrition values.
- [ ] Validierung in Dart (nicht dem Anbieter vertrauen): unbekannte Felder verwerfen, `grams`
      1–2000 je Zutat, Summe ≤ 3000 g, max. 25 Zutaten, leere `query` raus.
- [ ] Datenschutz-Pfad unverändert: Encoding, Cache-Löschung, keine Speicherung des Fotos.
- [ ] Eigene Server: Foto-Probe um einen Lauf mit dem neuen Schema ergänzen; schlägt er fehl,
      bleibt das Kamera-Icon für diesen Server aus.

### App-Seite
- [ ] Zutaten über `ResolveParsedMealsUseCase` (forResolution) auflösen, Basisliste aus Phase 1 als
      erste Wahl.
- [ ] Prüf-Screen auf Basis von `BulkAddScreen`: Name (vorbelegt mit `dishName`), Zutatenzeilen mit
      Kandidatenwechsel, Gramm, Überspringen. Jede KI-Menge trägt einen Chip „geschätzt“, bis sie
      angefasst oder bestätigt wurde.
- [ ] `kind: dish` → **Rezept** speichern (Zutaten, Gesamtgewicht = Summe, `servingsCount: 1`) und
      über den Kochen-Pfad aus Phase 3 eintragen.
- [ ] `kind: single` → bestes Datenbank-Lebensmittel mit geschätzter Menge direkt eintragen (keine
      eigene Mahlzeit anlegen, sonst entstehen Dubletten von BLS-Einträgen). Option „als Favorit
      merken“.
- [ ] Umschalter im Prüf-Screen, falls die KI falsch klassifiziert hat.
- [ ] Semantics: `ai-photo-review-save`, `ai-photo-review-kind`.

### Dokumentation
- [ ] `docs/ai-architecture.md`: Abschnitt „A photo, end to end“ und die Zählregel für den neuen
      Pfad anpassen (geschätzte Gramm erlaubt, sichtbar markiert, Bestätigung nötig). Die Grundregel
      „kein Nährwert vom Modell“ bleibt.
- [ ] Code-Map in derselben Datei ergänzen.

### Tests
- [ ] Interpreter-Unit-Tests mit Fixture-Antworten: korrekte Antwort, Antwort mit `calories`-Feld
      (wird verworfen), absurde Gramm, leere Zutaten, `kind` fehlt.
- [ ] Je Anbieter ein Request-Test, dass das neue Schema im Body landet.
- [ ] Bloc-Test: Foto → Rezept gespeichert → Eintrag vorhanden.

### Fertig, wenn
- Foto von Spaghetti Bolognese ergibt einen Prüf-Screen mit ~6 Zutaten aus BLS, „Speichern &
  eintragen“ legt Rezept + Tagebucheintrag an.
- Foto eines Apfels trägt direkt einen BLS-Apfel ein.

## Phase 5 – Abschluss

- [ ] `just ci` grün.
- [ ] Manuell auf iOS-Simulator und Android-Gerät: alle „Fertig, wenn“-Punkte durchklicken,
      Hell/Dunkel, Querformat, große Schrift.
- [ ] Screenshots in `docs/screenshots` aktualisieren, falls sie den alten Screen zeigen.
- [ ] AGENTS.md prüfen (Beschreibung `add_meal/`, ggf. neue Assets).
- [ ] Release-Notiz.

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

- [ ] Schnell-Eintrag (nur kcal) und Beschreiben (Text/Sprache) sind danach auf dem Screen nicht
      mehr erreichbar. Ganz weglassen oder in ein ⋮-Menü in der AppBar?
- [ ] Sollen Suchergebnisse wirklich Kacheln sein, oder bei vielen Treffern eine kompakte Liste?
      Nach Phase 2 am Gerät entscheiden.

## Fortschritt

| Phase | Branch | Status | PR |
|---|---|---|---|
| 0 Vorbereitung | – | erledigt (Messung offen) | – |
| 1 Basislebensmittel | `feat/basic-food-search` | umgesetzt, im Simulator getestet | |
| 2 Kachel-Screen | `feat/add-screen-tiles` | offen | |
| 3 Kochen-Modus | `feat/cook-mode` | offen | |
| 4 KI-Foto → Rezept | `feat/ai-photo-recipe` | offen | |
| 5 Abschluss | – | offen | |
