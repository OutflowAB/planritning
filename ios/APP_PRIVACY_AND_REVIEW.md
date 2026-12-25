# App Privacy answers and review notes

## 1. App Privacy (App Store Connect → App Privacy)

These match `Ritby.swiftpm/PrivacyInfo.xcprivacy` and the policy at `/integritet`.

**Do you or your third-party partners collect data from this app?** Yes.

| Data type | Where it is in the questionnaire | Linked to the user? | Used for tracking? | Purpose |
|---|---|---|---|---|
| Email Address | Contact Info → Email Address | Yes | No | App Functionality |
| Other User Content | User Content → Other User Content | Yes | No | App Functionality |
| Device ID | Identifiers → Device ID | Yes | No | App Functionality |

Answer **No** to every other category (location, usage data, diagnostics, purchases, contacts and
so on). The app has no analytics or advertising code.

Notes for filling it in:
- **Other User Content** is the room scan (walls, doors, windows) and the address that will stand on
  the plan, sent to the web service. Apple now has a category for scans, Surroundings → Environment
  Scanning; see whether it fits better.
- **Device ID** is an id that the app makes for itself, so that the office sees which phones are
  connected and the same scan never becomes two plans.
- **Location:** answer No. The app asks where the phone is while a scan is going on, and asks Apple's
  maps for the address there. The location itself is not sent to us and not kept.
- **Tracking:** answer No. Nothing is shared with data brokers or used for advertising.
- The password is sent only to log in and is not a listed data type, so it isn't declared.
- Supabase and OpenAI process data for you. Apple counts that as your own collection, which
  the two rows above already cover.
- Camera frames and LiDAR readings are processed on the phone and only leave it as the scan the
  user chooses to send. Don't declare Photos or Videos.

**Privacy Policy URL:** `https://planritning.vercel.app/integritet`

## 2. Export compliance

`Info.plist` now sets `ITSAppUsesNonExemptEncryption` to `false` (the app uses only standard
HTTPS), so App Store Connect won't ask on each upload. If you add your own encryption later,
remove that key and answer the question again.

## 3. App Review Information

**Sign-in required:** Yes.

**Username:** `[demo-email]`
**Password:** `[demo-lösenord]`

**Notes** (paste this):

```
Ritby is a companion app for the Ritby web service, used by real-estate brokers at
SkandiaMäklarna to turn a room scan into a floor plan. It scans a room with the iPhone's LiDAR
sensor (Apple RoomPlan) and sends the result to the web service.

ACCOUNTS
Logins are issued by the customer's organisation; the service has no sign-up and no individual
accounts. The app has no purchases. The demo login above is a normal user login for a separate
demo instance of the web service with no customer data.

HOW TO TEST
1. Open the app and tap "Starta skanning". A LiDAR-equipped device (iPhone 12 Pro or later Pro model) is required. On other devices the app shows a message that
   scanning is not supported.
2. The first time, the app asks for the location, to suggest the home's address. Both answers work.
3. Walk slowly around a room, pointing the camera at walls, doors and windows, then tap "Klar".
   The app shows the plan. Tap the address to change it.
4. Tap "Skicka till kontoret". The first time, enter the demo email and the demo password, then tap
   "Logga in och skicka".
5. The plan appears under "Skannare" at https://planritning.vercel.app after logging in with the same
   account.

If you don't have a LiDAR device, a screen recording of steps 1-5 is available at [video-länk]
(or attached).

PERMISSIONS
- Camera: used by RoomPlan to measure the room, and to read the QR code that signs a phone in without
  a password ("Skanna koden i stället").
- Location while using the app: only during a scan, to suggest the home's address. The location is not
  sent to us. Without it the address is typed by hand.
- Local network: only in our own development builds.

No scan leaves the phone until the user taps the send button. A phone that is signed in also tells its
office its name, model, app and system version and how many scans are waiting, when it signs in, when
the app is opened or gets its network back, and when it sends. There is no advertising, analytics or
tracking.
```

**Contact:** name, phone and email of someone at Outflow AB who can answer during review.

## 4. Before you submit

- Make the demo account, and confirm it receives a scan end to end.
- Record the screen-recording video (step 4 above matters most, since reviewers often have no
  LiDAR device). Host it unlisted or attach it in App Store Connect.
- Check that the web app address works from a normal network and is HTTPS.
