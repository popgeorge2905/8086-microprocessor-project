# Microsistem cu Microprocesorul Intel 8086

Proiect de microsistem complet bazat pe microprocesorul **Intel 8086** (mod minim, 5 MHz), dotat cu memorie EPROM și SRAM, interfață serială RS-232, interfață paralelă Centronics, afișaj cu 4 cifre (7 segmente), minitastatură `3 × 3` și 10 LED-uri.

---

## Funcționalitate generală

La pornire (`RESET`), sistemul inițializează stiva, stinge afișajul și LED-urile, apoi configurează interfețele serială (`8251A`) și paralelă (`8255A`). În bucla principală:
1. Scanează minitastatura `3 × 3` cu filtrare software (debounce de ~10 ms).
2. La apăsarea unei taste (`1–9`):
   * afișează cifra pe rangul 0 al afișajului cu 7 segmente (`DS0`);
   * aprinde LED-ul corespunzător (`LED0–LED8`);
   * trimite caracterul ASCII (`'1'–'9'`) pe interfața serială și pe cea paralelă.
3. Monitorizează permanent recepția serială și trimite înapoi în ecou orice caracter primit.

---

## Arhitectura Hardware (Anexele 1–7)

* **Anexa 1 — Unitatea centrală (CPU):** `8086` în mod minim (`MN/MX = +5 V`), generator de tact și reset `8284A` (cuarț 15 MHz → `CLK = 5 MHz`, `PCLK = 2,5 MHz`), demultiplexare adrese cu `3 × 74LS373` (`A0–A19`, `/BHE` pe semnalul `ALE`) și amplificare magistrală de date cu `2 × 74LS245` (`D0–D15`, comandate de `/DEN` și `DT/R`).
* **Anexa 2 — Memorii și decodificare:** decodificare completă pe 20 de biți (`M/IO = 1`, `74LS138` – `U11`).
  * **EPROM 64 KB (`27C2048`):** codul programului și tabela `TAB7`.
  * **SRAM 32 KB (`2 × 62512`):** organizată în banc par (`D0–D7`, selectat cu `A0`) și banc impar (`D8–D15`, selectat cu `/BHE`).
* **Anexa 3 — Decodificator porturi I/O:** decodificare completă pe 16 biți (`M/IO = 0`), exclusiv pe **adrese pare (`A0 = 0`)**, pe două niveluri (`U16` și `U22` – `74LS138`), microcomutatoarele `S1`/`S2` și porți `NOR` (`74LS02`) pentru semnalele `G` ale registrelor `74LS373`.
* **Anexa 4 — Interfețe de comunicație:**
  * **Serială:** `8251A` + oscilator 2,4576 MHz + divizor `74LS4040` (`Q4` → 153,6 kHz, factor `×16` → **9600 bps, 8N2**) + `MAX232` + conector `DB9`.
  * **Paralelă:** `8255A` (Mod 0: `PA` date, `PB0 = /STROBE`, `PC0 = BUSY`) + conector `Centronics`.
* **Anexa 5 — Afișaj 7 segmente (4 ranguri):** afișaje cu anod comun (`DS0–DS3`), comandă statică prin `4 × 74LS373` (`U29–U32`) și rezistoare de limitare de `330 Ω`. Segment aprins cu `0` logic.
* **Anexa 6 — Minitastatură `3 × 3` și 10 LED-uri:**
  * **Tastatură:** coloane comandate cu `0` logic prin `74LS373` (`U33`) și diode Schottky `BAT85`; linii cu pull-up `10 kΩ`, citite prin `74LS244` (`U34`).
  * **LED-uri:** anod comun cu rezistoare de `330 Ω`, comandate prin `74LS373` (`U35` pentru `LED0–7`, `U36` pentru `LED8–9`), aprinse cu `0` logic.
* **Anexa 7 — Alimentare și decuplare:** alimentare `+5 V` (`J3`), condensator de filtraj `100 µF` (`C8`) și 36 condensatoare de decuplare `100 nF` (`CD1–CD36`), câte unul lângă fiecare circuit integrat.

---

## Harta de Memorie (`M/IO = 1`)

| Adrese (Hex) | Dimensiune | Componentă | Utilizare |
| :--- | :--- | :--- | :--- |
| `00000H – 07FFFH` | 32 KB | SRAM (`2 × 62512`) | Variabile (`LED_IMG` la `0400H`), stivă (`SP = 8000H`) |
| `08000H – EFFFFH` | — | Nefolosit | Decodificare completă (fără oglindire) |
| `F0000H – FFFFFH` | 64 KB | EPROM (`27C2048`) | Cod program, tabela `TAB7`, vector `RESET` la `FFFF0H` |

---

## Harta de Porturi I/O (`M/IO = 0`, `A0 = 0`)

| Periferic | Adrese (Hex) | Observații |
| :--- | :--- | :--- |
| **Serială `8251A`** | `0CF0H, 0CF2H` *(S1 poz. 1)* / `0DF0H, 0DF2H` *(S1 poz. 2)* | `+0` Date (`D51`), `+2` Comenzi/Stare (`C51`) |
| **Paralelă `8255A`** | `0D50H – 0D56H` *(S2 poz. 1)* / `0B50H – 0B56H` *(S2 poz. 2)* | `+0` PA, `+2` PB, `+4` PC, `+6` RCC |
| **Afișaj 7 segmente** | `0E00H, 0E02H, 0E04H, 0E06H` | Rangurile `DS0`, `DS1`, `DS2`, `DS3` |
| **Tastatură `3 × 3`** | `0E08H` (scriere), `0E0AH` (citire) | `TAST_COL` (coloane), `TAST_LIN` (linii) |
| **10 LED-uri** | `0E0CH`, `0E0EH` | `LED_L` (`LED0–7`), `LED_H` (`LED8–9`) |

---

## Structura Software (`microsistem_8086.asm`)

Programul este scris în limbaj de asamblare **NASM** (16 biți, `cpu 8086`) și generează o imagine EPROM de exact 64 KB, cu saltul de pornire `jmp 0F000H:start` plasat la adresa `FFFF0H`.

### Subrutine principale
* `INIT_8251` — secvența de reset și configurare `8251A` (9600 bps, 8N2, factor `×16`).
* `INIT_8255` — configurare `8255A` în Mod 0 (`81H`) și `/STROBE = 1`.
* `TR_SER` / `REC_SER` — emisie (așteaptă `TxRDY`) și recepție (așteaptă `RxRDY`, șterge erori `PE/OE/FE`) pe serială.
* `TR_PAR` — emisie pe interfața Centronics (verifică `BUSY`, generează impuls `/STROBE`).
* `SCAN_TAST` (`CITESTE`, `INTARZIERE`) — scanare pe coloane cu filtrare ~10 ms.
* `LED` — actualizează imaginea software `[LED_IMG]` din SRAM și scrie biții inversați pe porturile `LED_L`/`LED_H`.
* `AFIS_HEXA` (`TAB7`) — convertește o cifră hexazecimală (`0–0FH`) în cod 7 segmente (folosind `cs xlatb`) și o afișează pe rangul dorit (`0–3`).

---

## Asamblare

Pentru a genera imaginea binară de 64 KB pentru EPROM, rulați cu **NASM**:

```bash
nasm -f bin microsistem_8086.asm -o eprom.bin
```

> **Notă:** Dacă schimbați poziția microcomutatoarelor `S1` sau `S2`, actualizați constantele `BAZA_51` / `BAZA_55` la începutul fișierului `microsistem_8086.asm` și reasamblați.

---

## Autor

* **Pop George Ioan** — Grupa 2.2 TI