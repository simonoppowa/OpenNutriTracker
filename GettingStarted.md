# Getting started

## Android development with Windows 11

This IDE setup is tested on Windows 11.

For setup first you need the following things:

- Android SDK and Android Emulator
- Flutter
- IDE like Android Studio or VS Code with Flutter Plugin installed.

Use paths for SDKs without spaces and special characters.

### Setup Android SDK and Emulator

1. Download Android Studio from https://developer.android.com/studio and install. Keep "Android Virtual Device" checked. Start Android Studio after installation.

2. Install the Android SDK when asked.

3. After finishing the SDK installation you should the "Welcome to Android Studio" Screen. Click on "More Actions" -> "SDK Manager", switch to "SDK Tools" tab and check "Android SDK Command-line Tools (latest)", click "OK" and install the tools.

4. Check under "More Actions" -> "Virtual Device Manager" if a virtual phone was set up, if not create one, e.g. a Medium Phone with Default Settings.

5. Close Android Studio.

### Setup Flutter SDK

This project uses [FVM](https://fvm.app/) to pin the Flutter version. FVM reads `.fvmrc` in the repo root and installs the correct SDK automatically.

1. Install FVM by following the instructions at [fvm.app/documentation/getting-started/installation](https://fvm.app/documentation/getting-started/installation).

2. In the cloned repository folder, run:

```sh
fvm install
```

This downloads the pinned Flutter version (defined in `.fvmrc`) and creates a `.fvm/flutter_sdk` symlink in the project folder. VS Code picks this up automatically via the `dart.flutterSdkPath` setting in `.vscode/settings.json`.

### Setup the Workspace in Visual Studio Code (VSC)

1. Create a new folder, open the folder in VSC.

2. Configure the Android SDK path for Flutter:

`flutter config --android-sdk "e:\path\to\androidSDK"`

3.⁠ ⁠Clone the repository with git in a VSC terminal (make sure the active folder in the terminal is your created folder from step 1):

`git clone https://github.com/simonoppowa/OpenNutriTracker.git .`

4.⁠ ⁠Create your local environment file from the template:

`cp .env.example .env`

`.env` is gitignored. Edit it to fill in real values (or leave the placeholders for a debug build that doesn't need the live backend — see `docs/supabase-self-hosting.md` for pointing the app at your own Supabase food database).

5.⁠ ⁠Get Dependencies.

`flutter pub get`

6.⁠ ⁠Run Build Runner to generate Files.

`dart run build_runner build`

At the best revert all the visible generated files now, only env.g.dart is needed, it is not checked in because it is in .gitignore.

7.⁠ ⁠Restart VSC, VSC detects now that this is a flutter project. On the Bottom Right "No Device" ist displayed, click on it, then select "Start Medium Phone" on the command Palette on the top. Wait for the phone to boot up.

8. Press F5 to start a debug session (may take a while on the first time). Keep the virtual phone running all the time, just start and stop Debugging.

## macOS and Linux setup

The following steps are shared by the iOS and Android paths below. Contributions should target the `develop` branch; see [CONTRIBUTING.md](CONTRIBUTING.md) for the branch and pull-request rules.

1. Install [FVM](https://fvm.app/) and clone the repository:

```sh
git clone https://github.com/simonoppowa/OpenNutriTracker.git
cd OpenNutriTracker
fvm install
```

2. Create the local environment file and install the pinned Flutter dependencies:

```sh
cp .env.example .env
fvm flutter pub get
```

Edit `.env` if you need live backend credentials. The placeholders are enough for a debug build that does not use those services; see `docs/supabase-self-hosting.md` for a self-hosted food database.

3. Run build_runner:

```sh
fvm dart run build_runner build
```

If your `flutter` and `dart` commands already point at the FVM SDK, the equivalent repository shortcuts are `just install` and `just build`. Review generated changes before committing and do not include unrelated generated files.

### iOS on macOS

1. Install Xcode from the App Store, then run `fvm flutter doctor -v` and resolve any remaining Xcode or CocoaPods issues it reports.

2. Start the iOS simulator:

```sh
open -a Simulator
fvm flutter devices
```

3. Run the app from the repository root:

```sh
fvm flutter run
```

The first iOS build can take several minutes while Flutter builds the app and installs CocoaPods dependencies. If CocoaPods specifically reports a missing `Pods` project, run `cd ios && pod install && cd ..`, then retry.

To run on a physical iPhone, open `ios/Runner.xcworkspace` in Xcode, select the `Runner` target, and choose your development team under **Signing & Capabilities**. Change the bundle identifier if your team cannot use the existing one. Simulator builds do not require signing.

### Android on macOS or Linux

1. Install Android Studio with the Android SDK, Android SDK Command-line Tools, and an emulator image. You can use **More Actions → SDK Manager** and **Virtual Device Manager** as described in the Windows section.

2. Point Flutter at the SDK. The default locations are commonly:

```sh
# macOS
fvm flutter config --android-sdk "$HOME/Library/Android/sdk"

# Linux example
fvm flutter config --android-sdk "$HOME/Android/Sdk"
```

Use the actual SDK path shown in Android Studio if yours differs. Accept the Android licenses and verify the setup:

```sh
fvm flutter doctor --android-licenses
fvm flutter doctor -v
```

3. Create and start a virtual device in Android Studio, or use an existing emulator. Then run:

```sh
fvm flutter devices
fvm flutter run
```

For a physical Android device, enable developer options and USB debugging, connect the device, and accept the debugging prompt before running `fvm flutter run`.
