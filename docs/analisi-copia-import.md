# Analisi — Copia facoltativa sul Mac all'import da scheda SD

**Stato:** implementata il 3 dicembre 2026 (differenze in ADR-021) · **Data:** 3 dicembre 2026 · **Requisiti:** F-17 (estende F-01, F-08, F-11) · **Decisione:** ADR-021 · **Scenari:** T-45…T-50

> Issue GitHub: [RizzoG99/social-media-optimiser#32](https://github.com/RizzoG99/social-media-optimiser/issues/32). Questo file è la copia versionata dell'analisi. Collegata a [#31](https://github.com/RizzoG99/social-media-optimiser/issues/31) (foto non disponibili dopo l'espulsione della scheda: F-16, ADR-020, T-38…T-44).

## Contesto e problema

Chi importa da una scheda SD lavora oggi direttamente sui file della scheda. L'app non scrive mai sugli originali (F-01, ADR-002), quindi non c'è rischio per i dati, ma:

- la scheda deve restare inserita fino all'ultima esportazione: se viene espulsa, le foto non attive del set non si possono più aprire né esportare (il caso è trattato da #31);
- la lettura da SD è più lenta del disco interno, e ogni cambio foto rilegge il file (ADR-014, ADR-015: un RAF da circa 21 MB viene sviluppato di nuovo a ogni selezione);
- chi vuole tenere gli scatti sul Mac deve copiarli prima dal Finder e poi importarli, in due passaggi.

**Obiettivo:** quando le foto scelte stanno su una scheda o un altro disco rimovibile, proporre di copiarle prima in una cartella del Mac scelta dall'utente e di importare le copie. Mai una copia automatica, mai una cache nascosta: i file copiati appartengono all'utente e restano dove lui li ha messi (F-08).

## Utenti e flusso

Fotografo o creator che inserisce la scheda della fotocamera, apre la cartella degli scatti (per esempio `DCIM/100_FUJI`) con ⌘O, trascinandola sulla finestra o dal Finder con Apri con.

1. SocialFrame espande le cartelle come oggi e nota che alcuni file stanno su un volume rimovibile o espellibile.
2. Mostra **una sola domanda** d'import: i pulsanti di oggi (Aggiungi al set / Sostituisci il set / Annulla con un set aperto, Importa / Annulla con il set vuoto) più la spunta **"Copia le foto sul Mac prima di importarle"**, selezionata in partenza.
3. Se serve, la conferma di sostituzione di oggi (modifiche non esportate).
4. Con la spunta: pannello cartelle (Immagini o l'ultima cartella usata, creazione cartelle permessa), controllo dello spazio, copia fuori dal MainActor con avanzamento nella barra di stato, poi import delle copie con il modo scelto al passo 2. Senza la spunta: import dalla scheda come oggi.
5. L'utente espelle la scheda e continua a lavorare: le foto del set puntano ai file sul Mac.

## Requisiti funzionali

### F-17 Copia facoltativa all'import da volume rimovibile

- **Quando:** la domanda compare solo se almeno un file da importare, dopo l'espansione delle cartelle, sta su un volume locale classificato come rimovibile (regola in "Rilevamento del volume"). Vale per pannello Apri, trascinamento sulla finestra, Apri con / trascinamento sull'icona nel Dock e file ricevuti all'avvio: tutti passano da `EditorModel.open(_:)`.
- **Scelte (decise il 3 dicembre 2026):** nessun dialogo separato. La domanda d'import diventa un foglio della finestra con i pulsanti di oggi (Aggiungi al set / Sostituisci il set / Annulla con un set aperto; Importa / Annulla con il set vuoto, che oggi non chiede nulla) e la spunta "Copia le foto sul Mac prima di importarle", selezionata in partenza e mai ricordata. Il foglio compare solo per sorgenti su volume rimovibile o espellibile; negli altri casi resta il `confirmationDialog` di oggi (o nessuna domanda con il set vuoto). Annulla non importa nulla e lascia set e foto attiva intatti. Spunta tolta = import dalla scheda come oggi. Il testo parla di "disco esterno o rimovibile", perché la stessa domanda vale per schede, chiavette e SSD esterni. Un `confirmationDialog` non può contenere una spunta: serve un foglio SwiftUI con controlli di sistema (ADR-013).
- **Cartella di destinazione:** `NSOpenPanel` come foglio della finestra, solo cartelle, `canCreateDirectories = true`, pulsante "Copia qui". La cartella iniziale è l'ultima usata per una copia se esiste ancora e non sta su un volume rimovibile, altrimenti Immagini (`~/Pictures`). Il messaggio del pannello indica quanti file verranno copiati e il loro peso totale.
- **Destinazione non valida:** una cartella sullo stesso volume di uno dei file da copiare viene rifiutata con un messaggio e il pannello si riapre. Una cartella non scrivibile produce un errore prima di copiare.
- **Selezione mista:** si copiano solo i file sul volume rimovibile; gli altri si importano dalla loro posizione. L'ordine del set resta quello di `PhotoImport.expand`.
- **Nomi e conflitti:** il nome resta quello della scheda (`DSCF0897.RAF`). Mai una sovrascrittura. Se nella cartella esiste già un file con lo stesso nome (confronto senza distinzione tra maiuscole e minuscole) e lo **stesso contenuto**, si riusa quel file senza copiarlo. Altrimenti si prova `DSCF0897-2.RAF`, `-3`, … applicando a ogni candidato la stessa regola. Due file omonimi nella stessa selezione (cartelle diverse della scheda) ricevono nomi distinti.
- **Spazio:** prima di copiare si confronta il peso dei file da copiare (esclusi quelli riusati) con lo spazio disponibile del volume di destinazione; se non basta, nessuna copia parte e un messaggio indica spazio necessario e disponibile. I file oltre il limite di peso di F-01 (512 MB) non vengono copiati: sono riportati nel riepilogo come oggi.
- **Copia:** fuori dal MainActor, un file alla volta, prima sotto un nome temporaneo nella cartella di destinazione e poi rinominato al nome definitivo senza sostituire nulla. Avanzamento "Copia %d di %d…" nella barra di stato, con un pulsante Interrompi copia. L'editor resta utilizzabile sulla foto attiva come durante un import.
- **Esito:** le copie (e i file riusati) entrano nel set al posto dei file della scheda, con il modo scelto (Aggiungi/Sostituisci) e le regole di F-11: duplicati per percorso saltati, file illeggibili saltati con riepilogo, il set precedente sostituito solo quando almeno una foto si apre. I file che non si sono potuti copiare compaiono nel riepilogo degli errori e non entrano nel set.
- **Interruzione:** Interrompi copia ferma la copia dopo il file in corso, il cui file temporaneo viene rimosso. Le copie complete restano nella cartella **ed entrano nel set** con il modo scelto, con stato "Copia interrotta: %d di %d file copiati" (deciso il 3 dicembre 2026). Rifare l'import dalla stessa scheda nella stessa cartella riusa i file già copiati, quindi riprende da dove si era fermato.
- **Originali e metadati:** i file della scheda non vengono mai scritti, rinominati né cancellati. La copia è byte per byte (`FileManager.copyItem`): EXIF e contenuto identici, date di creazione e modifica conservate.
- **Persistenza:** l'unica cosa ricordata è la cartella dell'ultima copia, come preferenza. Il set resta in memoria (ADR-005, ADR-014). (Superato da ADR-022: il set è il contenuto di un progetto salvato; nel foglio d'import Aggiungi al set / Sostituisci il set sono diventati Aggiungi al progetto / Nuovo progetto, e con Nuovo progetto la copia avviene nel nuovo progetto.)
- **Rapporto con F-16 (#31):** le foto importate come copie non dipendono più dalla scheda, quindi l'espulsione non le rende non disponibili. Senza la spunta di copia vale F-16.

## Requisiti non funzionali

- **Nessuna rete, telemetria o cache:** la copia avviene solo nella cartella scelta (F-08, AGENTS.md).
- **MainActor libero:** classificazione dei volumi, calcolo del piano, confronto dei contenuti e copia girano fuori dal MainActor; il model applica solo i risultati, scartando quelli obsoleti (stesso schema di `importTask`).
- **Osservazione (ADR-016):** il nuovo dialogo legge un valore aggiunto a `ShellValues`; avanzamento e pulsante di interruzione leggono `StatusValues`. Il pan non li cambia.
- **Accessibilità e lingua:** dialoghi e pannelli di sistema, testi in `Localizable.strings` it/en, conteggi in `Localizable.stringsdict`.
- **Prestazioni:** il confronto dei contenuti legge entrambi i file solo quando nome e peso coincidono; per una scheda reimportata costa quanto una lettura, ma evita le scritture.

## Rilevamento del volume

Misurato il 3 dicembre 2026 su questo Mac con `URLResourceValues` e `diskutil info`:

| Volume | `volumeIsRemovable` | `volumeIsEjectable` | `volumeIsInternal` | `diskutil` |
|---|---|---|---|---|
| `/` (APFS interno) | false | false | true | — |
| Scheda SD Fujifilm nel lettore integrato (ExFAT) | true | true | **true** | Protocol Secure Digital, Device Location Internal, Removable |
| Immagine disco ExFAT montata con `hdiutil` | true | true | nil | Protocol Disk Image, External, Removable |

Conseguenze:

- **`volumeIsInternal` non serve:** la scheda nel lettore integrato risulta interna. Escludere i volumi interni nasconderebbe proprio il caso principale.
- **`volumeIsRemovable`** distingue il supporto estraibile (scheda, chiavetta che si dichiara removable) dal disco fisso. È la condizione proposta.
- **`volumeIsEjectable`** è vero anche per dischi esterni USB/Thunderbolt e SSD esterni, dove molti fotografi tengono l'archivio: con "rimovibile **o** espellibile" la domanda comparirebbe a ogni import dall'archivio. Va deciso con l'utente (vedi sotto).
- Le **immagini disco** risultano rimovibili: la domanda compare anche per un `.dmg` montato. Lo si accetta (nessuna API di `URLResourceValues` le distingue; Disk Arbitration sarebbe un'altra dipendenza di sistema per un caso raro) e lo si sfrutta nei collaudi senza hardware.
- I **volumi di rete** (`volumeIsLocal == false`) sono fuori perimetro: niente domanda.
- Non misurati: lettore SD USB, chiavetta USB, SSD esterno. Vanno annotati in `docs/verifica.md` al collaudo.

Regola decisa (3 dicembre 2026): `volumeIsLocal == true && volumeIsRootFileSystem != true && (volumeIsRemovable == true || volumeIsEjectable == true)`. Anche gli SSD e i dischi esterni contano: sono comunque supporti che l'utente può staccare, e la spunta si toglie con un clic. Si usa con l'identificatore del volume (`volumeIdentifierKey`) per confrontare sorgenti e destinazione. La classificazione è un tipo puro (`VolumeTraits` → Bool) e la lettura dei valori è iniettata nel model.

## Casi limite

| Caso | Comportamento |
|---|---|
| Scheda scelta dalla radice o da `DCIM/` | Gli scatti stanno in `DCIM/100_FUJI` (sottocartella): F-11 legge solo il primo livello e risponde "Nessuna immagine trovata". La domanda non compare. Fuori perimetro qui; da valutare in un'issue sulle sottocartelle. |
| Destinazione sulla scheda stessa | Rifiutata. Altrimenti la regola dei file identici farebbe coincidere ogni file con se stesso e l'import resterebbe sulla scheda. |
| Destinazione su un altro volume rimovibile | Permessa (scelta dell'utente), ma non diventa la cartella iniziale delle copie successive. |
| Pannello che si apre sulla scheda | Evitato impostando sempre `directoryURL`: senza, `NSOpenPanel` riparte dall'ultima cartella visitata, cioè la scheda. |
| Stesso file già copiato | Riusato; il set lo salta se c'è già (stesso percorso, F-11). |
| Foto importate prima dalla scheda (senza spunta), poi con la copia | Compaiono due volte nel set (percorsi diversi): F-11 identifica i duplicati per percorso, non per contenuto. Accettato e documentato. |
| Stesso nome, contenuto diverso (contatore della fotocamera azzerato, due fotocamere) | Suffisso `-2`, `-3`, …; i file esistenti restano intatti. |
| File comparso nella cartella durante la copia | La rinomina finale non sostituisce: si prova il nome successivo. |
| Scheda espulsa durante la copia | I file restanti falliscono e finiscono nel riepilogo; le copie complete entrano nel set. Il file temporaneo viene rimosso. |
| Disco pieno durante la copia (nonostante il controllo) | Il file in corso fallisce, la copia si ferma, riepilogo con i file non copiati. |
| Annulla nel pannello cartelle | Equivale ad Annulla nel dialogo: nessun import. |
| Nuovo import mentre una copia è in corso | Oggi un nuovo import cancella quello in corso (`importTask?.cancel()`). Durante la copia la stessa regola cancellerebbe la copia a metà: proposto di interromperla come con Interrompi copia (file temporaneo rimosso, copie complete lasciate) prima di trattare il nuovo import. |
| Coppie RAW+JPG, file `.XMP` accanto agli scatti | Si copia solo ciò che l'import accetta (immagini al primo livello). I sidecar non vengono copiati. |
| File nascosti `._*` di FAT/ExFAT | Già esclusi da `PhotoImport.expand` (`skipsHiddenFiles`). |
| Permessi dalla scheda (`-rwx------` su ExFAT) | Conservati da `copyItem`. Non si normalizzano: la copia resta fedele e il file è comunque leggibile dall'utente. |

## Risposte alle domande aperte

1. **File omonimi / file identici.** Sì: stesso nome e stesso contenuto → riuso, così reimportare la stessa scheda non crea duplicati e una copia interrotta riprende. Nome uguale e contenuto diverso → suffisso numerico come "Mantieni entrambi" di F-13 (`-2`, `-3`). Mai sovrascrivere: la rinomina finale fallisce se il nome esiste. L'identità si verifica con peso uguale e confronto byte per byte (esatto, nessuna dipendenza; un hash non risparmierebbe letture). Niente confronto per sola data o peso: due scatti diversi possono avere lo stesso peso.
2. **Ricordare l'ultima cartella.** Sì, come preferenza (`@AppStorage`, come `filmstripVisible` e lo sfondo del canvas), usata solo come cartella iniziale del pannello: l'utente conferma ogni volta. Non viola ADR-005, che esclude la persistenza di progetti e sessioni, non le preferenze dell'interfaccia. Prima volta, cartella sparita o su volume rimovibile → Immagini. L'app non è in sandbox (nessun file entitlements), quindi basta il percorso; con una futura sandbox servirà un segnalibro con ambito di sicurezza.
3. **Selezione mista.** Copiare solo i file sul volume rimovibile; gli altri si importano dal Mac come oggi. Copiare anche file già sul Mac creerebbe duplicati inutili.
4. **Annullamento a metà.** Sì, con Interrompi copia nella barra di stato, a confine di file (un RAW da 20–50 MB si copia in pochi secondi). Il file in corso, ancora sotto nome temporaneo, viene rimosso; le copie complete restano, perché sono file dell'utente e il riuso le recupera alla prossima copia. Non si cancellano mai copie complete. Cosa entra nel set dopo l'interruzione va deciso dall'utente (raccomandazione sotto).
5. **Metadati e date.** Sì: `copyItem` conserva contenuto, date di creazione e modifica, permessi e attributi estesi. Verificato su un RAF della scheda: date di nascita e modifica identiche, `cmp` identico, una seconda `copyItem` sullo stesso nome fallisce con `NSFileWriteFileExistsError` (516). macOS aggiunge alla copia l'attributo `com.apple.provenance`, che non tocca i pixel. La rinomina dal nome temporaneo non cambia le date.

Ulteriori domande:

- **Ordine rispetto ad Aggiungi/Sostituisci.** Superato dalla decisione dell'utente: copia e Aggiungi/Sostituisci sono **la stessa domanda** (spunta nel foglio d'import). La classificazione dei volumi avviene in `open(_:)`, dopo l'espansione delle cartelle e prima di mostrare la domanda; la scelta della spunta viaggia con l'import in attesa attraverso la conferma di sostituzione (`discardAndOpenPendingImage`, `exportAndOpenPendingImage`). Il pannello cartelle si apre solo dopo l'ultima conferma, subito prima di `startImport`, così una copia lunga non si conclude mai in un Annulla.
- **File trascinati.** Stessa regola: il trascinamento passa da `open(_:)`. Le foto trascinate da Foto o da un'app arrivano come file temporanei sul disco interno e non fanno comparire la domanda.
- **Spazio su disco.** Controllo preventivo con `volumeAvailableCapacityForImportantUsageKey` della destinazione contro la somma dei pesi da copiare; se non basta, messaggio e nessuna copia. L'errore di spazio durante la copia resta gestito (riepilogo). Nessun margine aggiuntivo: la chiave tiene già conto dello spazio liberabile dal sistema.

## Decisioni proposte

### ADR-021 — Copia facoltativa dei file da volume rimovibile prima dell'import

**Stato:** proposta, 3 dicembre 2026 (#32). Estende ADR-014 (flusso d'import) senza emendare ADR-005.

**Decisione:**
- Dopo l'espansione delle cartelle, `EditorModel` classifica i file con un rilevatore di volume iniettato nell'`init` (come lo stimatore dell'orizzonte). Se almeno uno sta su un volume rimovibile o espellibile, la domanda d'import (Aggiungi/Sostituisci, o Importa con il set vuoto) diventa un foglio con la spunta "Copia le foto sul Mac prima di importarle"; con la spunta, il pannello cartelle si apre dopo l'eventuale conferma di sostituzione.
- I nomi di destinazione si calcolano con una funzione pura (`CopyPlan`) che riceve sorgenti, cartella, `fileExists` e un confronto di contenuto iniettati, e restituisce per ogni file: copia verso un URL, riuso di un file esistente, oppure nessuna copia (file già sul Mac). Nomi confrontati senza distinzione di maiuscole, nomi già assegnati nello stesso piano riservati.
- La copia avviene fuori dal MainActor tramite un copiatore iniettabile: copia su nome temporaneo nella cartella, rinomina senza sostituzione, verifica di cancellazione tra un file e l'altro. Poi `startImport` riceve gli URL delle copie al posto di quelli della scheda.
- `copyImport(to:)` (nome indicativo) riceve la cartella senza pannello; il pannello si limita a chiamarlo, come `exportAll(to:)`.
- La cartella dell'ultima copia è una preferenza, non dato di sessione.

**Alternative scartate:**
- *Copia automatica o cache nascosta in Application Support:* contraria a F-08 e alla richiesta dell'issue; l'utente non saprebbe dove sono i file né quando cancellarli.
- *Due domande in sequenza (Aggiungi/Sostituisci, poi Copia sul Mac / Usa dalla scheda):* un dialogo in più a ogni import da scheda; scartata dall'utente a favore della spunta nella stessa domanda.
- *Opzione "Non chiedere più":* scartata dall'utente; l'import resta prevedibile e la spunta costa un clic.
- *Solo `volumeIsRemovable`:* escluderebbe gli SSD esterni, che l'utente considera rimovibili.
- *Ricopiare sempre con suffisso:* reimportare la stessa scheda duplicherebbe ogni file.
- *Sovrascrivere i file con lo stesso nome:* vietato (mai sostituire file dell'utente senza chiedere; anche F-13 lo chiede esplicitamente).
- *Copiare anche i file già sul Mac:* duplicati senza beneficio.
- *Usare `volumeIsInternal` per escludere i dischi interni:* la scheda nel lettore integrato risulta interna.
- *Disk Arbitration per riconoscere schede e immagini disco:* precisione maggiore per un caso raro, con un'API in più da mantenere.
- *Hash (SHA-256) per l'identità:* legge comunque entrambi i file; il confronto diretto è esatto e più semplice.
- *Cancellare le copie complete all'interruzione:* cancellerebbe file già nella cartella dell'utente e impedirebbe di riprendere.

**Conseguenze:** un dialogo in più all'import da scheda; una preferenza in più; il set può contenere due volte la stessa foto se importata prima dalla scheda e poi come copia.

## Decisioni dell'utente (3 dicembre 2026)

1. **Volumi:** rimovibili **o** espellibili, quindi anche SSD e dischi esterni.
2. **Domanda:** una sola. Spunta "Copia le foto sul Mac prima di importarle" nella domanda d'import (Aggiungi/Sostituisci, o Importa con il set vuoto), poi la scelta della cartella.
3. **Interruzione:** le copie complete entrano nel set.
4. **"Non chiedere più":** no.

Resta proposto (non deciso esplicitamente): spunta selezionata in partenza e non ricordata tra un import e l'altro.

## Criteri di accettazione

- [ ] Spunta di copia mostrata solo se almeno un file (dopo l'espansione delle cartelle) sta su un volume rimovibile o espellibile; mai per file solo sul Mac. Rilevamento iniettabile nei test.
- [ ] Una sola domanda d'import con la spunta, anche con il set vuoto; conferma di sostituzione e pannello cartelle dopo; Annulla in qualsiasi punto lascia set e foto attiva intatti.
- [ ] Pannello con cartella iniziale Immagini o l'ultima cartella valida; creazione cartelle permessa; destinazione sullo stesso volume della sorgente rifiutata.
- [ ] Copia fuori dal MainActor con avanzamento e interruzione; mai sovrascritture; file identici riusati; omonimi diversi con suffisso.
- [ ] Spazio insufficiente: nessuna copia, messaggio con spazio necessario e disponibile.
- [ ] Le copie entrano nel set al posto dei file della scheda, con il modo scelto; errori riepilogati; la selezione mista copia solo i file della scheda.
- [ ] Originali sulla scheda intatti (contenuto, date, nessun file nuovo sulla scheda).
- [ ] Copie con contenuto e date di creazione/modifica identici agli originali.
- [ ] Dopo la copia, espellere la scheda non rende non disponibile nessuna foto del set (F-16).
- [ ] Test sul piano di copia e sul flusso del model con volume simulato; build e suite completa verdi.

## Scenari di test

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-45 | Aprire con ⌘O la cartella degli scatti di una scheda SD (o di un'immagine disco ExFAT montata) con set vuoto; Importa con la spunta selezionata, in una cartella nuova creata dal pannello | Domanda con spunta mostrata; pannello su Immagini; avanzamento in barra di stato; file con stessi nomi, contenuto e date; set con i percorsi sul Mac; scheda invariata. Espellendo la scheda il set resta utilizzabile. |
| T-46 | Ripetere T-45 nella stessa cartella, poi con un file omonimo ma diverso già presente | Nessuna nuova copia per i file identici e nessun doppione nel set; il file diverso resta intatto e la copia riceve `-2`. Il pannello parte dall'ultima cartella usata. |
| T-47 | Set aperto con modifiche non esportate; trascinare file dalla scheda; spunta selezionata, Sostituisci il set → Scarta modifiche e apri → cartella; ripetere con Annulla a ogni passo e con la spunta tolta | Una sola domanda d'import con la spunta, nessuna copia prima dell'ultima risposta; con Annulla nessun file copiato e set intatto; senza spunta import dalla scheda. |
| T-48 | Selezione mista: file del Mac e file della scheda, prima senza spunta e poi con la spunta | Senza spunta import come oggi; Copia copia solo i file della scheda; ordine del set invariato. Nessuna domanda per una selezione solo sul Mac, per i file trascinati da Foto e per un volume di rete. |
| T-49 | Interrompi copia a metà; poi ripetere la copia; poi espellere la scheda durante una copia | Nessun file temporaneo o parziale nella cartella; le copie complete restano e la ripetizione le riusa; espulsione: riepilogo dei file non copiati, le copie complete nel set. |
| T-50 | Destinazione sulla scheda stessa; destinazione con spazio insufficiente (immagine disco piccola); file oltre 512 MB | Destinazione rifiutata con messaggio; spazio: nessuna copia e messaggio con i due valori; file troppo grande non copiato e indicato nel riepilogo. |

Test automatici (model, non XCUITest):

- `CopyPlanTests`: nomi invariati; omonimi nella selezione; conflitto con file identico (riuso) e diverso (suffisso, anche dopo un `-2` identico); nomi che differiscono solo per maiuscole; file non rimovibili esclusi; somma dei pesi da copiare senza i riusati.
- Classificazione dei volumi: tabella di `VolumeTraits` (SD nel lettore integrato con `internal == true`, immagine disco, disco fisso esterno, radice, rete).
- `EditorModel` con rilevatore finto (una cartella temporanea dichiarata "rimovibile") e copiatore reale su cartelle temporanee: domanda mostrata/non mostrata, ordine con Aggiungi/Sostituisci, Annulla, `copyImport(to:)` senza pannello, set con gli URL delle copie, originali byte per byte invariati, destinazione sullo stesso volume rifiutata.
- Copiatore finto che fallisce al file N o attende un segnale: riepilogo errori, interruzione tra due file, nessun file temporaneo rimasto, risultati obsoleti scartati se parte un altro import.
- Spazio: capacità disponibile iniettata.

## Impatto sulla documentazione e sul codice

- `docs/requisiti-prodotto.md`: nuovo F-17; rimando da F-11.
- `docs/adr.md`: ADR-021 in testa.
- `docs/scenari-test.md`: T-45…T-50.
- `docs/verifica.md`: esiti dei collaudi e volumi non provati (lettore USB, chiavetta, SSD esterno).
- `CLAUDE.md`: una riga nella sezione Set di foto su `CopyPlan` e sul rilevatore iniettato.
- `Sources/SocialFrame/Resources/{it,en}.lproj/Localizable.strings` e `.stringsdict`: dialogo, pannello, avanzamento, riepilogo, spazio, destinazione rifiutata.
- Codice previsto: `CopyPlan` e `VolumeTraits` accanto a `ExportPlan` in `PhotoSet.swift` (o in un file nuovo); in `EditorModel` il controllo prima di `startImport`, `copyImport(to:)`, il pannello, il task di copia cancellabile; nuovo flag del dialogo in `ShellValues` e avanzamento in `StatusValues` (`EditorObservation.swift`, ADR-016); `confirmationDialog` nella radice di `EditorView.swift`; voce Interrompi copia nella barra di stato.

## Rischi e limiti di verifica

- **Hardware:** misurati solo la scheda SD nel lettore integrato e un'immagine disco. Lettori USB, chiavette e SSD esterni possono dichiararsi in modo diverso (alcune chiavette si dichiarano "fixed"): da collaudare e annotare.
- **Domanda troppo frequente** se si sceglie anche `volumeIsEjectable` (archivi su disco esterno).
- **Doppioni nel set** tra import dalla scheda e import delle copie: limite accettato di F-11.
- **Cancellazione a confine di file:** un file molto grande ritarda l'interruzione di qualche secondo; `copyfile(3)` con callback permetterebbe di fermarsi a metà file, a costo di più codice.
- **Sandbox futura:** il percorso ricordato andrebbe sostituito da un segnalibro con ambito di sicurezza.
- **Test model ≠ UI reale:** dialoghi, pannello e barra di stato vanno collaudati sull'app (`./scripts/build-app.sh`) con una scheda vera o un'immagine disco; i test usano un volume simulato.
