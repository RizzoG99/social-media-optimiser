# Rilascio su GitHub Releases

`scripts/release.sh <X.Y.Z>` prepara due installer in `.build/release/`, per macOS 14+:

- `SocialFrame-<X.Y.Z>-universal.dmg`: per Mac Apple Silicon e Intel (arm64 + x86_64).
- `SocialFrame-<X.Y.Z>-arm64.dmg`: solo per Mac Apple Silicon, con un eseguibile più piccolo.

Entrambe le app sono firmate **Developer ID** con hardened runtime; ciascun DMG viene firmato, notarizzato da Apple e riceve il proprio ticket. Chi le scarica le apre senza avvisi di Gatekeeper, anche offline. Su Apple Silicon entrambe eseguono lo stesso codice arm64 in modo nativo: la variante dedicata riduce il pacchetto, senza un vantaggio di velocità promesso.

Una build ad hoc (`build-app.sh`) va bene solo sul Mac che l'ha compilata: scaricata da un altro Mac viene bloccata ("impossibile aprire") e da macOS 15 il clic destro › Apri non basta più. Non pubblicarla come release.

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

1. Unire il lavoro su `main`, aggiornarlo e partire da un albero pulito (lo script avvisa se ci sono modifiche non committate).
2. `swift test --enable-code-coverage`.
3. `./scripts/release.sh 0.2.0`. Lo script:
   - compila universale con `SOCIALFRAME_UNIVERSAL=1 ./scripts/build-app.sh` (stesso bundle di sviluppo: SDK registrato con `vtool`, localizzazioni, solo le risorse dei target dell'app);
   - crea due copie indipendenti del bundle; nella variante Apple Silicon estrae la slice arm64 dalla stessa build universale prima della firma;
   - scrive nelle copie `CFBundleShortVersionString` = versione e `CFBundleVersion` = numero di commit (`git rev-list --count HEAD`); `Resources/Info.plist` nel repository e il bundle locale di sviluppo non cambiano versione;
   - firma ciascuna app con `--options runtime --timestamp` (nessun entitlement: l'app non usa sandbox, rete né JIT);
   - crea ciascun DMG con il collegamento ad Applicazioni, lo firma, lo invia a `notarytool` e attende l'esito, applica e convalida il ticket, verifica con `spctl`;
   - stampa SHA-256 e i comandi di pubblicazione.
4. Aprire entrambi i DMG su un account o un Mac diverso e provare l'app (apri, modifica, esporta) prima di pubblicare. Verificare anche la variante universale su Intel o con Rosetta.
5. Pubblicare:

   ```sh
   git tag v0.2.0 && git push origin v0.2.0
   gh release create v0.2.0 \
     .build/release/SocialFrame-0.2.0-universal.dmg \
     .build/release/SocialFrame-0.2.0-arm64.dmg \
     --title "SocialFrame 0.2.0" --generate-notes
   ```

Se la notarizzazione fallisce: `xcrun notarytool log <submission-id> --keychain-profile socialframe-notary` mostra il motivo.

`./scripts/release.sh 0.2.0 --unsigned` produce entrambi i DMG con firma ad hoc e senza notarizzazione, per provare i pacchetti senza certificato.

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
