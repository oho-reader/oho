# Set up and verify development

Run commands from the repository root. Use PowerShell for the script examples.

## Prepare the environment

1. Install Flutter with a bundled Dart SDK that satisfies `environment.sdk` in [pubspec.yaml](../pubspec.yaml).
2. Install the Android SDK and configure an Android device or emulator. To build or run iOS, use macOS with Xcode and the required signing configuration.
3. Check the toolchain:

	```powershell
	flutter --version
	flutter doctor
	```

4. Install the locked dependencies:

	```powershell
	flutter pub get --enforce-lockfile
	```

Do not upgrade dependencies or change version fields as part of unrelated work.

## Run the app

1. List available devices:

	```powershell
	flutter devices
	```

2. Start the app on the chosen device:

	```powershell
	flutter run -d <device-id>
	```

Use an Android or iOS target. Detection of a desktop or browser device does not establish support for that platform.

## Build an unsigned IPA on GitHub

1. Open the repository's **Actions** tab and select **Build unsigned IPA**.
2. Select **Run workflow**, choose the branch, and start the run.
3. After the run succeeds, download the **oho-unsigned-ipa** artifact. Extract `oho-unsigned.ipa` from the downloaded archive.

The workflow builds a Release app on macOS without Apple certificates or provisioning profiles. The IPA must be signed before installation on a device. Artifacts expire after 14 days.

To start the workflow from the command line:

```powershell
	gh workflow run unsigned-ipa.yml --ref main
```

## Check a change

1. Check formatting without writing files:

	```powershell
	dart format --output=none --set-exit-if-changed lib test tool
	```

2. Run static analysis:

	```powershell
	flutter analyze
	```

3. Run all tests:

	```powershell
	./tool/test.ps1
	```

To run one test file, pass its path:

```powershell
	./tool/test.ps1 test/data/repositories/comic_transfer_test.dart
```

[tool/test.ps1](../tool/test.ps1) runs `flutter test` from the repository root, forwards its arguments, and returns its exit code. It does not add test setup. On other shells, use `flutter test` directly.

Source runtime tests use the real JSF native library. On Windows, point JSF at the DLL shipped with the locked dependency before running tests:

```powershell
$configUri = [Uri](Join-Path (Get-Location) '.dart_tool/package_config.json')
$config = Get-Content $configUri.LocalPath -Raw | ConvertFrom-Json
$jsf = $config.packages | Where-Object name -eq 'jsf'
$jsfRoot = [Uri]::new($configUri, $jsf.rootUri)
$env:JSF_LIBRARY_PATH = [Uri]::new([Uri]($jsfRoot.AbsoluteUri.TrimEnd('/') + '/'), 'windows/jsf.dll').LocalPath
./tool/test.ps1
```

On other desktop hosts, set `JSF_LIBRARY_PATH` to a matching JSF native library built for the host. These bridge tests do not replace iOS device verification.

For reader changes, run the session, navigation and presentation checks:

```powershell
	./tool/test.ps1 test/ui/reader test/ui/reading_navigation_test.dart
```

These tests cover progress persistence and lifecycle ordering, but do not establish decoded-image ownership on a device. Also check [Reader lifecycle](reader-lifecycle.md) and verify chapter switching, route exit, and app suspension on a device.

## Verify app lock on devices

Automated lock-state and UI checks:

```powershell
./tool/test.ps1 test/data/repositories/app_lock_test.dart test/ui/app_lock_test.dart
```

On both Android and iOS, verify that the setting starts disabled, enabling/disabling requires system authentication, and cold starts and background returns require fresh authentication. Test cancellation, device-passcode fallback, unavailable credentials, and backgrounding during authentication. Notification shades and system prompts must not trigger authentication loops. Existing routes and downloads must survive locking.

On iOS, inspect the task-switcher preview for blur and check that returning never flashes the previous content. On Android, inspect recents on Android 13+ and an older supported version; ordinary focused foreground screenshots should still work. Check background/foreground transitions during startup and initialization errors as well. iOS native builds and these visual checks require macOS/Xcode and devices; passing Flutter tests does not verify them.

## Regenerate database code

After changing Drift tables or database queries, regenerate the output:

```powershell
	dart run build_runner build
```

Do not edit `lib/data/services/database/database.g.dart` by hand. Drift builder options are in [build.yaml](../build.yaml).

To check generated output without replacing project files, run:

```powershell
	dart run build_runner build --only-check
```

## Work on sources

Keep the `oho-sources` checkout beside this repository, or resolve its location before starting source work. Read its [README](../../oho-sources/README.md), [API reference](../../oho-sources/oho.js), and [template](../../oho-sources/template.js).

Do not duplicate the source contract in this repository or change source version fields.
