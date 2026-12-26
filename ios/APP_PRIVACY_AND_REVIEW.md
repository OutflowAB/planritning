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
  user has saved.
- **Photos or Videos** is the picture of an old floor plan that the user has drawn again. The app asks before
  the first one is sent, and says that an external AI service draws the new plan (App Review Guidelines,
  5.1.2). The answer is kept on the phone, is good for one office, and is taken back when the user signs out.
  Nothing that waits is sent without it.
- **Who the AI company is** is not said in the app, and not in the policy of the new web either: it says "en leverantör
  av AI för bilder" and gives the name to whoever asks. Apple wants it to be clear who gets the pictures (5.1.2), so the
  owner decides before the app is sent in whether the policy names the company.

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
SkandiaMäklarna to make floor plans. It scans a room with the iPhone's LiDAR sensor (Apple
RoomPlan), and it photographs an old paper floor plan and has it drawn again. What it makes is
kept together with the office's other plans on the web service.

ACCOUNTS
Logins are issued by the customer's organisation; the service has no sign-up and no individual
accounts. The app has no purchases. The demo login above is a normal user login for a separate
demo instance of the web service with no customer data.

NO PRO IPHONE IS NEEDED
Scanning a room needs LiDAR (iPhone 12 Pro or a later Pro model). On every other iPhone the app has
no scanning button at all, and its first page is about old floor plans. Everything else is the same.

HOW TO TEST ON ANY IPHONE
1. Open "Konto", tap "Logga in" and sign in with the demo account.
2. On the first page tap "Fota ritningen" (on a Pro: "Fota en gammal ritning") and photograph a floor
   plan, or tap "Välj bild eller PDF" (on a Pro: "Bilder" or "Filer" beside the shutter) and choose one.
   A sample floor plan to use is attached.
3. The first time, the app says that an external AI service draws the plan, and asks. Tap "Godkänn och
   fortsätt". The drawing takes a minute or two. The app may be closed meanwhile.
4. Tap "Godkänn". The plan lies first under "Planritningar", where it can be shared, renamed and compared
   with the old one.

HOW TO TEST SCANNING, ON A PRO IPHONE
1. Tap "Starta skanning". The first time, the app asks for the location, to suggest the home's address.
   Both answers work.
2. Walk slowly around a room, pointing the camera at walls, doors and windows, then tap "Klar". The plan
   comes up on a sheet. Tap the address to change it.
3. Tap "Spara". The plan lies among the others under "Planritningar", and in the web service after logging
   in at https://planritning.vercel.app with the same account.

A screen recording of a scan is available at [video-länk] (or attached).

PERMISSIONS
- Camera: to photograph an old floor plan, to measure a room with RoomPlan, and to read the QR code that
  signs a phone in without a password ("Skanna koden i stället").
- Location while using the app: only during a scan, to suggest the home's address. The coordinates are
  not sent to us. The address is, together with the scan, once the user has saved it and is signed in.
  Without the permission it is typed by hand. A phone without LiDAR is never asked.
- Photos, adding only: when the user chooses to save a plan as a picture. Pictures are chosen with the
  system's own picker, so the app never sees the rest of the library.
- Local network: only in our own development builds.

No scan leaves the phone until the user has tapped "Spara" and is signed in, and one that is still waiting
can be thrown away under "Planritningar". No picture of a drawing leaves it before the user has agreed to
it. Signing out takes that back, and removes the office's plans and every shared file from the phone. A phone
that is signed in also tells its office its name, model, app and system version and how many scans are waiting,
when it signs in, when the app is opened or gets its network back, and when it sends. There is no advertising,
analytics or tracking.
```

**Contact:** name, phone and email of someone at Outflow AB who can answer during review.

## 4. Before you submit

- Make the demo account, and confirm that it receives a scan and a redrawn plan end to end. The demo
  office needs credits enough for the reviewer.
- Attach a sample floor plan that we may show, and a screen recording of a scan. Reviewers often have no
  LiDAR device; everything else they can now try themselves.
- Check that the web app address works from a normal network and is HTTPS.
