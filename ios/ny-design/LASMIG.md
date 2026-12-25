# Appens nya design

Till Rodan. Det här är ett förslag från Anton på hur appen kan se ut och fungera runt skanningen. Grenen heter `app-ny-design` och utgår från din senaste commit på `main` (`d9d080c`). Inget är sammanfogat: du bestämmer vad som ska med, och du får ändra vad du vill.

![Sidorna](bilder.jpg)

## Orört

Skanningen är din och exakt som förut: `RoomCaptureScreen.swift`, `RoomPlanExport.swift`, `ScanPlan.swift`, `MeshSummary.swift`, `ScanFiles.swift` och `WebAppClient.swift`. Bundle-id, team, versionsnummer och länkflaggan är också orörda.

## Nytt

- **Tre flikar:** Skanna, Skanningar och Konto. Menyn är Apples egen `TabView`, så den blir Liquid Glass på iOS 26 av sig själv. Knapparna har glas där det finns och vanliga ytor på iOS 17 och 18.
- **Planen på ett ark** när skanningen är klar. Hemmet står först som en modell och lägger sig sedan ner till planen.
- **Adressen kommer av sig själv.** Appen frågar Apples kartor var man är medan man skannar. Är platsen osäker föreslås bara gatan. Adressen följer med till webben och hamnar på planritningen.
- **Inget försvinner.** Skanningen sparas i telefonen innan den skickas. Är nätet borta går den iväg senare, även om appen har varit stängd.
- **En inloggning.** Samma e-post och lösenord som på webben, en gång. Den som redan är inloggad i 1.0 är det fortfarande efter uppdateringen.
- **Listan** med allt kontoret har skannat. Dra i en rad för att döpa om eller ta bort.
- **Svenska systemord.** Appen är deklarerad som engelsk i dag, så iOS skriver "Cancel" och App Store säger "engelska". `CFBundleLocalizations` i `Info.plist` rättar det.

`ContentView.swift` och `ScannerApp.swift` är omskrivna. `PlanPreview.swift` och `SendToWebAppView.swift` är ersatta och borttagna.

## Titta på den

```bash
git fetch origin
git switch app-ny-design
open ios/Ritby.swiftpm
```

Kör den på din iPhone som vanligt. Vill du bara läsa ändringarna: varje commit är en del för sig och går att bygga för sig.

Den fungerar mot dagens webb. Då skickar den som 1.0 gör, och fliken Skanningar hänvisar till Skannare på webben. Resten slås på när Anton har lagt ut den nya webben och kört databasändringen.

## Prova det här på en riktig iPhone

Appen är byggd och klickad igenom på en Mac, med en låtsaskamera och en låtsaswebb. Den har aldrig körts på en iPhone. Det här behöver du alltså se själv:

1. Frågan om platsen kommer första gången, och sedan frågan om kameran.
2. Skanningen startar, stoppar och startar om som förut, även efter Ny skanning.
3. Adressen stämmer inomhus. Gränserna är `sureOfNumber` och `sureOfStreet` i `AddressFinder.swift`.
4. Koden från Skannare går att läsa (`CodeReader.swift`).
5. Glaset på iOS 26, och samma sidor på en iPhone med iOS 17 eller 18.
6. Stor text i Inställningar, och VoiceOver.
7. Flygplansläge när du skickar, stäng appen, slå på nätet och öppna den igen.

Provet för synken och provet för ritningen körs utan telefon. Kommandona står i `ios/README.md`.

## Innan den går till Apple

- `Package.swift`: kamerans text nämner nu koden också. Platsens text ligger i `Info.plist`. Versionsnumret väljer du.
- App Privacy har fått en rad till, Device ID. Se `ios/APP_PRIVACY_AND_REVIEW.md`, där texten till granskaren också är ny.
- Texterna till App Store i `ios/STORE_LISTING.md` säger Ritby i stället för Redraw. De som ligger ute behöver bytas, bilderna också.
- `/integritet` på webben ska nämna platsen och telefonens id. Det ordnar Anton.

## När du är nöjd

Säg till Anton eller öppna en pull request från `app-ny-design` till `main`. Vill du ändra något, ändra direkt i grenen. `vercel.json` finns för att en push hit inte ska starta en deploy av webben.
