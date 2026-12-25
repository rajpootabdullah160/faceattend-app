# Putting FaceAttend in the stores

What the project already does: targets Android 16 (API 36), builds an App Bundle, asks only for the permissions it uses, carries Apple's privacy file and the licences of its networks. What is left needs your own accounts, money and signature.

## Which file for what

| File | Made with | For |
|---|---|---|
| One APK per processor | `flutter build apk --release --split-per-abi` | Sharing directly. Nearly every phone needs `arm64-v8a`. |
| App Bundle (`.aab`) | `flutter build appbundle --release` | Google Play, which sends each phone only its part. |
| `.ipa` | the "iPhone app" workflow on GitHub | Sideloadly. The App Store needs a signed build, see below. |

A split APK has a higher version number than the single large APK of the same version. After installing a split one, keep using split ones.

## Your signing key (once, Android)

Run this yourself and choose the password yourself. Keep the file and password in two safe places: whoever has them can publish updates, and without them you cannot.

```
keytool -genkeypair -v -keystore faceattend-release.jks -alias faceattend -keyalg RSA -keysize 4096 -validity 10000
```

Then create `android/key.properties`, which git ignores:

```
storeFile=C:/path/to/faceattend-release.jks
storePassword=...
keyAlias=faceattend
keyPassword=...
```

A phone with a build signed by the test key must uninstall it before installing one with your key. That deletes the records kept on that phone.

## Google Play

1. Open a developer account at play.google.com/console and pay the fee.
2. A personal account made after 13 November 2023 needs a closed test with at least 12 testers for 14 days in a row before it may publish. An organization account, such as the university's, does not.
3. Create the app and upload the `.aab`. The application ID `edu.faceattend.classroom.quick` can never change afterwards.
4. Publish the privacy policy (`PRIVACY.md`, completed) on a web page and enter its address.
5. Data safety form: names, user IDs, face templates (numbers made from faces) and attendance are collected and linked to a person; precise location is used only while taking attendance and not stored; everything is encrypted on the way; nothing is shared or used for advertising.
6. App access: give the reviewers an account of a test campus with invented students. Never one of the real campus.

## App Store

1. Join the Apple Developer Program, which has a yearly fee, and register the bundle ID.
2. Building for the store needs a Mac or a build service with your certificate. The GitHub workflow makes an unsigned file, which the App Store does not accept.
3. The privacy answers match `ios/Runner/PrivacyInfo.xcprivacy` and the Google list above.

## Before any public release

- Run the accuracy trial (open session, menu, Accuracy trial) with at least 20 people on the phones you will use.
- Get written permission from the university. Face templates are sensitive data, and students need a real choice: manual attendance must stay available.
- Install the new campus server first (`campus/README.md`).
