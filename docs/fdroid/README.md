# F-Droid recipe

[`com.opennutritracker.ont.opennutritracker.yml`](com.opennutritracker.ont.opennutritracker.yml)
is the draft of what F-Droid needs to build this app. **It has not been
submitted, and `fdroid build` has not run with it yet.** The state of the
submission and what has been decided are in
[`fdroid-submission-feasibility.md`](../fdroid-submission-feasibility.md).

It is kept here so that CI notices when the app changes under it. F-Droid reads
only its own copy in [`fdroiddata`](https://gitlab.com/fdroid/fdroiddata). Once
the app is accepted that copy is the one that counts: when the check below makes
you change this file, propose the same change there.

## Fill it in

The version, the commit and the two Supabase values are placeholders. This
writes a recipe for one release tag; it needs a release that contains this
folder, so one after 2.7.0.

```sh
tag=v2.8.0
id=com.opennutritracker.ont.opennutritracker
version=$(git show "$tag:pubspec.yaml" | sed -n 's/^version: //p')
git show "$tag:docs/fdroid/$id.yml" | sed \
  -e "s/0\.0\.0/${version%+*}/" \
  -e "s/ersionCode: 0$/ersionCode: ${version#*+}/" \
  -e "s/commit: 0*$/commit: $(git rev-parse "$tag^{commit}")/" \
  > "../fdroiddata/metadata/$id.yml"
```

Then replace both Supabase placeholders **in that file, never in this
repository's copy**, without quotes around the values:

- `https://supabase.invalid`: the project's URL.
- `PLACEHOLDER`: the key made for F-Droid, see below. It begins with
  `sb_publishable_`.

The recipe also builds with the placeholders, and CI checks it that way, but the
Food tab of such a build finds nothing. `.invalid` is a reserved ending that
never resolves, so it sends search terms to nobody.

### Create the Supabase key

1. In the Supabase dashboard, open the project, then **Settings > API Keys** and
   the tab **Publishable and secret API keys**.
2. If there is a button **Create new API keys**, the project only has the old
   keys. Press it; the old keys keep working.
3. Add a new **publishable** key and name it for F-Droid, for example `fdroid`.
   Do not use the one called `default`.
4. Check that it begins with `sb_publishable_`. Never use a key that begins with
   `sb_secret_`, or the `service_role` key: they get past every protection of
   the database.

The key can be withdrawn without touching the others: Supabase's
[Management API](https://supabase.com/docs/reference/api/v1-delete-project-api-key)
deletes a single key. Its guide describes the same on the dashboard page above,
but only for secret keys, so look for the delete action when you create the key.
Withdrawing it stops the food search in every installed F-Droid version until a
release with a new key is out.

Before the key is public, look at the project's **Security Advisor** once: the
key's only limits are the rights that the database gives the role `anon`.

Supabase documents the steps under
[API keys](https://supabase.com/docs/guides/getting-started/api-keys) and
[Migrating to new API keys](https://supabase.com/docs/guides/getting-started/migrating-to-new-api-keys).

### Try the key before submitting

This has not been tried with a real publishable key. Use a new folder: after a
change to `.env`, `build_runner` keeps the old key in an existing one, and the
test would pass with the wrong key.

1. In this repository:

   ```sh
   git worktree add --detach ../ont-fdroid-key && cd ../ont-fdroid-key
   cp .env.example .env
   ```

2. Put the URL and the new key into that `.env`. It is ignored by git.
3. Start an emulator and run:

   ```sh
   fvm flutter pub get
   fvm dart run build_runner build
   fvm flutter gen-l10n
   fvm flutter run --flavor develop
   ```

4. Add a food, open the **Food** tab and search for `apple raw`, or for any food
   that was not searched on that emulator before, because old results are cached.
   Results with a label such as BLS or FDC mean that the key works. "No results
   found" means that it does not, or that
   the emulator is offline.
5. Remove the folder: `cd - && git worktree remove --force ../ont-fdroid-key`

## What the steps are for

- **Flutter**: F-Droid checks out its own copy and the recipe moves it to the
  version in `.fvmrc`. `ndk` is the one that Flutter version asks for.
- **Play Billing**: one file is removed, `NoTipStore` takes its place, and the
  three store plugins leave `pubspec.yaml`.
- **ML Kit**: `pubspec_overrides.yaml` swaps in the
  [free scanner](../../packages/mobile_scanner_zxing/README.md).
- **`scandelete: .pub-cache`**: some packages bring archives and `.wasm` files
  for their own tests and tools. F-Droid's source scan rejects those, and the
  build does not need them.
- **`UpdateCheckMode: Tags ^v[\d.]+$`**: without the pattern F-Droid would also
  read the `deployed/<build>` tags, which record store uploads, not releases.

F-Droid signs the app with its own key. There is no signing step, because
`fdroidserver` removes `signingConfig` itself, and no `Binaries` or
`AllowedAPKSigningKeys`, which are for apps that their developers sign.

Write each step on one line, and `sed` as `sed -i -e '…' file`: the check reads
the file line by line and also runs with macOS's `sed`.

## The check

`just check_fdroid_scanner`, which CI runs, applies the recipe's own source
changes to a copy of the app and compiles it. It fails when

- a file the recipe removes is gone, or its changes no longer compile,
- a plugin that names Google's proprietary libraries is left in,
- `.env` misses a value that the app reads,
- Flutter asks for another NDK.

It does not build an APK, so it says nothing about Gradle, the output path or
F-Droid's own scanner.

## Try it with `fdroid build`

Nothing has to be installed for this: push the filled-in file to a public fork
of `fdroiddata`, on a branch named after the app id. F-Droid's pipeline then
runs `fdroid lint`, `fdroid rewritemeta`, `fdroid build` and the APK scan.
GitLab may ask a new account for a phone number or a card first. F-Droid says to
give neither and to leave a note in the merge request, so they start it.

Locally it takes Docker, about 2 GB of downloads and 5 GB of disk by F-Droid's
own count, before Flutter:

```sh
git clone --depth=1 https://gitlab.com/fdroid/fdroidserver ~/fdroidserver
```

```sh
docker run --pull=always --rm -itu vagrant --entrypoint /bin/bash --platform linux/amd64 \
  -v ~/fdroiddata:/build:z -v ~/fdroidserver:/home/vagrant/fdroidserver:Z \
  registry.gitlab.com/fdroid/fdroidserver:buildserver-trixie
```

and inside the container:

```sh
. /etc/profile
export PATH="$fdroidserver:$PATH" PYTHONPATH="$fdroidserver"
export JAVA_HOME=$(java -XshowSettings:properties -version 2>&1 >/dev/null | sed -n 's/.*java.home = //p')
cd /build
fdroid lint com.opennutritracker.ont.opennutritracker
fdroid rewritemeta com.opennutritracker.ont.opennutritracker
fdroid build -v com.opennutritracker.ont.opennutritracker
```

These commands follow F-Droid's
[quick start guide](https://f-droid.org/docs/Submitting_to_F-Droid_Quick_Start_Guide/),
with the image its pipeline uses, and have not been tried for this app.
