# Decisioni architetturali (ADR)

## ADR-022 — Progetti `.socialframe` (bozza: formato, documento, finestre e originali)

**Stato:** proposta, 5 dicembre 2026 (#36, passo 1 di #33; #43, passo 2; #37, passo 3). Questa bozza copre il formato, il model, il documento `NSDocument`, le finestre dei progetti, i menu, l'instradamento dei file aperti e la ricerca degli originali alla riapertura; benvenuto e Recenti (#38) e Individua… (#39) la completeranno, e #41 la porterà ad "accettato" con la nota su ADR-005.

**Contesto:** il set vive solo in memoria (ADR-005, ADR-014). Per riprendere una sessione serve un file che descriva foto, modifiche e impostazioni senza copiare gli originali e senza legare il formato ai nomi interni del motore.

**Decisione (formato):**
- **Pacchetto** `.socialframe`: `project.json` più `Thumbnails/<id>.jpg` (lato massimo 160 px, sRGB su bianco, JPEG). Gli originali non entrano nel pacchetto né vengono modificati. Lettura e scrittura passano da `FileWrapper` (`ProjectPackage`), fuori dal MainActor, come richiederà `NSDocument`.
- **DTO espliciti** in `ProjectFile.swift` (`ProjectFile`, `SettingsRecord`, `PhotoRecord`, `SnapshotRecord`, `PresetRecord`, `EditRecord`, `CloneRecord`, `SourceRecord`, `VolumeRecord`) con `CodingKeys` e valori enumerati scritti a mano (nitidezza, griglia, valutazione, piattaforma). Mai `Codable` sintetizzato su `EditState`, `Preset` o `FileOrigin`: un rinomino nel motore non cambia il file. `SocialCore` non conosce il formato; le mappature `EditState ⇄ EditRecord` stanno nell'app e vanno aggiornate insieme.
- **Contenuto:** `formatVersion`, `writer`, `activePhotoID` (anche se il filtro la nasconde), impostazioni del lavoro (formato e qualità d'export, griglia e opacità, guide della destinazione) e, per foto nell'ordine del set: id, valutazione, preset, modifica, snapshot preservato ed esportato (badge di F-12), riferimento all'originale. **Mai salvati:** cronologia, filtro della pellicola, `EditorViewState`, disponibilità di F-16, visibilità della pellicola e sfondo del canvas (preferenze dell'app).
- **Versione e migrazioni:** si legge prima `formatVersion` (solo interi). Più recente → `ProjectFileError.newerVersion`, il file non si apre e non si riscrive; più vecchia → catena di passi puri sull'oggetto JSON in memoria (`ProjectMigration.steps`, vuota per la v1); senza versione, o JSON illeggibile → `.damaged`. Il formato corrente si scrive solo al salvataggio successivo.
- **Lettura tollerante:** chiavi sconosciute ignorate; campi mancanti o di tipo inatteso ai valori iniziali; valori enumerati sconosciuti al valore iniziale (nitidezza → nessuna); valori fuori dai limiti dell'editor riportati nei limiti; foto o timbri illeggibili scartati singolarmente; id ripetuti rinnovati; miniatura mancante o illeggibile → segnaposto.
- **Preset per id** con piattaforma, nome e dimensioni di riserva: id nel catalogo → la modifica usa il preset del catalogo, mentre gli snapshot preservato ed esportato con dimensioni diverse restano com'erano, così la foto risulta modificata dopo un aggiornamento delle specifiche (`PresetRecord.recordedPreset`); miniature troncate (senza marcatore di fine JPEG) contano come illeggibili; id assente → preset personalizzato con i valori salvati (`Preset.isInCatalog`, nota "Formato non più nel catalogo").
- **Riferimento all'originale (`source`):** segnalibro normale, non security-scoped (l'app non è in sandbox), con nome e UUID del volume, dimensione e data; percorso relativo alla cartella del progetto (assente se l'unico antenato comune è la radice); percorso assoluto; identità di F-16 (volume, percorso nel volume, dimensione, data). Le date sono secondi dal 2001 in `Double`, senza arrotondamenti, perché F-16 le confronta esattamente. Il segnalibro si crea all'import fuori dal MainActor e si conserva anche quando il file non è raggiungibile. La risoluzione alla riapertura è descritta sotto (#37).
- **Model:** `PhotoItem.id` arriva dall'`init`. `EditorModel.projectSnapshot()` è una fotografia di valori `Sendable` (`ProjectSnapshot`) presa sul MainActor senza `stashActive`; miniature e segnalibri sono già pronti, quindi solo copie. `restore(from:)` ricarica foto, impostazioni e foto attiva con cronologia vuota e filtro azzerato, senza segnalare modifiche. `onPersistentChange`, iniettata, scatta per import, modifica (anche annulla/ripristina), preset, valutazione, ordine, selezione, impostazioni, export completato e rimozione; durante un gesto continuo solo alla fine e solo se il risultato è diverso dall'inizio; mai per filtro, stato di vista, disponibilità o miniature.

**Decisione (documento, #43):** architettura C dell'analisi, provata nel prototipo #42 (scartato; si riprendono solo le scelte provate).
- **Classe e tipo:** `SocialFrameProject: NSDocument` (`ProjectDocument.swift`) vive nella libreria `SocialFrame` con nome Objective-C esplicito (`@objc(SocialFrameProject)`); `Resources/Info.plist` la indica in `NSDocumentClass` di `CFBundleDocumentTypes` (ruolo Editor, `LSTypeIsPackage`) ed esporta il tipo `it.socialframe.project` (`UTExportedTypeDeclarations`, estensione `socialframe`, conforme a `com.apple.package`). `NSDocumentController` standard la trova nei bundle di `build-app.sh` e di Xcode, senza controller personalizzato.
- **Nessun `UndoManager`:** la cronologia resta quella del model (ADR-014). Il documento possiede il model senza osservarlo (ADR-016) e gli inietta `onPersistentChange` → `updateChangeCount(.changeDone)`. Lo stato salvato lo decide il contatore di `NSDocument`: il salvataggio segna salvate solo le modifiche contate all'inizio, quindi una modifica arrivata durante la scrittura resta da salvare.
- **Salvataggio:** `autosavesInPlace` vero e `canAsynchronouslyWrite` vero per ogni operazione. La fotografia (`model.projectSnapshot()` e destinazione del pacchetto) si prende sempre sul MainActor e mai riusata: per le scritture asincrone in `canAsynchronouslyWrite`, che AppKit chiama dopo `changeCountToken` e subito prima di avviare la scrittura (ordine osservato su macOS 27.2.1; dopo un errore di disco pieno AppKit ritenta la stessa scrittura richiamando solo `canAsynchronouslyWrite`, con una fotografia più recente del contatore: scrive di più, e le modifiche successive al contatore restano comunque da salvare), e che la scrittura consuma; per le scritture sincrone sul MainActor (Duplica, versioni) nella scrittura stessa. Una scrittura fuori dal main thread senza fotografia fallisce invece di scrivere uno stato vecchio: era il difetto del prototipo, in cui Duplica e Ripristina riusavano la fotografia dell'ultimo salvataggio. Subito dopo, `unblockUserInteraction()`; codifica JSON e scrittura del pacchetto fuori dal MainActor. La scrittura sicura di `NSDocument` (cartella temporanea e sostituzione) lascia intatto il pacchetto precedente se la scrittura fallisce; il percorso relativo degli originali si calcola dalla destinazione, non dalla cartella temporanea.
- **Lettura (rivista con #37):** `read(from:ofType:)` legge e decodifica il pacchetto (JSON e miniature) prima di toccare il model; un errore di formato (versione futura, JSON corrotto) arriva al documento come `ProjectFileError`, con il messaggio localizzato, e il file non si tocca. `canConcurrentlyReadDocuments` è vero: con 500 foto lettura del pacchetto e decodifica costano circa 280 ms (misure in `docs/verifica.md`), che sul MainActor bloccherebbero le altre finestre. Per questo il model è pigro: `init()` e `read` non toccano nulla del MainActor; il contenuto letto aspetta in `pendingRead` (lock) e il model lo riceve alla creazione sul MainActor, oppure al giro successivo del main thread se esiste già. Sul main thread (Ripristina, test) la consegna è immediata; il vecchio ramo `DispatchQueue.main.sync` è stato tolto perché non serve più e poteva bloccare.
- **Uscita (decisione del maintainer, 4 dicembre 2026):** comportamento di sistema di `NSDocument` senza override, nessun salvataggio forzato alla prima modifica. Con #37 `applicationShouldTerminate` e l'avviso "Uscire senza esportare?" sono stati tolti.

**Decisione (finestre e menu, #37):**
- **Scena:** `SocialFrameApp` resta il punto d'ingresso (ADR-019) ma dichiara solo una scena `Settings` vuota a cui si appendono i comandi; la voce Impostazioni… è nascosta finché non ci sono impostazioni. Ogni finestra di editor è AppKit: `SocialFrameProject.makeWindowControllers` crea un `ProjectWindowController` con `NSHostingController(rootView: EditorView(...))`, `sceneBridgingOptions = [.toolbars]` e `sizingOptions = [.minSize]`; dimensione iniziale 1280 × 820, minima 1020 × 680 data dal `.frame` SwiftUI, toolbar `.unified`. Cascata manuale: `shouldCascadeWindows` vale solo per le finestre caricate da un nib, quindi ogni finestra nuova scende di un passo (`cascadeTopLeft(from:)`) dalla finestra di progetto visibile più in alto, la prima si centra. Il legame del titolo che `NSHostingController` imposta si scioglie (`unbind(.title)`): il titolo è il nome del progetto gestito da `NSWindowController` (proxy, menu del titolo), anche "Senza titolo"; il sottotitolo (foto · formato · pixel, "Nessuna foto") arriva da una `ModelSlice` su `NSWindow.subtitle`.
- **Progetto attivo:** `ActiveProject` (osservabile, posseduto dall'app) segue `NSWindow.didBecomeMainNotification` e `willClose`. Con davanti una finestra che non è un progetto, o la finestra di Sfoglia tutte le versioni, non c'è progetto attivo e i comandi di progetto sono disattivati (opzione A, decisione dell'utente). Ripubblica solo i valori dei menu (`EditorMenuState`, `EditorViewState`) del progetto attivo; senza progetto i comandi leggono un model segnaposto e sono tutti disattivati.
- **Menu File:** con il ciclo di vita SwiftUI AppKit non inserisce le voci dei documenti. `EditorCommands` sostituisce `.newItem` (Nuovo progetto ⌘N, Apri… ⌘O, attivi anche senza finestre) e `.saveItem` (Chiudi ⌘W, Salva… ⌘S, Duplica ⇧⌘S, Salva con nome… ⇧⌥⌘S, Rinomina…, Sposta in…, Ripristina a › Ultimo salvataggio / Sfoglia tutte le versioni…). Le azioni si inviano con `NSApp.sendAction` al progetto attivo con i selettori di `NSDocument`; l'abilitazione la decide `validateUserInterfaceItem` del documento, ricalcolata quando cambiano contatore delle modifiche, file o nome (`stateDidChangeNotification`). Il sottomenu si chiama "Ripristina a" perché "Ripristina" è già Ripristina (⇧⌘Z) nel menu Modifica. ⇧⌘O resta Mostra originale (ADR-017).
- **Pannelli:** ogni pannello o foglio di un progetto (Apri immagini, Esporta, Esporta tutto, cartella di copia di F-17) si attacca a `EditorModel.hostWindow`, la finestra del progetto letta all'avvio dell'azione, mai a `keyWindow` o alla finestra principale.
- **Volumi:** un solo `VolumeMonitor` posseduto dall'`AppDelegate` inoltra gli eventi a tutti i model caricati dei progetti aperti, letti a ogni evento.
- **Avvio provvisorio:** il ciclo di vita SwiftUI non chiama `applicationShouldOpenUntitledFile`. Fino al benvenuto (#38, che sostituirà questo comportamento) l'`AppDelegate` apre un progetto "Senza titolo" al giro successivo alla fine del ripristino delle finestre (`didFinishRestoringWindowsNotification`, con una riserva di un secondo) se non c'è nessun documento né file ricevuti all'avvio, e con un clic sul Dock senza finestre. Con la lettura concorrente un progetto con file, ripristinato o aperto dal Finder, entra in `documents` solo a lettura finita, dopo la fine del ripristino: `ProjectDocumentController` (il controller condiviso, creato in `applicationWillFinishLaunching`) conta le aperture in corso (`openDocument`, `reopenDocument`) e la decisione aspetta che finiscano.
- **Progetto vuoto:** un "Senza titolo" senza foto non è mai modificato (`updateChangeCount(.changeCleared)` al posto di `.changeDone`): si chiude senza domande e non lascia file in `~/Library/Autosave Information`.

**Decisione (instradamento e import, #37):**
- **Un solo instradamento** (`ProjectOpening.swift`) per `application(_:open:)`, Apri… e trascinamento sulla finestra: `OpenRouting.split` divide per estensione (funzione pura) i `.socialframe` dalle foto e cartelle. I progetti si aprono con `NSDocumentController` (un progetto già aperto porta davanti la sua finestra); le foto vanno in un solo import al progetto della finestra principale, letto **prima** di aprire i progetti ricevuti insieme (che cambiano la finestra principale), altrimenti a un nuovo progetto. `PhotoImport.expand` non entra mai nei pacchetti.
- **Aggiungi al progetto / Nuovo progetto / Annulla** sostituisce Aggiungi al set / Sostituisci il set / Annulla, anche nel foglio di F-17. Nuovo progetto crea il progetto e gli passa foto e spunta di copia: la cartella si chiede nella nuova finestra e la copia avviene lì, quindi una copia annullata o interrotta non tocca mai il progetto di partenza. Spariscono la conferma di sostituzione, "Scarta e apri" ed "Esporta e apri…".
- **Export:** la protezione degli originali copre gli originali di tutti i progetti aperti (export singolo, nomi di Esporta tutto e controllo degli hard link).

**Decisione (originali alla riapertura, #37):** `restore(from:)` mostra subito foto, miniature e modifiche, poi cerca gli originali fuori dal MainActor con `OriginalResolver` (iniettato nel model), prima quello della foto attiva, che poi si decodifica, quindi gli altri in un solo passaggio; i risultati di un'apertura precedente si scartano (`restoreGeneration`). Ordine: segnalibro risolto con `.withoutUI` e `.withoutMounting`, poi percorso relativo alla cartella del progetto, poi percorso assoluto, sempre con il controllo d'identità di F-16.
- Volume assente → `volumeEjected` con il nome letto dal segnalibro senza risolverlo (anche senza identità salvata).
- Stesso volume e stessa posizione (o file seguito dal segnalibro) ma dimensione o data diverse → disponibile, con l'avviso "«nome» è cambiato dopo l'ultimo salvataggio del progetto." nella barra di stato quando la foto si apre (decisione del 3 dicembre 2026).
- Trovato solo per percorso con un'altra identità → `.different`.
- Segnalibro scaduto, file spostato o trovato per percorso → segnalibro rigenerato senza segnare il progetto come modificato: si salva con la modifica successiva.

**Decisione (Individua… e percorsi, #39):**
- **Un solo confronto d'identità** (`OriginalResolver.sameOriginal`): dimensione e data uguali a quelle salvate, su qualunque volume; senza identità salvata o leggibile il file non si considera diverso. Lo usano la ricerca alla riapertura e Individua…, così un file che la riapertura accetterebbe (per esempio la copia su un altro disco) non fa mai chiedere "Usa questo file?". Il controllo di F-16 al cambio foto (`load`) resta più stretto (stesso volume e stesso file), perché lì il file non è stato scelto dall'utente.
- **Individua…** (`EditorModel.locate`) per una foto non disponibile, anche non selezionata: pannello attaccato a `hostWindow` (scelta iniettabile, `locatePicker`, per i test), poi lettura di identità e segnalibro fuori dal MainActor. Identità uguale → riassegnazione; diversa → domanda "Usa questo file?" (`showLocateConfirmation`, nella porzione della radice), aperta solo dopo che il pannello ha lasciato la finestra, perché AppKit scarta un foglio aperto mentre un altro si chiude (come in ADR-021). Esc passa dal pulsante Annulla; chiudere la domanda non annulla da sé, perché SwiftUI può chiuderla prima di eseguire l'azione di Usa questo file, e una scelta rimasta senza domanda non blocca il prossimo Individua…, che la scarta. Un Individua… alla volta (`isLocating`); non dipende da `canEdit`, falso proprio per queste foto.
- **Riassegnazione:** percorso, identità letta ora e segnalibro nuovo (anche assente: il vecchio riporterebbe alla riapertura al file di prima, se la scheda torna) con disponibilità ripristinata; una sola segnalazione di modifica persistente, quindi il progetto risulta modificato. La foto selezionata si riapre dal file individuato, anche se era ancora in memoria perché attiva al momento dell'espulsione (canvas ed export non restano sui pixel di prima), con modifiche e cronologia.
- **Risultati obsoleti:** si conserva il contesto all'avvio (generazione di Individua…, `restoreGeneration`, id, percorso, identità, segnalibro) e si ricontrolla dopo il pannello, dopo la lettura e alla risposta: foto rimossa, tornata disponibile, riferimento cambiato o progetto riaperto → nessun cambiamento. `restore(from:)` chiude un Individua… in corso.
- **Un originale per foto:** un file che è già l'originale di un'altra foto del progetto si rifiuta, come all'import (`ExportPlan.fileKey`).
- **Percorsi:** il percorso relativo si calcola dalla destinazione reale della scrittura (`canAsynchronouslyWrite`), quindi Salva con nome lo ricalcola subito e Sposta in e Rinomina, che spostano il pacchetto senza scriverlo, al salvataggio successivo; segnalibro e percorso assoluto vengono dalla foto e non cambiano. Fino a quel salvataggio il percorso relativo salvato è quello vecchio: segnalibro e percorso assoluto trovano comunque l'originale.

**Emendamenti:**
- **ADR-010:** l'avviso di uscita con modifiche non esportate e la conferma prima di sostituire il set non esistono più; la protezione è il salvataggio automatico del progetto.
- **ADR-013:** il titolo della finestra è il nome del progetto, non quello della foto; il sottotitolo porta foto, formato e pixel. `navigationTitle`/`navigationSubtitle` non decidono più la finestra (bridging solo `.toolbars`); toolbar, sidebar, inspector e vetro restano quelli della shell.
- **ADR-014:** il set è il contenuto di un progetto; Sostituisci il set diventa Nuovo progetto.
- **ADR-016:** il documento possiede model, stato di vista e stato dei menu senza osservarli; `ActiveProject` ripubblica solo i valori dei menu. Con 500 foto (misure in `docs/verifica.md`) restano fuori dal MainActor lettura e decodifica del pacchetto, ricerca degli originali, codifica e scrittura.
- **ADR-018:** le foto "Non mi piace" non hanno più conferme di sostituzione o uscita da saltare: resta solo la conferma di Rimuovi.
- **ADR-020:** la disponibilità si ricalcola alla riapertura (sopra); un solo `VolumeMonitor` per tutti i progetti.
- **ADR-021:** il foglio offre Aggiungi al progetto / Nuovo progetto; con Nuovo progetto la copia avviene nel nuovo progetto.

**Alternative scartate:** `Codable` sintetizzato (il formato seguirebbe i rinomini interni); file unico con miniature in base64 (riscrive tutto, JSON illeggibile); apertura in sola lettura di un formato più recente (rischio di riscriverlo con un'app vecchia); segnalibri security-scoped (richiedono sandbox ed entitlement); solo percorso assoluto (si perde a ogni spostamento); date ISO 8601 (perdono le frazioni di secondo e F-16 vedrebbe un "file diverso"). Per il documento: `DocumentGroup` con `ReferenceFileDocument` (osserva il model e rileva le modifiche solo dall'`UndoManager`) e un salvataggio proprio (andrebbero rifatti salvataggio automatico, Versioni, Recenti, domanda alla chiusura); fotografia presa in `save(to:ofType:for:completionHandler:)`, che può precedere l'attesa dell'accesso al file e quindi il contatore delle modifiche; `NSDocumentController` personalizzato con `documentClass(forType:)` (non serve).

**Conseguenze:** il progetto contiene percorsi e nomi di cartelle, non pixel a piena risoluzione né metadati degli originali. Una miniatura aggiornata dopo l'ultima segnalazione entra al salvataggio successivo.

## ADR-021 — Copia facoltativa all'import da volumi esterni

**Stato:** accettato il 3 dicembre 2026 (#32). Estende F-01, F-08 e F-11; si appoggia a ADR-020. Analisi in `docs/analisi-copia-import.md`.

**Contesto:** con ADR-020 una scheda espulsa lascia le foto nel set ma non modificabili. Chi vuole tenere gli scatti sul Mac doveva copiarli dal Finder e poi importarli. Una copia automatica o una cache nascosta contraddirebbe F-08: i file devono stare dove l'utente decide.

**Decisione:**
- Volume esterno = locale, non il disco di avvio, rimovibile **o** espellibile (`VolumeInfo.isExternal`). `volumeIsInternal` non conta: la scheda nel lettore integrato risulta interna. Si leggono solo le proprietà del volume dei file e delle cartelle scelti.
- Un solo foglio SwiftUI (`ExternalImportSheet`) sostituisce, per queste selezioni, la domanda Aggiungi/Sostituisci e aggiunge la spunta di copia: un `confirmationDialog` non può contenere una spunta. Il pulsante memorizza la scelta e chiude il foglio; la scelta si esegue nell'`onDismiss`. Il pannello della cartella è a sua volta un foglio: aperto mentre il foglio d'import si chiudeva, non compariva e l'import restava sospeso (visto sull'app reale; la conferma di sostituzione segue la stessa via). Per lo stesso motivo il pannello si attacca alla finestra principale, mai a `keyWindow`, che in quel momento è ancora la finestra del foglio.
- `CopyPlan` calcola il piano senza scritture (mantieni, riusa, copia con nome) e `CopyPlan.perform` copia sotto `.UUID-nome.partial` e rinomina con `moveItem`, che non sostituisce; un nome occupato nel frattempo passa al suffisso successivo. `ImportEnvironment` (volume, spazio, copia) è iniettato nell'`init` di `EditorModel`; i test simulano scheda, spazio e copia lenta, e sostituiscono il pannello con `copyFolderPicker`.
- La copia è un `Task` interrompibile tra un file e l'altro: il file in corso termina (la copia di sistema non si interrompe a metà) e le copie complete entrano nel set con lo stato "Copia interrotta". Durante la copia un nuovo import viene rifiutato con un messaggio nella barra di stato.
- Sola preferenza ricordata: l'ultima cartella (`lastCopyFolder`), ignorata se non esiste più o sta su un volume esterno.

**Differenze dall'analisi:** il messaggio del pannello non indica numero e peso dei file (servirebbe espandere le cartelle sul MainActor prima di mostrarlo); una cartella sullo stesso disco o senza spazio chiude il flusso con un messaggio invece di riaprire il pannello; una cartella non scrivibile produce un errore per file nel riepilogo, non un controllo preventivo.

**Alternative scartate:** copia automatica o cache dell'app (F-08); un dialogo separato prima della domanda d'import (due domande di fila, scelta dell'utente); ricordare la spunta o "Non chiedere più" (scelta dell'utente); `NSFileCoordinator` o copia per blocchi per interrompere a metà file (complessità per secondi di attesa).

**Conseguenze:** i file copiati appartengono all'utente e non vengono mai rimossi dall'app; rifare l'import nella stessa cartella riusa le copie già fatte, quindi riprende dopo un'interruzione. La copia non verifica i file dopo averli scritti.

## ADR-020 — Disponibilità degli originali su volumi rimovibili

**Stato:** accettato il 3 dicembre 2026 (#31). Precisa ADR-014 e ADR-018. Analisi in `docs/analisi-scheda-espulsa.md`.

**Contesto:** solo la foto attiva è decodificata (ADR-014): cambiare foto ed Esporta tutto rileggono gli originali. Con una scheda espulsa dopo l'import la lettura falliva con un errore generico, senza dire che bastava reinserirla. Inoltre `Data(contentsOf:options: .mappedIfSafe)` poteva mappare il file: JPEG, PNG e HEIC si decodificano in modo differito, e un file mappato su un volume rimosso termina l'app con SIGBUS al rendering successivo (provato con `.alwaysMapped` e un'immagine disco staccata a forza).

**Decisione:**
- `PhotoItem` registra all'import la provenienza (`FileOrigin`: radice, UUID e nome del volume, percorso relativo, dimensione e data del file) e ha uno stato `PhotoAvailability` (disponibile, volume espulso, file mancante, file diverso). Come la valutazione è fuori da snapshot, cronologia, stato di esportazione ed export. `FileOrigin` è `Codable` per i progetti (#33): finché il set vive in memoria non viene salvata.
- `VolumeMonitor`, posseduto dall'`AppDelegate`, osserva montaggio, smontaggio e rinomina in `NSWorkspace` e chiama `volumeDidMount/Unmount/Rename` del model. Il model non conosce `NSWorkspace`; il lettore della provenienza è iniettato nell'`init`, come lo stimatore dell'orizzonte. I volumi si confrontano per componenti del percorso, mai per prefisso.
- Una foto torna disponibile solo sullo stesso volume (UUID; senza UUID stessa radice) e con dimensione e data invariate; il percorso segue il nuovo punto di montaggio. Una foto disponibile si rilegge invece senza controllo d'identità, come prima: un file modificato da un'altra app non diventa "diverso".
- La selezione può non avere documento: `activate` accetta un documento assente, mostra la miniatura e il messaggio. `canEdit` (nessun caricamento e documento presente quando c'è una selezione) protegge ogni comando del model, non solo la UI.
- Esporta tutto esclude le foto non disponibili tranne la foto attiva con il documento in memoria (`ExportPlan.Request.available`); un volume sparito durante l'export conta come non disponibile, non come errore. Le modifiche delle foto non disponibili restano protette: "Esporta e apri…" fa ricomparire la conferma ed è disattivato quando nessuna foto protetta si può leggere.
- `ImageDocument.readingOptions` mappa solo da un disco interno, non rimovibile e non espellibile; schede (anche nel lettore integrato, che risulta interno), dischi esterni, rete e valori sconosciuti si leggono in memoria.

**Alternative scartate:** avviso modale alla selezione (ripetuto scorrendo il set); saltare le foto in navigazione (incoerente con la pellicola); ripristino al solo stesso percorso (scelta dell'utente: UUID); tenere in memoria i documenti di tutte le foto della scheda (contro ADR-014); copia automatica della scheda (contro F-08; la copia facoltativa è #32); leggere sempre senza mappatura (più memoria anche dove è sicuro); polling o FSEvents.

**Conseguenze:** fino a 512 MB in memoria per la foto attiva letta da un volume esterno; nessuna notifica per file spostati o volumi di rete caduti senza smontaggio, coperti solo dalla lettura fallita; le prove usano immagini disco, non una scheda reale.

## ADR-019 — Progetto Xcode accanto al package

**Stato:** accettato il 3 dicembre 2026 (#17).

**Contesto:** il repository era solo SwiftPM. Xcode apriva `Package.swift`, ma senza un target applicazione: niente Info.plist, icona, lingue nel bundle principale né SDK reale nel binario, quindi niente vetro di sistema senza il passaggio `vtool` di `build-app.sh`. Servivano debug, anteprime SwiftUI e Instruments sull'app vera, e la possibilità futura di UI test. Vincoli della issue: nessuna dipendenza (niente XcodeGen o Tuist), sorgenti non duplicati, `swift test` e `build-app.sh` invariati.

**Decisione:**
- `SocialFrame` diventa una **libreria** con lo stesso nome (gli `@testable import SocialFrame` e il bundle `SocialFrame_SocialFrame.bundle` non cambiano), pubblicata come prodotto `SocialFrameKit` perché il nome `SocialFrame` resta all'eseguibile. Di pubblico ha solo `SocialFrameApp` (struttura, `init`, `body`); `AppDelegate` e il resto restano interni.
- Il punto d'ingresso (`@main`) è l'unico file di `App/SocialFrameMain.swift`, target eseguibile `SocialFrameApp` con prodotto `SocialFrame`: `swift build` produce ancora `.build/<config>/SocialFrame` e `build-app.sh` non cambia.
- `SocialFrame.xcodeproj` (scritto a mano, nella radice) ha un solo target app macOS 14+, Swift 5. Compila lo stesso `App/SocialFrameMain.swift` e collega il prodotto `SocialFrameKit` del package locale (`.`). Usa `Resources/Info.plist` e `AppIcon.icns` così come sono e copia nel bundle principale i file `.lproj` di `Sources/SocialFrame/Resources` (riferimenti, non copie). Xcode incorpora da solo i bundle di risorse SwiftPM dei target dell'app, non quelli di test. Il modulo dell'app si chiama `SocialFrameApp` (`PRODUCT_MODULE_NAME`): con il nome predefinito si chiamerebbe come la libreria importata. Firma "Sign to Run Locally", senza team.
- Schema condiviso `SocialFrame`: Run sull'app, Test (⌘U) sui due target di test del package. Xcode elenca anche gli schemi generati dal package, tra cui un secondo `SocialFrame` per l'eseguibile SwiftPM; `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame` usa quello del progetto.
- **Release:** `scripts/release.sh` resta sul percorso `build-app.sh` (SwiftPM + `vtool`), già verificato per universale e firma. Il progetto Xcode convive e non lo sostituisce; passare la release a `xcodebuild archive` sarebbe una decisione separata.
- **UI test:** non ancora. Un target XCUITest richiede un runner con permessi di automazione e firma anche in CI; resta un passo successivo, ora possibile.

**Conseguenze:** il progetto non vede i file nuovi di `Sources/` (arrivano dal package), ma una nuova lingua UI va aggiunta anche ai due gruppi varianti del progetto e a `CFBundleLocalizations` in `Resources/Info.plist`, che Xcode non riscrive: `XcodeProjectTests` fallisce finché non coincidono, e controlla anche sorgenti compilati, prodotto collegato, deployment target, identificatore, nome del modulo e schema. La CI costruisce il progetto con lo stesso Xcode fissato e controlla SDK registrato e risorse del bundle (`docs/ci.md`).

## ADR-018 — Valutazione delle foto fuori dalla modifica

**Stato:** accettato il 3 dicembre 2026 (#16). Precisa ADR-014 (set, Esporta tutto, protezione delle modifiche) e ADR-013 (toolbar e menu).

**Contesto:** scegliendo tra più scatti serviva dire quali piacciono e quali no, come Scelta/Rifiutata di Lightroom Classic. Le decisioni dell'utente sono nei commenti della issue #16.

**Decisione:**
- `PhotoRating` (nessuna, Mi piace, Non mi piace) vive solo in `PhotoItem.rating`, anche per la foto attiva: non viene copiata nelle proprietà dell'editor, quindi `stashActive`/`activate` non possono sovrascriverla. Resta **fuori** da `EditorSnapshot`, cronologia annulla/ripristina, `revision`/anteprima e `PhotoStatus`. Valutare non è una modifica dell'immagine: ⌘Z non la annulla e valutare non svuota Ripristina (la valutazione si cambia o si toglie con lo stesso comando).
- **Persistenza:** solo in memoria, come il set (ADR-005, ADR-014). Nessun tag del Finder né attributo esteso: gli originali non si toccano. Valutare da solo non fa scattare l'avviso di uscita.
- **Export:** il file esportato non contiene la valutazione. Esporta tutto salta le foto "Non mi piace" (`ExportPlan.included`, pura e testata) e lo dice nel pannello e nel riepilogo; i loro nomi non contano come conflitti; con tutte le foto rifiutate il comando è disabilitato. Esporta… (⇧⌘E) esporta comunque la foto attiva anche se rifiutata: è una scelta esplicita.
- **Protezione:** le modifiche di una foto "Non mi piace" non sono protette dalle conferme di sostituzione del set, rimozione e uscita (`EditorModel.isProtected`); il badge "modificata" resta. Senza questa regola "Esporta e apri…" (che usa Esporta tutto) ripresenterebbe la conferma dopo aver saltato le rifiutate, e con tutte le foto rifiutate non farebbe nulla. Decisione dell'utente: rifiutare vale come "non mi serve".
- **Filtro della pellicola** (Tutte / Mi piace / Nascondi rifiutate): stato di presentazione in `EditorModel.filmstripFilter`, non conservato. Non cambia set ed export. Se nasconde la foto attiva si passa alla successiva visibile, altrimenti alla precedente; se nessuna è visibile l'editor resta sulla foto attiva e la pellicola mostra "Nessuna foto con questo filtro" con Mostra tutte. ⌘←/⌘→, frecce della pellicola e la foto scelta dopo una rimozione seguono le foto visibili.
- **Comandi:** due interruttori di sistema nel gruppo esistente della toolbar (restano tre gruppi), voci del menu Immagine, menu contestuale della cella (valuta anche una foto non attiva senza aprirla) e Vista › Pellicola per il filtro. Tasti di Lightroom Classic, perché Photoshop non ha comandi di scelta/rifiuto: **P**, **X**, **U**; **⇧P**/**⇧X** valutano e passano alla successiva (un solo passo anche quando il filtro nasconde la foto). ⌥⌫ di Camera Raw/Bridge è escluso: ⌫ rimuove la foto dal set.
- **Tasti senza modificatori:** gestiti con `onKeyPress` su canvas e pellicola, che ignorano ⌘, ⌥ e ⌃ (⌘X resta Taglia). Le voci del menu Immagine registrano gli stessi tasti per mostrarli: in AppKit un tasto senza ⌘ va prima alla vista con il focus e solo se nessuno lo usa arriva al menu. Provato con `NSMenu` + `NSTextField` e con una app SwiftUI minima (`CommandMenu` con `.keyboardShortcut("p", modifiers: [])` e `TextField`): il campo riceve "p" e "P", le voci non scattano; senza campo con il focus scattano (`docs/verifica.md`). Spazio (clone) e frecce non sono coinvolti.
- Un import (Aggiungi o Sostituisci) riporta il filtro a Tutte: la prima foto nuova diventa attiva senza valutazione e non deve essere nascosta dalla sua stessa pellicola.
- Durante l'apertura di un'altra foto la foto attiva non si valuta (`canRate`): il tasto andrebbe alla foto che si sta lasciando.
- **Aspetto:** la miniatura rifiutata è attenuata (opacità 0,4; 0,6 con Aumenta contrasto) e ha un badge in basso a sinistra; Mi piace ha un proprio badge. I badge convivono con "modificata, non esportata" ed "esportata" in alto a destra. VoiceOver legge valutazione e stato nel valore della cella: l'attenuazione non è mai l'unico segnale.

**Conseguenze:** `FilmstripValues.Cell.==` confronta anche la valutazione e `ShellValues`/`EditorMenuState` leggono valutazione e `canRate` (ADR-016). Con un tasto premuto mentre il focus è su un controllo che non usa P/X/U (slider, selettore) la voce di menu valuta comunque la foto attiva; nei campi di testo no.

## ADR-017 — Mostra originale come stato di presentazione

**Stato:** accettato il 2 dicembre 2026 (#15). Precisa ADR-013 (toolbar e menu) e ADR-015 (proxy).

**Contesto:** il canvas mostra sempre il risultato nel rapporto del preset; per confrontarlo con lo scatto bisognava aprire la foto in un'altra app.

**Decisione:**
- `EditorViewState.showsOriginal` è stato di presentazione come strumento e scala della vista: non entra in `EditState`, cronologia, snapshot o export. Cambiare strumento lo chiude nel `didSet` di `tool` (stessa via per toolbar e menu); il canvas lo chiude cambiando foto (`sourceURL`, `documentGeneration`, inizio del caricamento) e formato.
- `ImageRenderer.renderOriginal` disegna l'originale intero già orientato, senza alcuna modifica, entro 1400 px senza ingrandire, su bianco in sRGB come l'anteprima, e usa il proxy quando basta. `EditorModel.prepareOriginalPreview` lo prepara fuori dal MainActor una volta per documento e scarta i risultati arrivati dopo un cambio di foto. Finché non è pronto il canvas mostra solo un indicatore, mai il risultato modificato sotto l'etichetta "Originale".
- Comandi: interruttore di sistema nel gruppo esistente della toolbar (restano tre gruppi) e voce Vista › Mostra originale con **⇧⌘O**. Una scorciatoia senza modificatori (`\` di Lightroom) scatterebbe anche scrivendo nei campi dell'inspector; tenere premuto ⌥ si confonde con ⌥-clic del clone. Nessuna modalità "tieni premuto": il comando è un interruttore.
- Mentre l'originale è visibile canvas senza gesti, comandi di modifica e scala della vista disattivati, sezioni di modifica dell'inspector disattivate (riceve `locked` come valore dalla radice, come `tool`). Restano attivi strumento, foto, formato ed esportazione, che non cambiano la modifica o chiudono l'originale.

**Conseguenze:** un'immagine in più in memoria per la foto attiva (al massimo 1400 px), rilasciata al cambio foto. Attivandolo durante Ritaglia la selezione resta e torna visibile chiudendo l'originale.

## ADR-016 — Osservazione del model separata per vista

**Stato:** accettato il 29 novembre 2026 (#11). Precisa ADR-013 (la shell resta quella) e ADR-014 (miniatura della foto attiva).

**Contesto:** misurato con Instruments su JPG e RAF da 26 MP (dettagli in `docs/verifica.md`), durante il trascinamento il main thread era occupato l'87–89% del tempo, quasi tutto in layout della finestra, vincoli e ricostruzione della toolbar; il rendering costava circa 30 ms in tutto. `SocialFrameApp` teneva `EditorModel` come `@StateObject`: la scena osservava il model, quindi ogni evento di pan, fotogramma e miniatura ricreava `EditorView` con toolbar, sidebar, inspector e pellicola. `EditorModel` ha un solo `objectWillChange`, perciò anche separare le viste non basta se qualcuno sopra di loro lo osserva.

**Decisione:**
- L'app possiede il model con `@State`, senza osservarlo. I menu continuano a leggere `EditorMenuState`.
- Le viste che non devono seguire ogni evento leggono una `ModelSlice<Values>` (`EditorObservation.swift`): ricalcola i propri valori `Equatable` al giro successivo del run loop e pubblica solo quando cambiano. Radice (`ShellValues`: titolo, toolbar, sidebar, dialoghi), inspector (`InspectorValues`), pellicola (`FilmstripValues`) e barra di stato (`StatusValues`). Il pan non cambia nessuno di questi valori.
- Solo `EditorCanvas` osserva il model direttamente; contiene anche gli `onChange` che riguardano vista, ritaglio e clone. Lo stato condiviso tra canvas e inspector (ritaglio, timbro clone) è in `EditorToolState`, posseduto dalla radice senza osservarlo; la selezione del ritaglio ha un oggetto proprio osservato solo dal rettangolo sopra la foto.
- La miniatura della foto attiva deriva sempre dall'ultimo fotogramma (ADR-014), ma si genera solo a gesto concluso: canvas, pizzico e slider segnano inizio e fine con `beginInteraction`/`endInteraction`. Le modifiche discrete (pulsanti, campi, annulla) la aggiornano quando la revisione è stabile.
- Cambiando foto `preview` non diventa mai `nil`: fino al primo fotogramma il canvas mostra la miniatura della foto scelta, che ha le proporzioni del suo formato. Lo stato vuoto compare solo senza documento.
- Le celle della pellicola hanno larghezza fissa calcolata dal formato della foto, non dalla miniatura.
- ADR-008 resta valido: nessun debounce, nessun fotogramma cancellato.

**Alternative misurate e scartate:** ospitare il canvas in un `NSHostingView` separato senza vincoli verso la finestra non ha cambiato la misura (975 contro 968 ms di main thread sullo stesso trascinamento) una volta corretta l'osservazione della scena; scartato per non complicare focus, trascinamento di file e accessibilità.

**Conseguenze:** una nuova proprietà letta da finestra, inspector, pellicola o barra di stato va aggiunta alla porzione corrispondente, altrimenti la vista non si aggiorna. I valori delle porzioni arrivano con un giro di run loop di ritardo, che non si vede ma va considerato nei test. `EditorViewState` è ancora osservato da finestra e menu: lo spostamento della vista al 100% (Spazio + trascinamento) li ricalcola a ogni evento, come prima.

## ADR-015 — Proxy di anteprima e RAW sviluppato una volta

Un RAW letto da ImageIO veniva sviluppato di nuovo a ogni rendering: circa 760 ms per fotogramma su un RAF Fujifilm da 26 MP, con un trascinamento a circa 8 fotogrammi su 120 eventi. `ImageDocument` ora sviluppa il RAW una sola volta all'import, in una bitmap Display P3 a 8 bit e piena risoluzione (circa 1,1 s e 100 MB per 26 MP, fuori dal MainActor). Anteprima ed export usano gli stessi pixel sviluppati, con le impostazioni RAW predefinite di ImageIO. Misura su due RAF esportati in PNG 1080×1350 (zoom 1 e 2,5): rispetto a uno sviluppo a 16 bit, la bitmap P3 a 8 bit differisce in media di 0,09–0,19 livelli (massimo 2); una bitmap sRGB a 8 bit taglierebbe i colori fuori gamut (fino a 37 livelli). Rispetto all'export precedente la differenza media è 0,5–1,2 livelli, con picchi locali fino a circa 100 sui dettagli fini: il percorso precedente sviluppava il RAW a risoluzione ridotta per le uscite piccole, quello nuovo a piena risoluzione e poi riduce. Il confronto visivo del blocco più diverso mostra stessi colori, nessuna posterizzazione e dettagli leggermente più nitidi. `kCGImageSourceShouldCacheImmediately` è stato misurato e non basta (circa 500 ms per fotogramma).

Per le foto con lato lungo oltre 3072 px l'import prepara anche un proxy: copia ridotta con Lanczos a 3072 px, riportata all'estensione dell'originale. `render`, `panned` e ritaglio restano un unico percorso geometrico; cambia solo la densità dei pixel. L'anteprima (`allowProxy`) usa il proxy solo se ha almeno i pixel per pixel sorgente che il fotogramma richiede, altrimenti torna all'originale: con i preset attuali il proxy serve fino a circa 1,8× di zoom. Anche Vista 100% segue la stessa regola: il proxy compare solo se ha almeno un pixel per pixel di output. Export e autolivellamento non lo usano mai, quindi il file esportato non cambia. Il proxy costa circa 25 MB e 0,1–0,25 s all'import.

Per i JPG il proxy non accelera il rendering (l'originale decodificato costa già 1,6–3 ms per fotogramma); serve soprattutto ai RAW e ai file molto grandi. Il ritardo del trascinamento sui JPG dipendeva dall'interfaccia: vedi la sezione corrispondente di `docs/verifica.md`.

Le miniature del set (ADR-014) aprono il file senza sviluppare il RAW né preparare il proxy (`preparesForEditing: false`): servono un solo rendering piccolo. Solo la foto attiva paga sviluppo e proxy, a ogni selezione nella pellicola (per un RAF circa 2–3 s invece di 0,8 s, in cambio di un trascinamento fluido).

## ADR-014 — Set di foto in memoria, pellicola ed Esporta tutto

**Stato:** accettato il 18 novembre 2026. Emenda ADR-005: l'esportazione in blocco entra nel perimetro; la persistenza di progetti e sessioni resta esclusa.

**Contesto:** preparare più scatti richiedeva di riaprire ogni foto e la nuova apertura sostituiva la sessione. Requisiti e decisioni dell'utente in `docs/analisi-set-foto.md` (F-11…F-13).

**Decisione:**
- Il set è un array di `PhotoItem` in `EditorModel`. Ogni foto conserva `EditState`, preset, cronologia annulla/ripristina e snapshot esportato. La foto attiva vive nelle proprietà dell'editor; al cambio foto il suo stato viene salvato nell'item e quello dell'item scelto ripristinato dopo la decodifica fuori dal MainActor. Nessuna conferma tra foto del set.
- È decodificata solo la foto attiva. Le altre tengono una miniatura di ~160 px del risultato modificato: all'import viene renderizzata in sequenza e poi il documento viene rilasciato; per la foto attiva deriva dall'ultimo frame dell'anteprima, senza render aggiuntivi (ADR-008 invariato).
- Un nuovo import con il set aperto chiede Aggiungi/Sostituisci. Sostituisci libera il set precedente solo quando almeno un file nuovo è stato aperto (F-01). Duplicati identificati dal percorso standardizzato con symlink risolti.
- Esporta tutto pianifica i nomi con una funzione pura (`ExportPlan`) ed esporta in sequenza con `ImageRenderer.export`, la stessa geometria di anteprima ed export singolo. Lo stato di ogni foto viene fissato all'avvio. I conflitti con file esistenti producono una sola domanda; nomi doppi nel set e originali del set (anche via symlink o hard link) ricevono sempre un suffisso.
- Nessuna persistenza: l'uscita con foto modificate e non esportate chiede conferma.

**Conseguenze:** più memoria per le miniature (lineare nel numero di foto, piccola) e un breve caricamento a ogni cambio foto. Le scorciatoie ⌘←/⌘→ hanno precedenza sui campi di testo dell'inspector, dove normalmente spostano il cursore a inizio/fine riga.

## ADR-013 — Shell editor con componenti di sistema (sostituisce ADR-012)

**Stato:** accettato il 12 novembre 2026. Sostituisce ADR-012 e le parti di ADR-011 su barra a schede, slider della vista in alto a sinistra e posizione dei controlli Adatta/100%.

**Contesto:** la shell di ADR-012 ridisegnava a mano il vetro: capsule `glassEffect` attorno ai gruppi della toolbar con `sharedBackgroundVisibility(.hidden)`, stile `.glass` e `glassEffectUnion` su ogni comando, schede a pillola con rappresentazione accessibile manuale, titolo finestra "SocialFrame", intestazione del file nel canvas, pulsanti `.glass` a tutta larghezza nell'inspector, controlli vista in una barra inferiore ed Esporta duplicato. Le fonti Apple lette il 12 novembre 2026 (sintesi in `.agents/skills/macos-swiftui-pro/references/hig-macos.md`) indicano il contrario:

- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) e [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) (9 set 2025): il vetro è il livello funzionale dei componenti di sistema; ridurre gli sfondi personalizzati in toolbar e barre; niente vetro sopra vetro; `glassEffect` solo con parsimonia su controlli personalizzati.
- [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (16 dic 2025): al massimo tre gruppi separati dallo spaziatore di sistema, simboli senza bordo, una sola azione prominente sul lato trailing, overflow gestito dal sistema e, su macOS, ogni elemento presente anche nei menu.
- [Windows](https://developer.apple.com/design/human-interface-guidelines/windows) (9 giu 2025): il titolo descrive il contenuto, non l'app; la barra inferiore non ospita azioni.
- [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars) (8 giu 2026), [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [Panels](https://developer.apple.com/design/human-interface-guidelines/panels): `List` con selezione persistente e simboli; inspector sobrio, riapribile dalla toolbar e dal menu.
- [Menus](https://developer.apple.com/design/human-interface-guidelines/menus) (8 giu 2026): icone solo per azioni chiave e coerenti nel gruppo.

**Decisione:**

- Finestra: `navigationTitle` con il nome del file (“Nessuna foto” senza documento) e `navigationSubtitle` con formato e pixel (la piattaforma resta in sidebar e inspector: con la piattaforma il sottotitolo veniva troncato accanto al selettore anche a 1280 pt). Dimensione iniziale della finestra 1280×820, minima 1020×680. Eliminata l'intestazione nel canvas.
- Toolbar: `Picker` `.segmented` in `.principal` per lo strumento; a destra un `ToolbarItemGroup` con l'interruttore Mostra originale (ADR-017), Ruota 90° e il pulsante dell'inspector, `ToolbarSpacer(.fixed)` (macOS 26+) ed Esporta con `editorPrimaryAction()` (`.glassProminent`, su macOS 14/15 `.borderedProminent`) da solo sul bordo trailing. A schermo il pulsante prominente forma sempre una capsula propria: con l'inspector dopo Esporta i gruppi diventavano quattro. Undo/Redo e Apri restano nei menu con le scorciatoie standard, come in Foto e Anteprima.
- Menu: `EditorCommands` riunisce File, Modifica, Vista (Mostra originale ⇧⌘O, Adatta alla finestra ⌘9, Dimensioni reali ⌘0, Ingrandisci ⌘+, Riduci ⌘−, Sfondo, Griglia, `SidebarCommands`, comando proprio Mostra/Nascondi inspector ⌃⌘I al posto di `InspectorCommands`, che in italiano mostrava "Inspector Hide") e Immagine (strumenti ⌘1–⌘3, Ruota 90° ⌘L, Autolivella, Azzera modifiche). Le condizioni di disabilitazione coincidono con quelle dei controlli.
- Sfondo del canvas (#12): oltre a Vista › Sfondo, un menu contestuale del canvas con Bianco/Grigio/Nero, perché nella finestra non c'era più alcun controllo visibile. Nessun chrome nuovo né gruppo in toolbar; `CanvasBackgroundPicker` è lo stesso selettore nei due menu.
- Lo stato di presentazione condiviso tra finestra e menu (strumento, scala e offset della vista, visibilità dell'inspector) vive in `EditorViewState`, posseduto dall'app come `EditorModel`. Non entra in `EditState`, cronologia o export. Gli effetti del cambio di strumento restano negli `onChange` della vista, così menu e toolbar seguono lo stesso percorso.
- Lo slider della vista è sostituito da passi fissi 10–400% nel menu Vista; il doppio clic sulla foto continua ad alternare Adatta e 100%.
- Sidebar: `List(selection:)`, `Section(isExpanded:)`, `Label` con simbolo del rapporto (`rectangle.portrait`, `square`, `rectangle`, `person.crop.circle` per i profili), senza stile o sfondo personalizzati.
- Inspector: `Form` `.formStyle(.grouped)` con sezioni Formato social, strumento attivo (Inquadratura, Ritaglia o Timbro clone), Guide, Esportazione. Ogni slider è in `LabeledContent`; i campi annidati nascondono l'etichetta duplicata e mantengono il nome accessibile. Pulsanti di stile standard a larghezza naturale; Applica/Annulla del ritaglio usano `.defaultAction`/`.cancelAction`. Lo strumento clone è un `Toggle`.
- Barra di stato: solo testo (stato, scala della vista, sRGB).
- Build: `scripts/build-app.sh` registra nel binario la versione dell'SDK realmente usata (`vtool -set-build-version`), perché SwiftPM vi scrive il deployment target (`sdk 14.0`) e AppKit disattiverebbe il design di sistema di macOS 26+.
- `GlassChrome.swift` contiene solo `editorPrimaryAction()` ed `EditorToolbarSeparator`; ogni API macOS 26+ è dentro `#available` (il deployment target resta macOS 14) e `#if compiler(>=6.2)`. La CI fissa Xcode 27.1 (`docs/ci.md`), quindi compila solo il primo ramo; la guardia sul compilatore resta perché il pacchetto continui a compilare con toolchain precedenti a Swift 6.2, non per la CI. Rimossi `GlassCapsule`, `GlassAction`, `EditorGlassGroup`, `editorSharedSurface`, `editorGlassUnion` e il titolo fisso.

**Conseguenze:** hover, raggruppamento, overflow, Riduci trasparenza e Aumenta contrasto arrivano dal sistema senza codice dedicato; VoiceOver legge nomi distinti senza `accessibilityRepresentation`. Identificatori accessibili rimossi con i rispettivi controlli: `open-image`, `undo-image`, `redo-image`, `view-zoom`. Restano `editor-mode` (sul selettore), `show-original`, `original-preview` (ADR-017), `rotate-image`, `export-image`, `toggle-inspector`, `clone-mode`, `auto-level`, `composition-grid`, `image-preview` e `preset-*`. La scala continua della vista non è più disponibile come slider.

## ADR-012 — Chrome Liquid Glass e compatibilità (superato da ADR-013)

> Superato da ADR-013 il 12 novembre 2026. Resta come resoconto storico; non riprodurre capsule, `sharedBackgroundVisibility(.hidden)` né `.glass` sui comandi della toolbar.

### Revisione completa e interattività del puntatore

Le capsule statiche dietro pulsanti plain/borderless non forniscono la risposta al puntatore dei controlli di Foto. Ogni comando toolbar e ogni scheda usa ora lo stile nativo `.glass`; i gruppi sono coordinati con `GlassEffectContainer` e `glassEffectUnion`. La selezione unica delle modalità rimane nello stato della vista, con nome/stato accessibile e frecce da tastiera. Lo slider di vista conserva `NSSlider` e la superficie circostante usa `.regular.interactive(...)`, disattivata quando il controllo è disabilitato. Non simulare il vetro con animazioni hover arbitrarie. Riferimento: [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views).

Il pannello destro usa `.inspector` nativo, con larghezza regolabile e comando Mostra/nascondi; rimosso il fondo opaco imposto dal codice. Le azioni di editing principali e clone adottano gli stili glass e glassProminent. Campi numerici, slider densi, picker, guide, foto, menu, alert e pannelli file restano componenti di sistema senza ulteriori lastre di vetro. I menu adottano icone standard e Undo ha una chiave distinta da Cancel. I container di effetti non avvolgono intere aree scorrevoli: nel collaudo ciò provocava disallineamenti delle superfici.

I comandi uniti dal materiale Glass espongono una rappresentazione accessibile separata per ogni pulsante, per evitare che il gruppo toolbar propaghi il nome del primo comando ai successivi. La rappresentazione richiama la stessa azione e rispetta lo stesso stato disabled.

Seguire [Apple — Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass): limitare il vetro al livello di navigazione e ai comandi principali, senza sovrapporlo alla foto o ai controlli numerici dell’inspector. Toolbar unificata, sidebar di sistema e tre gruppi a capsula per zoom, modalità e azioni. I gruppi custom hanno un solo `glassEffect(.regular, in: Capsule())`; il background condiviso automatico della toolbar è disabilitato per evitare doppio vetro. I pulsanti d’azione autonomi usano gli stili nativi `.glass`/`.glassProminent`.

`GlassChrome` isola API e availability: macOS 26+ con SDK recente usa Liquid Glass; macOS 14/15 e compilatori pre Swift 6.2 usano `.regularMaterial` e pulsanti bordered. Il deployment target resta macOS 14. `accessibilityReduceTransparency` usa una capsula opaca di colore semantico; le selezioni rispettano Riduci movimento tramite la policy esistente. Non cambiare preferenze di sistema per ottenere l’effetto del riferimento. Il titolo finestra resta SocialFrame anche quando il suo elemento visibile è rimosso dalla toolbar (macOS 15+).

Le modalità mantengono pulsanti nativi con focus, etichetta, stato selezionato e navigazione con frecce. Ogni azione nel gruppo conserva nome accessibile e tooltip distinti. Nessuna modifica al motore immagini, allo stato di editing o alle esportazioni.

## ADR-011 — Vista, ritaglio provvisorio e nitidezza di output

> Barra a schede, slider della vista in alto a sinistra e controlli vista sono superati da ADR-013; ritaglio, nitidezza e semantica della vista restano validi.

La UI adotta una barra superiore con modalità Inquadratura/Ritaglia/Strumenti e inspector contestuale, ispirata a Foto di Apple. Lo slider della vista (10–400%) si trova in alto a sinistra, la rotazione con icona tra le azioni a destra. Il crop forza la vista adattata e nasconde lo slider della vista; cambiare scheda cancella solo la selezione provvisoria. Il clone rimane un pulsante on/off nella scheda Strumenti e viene disattivato uscendo dalla scheda, conservando i timbri. Nessun filtro o altra regolazione della schermata di riferimento viene introdotto implicitamente.

Ingrandimento Adatta/100% e offset della vista appartengono alla presentazione; non alterano `EditState`, cronologia o export. Il 100% considera il fattore Retina e richiede un rendering alla dimensione finale; la vista adattata mantiene il limite di anteprima 1400 px. Il renderer applica il filtro di output prima della riduzione dell’anteprima, alla dimensione finale del preset.

Il ritaglio è una selezione normalizzata a rapporto fisso sopra un contesto privo di timbri, renderizzato in background. `cropContext` ricostruisce la selezione corrente e allarga il contesto fin dove può contenerla senza scoprire bordi vuoti. `cropped` converte la selezione in zoom e pan tramite `panned`, rispettando rotazione, livellamento e massimo zoom UI 8×. Applica è una sola modifica annullabile; Annulla non modifica lo stato. Token, documento e stato iniziale proteggono dai risultati asincroni obsoleti.

`OutputSharpening` fa parte di `EditState` e quindi degli snapshot undo/export. Dopo clone e alla risoluzione finale, CIUnsharpMask usa raggio 0,7 pixel e intensità 0,2/0,4/0,6 per Bassa/Standard/Alta. Nessuna salta il filtro. Sono valori propri di SocialFrame, non una replica di Lightroom. Le API esistenti conservano il default Nessuna tramite l’inizializzatore di `EditState`.

Gli slider usano tracking AppKit continuo; un clic singolo viene applicato dopo l’intervallo di doppio clic, per evitare un passo di undo intermedio quando il secondo clic richiede il reset. Il trascinamento resta immediato e registra un solo passo di undo.

## ADR-001 — App macOS nativa e offline

**Decisione:** SwiftUI su macOS 14+, senza backend, account o dipendenze di rete per il flusso principale.

**Motivo:** il compito è locale e centrato su file; tutela privacy e rende disponibile l’editor senza connessione. **Conseguenze:** l’app non pubblica sulle piattaforme e non può aggiornare automaticamente le specifiche; i preset sono dati versionati nell’app e richiedono manutenzione.

## ADR-002 — Sorgente immutato, trasformazioni dichiarative e clone

**Decisione:** mantenere sorgente e parametri (crop, scala/traslazione, rotazione/raddrizzamento) separati. Il timbro clone offline campiona la foto dell’utente, attraverso una sorgente selezionata con click, e applica i tratti alla variante normalizzata del crop corrente.

**Motivo:** consente revisioni reversibili e più esportazioni dal medesimo originale. ImageIO gestisce lettura/encoding e metadati; Core Image compone la pipeline. Non riscrivere l’originale. Il clone usa timbri a click discreti, non un tratto continuo. Cambiare la geometria del crop invalida sorgente e timbri clone; una nota persistente spiega il comportamento senza dialogo di conferma. Undo ripristina anche preset/geometria e timbri rimossi. Il progetto v0.1 non conserva una sessione persistente.

## ADR-003 — Export controllato in pixel e spazio colore

**Decisione:** render finale entro 40 MP, conversione a sRGB, composizione su fondo bianco e output JPEG o PNG. Anche il PNG è opaco e appiattito su bianco. JPEG è lossy e la qualità configurabile; PNG conserva senza perdita i pixel renderizzati già appiattiti.

**Motivo:** comportamento prevedibile e formati ampiamente utilizzati. Input previsto fino a 120 MP/512 MB per accogliere originali ad alta risoluzione, inclusi file Fujifilm da circa 40,2 MP. Il successivo trattamento del social è fuori dal controllo dell’app: ridimensionamento, ricompressione, crop e resa possono variare per servizio, account, client e tempo.

## ADR-004 — Preset come guida, non validatore di upload

**Decisione:** associare a ogni valore uno stato esplicito: requisito ufficiale, raccomandazione ufficiale, oppure preset pratico da verificare. Non dedurre che una dimensione raccomandata sia un limite di accettazione.

**Motivo:** le fonti differiscono per superficie e spesso non specificano i limiti d’upload. Registrare URL e data di controllo; mostrare avviso sobrio quando il dato è raccomandativo o non verificato.

## ADR-005 — Ambito v0.1 e dati di sessione

**Decisione:** clone manuale offline incluso; nessuna generazione AI. Persistenza dei progetti e batch esclusi da v0.1.

> Emendato da ADR-014 (18 novembre 2026): set di foto in memoria ed Esporta tutto sono inclusi; la persistenza resta esclusa.

## ADR-006 — Interazione allineata alle HIG macOS

**Decisione:** usare pattern SwiftUI/macOS nativi, finestra ridimensionabile, canvas con input di precisione, sidebar nascondibile per i gruppi di preset e toolbar contenuta per le azioni frequenti.

**Motivo:** seguire le convenzioni di navigazione e comandi della piattaforma. La sidebar non deve diventare un contenitore di azioni essenziali; lasciare l’overflow alla toolbar di sistema. Riferimenti: [Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos), [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars), [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars).

## ADR-007 — Animazioni dell’interfaccia

Transizioni SwiftUI ease-in-out di 180 ms per comparsa dell’anteprima, griglia, descrizione preset, stato e aperture dei gruppi clone/JPEG. Nessuna interpolazione dei pixel durante pan, zoom, livellamento o timbro; la geometria interattiva resta immediata. `accessibilityReduceMotion` disabilita animazioni e transizioni, anche nelle transazioni ereditate. Le animazioni non modificano il modello né l’export.

## ADR-008 — Anteprima continua durante le modifiche

Il debounce di 35 ms annullava il rendering a ogni nuovo evento e rimandava l’anteprima fino alla pausa dello slider. Ora un solo worker renderizza uno snapshot fuori dal MainActor e pubblica i fotogrammi intermedi dello stesso documento/preset, anche se nel frattempo sono arrivate altre modifiche. Poi acquisisce direttamente lo stato più recente, senza accodare ogni evento. Quando il flusso termina, completa il fotogramma finale. Risultati di altri documenti/preset vengono scartati. Nessun limite FPS garantito: il ritmo dipende dal costo del rendering e dall’hardware.

## ADR-009 — Orizzonte locale e griglie separate dall’editing

`VNDetectHorizonRequest` analizza una copia dell’inquadratura corrente, senza timbri e limitata a 1024 px, fuori dal MainActor. Secondo [Apple — transform](https://developer.apple.com/documentation/vision/vnhorizonobservation/transform), la trasformazione va invertita per livellare l’orizzonte; prima viene convertita nella convenzione Y del renderer Core Image. Il verso è verificato sui pixel di un campione inclinato a ±8°, oltre ai test algebrici. Il residuo viene sommato al livellamento già applicato. Si scartano osservazioni con confidenza sotto 0,6, valori non finiti, trasformazioni degeneri e correzioni fuori ±45°. La confidenza di Vision non equivale a una probabilità calibrata e può non essere significativa: il risultato resta una stima, verificabile e annullabile dall’utente.

La richiesta conserva documento e revisione iniziali; se l’utente modifica la foto durante l’analisi, il risultato non viene applicato. Il model accetta uno stimatore asincrono iniettato nei test per verificare concorrenza, nessun risultato e undo senza dipendere dal modello ML. Le griglie sono geometrie normalizzate di sola presentazione, disegnate su Canvas, indipendenti dal motore e dalle immagini esportate.

La prima implementazione del verso, pur coerente con una lettura letterale della documentazione, è stata smentita dal test end-to-end con immagine inclinata. La sola correzione del verso lasciava circa 2° di residuo nel campione. L’analisi ora ricontrolla il risultato per massimo tre passaggi e rifinisce un bordo dominante vicino all’orizzontale quando trova almeno 44 colonne di supporto su 64, estese su almeno il 65% della larghezza, con residuo entro ±4° e scarto RMS massimo di 1,5 pixel. Il raffinamento non opera senza una stima Vision accettata. Se manca un bordo rettilineo affidabile, resta la stima Vision: l’esito su scene reali va verificato visivamente.

## ADR-010 — Protezione della sessione, controlli precisi e risorse linguistiche

Prima di sostituire il documento si confrontano geometria/preset correnti con l'ultimo snapshot importato o esportato. In presenza di modifiche, la scelta è esportare e aprire, scartare e aprire, oppure annullare. Il decode non distrugge la sessione precedente fino al successo; durante l'import le azioni di editing sono sospese anche nel model. Un export asincrono non marca come preservate modifiche successive allo snapshot renderizzato.

Input numerico e pulsanti usano le stesse trasformazioni del canvas e una modifica annullabile; un trascinamento dello slider rimane un solo passo di undo. Un pan bloccato al limite non invalida i timbri. Le guide della destinazione restano separate dalla griglia. Il clone offre coordinate percentuali con origine in basso a sinistra e contorno del raggio relativo al lato corto.

Le risorse italiane `.strings` sono incluse nei bundle SwiftPM dei rispettivi target. I testi dinamici UI usano `L10n`, gli errori del core Foundation senza dipendere da SwiftUI. Le etichette SwiftUI letterali usano il bundle principale, dove lo script copia tutte le cartelle `.lproj` UI e aggiorna le lingue dichiarate. Italiano è la lingua di sviluppo; altre traduzioni richiedono risorse e collaudo dedicati.
