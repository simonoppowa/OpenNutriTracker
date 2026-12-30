# F-Droid recipe

[`com.opennutritracker.ont.opennutritracker.yml`](com.opennutritracker.ont.opennutritracker.yml)
is the draft of what F-Droid needs to build this app. **It has not been
submitted, and `fdroid build` has not run with it yet.** The state of the
submission and the open decisions are in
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

Then replace `https://supabase.invalid` and `PLACEHOLDER` in that file, or leave
them for a build without the Supabase food search. Write the values without
quotes. `.invalid` is a reserved ending that never resolves, so a build with the
placeholders sends search terms to nobody.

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

There is no signing step because `fdroidserver` removes `signingConfig` itself.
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
