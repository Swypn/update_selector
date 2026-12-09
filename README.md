# update_selector

Pick which upgradable APT packages to install — as one group, with a
safety check before anything happens. Made for Kali Linux; works on any
apt-based system. [Svenska](README.sv.md)

## How to use it

**1. Refresh the package index**

```bash
sudo apt update
```

The tool reads your machine's *local* package cache (`apt list
--upgradable`). That cache only changes when you run `apt update`, so
without this step the list can be stale — updates published since your
last refresh would be missing.

**2. Start the tool**

```bash
./update_selector.sh          # read-only: list + simulate, installs nothing
sudo ./update_selector.sh     # same, but installs your selection
```

Without sudo the tool never installs, so it is safe to explore first and
rerun with sudo when you have decided.

**3. Select what to upgrade**

The list shows 25 rows per page. Type a selection and press Enter:

| Input       | Action                                              |
|-------------|-----------------------------------------------------|
| `3 7 12-15` | rows by number (numbers are global, not per page)   |
| `all`       | everything upgradable                               |
| `info N`    | details for row N: size, versions, own simulation   |
| `n` / `p`   | next / previous page                                |
| `q`         | quit                                                |

**4. Confirm**

Before anything installs, the whole selection is simulated in one shot
(`apt-get -s install --only-upgrade`) and the result is shown: what gets
upgraded, how much it downloads, and any risks. A clean simulation
installs right away; a risky one asks you to type `yes`.

## Safety model

- **No root, no risk:** without sudo the tool only lists and simulates.
- **Group simulation:** your selection is simulated as one group first —
  you see the full effect before anything happens.
- **Risk flag:** a simulation that would REMOVE any package or touch a
  core package (apt, dpkg, libc, dbus, systemd, network-manager, udev,
  bash, …) is flagged `MIGHT BREAK` and needs a typed `yes`.
- **Log:** every run is logged to `update_selector.log` next to the script.

## Requirements

Debian-family system with `apt`/`dpkg`, and bash.
