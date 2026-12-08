# Scenari di test e accettazione

## Editor con maniglie e vista indipendente

- Aprire una foto: aperto solo il gruppo del formato selezionato; espandere e richiudere più gruppi senza cambiare il preset.
- Scegliere sfondo bianco/nero/grigio da Vista › Sfondo e dal menu contestuale del canvas (clic destro su foto e su sfondo): la voce spuntata coincide nei due menu, la scelta resta dopo il riavvio; verificare che il canvas non sia incluso nell’export (#12).
- Ritagliare da ogni bordo e angolo, applicare, annullare/ripristinare; ripetere con rotazione, livellamento, timbri e limite 8×. Esc conserva geometria e timbri.
- Riattivare Ritaglia dopo lo zoom: il contesto più ampio e la selezione devono ricostruire l’inquadratura corrente. Applica senza movimento non aggiunge undo e conserva timbri.
- In Inquadratura e Strumenti nessuna griglia con Regola dei terzi scelta; in Ritaglia la griglia è dentro la selezione e la segue trascinando maniglie d’angolo e di lato; fuori dalla selezione nessuna linea. Tornando a Ritaglia tipo e opacità sono quelli scelti (#10, #13).
- In Ritaglia trascinare dentro la selezione: la selezione segue il puntatore, si ferma ai bordi del contesto, cursore a mano aperta/chiusa dentro, di ridimensionamento sui lati interi (trascinabili) e sulle maniglie, diagonale sugli angoli, freccia fuori; frecce con il canvas a fuoco spostano dell’1%. Applica, un solo annulla torna all’inquadratura precedente; Esc scarta lo spostamento; esportare (#14).
- Importare oltre 100 foto e, durante l’import, muovere e fermare il mouse sulla foto: la mano resta stabile (#53). Trascinando è chiusa; con il timbro clone è un mirino.
- Doppio clic foto alterna Adatta/100% senza cambiare la composizione; controllare griglie, coordinate clone e Spazio+drag della vista.
- Doppio clic slider ripristina il default; undo geometrico torna direttamente al valore precedente, senza il primo clic intermedio.
- Confrontare i quattro livelli di nitidezza a 100% su dettagli e superfici uniformi. Esportare JPEG/PNG con dimensioni e sRGB corretti.
- Ripetere in italiano/inglese, con numeri locali, finestra minima, accessibilità e Riduci movimento.
- Mostra originale (#15, ADR-017): con zoom, livella, quarto di giro, timbri e formato 4:5, toolbar o Vista › Mostra originale (⇧⌘O) mostrano la foto intera orientata nel suo rapporto con l’etichetta “Originale”; trascinamento, frecce, ⌘Z, ⌘L e zoom della vista non hanno effetto; disattivando torna il risultato identico e l’export non cambia. Si chiude cambiando strumento, formato o foto; VoiceOver legge nome e stato dell’interruttore e “Originale” sul canvas.
- Shell (ADR-013): titolo = nome del file, sottotitolo con preset e pixel; ogni comando della toolbar raggiungibile anche dal menu con la stessa disabilitazione; Adatta/Dimensioni reali/Ingrandisci/Riduci dal menu Vista e disattivati durante il ritaglio; un solo Esporta prominente; inspector senza etichette doppie; alla larghezza minima con inspector aperto il sistema gestisce l’overflow della toolbar.

Questa matrice comprende scenari automatici e manuali. Lo stato di esecuzione è riportato sotto e in `verifica.md`.

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-01 | Aprire JPEG e PNG in orientamento EXIF diverso | Anteprima orientata correttamente; sorgente invariato. |
| T-01a | Importare una foto Fujifilm da circa 40,2 MP | Import accettato se il file è entro 512 MB; un eventuale limite configurato a 40 MP non deve rifiutarlo. |
| T-01b | Tentare import oltre 120 MP o oltre 512 MB | Rifiuto prima della decodifica completa, messaggio esplicito e nessun crash/pressione memoria anomala. |
| T-02 | Selezionare ciascun preset e spostare/ingrandire l’immagine | Rapporto e tela rimangono costanti; pan/zoom influenzano solo la composizione. |
| T-03 | Raddrizzare con angolo e ruotare a passi antiorari | Preview coerente; bordi fuori tela non compaiono nell’export; parametri reversibili e direzione CCW coerente con il controllo UI. |
| T-04 | Annullare/ripristinare più modifiche | Stato torna al punto richiesto, senza degradare o riscrivere l’originale. |
| T-05 | Impostare sorgente clone con click e applicare timbri con click distinti sulla destinazione | Campioni provengono dalla sorgente corretta; ogni timbro è discreto e annullabile. Non si attende una pennellata continua. |
| T-06 | Cambiare ciascuno dei parametri geometrici del crop dopo clone | Una nota persistente comunica che sorgente/timbri clone saranno cancellati; il cambio procede senza dialogo. Undo ripristina geometria/preset e timbri. |
| T-07 | Salvare e riaprire la foto esportata | Il risultato clone è incluso nei pixel esportati. Non si promette di riaprire una sessione modificabile in v0.1. |
| T-08 | Esportare ogni preset in PNG e JPEG | Dimensioni esatte, formato corretto, profilo sRGB e fondo bianco opaco in entrambi i formati; JPEG decodificabile e qualità coerente col controllo. Output oltre 40 MP rifiutato. |
| T-09 | Riaprire export in ImageIO o strumento indipendente | Dimensioni, orientamento e spazio colore verificabili; metadata non necessari rimossi o gestiti con criterio documentato. |
| T-10 | Sorgente con alpha esportata in PNG e JPEG | Entrambi gli export appiattiti su bianco e visivamente coerenti in preview; PNG non contiene trasparenza. |
| T-11 | File corrotto, non supportato o enorme | Errore leggibile; nessun crash; memoria rilasciata. Definire limiti operativi prima dell’implementazione. |
| T-12 | File sorgente ed export con stesso nome | Salvataggio tramite dialogo; sorgente non sovrascritto accidentalmente. |
| T-13 | Preset con stato “raccomandato” o “non verificato” | UI non lo etichetta come requisito obbligatorio; mostra piattaforma, destinazione e fonte/stato. |
| T-14 | Verifica offline | Import, modifica, clone, preview ed export funzionano con rete disattivata; nessuna richiesta di rete per immagini. |
| T-15 | Crop profilo/banner e ridimensionamento finestra | Guide e safe area restano indicative; canvas si adatta senza presentare simulazione come identica a ogni vista social. |
| T-16 | Usare sidebar e toolbar a finestra stretta | Sidebar nascondibile; azioni essenziali accessibili; toolbar segue overflow di sistema. |

## Stato della verifica

14 test automatici passati: 8 core e 6 model, inclusi export JPEG e PNG per tutti i preset, profili colore, otto orientamenti EXIF, mappe pixel e angoli RGB pieni. Lo scenario model copre apertura, anteprima, modifica, export e import fallito. Le verifiche manuali eseguite e i controlli ancora da fare sono riportati in `verifica.md`.

## Verifiche manuali di prodotto

- Confrontare composizione export e preview per immagini landscape/portrait, soggetto vicino ai bordi e alpha trasparente.
- Controllare i preset contro i link ufficiali in `preset-e-fonti.md` a ogni release; aggiornare data e classificazione se cambiano le pagine.
- Caricare manualmente file campione sulle piattaforme solo come controllo empirico; annotare account/client/data. Non usare l’esito per promettere validità universale o assenza di compressione.

## Nuovi scenari — autolivellamento e griglie

- Orizzonte inclinato: Autolivella applica una sola modifica; ⌘Z ripristina angolo e timbri, ripristina riapplica l’angolo.
- Immagine uniforme, risultato assente/non affidabile o analisi fallita: foto e cronologia intatte, messaggio comprensibile.
- Modifica manuale durante l’analisi: il risultato precedente non sovrascrive la nuova inquadratura.
- Passaggio tra griglie: verificare linee e visibilità con foto verticali/orizzontali; nessuna modifica allo stato di editing. L’export non deve includere guide.
- Verificare fotografie reali con orizzonti inclinati nei due versi, un angolo manuale già presente e una rotazione di 90°: l’analisi Vision dipende dal contenuto e non è sostituibile dai soli test sulla conversione degli angoli.

## Set di foto e pellicola (F-11…F-13, ADR-014)

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-17 | Aprire 5 foto con selezione multipla, poi una cartella con sottocartelle e file non immagine | Tutte in pellicola con miniatura, ordine del Finder, solo primo livello; la prima foto nuova è attiva. |
| T-18 | Aggiungere file già presenti, anche tramite symlink | Nessun doppione; messaggio se nessuna foto nuova. |
| T-19 | Modificare foto 1 (preset, rotazione, timbri), passare alla 3 e tornare | Modifiche, preset e annulla/ripristina della foto 1 intatti; la foto 3 ha cronologia propria. |
| T-20 | Selezionare rapidamente più foto | Si apre solo l’ultima richiesta; nessuna modifica durante l’apertura. |
| T-21 | Con foto nel progetto aprire altre foto: Aggiungi al progetto, Nuovo progetto, Annulla; ripetere con soli file illeggibili (#37) | Aggiungi le mette in coda; Nuovo progetto apre una nuova finestra "Senza titolo" con le foto e il progetto di partenza resta identico (foto, modifiche, cronologia, stato modificato); Annulla non cambia nulla; un import fallito conserva set, foto e cronologia. |
| T-22 | Badge dopo modifica, export singolo, nuova modifica e annulla | Modificata → esportata → modificata → esportata. |
| T-23 | Rimuovere la foto selezionata, una non selezionata e l’ultima | Conferma solo con modifiche non esportate; si seleziona la vicina; con l’ultima l’editor torna vuoto; file su disco invariati. |
| T-24 | ⌘← / ⌘→ ai bordi, frecce con focus nella pellicola, Vista › Nascondi pellicola | Navigazione ferma ai bordi; frecce sul canvas continuano a spostare l’inquadratura. |
| T-25 | Esporta tutto in una cartella con un file omonimo; ripetere con Sostituisci | Una sola domanda; Mantieni entrambi aggiunge `-2`; ogni file ha le dimensioni del preset della sua foto; badge “esportata”. |
| T-26 | Esporta tutto nella cartella degli originali con un nome che coincide con un originale del set | L’originale resta intatto; la copia riceve un suffisso. |
| T-27 | Uscire con foto modificate e non esportate (rivisto con #37) | Nessun avviso "Uscire senza esportare?": i progetti con nome sono già salvati; un "Senza titolo" con foto segue il comportamento di sistema di `NSDocument`. |

## Valutazione delle foto (F-15, ADR-018)

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-28 | Valutare con toolbar, menu Immagine, menu contestuale e tasti P / X / U su canvas e pellicola; cambiare foto e tornare | Ogni foto conserva la propria valutazione; badge e attenuazione in pellicola; VoiceOver legge valutazione e stato; interruttori della toolbar seguono la foto attiva. |
| T-29 | Modificare, ⌘Z, poi valutare; ⌘Z e ⇧⌘Z | La valutazione non entra in cronologia: Ripristina resta disponibile, ⌘Z non la toglie, il badge di stato non cambia. |
| T-30 | Scrivere “p”, “x”, “u” nei campi dell’inspector e nel nome del pannello Esporta; ⌘X in un campo | Il testo si inserisce, nessuna valutazione; ⌘X taglia. |
| T-31 | ⇧P / ⇧X in sequenza, anche con Nascondi rifiutate | Valuta e passa alla successiva visibile, un solo passo; all’ultima foto resta lì. |
| T-32 | Filtro Mi piace / Nascondi rifiutate, anche senza foto visibili | Set ed export invariati; la foto attiva nascosta lascia il posto alla successiva visibile; senza foto visibili messaggio e Mostra tutte, l’editor resta sulla foto. |
| T-33 | Esporta tutto con una foto rifiutata, anche con un file omonimo nella cartella; poi tutte rifiutate | La rifiutata è saltata e indicata nel riepilogo, nessuna domanda per il suo nome; con tutte rifiutate il comando è disabilitato; Esporta… esporta comunque la foto attiva rifiutata. |
| T-34 | Foto rifiutata con modifiche: rimuoverla (con #37 Sostituisci e l'avviso di uscita non esistono più) | Nessuna conferma per quella foto; il badge “modificata” resta visibile. |


## Progetto Xcode (ADR-019)

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-35 | Aprire `SocialFrame.xcodeproj`, schema SocialFrame del progetto, Run in Debug e build Release | App con icona, interfaccia nella lingua di sistema (italiano con `-AppleLanguages (it)`), barra e vetro di sistema; `xcrun vtool -show-build` riporta `minos 14.0` e l'SDK reale senza `vtool`; nessun bundle di test nelle risorse. |
| T-36 | Aggiungere una lingua UI in `Sources/SocialFrame/Resources` senza aggiornare il progetto | `XcodeProjectTests` fallisce finché la lingua non è nei gruppi varianti del progetto e in `CFBundleLocalizations`. |
| T-37 | `swift test --enable-code-coverage`, `./scripts/build-app.sh` e `SOCIALFRAME_UNIVERSAL=1 ./scripts/build-app.sh` dopo la modifica del package | Comandi e percorso del bundle invariati; binario universale con SDK reale registrato da `vtool`. |

## Foto non disponibili (F-16, ADR-020)

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-38 | Importare 4 foto da una scheda, modificarne 2 (una attiva), espellere la scheda | Le 4 celle mostrano il badge e VoiceOver legge "non disponibile, scheda «NOME» espulsa"; la foto attiva resta modificabile, la barra di stato lo spiega; nessun badge "modificata" cambia. |
| T-39 | Dopo T-38, scorrere con ⌘→ e selezionare una foto non disponibile; valutarla con P e rimuoverne un'altra | Nessun avviso modale; miniatura con "Reinserisci «NOME»…"; modifica ed export singolo disattivati; valutazione applicata; rimozione con conferma se ha modifiche. |
| T-40 | Reinserire la scheda; ripetere con un volume omonimo già montato (percorso `NOME 1`) e con una rinomina nel Finder | Le foto tornano disponibili con modifiche, preset, cronologia e valutazione; selezionandole si aprono; i percorsi aggiornati non creano doppioni all'import. |
| T-41 | Inserire un'altra scheda con lo stesso nome di volume e gli stessi nomi di file | Le foto restano non disponibili con motivo "file diverso"; nessuna foto si apre con le modifiche di un'altra. |
| T-42 | Esporta tutto con la scheda espulsa: foto attiva modificata, altre non disponibili, una rifiutata; poi tutte non disponibili tranne una rifiutata | Esportata la foto attiva; non disponibili e rifiutata saltate ed elencate a parte nel riepilogo; nessuna domanda di conflitto per i loro nomi; nel secondo caso il comando è disabilitato. |
| T-43 | Con la scheda montata, rinominare o spostare nel Finder il file di una foto non attiva e selezionarla; poi rimetterlo a posto e riselezionarla | Messaggio "file mancante" senza errore generico; al ritorno del file la foto si apre. Un file corrotto dà invece l'errore di oggi. |
| T-44 | Foto JPEG attiva da un volume esterno; espellere a forza (`hdiutil detach -force` per un'immagine disco, o togliere la scheda), poi trascinare, Autolivella, Mostra originale, esportare | Nessun crash; anteprima, analisi ed export usano i dati in memoria; export con le dimensioni del preset. |
| T-45 | Aprire con ⌘O la cartella degli scatti di una scheda SD (o di un'immagine disco ExFAT montata) con set vuoto; Importa con la spunta selezionata, in una cartella nuova creata dal pannello | Domanda con spunta mostrata; pannello su Immagini; avanzamento in barra di stato; file con stessi nomi, contenuto e date; set con i percorsi sul Mac; scheda invariata. Espellendo la scheda il set resta utilizzabile. |
| T-46 | Ripetere T-45 nella stessa cartella, poi con un file omonimo ma diverso già presente | Nessuna nuova copia per i file identici e nessun doppione nel set; il file diverso resta intatto e la copia riceve `-2`. Il pannello parte dall'ultima cartella usata. |
| T-47 | Progetto con foto modificate; trascinare file dalla scheda; spunta selezionata, Nuovo progetto → cartella nella nuova finestra; ripetere con Annulla a ogni passo, con Interrompi copia e con la spunta tolta (rivisto con #37) | Una sola domanda d'import con la spunta; il pannello "Copia qui" compare sulla finestra del nuovo progetto, che fa la copia; con Annulla o Interrompi nessun cambiamento nel progetto di partenza; senza spunta il nuovo progetto importa dalla scheda. |
| T-48 | Selezione mista: file del Mac e file della scheda, prima senza spunta e poi con la spunta | Senza spunta import come oggi; Copia copia solo i file della scheda; ordine del set invariato. Nessuna domanda per una selezione solo sul Mac, per i file trascinati da Foto e per un volume di rete. |
| T-49 | Interrompi copia a metà; poi ripetere la copia; poi espellere la scheda durante una copia | Nessun file temporaneo o parziale nella cartella; le copie complete restano e la ripetizione le riusa; espulsione: riepilogo dei file non copiati, le copie complete nel set. |
| T-50 | Destinazione sulla scheda stessa; destinazione con spazio insufficiente (immagine disco piccola); file oltre 512 MB | Destinazione rifiutata con messaggio; spazio: nessuna copia e messaggio con i due valori; file troppo grande non copiato e indicato nel riepilogo. |

## Progetti (F-18, ADR-022)

Con #37 entrano finestre, menu, instradamento e originali alla riapertura. Le parti che riguardano benvenuto e Recenti entrano con #38 (T-51, T-52, T-54, T-58; test del model in `WelcomeTests`, senza finestre a schermo: non sono XCUITest); Individua… con #39 (T-62…T-64); stato modificato dopo Annulla con #41 (T-65, test del documento in `ProjectDocumentTests`). T-57 è coperto dai test automatici del formato (`ProjectFileTests`, `ProjectModelTests`). I test model di `MultiProjectTests`, `FinderOpenTests` e `ImportCopyTests` coprono parte di T-55, T-56, T-58…T-61 senza finestre visibili: non sono XCUITest.

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-51 | Avvio senza finestre ripristinate; Nuovo progetto; importare 5 foto, modificarne 3, valutarne 2, esportarne 1; ⌘Q; riaprire l'app. Poi togliere "Mostra questa finestra all'avvio", chiudere tutto, riavviare e fare clic sull'icona nel Dock | Al primo avvio compare il benvenuto (non un "Senza titolo"), che si chiude quando il progetto si apre; con progetti ripristinati nessun benvenuto in più; senza la spunta nessuna finestra all'avvio e il clic sul Dock mostra il benvenuto; ⌘Q con un progetto aperto non fa comparire il benvenuto; nessun avviso "Uscire senza esportare?"; alla riapertura il progetto torna come lasciato o secondo l'impostazione di sistema, annotata in `verifica.md`. |
| T-52 | ⌘S con nome in una cartella; chiudere; riaprire con File › Apri…, dal Finder, dai Recenti del benvenuto (doppio clic; frecce e Invio; VoiceOver) e da File › Apri recente; rinominare il progetto; spostarlo nel Cestino ed eliminarlo dal Finder, poi aprirlo dai Recenti; Rimuovi dai recenti e Cancella menu | Foto, ordine, formati, modifiche, valutazioni, badge e foto attiva identici; ⌘Z disattivato; titolo = nome del progetto, sottotitolo = foto e formato. Recenti con nome, cartella e data, aggiornati dopo salvataggio, apertura e rinomina; VoiceOver legge nome, cartella e data; progetto mancante: "Non trovato" e avviso con Rimuovi dai recenti; le altre voci restano nello stesso ordine. |
| T-53 | Modificare un progetto salvato, attendere che AppKit scriva lo stato delle finestre (riga `writing records` in `/usr/bin/log stream --predicate 'category == "StateRestoration"'`, oppure almeno 90 s dall'apertura del progetto: in un'app inattiva da qualche minuto la scrittura arriva circa 60 s dopo, ADR-022), terminare l'app con `kill -9` e riaprirla; poi File › Ripristina a › Sfoglia tutte le versioni… | Il progetto torna con il ripristino delle finestre; modifiche presenti fino all'ultimo salvataggio automatico; versioni precedenti consultabili e ripristinabili (su APFS); la finestra delle versioni non diventa il progetto attivo dei menu. |
| T-54 | Chiudere un "Senza titolo" con foto (prima Annulla, poi Elimina), poi uno vuoto; chiudere l'ultima finestra; ⇧⌘1 con un progetto aperto | Foglio di sistema Salva…/Elimina/Annulla per il primo (con Annulla il benvenuto non compare), nessuna domanda per il vuoto e nessun file in `~/Library/Autosave Information`; chiuso l'ultimo progetto ricompare il benvenuto; ⇧⌘1 lo mostra accanto ai progetti, con i comandi di progetto spenti finché sta davanti. |
| T-55 | Nel Finder rinominare e spostare un originale; spostare progetto e cartella foto insieme; modificare un originale al suo posto; sostituirlo con un altro file con lo stesso nome; aprire con la scheda tolta; salvare con nome dopo aver espulso il volume del progetto | Rinomina/spostamento seguiti dal segnalibro senza segnare il progetto modificato; percorso relativo trovato; file modificato disponibile con l'avviso in barra di stato; file diverso "non disponibile"; scheda: "Reinserisci «NOME»" con il nome letto dal segnalibro, inserendola le foto tornano. |
| T-56 | Due progetti in due finestre, con una foto in comune; usare menu e scorciatoie (⌘Z, ⌘L, P, ⌘S, Esporta tutto) alternando le finestre; riaprire un progetto già aperto; portare davanti una finestra che non è un progetto | I comandi agiscono solo sulla finestra principale; modifiche indipendenti; nessuna seconda finestra per lo stesso progetto; senza progetto davanti i comandi di progetto sono disattivati, Nuovo progetto e Apri… no. |
| T-57 | Aprire la fixture v1, un progetto con `formatVersion` futuro, uno con preset non più nel catalogo, uno con `project.json` corrotto | v1 aperto e salvato nel formato corrente; futuro rifiutato con messaggio e file intatto; preset personalizzato con nota; corrotto: errore, file intatto. |
| T-58 | Aprire immagini con Apri con / Dock senza finestre e con un progetto in primo piano; trascinare foto, poi un `.socialframe`, sul benvenuto; Importa foto… (⇧⌘I) in un progetto vuoto e con il benvenuto davanti; aprire insieme un `.socialframe` e due foto; ⌘O con un progetto e senza finestre; scegliere un `.socialframe` come cartella in Apri… | Senza finestre o dal benvenuto: nuovo progetto con tutte le foto in un solo import, e il benvenuto si chiude; un `.socialframe` trascinato si apre; Importa foto… attivo solo con un progetto davanti; con un progetto: Aggiungi al progetto / Nuovo progetto; con file misti il progetto si apre e le foto vanno al progetto che era davanti prima; un progetto non è mai trattato come cartella di foto; originali invariati byte per byte. |
| T-59 | Con due progetti aperti avviare Esporta… nel primo, portare davanti il secondo, poi tornare; chiudere il progetto mentre il pannello è aperto | Il pannello resta foglio della finestra del progetto che l'ha chiesto; nessun pannello sulla finestra sbagliata; chiudendo il progetto il foglio si chiude con lui. |
| T-60 | Esporta… ed Esporta tutto con Sostituisci in una cartella che contiene l'originale di una foto di un altro progetto aperto | L'originale dell'altro progetto non viene sostituito: export singolo rifiutato con messaggio, Esporta tutto con suffisso. |
| T-61 | Progetto da 500 foto: aprirlo, trascinare il pan mentre il salvataggio automatico scrive, alternare le finestre | Nessun blocco percepibile: lettura, decodifica e ricerca degli originali fuori dal MainActor; misure in `verifica.md`. |
| T-62 | Scheda (immagine disco exFAT) tolta con una foto modificata; Individua… dal canvas su una copia identica sul Mac; poi dal menu contestuale della pellicola su un'altra foto, scegliendo un file diverso: prima Annulla, poi Usa questo file; Annulla nel pannello; scegliere un file già nel progetto | Pannello come foglio della finestra del progetto, nella cartella salvata; copia identica: nessuna domanda, foto modificabile con le sue modifiche, progetto modificato; file diverso: "Usa questo file?", Annulla non cambia nulla; pannello annullato: nulla cambia; file già nel progetto: messaggio in barra di stato. |
| T-63 | Dopo T-62 salvare, chiudere, reinserire la scheda e riaprire; poi Sposta in… e Rinomina… del progetto e Salva con nome… in un'altra cartella, con una modifica dopo ciascuno | Le foto individuate restano sui file scelti (non tornano alla scheda); `project.json` ha il percorso relativo calcolato dalla nuova posizione dopo ogni salvataggio e lo stesso segnalibro. |
| T-64 | Copiare progetto e cartella delle foto su un'altra immagine disco ed espellere la prima; sostituire la scheda con un'altra con gli stessi nomi; modificare un originale al suo posto | Copia: foto disponibili dal percorso relativo; altra scheda: "file diverso" con Individua… che chiede conferma; originale modificato: disponibile con l'avviso in barra di stato. |
| T-65 | Progetto con nome appena salvato: Ruota 90°, poi Modifica › Annulla, poi Ripristina, poi ⌘S e Annulla; con due foto ruotare la prima, passare alla seconda, raddrizzarla, annullare, tornare alla prima e annullare; filtro della pellicola cambiato e rimesso; poi rinominare e spostare un originale nel Finder, chiudere, riaprire dai Recenti, Ruota e Annulla; con una scheda esterna, espellerla e reinserirla, Ruota e Annulla | Titolo senza "Modificato" dopo l'Annulla che torna allo stato salvato, con "Modificato" dopo Ripristina; dopo ⌘S è Annulla a rimetterlo; con due foto "Modificato" sparisce solo all'ultimo Annulla; il filtro non cambia nulla; originali ritrovati dal segnalibro o scheda reinserita non lasciano "Modificato" dopo Annulla. Vale anche se il salvataggio automatico ha già scritto la rotazione (dal menu parte circa 100 ms dopo): il file torna senza rotazione con il salvataggio automatico successivo. Una valutazione messa e tolta dopo un salvataggio automatico, con la rotazione ancora presente, lascia "Modificato". |

Con #39 (5 dicembre 2026) T-62…T-64 sono coperti dai test model di `LocateOriginalTests` (pannello sostituito, volumi simulati con cartelle temporanee, documento reale per Sposta in, Rinomina e Salva con nome); non sono XCUITest e non sono ancora collaudati a schermo.
