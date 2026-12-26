# Ritby på iPhone, att granska

Till Rodan. Det här är Antons förslag på hela appen runt din skanning, och på åtta förbättringar av själva skanningen. Allt ligger i en enda gren, `app-ny-design`, som utgår från din senaste commit på `main` (`d9d080c`). Du bestämmer vad som ska med, och du får ändra vad du vill.

Börja här. Det som gäller skanningen står i [SKANNING.md](SKANNING.md).

![Sidorna](bilder.jpg)

## Så är den tänkt

Det man gör ute i en bostad ligger först: skanna, och fota en gammal ritning. Allt annat som webben kan finns också, men längre bak.

- **Skanna.** Ett tryck till kameran. En liten plan växer medan man går. När man är klar ligger planen på sitt ark med adressen på. Där svarar man på vad som finns bakom glaset, ritar en balkong, och lägger till en våning eller ett rum. **Spara**, och den lägger sig bland de andra. Den finns på webben i samma stund, eller så fort det finns nät. Ingen behöver skicka något.
- **Planritningar.** Allt kontoret har, både det som skannats och det som ritats om, med det nyaste först. Dela som PDF eller bild, byt adress, bläddra mellan våningar, jämför med den gamla, redigera, ta bort.
- **Konto.** Kontorets logga, om allt är synkat, credits kvar, och vägen till mallen, kontoret och telefonerna.
- **En gammal ritning** fotas i appen, eller väljs bland bilder och filer. Telefonen hittar pappret, rätar upp det och säger till innan bilden skickas om den är suddig, mörk, sned eller avklippt. "Använd ändå" finns alltid. Flera våningar blir ett hus. Medan den ritas går det att stänga appen.

### En iPhone utan LiDAR

Den får samma app, men första fliken heter **Ny** och handlar om gamla ritningar. Där finns ingen knapp som slutar i ett nej. Kollegornas skanningar, godkännandet, delningen och kontot är som på en Pro. Telefonen frågas på ett enda ställe, `Workspace.onThisPhone()` i `RitbySetup.swift`.

## Orört

Skanningen är din. `RoomPlanExport.swift`, `ScanPlan.swift`, `MeshSummary.swift`, `ScanFiles.swift` och `WebAppClient.swift` är som du lämnade dem. `RoomCaptureScreen.swift` har fått tre små tillägg med tomma standardvärden, så ditt eget anrop fungerar oförändrat. De står i SKANNING.md. Bundle-id, team, versionsnummer och länkflaggan är också orörda.

## Vad som har ändrats sedan du sist såg grenen

Grenen på GitHub stod på `82903bd`. Sedan dess:

- Skanningen har fått åtta delar: inget försvinner om den avbryts, rum och yta under planen, en rad innan bostaden blir för stor eller telefonen för varm, lampa, planen som växer, glas och balkonger, flera våningar och ett rum till. Varje del är en commit, och de som syns medan man skannar eller på arket går att stänga av i `ScanParts.swift`. SKANNING.md har resten.
- `ScansView.swift` är borta. Listan är nu `PlansView.swift`, och en plan öppnas i `PlanView.swift`.
- `ScanFlow.swift`, `ResultView.swift` och `StartView.swift` är omgjorda: "Skicka till kontoret" heter nu **Spara**.
- `Outbox.swift`, `Sync.swift` och `RitbyAPI.swift` skiljer på en skanning som är sparad och en som bara är klar. En klar skanning som ingen har sparat ligger kvar på första sidan.
- Omritningen är ny: `RedrawFlow`, `RedrawWaiting`, `ReviewView`, `Redraws` och `Paper…`-filerna. Gränserna för en bra bild ligger samlade i `PaperLimits.swift`.
- `Workspace.swift` håller ihop allt som sidorna delar. `OfficeAPI.swift` är webbens vägar för planer och omritning.
- Webbens sidor för mallen, kontoret, telefonerna och ritverktyget öppnas i appen med `WebPageView.swift` och `WebPagePart.swift`.
- `Moments.swift` har alla rörelser och all känsla i handen på ett ställe. Den som har slagit på Minska rörelse får lugna övergångar.
- `OfficeLogo.swift` hämtar kontorets logga från `/api/app/v1/logo` och lägger den på arket, på första sidan och i Konto.

## Titta på den

```bash
git fetch origin
git switch app-ny-design
open ios/Ritby.swiftpm
```

Kör den på din iPhone som vanligt. Varje commit är en del för sig.

## Vad webben behöver

| | Dagens webb | Nya webben |
|---|---|---|
| Skanna och spara | ja | ja |
| Fota en gammal ritning | ja | ja |
| Färdiga planritningar i listan | ja | ja |
| Flera våningar som ett hem på kontoret | nej, en plan för varje våning | ja |
| Balkonger på kontorets blad | nej, bara i telefonen och i skanningen | ja |
| Mallen, kontoret, telefonerna och ritverktyget | nej, raderna syns inte | ja |
| Kontorets logga och credits | nej, namnet står där i stället | ja |

Nya webben ligger inte ute än. `POST /api/app/v1/session` växlar telefonens egen inloggning mot en kaka som gäller i en timme, så att den når samma vägar som webbläsaren. Den finns i nya webben. Når appen den inte säger den det med ord och visar skanningarna som vanligt.

## Prova på en iPhone med LiDAR

Appen är byggd och klickad igenom på en Mac, med en låtsaskamera och en låtsaswebb. Den har aldrig körts på en iPhone. Det här behöver alltså en människa se.

**Skanningen.** Proven för de åtta delarna står i SKANNING.md, med de viktigaste först. Det här är resten:

- [ ] Första gången kommer frågan om platsen och sedan om kameran. Säg nej till kameran en gång: du ska få en väg till Inställningar.
- [ ] Skanningen startar, stoppar och startar om som förut, också efter **Skanna om**.
- [ ] Skanna ett helt hem utan att röra skärmen. Den ska inte slockna.
- [ ] Adressen stämmer inomhus. Gränserna är `sureOfNumber` och `sureOfStreet` i `AddressFinder.swift`.
- [ ] Tryck på **Klar** och döda appen när arket syns. Skanningen ska ligga på första sidan: "… är inte sparad än".
- [ ] **Spara** i flygplansläge. Planen ligger i listan med "Väntar på nät". Stäng appen, slå på nätet, öppna den: planen går iväg av sig själv, en gång.
- [ ] Tryck på **Spara** och lås telefonen direkt. Den ska komma fram ändå.

**En gammal ritning**

- [ ] Fota tio till tjugo riktiga ritningar, i olika ljus och på olika bord. Säger appen till när den ska, och låter den bli när bilden är bra? Gränserna i `PaperLimits.swift` är mätta på bilder från en dator och behöver troligen justeras.
- [ ] Kameran börjar i den vanliga linsen och inte i vidvinkeln (`build()` i `PaperLens.swift`). Skärpan nära pappret, och en ritning som fotas med telefonen på sidan.
- [ ] **Bilder**: välj en, flera på en gång, och en som bara finns i iCloud. **Filer**: en PDF med flera sidor.
- [ ] Rita om en riktig ritning hela vägen, stäng appen under tiden och kom tillbaka.

**Fingrar och känsla**

- [ ] Nyp, dubbeltryck och dra i en plan. Bläddra mellan våningar när planen är förstorad.
- [ ] Dra i ljuset mellan den gamla och den nya ritningen.
- [ ] Håll fingret på en plan i listan: menyn. Dela till Mail, AirDrop och **Spara bild**.
- [ ] När appen öppnas reser sig hemmet på första sidan. När en skanning är klar kommer arket upp under hemmet, som lägger sig ner och blir planen. Båda ska gå jämnt hela vägen.
- [ ] Det känns i handen när arket landar, när en bild är dålig och när något är godkänt. Rörelserna är jämna.
- [ ] Rubriken, sökfältet och bladen under Planritningar börjar i samma linje.
- [ ] Glaset på iOS 26, och samma sidor på en iPhone med iOS 17 eller 18.
- [ ] Stor text i Inställningar, VoiceOver och Minska rörelse.

**Inloggning och webbens sidor**

- [ ] Logga in med e-post, logga ut, och logga in med koden från Skannare på webben.
- [ ] När du loggar ut är kontorets planer borta ur telefonen, och frågan om AI-tjänsten kommer igen nästa gång.
- [ ] Öppna **Er mall** från Konto: tangentbordet, filfältet för loggan och svep tillbaka. Rulla ner: krysset och namnet högst upp ska synas mot de vita bladen. Öppna **Redigera** på en plan.

## Prova på en iPhone utan LiDAR

En vanlig iPhone, till exempel 13, 14, 15 eller 16 utan Pro.

- [ ] Första fliken heter **Ny**, och ingenstans finns det en knapp för att skanna.
- [ ] Appen frågar aldrig om platsen.
- [ ] Dra i ljuset på pappret på första sidan.
- [ ] **Fota ritningen** öppnar kameran. **Välj bild eller PDF** öppnar bilder eller filer direkt, och stängs väljaren är man tillbaka på första sidan.
- [ ] En kollegas skanning syns under Planritningar, öppnas och går att dela.
- [ ] Rita om en ritning hela vägen och godkänn den.
- [ ] En liten telefon (iPhone SE): allt får plats, också med stor text.

## Innan den går till Apple

- Versionsnumret i `Package.swift` väljer du.
- App Privacy och texten till granskaren ligger i `ios/APP_PRIVACY_AND_REVIEW.md`. Nytt är bilderna av gamla ritningar och vägen för en granskare utan Pro.
- Texterna till App Store ligger i `ios/STORE_LISTING.md`. De som ligger ute säger Redraw och behöver bytas, bilderna också.
- `/integritet` på webben måste säga att ritningar fotas och väljs i appen, och att en AI-tjänst ritar om dem. Den måste vara ute innan appen skickas in.
- Nya webben och databasändringen `database/2026-12-24-app-devices.sql` ska vara på plats innan uppdateringen släpps.

## När du är nöjd

Säg till Anton, eller öppna en pull request från `app-ny-design` till `main`. Vill du ändra något, ändra direkt i grenen. `vercel.json` finns för att en push hit inte ska starta en deploy av webben.
