# Store and privacy checklist

One list for everything that only the maintainer can enter in iubenda, App
Store Connect and Play Console. It settles
[#1081](https://github.com/simonoppowa/OpenNutriTracker/issues/1081),
[#915](https://github.com/simonoppowa/OpenNutriTracker/issues/915),
[#919](https://github.com/simonoppowa/OpenNutriTracker/issues/919),
[#920](https://github.com/simonoppowa/OpenNutriTracker/issues/920),
[#1127](https://github.com/simonoppowa/OpenNutriTracker/issues/1127) and
[#990](https://github.com/simonoppowa/OpenNutriTracker/issues/990). The
reasoning is in those issues.

Checked on 30 December 2026 against `develop` and the released app, 2.7.0
(build 69). The texts state what the app does. Legal questions are marked as
questions. Delete this file once everything is ticked.

## What is due when

| When | Where | What | Time |
| :-- | :-- | :-- | :-- |
| **Today**, before the first iOS submission of 2027 | App Store Connect | [A1](#a1-regulated-medical-device-status) medical device status | 5 min |
| **Today** | iubenda | [P1 to P6](#iubenda-today), each in English and German | 40 min |
| **Today** | App Store Connect | [A2](#a2-app-privacy) App Privacy | 10 min |
| **Today** | Play Console | [G1](#g1-store-description) description, [G2](#g2-health-apps-declaration) health declaration | 15 min |
| **With the next release**, before the build is submitted | iubenda | [R1 to R3](#iubenda-with-the-release) | 15 min |
| **With the next release** | Both stores | [R4](#r4-play-console), [R5](#r5-app-store-connect) | 20 min |
| **After it is live** | Repository, both stores | [Last checks](#after-the-release) | 10 min |

Today's texts are true of 2.7.0 and stay true after the next release. The
release texts are only added below them, so nothing is rewritten twice.

## Decide first

The texts below already use the recommended answer.

1. **Legal basis of the AI feature**
   ([#920](https://github.com/simonoppowa/OpenNutriTracker/issues/920), finding
   16). Open question: are you a controller for requests that go out under the
   user's own key? *Recommended:* publish the consent paragraph in P2.
   *Alternative:* leave out the paragraph that begins "This processing rests on
   your consent".
2. **Tips and the store forms.** Open question: is a tip "purchase history"
   that the app collects? The app itself sends nothing about a tip to anyone
   but the store. *Recommended:* do not declare it, and look at what the two
   consoles show you about a buyer before you publish P5. *Alternative:*
   declare Purchase history in both forms.
3. **Dictation and the store forms.** Open question: does audio that the
   phone's own speech recogniser may send to Apple or Google count as collected
   by this app? The app records and sends none. *Recommended:* describe it in
   the policy (P6) and do not declare it. *Alternative:* declare Audio in both
   forms.
4. **The in-app "We updated the privacy policy" notice** (before the release).
   The policy now names Anthropic, OpenAI and Google for the first time.
   *Recommended:* raise `URLConst.policyRevision` to 2 in a small code change
   before the release. That change also needs a new notice text, because
   today's says "Nothing the app does has changed". *Alternative:* leave it
   at 1, and nobody sees a notice.
5. **Daily totals** (before the release). Open questions: are they health data
   in the sense of the GDPR, and does the user's own server count as a
   recipient in the store forms
   ([#816](https://github.com/simonoppowa/OpenNutriTracker/issues/816))?
   *Recommended:* publish R3 and keep both forms as they are, as you
   [decided for the AI server](https://github.com/simonoppowa/OpenNutriTracker/issues/1050#issuecomment-5879001311).
   That decision rests on a server in the user's own network. An `https`
   address can also belong to a company. *Alternative:* declare them as health
   information, optional.
6. **The identifier in crash reports.** The app still sends an installation
   identifier with some Sentry messages, although #920 assumed it was gone.
   *Recommended:* publish the accurate text in P3 now and fix the app in its own
   PR. *Alternative:* leave the published paragraph until the fix is released.
   It names the identifier, but not the messages sent without a crash.

---

# Today

## App Store Connect, today

### A1. Regulated medical device status

- [ ] Declared · settles #1081 · needs the **Account Holder** or **Admin** role

1. *Apps → OpenNutriTracker → General → App Compliance → Regulated Medical
   Devices → Declare Regulated Medical Device*.
2. Before you answer, confirm that none of these is true of the app: cleared or
   approved by the FDA; listed in an FDA database; CE mark from a notified
   body; UKCA mark; self-certified under the EU MDR or MDD; self-certified
   under the UK MDR.
3. Choose **No**, then **Save**. No build and no review is needed.

| Asked by the form | Answer |
| :-- | :-- |
| Is it a regulated medical device? | **No** |
| Contact details, EU SRN or FDA number, instructions for use, use statement, safety information | Only asked after *Yes*. If a field appears anyway: `[your regulatory contact]`. Do not copy it into this repository. |

- **Deadline:** Apple says "early 2027" and gives **no exact date**. After it,
  updates cannot be submitted.
- **Regions:** European Economic Area, United Kingdom, United States.
- **Question for you:** Apple's help page also says to select *No* if the app
  has no health or medical features. This app has health features (workout
  import, calorie goals), but none of the regulatory facts in step 2. The same
  page describes a regulated device by its medical purpose. If you want
  certainty, ask Apple before you answer.

### A2. App Privacy

- [ ] Published · settles part of #990 · *Apps → OpenNutriTracker → App Privacy*

The public page lists no photos and no user content today. The app's own
privacy manifest declares both.

| Data type | Collected | Linked to the user | Tracking | Purpose | Change |
| :-- | :-- | :-- | :-- | :-- | :-- |
| Photos or Videos | Yes | **Yes** | No | App Functionality | **Add** |
| Other User Content | Yes | **Yes** | No | App Functionality | **Add** |
| Crash Data, Performance Data, Other Diagnostic Data | Yes | No | No | App Functionality | Purpose says *Analytics* today |
| Coarse Location | Yes | No | No | App Functionality | None |

*Linked* is Yes for the first two because they travel under the user's own
provider key. `docs/RELEASING.md` says No there and is out of date.
**Question for you:** *Linked: No* for the crash data assumes that no identifier
is sent. That is not true of every report, see [P3](#p3-sentry). Fixing the app
is the clean answer; until then, *Yes* is the cautious one.
Press **Publish** at the end. It takes effect without a new version.

## iubenda, today

Documents: English `53501884`, German `53922100`. A custom text does not carry
over to the other language, so every item is pasted twice. For a new custom
service, tick *Specify service translations*: it is off by default, and without
it the German text is missing with no warning.

### P1. Health data

- [ ] English
- [ ] German

Settles #1127 and #915.

**Where:** *Handling activity data → Health and fitness data (workout import)*
/ *Handhabung von Aktivitätsdaten → Gesundheits- und Fitnessdaten
(Trainingsimport)*. Replace the whole text.

<details><summary>English</summary>

```text
This Application can import workouts from Health Connect (Android) or Apple Health (iOS). The feature is off until you switch it on in Settings → Health Connect or Apple Health, and switching it on is what triggers the platform's own permission prompt.

When enabled, this Application reads from the platform's health store:

- workouts (exercise sessions), on both platforms, and
- body fat percentage, on iOS only.

On Android it additionally reads the total energy burned in and shortly around the period it imports, and uses it only to work out the energy of the workouts. A Health Connect workout carries no energy figure of its own, so this is what gives an imported workout its calorie value. Apple Health stores that value with the workout itself.

Workouts are added to your diary. On iOS, the body fat reading, where one exists, is used only to personalise how much of a workout's energy this Application suggests crediting toward your daily goal. On Android that suggestion is derived from the height and weight you entered.

Access is read-only. Nothing is ever written back to Health Connect or Apple Health. On iOS the permission text mentions writing even so: the health framework this Application uses includes write access, and Apple requires a description for it even though this Application never requests it.

This data is not transmitted. It is held in the encrypted database on your device, is not sent to the Owner or to any third party, and leaves the device only through a backup or an export that you make or set up yourself.

You can withdraw access at any time in Health Connect or Apple Health, or switch the feature off in Settings. Entries already imported remain in your diary until you delete them.
```

</details>

<details><summary>German</summary>

```text
Diese Anwendung kann Trainings aus Health Connect (Android) bzw. Apple Health (iOS) importieren. Die Funktion ist deaktiviert, bis Sie sie einschalten (Einstellungen → Health Connect bzw. Apple Health); erst dann erscheint die Berechtigungsabfrage der Plattform.

Ist sie aktiviert, liest diese Anwendung aus dem Gesundheitsspeicher der Plattform:

- Trainings (Trainingseinheiten) auf beiden Plattformen und
- den Körperfettanteil ausschließlich unter iOS.

Unter Android wird zusätzlich der Gesamtenergieverbrauch im importierten Zeitraum sowie kurz davor und danach gelesen; verwendet wird er nur, um die Energie der Trainings zu ermitteln. Ein Training in Health Connect enthält selbst keinen Energiewert; erst dieser Zugriff gibt einem importierten Training seinen Kalorienwert. Apple Health speichert diesen Wert am Training selbst.

Trainings werden in Ihr Tagebuch übernommen. Unter iOS wird der Körperfettanteil, sofern vorhanden, ausschließlich dazu verwendet, den Vorschlag zu personalisieren, wie viel der Trainingsenergie auf Ihr Tagesziel angerechnet wird. Unter Android wird dieser Vorschlag aus der von Ihnen angegebenen Körpergröße und dem Gewicht abgeleitet.

Der Zugriff erfolgt ausschließlich lesend. An Health Connect oder Apple Health wird nichts zurückgeschrieben. Unter iOS erwähnt der Berechtigungstext dennoch das Schreiben: Das von dieser Anwendung genutzte Health-Framework enthält Schreibzugriff, und Apple verlangt dafür eine Beschreibung, auch wenn diese Anwendung ihn nie anfordert.

Diese Daten werden nicht übertragen. Sie liegen in der verschlüsselten Datenbank auf Ihrem Gerät, werden weder an den Anbieter dieser Anwendung noch an Dritte gesendet und verlassen das Gerät nur durch ein Backup oder einen Export, den Sie selbst vornehmen oder einrichten.

Sie können den Zugriff jederzeit in Health Connect bzw. Apple Health widerrufen oder die Funktion in den Einstellungen ausschalten. Bereits importierte Einträge bleiben in Ihrem Tagebuch, bis Sie sie löschen.
```

</details>

### P2. AI meal assistance

- [ ] English
- [ ] German

Settles #919 (8, 10, 13) and #920 (15, 16).

**Where:** *Access to third-party accounts → AI meal assistance (your own
provider)* / *Zugriff auf Profile von Drittanbietern → KI-Unterstützung bei
Mahlzeiten (eigener Anbieter)*. Replace the whole text. Then switch off the AI
option of this service, if there is one: it most likely adds the wrong sentence
"Certain features of AI meal assistance … personalise or improve your
experience". If it cannot be switched off, publish the text anyway and note it
in #919.

<details><summary>English</summary>

```text
AI meal assistance is switched off until you choose a provider and enter your own API key for it, or the address of a server. Nothing you type or photograph is sent to a provider until you do.

The providers this Application can be pointed at are Anthropic, OpenAI, OpenRouter, and a server whose address you enter yourself. Which one receives your request is entirely your choice.

When you use the feature, this Application sends that provider the meal description you entered, or the photo you took for it, together with your app language and the name of the model, so that it can return food names and amounts. Your food diary, your weight and your profile are never sent.

The account with the provider is yours: your relationship with that provider, and its own privacy policy, governs what it does with what it receives. The Owner of this Application has no access to it, pays nothing for it, keeps nothing from these requests and receives nothing back. How long the provider keeps what you send is decided by that provider and set out in its own privacy policy.

If you choose OpenRouter, your request reaches OpenRouter and the vendor serving the model you picked — two recipients, not one — and an account-level identifier is passed on to that vendor and cannot be switched off.

If you enter the address of a server, your request goes to that address, and whoever runs the server receives it. The Owner cannot know who that is. If you run the server yourself and it passes nothing on, no third party receives anything. If the address belongs to a company, that company receives your request under its own terms; for the address of Google's Gemini API, that company is Google. An unencrypted address (http) is accepted only within a private network, where others in the same network could read what is sent.

Once you have entered such an address, this Application asks the server which models it offers. Saving the address also runs a setup check, which you can run again at any time: it sends a fixed example line and a sample photograph that come with the app, but no meal text or photo of yours. As with every request to that server, the name of the model, your app language and your key, if you entered one, are sent along. The request for the list of models carries only the key.

Your API key is held in your device's own secure credential store and leaves the device only as the header that authenticates your request.

This processing rests on your consent. You give it on a screen you have to accept before any key or address is stored. It covers the feature as a whole, so choosing a different provider later does not ask you again; only the address of Google's Gemini API does. You can withdraw it at any time in Settings, under AI meal assistance: "Remove key" deletes the key, the address, the model and the result of the setup check stored for that provider, and once no provider is left, the feature switches itself off and the stored record of your agreement is deleted too. Switching off "Use AI assistance" stops anything further being sent without deleting what you have set up.

This service uses artificial intelligence: a model reads the description or the photo and returns a list of food names and amounts. It is given nothing else about you, such as your diary, your profile or earlier requests, so its answer is not personalised. You see every item and can correct or discard it before anything reaches your diary.

Personal Data processed: the text or the photo you submit for interpretation; your app language; the model you chose.

Place of processing: the country of the provider you choose — see that provider's own privacy policy.
```

</details>

<details><summary>German</summary>

```text
Die KI-Unterstützung bei Mahlzeiten ist deaktiviert, bis Sie einen Anbieter wählen und Ihren eigenen API-Schlüssel dafür oder die Adresse eines Servers eintragen. Bis dahin wird nichts, was Sie eingeben oder fotografieren, an einen Anbieter übermittelt.

Diese Anwendung kann auf Anthropic, OpenAI, OpenRouter oder einen Server ausgerichtet werden, dessen Adresse Sie selbst eintragen. Welcher davon Ihre Anfrage erhält, entscheiden allein Sie.

Wenn Sie die Funktion nutzen, übermittelt diese Anwendung diesem Anbieter die von Ihnen eingegebene Beschreibung der Mahlzeit oder das dafür aufgenommene Foto, zusammen mit Ihrer App-Sprache und dem Namen des Modells, damit er Lebensmittelnamen und Mengen zurückgeben kann. Ihr Ernährungstagebuch, Ihr Gewicht und Ihr Profil werden nie übermittelt.

Das Konto bei diesem Anbieter ist Ihres: Für die weitere Verarbeitung gelten Ihr Verhältnis zu diesem Anbieter und dessen eigene Datenschutzerklärung. Der Anbieter dieser Anwendung hat darauf keinen Zugriff, zahlt nichts dafür, bewahrt aus diesen Anfragen nichts auf und erhält nichts zurück. Wie lange der von Ihnen gewählte Anbieter das Übermittelte speichert, entscheidet dieser; Näheres regelt dessen eigene Datenschutzerklärung.

Wenn Sie OpenRouter wählen, erreicht Ihre Anfrage OpenRouter und den Anbieter, der das von Ihnen gewählte Modell bereitstellt — also zwei Empfänger, nicht einen — und eine kontobezogene Kennung wird an diesen Anbieter weitergegeben und lässt sich nicht abschalten.

Wenn Sie die Adresse eines Servers eintragen, geht Ihre Anfrage an diese Adresse, und wer den Server betreibt, erhält sie. Der Anbieter dieser Anwendung kann nicht wissen, wer das ist. Betreiben Sie den Server selbst und gibt er nichts weiter, erhält kein Dritter die Daten. Gehört die Adresse einem Unternehmen, erhält dieses Ihre Anfrage zu seinen eigenen Bedingungen; bei der Adresse der Gemini API von Google ist das Google. Eine unverschlüsselte Adresse (http) wird nur innerhalb eines privaten Netzwerks akzeptiert; andere im selben Netzwerk könnten dort mitlesen, was gesendet wird.

Sobald Sie eine solche Adresse eingetragen haben, fragt diese Anwendung den Server, welche Modelle er anbietet. Beim Speichern der Adresse läuft außerdem eine Einrichtungsprüfung, die Sie jederzeit wiederholen können: Dabei werden ein fester Beispielsatz und ein Beispielfoto gesendet, die mit der App ausgeliefert werden, aber kein Mahlzeitentext und kein Foto von Ihnen. Wie bei jeder Anfrage an diesen Server werden der Name des Modells, Ihre App-Sprache und, falls eingetragen, Ihr Schlüssel mitgesendet. Die Abfrage der Modellliste enthält nur den Schlüssel.

Ihr API-Schlüssel wird im sicheren Anmeldedatenspeicher Ihres Geräts aufbewahrt und verlässt das Gerät nur als der Header, der Ihre Anfrage authentifiziert.

Diese Verarbeitung beruht auf Ihrer Einwilligung. Sie erteilen sie auf einem Bildschirm, den Sie bestätigen müssen, bevor ein Schlüssel oder eine Adresse gespeichert wird. Sie gilt für die Funktion insgesamt, sodass Sie bei der späteren Wahl eines anderen Anbieters nicht erneut gefragt werden; nur bei der Adresse der Gemini API von Google werden Sie es. Sie können sie jederzeit in den Einstellungen unter „KI-Unterstützung“ widerrufen: „Schlüssel entfernen“ löscht den Schlüssel, die Adresse, das Modell und das Ergebnis der Einrichtungsprüfung, die für diesen Anbieter gespeichert sind; ist danach kein Anbieter mehr eingerichtet, schaltet sich die Funktion ab, und der gespeicherte Vermerk über Ihre Zustimmung wird ebenfalls gelöscht. Wenn Sie „KI-Unterstützung verwenden“ ausschalten, wird nichts weiter gesendet, ohne dass Ihre Einrichtung gelöscht wird.

Dieser Dienst nutzt künstliche Intelligenz: Ein Modell liest die Beschreibung oder das Foto und gibt eine Liste von Lebensmittelnamen und Mengen zurück. Sonst erhält es nichts über Sie, etwa Ihr Tagebuch, Ihr Profil oder frühere Anfragen; seine Antwort ist daher nicht personalisiert. Sie sehen jeden Eintrag und können ihn korrigieren oder verwerfen, bevor etwas in Ihr Tagebuch gelangt.

Verarbeitete personenbezogene Daten: der Text oder das Foto, das Sie zur Auswertung übermitteln; Ihre App-Sprache; das von Ihnen gewählte Modell.

Ort der Verarbeitung: das Land des von Ihnen gewählten Anbieters — siehe dessen eigene Datenschutzerklärung.
```

</details>

### P3. Sentry

- [ ] English
- [ ] German

Settles #920 (12), with a different text than the issue.

**Do not paste the draft from #920.** It says no identifier is attached. The app
removes the identifier only from errors in its Dart code. Crashes in the native
part, and the session messages the crash library sends by default, still carry
it, in 2.7.0 and on `develop`. The text below says so. Once a release has
changed that, the text can be shortened.

**Where:** *Infrastructure monitoring → Sentry* / *Überwachung der
Infrastruktur → Sentry*. Replace only the second paragraph ("When it is on …" /
"Ist sie aktiviert …"). Leave the *Personal Data processed* line as it is: it
names the installation identifier.

<details><summary>English</summary>

```text
When it is on, an error or a crash sends a technical report — the error and its stack trace, the app version, the operating system version and the device model. Reports of crashes in the native part of the app also contain a randomly generated identifier for your installation. The same identifier is sent with a short session message, which reports that the app was used, its version and whether it ended normally, even if nothing went wrong. Your food diary, your weight and your profile are never sent, and the app does not attach your IP address. Sentry's servers may derive an approximate location (country, region and city) from the connection a report or message arrives on.
```

</details>

<details><summary>German</summary>

```text
Ist sie aktiviert, wird bei einem Fehler oder Absturz ein technischer Bericht übermittelt — der Fehler und sein Stacktrace, die App-Version, die Version des Betriebssystems und das Gerätemodell. Berichte über Abstürze im nativen Teil der App enthalten außerdem eine zufällig erzeugte Kennung für Ihre Installation. Dieselbe Kennung wird mit einer kurzen Sitzungsmeldung gesendet, die angibt, dass die App verwendet wurde, in welcher Version und ob sie normal beendet wurde, auch wenn kein Fehler aufgetreten ist. Ihr Ernährungstagebuch, Ihr Gewicht und Ihr Profil werden nie übermittelt, und die App übermittelt Ihre IP-Adresse nicht. Die Server von Sentry können aus der Verbindung, über die ein Bericht oder eine Meldung eingeht, einen ungefähren Standort (Land, Region und Ort) ableiten.
```

</details>

### P4. App Store Connect

- [ ] English
- [ ] German

New, not in an issue.

**Where:** *Platform services and hosting → App Store Connect (Apple Inc.)* /
*Plattform-Dienste und Hosting → App Store Connect (Apple Inc.)*. The published text says the app offers no
purchases. Version 2.7.0 has tips.

1. Delete this sentence at the end of the second paragraph:
   - *This Application makes no sales and offers no purchases or subscriptions,
     so nothing of that kind is reported.*
   - *Diese Anwendung verkauft nichts und bietet weder Käufe noch Abonnements
     an; entsprechende Daten fallen daher nicht an.*
2. Replace the third paragraph ("The Owner cannot identify you …" / "Der
   Anbieter kann Sie …") with:

```text
The Owner cannot identify you from any of it, and none of it is linked to your food diary. If you leave a tip in the app, that sale is reported separately; see the section on optional tips.
```

```text
Der Anbieter dieser Anwendung kann Sie daraus nicht identifizieren, und nichts davon ist mit Ihrem Ernährungstagebuch verknüpft. Wenn Sie in der App ein Trinkgeld geben, wird dieser Verkauf gesondert gemeldet; siehe den Abschnitt über freiwillige Trinkgelder.
```

### P5. Optional tips

- [ ] English
- [ ] German

New, not in an issue.

**Where:** new custom service under *Platform services and hosting* /
*Plattform-Dienste und Hosting*. Name:
**Optional tips (App Store and Google Play)** / **Freiwillige Trinkgelder (App
Store und Google Play)**.

<details><summary>English</summary>

```text
Under Settings → About → Support OpenNutriTracker you can leave an optional one-time tip. It unlocks nothing.

When you open that page, this Application asks the App Store or Google Play for the prices of the tips. On Android it also asks Google Play when the app starts and when you return to it, to finish a tip that was left open.

A tip is paid to Apple or Google under their own terms and privacy policies. The payment never passes through this Application. It sees which tip it was, whether the purchase went through, and the store's identifiers for that purchase, which it does not store. On your device it only remembers that a tip was left.

Apple or Google reports the sale to the Owner. Nothing about your food diary, your weight or your profile is part of this.

Personal Data processed: purchase data.

Place of processing: see the privacy policies of Apple and Google.
```

</details>

<details><summary>German</summary>

```text
Unter Einstellungen → Über → Support OpenNutriTracker können Sie freiwillig ein einmaliges Trinkgeld geben. Es schaltet nichts frei.

Wenn Sie diese Seite öffnen, fragt diese Anwendung die Preise der Trinkgelder beim App Store oder bei Google Play ab. Unter Android fragt sie außerdem bei Google Play nach, wenn die App startet und wenn Sie zu ihr zurückkehren, um ein offen gebliebenes Trinkgeld abzuschließen.

Ein Trinkgeld zahlen Sie an Apple oder Google zu deren eigenen Bedingungen und Datenschutzerklärungen. Die Zahlung läuft nie über diese Anwendung. Sie sieht, um welches Trinkgeld es sich handelt, ob der Kauf erfolgreich war, und die Kennungen des Stores für diesen Kauf, die sie nicht speichert. Auf Ihrem Gerät merkt sie sich nur, dass ein Trinkgeld gegeben wurde.

Apple oder Google meldet den Verkauf an den Anbieter dieser Anwendung. Ihr Ernährungstagebuch, Ihr Gewicht und Ihr Profil sind daran nicht beteiligt.

Verarbeitete personenbezogene Daten: Kaufdaten.

Ort der Verarbeitung: siehe die Datenschutzerklärungen von Apple und Google.
```

</details>

### P6. Dictation

- [ ] English
- [ ] German

New, not in an issue.

**Where:** new custom service under *Platform services and hosting* /
*Plattform-Dienste und Hosting*. Name:
**Dictating a meal (speech recognition of your device)** / **Mahlzeit diktieren
(Spracherkennung Ihres Geräts)**.

<details><summary>English</summary>

```text
Where you describe a meal in words, you can speak instead of typing. This starts only when you tap the microphone, and only after you have allowed access to the microphone and, on iOS, to speech recognition.

This Application does not record or send any audio itself. The speech recognition of your device turns what you say into text. Depending on your device, its settings and the language, it may send the audio to the company that provides it, usually Apple or Google, under that company's own privacy policy.

When you finish speaking, the text appears in the input field and is processed at once, without another tap: it is used for the food search and, if AI meal assistance is on, sent to the provider you chose for it.

Personal Data processed: voice input; the text recognised from it.

Place of processing: see the privacy policy of the company that provides your device's speech recognition.
```

</details>

<details><summary>German</summary>

```text
Wo Sie eine Mahlzeit in Worten beschreiben, können Sie auch sprechen statt tippen. Das beginnt erst, wenn Sie auf das Mikrofon tippen, und nur, nachdem Sie den Zugriff auf das Mikrofon und unter iOS auf die Spracherkennung erlaubt haben.

Diese Anwendung nimmt selbst keinen Ton auf und sendet keinen. Die Spracherkennung Ihres Geräts wandelt das Gesprochene in Text um. Je nach Gerät, dessen Einstellungen und der Sprache kann sie den Ton an das Unternehmen senden, das sie bereitstellt, meist Apple oder Google; dafür gilt dessen eigene Datenschutzerklärung.

Wenn Sie fertig gesprochen haben, erscheint der Text im Eingabefeld und wird sofort verarbeitet, ohne dass Sie noch einmal tippen: Er wird für die Lebensmittelsuche verwendet und, wenn die KI-Unterstützung eingeschaltet ist, an den dafür von Ihnen gewählten Anbieter gesendet.

Verarbeitete personenbezogene Daten: Spracheingabe; der daraus erkannte Text.

Ort der Verarbeitung: siehe die Datenschutzerklärung des Unternehmens, das die Spracherkennung Ihres Geräts bereitstellt.
```

</details>

- [ ] **Publish both documents**, open each public page and check the new date at
  the bottom. Then run *Actions → policy-snapshot*, or
  `dart run tool/policy_snapshot.dart`, so that `docs/privacy-policy/` matches.

## Play Console, today

### G1. Store description

- [ ] Saved · settles part of #990 · *Grow users → Store presence → Main store
  listing → Full description*

The live text is from before 2.0. It mentions neither AI nor workout import, has
no "not a medical device" sentence, and says "No Subscription, In-App Purchases,
or Ads". Do not paste the file on `develop` yet: it describes AI estimates,
which 2.7.0 does not have.

This copies the 2.7.0 text with one line corrected (3968 of 4000 characters):

```bash
git show v2.7.0:fastlane/metadata/android/en-US/full_description.txt | sed 's/No subscriptions, purchases or ads\./No ads, no paywall. Tips optional./' | LC_ALL=en_US.UTF-8 pbcopy
```

After saving, reload and check that the last line is the "Not a medical device"
paragraph.

### G2. Health apps declaration

- [ ] Submitted · settles part of #990 · *Monitor and improve → Policy and
  programs → App content → Health apps*

| Question | Answer |
| :-- | :-- |
| Health and fitness features | **Activity and Fitness**; **Nutrition and Weight Management** |
| Medical features, including Medical Device Apps | None |
| Health subjects research | None |
| Use case for the health permissions | Fitness, wellness and coaching |

If it asks for a reason per permission:

```text
READ_EXERCISE: OpenNutriTracker is a calorie and nutrition diary. If the user turns on workout import, the app reads finished exercise sessions (type, time and duration) and adds them to the diary as activities the user can edit or delete, so that the day's calorie goal takes them into account. Read-only. The app does not transmit this data.
```

```text
READ_TOTAL_CALORIES_BURNED: An exercise session in Health Connect has no energy value of its own. The app reads total calories burned only to work out the energy of an imported workout. Read-only. The app does not transmit this data.
```

- [ ] **Data safety: nothing to enter.** The public page was already corrected
  and matches 2.7.0. Only decisions 2 and 3 could add a row.

---

# With the next release

Publish R1 to R3 **before** you submit the build: Google reviews it against the
policy. Until people have the update, the texts describe features they do not
have yet. That is the safer direction.

- [ ] Decision 4 is made and its code change, if any, is in the release.

## iubenda, with the release

### R1. Health data: active calories

- [ ] English
- [ ] German

From
[PR 1855](https://github.com/simonoppowa/OpenNutriTracker/pull/1855).

**Where:** the text from P1. Insert after the paragraph that begins "On Android
it additionally reads" / "Unter Android wird zusätzlich".

```text
On Android you can also allow this Application to read active calories. Some fitness apps report the energy of a workout only in that form. This permission is optional, and the reading is used only for the energy of an imported workout, where it can also take the place of the total.
```

```text
Unter Android können Sie dieser Anwendung zusätzlich erlauben, aktive Kalorien zu lesen. Manche Fitness-Apps geben die Energie eines Trainings nur in dieser Form an. Diese Berechtigung ist freiwillig, und der Wert wird nur für die Energie eines importierten Trainings verwendet, wo er auch an die Stelle des Gesamtwerts treten kann.
```

### R2. AI meal assistance: estimates

- [ ] English
- [ ] German

From
[PR 1747](https://github.com/simonoppowa/OpenNutriTracker/pull/1747).

**Where:** the text from P2. Insert after the paragraph that begins "When you
use the feature" / "Wenn Sie die Funktion nutzen".

```text
If none of the food databases has a food from your meal, this Application sends its name and amount to the same provider in a second request, so that the model can estimate its energy, carbohydrates, fat and protein. The photo is not sent again. The estimate is marked as such and is logged only if you accept it.
```

```text
Wenn keine der Lebensmitteldatenbanken ein Lebensmittel aus Ihrer Mahlzeit enthält, sendet diese Anwendung dessen Namen und Menge in einer zweiten Anfrage an denselben Anbieter, damit das Modell Energie, Kohlenhydrate, Fett und Eiweiß schätzen kann. Das Foto wird nicht erneut gesendet. Die Schätzung ist als solche gekennzeichnet und wird nur eingetragen, wenn Sie sie annehmen.
```

### R3. Daily totals and automatic export

- [ ] English
- [ ] German

From
[PR 1798](https://github.com/simonoppowa/OpenNutriTracker/pull/1798) and
[PR 1789](https://github.com/simonoppowa/OpenNutriTracker/pull/1789).

**Where:** new custom service under *Access to third-party accounts* / *Zugriff
auf Profile von Drittanbietern*. Name: **Daily totals and automatic export (your
own destination)** / **Tageswerte und automatischer Export (eigenes Ziel)**.

<details><summary>English</summary>

```text
Both features are off until you turn them on in Settings, separately for each profile.

Daily totals: This Application can send the totals of a day to an address you enter. It sends the date, the time at which your diary day starts, the energy, carbohydrates, fat and protein you ate, your goals for each of them, and the water you logged. Unless you set them yourself, the goals are worked out from data such as your weight, height, age and activity level. Food names, your profile name, body data such as your weight, and identifiers are not sent. Workouts imported from Health Connect or Apple Health are left out of the goals. If you entered a secret, it is sent with every request. As with any request over a network, the server also sees your IP address.

The totals are sent when you turn the feature on, when you press "Send now", and after a change to today or one of the six days before. If you have several profiles, they are also sent when the app starts and when you switch profiles. If sending fails, the app tries again, also when you leave or reopen it. Nothing is sent while the app is closed.

Whoever runs the server at that address receives the totals and can keep them. The Owner of this Application does not know the address and receives nothing. An unencrypted address (http) is accepted only within a private network, where others could read the totals and the secret.

The address and the secret are held in your device's own secure credential store. Turning the feature off, or resetting or deleting the profile, removes them from your device. What the server has already received stays there.

Automatic export (Android only): This Application can keep a copy of your data as a file in a folder you choose. The file is not encrypted. It contains your diary, activities including imported workouts, weight, waist and body fat history, recipes, custom meals, favourites, your own trackers, goal settings and photos. This Application does not send the file anywhere. If the folder belongs to an app that synchronises or uploads files, that app handles the copy under its own terms. The file stays in the folder when you turn the feature off.

Personal Data processed: the daily totals and goals listed above; IP address; for the export, the data in the file.

Place of processing: wherever the server or folder you chose is located.
```

</details>

<details><summary>German</summary>

```text
Beide Funktionen sind deaktiviert, bis Sie sie in den Einstellungen einschalten, und zwar für jedes Profil einzeln.

Tageswerte: Diese Anwendung kann die Summen eines Tages an eine Adresse senden, die Sie eintragen. Gesendet werden das Datum, die Uhrzeit, zu der Ihr Tagebuchtag beginnt, die gegessene Energie, Kohlenhydrate, Fett und Eiweiß, Ihre Ziele dafür und das eingetragene Wasser. Sofern Sie die Ziele nicht selbst festlegen, werden sie aus Angaben wie Gewicht, Größe, Alter und Aktivitätsniveau berechnet. Namen von Lebensmitteln, Ihr Profilname, Körperdaten wie Ihr Gewicht und Kennungen werden nicht gesendet. Aus Health Connect oder Apple Health importierte Trainings sind aus den Zielen herausgerechnet. Haben Sie ein Geheimnis eingetragen, wird es mit jeder Anfrage gesendet. Wie bei jeder Anfrage über ein Netzwerk sieht der Server außerdem Ihre IP-Adresse.

Die Werte werden gesendet, wenn Sie die Funktion einschalten, wenn Sie das Senden selbst auslösen und nach einer Änderung am heutigen Tag oder an einem der sechs Tage davor. Haben Sie mehrere Profile, werden sie auch beim Start der App und beim Wechsel des Profils gesendet. Schlägt das Senden fehl, versucht die App es erneut, auch wenn Sie sie verlassen oder wieder öffnen. Solange die App geschlossen ist, wird nichts gesendet.

Wer den Server unter dieser Adresse betreibt, erhält die Werte und kann sie aufbewahren. Der Anbieter dieser Anwendung kennt die Adresse nicht und erhält nichts. Eine unverschlüsselte Adresse (http) wird nur innerhalb eines privaten Netzwerks akzeptiert; andere könnten dort die Werte und das Geheimnis mitlesen.

Die Adresse und das Geheimnis werden im sicheren Anmeldedatenspeicher Ihres Geräts aufbewahrt. Wenn Sie die Funktion ausschalten oder das Profil zurücksetzen oder löschen, werden sie von Ihrem Gerät entfernt. Was der Server bereits erhalten hat, bleibt dort.

Automatischer Export (nur Android): Diese Anwendung kann eine Kopie Ihrer Daten als Datei in einem Ordner aktuell halten, den Sie auswählen. Die Datei ist nicht verschlüsselt. Sie enthält Ihr Tagebuch, Ihre Aktivitäten einschließlich importierter Trainings, den Verlauf von Gewicht, Taillenumfang und Körperfett, Rezepte, eigene Mahlzeiten, Favoriten, eigene Tracker, Zieleinstellungen und Fotos. Diese Anwendung sendet die Datei nirgendwohin. Gehört der Ordner zu einer App, die Dateien synchronisiert oder hochlädt, verarbeitet diese App die Kopie zu ihren eigenen Bedingungen. Die Datei bleibt im Ordner, wenn Sie die Funktion ausschalten.

Verarbeitete personenbezogene Daten: die oben genannten Tageswerte und Ziele; IP-Adresse; beim Export die Daten in der Datei.

Ort der Verarbeitung: dort, wo sich der von Ihnen gewählte Server oder Ordner befindet.
```

</details>

**No text needed:** waist and body fat logs
([PR 1797](https://github.com/simonoppowa/OpenNutriTracker/pull/1797),
[PR 1820](https://github.com/simonoppowa/OpenNutriTracker/pull/1820)) stay on
the device apart from exports, which R3 covers. The iOS reader for active energy
([PR 1829](https://github.com/simonoppowa/OpenNutriTracker/pull/1829)) is merged
but nothing in the app uses it yet. Before a release that has its switch, follow
[`active-energy-goal.md`](active-energy-goal.md).

## R4. Play Console

- [ ] **Health apps declaration:** add the third permission. Settles part of
  #990.

```text
READ_ACTIVE_CALORIES_BURNED: Some fitness apps write the energy of a workout to Health Connect only as active calories. If the user allows it, the app reads active calories to work out the energy of an imported workout, also in place of the total where that fits better. The permission is optional and the value is used only for imported workouts. Read-only. The app does not transmit this data.
```

- [ ] **Full description:** correct the file first, then paste it. In
  `fastlane/metadata/android/en-US/full_description.txt` on `develop`, change
  these five passages (3991 of 4000 characters afterwards):

| Now | Change to |
| :-- | :-- |
| No subscriptions, purchases or ads. | No ads, no paywall. Tips optional. |
| Crash reporting is opt-in. | Crash reports, and daily totals sent to an address you enter, are opt-in. |
| sixteen built-in presets | seventeen built-in presets |
| Switch between 7, 30 and 90 days, or up to ten years. | 7, 30 or 90 days, up to ten years. |
| with per-meal kcal targets (several presets or a custom share) | with per-meal kcal targets |

- [ ] **Data safety:** nothing to enter with the recommended answer to
  decision 5. "Encrypted in transit" stays *Yes* on the same reasoning as for
  the AI server. If Google answers #816 differently, change that answer and add the daily totals.
- [ ] **Reporting AI answers:** open question from PR 1747. Google asks apps with
  AI-generated content for a way to report it inside the app, and this app has
  none. *Recommended:* settle this before the release. Details:
  [`ai-legal-constraints.md`](ai-legal-constraints.md).

## R5. App Store Connect

- [ ] **Description** · settles part of #990. Apple ties it to a new version, so
  it cannot be done today. Paste
  `fastlane/metadata/ios/en-US/description.txt` from `develop` with *sixteen
  colour themes* changed to *seventeen colour themes* and these two paragraphs:

```text
Free to use, nothing to sign up for. There is no paid tier, no advertising, and no sign-in step between installing the app and logging your first meal. Tips are optional and unlock nothing.
```

```text
No account, no sign-in, no analytics, no ads. Your diary, profile, weight, custom meals and recipes are stored on your device in AES-256 encrypted databases; photos you attach are ordinary image files beside them. Food search sends the search term and your language code to rank results. If you turn on AI meal assistance, the text or photo of a meal goes to the provider you chose. If you turn on daily totals, they go to the address you enter. Crash reporting is opt-in.
```

- [ ] **App Privacy:** no change with the recommended answer to decision 5.
- [ ] **Medical device status:** still *No*? The release adds waist and body fat
  logs. As long as they show numbers without tying them to a disease or a
  treatment, the facts in A1 are unchanged.

---

# After the release

- [ ] Both public policy pages show the new date, and `docs/privacy-policy/` was
  refreshed (*Actions → policy-snapshot*).
- [ ] The
  [Play listing](https://play.google.com/store/apps/details?id=com.opennutritracker.ont.opennutritracker)
  and the [App Store page](https://apps.apple.com/app/id6451490901) show the new
  descriptions.
- [ ] The App Store page shows the medical device status and, under App Privacy,
  *Photos or Videos* and *User Content*.
- [ ] Play Console → *Device catalogue*: phones and tablets without a microphone
  are still supported
  ([PR 1586](https://github.com/simonoppowa/OpenNutriTracker/pull/1586)).
- [ ] The six issues are closed, see [below](#when-each-issue-can-be-closed).

# Only after this PR is merged and released

Do not paste any of this yet. All of these were open on 30 December 2026.

| PR | What changes |
| :-- | :-- |
| [1979](https://github.com/simonoppowa/OpenNutriTracker/pull/1979) recipes from your own Mealie server | New policy text, below. New destination in `play-data-safety.md`; check the iOS local network wording. |
| [1971](https://github.com/simonoppowa/OpenNutriTracker/pull/1971) automatic export on iOS | In R3, delete "(Android only)" / "(nur Android)". |
| [1825](https://github.com/simonoppowa/OpenNutriTracker/pull/1825) write weight to the health stores | "Read-only" in P1 becomes false. Policy and the Play declaration (`WRITE_WEIGHT`) come **before** the build. |
| [1538](https://github.com/simonoppowa/OpenNutriTracker/pull/1538), [1393](https://github.com/simonoppowa/OpenNutriTracker/pull/1393) write meals and water to the health stores | Same as 1825, with `WRITE_NUTRITION` and, in 1538, `WRITE_HYDRATION`. |
| [1296](https://github.com/simonoppowa/OpenNutriTracker/pull/1296) import weight | P1 and the Play declaration must name weight (`READ_WEIGHT`). |
| [1742](https://github.com/simonoppowa/OpenNutriTracker/pull/1742) photo links in recipe files | New text: after you agree, the servers named in the question, and any they redirect to, receive your IP address and the app's name. |
| [1593](https://github.com/simonoppowa/OpenNutriTracker/pull/1593) offline food database | New destination: GitHub, for the download. |
| [1595](https://github.com/simonoppowa/OpenNutriTracker/pull/1595), [1613](https://github.com/simonoppowa/OpenNutriTracker/pull/1613), [1664](https://github.com/simonoppowa/OpenNutriTracker/pull/1664), [1682](https://github.com/simonoppowa/OpenNutriTracker/pull/1682) AI changes | P2 must say what else is sent: candidate foods, names of saved recipes, a note with the photo, or a photo from the gallery. |
| [1680](https://github.com/simonoppowa/OpenNutriTracker/pull/1680) medications | Opens A1 and G2 again: Google lists *Medication and Treatment Management* as a medical feature. |

Text proposed in PR 1979, English only so far:

```text
If you connect your own Mealie server, the app contacts the address you entered when you test the connection, open or search the recipe list, or open a recipe. It sends your API token, your search text and which recipe you open. It sends nothing from your diary or profile. Address and token are kept in your device's secure storage until you remove them, reset the profile or delete it.
```

AI activity logging
([#1757](https://github.com/simonoppowa/OpenNutriTracker/issues/1757)) had no
open PR on that date. Its PR may bring its own policy sentence.

# When each issue can be closed

| Issue | Close it when |
| :-- | :-- |
| #1081 | A1 is saved |
| #1127 | P1 is live in both languages |
| #915 | P1 is live in both languages. Its original text has been live since August |
| #919 | P2 is live in both languages. Findings 4, 5 and 6 are already live, finding 3 needs no text |
| #920 | P2 and P3 are live in both languages. Finding 11 is live; 14 and 17 need nothing |
| #990 | A2, G1 and G2 are done, and R4 and R5 with the release |

# Sources

All read on 30 December 2026.

- Apple, [news of 26 March 2026](https://developer.apple.com/news/?id=nyqbfz1y):
  regions, criteria, "early 2027".
- Apple, [upcoming requirements](https://developer.apple.com/news/upcoming-requirements/):
  does not list this requirement, so no date there either.
- Apple, [Declare regulated medical device status](https://developer.apple.com/help/app-store-connect/manage-app-information/declare-regulated-medical-device-status):
  menu path, questions, role.
- Apple, [App privacy details](https://developer.apple.com/app-store/app-privacy-details/)
  and [Manage app privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy).
- Google, [Health apps declaration](https://support.google.com/googleplay/android-developer/answer/14738291),
  [Android health permissions](https://support.google.com/googleplay/android-developer/answer/12991134)
  and [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469).
- The public policy ([English](https://www.iubenda.com/privacy-policy/53501884),
  [German](https://www.iubenda.com/privacy-policy/53922100)), Play listing, Play
  Data safety page and App Store page.
