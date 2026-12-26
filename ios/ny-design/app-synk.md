# Appen och webben i synk

En kopia av webbens `docs/app-synk.md` i grenen `ritby-ny-design`, som inte ligger på GitHub. Här står anropen, felkoderna och när en skanning ska skickas om. Swift-koden i originalet är den här grenen, och är därför inte med. Ändras något på webben är det originalet som gäller.

## Grunderna

- **Adress.** `https://planritning.vercel.app` följt av vägarna nedan.
- **Inloggning.** `Authorization: Bearer v1.…`, telefonens egen inloggning som den får när den kopplas. Kakan från `POST /api/auth/login` duger också, för allt utom `/devices/this`. Kommer båda är det telefonens som gäller.
- **Svar** är JSON, utom bilderna. Nya fält kan tillkomma, så strunta i dem du inte känner till.
- **Fel** har alltid en `code` att gå på och en `message` på svenska att visa som den är. Nya koder kan tillkomma; gå då på statusen. Ett svar utan `code` kommer inte från API:t, utan till exempel från ett Wi-Fi som vill att man loggar in.
- **Tider** är hela sekunder i UTC, `2026-12-24T14:39:02Z`. `JSONDecoder` läser dem med `.iso8601`.
- **Id.** En skanning har två: `id`, vårt nummer, och `clientId`, det UUID som appen gav den. Båda duger där det står `{scan}` i en adress. Skriv UUID med stora eller små bokstäver, svaret har små.
- **Oförändrat.** `/me`, `/logo`, `/scans` och `/scans/{scan}` svarar med en `ETag`. Skicka tillbaka den i `If-None-Match`, så blir svaret `304` utan innehåll tills något har ändrats. Något `?since=` med en tid finns inte, för ett nytt namn eller en borttagen skanning syns inte på någon tid.

## Appens anrop

### Koppla telefonen

**Med kontorets konto.** Logga in med `POST /api/auth/login`, som i dag. Skicka sedan det här med kakan som kom:

`POST /api/app/v1/devices`

```json
{
  "installationId": "9C1F0A52-6E0B-4F0E-9D55-0B7B5C1E8A11",
  "name": "iPhone",
  "model": "iPhone 16 Pro",
  "systemVersion": "26.2",
  "appVersion": "1.1"
}
```

**Med en kod.** `POST /api/app/v1/devices/pair` är det enda anropet utan inloggning. Det tar samma uppgifter och koden:

```json
{
  "code": "635811",
  "installationId": "9C1F0A52-6E0B-4F0E-9D55-0B7B5C1E8A11",
  "name": "iPhone",
  "model": "iPhone 16 Pro",
  "systemVersion": "26.2",
  "appVersion": "1.1"
}
```

Skicka `code` om personen skrev siffrorna, eller `secret` om hen skannade QR-koden. QR-koden innehåller en adress, `https://planritning.vercel.app/skannare/koppla#6KfiXJV2H1g8xkUDnVP1bA`, och `secret` är det som står efter `#`.

`installationId` är ett UUID som appen gör en gång och behåller i nyckelringen. Det gör att samma telefon inte blir två på kontoret. Övriga fält är frivilliga och visas under Skannare.

Svaret är detsamma på båda, `201`:

```json
{
  "token": "v1.d14c64f7-d3d2-454c-9a17-545dd10da239.1.1813675349961.A0V0yGHk…",
  "tokenExpiresAt": "2027-06-22T14:42:29Z",
  "phone": {
    "id": "d14c64f7-d3d2-454c-9a17-545dd10da239",
    "mark": "d14c64f7",
    "name": "iPhone",
    "model": "iPhone 16 Pro",
    "systemVersion": "26.2",
    "appVersion": "1.1",
    "connectedAt": "2026-12-24T14:42:29Z",
    "lastSeenAt": "2026-12-24T14:42:29Z",
    "lastSentAt": null,
    "waiting": 0
  },
  "office": { "id": "konto-1", "name": "SkandiaMäklarna" }
}
```

En kod kopplar en telefon och gäller i fem minuter. Försvinner svaret på vägen kan samma telefon fråga en gång till. Kopplas telefonen en gång till slutar den förra inloggningen att gälla. `name` är bara `iPhone` sedan iOS 16, så webben frågar vad telefonen ska heta när den är kopplad. Från och med då är namnet kontorets: `name` läses bara första gången en telefon kopplas och ändrar aldrig det kontoret har skrivit.

Var telefonen inloggad med e-post slutar den inloggningen att gälla på telefonen när svaret kommer: kakan tas bort, så att en telefon som kontoret kopplar bort inte är kvar den vägen.

### Höra av sig

`PUT /api/app/v1/devices/this` när appen öppnas, när en skanning läggs i kön och när kön är tom.

```json
{ "waiting": 2, "appVersion": "1.1", "systemVersion": "26.2" }
```

```json
{
  "phone": { "id": "d14c64f7-d3d2-454c-9a17-545dd10da239", "name": "Annas iPhone", "waiting": 2 },
  "token": null,
  "tokenExpiresAt": "2027-06-22T14:42:29Z"
}
```

(`phone` är hela telefonen, som ovan. Skickas `name` med läses det inte.) `waiting` är hur många skanningar som ligger i kön; kontoret ser siffran. Är `token` inte `null` är det en ny inloggning som ska ersätta den gamla. En inloggning gäller i 180 dagar och byts när det är mindre än 150 kvar, så en telefon som används behöver aldrig kopplas om.

`DELETE /api/app/v1/devices/this` kopplar bort telefonen, för knappen Koppla bort i appen. Svar: `{ "disconnected": "d14c64f7-…" }`.

### Vems konto det är

`GET /api/app/v1/me`

```json
{
  "product": "Ritby",
  "office": {
    "id": "konto-1",
    "name": "SkandiaMäklarna",
    "accent": "#8b7355",
    "logo": {
      "onLight": "/api/app/v1/logo?on=light",
      "onDark": "/api/app/v1/logo?on=dark",
      "width": 2236,
      "height": 437
    }
  },
  "phone": {
    "id": "d14c64f7-d3d2-454c-9a17-545dd10da239",
    "mark": "d14c64f7",
    "name": "Annas iPhone",
    "connectedAt": "2026-12-24T14:42:29Z"
  },
  "loginExpiresAt": "2027-06-22T14:42:29Z",
  "limits": { "scanBytes": 4000000 }
}
```

`phone` och `loginExpiresAt` är `null` med e-postinloggning. `name` är namnet kontoret har sparat på webben, och `width` och `height` är loggans mått. De kan bli andra när kontoret får en annan logga.

`GET /api/app/v1/logo?on=light` är kontorets egen logga som PNG, genomskinlig och högst 1320 pixlar på den längsta sidan. Den är färdig att visa som den är, så appen ska inte färga den:

- `on=light` är för ljusa ytor och `on=dark` för mörka. Loggan har sina egna färger där de syns. Annars är den i en färg, mörk på ljust och vit på mörkt, eller står på en egen platta med rundade hörn.
- Båda bilderna har samma form, den som `width` och `height` säger. Loggan står alltså stilla när telefonen byter mellan ljust och mörkt.
- Loggor kan vara breda, runda eller höga. Ge den en ruta att rymmas i (`.resizable().scaledToFit()`), inte en fast bredd.
- Har kontoret ingen logga är det namnet, skrivet. Har kontoret inte sparat något än är det loggan som kontot lades upp med: svart, eller vit med `on=dark`.
- Adresserna är alltid desamma. Svaret har en `ETag`, så fråga med `If-None-Match` och behåll bilden när svaret är `304`. `URLSession` gör det av sig själv.

### Skicka en skanning

`PUT /api/app/v1/scans/{scan}`, där `{scan}` är ett UUID som appen gör när skanningen är klar och sedan aldrig byter.

```json
{
  "scan": {
    "version": 1,
    "walls": [
      { "start": [0, 0], "end": [5, 0], "thickness": 0.2 },
      { "start": [5, 0], "end": [5, 4], "unseen": true },
      { "start": [5, 4], "end": [0, 4] },
      { "start": [0, 4], "end": [0, 0] }
    ],
    "doors": [{ "wall": 0, "offset": 1, "width": 0.9 }, { "wall": 2, "offset": 2, "width": 0.8 }],
    "windows": [],
    "openings": [],
    "rooms": [{ "name": "Rum", "center": [2.5, 2] }],
    "objects": [],
    "outdoors": [
      { "name": "Inglasad balkong", "outline": [[1, 4.3], [4, 4.3], [4, 5.8], [1, 5.8]], "isGlazed": true, "doors": [2] }
    ]
  },
  "name": "Ekvägen 12",
  "floor": "Övervåning",
  "house": { "run": "3f9a1c2e77b0", "level": 51 },
  "waiting": 1
}
```

`scan` är samma JSON som `ScanPlan.jsonData()` ger i dag. Allt annat är frivilligt: `roomPlan` och `mesh` som i `WebAppClient.upload`, `name` på högst 120 tecken, `floor` på högst 40, `house`, och `waiting`, hur många som är kvar *efter* den här. Hela anropet får vara högst 4 000 000 byte.

`house` håller ihop våningarna i ett hus. `run` är tolv tecken ur `0123456789abcdef` som appen hittar på när den första våningen skannas och sedan använder för alla våningar i huset. `level` är höjden i huset: 50 för entréplanet, 51 en trappa upp, 49 en trappa ner, och så vidare mellan 0 och 98. Skicka `house` med varje skanning, även när det bara finns en våning, för då kan en till läggas till senare. Ett hus med en enda våning visas som en vanlig plan.

Är hemmet skannat i flera delar som appen har fogat ihop har `scan` golvet från varje del i `floors`, en lista med samma slags ytor som `floor`. Då sätts glasväggar tillbaka i alla delar.

`unseen` på en vägg betyder att ingen har sett den. Skannern mäter ingenting genom glas, så där golvet tar slut utan att en vägg har hittats ställer appen en vägg längs golvets kant och märker den `"unseen": true`. Har mäklaren redan sagt i appen vad som står där skickas svaret i stället, utan märket: en vanlig vägg, en vägg med ett fönster över hela sin längd, eller en vägg med en öppning över hela. En vägg med märket ritas som vägg, och den som gör klar planen får frågan "Skannern såg inget här. Vad är det?" med svaren Fönster, Vägg och Öppet. Saknas väggen helt i skanningen men finns i `floor` eller `floors` sätter webben dit den och frågar på samma sätt.

`outdoors` är det som ligger utanför hemmets väggar: balkonger, inglasade eller inte, och altaner. `name` är högst 40 tecken, till exempel "Balkong", "Inglasad balkong" eller "Altan". `outline` är dess egen kant i meter, minst tre hörn i ordning runt. `isGlazed` är `true` när det är glas runt den, och ritas då med två tunna linjer i stället för en. `doors` är numren på de väggar som har en dörr ut till den och får utelämnas. Kanten ska inte finnas bland `walls`, och balkongen ska inte finnas bland `rooms`, för då blir den ett rum. En balkong har inget golv i ytan.

Skicka alltid `outdoors`, som `[]` när hemmet inte har någon balkong. På den listan ser webben att skanningen kommer från en app som vet vad en balkong är. En skanning utan både `floors`, `outdoors` och `unseen` räknas som en från 1.0, och ritas precis som den alltid har ritats.

En dörr som är bredare än 1,3 meter är ingen dörr med ett enda blad. I en skanning från den nya appen ritas den med tunna linjer, som ett skjutparti eller ett par dörrar. I en från 1.0 är den ett enda blad som förut.

En mätning som inte går att rita tas bort och resten av skanningen är kvar. Bara en skanning som nästan helt saknar väggar nekas.

Svar `201` första gången och `200` alla gånger därefter, med samma `id`:

```json
{
  "scan": {
    "id": 412,
    "clientId": "7b2c4d5e-1111-4222-8333-944455556666",
    "name": "Ekvägen 12",
    "title": "Ekvägen 12",
    "floor": "Övervåning",
    "house": { "run": "3f9a1c2e77b0", "level": 51 },
    "sentAt": "2026-12-24T14:42:30Z",
    "changedAt": null,
    "isChanged": false,
    "isSaved": false,
    "source": "app",
    "phone": "d14c64f7",
    "isMine": true,
    "canDelete": true,
    "thumb": "/api/app/v1/scans/412/sheet?size=thumb&v=18031c24710611b0",
    "sheet": "/api/app/v1/scans/412/sheet?size=full&v=18031c24710611b0",
    "filePath": "generated/blank-app-d14c64f7-7b2c4d5e-1111-4222-8333-944455556666-g3f9a1c2e77b0-f51-n99.png",
    "version": "18031c24710611b0"
  },
  "created": true
}
```

En omsändning ändrar ingenting, inte ens namnet, och rör inte det kontoret har gjort med planen. Har kontoret tagit bort den blir den däremot ny igen.

| Fält | Betyder |
|---|---|
| `name`, `title` | Namnet, oftast adressen. `title` är namnet, eller "Bild 412" när det saknas. |
| `floor` | Våningen, om appen eller kontoret har fyllt i den. |
| `house` | Vilket hus våningen hör till och hur högt upp (`run`, `level`), eller `null`. |
| `sentAt`, `changedAt` | När den kom och när kontoret senast ändrade den, om det är känt. |
| `isChanged`, `isSaved` | Om kontoret har ritat i den, och om den är sparad till Planritningar. |
| `source` | `app` när den kom från appen, `web` för tomma blad och importerade filer. |
| `phone` | Märket (`mark`) på telefonen som skickade den, eller `null` när det gjordes med e-postinloggning. |
| `clientId` | Appens eget id, eller `null` för planer som kom på annat sätt. |
| `isMine`, `canDelete` | Om just den här telefonen skickade den, och om den får ta bort den. |
| `thumb`, `sheet` | Bilder av planen: WebP 640 pixlar bred, och hela bladet som PNG. |
| `filePath`, `version` | För webben. Appen behöver dem inte. |

### Lista skanningarna

`GET /api/app/v1/scans?limit=50` ger kontorets skanningar med den senaste först. `limit` går till 200.

```json
{ "scans": [ { "id": 412, "title": "Ekvägen 12" } ], "total": 73, "next": "363" }
```

(Varje skanning är hel, som ovan.) Finns det fler är `next` inte `null`: hämta nästa sida med `&cursor=363`. Fortsätt tills `next` är `null`, även om en sida är tom, för en plan som just tas emot hoppas över tills den är klar.

Medan listan syns räcker det att fråga var femtonde sekund med `If-None-Match`, och aldrig när appen ligger i bakgrunden. `GET /api/app/v1/scans/{scan}` ger en enda skanning som `{ "scan": … }`, också med `ETag`.

### Bilden

`GET /api/app/v1/scans/{scan}/sheet?size=thumb&v=…`. Använd adresserna i `thumb` och `sheet` som de är. De byts när planen ändras, så en hämtad bild får sparas för alltid. Bilderna kräver inloggningen, och `AsyncImage` kan inte skicka den: hämta dem med `RitbyAPI.picture`.

### Döpa om och ta tillbaka

`PATCH /api/app/v1/scans/{scan}` med `{ "name": "Ekvägen 12 B" }`, `{ "floor": "Källare" }` eller båda svarar `{ "scan": … }`. `null` tar bort namnet, och det som inte skickas med är kvar. En klar plan på kontorets mall får de nya namnen på bladet direkt. Byter ett hus adress skickas det en gång för varje våning.

`DELETE /api/app/v1/scans/{scan}` svarar `{ "deleted": 412 }`. En telefon får ta bort det den själv har skickat, så länge kontoret inte har ändrat eller sparat planen. Visa knappen när `canDelete` är `true`. En telefon som har varit bortkopplad och kopplas igen räknas som ny, så det den skickade tidigare är inte längre dess eget.

### Låna webbens inloggning

`POST /api/app/v1/session` svarar `{ "expiresAt": "2026-12-25T12:00:00Z" }` och sätter kakan `sm_auth_role`, som gäller i en timme. Med den når appen resten av webben: kontorets planritningar, att rita om en gammal ritning, och webbens egna sidor som visas inne i appen. Be om en ny när den gått ut. Kakan ger alltid en vanlig användares rättigheter, och den säger vilken telefon den är lånad till. Den släpper aldrig in någon telefon: `POST /api/app/v1/devices` och `/pairing` svarar `403` på den. En telefon som kopplas bort kan ha kvar sin lånade kaka till planritningarna tills timmen är slut, men kan inte koppla sig igen med den, och kommer inte längre åt kontorets telefoner.

## Webbens anrop

De här använder Skannare och Telefoner på webben. En telefon får `403` på dem med sin egen inloggning, men det är bra att känna till dem när du provar.

Webbens sida Telefoner går att visa i appen med den lånade kakan. Så länge telefonen är kopplad visar den kontorets telefoner, byter namn på dem och kopplar bort dem. Koder får den inga (`403`), och därför säger `GET /devices` då `"isLent": true` och sidan visar inget om koden. En ny telefon kopplas med kontorets konto, eller med en kod från webben. Är telefonen bortkopplad svarar alla tre `401 device_disconnected`, och sidan säger att den inte är kopplad längre. Den går inte till webbens inloggning, inte heller när telefonen har kopplat bort sig själv där.

| Anrop | Gör | Svar |
|---|---|---|
| `POST /api/app/v1/pairing` | tar fram en kod | `201 { "pairing": { "id", "code": "635811", "link": "/skannare/koppla#6Kfi…", "expiresAt", "validForSeconds": 300 } }` |
| `GET /api/app/v1/pairing/{pairing}` | hur det går för koden | `{ "status": "waiting", "expiresAt", "phone": null }`, där `status` är `waiting`, `locked` (för många gissningar, bara QR-koden gäller), `connected` eller `expired` |
| `DELETE /api/app/v1/pairing/{pairing}` | tar tillbaka koden | `{ "ok": true }` |
| `GET /api/app/v1/devices` | kontorets telefoner | `{ "canPair": true, "phones": [ … ] }`, med `ETag` |
| `PATCH /api/app/v1/devices/{device}` | `{ "name": "Annas iPhone" }` | `{ "phone": … }` |
| `DELETE /api/app/v1/devices/{device}` | kopplar bort en telefon | `{ "disconnected": "d14c64f7-…" }` |

## Felkoder

```json
{ "code": "in_progress", "message": "Skanningen tas redan emot. Försök igen om en liten stund." }
```

| Kod | Status | När | Vad appen gör |
|---|---|---|---|
| `unauthenticated` | 401 | Inloggningen saknas eller är inte vår | Glömmer inloggningen, behåller kön, visar inloggningen |
| `token_expired` | 401 | Telefonen har inte hörts av på 180 dagar | Samma |
| `device_disconnected` | 401 | Kontoret har kopplat bort telefonen, eller så är inloggningen från en tidigare koppling | Samma |
| `forbidden` | 403 | Någon annans skanning, eller ett av webbens anrop | Visar `message` |
| `not_found` | 404 | Skanningen är borttagen | Tar bort den ur sin lista |
| `invalid_request` | 400 | Något i anropet är fel skrivet | Ett fel i appen |
| `invalid_scan` | 400 | Skanningen går inte att läsa, till exempel för att väggar saknas eller måtten är orimliga (över 1 000 meter eller fler än 1 000 väggar) | Skickar inte om. Visar `message` och erbjuder Dela som fil |
| `too_large` | 413 | Mer än 4 000 000 byte | Skickar utan `roomPlan` |
| `code_invalid` | 400 | Koden är fel, använd, för gammal eller återtagen | Visar `message` |
| `too_many_attempts` | 429 | Någon har gissat fel åtta gånger, så siffrorna är låsta | Visar `message`. QR-koden fungerar ändå |
| `in_progress` | 409 | Skanningen håller på att tas emot | Väntar enligt `Retry-After` och skickar samma igen |
| `already_changed` | 409 | Kontoret har ändrat eller sparat planen | Visar `message` |
| `pairing_unavailable` | 503 | Databasändringen är inte körd | Går vidare med e-postinloggningen som den är |
| `unavailable` | 503 | Databasen svarar inte just nu | Väntar enligt `Retry-After` och försöker igen. Behåller inloggningen |
| `server_error` | 500 | Något gick fel hos oss | Försöker igen, med längre paus för varje gång |

## När en skanning ska skickas om

Regeln är att en skanning lämnar telefonen först när ett svar som går att läsa har kommit. Allt oklart skickas igen med samma id.

| Det som hände | Kön |
|---|---|
| `200` eller `201`, och svaret går att läsa som en skanning | Ta bort filen |
| Inget nät, tidsgräns, `409 in_progress`, `429`, `5xx`, eller ett svar som inte är vårt | Behåll. Försök igen efter 5, 15, 45 sekunder och så vidare upp till 5 minuter, eller senare om `Retry-After` säger det. Försök direkt när appen öppnas eller nätet är tillbaka |
| `401` | Behåll allt. Visa inloggningen. Kön töms av sig själv när telefonen är kopplad |
| `400 invalid_scan`, `400 invalid_request`, `413` | Lägg åt sidan med felet, och gå vidare till nästa |

