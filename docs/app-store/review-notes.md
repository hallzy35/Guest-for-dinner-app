# App Review notes and privacy answers

## Notes for the reviewer (App Review Information › Notes)
Done Like Dinner is a dinner-party planner. No sign-in is needed: it uses the device’s iCloud account.

To try it quickly: tap Continue twice, enter any first name and tap Start planning. Then Recipes › ＋ to add a recipe, Guests › ＋ to add a guest with an allergy (e.g. “nuts”), and Dinners › ＋ to plan a dinner with that guest and a dish containing nuts; a red allergy warning appears.

Shared recipes (user-generated content): recipes are shared only with other users of this small family app. Each recipe shows the first name of the person who added it, and only they can edit or remove it. Anyone can report a problem with a recipe from the support page; the developer can remove any recipe from the public iCloud database in CloudKit Console.

## App Privacy questionnaire (App Store Connect › App Privacy)
- Do you or your third-party partners collect data from this app? **Yes**, only because shared recipes are stored in the app’s public iCloud database:
  - **User Content › Other User Content**: recipes and the first name shown on them. Used for **App Functionality**. **Not linked** to the user’s identity. **Not used for tracking**.
- Everything else (guests, allergies, dinners) is stored in the user’s private iCloud database, which the developer can’t access. Apple’s guidance is that this isn’t “collected” by the developer.
- No tracking, no third-party SDKs, no analytics.

## Export compliance
The app uses only Apple’s built-in encryption (HTTPS, iCloud). `ITSAppUsesNonExemptEncryption` is set to NO in the app, so App Store Connect won’t ask.
