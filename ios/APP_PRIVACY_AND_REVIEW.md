# App Privacy answers and review notes

## 1. App Privacy (App Store Connect → App Privacy)

These match `Ritby.swiftpm/PrivacyInfo.xcprivacy` and the policy at `/integritet`.

**Do you or your third-party partners collect data from this app?** Yes.

| Data type | Where it is in the questionnaire | Linked to the user? | Used for tracking? | Purpose |
|---|---|---|---|---|
| Email Address | Contact Info → Email Address | Yes | No | App Functionality |
| Other User Content | User Content → Other User Content | Yes | No | App Functionality |
| Environment Scanning | Surroundings → Environment Scanning | Yes | No | App Functionality |
| Precise Location | Location → Precise Location | Yes | No | App Functionality |
| Photos or Videos | User Content → Photos or Videos | Yes | No | App Functionality |
| Device ID | Identifiers → Device ID | Yes | No | App Functionality |

Answer **No** to every other category (usage data, diagnostics, purchases, contacts and so on). The app has no analytics or advertising code.

Notes for filling it in:
- **Environment Scanning** is the room scan (walls, doors, windows), sent to the web service.
- **Other User Content** is the address that will stand on the plan.
- **Device ID** is an id that the app makes for itself, so that the office sees which phones are
  connected and the same scan never becomes two plans.
- **Precise Location:** the app asks where the phone is while a scan is going on, and asks Apple's maps
  for the address there. The coordinates are not sent to us and not kept, but the suggested address is
  sent together with the scan, and it says where the phone was. Declaring it is the safe answer.
- **Tracking:** answer No. Nothing is shared with data brokers or used for advertising.
- The password is sent only to log in and is not a listed data type, so it isn't declared.
- Supabase and OpenAI process data for you. Apple counts that as your own collection, which
  the rows above already cover.
- Camera frames and LiDAR readings are processed on the phone and only leave it as the scan the
  user chooses to send.
- **Photos or Videos** is the picture of an old drawing that the user has drawn again. It is sent when
  the user taps the button for it, and the web service draws the new plan from it.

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
   The app shows the plan and keeps the scan on the phone. Tap the address to change it.
4. Tap "Spara". The plan lies among the others under "Planritningar". Open "Konto", enter the demo email
   and the demo password and tap "Logga in". The plan is then sent by itself.
5. The plan appears under "Skannare" at https://planritning.vercel.app after logging in with the same
   account.

If you don't have a LiDAR device, a screen recording of steps 1-5 is available at [video-länk]
(or attached).

PERMISSIONS
- Camera: used by RoomPlan to measure the room, to photograph an old floor plan, and to read the QR code that signs a phone in without
  a password ("Skanna koden i stället").
- Location while using the app: only during a scan, to suggest the home's address. The coordinates are
  not sent to us. The address is, together with the scan, once the user has saved it and is signed in. Without the permission it is typed by
  hand.
- Local network: only in our own development builds.

No scan leaves the phone until the user taps the send button, and an unsent one can be thrown away
under "Planritningar". A phone that is signed in also tells its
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
