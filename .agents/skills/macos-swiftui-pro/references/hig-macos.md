# HIG macOS e Liquid Glass

Regole distillate dalle pagine Apple lette il 12 novembre 2026 e, per barra dei menu, tastiera, puntatore, annulla, slider, trascinamento, file e impostazioni, l'8 dicembre 2026 (date di aggiornamento di Apple tra parentesi; "senza data" se la pagina non ne dichiara una). L'8 dicembre 2026 le date delle pagine già citate risultavano invariate. Se una regola qui sembra superata, ricontrolla la fonte e aggiorna questo file con la nuova data.

**Come ricontrollare una pagina.** L'HTML delle HIG è renderizzato in JavaScript, ma Apple serve lo stesso contenuto in JSON a `https://developer.apple.com/tutorials/data/design/human-interface-guidelines/<pagina>.json`, dove `<pagina>` è l'ultimo tratto dell'URL (`toolbars`, `the-menu-bar`…). La data dell'ultima modifica e la sua descrizione stanno in `metadata.customMetadata["alert-date"]` e `["alert-text"]`; il testo in `primaryContentSections[].content[]` (blocchi `heading`, `paragraph`, `unorderedList`, `table`), con i titoli dei link in `references`. Basta `curl` più `jq` per confrontare le date con quelle tra parentesi qui sotto. Riassumi con parole tue: il testo è di Apple, non va copiato nel repository.

## Livelli: navigazione sopra, contenuto sotto

Fonti: [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) (9 set 2025), [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).

- Liquid Glass è il **livello funzionale** di controlli e navigazione (toolbar, sidebar, inspector, popover) che galleggia sopra il **livello contenuto**. Nel livello contenuto usa materiali standard o colori semantici, mai vetro.
- Eccezione prevista dal sistema: slider e toggle assumono l'aspetto vetro solo mentre li si usa. Succede da sé con i controlli standard; non replicarlo.
- I componenti di sistema adottano il vetro automaticamente. Applica `glassEffect` a un controllo personalizzato con parsimonia, solo per gli elementi funzionali più importanti.
- Variante **regular** per quasi tutto (blur e luminosità garantiscono la leggibilità); **clear** solo per elementi sopra media ricchi, eventualmente con un velo scuro al 35% se la foto sottostante è chiara.
- Niente vetro sopra vetro e niente controlli sovrapposti o affollati: usa le spaziature standard.
- Riduci gli sfondi personalizzati in toolbar, split view e barre: coprono vetro ed effetto bordo di scorrimento.
- Più effetti personalizzati vicini vanno in un `GlassEffectContainer` (prestazioni e morphing).

## Finestra

Fonti: [Windows](https://developer.apple.com/design/human-interface-guidelines/windows) (9 giu 2025), [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (16 dic 2025), [Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos) (28 ott 2026).

- **Non intitolare la finestra con il nome dell'app**: il titolo descrive il contenuto (qui il file aperto), breve, idealmente sotto 15 caratteri. Il sottotitolo porta il contesto secondario.
- Niente cornici o controlli finestra personalizzati; finestre ridimensionabili con contenuto che si adatta.
- **Barra inferiore:** evita informazioni o azioni critiche; ammessa solo per poche informazioni sul contenuto (stile barra di stato del Finder). Se serve di più, usa l'inspector.
- Sfrutta lo schermo grande per mostrare più contenuto con meno livelli e meno modalità; supporta schermo intero.
- Mac con schermo touch (ott 2026): target più ampi o controlli che si espandono al tocco, mantenendo dimensioni e densità ottimizzate per puntatore e tastiera.

## Toolbar

Fonte: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (16 dic 2025).

- Pochi elementi scelti; il sistema aggiunge da solo il menu di overflow quando non c'è spazio: **non crearne uno a mano** e non progettare layout che vadano in overflow di default.
- **Tre zone.** Leading: mostra/nascondi sidebar, titolo, eventuale menu documento (fissi, non personalizzabili). Centro: controlli comuni, collassano nell'overflow. Trailing: elementi sempre visibili, pulsanti che aprono inspector, ricerca, menu Altro, azione primaria.
- **Al massimo tre gruppi**, raggruppati per funzione e frequenza. Separare con lo spaziatore fisso di sistema, non con spazi manuali.
- Preferisci **simboli di sistema senza bordo**: la sezione è già un contenitore e il sistema gestisce hover e selezione. Non mescolare testo e icone nello stesso gruppo.
- **Una sola azione primaria con stile prominente**, sul lato trailing (Fine, Invia, nel nostro caso Esporta).
- Riduci sfondi e controlli tinti: lascia che il colore della toolbar venga dal contenuto; usa lo stile di effetto bordo quando serve separare toolbar e contenuto. Su contenuti colorati (foto) preferisci la toolbar monocromatica.
- Componenti standard: i raggi sono concentrici con la barra. Un componente personalizzato deve esserlo a sua volta.
- **macOS:** ogni elemento della toolbar deve esistere anche come comando nella barra dei menu, perché la toolbar si può personalizzare o nascondere. Valuta la personalizzazione della toolbar per un'app d'uso prolungato.
- Nascondere un elemento significa nascondere l'intero `ToolbarItem`, non la vista al suo interno (altrimenti resta una capsula vuota).
- Ogni icona ha un'etichetta accessibile.

## Sidebar

Fonte: [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars) (8 giu 2026).

- Navigazione tra aree o collezioni di primo livello; selezione evidenziata in modo persistente ([Split views](https://developer.apple.com/design/human-interface-guidelines/split-views)).
- Al massimo due livelli; gruppi con controlli di apertura ed etichette concise.
- Simboli SF familiari per le righe. **Dal 2026 le icone usano il colore di accento dell'app** e devono rispettare l'accento scelto dall'utente; colori fissi solo con un significato preciso.
- Contenuto visivamente ricco può estendersi sotto la sidebar con `backgroundExtensionEffect()`.
- Comandi Mostra/Nascondi sidebar nel menu Vista; non nascondere la sidebar di default; niente azioni critiche in fondo alla sidebar.

## Inspector e split view

Fonti: [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [Panels](https://developer.apple.com/design/human-interface-guidelines/panels), [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).

- Layout sidebar + contenuto + inspector con `NavigationSplitView` e `inspector(isPresented:content:)`: il sistema applica il materiale corretto e l'inspector ha uno strato più sobrio della sidebar.
- L'inspector mostra i dettagli della selezione corrente e si aggiorna con essa. Preferisci controlli di regolazione diretta (slider, stepper) a passaggi multipli.
- Pannelli nascondibili: offri più modi per riaprirli (pulsante trailing in toolbar, comando di menu con scorciatoia). Nel menu: "Mostra inspector", senza la parola "pannello".
- Un pannello flottante (`NSPanel`) non entra nell'elenco finestre del menu Finestra, non ha il pulsante di riduzione nel Dock, torna davanti quando l'app si attiva e si nasconde quando l'app è inattiva. Lo stile HUD scuro solo in app di media e quando un pannello standard coprirebbe il contenuto, piccolo, con poco colore e quasi senza controlli: in generale preferisci il pannello standard ([Panels](https://developer.apple.com/design/human-interface-guidelines/panels), senza data).
- Larghezze minime e massime ragionevoli; divisore sottile.
- Controlla le safe area accanto a sidebar e inspector perché il contenuto vi passi sotto correttamente.

## Liste, form, sezioni

Fonte: [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).

- Liste, tabelle e form hanno righe più alte e sezioni più arrotondate: usa `Form` con `.formStyle(.grouped)` invece di stack personalizzati.
- Le intestazioni di sezione non sono più in maiuscolo forzato: scrivile già nella forma finale (in italiano iniziale maiuscola, in inglese title case).

## Effetto bordo di scorrimento

Fonte: [Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views) (8 giu 2026).

- Preferisci lo stile **automatico**; usalo solo quando una scroll view passa sotto elementi fluttuanti; un effetto per vista. In uno split view ogni pannello può avere il proprio, di altezza coerente.
- Barre personalizzate con contenuto che scorre sotto: `safeAreaBar(edge:alignment:spacing:content:)`.

## Colore

Fonte: [Color — Liquid Glass color](https://developer.apple.com/design/human-interface-guidelines/color) (16 dic 2025).

- Il vetro non ha colore proprio: prende quello del contenuto. Colora con parsimonia, solo stato o azione primaria; per l'azione primaria colora lo **sfondo** (stile prominente), non simbolo o testo.
- Non tingere lo sfondo di più controlli. Con contenuti colorati (le foto dell'utente) mantieni toolbar monocromatiche.
- Colori di sistema o personalizzati con varianti chiaro/scuro e alto contrasto.

## Menu

Fonte: [Menus](https://developer.apple.com/design/human-interface-guidelines/menus) (8 giu 2026).

- Icone nei menu con parsimonia: azioni comuni e funzioni chiave, concetti visivi come ruotare o capovolgere. Icone per tutte le voci di un gruppo o per nessuna; nessuna icona se non ce n'è una chiara.
- Usa le icone standard per le azioni comuni; ellissi quando servono altre scelte; voci non disponibili attenuate ma menu sempre apribile.

## Barra dei menu

Fonte: [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar) (9 giu 2025).

- **Ordine fisso:** menu app, Archivio (File), Modifica, Formato, Vista, menu specifici dell'app, Finestra, Aiuto. I menu propri dell'app stanno tra Vista e Finestra, dal più generale al più specifico, e se possibile rispecchiano la gerarchia dei dati (qui: progetto, foto, immagine). Formato si omette se l'app non modifica testo formattato.
- **Stesso insieme di voci sempre:** una voce non applicabile si disattiva, non si nasconde. Vale anche per le voci che dipendono dalla foto attiva o dal progetto davanti.
- **Ogni comando nella barra dei menu**, anche se raro o già presente in toolbar, inspector o menu contestuale: è lì che si cerca un comando, si scopre la scorciatoia e lo raggiunge l'Accesso completo da tastiera.
- Titoli dei menu brevi, meglio di una parola.
- **Menu app:** Informazioni su (con separatore subito dopo, nome breve, senza numero di versione), Impostazioni… solo per impostazioni dell'app; quelle del documento vanno nel menu Archivio.
- **Menu Archivio:** Nuovo, Apri…, Apri recente (nomi riconoscibili, mai percorsi, dal più recente, con Cancella menu), Chiudi, Salva, Duplica (preferito a Salva come/Esporta per creare una copia del documento), Rinomina…, Sposta in…, Esporta come… (solo per formati che l'app non apre; dopo l'export il documento resta aperto e il file esportato non si apre), Ripristina a. Salvataggio automatico periodico.
- **Menu Modifica:** Annulla e Ripeti in cima, con il bersaglio nel titolo ("Annulla Ritaglio"); Elimina, non "Cancella" o "Rimuovi", per l'equivalente del tasto Elimina.
- **Menu Vista:** esiste anche se offre solo Schermo intero. Le voci mostra/nascondi riflettono lo stato attuale ("Nascondi barra laterale" quando è visibile). Contiene mostra/nascondi barra degli strumenti, Personalizza barra degli strumenti, mostra/nascondi barra laterale, Entra/Esci da schermo intero.
- **Menu Finestra:** esiste anche con una sola finestra, con Contrai e Zoom per l'accesso da tastiera; può mostrare e nascondere pannelli; elenca le finestre aperte in ordine alfabetico, senza pannelli né viste modali. Zoom non entra in schermo intero.
- **Voci dinamiche** (cambiano tenendo premuto un tasto modificatore, come Contrai → Contrai tutto con Opzione): rare, un solo modificatore, mai unico modo per fare qualcosa, solo nella barra dei menu.

## Tastiera e scorciatoie

Fonte: [Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards) (9 giu 2025).

- Supporta l'**Accesso completo da tastiera**: finestre, menu e controlli raggiungibili e attivabili solo da tastiera. Provalo attivandolo in Impostazioni di Sistema › Accessibilità.
- **Non riusare le scorciatoie standard** per altre azioni. Quelle che un editor di foto incontra più spesso: ⌘Z/⇧⌘Z annulla/ripeti, ⌘A/⇧⌘A seleziona/deseleziona tutto, ⌘N nuovo, ⌘O apri, ⌘S salva, ⇧⌘S duplica, ⌘W chiudi, ⌘P stampa, ⌘, impostazioni, ⌘? aiuto, ⌘M contrai, ⌘H nascondi, ⌘Q esci, ⌥⌘I finestra inspector, ⌥⌘T mostra/nascondi barra degli strumenti, ⌃⌘F schermo intero, ⌘F trova, Esc e ⌘. annullano l'operazione in corso, ⌘\` finestra successiva. Una standard si ridefinisce solo se la sua azione non ha senso nell'app (es. ⌘I senza testo da rendere corsivo → Informazioni).
- **Scorciatoie personalizzate** solo per i comandi dell'app usati più spesso. ⌘ come modificatore principale, ⇧ come secondario per un comando collegato, ⌥ di rado per funzioni avanzate, ⌃ da evitare (lo usa il sistema). Con modificatori diversi da ⌘ usa solo lettere, perché altri caratteri cambiano tra tastiere.
- Ordine dei modificatori nella visualizzazione: ⌃ ⌥ ⇧ ⌘. Non aggiungere ⇧ a un tasto con carattere superiore: si scrive ⌘? non ⇧⌘/.
- Non creare una scorciatoia aggiungendo un modificatore a una esistente per un comando non collegato (⇧⌘Z deve restare legato ad annulla/ripeti).
- Modificatori durante i gesti: ⌘ mentre si trascina sposta in gruppo, ⇧ mentre si ridimensiona vincola le proporzioni, un tasto freccia tenuto premuto sposta la selezione dell'unità minima dell'app.

## Puntatore e gesti

Fonte: [Pointing devices](https://developer.apple.com/design/human-interface-guidelines/pointing-devices) (28 ott 2026).

- Gesti coerenti con il sistema e mai ridefiniti quelli di sistema: pizzico per lo zoom, rotazione con due dita, smart zoom, scorrimento, clic secondario per il menu contestuale. Lo stesso risultato con mouse, trackpad, tocco o tastiera, anche con i modificatori.
- **Cursori standard per significato:** freccia per selezionare e interagire; mano aperta quando il contenuto si può trascinare (SwiftUI `grabIdle`) e mano chiusa mentre lo si trascina (`grabActive`); croce per una selezione rettangolare precisa (`rectSelection`, come in Anteprima); `frameResize(position:directions:)` per lati e angoli di un rettangolo ridimensionabile, con la variante a una sola direzione quando ha raggiunto il minimo o il massimo; `zoomIn`/`zoomOut` su un canvas; non consentito durante un trascinamento che non si può rilasciare lì; copia con ⌥ durante un trascinamento.
- Il puntatore rivela i controlli che si riducono o svaniscono da soli.
- **Mac con schermo touch:** un controllo che appare solo al passaggio del puntatore deve comparire toccandone la zona, se è essenziale (non per tooltip o informazioni statiche); il tocco che lo rivela non lo attiva e non cambia la selezione; si nasconde dopo l'uso o dopo qualche secondo; i controlli essenziali nascosti stanno anche in un menu contestuale (tocco prolungato). Non renderli sempre visibili solo per il tocco.

## Annulla e ripristina

Fonte: [Undo and redo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo) (senza data).

- Annulla e Ripeti in cima al menu Modifica con ⌘Z e ⇧⌘Z. Pulsanti dedicati solo se davvero necessari, con i simboli di sistema e in toolbar.
- Rendi prevedibile il risultato: il titolo della voce nomina l'operazione ("Annulla Raddrizza").
- **Mostra l'effetto**: se l'operazione annullata riguarda qualcosa fuori vista (un'altra foto, una parte del canvas non visibile), portalo in vista, altrimenti si annulla ancora pensando che non sia successo nulla.
- Nessun limite superfluo: ci si aspetta di poter annullare tutto dall'apertura o dall'ultimo salvataggio. Valuta di raggruppare regolazioni successive della stessa proprietà in un solo passo e di offrire un modo per annullare tutto da quel punto.

## Slider

Fonte: [Sliders](https://developer.apple.com/design/human-interface-guidelines/sliders) (21 giu 2023).

- Minimo sul lato leading, massimo sul trailing; un valore che ruota senza fine (angoli) può usare uno slider circolare.
- **Anteprima dal vivo** mentre il valore cambia.
- Etichetta che introduce lo slider. Tacche per scale con punti di riferimento, etichettando di solito solo minimo e massimo; tooltip con il valore del cursore al passaggio del puntatore.
- Per intervalli ampi affianca un campo di testo e uno stepper per il valore esatto.
- Personalizza l'aspetto (colori, icone ai lati) solo se comunica qualcosa.

## Trascinamento

Fonte: [Drag and drop](https://developer.apple.com/design/human-interface-guidelines/drag-and-drop) (24 ott 2023).

- Supportalo dove le persone lo provano e offri sempre un'alternativa da menu.
- Nello stesso contenitore il rilascio sposta, tra contenitori o app diverse copia; ⌥ al rilascio forza la copia nello stesso contenitore. Scegli il comportamento che rischia meno perdite di dati.
- Multi-elemento quando ha senso, con un badge numerico; se la destinazione accetta solo alcuni elementi, aggiorna il numero.
- **Feedback continuo:** immagine di trascinamento traslucida dopo circa 3 punti di movimento; evidenzia la destinazione solo mentre il contenuto è sopra e solo se può accettarlo; cursore "non consentito" altrimenti; animazione di ritorno o dissolvenza quando il rilascio fallisce; avanzamento visibile se il trasferimento richiede tempo.
- Dopo il rilascio il contenuto resta selezionato nella destinazione. Il rilascio si può annullare; se non si può, chiedi conferma prima.
- Accetta la versione più ricca offerta; quando si trascina fuori, offri più versioni dalla più fedele alla meno fedele. Valuta il trascinamento verso il Finder in un formato che l'app riapre.
- Permetti di trascinare da una finestra inattiva senza attivarla e con un solo movimento (selezione e trascinamento insieme).

## File e salvataggio

Fonte: [File management](https://developer.apple.com/design/human-interface-guidelines/file-management) (10 giu 2024).

- Nuovo e Apri nel menu Archivio con le scorciatoie standard; pannello di apertura di sistema salvo motivi seri. Il pulsante del pannello può nominare il compito ("Importa" invece di "Apri"); valuta la selezione multipla.
- **Salvataggio automatico** periodico, alla chiusura e al cambio di app: il lavoro resta salvo finché la persona non annulla o elimina.
- Un documento nuovo si chiama "Senza titolo" finché non riceve un nome; il pannello di salvataggio permette nome, posizione e formato e può avere una vista accessoria con opzioni pertinenti.
- Estensioni dei file nascoste di default, ma visibili se la persona lo sceglie, con la scelta rispettata in ogni pannello.
- Per un tipo di file proprio valuta un generatore Quick Look, così Finder e Spotlight mostrano un'anteprima.

## Impostazioni

Fonte: [Settings](https://developer.apple.com/design/human-interface-guidelines/settings) (10 giu 2024).

- Poche impostazioni, valori predefiniti buoni per la maggior parte delle persone. Niente copie di impostazioni di sistema (accessibilità, aspetto, scorrimento) e niente domande su ciò che l'app può rilevare da sola.
- Nella finestra Impostazioni (⌘, dal menu app) solo opzioni generali e cambiate di rado. Le opzioni di un compito (mostrare o nascondere parti della vista, filtri, ordinamento) stanno dove agiscono; quelle del documento nel menu Archivio.
- Nessun pulsante Impostazioni nella toolbar della finestra principale.
- Finestra Impostazioni: pulsanti di riduzione e ingrandimento disattivati; toolbar non personalizzabile, sempre visibile, con il pannello attivo indicato; titolo uguale al pannello visibile (o "Impostazioni di <App>" con un solo pannello); riapre l'ultimo pannello usato.

## Accessibilità e impostazioni di sistema

- Il vetro si adatta da sé a Riduci trasparenza, Aumenta contrasto e alla preferenza di aspetto del vetro scelta dall'utente; gli elementi personalizzati vanno provati con ciascuna.
- Mostra bordi: leggi `accessibilityShowBorders` (vedi [liquid-glass-api.md](liquid-glass-api.md)) nei controlli personalizzati.
- Riduci movimento: nessun morphing o animazione ampia; dissolvenza.
- Icone sempre con etichetta testuale accessibile; nomi distinti per elementi raggruppati.

## Novità WWDC26 (macOS 27)

Fonte: trascrizione della [Platforms State of the Union 2026](https://developer.apple.com/videos/play/wwdc2026/102/), letta in parte. Comportamenti automatici con i componenti standard; verificali a schermo prima di basarci decisioni.

- Vetro rifinito (bordo scurito, riflessi più marcati) applicato automaticamente alle app che usano già Liquid Glass.
- Sidebar estese fino ai bordi della finestra; icone della sidebar colorate con l'accento tramite `List` e `Label`, con tinta per elemento personalizzabile.
- Tutte le finestre hanno lo stesso raggio d'angolo, più stretto.
- Quando il contenuto scorre sotto barre fluttuanti appare una toolbar uniforme in alto, regolabile con le API di effetto bordo esistenti.
- Le icone nei menu sono nascoste di default; un'API le mostra per le azioni chiave (nome non verificato: cercalo nell'SDK prima di usarlo).
- Non verificati per macOS: il cursore di tinta "da trasparente a coprente" annunciato per iOS e la rimozione dell'opzione di compatibilità con il vecchio design.
