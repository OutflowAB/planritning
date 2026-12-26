# Förbättringar i skanningen

Till Rodan. Anton har bett om sju förbättringar av skanningen, en plan som växer medan man går och bättre stöd för glas och balkonger. Allt ligger i grenen `app-skanning-delar`, som utgår från `app-ny-design` (`82903bd`). Varje del är en egen commit som går att bygga. Du kan stanna var du vill i raden, eller ta allt och plocka bort det du inte vill ha.

**Inget av det här har körts på en iPhone.** Det är byggt för Mac Catalyst och provat med påhittade rum i RoomPlans eget format. Kameran, LiDAR och värmen kan bara du prova. Listan längre ner säger vad som behöver provas och vad som ska hända.

## I din kod

Bara `RoomCaptureScreen.swift` är ändrad, i tre små commits. Allt nytt har tomma standardvärden, så anropet som finns i dag fungerar oförändrat.

| Commit | Vad den gör |
| --- | --- |
| `1b63bd2` | En skanning som avslutas av sig själv behålls om den har väggar, oavsett varför. Förut gällde det bara storleksgränsen. `onEndedEarly` säger varför. |
| `9d145bd` | `onProgress` lämnar vidare det RoomPlan har hittat medan man skannar, och `onSession` lämnar AR-sessionen. |
| `bb43951` | `showsModel: false` släcker RoomPlans egen lilla modell. Den syns som förut om man inte ber om annat. |

`RoomPlanExport.swift`, `ScanPlan.swift`, `MeshSummary.swift`, `ScanFiles.swift` och `WebAppClient.swift` är orörda.

## Delarna

### 1. Inget försvinner om skanningen avbryts, `b3b24d9`
Planen så långt sparas i telefonen var tionde sekund, och direkt när man lämnar appen. Dör telefonen mitt i ligger skanningen bland de andra nästa gång appen öppnas, märkt som ofullständig. Stannar RoomPlan av sig själv kommer planen upp ändå, med en rad om varför.
Filer: `ScanDraft`, `ScanEnd`, `ScanWalk`. Kräver `1b63bd2` och `9d145bd`.

### 2. Rum, yta och takhöjd under planen, `87b6a48`
Under planen står till exempel "4 rum, ca 62 m², takhöjd 2,4 m". Ett tal som skanningen inte är överens med sig själv om skrivs inte ut.
Filer: `HomeFacts`, `RoomPlanFacts`.

### 3. Det sägs i tid, `4ae431b`
En rad ovanför Klar när bostaden närmar sig vad en skanning klarar, när telefonen är varm eller när batteriet är lågt. Den syns i tolv sekunder, en gång per skanning. I en vanlig lägenhet syns den aldrig.
Fil: `ScanLimits`. Där står alla gränser samlade: 150 m², tio minuter, iOS värmenivå `serious` och 15 procent batteri.

### 4. Lampa, `b76013f`
En rund knapp uppe till höger tänder telefonens lampa i källare och klädkammare. Den finns bara när lampan går att tända, och släcks när skanningen är klar.
Fil: `HomeLamp`.

### 5. Planen växer medan man skannar, `3dca715`
En liten ritning på kamerabilden visar vad som har kommit med. Hela väggar är tjocka, väggar som bara syns delvis är tunna, och där golvet tar slut utan vägg är det streckat. En prick visar var man står. Ett tryck gör den stor, ett till gör den liten.
Filer: `LivePlan`, `LivePlanFeed`, `LivePlanPaper`, `FloorEdges`. Den står där RoomPlans egen modell stod. `LivePlan.isOn = false` tar tillbaka modellen. Kräver `9d145bd` och `bb43951`.

### 6. Glas, balkonger och rumsnamn på planen, `9a16a87`
LiDAR ser rakt igenom glas, så ett fönster från golv till tak blir ofta ingen vägg alls. Nu är den sidan streckad. Ett tryck på den frågar vad som finns där: fönster, balkong, öppning eller vägg. En balkong ritas utanför och går att dra större, och kan vara inglasad eller en altan. Ett tryck på ett rum byter namnet. Allt går att ångra.
Filer: `SheetPlan`, `UnseenWalls`, `Balconies`, `WalkedOut`, `WalledRooms`, `HalfFloor`, `SheetOnPage`, `SheetDrawing`, `SheetQuestions`, `HomeInHand`. En skanning som väntar i telefonen kan nu ändras innan den skickas, så `Outbox`, `Sync` och `RitbyAPI` är också ändrade. `820548a` hör till: namnet på ett smalt rum skrivs mindre i stället för över väggarna.

### 7. Flera våningar, `4a78cf7`
"En våning till" på planens sida frågar om man går upp eller ner. Våningarna ligger sedan bredvid varandra med namn under: Entréplan, Övervåning, Källare. Ett tryck på namnet byter det, vrider våningen eller tar bort den. Går man uppför trappan mitt i en skanning delas den i två våningar av sig själv, och det går att lägga ihop dem igen.
Filer: `House`, `Storeys`, `ScannedStoreys`, `FloorTurn`, `HouseInHand`, `FloorSheets`. Våningen följer med skanningen till webben, så `Outbox`, `Sync` och `RitbyAPI` är ändrade här också. Kräver del 6.

### 8. Ett rum till, `07abcb4`
Glömde man ett rum, eller blev bostaden för stor, trycker man på "Ett rum till" och börjar i ett rum som redan är med. Den nya delen läggs på den förra och visas i brons med frågan "Sitter den rätt?". Säger man nej ligger delarna kvar var för sig.
Filer: `ScanJoin`, `ScanJoinMerge`, `SheetJoin`, `JoinView`. Kräver del 7.

## Ta bort en del

Raderna är provade: resten av appen kompilerar efteråt.

| Vill du inte ha | Gör så här |
| --- | --- |
| Del 8 | `git revert 07abcb4` |
| Del 7 och 8 | `git revert 07abcb4 4a78cf7` |
| Del 6, 7 och 8 | `git revert 07abcb4 4a78cf7 820548a 9a16a87` |
| Del 5 | Sätt `LivePlan.isOn = false`. |
| Del 4 | Ta bort `HomeLamp.swift` och rutan med `HomeLampButton` i `ScanFlow.swift`. |
| Del 3 | Ta bort `ScanLimits.swift` och rutan med `SaysInTime` i `ScanFlow.swift`. |

## Prova på en riktig iPhone

Börja med de tre första. Fungerar de inte som det står är det gränserna i koden som ska ändras, eller delen som ska vänta.

| Gör så här | Då ska det hända |
| --- | --- |
| Gå uppför en trappa mitt i en skanning, skanna övervåningen och tryck på Klar. | Två våningar, var och en med sina egna väggar. Ligger allt på samma blad har RoomPlan gett båda våningarna samma höjd, och då kan de inte delas. |
| Skanna två rum. Tryck på "Ett rum till", börja i det ena och gå vidare till ett tredje. | Det tredje rummet ligger rätt på planen, i brons. Tryck på Ja och räkna till tre rum. |
| Skanna ett rum med ett fönster från golv till tak eller en balkongdörr av glas. | Sidan är streckad, eller så har RoomPlan hittat fönstret själv. Tryck på det streckade och välj. |
| Titta på den lilla planen medan du går ett varv i en lägenhet. | Den växer utan att hoppa, är rättvänd och inte spegelvänd, och pricken följer med dig. |
| Skanna en minut och dra sedan upp appen ur appväxlaren så att den stängs. Öppna den igen. | Skanningen ligger bland de andra, märkt som ofullständig. |
| Skanna halva hemmet, lås telefonen och lås upp den. | Skanningen avslutas och planen visar det som hann komma med. |
| Få ett samtal eller en notis överst medan du skannar. | Ingenting. Skanningen går vidare. |
| Skanna en stor villa, helst över 150 m². | Raden om att bostaden är stor kommer innan RoomPlan stannar. Skriv upp vid vilken yta det stannade. |
| Skanna tills telefonen är varm. | Raden om värmen kommer innan RoomPlan stannar. |
| Tänd lampan i ett mörkt rum och tryck på Klar. | Lampan släcks. Se också att skanningen inte störs när den tänds. |
| Skanna två våningar var för sig med "En våning till". | Övervåningen ligger åt samma håll som entréplanet. Annars finns "Vrid" i menyn under namnet. |
| Håll telefonen lodrätt när du börjar, och en annan gång på snedden. | Planen ligger rakt båda gångerna. |
| Starta på balkongen eller på gården och gå in. | Planen går att använda, och det som är utomhus räknas inte som rum. |
| Installera den här ovanpå en tidigare version som har osända skanningar. | De ligger kvar och går att öppna och skicka. |
| Stor text och VoiceOver på planens sida. | Alla knappar går att läsa och trycka på. |

## Gränser

- Dör telefonen kan de senaste tio sekunderna saknas.
- Ett plan som ligger mindre än 2,1 meter över nästa räknas som ett halvplan och ligger kvar på samma blad.
- Är huset kvadratiskt går det inte att veta åt vilket håll övervåningen ligger. Då säger appen till, och man vrider själv.
- Har två rum samma mått kan den nya delen passa på flera ställen. Då finns "Prova ett annat läge".
- Skickade våningar går inte att ändra i telefonen. Det gör man på webben.
- Webbens del av våningar, balkonger och osett glas ligger i grenen `skanning-vaningar` och är inte ute. Dagens webb tar emot varje våning som en egen skanning, ritar en vägg där glaset inte syntes och hoppar över balkongen. Formatet står i `docs/app-synk.md` i den grenen, och appen följer det redan.
- 3D-modellen i filen från RoomPlan är den oförändrade skanningen. Balkonger och rumsnamn ligger i planen.

## Med flit utelämnat

- **Väderstreck.** Kompassen visar ofta fel inomhus, webben tar inte emot det, och en pil åt fel håll är värre än ingen.
- **Fortsätta samma skanning efter att appen har stängts.** Telefonen vet inte längre var den är. "Ett rum till" gör samma nytta.

## Köra proven

```bash
ios/checks.sh                 # alla
ios/checks.sh ScanDraftCheck  # ett av dem
```

De behöver varken telefon, server eller Xcode, bara Xcodes kommandoverktyg.

## Sammanslagning

`ScanFlow.swift`, `ResultView.swift`, `PlanSheet.swift`, `Outbox.swift`, `Sync.swift`, `RitbyAPI.swift`, `RitbySetup.swift`, `HomeDrawing.swift`, `HomeModel.swift` och `ScansView.swift` är ändrade i den här grenen. `ContentView.swift` är orörd.
