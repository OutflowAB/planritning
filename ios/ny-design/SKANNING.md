# Förbättringar i skanningen

Till Rodan. Läs [LASMIG.md](LASMIG.md) först, den är om hela appen. Här står det om själva skanningen: åtta delar som Anton har bett om, och adressen. Varje del går att stänga av med ett ord i `ScanParts.swift`.

**Inget av det här har körts på en iPhone.** Det är byggt för Mac Catalyst och provat med påhittade rum i RoomPlans eget format. Kameran, LiDAR, farten och värmen kan bara du prova.

![Skanningen](skanning.jpg)

## I din kod

Bara `RoomCaptureScreen.swift` är ändrad, i fyra små commits. Allt nytt är tomt från början. Anropet på `main` ger därför samma skanning som förut, och `ScanWalkCheck` provar det.

| Commit | Vad den gör |
| --- | --- |
| `1b63bd2` | En skanning som avslutas av sig själv behålls om den har väggar. `onEndedEarly` säger varför. |
| `9d145bd` | `onProgress` lämnar vidare det RoomPlan har hittat medan man skannar, och `onSession` lämnar AR-sessionen. |
| `bb43951` | `showsModel: false` släcker RoomPlans egen lilla modell. |
| `6ab10a7` | Rättar de två första: utan `onEndedEarly` behålls bara en skanning som blev för stor, och utan `onProgress` frågas RoomPlan inte om något på vägen. `onLimitReached` ropas bara när skanningen blev för stor, som på `main`. |

`RoomPlanExport.swift`, `ScanPlan.swift`, `MeshSummary.swift`, `ScanFiles.swift` och `WebAppClient.swift` är orörda.

Läs i den här ordningen: `RoomCaptureScreen`, `ScanParts`, `ScanFlow`, `ScanWalk`. Där syns hur allt hänger ihop. Resten är en fil i taget, efter behov.

## Delarna

Den första commiten är delen. De andra har rättat den.

### 1. Inget försvinner om skanningen avbryts
`b3b24d9`, `de6d78b`, `130c2c7`, `00609e2`

Planen så långt sparas i telefonen var tionde sekund, och direkt när man lämnar appen. Dör telefonen mitt i ligger skanningen på första sidan nästa gång: "… är inte sparad än". Stannar RoomPlan av sig själv kommer planen upp ändå, med en rad om varför. Saknar det färdiga svaret det mesta av det som syntes på vägen visas det som syntes på vägen.

**Det här ändrar hur din skanning beter sig:** den som lämnar appen eller låser telefonen mitt i en skanning kommer tillbaka till en avslutad skanning. ARKit fortsätter annars från där den tror att telefonen är, och har man gått ett steg hamnar resten fel. Skärmen slocknar inte heller medan man går.

Filer: `ScanDraft`, `ScanEnd`, `ScanWalk`.

### 2. Rum, yta och takhöjd under planen
`87b6a48`, `7dbaf58`

"3 rum och kök, ca 62 m², takhöjd 2,4 m". Kök, badrum och hall räknas inte som rum. Vet RoomPlan inte vad ett rum är skrivs inget antal, och ett tal som skanningen inte är överens med sig själv om skrivs inte heller.

Filer: `HomeFacts`, `RoomPlanFacts`.

### 3. Det sägs i tid
`4ae431b`

En rad ovanför Klar när bostaden närmar sig vad en skanning klarar, när telefonen är varm eller när batteriet är lågt. Den syns i tolv sekunder. I en vanlig lägenhet syns den aldrig.

Fil: `ScanLimits`, med alla gränser: 150 m², tio minuter, iOS värmenivå `serious` och 15 procent batteri.

### 4. Lampa
`b76013f`

En rund knapp uppe till höger tänder telefonens lampa. Den finns bara när lampan går att tända, och släcks när skanningen är klar.

Fil: `HomeLamp`.

### 5. Planen växer medan man skannar
`3dca715`

En liten ritning på kamerabilden visar vad som har kommit med. Hela väggar är tjocka, väggar som bara syns delvis är tunna, och där golvet tar slut utan vägg är det streckat. En prick visar var man står. Ett tryck gör den stor, ett till gör den liten. Den står där RoomPlans egen modell stod.

**Det här är delen som kan göra skanningen trög**, som punktmolnet gjorde innan du tog bort det i `c971259`. Medan kameran är igång händer det här:

- Planen räknas om högst tre gånger i sekunden, vid sidan av huvudtråden, och en gång i sekunden när telefonen är varm (`LivePlanFeed.pause`, `pauseWhenHot`). Pricken rör sig hela tiden.
- Utkastet i del 1 skrivs var tionde sekund.
- Platsen frågas efter med bästa noggrannhet tills skanningen är slut.
- `Info.plist` släpper fram 120 bilder i sekunden på en Pro. Det gäller hela appen.

Filer: `LivePlan`, `LivePlanFeed`, `LivePlanPaper`, `FloorEdges`.

### 6. Glas, balkonger och rumsnamn
`9a16a87`, `820548a`, `c927e63`, `c329017`

LiDAR ser rakt igenom glas, så ett fönster från golv till tak blir ofta ingen vägg alls. Den sidan är nu streckad, och ett tryck frågar vad som finns där: fönster, balkong, öppning eller vägg. En balkong ritas utanför och går att dra större. Ett tryck på ett rum byter namnet. Allt går att ångra tills planen är sparad.

Filer: `SheetPlan`, `UnseenWalls`, `Balconies`, `WalkedOut`, `WalledRooms`, `HalfFloor`, `SheetOnPage`, `SheetDrawing`, `SheetQuestions`, `HomeInHand`.

### 7. Flera våningar
`4a78cf7`, `0444ac3`, `9c257cf`, `03917cb`, `86568ad`

"En våning till" frågar om man går upp eller ner. Våningarna ligger bredvid varandra med namn under. Ett tryck på namnet byter det, vrider våningen eller tar bort den. Går man uppför trappan mitt i en skanning delas den i två av sig själv, och det går att lägga ihop dem igen. Ser något ut som en våning som redan finns får det ett eget blad och en rad som säger det, och man väljer själv: sätt ihop, låt det vara en egen våning eller ta bort. Inget slängs utan att någon har bett om det.

Filer: `House`, `Storeys`, `ScannedStoreys`, `FloorTurn`, `HouseInHand`, `FloorSheets`. Bygger på del 6.

### 8. Ett rum till
`07abcb4`, `f04ea3d`

Glömde man ett rum, eller blev bostaden för stor, trycker man på "Ett rum till" och börjar i ett rum som redan är med. Den nya delen visas i brons med frågan "Sitter den rätt?". Säger man nej ligger delarna kvar var för sig.

Filer: `ScanJoin`, `ScanJoinMerge`, `SheetJoin`, `JoinView`. Bygger på del 7.

### Adressen
`2bad871`

Innan kameran öppnas första gången frågar iOS om platsen. Medan man går frågar appen Apples kartor vilken adress det är, så att den står på planen när man är klar. Koordinaterna skickas inte till oss och sparas inte. Säger man nej skriver man adressen själv. Det är därför Precise Location står i App Privacy.

Fil: `AddressFinder`. Gränserna är `sureOfNumber` och `sureOfStreet`.

## Stäng av en del

Skriv `false` på raden i `ScanParts.swift`. Då är delen borta ur appen, också i orden, och de andra fungerar ändå. Med alla avstängda gör kameran det den gjorde på `main`.

| Rad | Del | Utan den |
| --- | --- | --- |
| `drafts` | 1 | Inget utkast på disken medan man skannar. |
| `keepsWhatWasSeen` | 1 | Bara en skanning som blev för stor behålls, som på `main`. |
| `endsWhenLeft` | 1 | Skanningen går vidare när man kommer tillbaka till appen. |
| `staysAwake` | 1 | Skärmen slocknar efter telefonens egen tid. |
| `facts` | 2 | Antalet dörrar och fönster står under planen i stället. |
| `warnings` | 3 | Inget sägs i förväg. |
| `lamp` | 4 | Ingen lampknapp. |
| `growingPlan` | 5 | RoomPlans egen modell står där igen. |
| `glass` | 6 | Planen visas som RoomPlan gav den, och filen är den från förut. |
| `floors` | 7 | Ingen knapp för en våning till. En trappa mitt i skanningen ger ett blad. |
| `anotherRoom` | 8 | Ingen knapp för ett rum till. |
| `address` | Adressen | Ingen fråga om platsen. Adressen skrivs för hand. |

Raden är vägen att ta bort en del. `git revert` på en enskild del krockar, i allt från en fil (lampan) till fjorton (våningarna), för delarna möts i `ScanFlow.swift`, `ResultView.swift` och kön. Vill du ha bort koden också, gör det när resten är bestämt.

## Prova på en riktig iPhone

Börja uppifrån. Stämmer något inte är det gränserna i koden som ska ändras, eller delen som ska vänta.

| Gör så här | Då ska det hända |
| --- | --- |
| Skanna samma lägenhet två gånger: en gång med varje rad i `ScanParts.swift` på `false`, en gång med alla på `true`. | Kamerabilden är lika jämn och telefonen lika varm båda gångerna. Hackar den andra: stäng av `growingPlan` först och sedan `drafts`, och se vilken det är. |
| Gå uppför en trappa mitt i en skanning, skanna övervåningen och tryck på Klar. | Två våningar, var och en med sina egna väggar. Ligger allt på samma blad har RoomPlan gett båda samma höjd, och då kan de inte delas. |
| Skanna två rum. Tryck på "Ett rum till", börja i det ena och gå vidare till ett tredje. | Det tredje rummet ligger rätt på planen, i brons. Tryck på Ja: alla tre rummen är med, en gång var. |
| Skanna ett rum med ett fönster från golv till tak eller en balkongdörr av glas. | Sidan är streckad, eller så har RoomPlan hittat fönstret själv. Tryck på det streckade och välj. |
| Titta på den lilla planen medan du går ett varv i en lägenhet. | Den växer utan att hoppa, är rättvänd och inte spegelvänd, och pricken följer med dig. |
| Skanna en minut och dra sedan upp appen ur appväxlaren så att den stängs. Öppna den igen. | Skanningen ligger på första sidan, "… är inte sparad än". Öppna den: planen så långt, och en rad om att den avbröts. |
| Skanna halva hemmet, lås telefonen och lås upp den. | Skanningen avslutas och planen visar det som hann komma med. |
| Få ett samtal eller en notis överst medan du skannar. | Ingenting. Skanningen går vidare. |
| Skanna en stor villa, helst över 150 m². | Raden om att bostaden är stor kommer innan RoomPlan stannar. Skriv upp vid vilken yta det stannade. |
| Skanna tills telefonen är varm. | Raden om värmen kommer innan RoomPlan stannar. |
| Tänd lampan i ett mörkt rum och tryck på Klar. | Lampan släcks. Se också att skanningen inte störs när den tänds. |
| Skanna två våningar var för sig med "En våning till". | Övervåningen ligger åt samma håll som entréplanet. Annars finns "Vrid" i menyn under namnet. |
| Håll telefonen lodrätt när du börjar, och en annan gång på snedden. | Planen ligger rakt båda gångerna. |
| Starta på balkongen eller på gården och gå in. | Planen går att använda, och det som är utomhus räknas inte som rum. |
| Se på adressen när du är klar, inomhus och långt från fönstren. | Den stämmer, eller så står bara gatan, eller inget alls. |

## Gränser

- Dör telefonen kan de senaste tio sekunderna saknas.
- Har RoomPlans färdiga svar mindre än 0,6 av väggarna som syntes på vägen räknas det som att hemmet har gått förlorat (`ScanWalk.leastLeft`). Talet är räknat och inte mätt.
- Ett plan som ligger mindre än 2,1 meter över nästa räknas som ett halvplan och ligger kvar på samma blad.
- Är huset kvadratiskt går det inte att veta åt vilket håll övervåningen ligger. Då säger appen till, och man vrider själv.
- Har två rum samma mått kan den nya delen passa på flera ställen. Då finns "Prova ett annat läge".
- När planen är sparad går våningar och balkonger inte att ändra på arket. Adressen går att byta i appen, och resten under **Redigera** när nya webben ligger ute.
- Dagens webb tar emot varje våning som en egen skanning, ritar en vägg där glaset inte syntes och hoppar över balkongen. Nya webben tar emot allt. Formatet står i [app-synk.md](app-synk.md).
- 3D-modellen i filen från RoomPlan är den oförändrade skanningen. Balkonger och rumsnamn ligger i planen. Blir filerna tillsammans för stora för webben skickas planen utan 3D-modellen.

## Med flit utelämnat

- **Väderstreck.** Kompassen visar ofta fel inomhus, och en pil åt fel håll är värre än ingen.
- **Fortsätta samma skanning efter att appen har stängts.** Telefonen vet inte längre var den är. "Ett rum till" gör samma nytta.

## Köra proven

```bash
ios/checks.sh                      # alla
ios/checks.sh ScanDraftCheck       # ett av dem
OFF="glass floors" ios/checks.sh   # som om de raderna var false
OFF=all ios/checks.sh              # som om alla var det
```

De behöver varken telefon, server eller Xcode, bara Xcodes kommandoverktyg.
