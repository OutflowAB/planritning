# App Privacy answers and review notes

## 1. App Privacy (App Store Connect → App Privacy)

These match `SMSkanner.swiftpm/PrivacyInfo.xcprivacy` and the policy at `/integritet`.

**Do you or your third-party partners collect data from this app?** Yes.

| Data type | Where it is in the questionnaire | Linked to the user? | Used for tracking? | Purpose |
|---|---|---|---|---|
| Email Address | Contact Info → Email Address | Yes | No | App Functionality |
| Other User Content | User Content → Other User Content | Yes | No | App Functionality |

Answer **No** to every other category (location, identifiers, usage data, diagnostics, purchases,
contacts and so on). The app has no analytics or advertising code.

Notes for filling it in:
- **Other User Content** is the room scan (walls, doors, windows, a coloured 3D model) sent to
  the web service. Apple has no "scan" category; this is the closest fit.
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
SM Skanner is a companion app for the Redraw web service, used by real-estate brokers at
SkandiaMäklarna to turn a room scan into a floor plan. It scans a room with the iPhone's LiDAR
sensor (Apple RoomPlan) and sends the result to the web service.

ACCOUNTS
Logins are issued by the customer's organisation; the service has no sign-up and no individual
accounts. The app has no purchases. The demo login above is a normal user login for a separate
demo instance of the web service with no customer data.

HOW TO TEST
1. Open the app and tap "Starta skanning". A LiDAR-equipped device (iPhone 12 Pro or later Pro model) is required. On other devices the app shows a message that
   scanning is not supported.
2. Walk slowly around a room, pointing the camera at walls, doors and windows, then tap "Klar".
   The app shows the walls, doors, windows, rooms and area it found.
3. Tap "Skicka till webbappen". Enter the web app address https://planritning.vercel.app, the demo
   email and the demo password, then tap the send button.
4. The plan appears under "Skannare" at https://planritning.vercel.app after logging in with the same
   account.

If you don't have a LiDAR device, a screen recording of steps 1-4 is available at [video-länk]
(or attached).

PERMISSIONS
- Camera: used by RoomPlan to measure the room. The prompt explains this.
- Local network: asked only if a local address is entered as the web app address. It is used for
  testing and is not needed for the demo account.

The app sends nothing until the user taps the send button. There is no advertising, analytics
or tracking.
```

**Contact:** name, phone and email of someone at Outflow AB who can answer during review.

## 4. Before you submit

- Make the demo account, and confirm it receives a scan end to end.
- Record the screen-recording video (step 3 above matters most, since reviewers often have no
  LiDAR device). Host it unlisted or attach it in App Store Connect.
- Check that the web app address works from a normal network and is HTTPS.
