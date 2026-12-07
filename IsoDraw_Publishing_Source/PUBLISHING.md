# Publishing IsoDraw

## GitHub

Create the public repository `Aeirthyia/IsoDraw` with the requested description, without initializing a README. Extract this source ZIP, including hidden files, then run `git init`, `git add .`, `git commit -m "Initial IsoDraw source"`, `git branch -M main`, `git remote add origin https://github.com/Aeirthyia/IsoDraw.git`, and `git push -u origin main`. Do not commit signing keys or personal maps. No license has been selected.

In Settings → Pages → Build and deployment choose GitHub Actions. Then Actions → Build IsoDraw → Run workflow. Check all logs and test the web app before publishing a tag. The workflow builds Windows, Linux and web with Godot 4.7-stable and matching templates. A `v*` tag triggers desktop release publishing and web deployment; e.g. `git tag v1.0.0 && git push origin v1.0.0`. The workflow has not been executed here. If the Godot download asset names or runner requirements change, update the workflow accordingly. For Windows icon embedding on Linux, configure rcedit/Wine if required by your Godot version; check the executable icon after building.

## Android (manual signed release)

Install Godot 4.7 export templates, OpenJDK 17 and Android SDK requirements from https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_android.html. In Editor Settings → Export → Android set the SDK paths. Generate a private release signing key with `keytool -genkeypair -v -keystore isodraw-release.keystore -alias isodraw -keyalg RSA -keysize 2048 -validity 10000`. Back up the key securely. In Project → Export → Android configure your release keystore, alias and password, export with debug unchecked, and upload IsoDraw.apk to the release. Never commit the signing credentials. Increment Android version/code for each release. This source includes the Android preset but intentionally does not publish an unsigned/debug APK or create a release key. Android automation can be added after signing credentials are configured as GitHub Actions secrets.

## Acceptance checks

Test the application in Windows, Linux, Android and two separate browser profiles. Draw and save different maps in each profile, reload both independently, export all three formats, import JSON and inspect the ZIP entries. Confirm no network request contains map content. Check web storage warnings, Android native file dialogs and the supplied icon. Existing Isometric Tile Studio saves live in the old app data location; export JSON from the old app and import into IsoDraw to migrate.
