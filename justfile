# Install dependencies
install:
  flutter pub get

# Build OpenNutriTracker
build:
  dart run build_runner build

# Format dart code (excludes lib/generated/ — gitignored gen-l10n output with its own style)
format *OPTIONS:
  dart format {{OPTIONS}} ./lib/core ./lib/features ./lib/l10n ./test

# Generate localizations from lib/l10n/*.arb into lib/generated/ (gitignored)
gen_l10n:
  flutter gen-l10n

# Generate, then fail on what the English fallback cannot absorb.
#
# Translations arrive through Weblate as pull requests, and a code PR adds a
# string to intl_en.arb only (CONTRIBUTING.md), so every other locale is
# incomplete for a while by design: `flutter gen-l10n` compiles the English
# text in for a missing key and lists it in l10n_untranslated.json. That file
# is reported here, never failed on — completeness is read on Weblate.
#
# What does fail:
#   - `flutter gen-l10n` itself: malformed JSON, a region or script file
#     without its base language (intl_pt_BR.arb without intl_pt.arb), a
#     locale code it cannot parse, an @@locale that contradicts the filename,
#     unparseable ICU syntax.
#   - an empty or whitespace-only translation ("key": "") in any ARB:
#     gen-l10n counts it as translated and generates a getter that returns
#     it — a blank label at runtime. Only top-level string values count; an
#     empty field inside an "@key" metadata block is not a translation.
check_l10n: gen_l10n
  #!/usr/bin/env bash
  set -euo pipefail
  if [ ! -f l10n_untranslated.json ]; then
    echo "l10n_untranslated.json not found — check untranslated-messages-file in l10n.yaml" >&2
    exit 1
  fi
  # The untranslated report is written first — to stdout and, on CI, to the
  # job summary — so it is there to read even when the blank-value check
  # below fails the run.
  report="$(python3 - <<'PY'
  import json
  d = json.load(open("l10n_untranslated.json"))
  if not d:
      print("All locales complete.")
  else:
      print("Untranslated keys per locale (English is shown until Weblate fills them):")
      for locale, keys in sorted(d.items()):
          print(f"  {locale}: {len(keys)}")
  PY
  )"
  echo "$report"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo '### Localization'; echo; echo '```'; echo "$report"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  python3 - <<'PY'
  import glob, json, sys
  blank = [
      f"  {path}: {key}"
      for path in sorted(glob.glob("lib/l10n/intl_*.arb"))
      for key, value in json.load(open(path, encoding="utf-8")).items()
      if not key.startswith("@") and isinstance(value, str) and not value.strip()
  ]
  if blank:
      print("Empty translations render as blank labels; remove the key so the string falls back to English:", file=sys.stderr)
      print("\n".join(blank), file=sys.stderr)
      sys.exit(1)
  PY

# Guard AGENTS.md against Codex's silent instruction-file truncation.
#
# Codex reads AGENTS.md on the PR review path and truncates instruction
# content at 32 KiB (32768 bytes) — keeping the head, dropping the tail, with
# no warning anywhere a human looks. Nothing else catches it: the review still
# runs, still posts findings, and simply never sees the rules past the cut.
# The budget is cumulative along the chain that applies to a path — the root
# file plus every scoped one above that path — so a nested file buys no
# headroom for the directory it sits in.
check_agents_md:
  #!/usr/bin/env bash
  set -euo pipefail
  limit=31000          # deliberate margin under 32768
  head_limit=12000     # Code Review Rules must sit well inside the head
  # The budget is cumulative along a path, not across the tree. Codex reads
  # the root file plus the scoped ones above the reviewed path, so a
  # `subdir/AGENTS.md` spends the same 32768 as the root one — but a sibling
  # `other/AGENTS.md` never applies to that same path and must not be charged
  # against it. Measuring only the root left this green while a real chain
  # was over; summing every tracked file would fail on a total no single
  # review ever reads. So: the worst root-to-leaf chain.
  #
  # Two pathspecs rather than a `*AGENTS.md` suffix glob, which would also
  # match a tracked `NOTAGENTS.md` that Codex never reads.
  agents=$(git ls-files 'AGENTS.md' '*/AGENTS.md')
  if [ -z "$agents" ]; then
    echo "No AGENTS.md is tracked; this guard has nothing to measure." >&2
    exit 1
  fi
  # `size<TAB>path` lines rather than an associative array. `declare -A` is
  # bash 4, and macOS still ships bash 3.2 as /bin/bash, where this recipe
  # would die at the declaration — the same trap that
  # .github/scripts/pod_install_with_targeted_fallback.sh already documents.
  sizes=$(while IFS= read -r f; do
    printf '%s\t%s\n' "$(wc -c < "$f")" "$f"
  done <<< "$agents")
  # For each file, the chain that reaches it: itself plus every AGENTS.md in
  # an ancestor directory. `${f%AGENTS.md}` is that file's directory prefix
  # ("" at the root), so an ancestor is one whose prefix this one starts with.
  worst=0
  worst_chain=""
  while IFS= read -r f; do
    dir="${f%AGENTS.md}"
    chain_size=0
    chain=""
    while IFS=$'\t' read -r gsize g; do
      gdir="${g%AGENTS.md}"
      if [ "${dir:0:${#gdir}}" = "$gdir" ]; then
        chain_size=$((chain_size + gsize))
        chain="${chain}  ${gsize} ${g}"$'\n'
      fi
    done <<< "$sizes"
    if [ "$chain_size" -gt "$worst" ]; then
      worst=$chain_size
      worst_chain=$chain
    fi
  done <<< "$agents"
  if [ "$worst" -gt "$limit" ]; then
    echo "An AGENTS.md chain totals ${worst} bytes, over the ${limit}-byte guard:" >&2
    printf '%s' "$worst_chain" >&2
    echo "Codex truncates at 32768 and says nothing. Trim a section or move" >&2
    echo "device/authoring prose out (e.g. to tools/adb/README.md)." >&2
    exit 1
  fi
  offset=$(grep -b -m1 '^## Code Review Rules$' AGENTS.md | cut -d: -f1) || true
  if [ -z "${offset:-}" ]; then
    echo "AGENTS.md has no '## Code Review Rules' heading — Codex review reads it." >&2
    exit 1
  fi
  if [ "$offset" -gt "$head_limit" ]; then
    echo "'## Code Review Rules' starts at byte ${offset}; keep it under ${head_limit}." >&2
    echo "Truncation drops the tail, so the review rules must stay near the top." >&2
    exit 1
  fi
  count=$(printf '%s\n' "$agents" | wc -l)
  echo "${count} AGENTS.md file(s), worst chain ${worst}/${limit} bytes; Code Review Rules at byte ${offset}."

# Run tests
test:
  flutter test

# The #1207, #1224 and #1286 DST tests pin dates around Europe/Berlin's
# transitions and skip, with a reason, in a zone that has none on those dates
# -- the UTC of `just test` on CI. Dart's DateTime only knows the process zone,
# so the zone has to come from TZ: rerun these files under it so the guards
# execute.
# The tracked-day range file needs a zone on either side of UTC too, and the
# skipped-midnight file one whose clocks go forward at midnight.
# The nutrient goals file (#1316) reads days stored as a UTC midnight, which
# only land on another date away from UTC: one zone on either side of it.
# Santiago's clocks change at midnight, for the day window (#1756).
test_dst:
  TZ=Europe/Berlin flutter test \
    test/unit_test/calendar_day_calc_test.dart \
    test/features/diary/diary_page_swipe_test.dart \
    test/unit_test/fasting_end_time_test.dart \
    test/features/profile/presentation/widgets/weight_trend_chart_test.dart \
    test/unit_test/period_balance_calc_test.dart \
    test/unit_test/time_zone_travel_day_keys_test.dart \
    test/unit_test/json_import_day_test.dart \
    test/unit_test/time_zone_travel_water_weight_test.dart \
    test/unit_test/custom_tracker_repository_test.dart \
    test/unit_test/custom_tracker_backup_test.dart \
    test/features/trends/trends_nutrient_card_test.dart \
    test/unit_test/get_nutrient_days_usecase_test.dart \
    test/features/settings/presentation/bloc/day_boundary_logical_day_goals_test.dart \
    test/unit_test/trends_calc_test.dart \
    test/unit_test/trends_overview_calc_test.dart \
    test/unit_test/trends_bloc_test.dart \
    test/unit_test/logical_day_window_test.dart \
    test/unit_test/demo_seeder_weight_log_test.dart \
    test/features/trends/trends_page_calendar_days_test.dart \
    test/features/trends/trends_streak_count_test.dart \
    test/features/diary/presentation/widgets/daily_nutrient_panel_week_days_test.dart \
    test/unit_test/day_boundary_calc_test.dart \
    test/unit_test/move_entry_to_another_day_test.dart
  TZ=Africa/Cairo flutter test \
    test/unit_test/skipped_midnight_day_label_test.dart \
    test/unit_test/json_meal_importer_test.dart \
    test/features/diary/presentation/widgets/daily_nutrient_panel_week_days_test.dart
  TZ=America/Los_Angeles flutter test \
    test/unit_test/json_import_day_test.dart \
    test/unit_test/time_zone_travel_water_weight_test.dart \
    test/unit_test/tracked_day_range_time_zone_test.dart \
    test/features/settings/presentation/bloc/settings_bloc_nutrient_goals_persist_test.dart
  TZ=Pacific/Auckland flutter test \
    test/unit_test/tracked_day_range_time_zone_test.dart \
    test/features/settings/presentation/bloc/settings_bloc_nutrient_goals_persist_test.dart
  TZ=America/Santiago flutter test \
    test/unit_test/logical_day_window_test.dart

# Check the scanner that the F-Droid build uses in place of mobile_scanner
# (packages/mobile_scanner_zxing), then that the F-Droid recipe still fits the
# app: a copy of the app gets the recipe's own source changes and has to
# compile. In a copy, so the checkout keeps its own dependencies. It does not
# build an APK. Needs `build` and `gen_l10n` first.
check_fdroid_scanner:
  #!/usr/bin/env bash
  set -euo pipefail
  recipe=$PWD/docs/fdroid/com.opennutritracker.ont.opennutritracker.yml
  # One list of the recipe's build, an entry per line.
  entries() {
    awk -v key="    $1:" '/^    [a-z]/ {on = $0 == key; next} on' "$recipe" |
      sed 's/^      - //'
  }
  fail() { echo "$1 See docs/fdroid/README.md." >&2; exit 1; }
  copy=$(mktemp -d)
  trap 'rm -rf "$copy"' EXIT
  cp -R .fvmrc lib packages pubspec.yaml pubspec.lock l10n.yaml analysis_options.yaml "$copy"
  (cd packages/mobile_scanner_zxing && flutter pub get && flutter analyze && flutter test)
  # fdroidserver stops when a path to remove is not there.
  entries rm | while read -r path; do
    [ -e "$path" ] || fail "The F-Droid recipe removes $path, which is gone."
    rm -rf "${copy:?}/$path"
  done
  cd "$copy"
  # Without the lines that check out Flutter and change its settings.
  entries prebuild | grep -v -e '^git -C' -e 'PUB_CACHE' -e 'flutter config' |
    sed 's|\$\$flutter\$\$/bin/||' > prebuild.sh
  bash -euxo pipefail prebuild.sh
  flutter analyze lib
  # A `sed` that finds nothing to change does not fail, so look at the result.
  python3 - <<'PY'
  import glob, json, os, re, sys
  from urllib.parse import unquote, urlparse
  proprietary = re.compile(
      r"com\.google\.(mlkit|firebase|android\.(gms|play))|com\.android\.billingclient")
  bad = []
  for package in json.load(open(".dart_tool/package_config.json"))["packages"]:
      root = os.path.join(".dart_tool", unquote(urlparse(package["rootUri"]).path))
      for path in glob.glob(glob.escape(root) + "/android/*.gradle*"):
          if proprietary.search(open(path, encoding="utf-8").read()):
              bad.append(package["name"])
  if bad:
      sys.exit("The F-Droid recipe leaves in plugins with proprietary libraries: "
               + ", ".join(bad) + ". See docs/fdroid/README.md.")
  PY
  entries build | grep '^echo ' > env.sh
  bash -eu env.sh
  for key in $(sed -n "s/.*varName: '\(.*\)'.*/\1/p" lib/core/utils/env.dart); do
    grep -q "^$key=" .env || fail "The F-Droid recipe writes no $key to .env."
  done
  ndk=$(sed -n 's/^    ndk: //p' "$recipe")
  sdk=$(sed -n 's|.*"flutterRoot": "file://\(.*\)".*|\1|p' .dart_tool/package_config.json)
  grep -q "ndkVersion: String = \"$ndk\"" \
    "$sdk/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt" ||
    fail "The F-Droid recipe names NDK $ndk, but Flutter builds with another."
  echo "The F-Droid recipe fits the app."

# Run CI checks
ci: check_agents_md install (format "--set-exit-if-changed") check_l10n build && test test_dst check_fdroid_scanner
  flutter analyze

create_emulator:
  fvm flutter emulators --create --name flutter_emulator

start_emulator:
  fvm flutter emulators --launch flutter_emulator

dev:
  fvm flutter run --flavor develop

# Run with the active profile wiped and reseeded with demo data (skips onboarding)
dev_seed:
  fvm flutter run --flavor develop -t lib/dev/main_dev.dart