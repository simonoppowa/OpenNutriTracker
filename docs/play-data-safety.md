# Play Data safety: what is declared, and what the app does

The Data safety form is answered in the Play Console and uploaded by nobody —
both Play lanes set `skip_upload_metadata`, so nothing in this repo can change
it. This file is the record of what the answers *should* be, so the next person
to open the form is not re-deriving it from the code.

**Read this with [RELEASING.md](RELEASING.md)'s "Check the Play data-safety
declaration still matches what the app does" step.** That step is the one whose
failure mode is the app being pulled rather than a bad release.

## What is live today

Read off the public listing on 2026-09-08
(`play.google.com/store/apps/datasafety?id=com.opennutritracker.ont.opennutritracker`):

| | |
|---|---|
| **Shared** | App activity → In-app search history |
| **Collected** | App info and performance → Crash logs, Diagnostics<br>Location → Approximate location |
| **Security** | Data is encrypted in transit · Data can't be deleted |

## The three things that are wrong

### 1. In-app search history is shared but not collected

This is the one a reviewer can spot without reading any code, because the
framework has no such state: sharing is defined as transferring data you
collected, so a type that is shared and not collected is a contradiction on the
face of the form. Tracked as
[#1094](https://github.com/simonoppowa/OpenNutriTracker/issues/1094).

The search term is transmitted — to Open Food Facts, an independent third
party, and to the Supabase food backend.

> **Set:** App activity → In-app search history → Collected = **Yes**,
> Required, Purpose = App functionality. Keep Shared = Yes. Do **not** mark it
> *Processed ephemerally* — Open Food Facts' retention is not this project's to
> warrant, and the privacy policy already says so.

The destinations below were re-checked against `main` on 2026-11-03 (2.6.0):
the app still sends user data only to Open Food Facts, the Supabase food
backend, the AI provider the user configured, and Sentry. The two other hosts
in `lib/` carry none: `fdc.nal.usda.gov` is a source link the user opens, and
`images.unsplash.com` serves the demo's stock photos.

### 2. Photos are not declared, and the app sends them to a third party

Verified in the shipped code, not inferred: the AI meal-photo path
base64-encodes the photo and POSTs it to whichever provider the user
configured.

- `lib/features/add_meal/data/model_meal_photo_interpreter.dart:63` —
  `base64Data: base64Encode(photo.bytes)`
- destinations: `https://api.openai.com/v1/responses`
  (`openai_meal_items_api.dart:27`), `https://api.anthropic.com/v1/messages`
  (`anthropic_meal_items_api.dart:16`),
  `https://openrouter.ai/api/v1/chat/completions`
  (`openai_compatible_meal_items_api.dart:83`), or a user-supplied address.

There is no Photos entry on the live record at all. Tracked as
[#1050](https://github.com/simonoppowa/OpenNutriTracker/issues/1050).

> **Set:** Photos and videos → Photos → Collected = **Yes**, Shared = **Yes**,
> Processed ephemerally = No, **Optional** (the feature is inert until the user
> saves a credential), Purpose = App functionality.

### 3. The typed meal line is not declared under any type

The free-text meal description from the multi-item add screen goes to the same
providers. Data safety is answered per data *type*, so the existing App
activity entry does not cover it.

> **Set:** App activity → Other user-generated content → Collected = **Yes**,
> Shared = **Yes**, Optional, Purpose = App functionality.

A meal description is not Health and fitness data — that category is medical
records, symptoms and exercise, not what someone ate.

### Described activities are fitness info (from the release with #1757's AI step)

*Read with AI* on the activity review page sends the activities the user
described to the same providers. It needs its own agreement. Play lists
exercise under Health and fitness → Fitness info, which is not declared today.

> **Set, before that release:** Health and fitness → Fitness info →
> Collected = **Yes**, Shared = **Yes**, Processed ephemerally = No,
> **Optional**, Purpose = App functionality.

## "Data can't be deleted": leave it alone unless something changes

An earlier version of this file said this answer contradicted the app, because
Settings offers a delete-all path. That was wrong, and acting on it would have
put a false claim on the form — so the reasoning is kept here rather than
quietly removed.

Play's deletion question is about **collected** data, and "collected" means
data that left the device. `DeleteAllUserDataUsecase.deleteAll()`
(`lib/core/domain/usecase/delete_all_user_data_usecase.dart`) is a local reset:
it stops the scheduled notification, closes Sentry, clears the **active
profile's** eight Hive boxes, and clears the device-wide AI credential store.
It deliberately leaves the shared content libraries and shared settings alone,
because those belong to every profile. Most importantly it sends **no deletion
request to anyone**.

Nothing in the app can delete what has already gone off-device:

| Recipient | What reached it | Deletable from the app? |
|---|---|---|
| Sentry | crash reports, kept 30 days per the policy | no |
| AI provider (OpenAI / Anthropic / OpenRouter / Google Gemini entered as own server / own server) | meal photo, meal text, described activities | no |
| Open Food Facts | search terms, scanned barcodes | no |
| Supabase food backend | search terms | no |

So the live answer is defensible as it stands. Changing it to "users can
request deletion" would need an actual deletion route — a documented contact
that reaches those recipients, or a data path that stops sending to them —
not the local wipe. If that route is ever built, revisit this and #1050
together.

## Health Connect: unchanged, and deliberately

Health Connect data is read and kept on the device — it is never transmitted —
so under Play's definition ("collect" means transmitting off the device) it is
not collected and stays undeclared. (Described activities are a different case,
see above: they do leave the device.) That reasoning was settled in
[#937](https://github.com/simonoppowa/OpenNutriTracker/issues/937); this file
records it so it is not reopened every release.

What *did* change on 2026-09-08 is the permission set behind it. Play's Health
Connect permissions policy enforced against `READ_BODY_FAT`, `READ_DISTANCE`
and `READ_STEPS` as excessive, and the app now declares only `READ_EXERCISE`,
`READ_TOTAL_CALORIES_BURNED` and, for workout energy (#1693),
`READ_ACTIVE_CALORIES_BURNED`. The **Health apps declaration** (Play Console
→ App content) has to be brought in line with that in the same pass — it was
last edited before any health permission existed in the app.

Before a build that declares `READ_ACTIVE_CALORIES_BURNED` ships, the
declaration and the published privacy policy both have to name active
calories.

The nutrition export (#103) adds `WRITE_NUTRITION` and `WRITE_HYDRATION`, both
opt-in. The declaration has to cover those writes before the release that
carries them ships.

## "Encrypted in transit": stays Yes, and what that rests on

Decided by the maintainer on 2026-09-28
([#1050](https://github.com/simonoppowa/OpenNutriTracker/issues/1050#issuecomment-5879001311)).
The own-server AI provider accepts an `http://` address for a private or
loopback destination (`lib/core/utils/plaintext_destination_guard.dart`), and
the form's answer is app-wide with no conditional. It stays **Yes** because
Play's question covers the data the app *collects*, and collection means data
transmitted to the developer or a third party. A server the user runs on a
network they control is neither, so that path is outside the form. Everything
the form does cover goes over HTTPS: Open Food Facts and the Supabase gateway,
Anthropic, OpenAI and OpenRouter, and Sentry.

It rests on [#816](https://github.com/simonoppowa/OpenNutriTracker/issues/816),
still open: if a server the user runs does count as collection, the answer
becomes **No**, or the carve-out goes so that every destination is HTTPS.
Reopen it then, or if Google flags the declaration.

## Still open, needing a decision rather than a lookup

- **Approximate location.** It is declared as collected. Whatever justified it
  should be written down here, or the entry removed.
- **The provider API key as a user identifier.** It travels on every AI request
  and works as a stable per-user handle at the vendor. Whether that is a
  "User ID" the app collects is a genuine judgment call — the argument against
  is that it is the user's own account at a counterparty they chose. Decide it
  once and record the answer beside #1050 so it is not re-derived.
