# Toolchain della CI

La CI seleziona **Xcode 27.1, build 27A9275**, come l'ambiente locale usato per lo sviluppo e le verifiche del 12 novembre 2026. Il runner è `xcode-27` (Apple Silicon, macOS 27), attualmente in anteprima pubblica su GitHub Actions.

Il workflow imposta `DEVELOPER_DIR=/Applications/Xcode_27.1.app/Contents/Developer` per tutto il job: test e build usano lo stesso Xcode. Lo step iniziale controlla che il percorso esista, verifica versione e build esatte e stampa anche la versione Swift. Se GitHub rimuove quella toolchain, il job fallisce subito con un messaggio esplicito, invece di usare un'altra versione predefinita.

Prima la CI sceglieva soltanto `macos-15` e stampava `swift --version`: nei job della PR #1 il compilatore effettivo era quello di Xcode 16.4. La scelta attuale rende intenzionale la toolchain e documenta il disallineamento corretto. Non è previsto un secondo job con un compilatore precedente.

Il deployment target del prodotto resta **macOS 14** e il linguaggio resta Swift 5 con toolchain Swift 6. La versione del sistema usato per compilare non costituisce una prova del funzionamento su macOS 14 o su Intel, che richiedono verifiche separate.

Per aggiornare Xcode:

1. Verificare le versioni e i percorsi disponibili nell'immagine ufficiale del runner.
2. Allineare la toolchain locale scelta per il progetto, `DEVELOPER_DIR` e il controllo versione/build nello step Toolchain.
3. Eseguire `swift test --enable-code-coverage` e `./scripts/build-app.sh` con la nuova toolchain; verificare poi l'esito della CI remota.
4. Aggiornare questo documento con versione, build ed eventuale nuovo runner. L'aggiornamento dell'immagine GitHub resta indipendente dal pin di Xcode: non si tratta di un ambiente interamente congelato.

Fonti ufficiali consultate il 12 novembre 2026: [immagini disponibili](https://github.com/actions/runner-images#available-images), [software dell'immagine Xcode 27](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md#xcode). L'immagine `macos-26` elenca toolchain 26.x: per la 27.1 si usa l'immagine dedicata, senza installazioni o download di Xcode nel job.

## Quando parte la CI

- **Pull request:** a ogni PR verso qualunque branch.
- **Push:** solo su `main` (dopo un merge) e sui tag `v*` di release. I push sui branch delle PR non avviano un secondo job identico a quello della PR, quindi ogni PR usa un solo runner `xcode-27`.
- **Solo documentazione:** se tutti i file cambiati rientrano in `**/*.md`, `LICENSE`, `.agents/**`, `.claude/**` o `.codex/**`, la CI non parte (`paths-ignore`). Basta un file fuori da questo elenco perché parta per intero. Nessun test né script legge i file Markdown; le skill e le impostazioni degli agenti non entrano nella build.
- I tag ignorano i filtri sui percorsi: un tag di release avvia sempre la CI.
- Nessun check è richiesto su `main`. Se in futuro lo diventasse, una PR di sola documentazione resterebbe in attesa di un check che non parte: andrebbe aggiunto un job leggero sempre presente o tolto il filtro.

## Build del progetto Xcode

Dopo test e `build-app.sh`, lo step **Build Xcode project** costruisce `SocialFrame.xcodeproj` (ADR-019) in Release, universale e senza firma (`CODE_SIGNING_ALLOWED=NO`), con lo stesso `DEVELOPER_DIR`: la toolchain fissata non cambia. Poi controlla che il binario registri un SDK macOS 26 o successivo (altrimenti AppKit disattiverebbe il design di sistema), che il bundle contenga `it.lproj`, `en.lproj`, i bundle di risorse di `SocialCore` e `SocialFrame` e l'icona, e che non contenga bundle di test. I dati derivati vanno in `.build/xcode`, già ignorato da git.

Lo step è stato eseguito in locale con lo script estratto dal workflow (Ruby/Psych), da `.build/xcode` vuoto, il 3 dicembre 2026: riuscito con Xcode 27.2 (27B52), `sdk 27.2`. In locale non c'era Xcode 27.1: il formato del progetto (`objectVersion 60`) è aperto da Xcode 15 e successivi, ma la prova sul runner 27.1 è quella della CI remota.

## Verifica della configurazione

Il workflow è stato letto con Ruby/Psych e il suo step Toolchain estratto e verificato con `bash -n`. Lo step è riuscito sulla toolchain locale Xcode 27.1/build 27A9275, usando il percorso locale equivalente `/Applications/Xcode.app/Contents/Developer`. Due prove negative, percorso assente e risposta di una versione diversa, hanno prodotto l'errore atteso.

Nel branch CI basato su `main` sono passati tutti i 38 test con coverage ed è riuscita la build release dell'app. Queste prove non attestano l'assegnazione del runner GitHub in anteprima né l'esecuzione remota, il cui risultato è nei check della PR. Nessuna modifica al comportamento dell'app e nessun nuovo collaudo UI richiesto da questo intervento.
