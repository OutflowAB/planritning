# App Store listing: Ritby

Fill these into App Store Connect → the app → App Store tab. Swedish is the primary language;
English is optional. Limits are Apple's.

## Swedish (primary)

**Namn** (max 30): `Ritby`

**Undertitel** (max 30): `Skanna rum till planritning`

**Kampanjtext** (max 170, kan ändras utan ny granskning):
`Skanna en bostad med iPhonens LiDAR. Planen ligger på kontorets datorer när du är tillbaka.`

**Beskrivning** (max 4000):

```
Skanna en bostad med iPhonens LiDAR-sensor och få planen på ett ark med adressen på. Skicka den till kontoret, så ligger den på datorn.

SÅ FUNGERAR DET
1. Tryck på Starta skanning och gå långsamt längs väggarna. Få med dörrar och fönster.
2. Tryck på Klar. Planen kommer upp på sitt ark, med ett förslag på adressen.
3. Skicka den till kontoret. Är nätet borta sparas den i telefonen och skickas senare.

I Ritby på webben gör du klart planritningen i kontorets egen stil.

DET HÄR BEHÖVER DU
• En iPhone med LiDAR-sensor (iPhone 12 Pro eller senare Pro-modell).
• Samma inloggning som på webben. Den får du av ditt kontor.

INTEGRITET
Skanningen skickas bara när du trycker på knappen. Platsen används bara medan du skannar, för att föreslå adressen. Appen har varken reklam eller spårning.
```

**Nyckelord** (max 100 tecken, kommaseparerade, utan mellanslag): 
`planritning,skanner,lidar,bostad,mäklare,rumsskanning,3d,mätning,ritning,fastighet,roomplan`

**Kategori:** Primär: Produktivitet. Sekundär: Verktyg (Utilities).

**Support-URL:** `https://planritning.vercel.app/` (krävs; en sida där man kan nå er)

**Integritetspolicy-URL:** `https://planritning.vercel.app/integritet`

**Vad är nytt** (1.1): `Ny design. Adressen kommer med på planen, skanningar sparas i telefonen när nätet är borta, och du ser allt kontoret har skannat.`

**Åldersgräns:** 4+ (inget känsligt innehåll).

**Copyright:** `2026 Outflow AB`

## English (optional second language)

**Name:** `Ritby`
**Subtitle:** `Scan rooms into floor plans`
**Promotional text:** `Scan a home with your iPhone's LiDAR. The plan is on the office's computers when you are back.`

**Description:**

```
Scan a home with the iPhone's LiDAR sensor and get the plan on a sheet with the address on it. Send it to the office, and it is there on the computer.

HOW IT WORKS
1. Tap Starta skanning and walk slowly along the walls. Include doors and windows.
2. Tap Klar. The plan comes up on its sheet, with a suggested address.
3. Send it to the office. Without a network it is kept on the phone and sent later.

In Ritby on the web you finish the floor plan in the office's own style.

WHAT YOU NEED
• An iPhone with a LiDAR sensor (iPhone 12 Pro or later Pro models).
• The same login as on the web, provided by your office. The app itself is in Swedish.

PRIVACY
The scan is only sent when you tap the button. The location is only used while you scan, to suggest the address. The app has no advertising and no tracking.
```

**Keywords:** `floor plan,scanner,lidar,real estate,broker,room scan,3d,measure,roomplan,property`

## Screenshots (6.9")

Take 3–5 on a real LiDAR iPhone, in this order: start screen, scanning a room, the finished sheet,
the list of scans, the plan in the web app. No real customer addresses or names visible.

## Before you submit, check

- The device list above matches `RoomCaptureSession.isSupported` on the phones you tested.
- The name "Ritby" must be free in the App Store. App Store Connect tells you when you create the
  app. If it is taken, use a variant such as "Ritby Skanner" and rename it in the same places.
- The listing in the store still says "Redraw". The web service is called Ritby too.
- The languages in the store come from the app. With `CFBundleLocalizations` in `Info.plist` it says Swedish.
- SkandiaMäklarna must agree to being named if the text ever mentions them.
- The listing must not mention features the app lacks.
