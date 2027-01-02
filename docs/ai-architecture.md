# AI Meal Assistance

This page documents **how the optional AI meal-logging feature works** — what happens between
typing a meal and seeing it in your diary, where a request goes, and what the app refuses to do.

It is the companion to the README's [Privacy](../README.md#privacy) section. The README holds the
**promise**: which destinations exist, what each one keeps, and what the Experimental label means.
This page holds the **mechanism**. Where the two touch, the README is authoritative.

The feature is **off until you enable it**, and enabling it means supplying your own API key or
the address of a server you run. The project operates no inference of its own, holds no key, and
pays no provider.

## Table of contents

1. [The one rule that shapes everything](#the-one-rule-that-shapes-everything)
2. [A typed meal, end to end](#a-typed-meal-end-to-end)
3. [A photo, end to end](#a-photo-end-to-end)
4. [A nutrition label](#a-nutrition-label)
5. [Where a request goes](#where-a-request-goes)
6. [Choosing a provider](#choosing-a-provider)
7. [A server you run: the probe](#a-server-you-run-the-probe)
8. [A food no database has](#a-food-no-database-has)
9. [Activities you describe](#activities-you-describe)
10. [The guardrails](#the-guardrails)
11. [What it deliberately does not do](#what-it-deliberately-does-not-do)
12. [Code map](#code-map)

---

## The one rule that shapes everything

**A model is never allowed to tell the app a nutrition number for a food a database has.**

This is the opposite of what most people expect from an "AI food logger", so it is worth stating
plainly. The model's entire job is to read *"2 eggs, 100g toast, black coffee"* — or a photograph
of the same — and answer with **food names and amounts**. Nothing else. Every calorie, every gram
of protein, every microgram of vitamin B12 is then looked up in the same food databases the app
has always used: Open Food Facts, USDA FoodData Central, the German BLS.

After a typed line the model is also asked which of the search's rows is the food ([the model picks
among the matches](#the-model-picks-among-the-matches)), and that answer is a row number, never a
value.

There are two exceptions. The first starts where the databases end. When every source answered and
none of them has the food, the app asks for the model's own estimate of its calories and macros
([#1640](https://github.com/simonoppowa/OpenNutriTracker/issues/1640)). It is marked as an AI
estimate, it is logged only if you accept it, and the mark stays on the entry. That is a second
request with a schema of its own, described under
[A food no database has](#a-food-no-database-has); everything in this section holds for the
request that reads a meal, which still has nowhere to put a number.

The second reads only numbers already printed in front of the model: a photo of a packaged food's nutrition label, read into the custom-meal form. That is a
transcription with its source in your hand, not an estimate, and it is set out in
[a nutrition label](#a-nutrition-label).

The rule is enforced structurally rather than by convention. The schema every provider is held to
is a single top-level constant with no nutrition fields in it, so adding a provider cannot
introduce a different one:

```dart
/// The schema every provider is held to. **No nutrition fields, by construction.**
/// ...
/// **The app never relies on provider-side constrained decoding.** This schema is
/// a hint to the model; [_mealItemFrom] and `validateParsedMealItems` are the
/// enforcement. ... a reply carrying a `calories` field loses it whether or not
/// any provider agreed to forbid one.
const mealItemsToolSchema = { ... };
```
— [`meal_items_api.dart`](../lib/features/add_meal/domain/meal_items_api.dart)

The second half matters as much as the first. Some providers offer "strict" or constrained
decoding that would guarantee the reply matches the schema. The app does not rely on it. Every
guarantee is re-checked in Dart against a reply that ignored the schema entirely — because a
guarantee you cannot verify locally is a guarantee held by somebody else.

The permitted fields are exactly five: `query` (the food name, in the language the food search
reads), and optionally `user_query` (the same name in your own words, where `query` is not in
them), `quantity`, `unit` — the latter constrained to a fixed list — and `portion`. That list
includes `l`, `kg` and `lb` for a measured reason recorded in the source:
omitting them did not stop the model answering, it made the model map a litre onto `ml` and keep
the number, turning 1.5 l of milk into 1.5 ml. A thousandfold undercount that nothing flagged,
because a unit *had* been stated.

Adding them opened the failure on the other side: a model answering with a unit nobody typed.
*"ein Glas Milch"* states no amount at all — Anthropic answered `1 l`, OpenAI answered
`unit: "Glas"`, and which of the two wrong answers hurt was decided by what the enum happened to
spell. The litre was recognised, multiplied by a thousand, and logged as 470 kcal for a glass of
milk; `Glas` was dropped as unrecognised and came out right.

**So a unit in a reply is now corroborated against the text the model was given.** A weight or
volume is kept only if the line states that amount, in that unit or in one it converts to: 2000 g
answers *"2 kg potatoes"*, and *"3 x 330 ml"* is 990 ml. A unit elsewhere in the line is not enough
— the toast in *"ein Glas Milch, 100g Toast"* once let a litre of milk through (#1759). Nor does one
stated amount answer for two rows: with a litre in both and once in the line, one of them is made
up. Nor is a pack size the total: 330 ml for *"2 Dosen Cola 330 ml"* is one can, so a count beside
the amount has to turn up in a row of its own. The same goes for both parts of *"1 kg 200 g"*. And
an amount the parser can read is kept only if `textStatesAUnit` sees a unit in the line.
That runs the parser's own segmentation and extraction rather than looking for the unit, because
`l` occurs inside `Glas`. The parser only looks at either end of a segment, so the middle of one
(*"a 330 ml can of coke"*) is read by a pattern of its own, which takes a unit only as a whole word
with a number against it. What neither can read, *"500 mg salt"*, is kept where the parser
would look for it, at the start or end of its part of the line.

A weight or volume that is not confirmed loses its unit — before the kg/l conversion, because after
it `1 l` is already 1000 ml and the number cannot be put back. The number stays, but it is not a
count, so the item is marked `unitUnconfirmed` and its row says *check the unit* and is held out of
the batch until you pick one. The same goes for a number that came back without the unit it had in
the line, which is what the prompt asks for when a unit is not on the list: the 2 of *"2 dl milk"*.
Right answers are held back too where the check cannot read the amount (*"two kg"*, *"half a
litre"*): that costs a tap, where a wrong one would go unnoticed. Any other unit, like `Glas`, still
leaves a plain count, which the review screen resolves against the food's own serving.

One wrong answer still passes: a pack size beside a count in words, 330 ml for *"zwei Dosen Cola
330 ml"*. Seeing that count would take a list of number words for every language.

The check knows the usual unit names in the languages the app ships
([`stated_amounts.dart`](../lib/features/add_meal/util/stated_amounts.dart)); a name it lacks is
taken for a count. The parser reads amounts by the same list, so *"2 dl milk"* is 200 ml on both
paths. It leaves out the names that differ by country, like *libra*, and has no number words. Only the typed path corroborates: a photograph states nothing, and the photo
path's counts-only rule already drops every unit it gets.

`portion` is a word, never a number — the schema says so in as many words: *"one English word
whatever language the user wrote in … Never a weight, a count, or a unit from the unit list."* It
is a lookup key into the matched food's own portion list ("slice", "cup"), matched against the
English label the backend sends beside the translated one, so the gram weight still comes from
the database row. On the typed path a key that matches no row — neither it nor the user's own
words — leaves the row out of the batch, and it says *not included yet*, when the food has rows to
choose from: the word was discarded and a default took its place looking settled, and the dropdown
holds the answer. A food with no portion rows — every Open Food Facts product — can only count in the serving
its label declares, so the label has to say that one serving is one of what was counted: the portion
that was named, or for a plain count the food itself, a slice, a piece or a size. *"1 slice (20 g)"*
does that for two slices of cheese; *"100 g"* and *"1 pack (250 g)"* do not, and the row then
carries the *check the unit* line but stays in the batch, until you set an amount or a unit.
Picking a different food asks the question again. The label's words are only known in English and
German, so a label in another language can mark a row that was right. On the photo path the key is
only ever `small`, `medium` or `large` riding on a count, and a miss stays quiet — the batch banner
is the marker there. A photo's count is held against the label like a typed one.

## A typed meal, end to end

```mermaid
sequenceDiagram
    autonumber
    actor U as You
    participant S as Bulk-add screen
    participant P as Deterministic parser
    participant I as Interpreter
    participant M as Model
    participant DB as Food databases
    U->>S: 2 eggs, 100g toast, black coffee
    S->>P: parse locally, always
    P-->>S: rows — names and amounts
    opt a key or address is stored
        S->>I: the same text
        I->>M: forced tool call, schema with no nutrition fields
        M-->>I: items — query, quantity, unit, portion
        I-->>S: names and amounts only
    end
    S->>DB: search each name
    DB-->>S: candidates, with real nutrition data
    S-->>U: review screen — edit, re-match, or skip any row
    opt a model read the input, and no database has a food
        S->>M: that food's name and amount, second tool
        M-->>S: an estimate — kcal, carbs, fat, protein
        S-->>U: offered on that row, marked, not yet accepted
    end
    U->>S: confirm
    S->>S: log one intake per row
```

Two things in that diagram are load-bearing.

**The parser runs first, and it runs unconditionally.** `parseMealText` is deterministic, local,
and has no idea a model exists. If the model answers, its rows are used; if it fails for any
reason — no key, no network, a rejected credential, a rate limit, a changed API — the parser's
rows are used instead and the user lands on exactly the experience they had before the feature
existed. As the source puts it: *the model is an improvement to a working feature, never a
dependency of it.*

An empty answer is an exception to that, and deliberately so. A model returning zero items is
saying *there is no food here*, which is an answer, not a failure — so it is honoured. The
alternative was measured on a Pixel 6: the parser will turn any sentence into a search, and
*"meine Steuererklärung und ein Tacker"* came back as a cheese-roll match the user had to dismiss.

**A reply with no usable items is not that answer.** Entries are read one at a time and one
carrying no `query` is dropped, so a single bad entry does not cost the good ones. A reply where
*every* entry drops is refused outright rather than passed on as an empty list — it would
otherwise reach the screen wearing the same clothes as a deliberate "there is no food here", and
the user would get neither the model's rows, which never existed, nor the parser's, which that
judgement had suppressed.

That refusal is transient, and so is a body that will not decode, an `items` that is not an array,
and arguments that are not JSON: nothing about one garbled reply says the next one will be. A
finished reply with no tool call in it at all is the exception and lands on `unsupported` instead,
because a model that answers in prose will answer in prose again. On the typed path a transient failure
means the parser's rows, with no notice and not even the read-by-AI banner — the screen the user
would have had with the feature switched off. On the photo path there is nothing underneath, so
it becomes the one line the screen has for it: *Couldn't read the photo. Check your connection and
try again.* Right for the common cause of a transient failure, and wrong for this one.

**Being cut off is not a refusal.** The answer is capped at 1024 tokens, which is roomy
for a short list of short strings and short enough that a runaway is stopped early. A model that
thinks first spends the cap on thinking, so two requests get more: 4096 for an OpenRouter model
that is not forced to call the tool, and 8192 for Mistral's hosted API reached as your own server
(#1723), at its global address and its two regional ones. Other servers of yours keep 1024, because
vLLM refuses a cap larger than the context it was started with. When the chat-completions client gets
a reply that stopped at the cap with no tool call in it, it reports `cutOff`, and not a model that
will not call the tool. Half a tool call that does not parse is `cutOff` there too, while a partial
list that parses is believed as though it were the whole answer. A cut-off reply is not transient
either: the connection was fine and the cap is the same next time, so both paths say the reply was
cut off and offer Settings, where another model can be picked.

The direct clients read it from their own fields. OpenAI's says `status: "incomplete"` with the
reason `max_output_tokens`, and marks a tool call it did not finish, so there a list from an
unfinished call is not believed even where it parses. Anthropic's says `stop_reason: "max_tokens"`
(or `model_context_window_exceeded`) and hands over the tool input as an object either way, so a
short list cannot be told from a whole one and no cut-off reply is used at all.

A reply that a content filter stopped, or that the provider marks as refused, is a third thing. All
three clients report it as `rejected`, a refusal of this request, so one blocked photo is not taken
for a model that cannot read any. On a server of yours that would take the camera away.

**None of the three clients puts what you typed, or your photograph, into a log or an error
string.** A socket error can carry the request URL and, on some platforms, part of the payload,
so the caught error is dropped and a fixed reason thrown in its place, and an ordinary failure
reaches the log as a status code. One path above them is narrower: an interpreter that throws
something no client constructs is a bug, and the use case logs that object and its stack trace
before falling back to the parser.

**A 403 from OpenRouter is several different answers.** Flagged input, a spent budget, a missing
permission and a workspace rule all arrive as one, and users report a region block that does too
(#1710). The chat-completions client reads the documented fields of the error body, never its
message: flagged input is `rejected`, a spent budget is `billing`, and everything else, a body that
cannot be read included, is `forbidden`. Its sentence names the region, the account and the key as
possible causes and never the photo. On the typed path it shows the `unsupported` notice. The direct OpenAI
client reports `forbidden` for every 403, which OpenAI documents as an unsupported region. The
direct Anthropic client keeps `auth`, because Anthropic documents a key without permission.

Not every failure is worth interrupting for. `auth`, `unsupported`, `billing`, `timeout` and
`insecureDestination` produce a notice, because they are permanent until something changes — a
mistyped key that fails silently forever is a bad afternoon, and it was found exactly that way on
a device. A dropped connection or a rate limit produces nothing, because a notice that fires for
blips is a notice people learn to ignore.

**What travels with that request is a short list, and it is the same list every time.** The model id
you picked; the system prompt; the line you typed, with the surrounding whitespace off; the tool —
its name, its one-line description and the schema above — together with the instruction to call
it; and the cap on the answer. That is the whole body. Two destinations add a field of their own
and neither is about you: OpenAI is told `store: false`, and OpenRouter is given the routing block
that pins the vendor and refuses providers that would train on what they are sent.

The system prompt is about two hundred words, and it is rules rather than data: one entry per
food, `query` is the food name alone in the language you wrote in, an amount only where you stated
one, never converted between units, and an empty list when the input holds no food. Your app
language is appended to it as a single sentence — *The user's app language is "de"* — and that is
the bare language code, with no region and nothing else about the device it came from. Where the
food search has no translated names for that language (`SPConst.translationLocaleOf` returns null:
English, Spanish, Hungarian and Russian today) a second sentence asks for `query` in English,
because that search matches English names only and a query in Spanish finds no generic food. A
third asks for `user_query` beside it: your own meals and recipes are saved under the names you
gave them, so they are looked up by that one as well. That lookup stays on the device, and
`user_query` goes to no food database. Both sentences are derived from the same code, so nothing
more about you is sent.

**Nothing else is attached, and there is nowhere for it to be attached.** Not a diary entry, a
past meal, a goal, a weight, an age or anything else from your profile; not an earlier request or
its reply, since each one stands alone; and no identifier for you, your install or your device.
Each client builds its body out of exactly two things it was handed, the prompt and what you are
asking about, and the headers the app sets are the credential, the content type, and — depending
on the destination — Anthropic's API version or OpenRouter's metadata opt-in. OpenRouter's
attribution headers are deliberately not among them: they would put the app on a public
leaderboard as a side effect of somebody saving a key. A photo request differs only where it has
to, in its own prompt and a picture in place of the line.

**That prompt carries one thing of yours the typed one does not: the names of your saved
recipes.** A photograph names a regional dish generically — *dumplings* for the *Pelmeni* you
saved — and the search then never reaches your recipe, so the prompt lists up to 60 names, the
latest changed first, and asks for one by its exact name only when the photo clearly shows it. The
names and nothing else: no ingredient, amount or nutrition value of a recipe goes with them. The
photo sheet says so before the camera opens, and the setup check's sample photograph carries none.

### The model picks among the matches

The search ranks each item's candidates by how well their names match the query and selects the
top one. Name matching cannot tell that *"tostada"* in a Spanish meal is toast rather than a
tostada shell, or that *eggs* means a whole egg rather than the yolk. So after a typed line the
model read has been resolved, `PickResolvedMatchesUseCase` sends one more request: the line again,
and for each item up to six candidates — name, source, kcal and macros per 100 g, and the names
of its portions. The model answers with a candidate number per item, or *none*.

**It picks a row and nothing else.** The answer reuses the same tool and schema as the first
request, with `query` carrying `"<item>:c<N>"`, and any amount in it is ignored: the row keeps
the quantity, unit and portion word the first reading found, so an amount still appears only
where you stated one, and a portion still takes its weight from the picked row. Portion weights
are left out of the request so there is nothing to work grams out from. A pick starts the row
settled; *none* keeps the search's choice and flags the row for you to check; any failure keeps
the search's rows exactly as they were.

**Your own foods and recipes are never in it.** Where the search chose one of yours, that food is
left out of the request and stays chosen; below a database food, yours are left off its list. What
the request adds to the line is public database data, not anything about you; the README row for
each provider says so.

It runs only for a line a model read — the parser's rows were never shown to one — and only when
some item has more than one database candidate. A food the model answers *none* for gets no estimate:
it has a match, which is flagged.

## A photo, end to end

Reading a photo is the same feature with a camera instead of a keyboard, offered once a key or
address is enabled — and, for a server you run, only once the setup probe's photo leg has passed
against the address and model currently configured. Nothing vouches for your own server the way a
curated list vouches for a hosted one, so the app's own check stands in; a camera button missing
here is that verdict, not a bug. What differs is that a photo has **nothing underneath it** — there is no
offline way to turn a picture into food names — so a failure here is reported rather than
absorbed.

```mermaid
flowchart TD
    Cam["Camera"] --> Cache["Temporary copy in the app cache<br/>put there by image_picker, not by the app"]
    Cache --> Enc{"Re-encode in memory<br/>shortest edge 1024 px, quality 80"}
    Enc -->|"succeeded"| Out["WebP to hosted providers<br/>JPEG to a server you run"]
    Enc -->|"no usable encoder on this device"| Raw["The original file at its own resolution<br/>metadata stripped first<br/>only if its format is one the provider takes,<br/>its metadata parses, and it is under 3 MB"]
    Out --> Send["base64, one request<br/>after a brief 429 the same one once more,<br/>from memory"]
    Raw --> Send
    Cache --> Del["Cache copy deleted, encoded or not<br/>best effort: if the delete fails, the OS clears it later"]
    Send --> Gone["Bytes dropped"]
    Gone -. never .-> Never["documents/ · the export zip"]
```

**A photo can go out twice.** When the provider answers with a 429 and asks for at most five
seconds, or names no wait, the app sends the same photo once more. It goes to the same provider,
within the read's original time limit, from the request still in memory; nothing is stored for it.
It is not sent again if you meanwhile turned the AI features off or changed the provider, address
or key. The retry is
[`rate_limit_retry_client.dart`](../lib/features/add_meal/data/rate_limit_retry_client.dart), and a
typed meal line gets the same one. So do described activities, where Cancel, leaving the page and
withdrawing the agreement stop it too.

The cache deletion is there because of a measurement, not a theory. `image_picker` does not hand
back the original file — it copies the chosen photo into the app's cache directory and never
cleans up. Verified on a Pixel 6: after one pick, the full JPEG was still sitting in `cache/`,
byte for byte. That copy is what would make *"the app keeps no photo"* false, so the app removes
it, in a `finally` that runs whether the encode succeeded, failed or threw.

**The delete is best effort, and worth stating as such.** A cache file the app could not remove is
not worth failing someone's meal entry over, so the failure is swallowed and the copy sits there
until the OS clears the cache. That is a narrower promise than "the file is gone the moment the
request leaves", and the narrower one is the true one.

**One branch sends more than the encoding above describes.** If the device has no usable encoder
for the chosen container, the app falls back to sending the picked file at its own resolution
rather than failing over an encoder the user has no way to install — so what leaves the device on
that path is the camera's own output, not a 1024 px re-encode. Its metadata is stripped first, EXIF
above all: a phone geotags by default, and the app asks for no location permission. Three
conditions bound it: the file's format must be one the provider accepts, its metadata blocks must
parse — bytes the app cannot account for are refused rather than forwarded — and it must be under
3 MB, or nothing is sent at all. The fallback is far rarer on the JPEG path than the WebP one, because JPEG encoders are
universal where WebP's are not.

The photo is never written to the documents directory, which is what the export zip reads — so a
meal photo sent for interpretation is not in your export and cannot be shown again.

The container differs per destination for a measured reason: llama.cpp decodes with `stb_image`,
whose format list has no WebP. All four common local runtimes decode JPEG, so choosing JPEG for a
server you run removes the incompatibility rather than detecting it. Quality and pixel size are
identical either way.

**What comes back from a photo may be a count, never a measurement.** The text path can carry
`100 g` because you typed it; a photograph states nothing, so a gram figure read off a plate is
an estimate wearing the shape of something measured. The prompt asks for counts only, and the
interpreter drops any amount that came with a unit or is not a whole number — the number along
with it. Keeping the bare number is the worse failure: an estimated `200 g` of rice stripped to
`200` reads downstream as a count, and a count against a food whose serving can be scaled is
logged as 200 servings. The row falls back to the amount an unquantified item gets, and you set
it. The rule sits in the shared photo interpreter rather than in a client, so a provider added
later inherits it.

## A nutrition label

The custom-meal form has a *Read nutrition label* button for a packaged food no database has. It
is offered only while AI meal assistance is on, agreed to and not hidden, and for a server you
run only once its setup check has read a photo — the same gate as the meal photo's camera. A sheet
names where the photo goes before the camera opens.

**The numbers here are printed on the label, not estimated.** The prompt asks for a transcription: the name, brand, barcode, a stated serving, and
the per-100 g values the form takes, each converted to the form's unit (kJ to kcal, salt to
sodium) and a value that cannot be read left out rather than guessed. Nothing is saved from the
reading: it fills the form's fields, switches the form to per-100 values, and you check every one
before you save, as you would have typed them. A barcode already in the form — the scanner's —
is kept over the model's reading of one.

The reply rides on the same tool and schema as everything else, one item per value with
`key=value` as its `query`, rather than on a schema of its own: the schema's quantity field
refuses the zero a label prints, and a second schema would be a second thing every provider has
to be held to. A key the form does not take, a number that does not parse, a value no label can
print (more than 100 g of fat per 100 g, more than 900 kcal) and a barcode of the wrong shape are
dropped in Dart, whatever the model answered. The photo goes through the same encoder as a meal
photo, and its cache copy is deleted the same way.

When a scanned barcode is not found, the scanner offers a new custom food carrying that barcode,
so the next scan finds it. The button is in that form too.

## Where a request goes

```mermaid
flowchart LR
    App["OpenNutriTracker"]
    App -->|"https, compiled in"| A["Anthropic<br/>api.anthropic.com"]
    App -->|"https, compiled in"| O["OpenAI<br/>api.openai.com"]
    App -->|"https, compiled in"| R["OpenRouter<br/>a broker"]
    App -->|"the address you type"| S["A server you run<br/>Ollama · LM Studio · llama.cpp · vLLM"]
    R -->|"pinned, fallbacks off"| RA["Anthropic"]
    R -->|"pinned, fallbacks off"| RO["OpenAI"]
```

**OpenRouter is a broker, so a request there touches two parties**: OpenRouter, and the vendor
that actually serves the model. That shape is the reason every curated OpenRouter model is pinned
to the vendor named beside it in Settings, with fallbacks off. Unpinned, a request for
`anthropic/claude-haiku-4.5` was answered by Amazon Bedrock on every attempt of a three-run probe
— a vendor the user never chose and the screen never named.

**What crosses on that path is more than the payload.** The disclosure shown before an OpenRouter
key is stored says that OpenRouter forwards an account-level identity to the serving vendor on
every request, and that this cannot be switched off — so the vendor sees a stable handle for your
account next to the meal, not an anonymous request. That is OpenRouter's behaviour, not the app's:
nothing here turns it off, and nothing here can check that it happens. It is in the consent text
because it changes what "the vendor keeps what it receives" is worth.

The app's own addition to that request is one header, and it is not an identity.
`x-openrouter-metadata: enabled` opts the *reply* into naming the vendor that actually served the
request — a per-request opt-in, so it has to ride on every call — and it is the only way the pin
above can be checked at runtime instead of asserted. A mismatch is logged and nothing more: the
reply is still a valid answer to the question asked, and losing someone's meal entry over a
routing discrepancy would be the worse outcome.

Three of the four destinations are compiled-in `https://` URLs and cannot be redirected. The
fourth is an address you supply, and there plaintext is the ordinary case rather than an edge one:
the field's own example is `http://192.168.1.5:11434`, and the dialog carries a separate
disclosure sentence for an unencrypted address precisely because that is what people save. So the
guard is not deciding *whether* plaintext happens but *where it may go* — see
[the guardrails](#the-guardrails).

**"A server you run" is what that option is for, not something the app checks.** The field takes
any `https://` address, a company's hosted API included, and a machine at home may forward to one.
The app does not try to tell these apart, so the disclosure names the address, says that whoever
runs that server receives what is sent, and does not say who that is. Google's Gemini address is
the one exception: there the disclosure names Google. Mistral's own hosts are recognised too, but
only to set request limits (`mistral_endpoint.dart`); the disclosure treats them like any other
address.

**Two requests reach a server you run before any meal does.** One is the setup check described
[below](#a-server-you-run-the-probe), which OK starts. The other is a `GET` to `/v1/models` on
the address in the field, asked so the model box can offer a picker instead of a blank line.
Exactly two things ask for it: committing a changed address — moving off the field, or the
keyboard's own done key — and the *Load models* button. Opening the dialog asks nothing,
switching to this provider asks nothing, no timer asks, and coming back to a configured server
and leaving the address alone asks nothing.

**The model list is the one request that goes out before you have agreed to anything.** The
consent screen is reached from OK, on the path that writes a credential, and the fetch hangs
off the address field instead — so on a first-time setup your server has already been asked
what it serves by the time that screen appears. The request carries an `Authorization` header
when a key is available, and a key typed into the dialog counts before OK commits it, because a
reverse proxy in front of a local runtime will want one. The plaintext guard covers it like any
other request, so a public `http://` address is refused rather than asked.

The consent screen names both requests before you agree, and it is shown once for the whole
feature — so someone who agreed while setting up a hosted provider does not see that paragraph
again when they later point the app at a server of their own. The three hosted providers are
sent nothing until you read a meal: their model lists are compiled in, so there is nothing to
ask them for.

Most of what each destination *keeps* is a policy question rather than a mechanism one, and it
lives in the README's [Privacy](../README.md#privacy) section — but two of the four requests carry
a retention instruction of their own. The direct OpenAI call sends `store: false`, because
the Responses API retains request and response content by default, so saying nothing is not the
same as opting out. The OpenRouter routing block sends
`data_collection: "deny"` alongside the vendor pin, which makes a vendor that stores input
non-transiently ineligible to serve the request at all. Two things there are worth knowing before you
read this page's diagrams as reassurance: being reached directly is not the same as keeping less,
and on the broker path the two retention policies **stack**.

### What the request itself asks for

Two of the four requests carry a retention instruction of their own, and both are worth naming
because in each case the provider's default is the opposite.

**Every request to OpenAI carries `store: false`.** The Responses API stores by default, so the
field is not a no-op — omitting it would leave each meal line, and each photograph, sitting in the
account's stored responses.

**Every request through OpenRouter carries `data_collection: 'deny'`** inside its routing block.
OpenRouter's routing default is `allow`, which makes providers that store input non-transiently
and may train on it eligible to serve the request. It is sent as a policy field rather than
inferred from the model slug, because free *usage* is what triggers those clauses and not the
`:free` suffix — a slug check would look like enforcement and would not be it.

Anthropic gets no such field, and a server you run gets no routing block at all: asserting
`data_collection: 'deny'` to a machine in your own house is a claim the app cannot mean.

The app also **withholds OpenRouter's two attribution headers**. `HTTP-Referer` and `X-Title` put
the app on OpenRouter's public leaderboard, and saving a key is not consent to being listed there.

## Choosing a provider

Four providers, differing along two axes that do not line up:

| | Reached | Credential | Model |
|---|---|---|---|
| **Anthropic** | directly | API key | curated list |
| **OpenAI** | directly | API key | curated list |
| **OpenRouter** | via a broker, then a vendor | API key | curated list, each vendor-pinned |
| **A server you run** | directly, at your address | address; key optional | whatever the server offers |

The odd one out is the fourth, and it is odd in a way that reached deep into the code: its
credential is an **address**, not a key, and a key is optional. Everything that had previously
treated *"has a key"* as the test of whether the feature is usable had to learn a broader
question.

Keys are stored **per provider** in the platform keystore, so switching from one to another and
back does not mean finding a credential again. A pointer records which provider is active, and it
is read strictly:

- **Nothing stored** reads as Anthropic. Before providers existed every key was an Anthropic key,
  so an existing install is already correct and no migration has to run.
- **A name this build does not recognise** reads as *nothing usable* — not as a default. If a
  newer build wrote a provider name and the user then downgraded, reading that as Anthropic would
  silently redirect their requests to a company they did not choose. In an app that enumerates its
  destinations as a guarantee, that is the one failure that cannot be quiet.

**Choosing the wire client** is a single `switch` in one function, [`mealItemsApiFor`](../lib/features/add_meal/data/meal_items_api_factory.dart).
The interpreters take a client and never learn which one they were handed, because the prompt and
the schema never depended on the destination — so nothing in the request path branches on provider
a second time.

That is narrower than "adding a provider is one edit", and deliberately so. Four other exhaustive
switches ask a provider to answer a question of their own, and each of them will refuse to compile
until a new member answers it:

| Switch | The question it makes a new provider answer |
|---|---|
| [`meal_photo_encoder.dart`](../lib/features/add_meal/util/meal_photo_encoder.dart) | which image container this destination can actually decode |
| [`ai_model_catalogue.dart`](../lib/core/utils/ai_model_catalogue.dart) | which models are offered, and which vendor serves each |
| [`ai_assist_dialog.dart`](../lib/features/settings/presentation/widgets/ai_assist_dialog.dart) | what this provider is called on screen |
| [`bulk_add_screen.dart`](../lib/features/add_meal/presentation/screens/bulk_add_screen.dart) | what the photo disclosure says before a picture is sent |

None of them has a `default`. The photo encoder says why in its own source: a fifth provider has to
answer the question rather than inherit whichever answer a wildcard happened to give it. For a
feature whose whole claim is that it enumerates its destinations, a silent default is the failure
mode worth spending four compile errors to prevent.

**Timeouts differ by an order of magnitude, on purpose.** The hosted three get 20 seconds. A
server you run gets 120. That is not a guess: a real Ollama on an M4 Mac mini serving an 8B model
was measured at 22–24 seconds from cold and 8–17 warm, and Ollama unloads after five idle minutes
by default — so *"the first request of the meal"* is the ordinary case, not an edge one. The
margin is generous because the measurement came from the fast end of the hardware range this
provider exists to serve.

## A server you run: the probe

When you point the app at your own server, it cannot know what that server can do. So it asks — at
setup, and again each time you confirm that dialog, because the address and the model can be
identical and the machine behind them different — by sending a fixed example line and a photograph that ships with the app
through the shipping code path:
the same prompts, the same schema, the same forcing mode, the same image encoder. A probe built
from its own request would be testing a second implementation that nothing else uses.



**Neither of those is yours.** The line is `two eggs and a slice of toast`, in English whatever
your locale, because the bar is structural — did a parseable tool call come back with at least
one item — and nothing about that depends on the words. The photograph is one of the demo
images the app already ships for Try Demo: a sliced loaf on a board, one unambiguous food
filling the frame, picked over the tempura bowl and the garnished yoghurt because either
would make a correct answer look like a wrong one. It is written to a temporary file and run
through the same encoder your own photo would go through, and deleted the same way. The consent
screen puts it in those words before you agree: a fixed example line and a sample photograph of
ours, never anything of yours.

The verdict has four states, and the two inconclusive ones are the interesting ones.

```mermaid
stateDiagram-v2
    [*] --> unknown: never probed
    unknown --> passed: a parseable tool call with at least one item
    unknown --> failed: answered, but unusable
    unknown --> unknown: timeout, auth, billing, transient, refused plaintext
    unknown --> cutOff: the reply hit its length limit
    cutOff --> passed: a fresh check came back with items
    cutOff --> failed: answered, but unusable
    cutOff --> unknown: a fresh check got no answer, or endpoint or model changed
    passed --> failed: a photo came back unsupported
    passed --> unknown: endpoint or model changed

    failed --> passed: a fresh check came back with items
    failed --> cutOff: a fresh check hit the length limit
    failed --> unknown: endpoint or model changed
```

**A timeout does not mean the endpoint failed.** It means the app stopped waiting. Recording that
as `failed` would hide a working camera; recording an unproven guess as `passed` would offer a
dead end. So no ambiguous outcome closes a capability, and only three failure kinds are conclusive
enough to close a capability: `unsupported` (nothing on the other end can serve this kind of
request), `rejected` (the provider refused the request itself — on the photo leg that means the
picture, which will be refused again tomorrow) and `forbidden` (a 403 that does not say the content
is why, see above). A refusal by the app's own plaintext guard is not
one of these: nothing was sent, so nothing was learned, and it lands on `unknown` like a timeout.

**A reply that ran into the token cap before the tool call is `cutOff`.** It proves as little as a
timeout, and calling it `failed` can report a model that takes photographs as one that reads only
text (#1723). It is stored apart from `unknown` because the advice is different: the server is awake,
so the row suggests another model and not another try. It never replaces a stored pass. It does
replace a stored `failed`, because builds before #1723 recorded this same outcome as `failed`.

**Two hosts have old failures that no longer count.** The app used to ask Google's Gemini API
(#1257) and Mistral's (#1723) in a way that could fail a model that works. A verdict recorded there
since carries a mark. One without it keeps its passes, and its failures read as `unknown` until the
next check. On Mistral a marked `failed` is known to be a real one, so a cut-off reply leaves it.

`failed` does not say which of its causes it was. A model that takes no images, an image the
provider refused and a photo answered with no items all read the same in Settings, and the wording
there names all of them. The text row is the clue: a request the provider refuses for its shape
fails both rows, and a model without eyes fails only the photo.

A stored `passed` is a fact about one `(endpoint, model)` pair, and it can stop being true without
the user touching anything — pull a different model under the same tag and the camera is still
offered, still claims photos work, and fails on every photograph. So a photo that comes back `unsupported` retracts the stored photo pass, and only that one. The
text verdict is left where it stands: a photograph says nothing about whether a meal line
still reads. The text path retracts nothing at all, in either row, because a typed meal that
fails still has the offline parser underneath it and there is no capability to withdraw. Only that one failure kind: the network, the load,
the credential and the bill say nothing about whether a model has eyes.

Changing the address or the model discards the record entirely, so a stored verdict can only ever
describe the configuration currently in place.



**`failed` is not a dead end either.** *Check this server* re-runs both legs from Settings
without a re-save, and a conclusive verdict overwrites a stored one in both directions — so
pulling a model that can actually see, and checking again, turns the photo row back to a pass.
Only a conclusive one: an inconclusive result leaves whatever was known alone, which is what
stops a retry against a sleeping server revoking a pass that is still true.

The probe runs its two legs **sequentially** — a local runtime serves one request at a time
against one loaded model, so firing both at once would only queue them. That makes the worst case
two full timeouts long. The wait quoted to you in Settings is derived from that number rather than
written beside it, rounded up, because a second hardcoded figure is a second thing to forget when
the timeout moves.

## A food no database has

Some meals are in no food database: a dish from one restaurant, a relative's stew. The row for such
a food used to be a dead end. It now offers the model's own estimate of four numbers — energy,
carbohydrates, fat and protein — which you can accept, edit, replace by searching for a food
yourself, or skip.

**What counts as no match.** Every source you have switched on answered, and none of them returned
anything. Both halves matter:

- A source that failed or was offline has not said it lacks the food, so the row stays an ordinary
  unmatched row. Otherwise losing the backend for a minute would turn known foods into estimates.
- A weak match is a match. The row flags it, and its list may hold the right food. A name-similarity
  score is not evidence that the databases lack something, so it does not open the door to an
  estimate. The cost is that a food matched to something quite wrong gets no estimate; you correct
  it by hand, as before.

**It is a second request, made only after a miss.** Asking for the numbers along with the names
would have been one round trip fewer, and it was rejected for three reasons. The model answers
before any database has been searched, so it would have to estimate every food and the app would
throw nearly all of it away: more output to pay for on every meal, and more room for a small model
on your own server to get the food list itself wrong. And the schema that reads a meal would need
nutrition fields, which is the one thing this design rests on not having.

The second request goes to the same provider and model as the first. It carries the names and
amounts of the missed foods and nothing else — **not the photograph**, not the line you typed, not
the foods that matched. One request covers all of a meal's misses, up to twelve. The rows are on
screen before it is sent, so waiting for it never delays the meal. If it fails, times out or
answers with nothing usable, the row is a plain miss again, with no notice. It is sent only where a
model read the input: when the offline parser did, whether because AI is off or because the model
failed, no estimate is asked for. Nor is one for a weight or volume the line you typed does not
confirm (`unitUnconfirmed`): without its unit that number would be estimated, and logged, as a count.

**The app checks the numbers itself** and shows nothing if any of these fails, in
[`meal_estimate.dart`](../lib/features/add_meal/domain/meal_estimate.dart):

| Check | Why |
|---|---|
| all four numbers are there, are numbers, are finite and are not negative | a missing value would have to be stored as unknown or invented as 0 |
| energy is above 0 and at most 5000 kcal, and no macro is above 5000 g | the amount of one food in one meal |
| energy agrees with 4 × carbohydrates + 4 × protein + 9 × fat, within 25 % or 10 kcal | numbers that contradict each other are not an estimate |
| with a stated weight, the macros weigh no more than the food and the energy is no more than pure fat has | the same, against the amount you gave |
| the entry repeats the food's number and its name | an answer for the wrong row looks exactly like a right one |

The third check has a known cost: alcohol carries energy that is in none of the three macros, so
beer, wine and spirits get no estimate. The checks catch impossible numbers, not wrong ones. A
plausible figure that is off by a third passes, which is why the row says estimate and waits.

**Only four numbers are asked for, and everything else stays unknown.** Sugars, saturated fat, fibre
and all micronutrients are stored as absent, never as 0, so a day's nutrient panel treats the entry
like any other food with gaps.

**A food you only counted is stored per serving.** You typed "2 kottu roti" and nobody weighed
anything, so the app does not invent a weight: the entry is logged and edited in servings, and no
screen offers it in grams. Typing the weight of one serving in the food editor lifts that, and the
estimate keeps its mark.

**A food you search for replaces the estimate**, and takes its numbers from the database like any
other. If you picked the wrong one, *Undo* on the row brings the estimate back.

**The mark is the entry's source.** `MealSourceEntity.aiEstimate` is stored with the food, and every
place that shows the entry reads it from there: the review row, the *To log* list, the Diary,
Recents, Favourites, the food's own page and the preview of a shared meal. It is text with an icon,
so a screen reader says it. Editing the numbers does not remove it, because what you edited was
still an estimate. Day totals add estimates in without a mark of their own.

| Where the entry goes | How the mark travels |
|---|---|
| Diary database | a new value of the stored source; an older build reads it as `unknown` |
| JSON backup | `"source": "unknown"` with `"aiEstimate": true` beside it. An older build refuses a whole backup over a source name it does not know, and ignores a key it does not know |
| CSV export | `aiEstimate` in `meal_source`; an older build reads it as `unknown` |
| Shared code (QR) | `ai` as the item's source; an older build reads it as a custom food |

So an older app keeps the entry and its numbers in each case, and loses the mark. Two things an
estimate never does: it is not offered as a match the next time you search, and it cannot be picked
from Recents as a recipe ingredient, because a recipe adds its ingredients up into one food that
could not say part of it was estimated.

## Activities you describe

The Describe field for activities ([#1757](https://github.com/simonoppowa/OpenNutriTracker/issues/1757))
is read by a parser on the device. A model is an extra step on the review page, and only a tap on
**Read with AI** starts it.

1. **Offered** only while `readSelection()` returns a provider: AI features shown and on, a
   credential stored, the agreement for meals given.
2. **Agreed to separately.** The first tap opens a page about activities. The yes is stored beside
   the other AI agreements, for one destination: another provider, or another server address, asks
   again. Removing the credential removes it. `ReadActivityTextUseCase` checks it again right
   before sending.
3. **Sent:** the words of the open rows, or of all rows if none is open, up to 1000 characters,
   with the app's own list of activities. The app language, the weight and everything else in the
   profile stay on the device.
4. **Answered** through a tool of its own, `log_activities`. It has no field for calories. The model
   has to quote the user's words for the activity, the time, the distance and the intensity.
5. **Checked in Dart** by `checkInterpretedActivities`, whatever the reply claims:
   - an entry whose words are not in the text is dropped;
   - an activity counts only if its code is in the app's list, otherwise the row stays open;
   - a time the parser can read in the entry wins over the model's number. The model's number counts
     only if its quoted words are in the text and are not a distance, and the row says so;
   - an activity named twice for the same words counts once;
   - distance and intensity are shown and change no number.
6. **Reviewed.** The rows replace the ones they were read from, marked for checking. Rows the model
   left out stay, and so do minutes the user typed and activities they picked. Undo puts the
   replaced rows back. The calories come from
   the activity's MET value and the user's weight, as for every other activity.

Every failure leaves the rows as they were and says why. A sentence the model quotes only in part
can lose an activity, which the app cannot detect: the page shows the text that was read above the
rows for that reason.

## The guardrails

Independent checks, not a sequence. Each one is pinned by a test that fails if it stops holding.

| Gate | What it stops | Enforced in | Pinned by |
|---|---|---|---|
| Meal schema with no nutrition fields | a model supplying a calorie count for a food a database has | [`meal_items_api.dart`](../lib/features/add_meal/domain/meal_items_api.dart) | [`openrouter_meal_items_api_test.dart`](../test/unit_test/openrouter_meal_items_api_test.dart) — *the schema exposes only the two names, quantity, unit and portion* |
| Estimates only on a miss | an estimate standing in for a database value, or for a lookup that failed | [`bulk_add_bloc.dart`](../lib/features/add_meal/presentation/bloc/bulk_add_bloc.dart), [`resolve_parsed_meals_usecase.dart`](../lib/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart) | [`bulk_add_bloc_test.dart`](../test/unit_test/bulk_add_bloc_test.dart) — *is asked for the misses alone, after the rows are shown*; *is not asked for when a food source was down* |
| Estimate checks | missing, negative, absurd or contradictory numbers | [`meal_estimate.dart`](../lib/features/add_meal/domain/meal_estimate.dart) | [`meal_estimate_test.dart`](../test/unit_test/meal_estimate_test.dart) |
| Acceptance before logging | an estimate reaching the diary unseen | [`bulk_add_bloc.dart`](../lib/features/add_meal/presentation/bloc/bulk_add_bloc.dart) | [`bulk_add_estimate_test.dart`](../test/features/add_meal/presentation/bulk_add_estimate_test.dart) — *an estimate is marked, and waits to be accepted* |
| The mark is stored | an estimate passing for a database value later | [`meal_dbo.dart`](../lib/core/data/dbo/meal_dbo.dart) | [`ai_estimate_storage_test.dart`](../test/unit_test/ai_estimate_storage_test.dart) |
| Dart-side re-validation | a reply that ignored the schema | [`meal_text_parser.dart`](../lib/features/add_meal/util/meal_text_parser.dart) | [`meal_text_parser_test.dart`](../test/unit_test/meal_text_parser_test.dart) |
| Counts only from a photo | an amount nobody stated arriving as if somebody had | [`model_meal_photo_interpreter.dart`](../lib/features/add_meal/data/model_meal_photo_interpreter.dart) | [`model_meal_photo_interpreter_test.dart`](../test/unit_test/model_meal_photo_interpreter_test.dart) — *a measured amount loses both its unit and its number*; *a fractional amount is not a count, so it goes too* |
| Payload never logged by a client | the meal you typed, or a photo, reaching a log or an error string from a failed send | all three clients | contract test — *a failing send puts the payload in neither the error nor the log*; *a photo never reaches the error or the log either* |
| Response body withheld on rejection | a provider's error text carrying your content back into a log | all three clients | contract test — *a rejected request does not carry the response body* |
| Consent before storage | a credential stored, or used, before you agreed to what leaving the device means | [`ai_assist_dialog.dart`](../lib/features/settings/presentation/widgets/ai_assist_dialog.dart), [`ai_consent_screen.dart`](../lib/features/settings/presentation/widgets/ai_consent_screen.dart), [`ai_credential_storage.dart`](../lib/core/utils/ai_credential_storage.dart) | [`ai_assist_dialog_test.dart`](../test/features/settings/presentation/ai_assist_dialog_test.dart), [`ai_credential_storage_test.dart`](../test/unit_test/ai_credential_storage_test.dart) — *a credential without an agreement is not usable* |
| Plaintext destination guard | `http://` to anywhere that is not private | [`plaintext_destination_guard.dart`](../lib/core/utils/plaintext_destination_guard.dart) | [`plaintext_destination_guard_test.dart`](../test/unit_test/plaintext_destination_guard_test.dart) |
| Address pinning after lookup | DNS answering differently the second time | same file | same test |
| Vendor pin, fallbacks off | OpenRouter serving from a vendor the screen never named | [`meal_items_api_factory.dart`](../lib/features/add_meal/data/meal_items_api_factory.dart) | [`meal_items_api_factory_test.dart`](../test/unit_test/meal_items_api_factory_test.dart) |
| Data collection denied on the broker path | OpenRouter routing to a vendor that may keep your meal and train on it | [`openai_compatible_meal_items_api.dart`](../lib/features/add_meal/data/openai_compatible_meal_items_api.dart) | [`openrouter_meal_items_api_test.dart`](../test/unit_test/openrouter_meal_items_api_test.dart) — *refuses providers that may keep and train on the input* |
| Per-provider credential slots | a key reaching a provider it was not issued for | [`ai_credential_storage.dart`](../lib/core/utils/ai_credential_storage.dart) | [`ai_credential_storage_test.dart`](../test/unit_test/ai_credential_storage_test.dart) |
| Unrecognised provider tag refuses to send | a downgraded build redirecting requests to a vendor you did not pick | same file | same test |
| Connection budget | a request hanging indefinitely | all clients | contract test — *a stalled connection gives up instead of hanging* |

**The plaintext guard deserves a note**, because it is the only one enforcing something the
platform does not. `http://ollama.lan` is what people actually configure, and a name resolves
wherever DNS says — possibly somewhere public, and possibly somewhere different today than when it
was saved. Neither platform's transport-security policy reaches Dart's socket layer, so this check
is the whole of the enforcement, and it stays whole because **a redirect is not followed**. A
`Location` header is acted on inside `dart:io`, below where this check sits, so a second hop
would be made on the strength of an approval granted to a different destination; instead a 30x
comes back to the caller as the response it is. That holds for `https://` too, which the guard
otherwise waves through: an encrypted first hop says nothing about where its `Location` points.
The check permits loopback, link-local, RFC 1918 and IPv6 unique-local,
and it deliberately excludes carrier-grade NAT (`100.64.0.0/10`) — which is what Tailscale hands
out, so a tailnet user must use `https://`. The app cannot tell a tailnet from an ISP's shared
address space, and treating every `100.x` as private would quietly permit plaintext onto a
carrier's network.

That the platform does not enforce this was measured rather than assumed. `dart:io` opens BSD
sockets, so a request never passes through NSURLSession or Android's HTTP stacks, and neither iOS
App Transport Security nor Android's cleartext policy ever sees it. Which is why neither platform
file says anything about it: there is no `usesCleartextTraffic` attribute in the manifest and no
`NSAppTransportSecurity` dictionary in `Info.plist`, and adding either would change nothing.

Both address families are checked. A measured dual-stack case shows why: a home server whose
reverse lookup gave `192.168.1.46` had a **forward lookup returning only a public-scope IPv6
address**. An IPv4-only check would never have seen where the connection actually went.

## What it deliberately does not do

- **No inference the project runs, and no key the project holds.** You bring a credential or an
  address. The project pays nothing and is not in the request path.
- **No nutrition number from a model for a food a database has** — see
  [the one rule](#the-one-rule-that-shapes-everything). Where none has it, an estimate is
  [offered and marked](#a-food-no-database-has), never logged on its own. The other number a model
  hands over is one copied off [a nutrition label](#a-nutrition-label) you photographed, into a
  form you check before saving.
- **No on-device model.** The local tier is a deterministic parser, not a small model.
- **No photo kept.** Not in the documents directory, not in an export. The one retry after a brief
  429 sends it again from memory, not from a stored copy.
- **No silent provider substitution.** A provider name this build does not recognise refuses to
  send rather than falling back to a default.
- **Not on by default.** The feature is inert until a credential is stored, and it carries an
  Experimental label whose exit criteria are stated in the README.

## Code map

| File | Responsibility |
|---|---|
| [`meal_items_api.dart`](../lib/features/add_meal/domain/meal_items_api.dart) | The schema, the tool contract, and reading `items` back |
| [`meal_estimate.dart`](../lib/features/add_meal/domain/meal_estimate.dart) | The second tool, its prompt, and the checks an estimate has to pass |
| [`estimate_missed_meals_usecase.dart`](../lib/features/add_meal/domain/usecase/estimate_missed_meals_usecase.dart) | Asking for estimates, and treating every failure as none |
| [`estimated_meal.dart`](../lib/features/add_meal/util/estimated_meal.dart) | Turning an accepted estimate into a marked food |
| [`activity_tool.dart`](../lib/features/add_activity/domain/activity_tool.dart) | The tool for described activities, its prompt, and reading its reply back |
| [`read_activity_text_usecase.dart`](../lib/features/add_activity/domain/usecase/read_activity_text_usecase.dart) | The last check before activities are sent, and why a reading gave nothing |
| [`interpreted_activity_check.dart`](../lib/features/add_activity/util/interpreted_activity_check.dart) | Comparing the reply with the typed text |
| [`activity_ai_consent_screen.dart`](../lib/features/add_activity/presentation/activity_ai_consent_screen.dart) | The agreement for activities |
| [`meal_text_interpreter.dart`](../lib/features/add_meal/domain/meal_text_interpreter.dart) | What "read this text" means, independent of provider |
| [`meal_photo_interpreter.dart`](../lib/features/add_meal/domain/meal_photo_interpreter.dart) | The same for a photograph |
| [`meal_interpreter_exception.dart`](../lib/features/add_meal/domain/meal_interpreter_exception.dart) | The failure kinds every client classifies into |
| [`anthropic_meal_items_api.dart`](../lib/features/add_meal/data/anthropic_meal_items_api.dart) | Anthropic Messages wire format |
| [`openai_meal_items_api.dart`](../lib/features/add_meal/data/openai_meal_items_api.dart) | OpenAI Responses wire format |
| [`openai_compatible_meal_items_api.dart`](../lib/features/add_meal/data/openai_compatible_meal_items_api.dart) | Chat-completions format — serves OpenRouter and your own server |
| [`meal_items_api_factory.dart`](../lib/features/add_meal/data/meal_items_api_factory.dart) | The whole of provider selection, plus per-provider timeouts |
| [`read_nutrition_label_usecase.dart`](../lib/features/edit_meal/domain/usecase/read_nutrition_label_usecase.dart) | The label prompt, and reading its values back |
| [`label_scan_button.dart`](../lib/features/edit_meal/presentation/widgets/label_scan_button.dart) | The custom-meal form's *Read nutrition label*, its gate and its sheet |
| [`model_meal_text_interpreter.dart`](../lib/features/add_meal/data/model_meal_text_interpreter.dart) | Prompt and locale handling for text |
| [`model_meal_photo_interpreter.dart`](../lib/features/add_meal/data/model_meal_photo_interpreter.dart) | The same for photos |
| [`read_meal_text_usecase.dart`](../lib/features/add_meal/domain/usecase/read_meal_text_usecase.dart) | Model-or-parser policy, and which failures are worth reporting |
| [`pick_resolved_matches_usecase.dart`](../lib/features/add_meal/domain/usecase/pick_resolved_matches_usecase.dart) | The model choosing among each item's search matches |
| [`read_meal_photo_usecase.dart`](../lib/features/add_meal/domain/usecase/read_meal_photo_usecase.dart) | The same for photos, plus retracting a stale photo pass |
| [`probe_ai_endpoint_usecase.dart`](../lib/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart) | Running the two setup probes and ruling on each |
| [`run_ai_endpoint_probe_usecase.dart`](../lib/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart) | Probing and storing the verdict together |
| [`meal_text_parser.dart`](../lib/features/add_meal/util/meal_text_parser.dart) | The deterministic parser, and the bounds every row is held to |
| [`meal_photo_encoder.dart`](../lib/features/add_meal/util/meal_photo_encoder.dart) | 1024 px / q80 encoding, per-destination container, cache cleanup |
| [`ai_credential_storage.dart`](../lib/core/utils/ai_credential_storage.dart) | Per-provider keys, addresses, model choice, probe records, and the recorded agreement |
| [`ai_model_catalogue.dart`](../lib/core/utils/ai_model_catalogue.dart) | The curated lists and their vendor pins |
| [`ai_model_list_api.dart`](../lib/core/utils/ai_model_list_api.dart) | Asking your own server which models it has |
| [`plaintext_destination_guard.dart`](../lib/core/utils/plaintext_destination_guard.dart) | Whether an unencrypted request may leave, and to which address |
| [`ai_assist_dialog.dart`](../lib/features/settings/presentation/widgets/ai_assist_dialog.dart) | The Settings surface: provider, credential, model, probe |
| [`ai_consent_screen.dart`](../lib/features/settings/presentation/widgets/ai_consent_screen.dart) | The disclosure shown before a credential is stored |
| [`ai_assist_summary.dart`](../lib/core/presentation/ai_assist_summary.dart) | The one-line state shown on the Settings tile |
| [`onboarding_other_options_page_body.dart`](../lib/features/onboarding/presentation/widgets/onboarding_other_options_page_body.dart) | The same dialog during first-run onboarding, writing as it goes rather than when onboarding finishes |
| [`bulk_add_screen.dart`](../lib/features/add_meal/presentation/screens/bulk_add_screen.dart) | Input, the review rows, and logging them |
| [`bulk_add_bloc.dart`](../lib/features/add_meal/presentation/bloc/bulk_add_bloc.dart) | Screen state |
| [`bulk_add_state.dart`](../lib/features/add_meal/presentation/bloc/bulk_add_state.dart) | Rows, flags, and what a row is missing |
| [`bulk_add_event.dart`](../lib/features/add_meal/presentation/bloc/bulk_add_event.dart) | What the screen can be asked to do |

---

> **Where the privacy claims live.** What each destination receives and how long it keeps it is in
> the README's [Privacy](../README.md#privacy) section, kept there so it is reviewed alongside the
> code that makes it true. This page describes mechanism and links to it rather than restating it.
