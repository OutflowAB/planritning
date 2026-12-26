# App Store listing: Ritby

Fill these into App Store Connect → the app → App Store tab. Swedish is the primary language;
English is optional. Limits are Apple's.

## Swedish (primary)

**Namn** (max 30): `Ritby`

**Undertitel** (max 30): `Från bostad till planritning`

**Kampanjtext** (max 170, kan ändras utan ny granskning):
`Skanna en bostad eller fota en gammal ritning. Planen ligger på kontorets datorer när du är tillbaka.`

**Beskrivning** (max 4000):

```
Skanna en bostad, eller fota den gamla ritningen. Planen ligger på ett rent ark med adressen på, och på kontorets datorer när du är tillbaka.

SKANNA EN BOSTAD
1. Tryck på Starta skanning och gå långsamt längs väggarna. Få med dörrar och fönster.
2. Tryck på Klar. Planen kommer upp på sitt ark, med ett förslag på adressen.
3. Tryck på Spara. Är nätet borta ligger den kvar i telefonen och går iväg av sig själv.

GÖR OM EN GAMMAL RITNING
1. Fota ritningen, eller välj en bild eller PDF som du redan har.
2. Appen rätar upp pappret och säger till om bilden är suddig, mörk eller avklippt.
3. Jämför den nya planen med den gamla, och godkänn den.

ALLT PÅ ETT STÄLLE
Kontorets planritningar finns i appen. Sök på adressen, dela som PDF eller bild och bläddra mellan våningarna.

DET HÄR BEHÖVER DU
• En iPhone med iOS 17 eller senare. För att skanna behövs LiDAR, som finns i iPhone 12 Pro och senare Pro-modeller.
• Samma inloggning som på webben. Den får du av ditt kontor.

INTEGRITET
Skanningen går till ditt kontor först när du har tryckt på Spara. En gammal ritning ritas om med hjälp av en extern AI-tjänst, och appen frågar dig innan den första bilden skickas. Platsen används bara medan du skannar, för att föreslå adressen. Appen har varken reklam eller spårning.
```

**Nyckelord** (max 100 tecken, kommaseparerade, utan mellanslag): 
`planritning,skanner,lidar,bostad,mäklare,rumsskanning,3d,mätning,ritning,fastighet,bofakta`

**Kategori:** Primär: Produktivitet. Sekundär: Verktyg (Utilities).

**Support-URL:** `https://planritning.vercel.app/` (krävs; en sida där man kan nå er)

**Integritetspolicy-URL:** `https://planritning.vercel.app/integritet`

**Vad är nytt** (1.1): `Ny design. Fota en gammal ritning och få den omritad. Alla kontorets planritningar finns i appen, adressen kommer med på planen, och skanningar sparas i telefonen när nätet är borta. Appen fungerar nu också på iPhone utan LiDAR.`

**Åldersgräns:** 4+ (inget känsligt innehåll).

**Copyright:** `2026 Outflow AB`

## English (optional second language)

**Name:** `Ritby`
**Subtitle:** `From home to floor plan`
**Promotional text:** `Scan a home or photograph an old drawing. The plan is on the office's computers when you are back.`

**Description:**

```
Scan a home, or photograph the old drawing. The plan is on a clean sheet with the address on it, and on the office's computers when you are back.

SCAN A HOME
1. Tap Starta skanning and walk slowly along the walls. Include doors and windows.
2. Tap Klar. The plan comes up on its sheet, with a suggested address.
3. Tap Spara. Without a network it stays on the phone and goes by itself later.

REDRAW AN OLD DRAWING
1. Photograph the drawing, or choose a picture or PDF that you already have.
2. The app straightens the paper and tells you if the picture is blurred, dark or cut off.
3. Compare the new plan with the old one, and approve it.

EVERYTHING IN ONE PLACE
The office's floor plans are in the app. Search by address, share as PDF or picture, and leaf through the floors.

WHAT YOU NEED
• An iPhone with iOS 17 or later. Scanning needs LiDAR, which iPhone 12 Pro and later Pro models have.
• The same login as on the web, provided by your office. The app itself is in Swedish.

PRIVACY
A scan goes to your office only when you have tapped Spara. An old drawing is redrawn with the help of an external AI service, and the app asks you before the first picture is sent. The location is only used while you scan, to suggest the address. The app has no advertising and no tracking.
```

**Keywords:** `floor plan,scanner,lidar,real estate,broker,room scan,3d,measure,redraw,property`

## Screenshots (6.9")

Take 5 on a real LiDAR iPhone, in this order: the first page, scanning a room, the finished sheet,
an old drawing beside the new one, the office's plans. No real customer addresses or names visible.

## Before you submit, check

- The device list above matches `RoomCaptureSession.isSupported` on the phones you tested, and the rest has been
  tried on an iPhone without LiDAR. Never add a LiDAR requirement to `UIRequiredDeviceCapabilities`: the App Store
  would then hide the app from every other iPhone.
- The name "Ritby" must be free in the App Store. App Store Connect tells you when you create the
  app. If it is taken, use a variant such as "Ritby Skanner" and rename it in the same places.
- The listing in the store still says "Redraw". The web service is called Ritby too.
- The languages in the store come from the app. With `CFBundleLocalizations` in `Info.plist` it says Swedish.
- SkandiaMäklarna must agree to being named if the text ever mentions them.
- The listing must not mention features the app lacks.
