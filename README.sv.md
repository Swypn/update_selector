# update_selector

Välj vilka upgraderingsbara APT-paket som ska installeras — som en grupp,
med en säkerhetskontroll innan något händer. Gjord för Kali Linux;
fungerar på alla apt-baserade system. [English](README.md)

## Så här använder du den

**1. Uppdatera paketindexet**

```bash
sudo apt update
```

Verktyget läser maskinens *lokala* paketcache (`apt list --upgradable`).
Cachet ändras bara när du kör `apt update`, så utan det här steget kan
listan vara inaktuell — uppdateringar som publicerats efter senaste
uppdateringen saknas då.

**2. Starta verktyget**

```bash
./update_selector.sh          # skrivskyddat: lista + simulera, installerar inget
sudo ./update_selector.sh     # samma, men installerar ditt urval
```

Utan sudo installerar verktyget aldrig något, så det är säkert att titta
först och köra igen med sudo när du har bestämt dig.

**3. Välj vad som ska uppgraderas**

Listan visar 25 rader per sida. Skriv ett urval och tryck Enter:

| Inmatning   | Funktion                                                 |
|-------------|----------------------------------------------------------|
| `3 7 12-15` | rader efter nummer (numren gäller globalt, inte per sida) |
| `all`       | allt som kan uppgraderas                                  |
| `info N`    | detaljer för rad N: storlek, versioner, egen simulering   |
| `n` / `p`   | nästa / föregående sida                                   |
| `q`         | avsluta                                                   |

**4. Bekräfta**

Innan något installeras simuleras hela urvalet i ett svep
(`apt-get -s install --only-upgrade`) och resultatet visas: vad som
uppgraderas, hur mycket som laddas ner och eventuella risker. En ren
simulering installerar direkt; en riskabel ber dig skriva `yes`.

## Säkerhetsmodell

- **Utan root, ingen risk:** utan sudo listar och simulerar verktyget bara.
- **Gruppsimulering:** ditt urval simuleras som en grupp först — du ser
  hela effekten innan något händer.
- **Riskflagga:** en simulering som skulle TA BORT något paket eller röra
  ett kärnpaket (apt, dpkg, libc, dbus, systemd, network-manager, udev,
  bash, …) markeras `MIGHT BREAK` och kräver ett inskrivet `yes`.
- **Logg:** varje körning loggas till `update_selector.log` bredvid skriptet.

## Krav

Debian-baserat system med `apt`/`dpkg`, samt bash.
