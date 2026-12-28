# PerKey

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Apple Silicon + Intel](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-lightgrey)
![License MIT](https://img.shields.io/badge/license-MIT-green)
![No network](https://img.shields.io/badge/network-none-brightgreen)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-support-FFDD00?style=flat&logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/shardana23)

**One keyboard layout per physical keyboard, automatically.**

PerKey is a small menu-bar app for macOS. If you use an external keyboard with a
different layout from your Mac's built-in one, PerKey switches the input source
the moment you start typing on it — and switches back when you return to the
Mac keyboard.

- No keystrokes are stored, logged or sent anywhere.
- No network access at all.
- Free and open source (MIT).

The interface follows the macOS language: **English by default**, Italian on
Italian systems. You can override it per app in System Settings → General →
Language & Region → Applications.

**Website:** <https://shardana23.github.io/PerKey/>

## Features

- One layout per physical keyboard, switched automatically.
- Guided first run with a stylised keyboard preview.
- Recognises a keyboard's layout from a single key press (the `?` key).
- Sound on/off with adjustable volume, or complete silence.
- Hide the menu-bar icon; open PerKey from Applications to bring it back.
- English and Italian, following the macOS language.
- Configuration export/import. No keystrokes stored, no network, no telemetry.

## Demo

<p align="center">
  <img src="docs/screenshots/perkey-switch.gif" alt="PerKey switching the macOS layout between two physical keyboards" width="640">
</p>

<p align="center"><sub>Two keyboards, two layouts: U.S. and French, then German and Russian.</sub></p>

## Screenshots

<p align="center">
  <img src="docs/screenshots/setup-permission.jpeg" width="31%" alt="PerKey setup: Input Monitoring permission on macOS">
  <img src="docs/screenshots/setup-keyboard.jpeg" width="31%" alt="PerKey recognising the external keyboard layout with the ? key">
  <img src="docs/screenshots/settings.jpeg" width="31%" alt="PerKey settings: per-keyboard layouts, sound and volume">
</p>

<p align="center"><sub>Guided setup, layout preview and settings (English interface).</sub></p>

## Who it is for

- You use a Mac with an Italian (or another) layout and an external mechanical keyboard with a US layout.
- You switch input source by hand every time you move between the two.
- You want each keyboard to keep its own layout, without remapping keys.

## FAQ

**Does PerKey remap keys?** No. It only selects the macOS input source; keys keep their normal meaning.
**Does it work alongside Karabiner-Elements?** Yes: Karabiner remaps keys, PerKey chooses the layout.
**Does it record what I type?** No. It reads which *device* sent a key and discards the event.
**Why does macOS ask to quit and reopen after granting the permission?** macOS applies Input Monitoring when a process starts, so the app must restart once.
**Does it need the network?** Never. No analytics, no telemetry, no update checks.

---

## Requirements

- macOS 13 Ventura or later (Apple Silicon and Intel).
- The **Input Monitoring** permission, which macOS asks for on first launch.
  It is used only to know *which keyboard* produced a key press, never *which key*.
- A layout added in **System Settings → Keyboard → Input Sources**.

## Install

1. Download `PerKey-0.1.3.dmg` from the Releases page.
2. Open the DMG and drag **PerKey** into **Applications**.
3. Launch PerKey from Applications.

> **First launch after downloading:** the app is currently ad-hoc signed, so
> Gatekeeper may block it. Right-click the app → **Open** → **Open**, or run
> `xattr -dr com.apple.quarantine /Applications/PerKey.app` once.

PerKey lives in the menu bar (the keyboard icon). There is no Dock icon.

## First run

The setup assistant walks through four steps:

1. **Input Monitoring permission** — enable PerKey in System Settings, then
   confirm **Quit & Reopen** when macOS asks: the permission only applies after
   the restart.
2. **The Mac keyboard** — confirm the layout it types. PerKey proposes the
   input source currently selected in macOS, which is almost always right.
3. **The external keyboard** — press the key that types `?` on it. That single
   press identifies both the device and its layout, and the preview shows the
   result. If it cannot tell, or you want another layout, pick one from the
   list.
4. **Try it** — type on both keyboards. The layout should change by itself and
   you should hear the confirmation sound.

<p align="center">
  <img src="docs/screenshots/perkey-setup.gif" alt="PerKey asking for the ? key and recognising the layout" width="480">
</p>

Each keyboard is saved. When you unplug it and plug it back in, PerKey
recognises it (vendor, product, serial number and name) and remembers its
layout without asking again. A keyboard it has never seen triggers the same
short flow for that keyboard only.

## Settings

Open the menu-bar icon → **Settings…**

- **General** — status, last switch, pause, launch at login, sound on/off with
  volume and a test button.
- **Keyboards** — connected keyboards with a layout picker; rename, ignore or
  remove saved keyboards.
- **Advanced** — configuration file, export/import, log, diagnostics, reset.

The menu-bar menu also has the sound switch, a volume slider and **Hide menu
bar icon**. Hiding it keeps PerKey working; open PerKey from Applications to
bring the icon back.

## Privacy

PerKey reads HID keyboard events through IOKit only to find out which device
sent them. The event values are inspected in memory and discarded immediately.
The app contains no networking code, no analytics and no telemetry. Its
configuration file lists device names, vendor/product IDs and the chosen
layouts — nothing else. The only external link is the optional Buy Me a Coffee
page, opened in your default browser when you choose it.

## How the layout is detected

When the hardware reports a USB HID country code or a model name that matches a
known layout, PerKey uses it as a first proposal. Many mechanical keyboards
report nothing, so the setup assistant also asks for the key that types `?`:
comparing that physical key with every enabled layout tells which ones produce
`?` there, and the matching layout is selected. `?` sits on different keys in
different layouts, which makes it a good discriminator.

Detection is always a *proposal*: the preview shows the result and you can pick
any installed layout from the list before confirming.

## Known limitations

- The first character typed right after a switch may still use the previous
  layout. Press **Shift** before typing if it matters.
- macOS **Secure Input** (password fields, some terminals) hides keyboard
  events from every app, PerKey included.
- Turn off **“Switch input source automatically based on document”** in
  Keyboard settings, or macOS may override PerKey.
- The replacements in some keyboards (e.g. a key that sends a full word) are
  generated by the keyboard firmware and cannot be detected.

## Command line

The app binary doubles as a CLI:

```sh
/Applications/PerKey.app/Contents/MacOS/PerKey list
/Applications/PerKey.app/Contents/MacOS/PerKey current
/Applications/PerKey.app/Contents/MacOS/PerKey switch com.apple.keylayout.US
/Applications/PerKey.app/Contents/MacOS/PerKey doctor
/Applications/PerKey.app/Contents/MacOS/PerKey selftest
```

Run `... PerKey help` for the full list.

## Build from source

Only the Command Line Tools are required (full Xcode is optional):

```sh
git clone https://github.com/Shardana23/PerKey.git
cd PerKey
swift build            # debug
swift run PerKey selftest
./scripts/build-app.sh # universal build/PerKey.app (ad-hoc signed)
./scripts/make-dmg.sh  # build/PerKey-0.1.3.dmg
```

`swift test` runs the XCTest suite when full Xcode is installed.

## Uninstall

Quit PerKey, remove it from Applications, then optionally:

```sh
rm -rf "$HOME/Library/Application Support/PerKey"
```

and remove PerKey from **System Settings → General → Login Items** and from
**Privacy & Security → Input Monitoring**.

## Support

PerKey is free and open source. If it saves you time, you can
[buy me a coffee](https://buymeacoffee.com/shardana23). Thank you!

## Licence

MIT. See [LICENSE](LICENSE).

---

# Italiano

**Un layout di tastiera per ogni tastiera fisica, automaticamente.**

PerKey è una piccola app nella barra dei menu di macOS. Se usi una tastiera
esterna con un layout diverso da quello del Mac, PerKey cambia la sorgente di
input appena inizi a scrivere su quella tastiera, e torna indietro quando
ripassi alla tastiera del Mac.

- Nessun tasto viene salvato, registrato o inviato altrove.
- Nessun accesso alla rete.
- Gratis e open source (MIT).

L'interfaccia segue la lingua di macOS: **inglese di default**, italiano sui
sistemi in italiano. Puoi forzarla per la singola app in Impostazioni di Sistema
→ Generali → Lingua e regione → Applicazioni.

**Sito:** <https://shardana23.github.io/PerKey/>

## Funzioni

- Un layout per ogni tastiera fisica, cambiato automaticamente.
- Configurazione guidata con anteprima stilizzata della tastiera.
- Riconosce il layout di una tastiera con **un solo tasto** (il `?`).
- Suono attivabile/disattivabile con volume regolabile, o silenzio totale.
- Icona della barra dei menu nascondibile; si riapre PerKey da Applicazioni.
- Inglese e italiano, seguendo la lingua di macOS.
- Esporta/importa configurazione. Nessun tasto salvato, nessuna rete, nessuna
  telemetria.

## Per chi è

- Usi un Mac con layout italiano (o un altro) e una tastiera meccanica esterna con layout USA.
- Cambi sorgente di input a mano ogni volta che passi dall'una all'altra.
- Vuoi che ogni tastiera mantenga il suo layout, senza rimappare i tasti.

## Domande frequenti

**PerKey rimappa i tasti?** No. Cambia solo la sorgente di input di macOS; i tasti mantengono il loro significato.
**Funziona insieme a Karabiner-Elements?** Sì: Karabiner rimappa i tasti, PerKey sceglie il layout.
**Registra quello che scrivo?** No. Legge da *quale dispositivo* arriva un tasto e scarta l'evento.
**Perché macOS chiede di chiudere e riaprire dopo il permesso?** macOS applica il Monitoraggio input all'avvio del processo, quindi l'app va riavviata una volta.
**Serve la rete?** Mai. Nessuna analisi, nessuna telemetria, nessun controllo aggiornamenti.

## Requisiti

- macOS 13 Ventura o successivo (Apple Silicon e Intel).
- Il permesso **Monitoraggio input**, che macOS chiede al primo avvio. Serve
  solo a sapere *quale tastiera* ha premuto un tasto, mai *quale tasto*.
- Un layout aggiunto in **Impostazioni di Sistema → Tastiera → Sorgenti di input**.

## Installazione

1. Scarica `PerKey-0.1.3.dmg` dalla pagina Releases.
2. Apri il DMG e trascina **PerKey** in **Applicazioni**.
3. Avvia PerKey da Applicazioni.

> **Primo avvio dopo il download:** l'app è firmata ad-hoc, quindi Gatekeeper
> potrebbe bloccarla. Fai clic destro sull'app → **Apri** → **Apri**, oppure
> esegui una volta `xattr -dr com.apple.quarantine /Applications/PerKey.app`.

PerKey vive nella barra dei menu (l'icona della tastiera). Non ha icona nel Dock.

## Primo avvio

La configurazione guidata è composta da quattro passi:

1. **Permesso Monitoraggio input** — attiva PerKey in Impostazioni di Sistema,
   poi conferma **Esci e riapri** quando macOS lo chiede: il permesso vale solo
   dopo il riavvio.
2. **La tastiera del Mac** — conferma il layout con cui scrive. PerKey propone
   la sorgente di input attiva in macOS, che di solito è quella giusta.
3. **La tastiera esterna** — premi il tasto che scrive `?` su di essa. Quella
   sola pressione riconosce sia il dispositivo sia il layout, e l'anteprima
   mostra il risultato. Se non riesce a capirlo, o vuoi un altro layout,
   sceglilo dall'elenco.
4. **Prova** — scrivi su entrambe le tastiere. Il layout deve cambiare da solo
   e devi sentire il suono di conferma.

Ogni tastiera viene salvata. Se la scolleghi e la ricolleghi, PerKey la
riconosce (produttore, prodotto, numero di serie e nome) e ricorda il suo layout
senza chiedere nulla. Una tastiera mai vista attiva lo stesso breve percorso,
solo per sé.

## Impostazioni

Apri l'icona nella barra dei menu → **Impostazioni…**

- **Generali** — stato, ultimo cambio, pausa, avvio al login, suono
  attivo/disattivo con volume e pulsante di prova.
- **Tastiere** — tastiere collegate con selettore del layout; rinomina, ignora o
  rimuovi le tastiere salvate.
- **Avanzate** — file di configurazione, esporta/importa, log, diagnostica,
  ripristino.

Anche il menu della barra ha l'interruttore del suono, lo slider del volume e
**Nascondi icona dalla barra dei menu**. Nasconderla non ferma PerKey: per
riaverla, apri PerKey da Applicazioni.

## Privacy

PerKey legge gli eventi HID delle tastiere tramite IOKit solo per sapere da
quale dispositivo arrivano. Il contenuto degli eventi viene esaminato in
memoria e scartato subito. L'app non contiene codice di rete, analisi o
telemetria. Il file di configurazione elenca nomi dei dispositivi, ID
produttore/prodotto e i layout scelti: nient'altro. L'unico link esterno è la
pagina facoltativa Buy Me a Coffee, che si apre nel browser solo se la scegli.

## Come viene rilevato il layout

Quando l'hardware dichiara un codice paese USB HID o un nome modello
riconoscibile, PerKey lo usa come prima proposta. Molte tastiere meccaniche non
dichiarano nulla, quindi la configurazione guidata chiede anche il tasto che
scrive `?`: confrontando quel tasto fisico con i layout abilitati si capisce
quali producono `?` lì, e quello corrispondente viene selezionato. Il `?` si
trova su tasti diversi nei diversi layout, quindi distingue bene.

Il rilevamento è sempre una *proposta*: l'anteprima mostra il risultato e puoi
scegliere qualsiasi layout installato dall'elenco prima di confermare.

## Limiti noti

- Il primo carattere scritto subito dopo un cambio può usare ancora il layout
  precedente. Se conta, premi **Shift** prima di scrivere.
- Il **Secure Input** di macOS (campi password, alcuni terminali) nasconde gli
  eventi a tutte le app, PerKey compresa.
- Disattiva **“Cambia automaticamente la sorgente di input in base al
  documento”** nelle impostazioni Tastiera, altrimenti macOS può sovrascrivere
  PerKey.
- Le sostituzioni di alcune tastiere (un tasto che scrive un'intera parola)
  sono generate dal firmware e non sono rilevabili.

## Riga di comando

Il binario dell'app funziona anche da CLI:

```sh
/Applications/PerKey.app/Contents/MacOS/PerKey list
/Applications/PerKey.app/Contents/MacOS/PerKey current
/Applications/PerKey.app/Contents/MacOS/PerKey switch com.apple.keylayout.US
/Applications/PerKey.app/Contents/MacOS/PerKey doctor
/Applications/PerKey.app/Contents/MacOS/PerKey selftest
```

Esegui `... PerKey help` per l'elenco completo.

## Compilare dai sorgenti

Servono solo i Command Line Tools (Xcode completo è facoltativo):

```sh
git clone https://github.com/Shardana23/PerKey.git
cd PerKey
swift build            # debug
swift run PerKey selftest
./scripts/build-app.sh # build/PerKey.app universale (firmata ad-hoc)
./scripts/make-dmg.sh  # build/PerKey-0.1.3.dmg
```

Con Xcode completo, `swift test` esegue la suite XCTest.

## Disinstallazione

Chiudi PerKey, rimuovilo da Applicazioni, poi facoltativamente:

```sh
rm -rf "$HOME/Library/Application Support/PerKey"
```

e togli PerKey da **Impostazioni di Sistema → Generali → Elementi login** e da
**Privacy e sicurezza → Monitoraggio input**.

## Supporto

PerKey è gratuito e open source. Se ti fa risparmiare tempo, puoi
[offrirmi un caffè](https://buymeacoffee.com/shardana23). Grazie!

## Licenza

MIT. Vedi [LICENSE](LICENSE).
