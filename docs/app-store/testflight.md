# TestFlight

## Beta App Description (for testers)
Done Like Dinner helps you host: guests’ allergies and favourites, the dinners you’ve given and what you served, and a recipe book shared with the whole family.

## Feedback email
Use the email address on your Apple developer account.

## What to Test
Paste `whats-new.txt` (the upload workflow sends it automatically with each build).

## Internal vs external testers
- **Internal testers** (up to 100, people added to your App Store Connect team as users): builds arrive within minutes, no review. Easiest for a household: add each family member under Users and Access with the “Developer” or “Marketing” role and tick “Access to TestFlight”. Note: internal testers can see the app’s App Store Connect page.
- **External testers** (up to 10,000, invited by email or a public link): the first build goes through a short Beta App Review (usually under a day). After that, new builds of the same version usually go straight out. To send builds to a group automatically, set the repository variable `TESTFLIGHT_GROUPS` to the group name.

TestFlight builds expire after 90 days, so upload a new one at least every three months.
