<div align="center">

<img src="Resources/AppIcon.png" width="128" height="128" alt="Icona di SocialFrame">

# SocialFrame

**Editor fotografico nativo per macOS: ritaglia, raddrizza ed esporta le tue foto alla misura giusta per Instagram, YouTube, Facebook, LinkedIn e X (Twitter). Funziona interamente offline.**

[![Ultima release](https://img.shields.io/github/v/release/RizzoG99/social-media-optimiser?label=download&color=0a84ff)](https://github.com/RizzoG99/social-media-optimiser/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![CI](https://github.com/RizzoG99/social-media-optimiser/actions/workflows/ci.yml/badge.svg)](https://github.com/RizzoG99/social-media-optimiser/actions/workflows/ci.yml)
[![Licenza: MIT](https://img.shields.io/badge/licenza-MIT-green)](LICENSE)

[English](README.md) · **Italiano**

<img src="docs/images/editor.png" alt="Editor di SocialFrame: preset Instagram nella barra laterale, foto di un tramonto inquadrata come post verticale 1080 × 1350, inspector a destra e pellicola con foto valutate" width="900">

</div>

SocialFrame (repository: *social-media-optimiser*) è pensato per chi pubblica le proprie foto. Apri uno scatto o un intero set, scegli la destinazione (post verticale Instagram, miniatura YouTube, copertina LinkedIn…), inquadra, livella l'orizzonte ed esporta un JPEG o PNG alle dimensioni esatte in pixel. L'app non ha account, caricamenti o telemetria, e gli originali non vengono mai modificati.

## Download

Scarica il DMG più recente, **firmato e notarizzato**, da [**Releases**](https://github.com/RizzoG99/social-media-optimiser/releases/latest):

- `SocialFrame-<versione>-universal.dmg` funziona su Mac Apple Silicon e Intel.
- `SocialFrame-<versione>-arm64.dmg` è un download più leggero, solo per Apple Silicon.

Apri il DMG e trascina SocialFrame in Applicazioni. Serve macOS 14 Sonoma o successivo. L'interfaccia è in italiano e in inglese.

## Funzioni

- **27 preset social** per Instagram, YouTube, Facebook, LinkedIn e X: post, storie, copertine di Reel e Shorts, miniature, immagini profilo e copertine. Ogni preset mostra pixel, rapporto d'aspetto e la data dell'ultimo controllo della fonte.
- **Inquadratura col trascinamento.** Pan, zoom a pizzico, ritaglio con otto maniglie, rotazione a passi di 90° e griglie di composizione (terzi, sezione aurea, centro, diagonali, griglia fitta).
- **Autolivella** stima l'orizzonte sul Mac con il framework Vision di Apple, in un solo passo annullabile. In alternativa si livella a mano con uno slider preciso.
- **Timbro clone** elimina piccole distrazioni copiando pixel da un'altra zona della tua foto. Non usa AI generativa.
- **Set di foto.** Apri più foto o una cartella, scorrile nella pellicola e valutale *Mi piace* / *Non mi piace* con `P` / `X`. **Esporta tutto** salva tutte le foto tranne quelle *Non mi piace*, ognuna con il proprio preset e le proprie modifiche.
- **Mostra originale** (`⇧⌘O`) per confrontare la modifica con lo scatto intatto.
- **Annulla/Ripristina** completo su ogni modifica, cambi di preset compresi.
- **Export pulito** a dimensioni esatte in sRGB, con le trasparenze composte su bianco. I metadati dell'originale, posizione GPS compresa, non vengono mai copiati.
- **Importa** JPEG, PNG, HEIC, TIFF e i RAW che macOS sa decodificare. Le foto grandi usano un proxy veloce per l'anteprima; l'export usa sempre la piena risoluzione.

<table>
<tr>
<td width="50%"><img src="docs/images/crop.png" alt="Strumento Ritaglia con griglia dei terzi su una foto del deserto"></td>
<td width="50%"><img src="docs/images/auto-straighten.jpg" alt="Foto notturna con orizzonte storto, prima e dopo Autolivella (−6,0°)"><br><br><img src="docs/images/clone-stamp.jpg" alt="Una barca a vela rimossa da un lago con due timbri clone"></td>
</tr>
<tr>
<td align="center"><sub>Ritaglio con griglie di composizione</sub></td>
<td align="center"><sub>Autolivella e Timbro clone</sub></td>
</tr>
</table>

<sub>Gli screenshot mostrano l'interfaccia in inglese e paesaggi sintetici generati per questo README.</sub>

## Come si usa

1. Apri le foto con `⌘O` oppure trascina file o una cartella nella finestra.
2. Scegli piattaforma e destinazione nella barra laterale.
3. Trascina per inquadrare e usa il pizzico o lo slider per lo zoom. Premi **Autolivella** (`⌘L`) o livella a mano, poi passa a **Ritaglia** (`⌘2`) per griglie e maniglie.
4. Per le piccole distrazioni apri **Strumenti** (`⌘3`) e attiva il **Timbro clone**. Clicca la sorgente, poi la zona da coprire. `⌥`-clic sceglie una nuova sorgente.
5. Esporta con `⇧⌘E`, o l'intero set con **Esporta tutto** (`⌥⇧⌘E`).

| Scorciatoia | Azione |
| --- | --- |
| `⌘Z` / `⇧⌘Z` | Annulla / Ripristina |
| `⌘←` / `⌘→` | Foto precedente / successiva |
| `P` / `X` / `U` | Mi piace / Non mi piace / togli valutazione (`⇧P` e `⇧X` passano anche alla foto successiva) |
| `⇧⌘O` | Mostra originale |
| `⌘1` `⌘2` `⌘3` | Inquadratura / Ritaglia / Strumenti |

Le modifiche restano in memoria finché l'app è aperta: esporta prima di uscire. SocialFrame chiede conferma prima di scartare foto con modifiche non esportate.

## Limiti dichiarati

- Le misure dei preset sono **target pratici**, non garanzie: i social possono comunque ridimensionare, ricomprimere o ritagliare ciò che carichi. Fonti e date sono in [docs/preset-e-fonti.md](docs/preset-e-fonti.md).
- JPEG comprime con perdita. Ridimensionamento e conversione colore modificano i pixel.
- I preset Storie, Reel e Shorts producono immagini statiche, non video.
- In ingresso il limite è 512 MB e 120 milioni di pixel; in uscita 40 milioni di pixel. Non tutti i RAW sono garantiti, e dei file multipagina o animati si usa la prima immagine.
- La release 0.1.0 è stata provata solo su macOS 27. L'avvio su Mac Intel, con Rosetta e su macOS 14 non è ancora verificato.

## Compilare dai sorgenti

Servono Xcode 16 o successivo, oppure i Command Line Tools con Swift 6 e l'SDK macOS. Non ci sono dipendenze esterne.

```sh
swift test --enable-code-coverage   # suite completa
./scripts/build-app.sh              # build release → .build/SocialFrame.app
open .build/SocialFrame.app
```

Puoi anche aprire `SocialFrame.xcodeproj` in Xcode e premere Run (`⌘U` esegue i test). Le build locali sono firmate ad hoc. [docs/rilascio.md](docs/rilascio.md) descrive come si produce il DMG notarizzato.

**Architettura:** `Sources/SocialCore` è il motore immagini senza UI, basato su ImageIO, Core Image e Vision. Anteprima ed export condividono un unico percorso geometrico. `Sources/SocialFrame` contiene l'app SwiftUI. GitHub Actions esegue i test e la build dell'app a ogni push e pull request.

## Documentazione

- [Requisiti di prodotto e funzionali](docs/requisiti-prodotto.md)
- [Decisioni architetturali (ADR)](docs/adr.md)
- [Preset e fonti ufficiali](docs/preset-e-fonti.md)
- [Scenari di test](docs/scenari-test.md) e [registro delle verifiche](docs/verifica.md)
- [Localizzazione](docs/localizzazione.md) · [CI](docs/ci.md) · [Rilascio](docs/rilascio.md)

## Contribuire

Issue e pull request sono benvenute. Leggi [AGENTS.md](AGENTS.md) per le regole di contributo: gli originali restano intatti, anteprima ed export condividono la stessa geometria, ogni modifica è annullabile, e l'app resta offline e senza telemetria.

## Licenza

SocialFrame è distribuito con [licenza MIT](LICENSE). Copyright (c) 2026 Gabriele Rizzo.
