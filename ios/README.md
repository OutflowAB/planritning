# Ritby (iOS)

Skanna en bostad, eller fota en gammal ritning och få den omritad. Planen ligger bland planritningarna i
appen med en gång, och på webben så fort det finns nät.

Att skanna kräver en iPhone med LiDAR (iPhone 12 Pro eller en senare Pro). Allt annat fungerar på varje
iPhone med iOS 17. Där handlar första sidan om gamla ritningar i stället, och ingen knapp leder till något
som telefonen inte kan.

## Första gången

1. Installera **Xcode** från App Store och öppna det en gång (låt det installera iOS-stödet).
2. **Xcode → Settings → Accounts**: lägg till ditt Apple-ID. Ett gratis konto räcker.
3. På iPhonen: **Inställningar → Integritet och säkerhet → Utvecklarläge** → på (telefonen startar om).
4. Anslut iPhonen med kabel och lås upp den.
5. I Xcode: **File → Open…** och välj mappen `ios/Ritby.swiftpm`.
6. Välj appen **Ritby** i projektlistan → **Signing & Capabilities** → välj ditt team
   ("Personal Team").
7. Välj din iPhone som mål högst upp och tryck **Run** (⌘R).
8. Första gången vägrar iPhonen öppna appen: **Inställningar → Allmänt → VPN och enhetshantering**
   → lita på ditt utvecklarkonto. Kör igen.

Med ett gratis Apple-ID slutar appen fungera efter 7 dagar — kör den från Xcode igen.
RoomPlan fungerar inte i simulatorn. Där visar sig appen som på en telefon utan LiDAR, och resten går att
prova.

## Skanna och spara

1. **Starta skanning**, gå långsamt längs väggarna och få med dörrar och fönster. Första gången frågar
   telefonen om platsen, för att föreslå bostadens adress. Säger man nej skriver man adressen själv.
2. Tryck **Klar**. Skanningen sparas i telefonen, och arket kommer upp med planen och adressen. Tryck på
   adressen för att ändra den.
3. **Spara**. Planen lägger sig bland de andra under fliken **Planritningar**. Finns det inget nät står det
   "Väntar på nät" under den tills den har gått iväg. Är ingen inloggad ligger den kvar i telefonen och går
   iväg när man loggar in: under **Konto**, med samma e-post och lösenord som på webben eller med koden som
   finns under **Skannare → Koppla telefon**.
4. Alternativ, innan man sparar: **⋯ → Dela skanningen som fil** → AirDrop till datorn, och
   **Skannare → Importera skanning**.
   - `skanning-….json` är filen att importera.
   - `skanning-…-roomplan.json` är RoomPlans egna rådata, för att kontrollera konverteringen mot
     riktiga skanningar.

## En gammal ritning

1. **Fota en gammal ritning** på första sidan. På en telefon utan LiDAR heter knappen **Fota ritningen**, och
   under den ligger **Välj bild eller PDF**.
2. Telefonen hittar pappret, rätar upp det och tittar på bilden. Är den suddig, mörk, sned eller avklippt
   säger den det, och man kan ta om den eller använda den ändå. Alla gränser ligger i `PaperLimits.swift`.
3. Första gången frågar appen om bilden får skickas till en AI-tjänst (App Review Guidelines, 5.1.2). Svaret
   gäller tills man loggar ut.
4. **En våning till** lägger fler våningar i samma hus. Man kan stänga appen medan det ritas.
5. När den nya planen är klar jämför man den med den gamla och trycker på **Godkänn** eller **Rita om igen**.

### Testa mot en server på ditt eget nätverk

Webbappen körs lokalt med `npm run dev` och nås från telefonen på samma Wi-Fi:

1. Ta reda på datorns adress (Systeminställningar → Wi-Fi → Detaljer, t.ex. `192.168.1.20`).
2. I appen: **Logga in**, och skriv `http://192.168.1.20:3000` i fältet **Egen server**. Fältet finns bara
   när man bygger själv, inte i App Store.
3. Första gången frågar iPhonen om appen får nå enheter på lokala nätverket: tillåt.
4. Blockerar datorns brandvägg anslutningen: tillåt inkommande för Node.
5. Vill du öppna webbappen i telefonens Safari (`http://192.168.1.20:3000`) fungerar det när
   utvecklingsservern startats om efter att `allowedDevOrigins` lades till i `next.config.ts`.
   Universitetets Wi-Fi (eduroam) släpper oftast inte igenom trafik mellan enheter; använd då
   telefonens internetdelning.

Skanningar lagras först när `database/2026-10-19-lidar-scans.sql` har körts i databasen.

`Info.plist` släpper igenom `http` till lokala adresser; den driftsatta webbappen är `https` och
behöver inget.

### Kontrollera uppladdningen utan telefon

Klienten (`WebAppClient.swift`) kan provas på en Mac mot en LOKAL server:

```bash
WEBAPP_URL=http://localhost:3000 WEBAPP_EMAIL=… WEBAPP_PASSWORD=… \
swiftc -swift-version 6 -default-isolation MainActor ios/Ritby.swiftpm/WebAppClient.swift ios/UploadCheck/main.swift -o /tmp/upload-check && /tmp/upload-check
```

Den loggar in, skickar en liten skanning och provar felfallen (fel lösenord, ingen inloggning,
servern nåbar ej, ogiltig skanning). Tre planer skapas under Skannare (en med glasvägg och RoomPlan-data); ta bort dem efteråt.

## Hur det fungerar

- `RoomPlanExport.swift` gör om RoomPlans 3D-data till webbappens format: sett ovanifrån blir
  världens x planets x och världens z planets y (nedåt), i meter. Dörrar, fönster och öppningar
  knyts till närmaste vägg (inom 35 cm). Rumsnamn kommer från RoomPlans rumsindelning (iOS 17+);
  golvytan blir rummets yta bara när skanningen är ett enda rum.
- `ScanPlan.swift` är formatet och geometrin, utan RoomPlan, så den kan kontrolleras på en Mac
  utan Xcode:

```bash
swiftc -swift-version 6 ios/Ritby.swiftpm/ScanPlan.swift ios/Ritby.swiftpm/MeshSummary.swift ios/ScanPlanCheck/main.swift -o /tmp/scan-check && /tmp/scan-check
```

- `HomeModel.swift` gör skanningen till en ritning: väggar med hela hörn, hål för dörrar och öppningar,
  och hela hemmet rätvinkligt mot sidan. `HomeDrawing.swift` ritar det, som modell eller som plan.

```bash
swiftc -swift-version 6 ios/Ritby.swiftpm/{ScanPlan,HomeModel,AddressParts}.swift ios/HomeModelCheck/main.swift -o /tmp/home-check && /tmp/home-check
```

- `Outbox.swift` och `Sync.swift` sparar skanningen i telefonen så fort den är klar och håller appen i takt
  med webben. De provas mot en låtsaswebb, utan nät och utan telefon:

```bash
swiftc -swift-version 6 -default-isolation MainActor \
  ios/Ritby.swiftpm/{ScanPlan,WebAppClient,RitbyAPI,OfficeAPI,Outbox,Sync,Keychain,PairingLink,HomeModel,Plan}.swift \
  ios/SyncCheck/main.swift -o /tmp/sync-check && /tmp/sync-check
```

- `OfficeLogo.swift` hämtar kontorets logga och har den kvar i telefonen. Den läser bilder som telefonen gör, så dess
  prov byggs för Mac Catalyst, som följer med Xcodes kommandoradsverktyg:

```bash
sdk=$(xcrun --show-sdk-path); swiftc -swift-version 6 -default-isolation MainActor -parse-as-library \
  -target arm64-apple-ios17.0-macabi -sdk $sdk -Fsystem $sdk/System/iOSSupport/System/Library/Frameworks \
  -I $sdk/System/iOSSupport/usr/lib/swift -L $sdk/System/iOSSupport/usr/lib/swift \
  ios/Ritby.swiftpm/{ScanPlan,WebAppClient,RitbyAPI,OfficeAPI,Outbox,Sync,Keychain,PairingLink,HomeModel,OfficeLogo}.swift \
  ios/LogoCheck/LogoCheck.swift -o /tmp/logo-check && /tmp/logo-check
```

- `Workspace.swift` håller det som sidorna delar: inloggningen, planerna, ritningarna som ritas om och
  kontorets logga. Där står också om telefonen kan skanna.
- `Redraws.swift` sparar en fotad ritning på disken och skickar den, en våning i taget, tills webben har
  ritat den. `PaperCheck.swift` avgör om bilden duger.
- `WebPageView.swift` visar webbens egna sidor för mallen, kontoret, telefonerna och ritverktyget, utan
  webbens meny.

Formatet beskrivs i `lib/floorplan/scan-import.ts`.
