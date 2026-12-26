# Ritby på iPhone, att granska

Till Rodan. Det här är Antons förslag på hela appen runt din skanning, och på åtta förbättringar av själva skanningen. Allt ligger i en enda gren, `app-ny-design`, som utgår från din senaste commit på `main` (`d9d080c`). Du bestämmer vad som ska med, och du får ändra vad du vill.

Börja här. Det som gäller skanningen står i [SKANNING.md](SKANNING.md).

![Sidorna](bilder.jpg)

**Hur stort det är:** drygt 60 commits och 110 filer. Appen har gått från 1 000 till 17 400 rader Swift, och proven är 3 700 rader till. Läs inte allt. Kör appen först, läs sedan `RoomCaptureScreen`, `ScanParts`, `ScanFlow` och `ScanWalk`, i den ordningen, och därefter det du undrar över. `895cf01` är en halvfärdig commit där listan, omritningen och webbens sidor ligger ihop. Läs dem hellre som de är nu.

## Så är den tänkt

Det man gör ute i en bostad ligger först: skanna, och fota en gammal ritning. Allt annat som webben kan finns också, men längre bak.

- **Skanna.** Ett tryck till kameran. En liten plan växer medan man går. När man är klar ligger planen på sitt ark med adressen på. Där svarar man på vad som finns bakom glaset, ritar en balkong, och lägger till en våning eller ett rum. **Spara**, och den lägger sig bland de andra. Den finns på webben i samma stund, eller så fort det finns nät.
- **Planritningar.** Allt kontoret har, både det som skannats och det som ritats om, med det nyaste först. Dela som PDF eller bild, byt adress, bläddra mellan våningar, jämför med den gamla, redigera, ta bort.
- **Konto.** Kontorets logga, om allt är synkat, credits kvar, och vägen till mallen, kontoret och telefonerna.
- **En gammal ritning** fotas i appen, eller väljs bland bilder och filer. Telefonen hittar pappret, rätar upp det och säger till innan bilden skickas om den är suddig, mörk, sned eller avklippt. "Använd ändå" finns alltid. Medan den ritas går det att stänga appen.

**En iPhone utan LiDAR** får samma app, men första fliken heter **Ny** och handlar om gamla ritningar. Där finns ingen knapp som slutar i ett nej. Telefonen frågas på ett enda ställe, `Workspace.onThisPhone()` i `RitbySetup.swift`.

## Det här var ditt

**Orört:** `RoomPlanExport.swift`, `ScanPlan.swift`, `MeshSummary.swift`, `ScanFiles.swift`, `WebAppClient.swift`, bundle-id, team, versionsnummer och länkflaggan.

**Ändrat eller borta**, jämfört med `main`:

| Fil | Vad som hände | Varför |
| --- | --- | --- |
| `RoomCaptureScreen.swift` | Fyra små tillägg. Anropet på `main` ger samma skanning som förut. | Se SKANNING.md. |
| `ContentView.swift` | Omskriven. Den har de tre flikarna. Kameran och det som följer ligger i `ScanFlow.swift`. | Det finns mer än en sida nu. |
| `ScannerApp.swift` | Omskriven. Sidorna delar en `Workspace`, och kön vaknar med appen. | En sparad skanning ska gå iväg av sig själv. |
| `SendToWebAppView.swift` | Borttagen. `ResultView.swift` har **Spara**, `Outbox.swift` och `Sync.swift` skickar, `SignInView.swift` loggar in. | Ingen ska behöva skicka, eller logga in för varje skanning. |
| `PlanPreview.swift` | Borttagen. `HomeModel.swift` och `HomeDrawing.swift` ritar planen. | Hela hörn, möbler och samma linjer som på webben. |
| `Package.swift` | Texten i frågan om kameran. | Kameran tar också gamla ritningar och läser inloggningskoden. |
| `Info.plist` | Språket svenska, texterna för platsen och för **Spara bild**, och 120 bilder i sekunden. | iOS kräver texterna. Utan språket skriver iOS "Cancel" bland våra svenska ord. |
| `PrivacyInfo.xcprivacy` | Fyra rader till: Environment Scanning, Precise Location, Photos or Videos och Device ID. | Skanningen, den föreslagna adressen, bilderna av gamla ritningar och telefonens eget id skickas till webben. |

## Var resten finns

- `Workspace.swift` håller ihop allt som sidorna delar. `Library.swift` är listan, `PlansView.swift` visar den och `PlanView.swift` en plan.
- `Outbox.swift` är kön på disken, `Sync.swift` skickar den, `RitbyAPI.swift` och `OfficeAPI.swift` är webbens vägar.
- Omritningen är `Redraws.swift` med sidorna `RedrawFlow`, `RedrawWaiting` och `ReviewView`. `PaperCheck.swift` bedömer bilden, med gränserna i `PaperLimits.swift`.
- `WebPageView.swift` och `WebPagePart.swift` visar webbens sidor för mallen, kontoret, telefonerna och ritverktyget.
- `Moments.swift` har de stora rörelserna och det mesta av känslan i handen. Några små ligger kvar vid sin knapp. Den som har slagit på Minska rörelse får lugna övergångar.

## Vad som gäller för det som är sparat

- En klar skanning ligger på disken innan någon har tryckt på något. Den går till det kontor som var inloggat när den skannades. Loggar ett annat in står det "Hör till ett annat kontor", och den ligger kvar. (Dagens webb säger inte vilket kontor det är. Där går den som förut.)
- En gammal ritning skickas aldrig innan man har sagt ja till det. Svaret gäller ett kontor och tas tillbaka när man loggar ut.
- Tappas nätet mitt i en omritning frågar appen webben om den blev klar i stället för att rita en gång till. Omritningar kostar credits.
- När man loggar ut försvinner kontorets planer, loggan och alla delade filer ur telefonen. Det som väntar på att skickas ligger kvar. Installeras appen om är man utloggad.

## Titta på den

```bash
git fetch origin
git switch app-ny-design
open ios/Ritby.swiftpm
```

Kör den på din iPhone som vanligt. `ios/checks.sh` kör femton prov av logiken på din Mac, utan telefon och utan server: kön, inloggningen, omritningen (`RedrawCheck`), bedömningen av bilden (`PictureCheck`) och hela skanningen.

## Vad webben behöver

| | Dagens webb | Nya webben |
|---|---|---|
| Skanna och spara | ja | ja |
| Fota en gammal ritning | ja | ja |
| Färdiga planritningar i listan | ja | ja |
| Flera våningar som ett hem på kontoret | nej, en plan för varje våning | ja |
| Balkonger på kontorets blad | nej, bara i telefonen och i skanningen | ja |
| Logga in med en kod | nej, med e-post | ja |
| Mallen, kontoret, telefonerna och ritverktyget | nej, raderna syns inte | ja |
| Kontorets logga och credits | nej, namnet står där i stället | ja |

Nya webben ligger inte ute än, och dess gren finns inte på GitHub. Går det inte att nå den nya webben säger appen det, och skanningarna visas som vanligt. Vägarna och felkoderna står i [app-synk.md](app-synk.md).

## Prova på en iPhone med LiDAR

Appen är byggd och klickad igenom på en Mac, med en låtsaskamera och en låtsaswebb. Den har aldrig körts på en iPhone. Det här behöver alltså en människa se.

**Skanningen.** Proven för delarna står i SKANNING.md, med de viktigaste först. Det här är resten:

- [ ] Första gången kommer frågan om platsen och sedan om kameran. Säg nej till kameran en gång: du ska få en väg till Inställningar.
- [ ] Skanningen startar, stoppar och startar om som förut, också efter **Skanna om**.
- [ ] Skanna ett helt hem utan att röra skärmen. Den ska inte slockna.
- [ ] Tryck på **Klar** och döda appen när arket syns. Skanningen ska ligga på första sidan: "… är inte sparad än".
- [ ] **Spara** i flygplansläge. Planen ligger i listan med "Väntar på nät". Stäng appen, slå på nätet, öppna den: planen går iväg av sig själv, en gång.
- [ ] Tryck på **Spara** och lås telefonen direkt. Den ska komma fram ändå.
- [ ] Installera grenen ovanpå en tidigare version som har osända skanningar. De ligger bland planritningarna och går iväg.

**En gammal ritning**

- [ ] Fota tio till tjugo riktiga ritningar, i olika ljus och på olika bord. Säger appen till när den ska, och låter den bli när bilden är bra? Gränserna i `PaperLimits.swift` är mätta på bilder från en dator och behöver troligen justeras.
- [ ] Kameran börjar i den vanliga linsen och inte i vidvinkeln (`build()` i `PaperLens.swift`). Skärpan nära pappret, och en ritning som fotas med telefonen på sidan.
- [ ] **Bilder**: välj en, flera på en gång, och en som bara finns i iCloud. **Filer**: en PDF med flera sidor.
- [ ] Rita om en riktig ritning hela vägen, stäng appen under tiden och kom tillbaka.

**Fingrar och känsla**

- [ ] Nyp, dubbeltryck och dra i en plan. Bläddra mellan våningar när planen är förstorad.
- [ ] Dra i sidled på en ny plan med två våningar: nästa våning kommer. Dra uppåt: hemmet reser sig.
- [ ] Dra i ljuset mellan den gamla och den nya ritningen.
- [ ] Håll fingret på en plan i listan: menyn. Dela till Mail, AirDrop och **Spara bild**.
- [ ] När appen öppnas reser sig hemmet på första sidan. När en skanning är klar lägger det sig ner och blir planen. Båda ska gå jämnt.
- [ ] Det känns i handen när arket landar, när en bild är dålig och när något är godkänt.
- [ ] Glaset på iOS 26, och samma sidor på en iPhone med iOS 17 eller 18.
- [ ] Stor text i Inställningar, VoiceOver och Minska rörelse, också på planens sida efter en skanning.

**Inloggning**

- [ ] Logga in med e-post och logga ut. Kontorets planer är borta ur telefonen, och frågan om AI-tjänsten kommer igen nästa gång.

**När nya webben ligger ute**

- [ ] Logga in med koden från Skannare på webben.
- [ ] Öppna **Er mall** från Konto: tangentbordet, filfältet för loggan och svep tillbaka. Rulla ner: krysset och namnet högst upp ska synas mot de vita bladen.
- [ ] Öppna **Redigera** på en plan.
- [ ] Skanna två våningar med en balkong och spara. På kontoret är det ett hem med två våningar, och balkongen är med.

## Prova på en iPhone utan LiDAR

En vanlig iPhone, till exempel 13, 14, 15 eller 16 utan Pro.

- [ ] Första fliken heter **Ny**, och ingenstans finns det en knapp för att skanna. Appen frågar aldrig om platsen.
- [ ] Dra i ljuset på pappret på första sidan.
- [ ] **Fota ritningen** öppnar kameran. **Välj bild eller PDF** öppnar bilder eller filer direkt, och stängs väljaren är man tillbaka på första sidan.
- [ ] En kollegas skanning syns under Planritningar, öppnas och går att dela.
- [ ] Rita om en ritning hela vägen och godkänn den.
- [ ] En liten telefon (iPhone SE): allt får plats, också med stor text.

## Innan den går till Apple

- Versionsnumret i `Package.swift` väljer du.
- App Privacy har fyra nya rader: **Environment Scanning**, **Precise Location**, **Photos or Videos** och **Device ID**. Svaren och texten till granskaren ligger i `ios/APP_PRIVACY_AND_REVIEW.md`. Precise Location står där för att den föreslagna adressen följer med skanningen. Med `address = false` i `ScanParts.swift` behövs den inte.
- Texterna till App Store ligger i `ios/STORE_LISTING.md`. De som ligger ute säger Redraw och behöver bytas, bilderna också.
- Anton: `/integritet` på webben måste säga att ritningar fotas och väljs i appen och att en AI-tjänst ritar om dem, och vara ute innan appen skickas in. Nya webben säger "en leverantör av AI för bilder" och lämnar ut namnet till den som frågar. Bestäm om företaget ska stå där. Apple vill att det är tydligt vem som får bilderna (5.1.2).
- Anton: nya webben och databasändringen `database/2026-12-24-app-devices.sql`, som ligger i webbens gren, ska vara på plats innan uppdateringen släpps.

## När du är nöjd

Säg till Anton, eller öppna en pull request från `app-ny-design` till `main`. Vill du ändra något, ändra direkt i grenen. `vercel.json` finns för att en push hit inte ska starta en deploy av webben.
