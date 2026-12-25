# FaceAttend

Class attendance by hand or by face, for Android and iPhone. Built with Flutter, with an optional campus server and web dashboard.

<p>
<img src="docs/screenshots/admin.png" width="190" alt="Administrator's home">
<img src="docs/screenshots/signins.png" width="190" alt="Student sign-ins by class">
<img src="docs/screenshots/student.png" width="190" alt="A student's own attendance">
<img src="docs/screenshots/alerts.png" width="190" alt="Attendance alerts">
</p>

![Web dashboard](docs/screenshots/dash.png)

All names and records in the pictures and in this repository are samples.

## What it does

- Attendance by hand, in bulk, by teacher scan, or by student self check-in with random head movements
- Face detection and descriptors run on the phone with ONNX Runtime. Photos are not uploaded or saved. On the campus server, matching uses the numbers made from a face.
- A second network looks for photos and screens held in front of the camera
- Student sign-in, with how many classes can still be missed or must be attended
- Reports, alerts, CSV, print and PDF, class reminders, campus area
- Encrypted records on the phone, or on a campus server (Vercel and Turso) with offline drafts and sync

## Status

A student project for a Mobile Application Development course. It started as an Android app in Java and was rebuilt in Flutter. Automated tests cover the rules, screens and server. There has been no formal accuracy trial with real students, and the limit of the photo check is provisional. Do not use it for real attendance without testing, consent and permission.

## Run it

Flutter 3.47 or later:

    flutter pub get
    flutter test
    flutter run

A new installation keeps its records on the device. Sign in as administrator with username `admin` and password `change-me-first`. The app asks for a new password straight away.

For online use, set up the server in [campus/README.md](campus/README.md) and put its address in `CAMPUS` (`MainActivity.kt`) and `campus` (`DeviceBridge.swift`).

## iPhone

`ios` holds the storage, pickers, files, printing and face models in Swift. `.github/workflows/iphone.yml` builds an unsigned `.ipa` on GitHub's Mac and tests it on a simulator. See [docs/IPHONE.md](docs/IPHONE.md) (in Roman Urdu).

## Sign a release

To update an installed FaceAttend app and keep its data, use the key that signed it. Create `android/key.properties`:

    storeFile=C:/path/to/your.keystore
    storePassword=...
    keyAlias=...
    keyPassword=...

Without this file, release builds are signed with the Android debug key and are for testing only.

## Layout

| Folder | Contents |
| --- | --- |
| `lib/domain` | Register, attendance rules, reports, CSV, backup |
| `lib/services` | Local accounts and records, campus server client, native bridge |
| `lib/app` | App state, saving, sync, scanning |
| `lib/face` | Camera frames, face detection, matching, head-turn check |
| `lib/ui` | Screens, sheets and widgets |
| `lib/ui/dormant` | Tools the original contains but never links to |
| `android/app/src/main` | Encrypted storage, pickers, files, printing, face models |

## Tests

`flutter test` runs everything. Tests against the original server are skipped, because its `cloud` folder is not in this repository.
The Java comparison is skipped unless `FACEATTEND_JAVA` (path of java) and `FACEATTEND_CLASSES`
(compiled `Portal.java`, `CampusServer.java` and `json.jar`) are set.

## Sample timetable

**Administration > Fall 2026 timetable** creates missing teacher accounts with a temporary password and adds their courses and class times. It never changes existing accounts, courses or sessions, so it can be run again after an interruption.

`assets/timetables/fall-2026.json` holds invented teachers, rooms and times (days count from Sunday = 0). Replace it with your own.

## Deleting courses and teachers

- **Course:** Teacher > Course assignments > course > Delete course. Its sessions go too; student profiles stay.
- **Teacher:** Teacher > Delete teacher. On this device the account and records are removed. The campus server has no
  request for removing an account, so there the records are erased and the account stays disabled.

- **Several at once:** Teachers, courses, sessions, course rosters and enrolled faces have **Select** and **Delete all**
  (or **Remove all**). Lists with checkboxes have **Select all** and **Clear all**. Deleting several asks for the word DELETE.
  A search limits what is offered. The campus server has no request for deleting a student from a batch.

Adding the timetable again brings back its deleted courses, except for disabled teachers.

## Photo and video check

Student mode asks for three random head moves and a look straight ahead, all by the same face. The "head turn" teacher
scan asks for one. A flat photo cannot make the moves. It does not stop everything: a live deepfake or a lucky replay
can pass, and the phone, not the server, makes the check. `test/liveness_test.dart` covers it with simulated faces.

## Version 6.4

- **Student sign-in.** The administrator creates sign-ins (Administration, Student sign-ins, or inside a batch). A student sees only their own attendance.
- **Attendance outlook.** Reports, alerts and the student's page say how many classes can still be missed or must be attended, and who is heading below the target.
- **Class reminders** 10 minutes before each class, made on the phone (Settings).
- **Campus area.** With an area set, teachers can take attendance only inside it.
- **Photo check.** A trained network (`assets/models/anti_spoof.onnx`, made by `tool/convert_anti_spoof.py`) looks for photos and screens. Its limit in `lib/domain/trial.dart` is provisional until an accuracy trial has been run.
- **Accuracy trial.** In an open session's menu. It marks nothing.
- **Campus server 5 and web dashboard** in `campus/`. Online, the student sign-in, campus area and real deletion need it. "This device" has them already.
- Smaller APKs and store preparation: `docs/STORE.md`, `docs/PRIVACY.md`.

## Credits

Made by Muhammad Abdullah and Syed Fazal e Abbas. Face models from [face-api](https://github.com/vladmandic/face-api) (MIT) and [Silent-Face-Anti-Spoofing](https://github.com/minivision-ai/Silent-Face-Anti-Spoofing) (Apache-2.0). See `assets/NOTICES.txt`.
