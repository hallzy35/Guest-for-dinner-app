# Done Like Dinner for iPhone and iPad: plan

Status: written before the build, kept up to date as it lands. The "What Ian does" checklist at the end is the hand-off.

## 1. Goal

A native SwiftUI app for iPhone and iPad that the family installs through TestFlight. It keeps every feature of the web app and adds iCloud sync, a shared family recipe book, cookbook scanning, a widget, menu cards to text to guests, and Siri.

Ian has no Mac, so every build, test, screenshot and upload runs on GitHub Actions macOS runners. The repo is public, so those minutes cost nothing.

## 2. Decisions and the reasons for them

| Decision | Why | Basis |
|---|---|---|
| SwiftUI, iOS/iPadOS 17.0 minimum | Gives `@Observable`, `CKSyncEngine`, interactive widgets, App Intents with parameters, and EventKit's write-only access. iOS 17 runs on the iPhone XS/XR (2018) and newer. | Apple SDK availability |
| Native app, not a web wrapper | Guideline 4.2 rejects thin wrappers. A native app also gets real sync, widgets and Siri. | App Review Guidelines 4.2 |
| **Private data**: guests, events and planning in each person's **private CloudKit database**, synced with `CKSyncEngine` | Each person's guests and calendar stay theirs. CKSyncEngine is Apple's supported sync engine, and it handles push, batching, retries and account changes. | Apple docs, WWDC23 "Sync to iCloud with CKSyncEngine" |
| **Shared data**: recipes in the **public CloudKit database** | Anyone using the app can read recipes. Any signed-in user can add one, and only the person who created a record can change it. That last rule is CloudKit's own `_creator` security role, so the server enforces it, not just the app. | CloudKit security roles |
| Hand-written CloudKit schema (`ios/CloudKit/schema.ckdb`), imported by a workflow with `cktool` | TestFlight builds use the **Production** CloudKit environment, and Production only gets a schema when one is deployed to it. The usual route, running a debug build on a Mac to create the schema, isn't open to Ian. `cktool` runs on the macOS runner instead. | Apple: TestFlight uses Production; `xcrun cktool import-schema` |
| Local store: Codable JSON in the App Group container | It works fully offline, and the widget and Siri intents read the same file. A family's data, even a few thousand records, loads in milliseconds. SwiftData would add a second schema to keep in step with CloudKit and gains nothing at this size. | My judgment |
| Recipes are **soft-deleted** (an `archived` flag) and never hard-deleted | A query on the public database can't see deletions. A flag reaches every device on its next refresh, and other people's past dinners still show the dish name. | CloudKit query semantics |
| Pure logic in a Swift package (`ios/DinnerKit`), ported line for line from `js/logic.js`, with the JS tests ported as XCTest | The same planning check, search, index, merge and import rules, proven by the same cases. It builds on Linux too, so it is tested on every push in seconds. | — |
| XcodeGen `project.yml` instead of a committed `.xcodeproj` | Hand-editing a `.pbxproj` without Xcode is error-prone. XcodeGen generates the project on the runner. | — |
| Signing: Xcode **cloud-managed signing** using the App Store Connect API key (`-allowProvisioningUpdates` plus the key flags), driven by fastlane | There's no `.p12` or provisioning profile to make or renew on a Mac. Apple holds the distribution certificate. The only secrets are the API key's three values. | Xcode 13+ `xcodebuild -authenticationKey*`; fastlane `gym` `xcargs`/`export_xcargs` |
| Simulator screenshots from a UI test, uploaded as a CI artifact | Ian can't run a simulator, so this is how he (and I) see every screen. The same images serve as App Store screenshots. | — |

## 3. Things to know before relying on this

1. **The public database is public to everyone who has the app, not just the family.** That's fine while it's TestFlight-only, because only invited testers have it. If it ever goes on the App Store, recipes need moving to a CloudKit **shared zone** (`CKShare`) owned by one family member. The data model already keeps recipes separate to make that move small. *Fact (CloudKit docs); recommendation is my judgment.*
2. **Siri phrases must include the app's name.** Apple requires it for App Shortcuts. The phrase becomes "Who's coming Saturday in Done Like Dinner?", and "Who's coming Saturday?" on its own can't trigger it. *Fact (App Intents `AppShortcut` phrase rules).*
3. **Family testers are external TestFlight testers.** The first build sent to external testers goes through Beta App Review, usually within a day. Later builds of the same version usually don't. The other route, adding each person as an App Store Connect user so they're internal testers, skips review but gives them access to App Store Connect. External is the right choice. *Fact (TestFlight docs).*
4. **App Store names are unique.** If "Done Like Dinner" is taken when Ian creates the app record, the store name needs a suffix, such as "Done Like Dinner: Host Diary". The name under the home-screen icon can stay "Done Like Dinner". *Fact.*
5. **The web app keeps working but doesn't sync with the iOS app.** Import its backup once, then retire it, to avoid two diverging copies. *Judgment.*
6. **The allergy check is still word matching.** It says so in the app, the Help guide and the App Store text, as the web app does. *Carried over deliberately.*

## 4. Feature map: web app to native

| Web app | Native app |
|---|---|
| Search everything | Search tab with the same ranking (name-prefix first). Also Spotlight-style `.searchable` on lists. |
| Events: plan and record, autosave | Event editor with autosave, guest and dish pickers that create new entries inline, guest briefing cards, the planning check panel, reception and notes per dish, favourite ♥ per dish |
| Planning check (served before, allergy, dislike, favourite) | Same rules (DinnerKit `autocheck`), shown as coloured callouts and as badges on the widget |
| Find dishes for these guests | Plan sheet with "hide served" and "hide clashes" toggles, favourites first (longest since last had at the top) |
| Shopping list with ticks, print, share | Same, with a ShareLink and AirPrint |
| Guests: preferences, favourites, visits, merge, delete | Same |
| Dishes: recipe cards, five index modes, filters, Cards/Index, column sort | Same. Index is a sortable `Table` on iPad and a sort menu on iPhone. Shows who added each recipe. Only the author can edit, and anyone can "Save my own copy". |
| Add one dish, add many (paste or scan), recipe file import | Same, plus **Scan a cookbook page**: VisionKit document camera or a photo, then on-device text recognition, then a recipe draft to review |
| Merge from another device / restore | Replaced by iCloud sync. **Import a web-app backup** merges it in with the web app's own rules. Recipes matching an existing family recipe by name are linked, not duplicated. **Export a backup** in the same JSON format. |
| Add to Calendar (.ics / Google) | EventKit: the system "Add Event" sheet with guests, menu and allergies in the notes (no permission needed), plus "Add all upcoming" (asks for write-only access). Google Calendar link kept. |
| Help guide | Native Help with the same topics, rewritten for the app |
| Light/dark | Follows the system, with Increase Contrast and Dynamic Type supported |
| — | **New**: home/lock screen widget (next dinner, guests, allergy flags) · menu card image to text to guests · Siri and Shortcuts ("Who's coming Saturday…", "What's on the menu…", "Plan a dinner") · onboarding |

## 5. Data model (DinnerKit)

These are the web app's records, so backups round-trip:

- `Guest { id, name, drinks, likes, dislikes[], allergies[], notes, favorites[recipeID], updatedAt }`, private
- `DinnerEvent { id, date "YYYY-MM-DD", time "HH:mm", title, guestIds[], dishes[MenuEntry], beverages, worked, didnt, notes, have[], updatedAt }`, private
- `MenuEntry { dishId, reception "", hit, ok or miss, note }`
- `Recipe` (the web app's dish: every recipe-card field) plus `authorID`, `authorName`, `archived`, `updatedAt`, public

CloudKit record types: `Guest` and `DinnerEvent` live in the private zone `Dinners`. Lists are stored as `LIST<STRING>`, and the menu as a JSON string, so a dinner syncs as one unit. `Recipe` lives in the public default zone, with grants `READ _world`, `CREATE _icloud`, `WRITE _creator`.

Conflicts in the private database: the record with the newer `updatedAt` wins, which is the same rule as the web app's merge.

## 6. Repository layout

```
ios/
  project.yml                 XcodeGen spec (app, widget, tests)
  Config/App.xcconfig         APP_BUNDLE_ID, team, version: the one place to change them
  DinnerKit/                  Swift package: models, logic, parsers, tests (Linux and macOS)
  DoneLikeDinner/             app: App, Store, Sync, Views, Intents, Resources
  DinnerWidgets/              WidgetKit extension
  UITests/                    screenshot tour with sample data
  CloudKit/schema.ckdb        CloudKit schema
  fastlane/                   Fastfile, Appfile
docs/app-store/               listing copy, TestFlight notes, privacy answers, review notes
privacy.html, support.html    served by the existing GitHub Pages deploy (App Store Connect needs both URLs)
.github/workflows/
  ios.yml                     every push: DinnerKit tests (Linux), app build, unit and UI tests, screenshots (macOS)
  testflight.yml              manual or tag: archive, sign, upload to TestFlight
  cloudkit-schema.yml         manual: import schema to the Development environment
```

## 7. Build order

1. DinnerKit port and tests (verified locally in Docker and on CI).
2. Store, persistence and app shell; every screen at feature parity.
3. CloudKit: private sync engine, public recipe sync, account handling, import/export.
4. EventKit, share menu card, scan to recipe.
5. Widget, App Intents and App Shortcuts.
6. Brand: colour system, type, app icon (light, dark, tinted), onboarding, Help.
7. CI: build, test and screenshots on every push; TestFlight lane; schema workflow.
8. App Store and TestFlight copy, privacy policy and support pages.
9. PR with screenshots and the hand-off checklist.

## 8. What Ian does (no Mac needed)

The authoritative step-by-step version is in `ios/README.md`. In short:

1. Finish Apple Developer Program enrolment ($99 USD a year). Note the **Team ID** (developer.apple.com → Membership).
2. Choose the bundle ID, for example `ca.<yourname>.donelikedinner`.
3. At developer.apple.com → Certificates, IDs & Profiles (web):
   - Register the App Group `group.<bundle id>` and the iCloud container `iCloud.<bundle id>`.
   - Register the App ID `<bundle id>` with the iCloud (CloudKit, using that container), App Groups and Push Notifications capabilities.
   - Register the App ID `<bundle id>.widgets` with App Groups.
4. App Store Connect → Apps → ＋ New App, with the bundle ID above. Then fill in the privacy policy URL, support URL and privacy answers from `docs/app-store/`.
5. App Store Connect → Users and Access → Integrations → **App Store Connect API**. Create a key with the **Admin** role, which cloud signing needs, and download the `.p8`, which can only be downloaded once.
6. CloudKit Console (icloud.developer.apple.com) → the container → **Tokens & Keys** → create a **management token**.
7. GitHub → repo Settings → Secrets and variables → Actions:
   - Secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` (the .p8 file, base64-encoded), `CLOUDKIT_MANAGEMENT_TOKEN`
   - Variables: `APPLE_TEAM_ID`, `APP_BUNDLE_ID`
8. Actions → **CloudKit schema** → Run. Then in CloudKit Console → Schema → **Deploy Schema Changes…** to Production.
9. Actions → **TestFlight** → Run. About 20 minutes later the build appears in App Store Connect → TestFlight.
10. TestFlight → External Testing → create the group "Family", add the build, paste the "What to Test" text, and add family members' emails. The first build waits for Beta App Review.
