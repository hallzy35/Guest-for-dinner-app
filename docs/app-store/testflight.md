# TestFlight

## Beta App Description (for testers)
Done Like Dinner helps you host: guests’ allergies and favourites, the dinners you’ve given and what you served, and a recipe book shared with the whole family.

## Feedback email
Use the email address on your Apple developer account.

## What to Test
Paste `whats-new.txt` (the upload workflow sends it automatically with each build).

## Internal vs external testers
- **External testers (recommended for the family).** Up to 10,000, invited by email or a public link, and they need nothing but an Apple Account and the TestFlight app. The first build of each version goes through a short Beta App Review (usually under a day); later builds usually go straight out. Set the repository variable `TESTFLIGHT_GROUPS` to the group’s name to send each upload to it automatically.
- **Internal testers.** Up to 100 people who are users on your App Store Connect team (Users and Access, with “Access to TestFlight” ticked). Builds arrive within minutes with no review, but each person can also see the app in App Store Connect. Handy for yourself; overkill for the family.

TestFlight builds expire after 90 days, so upload a new one at least every three months.
