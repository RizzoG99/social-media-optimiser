# Rilascio su GitHub Releases

`scripts/release.sh <X.Y.Z>` prepara due installer in `.build/release/`, per macOS 14+:

- `SocialFrame-<X.Y.Z>-universal.dmg`: per Mac Apple Silicon e Intel (arm64 + x86_64).
- `SocialFrame-<X.Y.Z>-arm64.dmg`: solo per Mac Apple Silicon, con un eseguibile più piccolo.

Entrambe le app sono firmate **Developer ID** con hardened runtime; ciascun DMG viene firmato, notarizzato da Apple e riceve il proprio ticket graffato, così Gatekeeper accetta il DMG scaricato anche senza rete. L'app copiata in Applicazioni non ha un ticket graffato proprio: la notarizzazione del DMG copre anche il suo codice, ma il primo avvio senza rete di una copia non è stato provato. Su Apple Silicon entrambe eseguono lo stesso codice arm64 in modo nativo: la variante dedicata riduce il pacchetto, senza un vantaggio di velocità promesso.

Una build ad hoc (`build-app.sh`) va bene solo sul Mac che l'ha compilata: scaricata da un altro Mac viene bloccata ("impossibile aprire") e da macOS 15 il clic destro › Apri non basta più. Non pubblicarla come release.

La release si costruisce con `build-app.sh` (SwiftPM + `vtool`), non con `SocialFrame.xcodeproj`: il progetto Xcode serve a debug, anteprime e Instruments e non sostituisce questo percorso (ADR-019). Passare a `xcodebuild archive` sarebbe una decisione separata.

**Toolchain.** Gli asset si costruiscono con l'Xcode selezionato sul Mac di rilascio (`xcode-select -p`), che può differire da quello fissato in CI (`docs/ci.md`). Lo script stampa Xcode e SDK usati: vanno riportati nelle note di rilascio e nella verifica.

## Prerequisiti (una tantum)

1. **Certificato Developer ID Application.** Il certificato *Apple Distribution* serve solo per l'App Store: per la distribuzione esterna serve *Developer ID Application*. Lo crea il titolare dell'account su [developer.apple.com › Certificates](https://developer.apple.com/account/resources/certificates/list) (oppure Xcode › Settings › Accounts › Manage Certificates › +). Controllo: `security find-identity -v -p codesigning` deve elencare `Developer ID Application: …`.
2. **Credenziali di notarizzazione nel portachiavi.** Con una password specifica per app ([account.apple.com](https://account.apple.com) › Accesso e sicurezza) e il Team ID:

   ```sh
   xcrun notarytool store-credentials socialframe-notary --apple-id <email> --team-id <TEAM_ID>
   ```

   In alternativa una chiave API di App Store Connect (`--key`, `--key-id`, `--issuer`). Il nome del profilo si cambia con `SOCIALFRAME_NOTARY_PROFILE`.

### Creare il certificato dal portale Apple

Accedere come **Account Holder** del team Apple Developer. Sul Mac che firmerà le release:

1. Aprire **Accesso Portachiavi → Assistente certificato → Richiedi un certificato a un'autorità di certificazione**.
2. Inserire email e nome, lasciare vuoto il campo email dell'autorità e scegliere **Salvato su disco**. Salvare il file `.certSigningRequest` ([istruzioni Apple per la CSR](https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request/)).
3. Nel portale **Certificates, Identifiers & Profiles → Certificates → +**, scegliere **Developer ID Application**, caricare la CSR e scaricare il certificato `.cer`.
4. Aprire il `.cer` con doppio clic sullo stesso Mac per installarlo nel portachiavi; verificare l'identità con il comando sopra. Lo stesso certificato firma entrambe le architetture ([procedura Apple](https://developer.apple.com/help/account/certificates/create-developer-id-certificates)).

## Procedura

1. Unire il lavoro su `main` e costruire dal commit di `origin/main` in un checkout pulito, ad esempio un worktree dedicato: `git fetch origin && git worktree add --detach ../socialframe-release origin/main`. Con il percorso firmato lo script si ferma se ci sono modifiche non committate o file non tracciati.
2. `swift test --enable-code-coverage`.
3. `./scripts/release.sh <X.Y.Z>`. Lo script:
   - compila universale con `SOCIALFRAME_UNIVERSAL=1 ./scripts/build-app.sh` (stesso bundle di sviluppo: SDK registrato con `vtool`, localizzazioni, solo le risorse dei target dell'app);
   - crea due copie indipendenti del bundle; nella variante Apple Silicon estrae la slice arm64 dalla stessa build universale prima della firma;
   - scrive nelle copie `CFBundleShortVersionString` = versione e `CFBundleVersion` = numero di commit (`git rev-list --count HEAD`); `Resources/Info.plist` nel repository e il bundle locale di sviluppo non cambiano versione;
   - firma ciascuna app con `--options runtime --timestamp` (nessun entitlement: l'app non usa sandbox, rete né JIT);
   - crea ciascun DMG con il collegamento ad Applicazioni, lo firma, lo invia a `notarytool` e attende l'esito, applica e convalida il ticket, verifica con `spctl`;
   - stampa SHA-256, commit, toolchain e i comandi di pubblicazione con il commit esplicito.
4. Controlli finali (sezione seguente) e prova dell'app da entrambi i DMG (apri, modifica, annulla, esporta) prima di pubblicare. Verificare anche la variante universale su Intel o con Rosetta, se disponibili; altrimenti scriverlo tra i limiti.
5. Scrivere le note di rilascio in un file fuori dal repository: novità, i due asset con il loro SHA-256, requisiti (macOS 14+), toolchain e limiti non provati. Non usare `--generate-notes`: senza un tag precedente elencherebbe ogni PR dall'inizio del repository.
6. Pubblicare, con il tag sul commit stampato dallo script:

   ```sh
   git tag v<X.Y.Z> <commit> && git push origin v<X.Y.Z>
   gh release create v<X.Y.Z> \
     .build/release/SocialFrame-<X.Y.Z>-universal.dmg \
     .build/release/SocialFrame-<X.Y.Z>-arm64.dmg \
     --title "SocialFrame <X.Y.Z>" --notes-file <note.md>
   ```

Se la notarizzazione fallisce: `xcrun notarytool log <submission-id> --keychain-profile socialframe-notary` mostra il motivo.

`./scripts/release.sh <X.Y.Z> --unsigned` produce entrambi i DMG con firma ad hoc e senza notarizzazione, per provare i pacchetti senza certificato; accetta un albero non pulito, con un avviso.

## Controlli finali

Per ciascun DMG:

```sh
spctl --assess --type open --context context:primary-signature --verbose <dmg>   # accettato, Notarized Developer ID
xcrun stapler validate <dmg>
shasum -a 256 <dmg>
```

Poi, da una copia del DMG con l'attributo di quarantena (un DMG costruito in locale non lo ha, e senza quarantena Gatekeeper non esegue i controlli del download):

```sh
cp <dmg> <copia>.dmg
xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" <copia>.dmg
hdiutil attach -readonly -nobrowse -mountpoint <mnt> <copia>.dmg
spctl --assess --type execute --verbose <mnt>/SocialFrame.app   # accettato, Notarized Developer ID
lipo -archs <mnt>/SocialFrame.app/Contents/MacOS/SocialFrame
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' -c 'Print :CFBundleVersion' <mnt>/SocialFrame.app/Contents/Info.plist
```

Copiare l'app in una cartella di prova (non sovrascrivere un'eventuale copia in Applicazioni senza deciderlo), aprirla con nessun'altra istanza in esecuzione (`pgrep -x SocialFrame`) e provare apri, modifica, annulla, esporta.

## Verifica dello script — 19 novembre 2026

- `--unsigned`: DMG da 2,8 MB con `SocialFrame.app` e collegamento ad `Applications`; binario `x86_64 arm64`, `minos 14.0`, `sdk 27.0` su entrambe le architetture; versione 0.2.0 (build 27); risorse senza `SocialFrame_SocialCoreTests.bundle`; `codesign --verify --deep --strict` riuscito.
- Hardened runtime: una copia firmata ad hoc con `--options runtime` (identificatore distinto) si avvia e resta in esecuzione. Provato solo l'avvio, non modifica ed export.
- Percorso firmato: senza identità Developer ID lo script si ferma prima della build con il messaggio sui prerequisiti. **Firma Developer ID, notarizzazione e `spctl` non sono stati eseguiti**: sul Mac di sviluppo c'è solo il certificato Apple Distribution.
- `hdiutil` stampa un avviso di deprecazione (macOS 27 suggerisce `diskutil image`); il DMG viene creato correttamente.
- La build x86_64 non è stata avviata su un Mac Intel o con Rosetta.

## Verifica delle due varianti — 22 novembre 2026

- `swift test --enable-code-coverage`: **70 test passati**. `release.sh 0.2.0 --unsigned` esegue la build universale tramite `build-app.sh` e crea entrambi i DMG.
- DMG montati in sola lettura e verificati con `hdiutil verify`: universale **2.911.994 byte**, arm64 **2.239.073 byte**. Eseguibili rispettivamente **4.778.528** e **2.370.080 byte**; `lipo -archs` conferma `x86_64 arm64` e solo `arm64`.
- Entrambi contengono `SocialFrame.app`, collegamento ad `/Applications`, versione **0.2.0**, build **34**, minimo dichiarato **14.0**, metadati e risorse identici, lingue inglese/italiano e nessun bundle di test. `codesign --verify --deep --strict` riuscito sulle due app montate e sul bundle locale rimasto universale.
- Pacchetti di prova con firma ad hoc: **Developer ID, notarizzazione, ticket e `spctl` non verificati**. Nessun nuovo collaudo UI o avvio Intel/Rosetta; prima della pubblicazione resta il flusso apri/modifica/esporta dai pacchetti finali su un altro account o Mac. Le dimensioni possono variare con la firma e la notarizzazione.

## Verifica dopo il progetto Xcode (#17) — 3 dicembre 2026

Stato del branch di #19 sopra `main` a `54e0b19` (con #10–#17), versione scelta **0.1.0**. Toolchain locale **Xcode 27.2 (27B52)**, SDK macOS 27.2, Swift 6.4.2; la CI fissa Xcode 27.1 (27A9275).

- `swift test --enable-code-coverage`: **109 test superati** (81 SocialFrame, 28 SocialCore).
- `./scripts/release.sh 0.1.0 --unsigned` crea entrambi i DMG; `hdiutil verify` riuscito. Universale **3.075.636 byte**, eseguibile **5.143.392 byte**, `x86_64 arm64`; arm64 **2.336.341 byte**, eseguibile **2.538.336 byte**, solo `arm64`. `minos 14.0`, `sdk 27.2` su ogni architettura.
- Montati in sola lettura: `SocialFrame.app` e collegamento `Applications -> /Applications`; versione **0.1.0**, build **63** (numero di commit del branch: dopo il merge su `main` sarà diverso), `it.socialframe.editor`, minimo **14.0**, lingue `en`/`it`. `Contents/Resources` con `AppIcon.icns`, `SocialFrame_SocialCore.bundle`, `SocialFrame_SocialFrame.bundle`, `en.lproj`, `it.lproj`; nessun bundle di test; SHA-256 di ogni file delle risorse identici tra le due varianti. `codesign --verify --deep --strict` riuscito (firma ad hoc).
- Con Xcode 27.2 `swift build --arch x86_64` stampa un avviso nuovo: l'architettura x86_64 è deprecata. La build universale riesce comunque.
- Percorso firmato: con modifiche non committate lo script si ferma subito con un errore; con una versione non `X.Y.Z` rifiuta l'argomento. Sul Mac di rilascio ora c'è l'identità **Developer ID Application**; il profilo `socialframe-notary` non era ancora presente.
- **Firma Developer ID, notarizzazione, ticket e `spctl` non ancora eseguiti** in questa verifica; nessun collaudo dell'app dai DMG.
