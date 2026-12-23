# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A full Hyprland dotfiles setup managed via **chezmoi**. Covers Hyprland (Wayland compositor), Waybar (panel), Wofi (app launcher), systemd user services, and startup scripts. Installed via Nix on a non-NixOS system with an NVIDIA GPU and a 5120×1440 ultrawide monitor. Default color scheme: **Tokyo Night**.

## Deployment

### Prerequisites

```bash
nix-env -iA nixpkgs.chezmoi nixpkgs.just
```

### First install on a new machine

```bash
chezmoi init https://github.com/iKoulee/hypr-dots
just bootstrap        # chezmoi apply + systemctl enable
```

### Common commands

```bash
just diff             # co by se změnilo
just apply            # nasadit změny
just reload           # reload Hyprland (bez restartu)
just restart-waybar   # restart panelu
just --list           # přehled všech příkazů
```

## Repo structure (chezmoi conventions)

| Zdroj | Cíl |
|-------|-----|
| `dot_config/hypr/` | `~/.config/hypr/` |
| `dot_config/waybar/` | `~/.config/waybar/` |
| `dot_config/wofi/` | `~/.config/wofi/` |
| `dot_config/mako/` | `~/.config/mako/` |
| `dot_config/kitty/` | `~/.config/kitty/` (barvy, písmo a pár voleb chování; co v souboru není, je výchozí hodnota) |
| `dot_bash_aliases` | `~/.bash_aliases` (funkce `ssh`, viz sekce Kitty a SSH; načítá ho debianí `~/.bashrc`, který v repu není) |
| `dot_config/systemd/user/` | `~/.config/systemd/user/` |
| `dot_local/bin/executable_*` | `~/.local/bin/` (nasazeno jako spustitelné) |
| `dot_local/share/applications/` | `~/.local/share/applications/` |
| `dot_local/share/wallpapers/` | `~/.local/share/wallpapers/` |
| `dot_local/share/dbus-1/services/` | `~/.local/share/dbus-1/services/` |
| `dot_config/modify_mimeapps.list` | `~/.config/mimeapps.list` (jen vynucené defaulty, zbytek souboru nechává) |
| `nix/` | nenasazuje se — vlastní nix derivace (`wayrdp.nix`), instaluje je `just` |

`CLAUDE.md`, `README.md`, `justfile` a `nix/` jsou v `.chezmoiignore` — chezmoi je nenasazuje.
Tamtéž je i `.config/keepassxc` (obsahuje privátní KeeShare klíč a stav), takže KeePassXC
se konfiguruje ručně v GUI — kroky jsou v `README.md`.

**Smazání souboru ze zdroje ho v `$HOME` nesmaže.** Cílová cesta musí do `.chezmoiremove`.

## Architecture

### Autostart: systemd user services (preferovaná metoda)

Waybar, hyprpaper, mako, keepassxc, hyprpolkitagent, playerctld, hypr-hud a wayrdp jsou spravovány jako **systemd user services**, ne spouštěny přímo z Hyprland configu. Řeší to problém s `PATH` při startu z display manageru a umožňuje `systemctl --user restart waybar` bez zásahu do Hyprlandu.

Startup sekvence v `hl.on("hyprland.start")`:
1. `dbus-update-activation-environment` — exportuje `WAYLAND_DISPLAY`, `XDG_CURRENT_DESKTOP`, `HYPRLAND_INSTANCE_SIGNATURE` do D-Bus (nutné pro XDG portaly a tray)
2. `systemctl --user import-environment` — zpřístupní stejné proměnné všem user services (včetně `SSH_AUTH_SOCK`, viz sekce Keyring a hesla)
3. `systemctl --user start hyprland-session.target` — nastartuje všechny session services

**Do těch dvou seznamů se `LD_LIBRARY_PATH` nepřidává.** Dostala by se tím i k D-Bus
aktivovaným procesům (`snap userd`, `xdg-desktop-portal`) a všechno, co spustí přes
`.desktop` soubor, by ji zdědilo — což láme systémové aplikace, viz sekce LibreOffice.
Jediná služba, která ji potřebuje, je hyprpaper a má ji adresně přes `Environment=`
ve svém unitu.

Unit soubory v `dot_config/systemd/user/`:

- `hyprland-session.target` — seskupuje session services (`Wants=` waybar, hyprpaper, mako, keepassxc, hyprpolkitagent, playerctld, hypr-hud, wayrdp)
- `waybar.service` / `hyprpaper.service` / `mako.service` / `keepassxc.service` / `hyprpolkitagent.service` / `playerctld.service` / `hypr-hud.service` / `wayrdp.service` — `PartOf=hyprland-session.target`, `Restart=on-failure`

Nová service pro autostart: vytvoř `.service` s `WantedBy=hyprland-session.target`, přidej ji
do `Wants=` v targetu **a do seznamů v `enable-services`/`disable-services` v `justfile`** —
jsou tři ručně udržované seznamy a musí sedět všechny. Pokud jde o nixovou GUI aplikaci,
patří do ní i `UnsetEnvironment=LD_LIBRARY_PATH` (viz sekce Keyring a hesla) — a u Qt6/QML
aplikace ještě spuštění přes `host-gl` (viz sekce Control center).

### Hyprland config: Lua API

Aktivní config je `dot_config/hypr/hyprland.lua` (Hyprland Lua API). `hyprland.conf.bak` je starý INI formát ponechaný pro referenci — needitovat.

Klíčové Lua API vzory:
- `hl.config({...})` — nastavení proměnných (obdoba INI sekcí)
- `hl.bind(...)` — klávesové zkratky
- `hl.window_rule({...})` — pravidla pro okna
- `hl.animation({...})` / `hl.curve(...)` — animace
- `hl.on("hyprland.start", fn)` — autostart hook

**Zdroj pravdy pro Lua API je LSP stub, ne wiki.** Hyprland nasazuje do nix profilu
`~/.nix-profile/share/hypr/stubs/hl.meta.lua` — kompletní `HL.API` (všechny funkce),
`HL.*Spec` třídy s validními poli každého pravidla a `hl.dsp.*` namespace. Sleduje
nainstalovanou verzi, zatímco wiki je pro 0.56 místy pozadu a neúplná.

```bash
grep -n "HL.WorkspaceRuleSpec\|HL.WindowRuleSpec\|HL.ConfigOpt" ~/.nix-profile/share/hypr/stubs/hl.meta.lua
```

**Na dispatchery ale stub nestačí.** Je autogenerovaný (`scripts/generateLuaStubs.py`)
a všech ~40 funkcí pod `hl.dsp.*` má jedinou deklaraci `fun(...): HL.Dispatcher` — žádné
parametry, žádný doc komentář. Které klíče tabulka přijímá, je jen ve **validačních
hláškách zakompilovaných v binárce**:

```bash
strings -n 3 ~/.nix-profile/bin/.Hyprland-wrapped | grep -E "^hl\.[a-z]+\.|Expected one of"
```

Naměřený výtah (`direction` je všude `left/right/up/down`):

| dispatcher | přijímané klíče |
|---|---|
| `hl.window.move` | `direction`, `x`+`y`(+`relative`), `workspace`, `into_group`, `out_of_group` |
| `hl.window.swap` | `direction`, `target`/`with`/`other`, `next`, `prev` |
| `hl.window.resize` | nic, `{ x, y, relative?, window? }`, nebo `{ keep_aspect_ratio }` |
| `hl.window.fullscreen` | `action` = `toggle/set/unset`, `mode` = `fullscreen/maximized` |
| `hl.focus` | `direction`, `monitor`, `window`, `urgent_or_last`, `last` |

Pozor, `hl.window.move` **nemá pole `monitor`** — přesun okna na jiný výstup přes něj nejde.

Doplňkově `hyprctl descriptions` — vypíše všechny config options s defaulty, rozsahy
a popisem (stub dává tvar API, `descriptions` konkrétní klíče a hodnoty):

```bash
hyprctl descriptions | jq -r '.[] | "\(.name)  def=\(.default)  \(.description)"'
```

Pro doplňování v editoru nasměruj lua-language-server na adresář `stubs/`.

**Vlastní layout jde napsat v Lua**, plugin není potřeba — `hl.layout.register(jméno, provider)`,
provider má `recalculate(ctx)` a volitelně `layout_msg(ctx, msg)`. `ctx:column(i, n)` vrátí
i-tý z n stejně širokých sloupců, `ctx:row`, `ctx:grid_cell` analogicky; `target:place(box)`
okno umístí a gapy si Hyprland dopočítá sám nad vráceným boxem; bere i čerstvou tabulku
`{ x, y, w, h }`, box z `ctx:*` netřeba. Vlastní layouty `thirds` (sloupce po třetinách)
a `twothirds` (viz níž) jsou v `dot_config/hypr/hyprland.lua`. Dvě pasti:

- **Registrované jméno dostane prefix `lua:`** — `general.layout` musí být `"lua:thirds"`.
  Na neznámé jméno Hyprland tiše spadne na dwindle, bez hlášky v logu; poznáš to jen podle
  geometrie (dwindle dá na třech oknech 50/25/25).
- **Druhá registrace stejného jména hodí chybu a utne vyhodnocení zbytku configu.** Proto je
  volání obalené `pcall`, aby reload prošel. Důsledek: tělo `recalculate` se za běhu už
  nepřepíše — změny se projeví až po restartu Hyprlandu. Iterovat se dá registrací pod
  jiným jménem přes `hyprctl repl` (každá iterace nové jméno) a runtime
  `hl.workspace_rule({ workspace = "name:8", layout = "lua:<jméno>" })` na volném workspace.
  **Kód pro `hyprctl repl` nesmí začínat komentářem** — `--` na začátku argumentu hyprctl
  vezme jako přepínač a vypíše jen nápovědu. Stačí předsadit řádek `local _z = 0`.

**`twothirds`: hlavní pole 2/3 + spirálový buffer.** Jedno okno přes 2/3 šířky, ve zbylé
třetině zlatá spirála — každé další okno dostane polovinu zbytku, směr řezu rotuje
nahoře → vpravo → dole → vlevo, poslední okno bere celý zbytek. Je jen v cyklu `Super+G`,
žádný workspace ho nemá jako výchozí. Ovládá se přes `layout_msg`:

| bind | layoutmsg | co dělá |
|---|---|---|
| `Super+Return` | `promote` | aktivní okno do hlavního pole, dosavadní hlavní na vrchol bufferu, zbytek beze změny; na hlavním okně ho prohodí s vrcholem bufferu |
| `Super+O` | `mirror` | hlavní pole vlevo/vpravo, per workspace (klíč `workspace.id`), spirála se zrcadlí; vyprázdněný workspace začne zase vlevo |

Naměřeno na 6 oknech: hlavní `[22,70] 3378×1348`, buffer `1684×667` nahoře, pak `838×667`
vpravo, `832×329` dole, `409×324` vlevo a zbytek; po `mirror` hlavní `[1720,70]`.

- **Stav musí žít v closure provideru a měnit se jen přes `layout_msg`.** Kvůli `pcall`
  výš běží po `just reload` dál původní provider s původní closure, zatímco bindy jsou
  z nového Lua stavu — tabulka sdílená s bind funkcí by se po prvním reloadu rozpojila.
  Po `layout_msg`, který vrátí `true`, Hyprland přepočítá sám. `false` → dispatcher
  vrátí `lua layout lua:<jméno> rejected layoutmsg`.
- **Pořadí slotů drží provider sám** (`order`), protože `promote` přeskládává okna mimo
  Hyprland. `Super+Tab` a `Super+Shift+šipky` ale mění pořadí `ctx.targets`, takže
  když se proti minulému přepočtu liší **přesně prohozením dvou oken**, prohodí se ta
  samá dvě okna i v `order`. `Super+Shift+šipky` je v Hyprlandu vždycky takové
  prohození, i mezi nesousedními sloty (naměřeno na 4 oknech, vektor zalogovaný
  z `recalculate`); soused se ale volí podle vnitřního vektoru, ne podle geometrie.
  Jiné změny pořadí se ignorují — po `Super+G` dokola přidává nová instance algoritmu
  okna po jednom, a dřívější obecná substituce i mazání chybějících oken tím `promote`
  ztrácely (naměřeno). Z `order` se proto nemažou dlaždicová okna workspace, která
  v `ctx.targets` jen chybí. Plovoucí, přesunutá a zavřená okna se mažou — okno po
  `Super+V` tam a zpátky jde na konec bufferu jako nové, ne zpátky do svého slotu.
- **Klíč okna je `stable_id`, ne `address`.** Adresa se po zavření recykluje — nové
  okno dostalo adresu právě zavřeného a zdědilo jeho slot i stranu hlavního pole.
  `stable_id` je rostoucí čítač.
- **`Super+Tab` jde podle vnitřního pořadí Hyprlandu**, ne podle slotů na obrazovce —
  na začátku je to pořadí otevření, mění ho swap a move. Po `promote` tak „další"
  nemusí být vizuální soused.
- Pod jiným layoutem je `promote`/`mirror` neznámý layoutmsg — dispatcher vrátí chybu
  (`Unknown dwindle layoutmsg: mirror`) a nic se nestane.
- `promote` míří na `hl.get_active_window()`; po `mirror` se pod kurzorem ocitne jiné okno
  a fokus může přeskočit za myší.

**Pozor na `hyprctl dispatch` v 0.56** — bere Lua, ne starou syntaxi (`exec [workspace 9 silent] kitty`
skončí na parse error). Dispatchery jako `hl.dsp.window.close()` nebo `hl.dsp.window.move({…})`
působí na **aktivní okno** a nemají cílový argument, takže při živém fokusu klidně trefí něco
jiného, než čekáš. Tvary argumentů se dají bezpečně zjistit chybovou hláškou — `hl.dsp.focus({ __probe = 1 })`
vypíše `Expected one of: direction, monitor, window, …` a nic neprovede. `hl.dsp.window.close()`
takhle **bezpečné není**, neznámé argumenty ignoruje a okno zavře. Validace se dělá až při
vykonání, ne při konstrukci — `hyprctl repl 'return hl.dsp.window.close({ __probe = 1 })'`
vrátí `HL.Dispatcher` a nezjistíš nic. Bezpečnější než probe je tabulka klíčů vyčtená
ze `strings` v sekci výš.

**Layout není globálně exkluzivní.** `general.layout` je jen default; `hl.workspace_rule`
má pole `layout` a `layout_opts` (viz `HL.WorkspaceRuleSpec` ve stubu), takže jde mít
jiný layout per workspace. Klíče v `layout_opts` jsou bez prefixu (`column_width`, ne
`scrolling:column_width`). Používá se to — workspace 4 je `scrolling`, 5 `master`, zbytek
dědí `lua:thirds`; pravidla jsou v `hyprland.lua` u ostatních workspace rules. Ověřeno
geometrií (`scrolling` dá na třech oknech ~2530 px sloupce a jeden zastrčí na zápornou X,
`master` 2785 + dva stacky 2277×667). `hyprctl workspacerules` pravidla vypíše, ale pole
`layout` **netiskne** — kontroluje se jen geometrií.

Dostupná jména: `dwindle`, `master`, `monocle`, `scrolling` (třídy `Layout::Tiled::C*Algorithm`
v binárce) plus `lua:<jméno>`. `hyprctl layouts` je nepoužije — s Lua configem vrací
`unknown request`.

**Za běhu se layout přepnout dá, přes `hl.workspace_rule` zavolané z bindu.** Dlouho tu
stálo opak, protože se hledalo na špatných místech:

- `hl.layout` má jediný člen (`register`), `hyprctl keyword` i `hyprctl layouts` vrací
  `unknown request`. To platí dál.
- **`hl.dsp.layout("…")` není přepínač layoutu**, ale `layoutmsg` do toho aktivního —
  protějšek volitelného `layout_msg(ctx, msg)` v provideru. Proto je `Super+J`
  (`hl.dsp.layout("togglesplit")`) pod `lua:thirds` tichý no-op: provider `layout_msg` nemá.
  `lua:twothirds` ho má (`promote`, `mirror`, viz výš).
- **Runtime `hl.workspace_rule({ workspace = "name:4", layout = "master" })` přepne
  i existující workspace** a přebije statické pravidlo z configu. Ověřeno geometrií
  přes `hyprctl repl`: ws 2 z `lua:thirds` (2×2531) na `master` (2785 + 2277), ws 4
  z `scrolling` na `master` i přes pravidlo `"4"` v configu.
- **Pravidla se stejným selektorem jsou jedno sloučené pravidlo.** Další
  `hl.workspace_rule` se stejným řetězcem `workspace` ho jen doplní — ostatní pole
  zůstanou (`special:quake` si po přidání `layout` drží `onCreatedEmpty`, v `hyprctl
  workspacerules` je pořád jediný záznam). Nic se tedy nehromadí.
- **`set_enabled(false)` je past.** Vrácený `HL.WorkspaceRule` je handle na celé sloučené
  pravidlo, takže ho vypne i se vším, co do něj přispělo — včetně statického pravidla
  z configu. Naměřeno: runtime `"4"` → master, `"4"` → dwindle, vypnutí druhého handlu →
  `is_enabled()` prvního vrátí `false` a ws 4 spadne až na globální `lua:thirds`, protože
  zmizelo i `scrolling` z configu. U `special:quake` by stejně zmizelo `on_created_empty`.
  Runtime pravidla proto používají selektor `name:N` (jiný řetězec než `N` v configu)
  a nevypínají se.
- **`HL.Workspace.tiled_layout` je líné** — hned po přidání pravidla vrací ještě starý
  layout, nový se objeví až po přepočtu. Ve stejném volání se na něj nedá spolehnout.
  Totéž pole je v `hyprctl workspaces -j` / `activeworkspace -j` jako `tiledLayout`.
- `hyprctl repl` je mimochodem výborný nástroj na zkoumání `hl.*` za běhu.

Používá se to na `Super+G` / `Super+Shift+G` (funkce `cycleLayout` v `hyprland.lua`, cyklus
`lua:thirds` → `lua:twothirds` → `dwindle` → `master` → `scrolling`). Je to první bind v configu, který místo
dispatcheru dostává Lua funkci. **`just reload` runtime pravidla zahodí a existující
workspace přehodnotí** — naměřeno geometrií: ws 2 přepnutý na master se vrátil na
`lua:thirds` (2×2531), ws 4 na `scrolling`. Trvalá změna = editace workspace rules
v `hyprland.lua`, dočasná = `Super+G`.

**Správa oken z klávesnice je v `hyprland.lua` hned za focus bindy.** `Super+Shift+šipky`
přesun, `Super+W` zavření okna, `Super+Tab`/`+Shift` swap next/prev, `Super+Ctrl+šipky` resize, `Super+F`/`+Shift`
fullscreen/maximized, `Super+Shift+P`/`+C` pin/center, `Super+G`/`+Shift` další/předchozí
layout aktivního workspace, `Super+Return`/`Super+O` promote/mirror pod `lua:twothirds`
(viz výš). Naměřené chování:

- **Přesun a swap pod `lua:thirds` fungují bez zásahu do provideru** —
  `Config::Lua::Layouts::CLuaTiledAlgorithm` má `moveTargetInDirection` i `swapTargets`,
  takže stačí přehodit pořadí v `ctx.targets` a `recalculate` doběhne sám. `layout_msg`
  k tomu potřeba není.
- **Resize je pod `lua:thirds` i `lua:twothirds` no-op**, i když `CLuaTiledAlgorithm::resizeTarget` existuje.
  Dispatcher projde (`ok`, nic v logu), ale geometrie
  se nezmění — `recalculate` počítá třetiny od nuly a uloženou velikost ignoruje. Na ws 4
  a 5 (`scrolling`, `master`) resize funguje, ověřeno: 2526 → 2126 px po `x = -400`.
  `relative = true` znamená **delta v pixelech**, ne cílový rozměr.
- `maximized` respektuje gapy i rezervovanou zónu waybaru (`[22,70] 5076×1348`), `fullscreen`
  ne (`[0,0] 5120×1440`).
- `pin` a `center` jsou **jen pro plovoucí okna**; na dlaždicovém jen varují
  (`Window does not qualify to be pinned`, `No floating window found`).

### NVIDIA + Nix startup

`dot_local/bin/executable_start-hyprland-nix` (nasazeno jako `~/.local/bin/start-hyprland-nix`):
- Přidává `~/.local/bin` a `~/.nix-profile/bin` na začátek `PATH` — klíčové při startu z display manageru, bez toho `exec_cmd` volání v Lua configu tiše selžou. `~/.local/bin` musí být **první**, jinak session mine shimy (`keepassxc`, `qs`, `libreoffice`) a chytí je jen terminál, kterému je přidá `~/.profile`
- Nastavuje NVIDIA/Wayland env proměnné (`GBM_BACKEND`, `__GLX_VENDOR_LIBRARY_NAME`, …)
- Spouští `~/.nix-profile/bin/Hyprland`

### Color scheme

Schéma je **Tokyo Night** napříč všemi komponentami (`#1a1b26` pozadí, `#c0caf5` text,
`#7aa2f7` akcent) — mako, satty, control center, waybar i wofi. Catppuccin Mocha, na kterém
waybar s wofi dřív jely, je pryč.

Centrální token soubor ale neexistuje a **technicky sdílet nejde**: každý formát umí něco
jiného. Referenční seznam je `dot_config/quickshell/hypr-hud/Commons/Style.qml`, ostatní ho
opisují:

| soubor | forma tokenu |
|--------|--------------|
| `dot_config/quickshell/hypr-hud/Commons/Style.qml` | `readonly property color` (zdroj pravdy) |
| `dot_config/waybar/style.css`, `dot_config/wofi/style.css` | `@define-color` (GTK3 nemá custom properties) |
| `dot_config/mako/config` | hexy natvrdo |
| `dot_config/satty/config.toml` | `[color-palette]` |
| `dot_config/kitty/kitty.conf` | `color0`–`color17`, `background`, … (ANSI paleta z oficiálního tokyonight) |

Při přidání barvy ji zaveď nejdřív ve `Style.qml` a teprve pak opiš. Satty má navíc
`#ff9e64` (oranžová), která ve `Style.qml` protějšek nemá.

### Tapeta (hyprpaper)

`dot_config/hypr/hyprpaper.conf`, démon jede jako `hyprpaper.service`. Od **0.8.0** (přepis
na hyprtoolkit) je `wallpaper` hyprlang *special category*, ne jednořádkový klíč, a `preload`
zmizel úplně — jak z configu, tak z IPC (`hyprctl hyprpaper preload …` → `error: invalid
hyprpaper request`, viz [gitfudge0/walt#27](https://github.com/gitfudge0/walt/issues/27)).

```
wallpaper {
    monitor = DP-2
    path = ~/.local/share/wallpapers/…jpg   # tilda se expanduje
    fit_mode = cover                        # výchozí; dál timeout, order, recursive
}
```

**Starý formát selže tiše** — config se načte, neznámé klíče se zahodí a jediná stopa je
`Monitor DP-2 has no target: no wp will be created` v `journalctl --user -u hyprpaper`.
Service běží, exit code 0, jen není tapeta. Kontrola je `hyprctl hyprpaper listactive`
(prázdný výstup = nenamapováno). Další klíče mimo blok: `splash`, `splash_offset`,
`splash_opacity`, `ipc`, `source`.

`just restart-hyprpaper` po změně configu.

**hyprpaper stojí na `LD_LIBRARY_PATH`.** Renderuje přes aquamarine/hyprtoolkit, takže
potřebuje systémový GBM/EGL stack z `/usr/lib/x86_64-linux-gnu`. Nixová mesa hledá GBM
backendy v `/run/opengl-driver/lib/gbm`, což je NixOS-only cesta a na tomhle stroji
neexistuje — bez `LD_LIBRARY_PATH` skončí na `MESA-LOADER: failed to open …` a spadne
na `SIGABRT`. Naměřeno:

| env | výsledek |
|-----|----------|
| `LD_LIBRARY_PATH` + `GBM_BACKEND` | OK |
| `LD_LIBRARY_PATH`, bez `GBM_BACKEND` | OK — nese to `LD_LIBRARY_PATH`, ne `GBM_BACKEND` |
| `GBM_BACKEND`, bez `LD_LIBRARY_PATH` | ABRT, `MESA-LOADER: failed to open nvidia-drm` |
| `GBM_BACKENDS_PATH`, bez `LD_LIBRARY_PATH` | ABRT — projde GBM loader, padne na `eglCreateImageKHR` |

Z toho plyne přímý **konflikt s pravidlem v sekci Keyring a hesla**: nixové Qt aplikace
potřebují `UnsetEnvironment=LD_LIBRARY_PATH`, hyprpaper naopak spadne. Rozhoduje se to
per-service — do `hyprpaper.service` ten řádek **nepatří**.

Proměnná se do služby dostává **adresně přes `Environment=` v `hyprpaper.service`**, ne
přes `import-environment` ve start hooku. Ten ji šířil do celé systemd/D-Bus poloviny
session a lámal tím systémové aplikace spouštěné přes portál (viz sekce LibreOffice).
Ověřeno po přepnutí: `systemctl --user unset-environment LD_LIBRARY_PATH` + restart —
hyprpaper naběhl a `hyprctl hyprpaper listactive` vrátil tapetu, zatímco waybar, mako
a playerctld běží bez té proměnné úplně.

`GBM_BACKENDS_PATH` ze `start-hyprland-nix` je pro hyprpaper mrtvá proměnná: chybí v obou seznamech ve
start hooku, takže se do systemd services nedostane, a podle tabulky výše by `LD_LIBRARY_PATH`
stejně nenahradila.

Historická poznámka: smyčka ~37 core dumpů 4. 8. 2026 mezi 17:14 a 17:18 byla stav **před**
commitem `dcbd90b`, který `LD_LIBRARY_PATH` do start hooku doplnil — ne race při startu.
Dnes už tam není a roli přebral `Environment=` v unitu.

### Waybar

`dot_config/waybar/config` je JSON. Moduly: workspaces (vlevo), mpris/clock (střed),
dnd/tray/cpu/memory/network/vpn/language/pulseaudio/hud + napájení (vpravo). Vyžaduje
**JetBrainsMono Nerd Font**.

`just reload-waybar` po změně CSS (posílá SIGUSR2, jehož default je `reload` — viz
`waybar(5)`), `just restart-waybar` po změně geometrie, `just waybar-log` na chyby.

#### Workspaces: ikona kóduje layout

`format-icons` u `hyprland/workspaces` nenese stav, ale **layout workspace**:

| ikona | escape | layout |
|---|---|---|
|  | `\uf0db` (fa-columns) | `lua:thirds` — klíč `default`, tedy ws 1–3 a 6–10 |
|  | `\uf07e` (fa-arrows-h) | `scrolling` — ws 4 |
|  | `\uf00b` (fa-th-list) | `master` — ws 5 |

Všechny tři jsou v BMP, takže se píšou jednoduchým `\uXXXX` bez surrogate páru (na rozdíl
od `network.format-ethernet` níž). Mapování žije **na dvou místech naráz**: workspace
rules v `hyprland.lua` a tenhle blok. Změna layoutu bez změny ikony je tichý rozchod.

**Ikona ukazuje výchozí layout z configu, ne aktuální.** Po přepnutí přes `Super+G`
zůstane původní — klíč je jméno workspace, ne jeho stav, a `hyprland/workspaces` layout
nečte. Přepnutí proto hlásí mako notifikace. Kdyby to mělo být živé, šlo by to jen
vlastním modulem nad `tiledLayout` z `hyprctl workspaces -j`.

**Klíč `active` tady být nesmí.** Pořadí hledání ikony ve waybaru 0.15.0 je
`urgent` → `active` → `special` → **jméno workspace** → `visible` → `empty` → `persistent`
→ `default` (odvozeno z `Workspace::selectIcon` v `.waybar-wrapped`, binárka není
stripnutá; man page `waybar-hyprland-workspaces.5` `urgent` neuvádí vůbec a u `format-icons`
si protiřečí, jestli klíčem je jméno nebo id). Kdyby `active` zůstal, přebil by klíč
podle jména a **aktivní workspace by o značku layoutu přišel**. Aktivní stav proto hlásí
výhradně CSS — `#workspaces button.active` má rámeček v `@accent` a text `@accent-hot`,
což je jednoznačné i bez vlastní ikony.

Klíč se porovnává se **jménem** workspace, ne s id — u nepojmenovaných je jméno shodou
okolností `"1"`, `"2"`, …, takže `"4"` sedí; pojmenovaný workspace by potřeboval klíč
podle jména. `default` pokrývá zbytek, tedy i workspace 6–10 a `special:magic`, které
globální `lua:thirds` opravdu mají.

#### Rozložení klávesnice

`hyprland/language` musí mít `keyboard-name`. Bez něj bere události ze všech klávesnic
a virtuální (`wtype`, wayrdp) při zániku pošle `activelayout>>…,none` — modul pak zůstane
prázdný až do dalšího přepnutí. Jméno je to z `hyprctl devices`, přesná shoda; při výměně
klávesnice nebo přechodu na bezdrátový přijímač se musí změnit, jinak indikátor zamrzne.
Po restartu waybaru s aktivní češtinou ukazuje `US` až do prvního přepnutí: počáteční stav
hledá jméno jako podřetězec a trefí dřív uvedené `…-k10-max-mouse`.

Podobně `network` musí mít `interface` (`en*`), jinak si s připojenou VPN vybere `tun0`
a místo adresy ethernetu ukáže adresu tunelu.

#### Tlačítka napájení

Úplně vpravo, v pořadí `custom/hud`, `custom/logout`, `custom/reboot`, `custom/poweroff`
— eskalace zleva doprava, nejzávažnější akce na kraji panelu. Všechna tři volají
`dot_local/bin/executable_hypr-power` (nasazeno jako `~/.local/bin/hypr-power`).

- `hypr-power [poweroff|reboot|logout] [--force]`
- Bez `--force` se **nejdřív ptá přes wofi**. Tlačítko v panelu je jedno kliknutí, které
  nejde vzít zpět, a sedí hned vedle informačních modulů. `--force` je pro skripty.
- V dialogu je **„Zrušit" první položka** schválně — wofi předvybírá první řádek, takže
  Enter i Esc vedou k odchodu bez akce. Ověřeno screenshotem.
- `poweroff`/`reboot` jdou přes `systemctl`, který je jen systémový (`/usr/bin`), takže
  ho prefix `~/.nix-profile/bin` v `PATH` nepřestíní. Polkit se neptá —
  `busctl … CanPowerOff` i `CanReboot` vrací `yes` pro aktivní lokální session.
- `logout` je `hyprctl dispatch "hl.dsp.exit()"`. V 0.56 to musí být Lua, ne staré `exit`,
  a bez vlastního `hl.dispatch()` — hyprctl si výraz obaluje sám.

Pasti:

- **Skript si předsazuje `~/.nix-profile/bin` do `PATH`, takže ho nejde otestovat
  stubováním přes `PATH`.** Stub se za nix profil nedostane a `logout --force` pak spustí
  opravdový `hl.dsp.exit()` — naměřeno tvrdě 10. 8. 2026: session spadla v 00:42:08
  a GDM ji vrátil v 00:42:34. Testovat se dá jen samotné wofi se stejnými argumenty,
  nebo kopie skriptu s upraveným řádkem `export PATH`.
- **`unset GDK_BACKEND` na začátku je nutný.** Waybar tu proměnnou v prostředí nemá
  (proto pravý klik na audio funguje), ale terminál — a tedy i `just power` — ji zdědit
  může a wofi pak skončí na `Failed to connect to wayland compositor`. Bez dialogu by se
  akce tiše zrušila; bezpečné, ale matoucí. Stejná past je v sekci App launcher.
- **Wofi je layer surface, ne toplevel** — v `hyprctl clients` není, hledá se
  v `hyprctl layers` pod namespace `wofi`.
- **Nixová binárka se v procesech jmenuje `.wofi-wrapped`**, takže `pkill -x wofi`
  netrefí nic a tváří se přitom úspěšně. Platí i pro `.waybar-wrapped`
  a `.Hyprland-wrapped`.
- **Oddělovače v CSS se musí přepsat při každé změně pořadí v `modules-right`.** Poslední
  modul ve skupině v seznamu být nesmí, jinak visí hairline na hraně ostrůvku. Po přesunu
  `custom/hud` doprava přibyl oddělovač `#pulseaudio` a poslední je `#custom-poweroff`.

`just power` otevře potvrzovací dialog odhlášení bez klávesové zkratky. Keybind zatím
žádný není — `Super+M` v `hyprland.lua` volá `hl.dsp.exit()` napřímo, bez potvrzení.

#### Geometrie: centrovaný plovoucí panel

Panel není přes celou šířku. `"width": 2200` shodí gtk-layer-shell kotvy LEFT+RIGHT, takže
se surface vycentruje; `"margin-top": 8` ho odlepí od horní hrany. Naměřeno
`hyprctl layers`: `x=1460 y=8 w=2200 h=40`.

**Exkluzivní zóna vyjde 48, ne 40.** `margin-top` se do protokolové hodnoty nepromítá —
waybar pošle exclusive zone = výška = 40 a Hyprland u `singular_anchor = ANCHOR_TOP` dělá
`usableArea.y += exclusive + marginTop`. Ověřovat přes `hyprctl monitors` (`reserved=[0,48,0,0]`),
ne odhadem.

Rezervovaný pruh je pořád přes celých 5120 px, i když panel měří 2200 — vlevo a vpravo od něj
tedy zbude 48px pruh tapety. To je důsledek `exclusive: true` u úzkého surface, ne chyba.

Na geometrii panelu **nezávisí nic dalšího**. `hypr-hud` se posune sám (`exclusiveZone: 0`
+ `ExclusionMode.Normal`, z y=48 na y=56) a mako taky — viz sekce Notifikace, kde je vyvrácená
dřívější domněnka o vazbě na `outer-margin`.

Obsah zabírá ~1500 px z 2200. Při přetečení layer-shell surface nezvětší, obsah se ořízne
a GTK zaloguje allocation warning — hlídat `just waybar-log`, hlavně když naroste `#tray`.

**Ikony jsou znaky z private use area a už jednou se reálně ztratily.** Editace nástrojem,
který PUA znaky nepřenese, je tiše promění v prázdný řetězec — config zůstane platný,
modul se jen vykreslí bez ikony. Naměřeno 9. 8. 2026, prázdná pole byla v:

| Soubor | Pole |
|--------|------|
| `dot_local/bin/executable_hypr-dnd` | `ICON_ON`, `ICON_OFF` |
| `dot_config/hypr-audio/devices.conf` | prostřední sloupec u všech čtyř řádků |
| `dot_local/bin/executable_hypr-audio-menu` | `fallback_icon` pro `output` i `input` |
| `dot_config/waybar/config` | `pulseaudio.format-muted` |

Obrana je **psát je jako `\uXXXX` escapy, kde to formát dovolí** — v JSON (waybar) a v QML;
escape přežije jakýkoli textový nástroj a dá se grepnout. V bashi a v `devices.conf` escape
nejde, tam musí být literální znak a po editaci se **kontroluje hexdumpem**:

```bash
grep 'ICON_ON=' dot_local/bin/executable_hypr-dnd | od -c
```

Výpis **literálních** PUA znaků napříč soubory. Pozor na interpretaci: u `hypr-dnd`
a `devices.conf` musí něco vypsat, jinak ikony zmizely — u `waybar/config` je naopak
správně prázdný, protože tam jsou escapy (ty ověříš přes `jq`, viz níže):

```bash
python3 -c "
import io,sys
for p in sys.argv[1:]:
    for i,l in enumerate(io.open(p,encoding='utf-8'),1):
        c=['U+%04X'%ord(x) for x in l if 0xE000<=ord(x)<=0xF8FF]
        if c: print(p,i,c)
" dot_local/bin/executable_hypr-dnd dot_config/hypr-audio/devices.conf dot_config/waybar/config
```

Ikony ve waybaru (escapy `jq` rozbalí, takže tenhle výpis ukazuje skutečné kódové body).
Rozsah musí zahrnout i **Plane 15** — `network.format-ethernet` používá `U+F0200`, které
v BMP není a v JSONu se píše surrogate párem `󰈀`:

```bash
jq -r '.. | strings' dot_config/waybar/config \
  | python3 -c "import sys;print(sorted({'U+%04X'%ord(c) for c in sys.stdin.read() if 0xE000<=ord(c)<=0xF8FF or 0xF0000<=ord(c)<=0xFFFFD}))"
```

Že písmo glyf opravdu má, ověř přes fontTools — **Nerd Font není kompletní FontAwesome**.
`U+F6A9` (fa-volume-mute) v něm není, proto je `format-muted` na `U+F026` (fa-volume-off).
`U+F796` (fa-network-wired) taky ne a dlouho se kvůli tomu u sítě kreslilo tofu s hexem;
nahradilo ho `U+F0200` (nf-md-ethernet), ověřené fontTools. Kontrola všech ikon naráz:

```bash
python3 -c "
from fontTools.ttLib import TTFont; import os, json
cm = TTFont(os.path.expanduser('~/.local/share/fonts/JetBrainsMonoNerdFont-Regular.ttf')).getBestCmap()
def walk(o):
    if isinstance(o, str): yield from o
    elif isinstance(o, dict):
        for v in o.values(): yield from walk(v)
    elif isinstance(o, list):
        for v in o: yield from walk(v)
bad = sorted({c for c in walk(json.load(open('dot_config/waybar/config')))
              if (0xE000 <= ord(c) <= 0xF8FF or 0xF0000 <= ord(c) <= 0xFFFFD) and ord(c) not in cm}, key=ord)
print('chybí ve fontu:', ['U+%04X' % ord(c) for c in bad] or 'nic')
"
```

```bash
python3 -c "from fontTools.ttLib import TTFont; print(0xf0f3 in TTFont('$HOME/.local/share/fonts/JetBrainsMonoNerdFont-Regular.ttf').getBestCmap())"
```

#### CSS: GTK3, ne web

Waybar 0.15.0 běží na **GTK3** (gtk+3-3.24.52, gtkmm-3.24.10) — stejně jako wofi 1.5.3,
takže `dot_config/waybar/style.css` a `dot_config/wofi/style.css` sdílejí jeden recept.
Naměřená matice podpory:

| funguje | nefunguje |
|---------|-----------|
| `background-origin`/`background-clip` per vrstvu, hard stopy `transparent 6px, @fill 6px`, zlomkové px, `repeating-linear-gradient` s úhly, ≥13 vrstev, `calc()`, `:not()`, `:nth-child()`, `alpha()`, `@define-color`, `box-shadow`, `text-shadow`, `-gtk-icon-effect`, `letter-spacing`, `transition` na `background-image` | `clip-path`, `filter`, custom properties (`var()`), `text-transform`, dvojpoziční zarážky `transparent 0 6px` (CSS Images L4 → `Missing closing bracket`), čtyřhodnotové `background-position` |

**Seříznuté rohy proto kreslí gradienty, ne polygon.** Každý rám je osm vrstev
`background-image`: dvě poloviny výplně na `padding-box` s řezem N−0,6 plus šestidílný obrys
na `border-box` s řezem N (čtyři 1px proužky hran a dva diagonální pásy). Úhel určuje
počáteční roh (`135deg` = TL, `225deg` = TR, `45deg` = BL, `315deg` = BR) a pro řez
s odvěsnami N leží zarážka na **N/√2**, nezávisle na rozměrech prvku. Kompletní odvození
i tabulka zarážek jsou v komentáři nahoře ve `style.css`.

**Past, na kterou se dá naletět dvakrát:** existuje kratší recept — plná neprůhledná deska
v barvě stroke a výplň o 1 px odsazená `background-clip: padding-box`. Vypadá elegantně
a o čtyři vrstvy kratší, ale funguje **jen u neprůhledné výplně**. U průhledné se pod ní
míchá stroke místo toho, co je za oknem. Naměřeno na obou místech, kde to bylo použito:
panel na alfě 0,88 vyšel `(29,31,44)` s alfou 255 místo `(26,27,38)` s alfou 224 (blur tím
ztratil smysl) a `button.active` s výplní 0,16 nad plným `@accent` vyšel jako plný modrý blok.
Proto je v repu jednotně prstenec, i tam, kde je výplň neprůhledná.

Další věci, které se neodhadují:

- **Procenta v `background-position` počítá GTK z `(plocha − obrázek)`, ne z plochy.**
  Odsazení 9 px od pravého dolního rohu je `calc(100% - 9px)`, ne `calc(100% - 21px)`.
- **`:first-child` a `:last-child` jsou nepoužitelné.** GTK3 pseudotřídy jdou po CSS uzlech,
  ne po viditelnosti, takže skrytý `#mpris` (schová se, když nic nehraje) trvale drží
  `:first-child` v `.modules-center`. Oddělovače se proto vyjmenovávají podle ID; poslední
  ve skupině jsou `#clock` a `#pulseaudio`, které se nikdy neschovávají.
- **`letter-spacing` se nezapočítá do požadované šířky** (aplikuje se až jako Pango atribut),
  takže `#language` bez `min-width` ořízne „US“ na „U…“.
- **Glow z HUD se nepřenáší.** `box-shadow` respektuje `border-radius`, ne gradientový řez,
  takže by kolem seříznutého prvku svítily pravoúhlé rohy. Stav se hlásí barvou obrysu
  a `text-shadow`. Chromatická aberace nejde vůbec — jeden widget je jeden text.
- **GTK3 zahodí jen vadnou deklaraci, ne celý soubor.** Překlep v jednom dlouhém
  `background-image` se projeví neviditelným ostrůvkem, ne pádem. Log kontrolovat vždy.

CSS strom waybaru (potvrzuje ho upstream `style.css` v nix storu, který obsahuje doslova
`.modules-left > widget:first-child > #workspaces`):

```
window#waybar
└ box
  ├ box.modules-left / .modules-center / .modules-right   <- ostrůvky, vykreslují background
      └ widget                                            <- GtkEventBox, sem chodí :hover
          └ #clock / #cpu / #workspaces / #tray / #language / …
              └ button.active / .empty / .urgent          <- jen u #workspaces
```

Syntaxi jde ověřit bez nasazení, i bez běžícího waybaru:

```bash
python3 -c "
import gi; gi.require_version('Gtk','3.0')
from gi.repository import Gtk
for f in ('dot_config/waybar/style.css', 'dot_config/wofi/style.css'):
    e = []; p = Gtk.CssProvider()
    p.connect('parsing-error', lambda pr, s, er: e.append((s.get_start_line()+1, er.message)))
    p.load_from_data(open(f, 'rb').read())
    print(f, 'OK' if not e else e)
"
```

Že se to i **vykreslí** správně, ověří až render — `Gtk.OffscreenWindow` se stejným stromem
uzlů, `win.draw(cr)` do `cairo.ImageSurface(FORMAT_ARGB32)` a odečet pixelů. Právě tak se
našly obě chyby popsané výš; samotné `parsed clean` o nich nevědělo.

### App launcher

`Super+R` → `wofi --show drun` (konfigurováno v `dot_config/wofi/`). Volání jde přes `nixBin`,
protože wofi je jen v Nix profilu. `hyprlauncher` je v profilu taky, ale binding na něj je
v `hyprland.lua` zakomentovaný.

Vzhled sdílí jazyk s panelem — Tokyo Night, seříznuté rohy, šrafy a rohové tiky. Okno má řez
TL+BR jako panel waybaru, vstupní pole a položky TR+BL jako dlaždice; technika i pasti jsou
v sekci Waybar, „CSS: GTK3, ne web“. `#input` je GtkEntry a nese si vlastní téma, takže
`background-color: transparent` a `box-shadow: none` u něj musí být explicitně.

Jména uzlů jsou v `wofi(7)`, sekce WIDGET LAYOUT:
`#window > #outer-box > { #input, #scroll > … > #inner-box > #entry > { #img, #text } }`.

Wofi se z `just`/skriptu nespustí, když má prostředí `GDK_BACKEND=x11` — skončí na
`Failed to connect to wayland compositor`. Pro ruční test `env -u GDK_BACKEND -u DISPLAY wofi --show drun`.

### Quake terminál

Dropdown terminál na `Super+grave` (backtick), nebo `just quake`. Plugin ani démon na to
není potřeba — je to **special workspace `quake`, který si kitty spouští sám** přes pole
`on_created_empty` v `hl.workspace_rule` (`HL.WorkspaceRuleSpec`, viz stub). Vyvolání je
jen `hl.dsp.workspace.toggle_special("quake")`, stejný dispatcher jako u scratchpadu
`magic` na `Super+S`.

Jméno se propisuje na čtyři místa v `dot_config/hypr/hyprland.lua` a do `justfile`:

| kde | co |
|-----|-----|
| `hl.workspace_rule({ workspace = "special:quake", … })` | spuštění kitty při prvním vyvolání |
| `hl.window_rule({ name = "quake-term", match = { class = "^quake-term$" } })` | geometrie |
| `hl.bind(mainMod .. " + grave", …)` | klávesa |
| `quake:` v `justfile` | test bez zkratky |

Geometrie je `size = "3072 648"` na `move = "1024 56"`, tedy na 5120×1440 šedesát procent
šířky a pětačtyřicet výšky, vodorovně vycentrované; `y = 56` je rezervovaná zóna waybaru
(48 px) plus 8 px mezera, stejná hodnota, na jakou se sám usadil hypr-hud. Při změně
monitoru se čísla přepočítávají ručně.

**Procenta v `size`/`move` Lua window rule nebere.** `size = "60% 45%"` se zahodí bez
hlášky v logu — pravidlo se načte, `float` se aplikuje, ale okno dostane výchozí plovoucí
velikost od layoutu. Naměřeno na téhle konfiguraci: `2531×1348` na `[1295,70]` místo
`3072×648` na `[1024,56]`. Je to zároveň jediné pravidlo v repu, které `size` používá —
pixelový tvar odpovídá tomu, co dělá `move-hyprland-run`.

Pasti:

- **`misc.close_special_on_empty` má default `true`**, takže po `exit` v shellu workspace
  zanikne a další `Super+grave` spustí čerstvé kitty. Stav session přežije schování, ne
  ukončení shellu. Pro opak je potřeba tu volbu vypnout.
- **`--class quake-term` se nesmí vypustit.** Bez ní by geometrické pravidlo sedlo na
  každé kitty okno včetně toho ze `Super+Q`. Stejný idiom jako `--app-id` u satty.
- **`dot_config/kitty/kitty.conf` platí pro všechna okna kitty**, takže odlišení
  quake instance musí jít přes CLI flagy, ne přes tenhle soubor.
- **Samotné `slidevert` u special workspace jede zespodu, ne shora.** Směr se přebíjí
  druhým slovem ve stylu (`CVarList args(ANIMSTYLE, 0, 's')`, kontroluje se `args[1]`),
  a jméno argumentu je kontraintuitivní: používá se `specialWorkspaceIn = "slidevert top"`
  a `specialWorkspaceOut = "slidevert bottom"`. Důvod je v
  `src/animation/WorkspaceAnimationController.cpp` — special workspace volá
  `startAnimation` s `left = true` pro IN a `false` pro OUT (`src/output/Monitor.cpp`),
  a ve `vert` větvi znamená `left` u IN start pod obrazovkou, u OUT odjezd nahoru.
  Poslední slovo stylu může být procento (`"slidevert top 50%"`).
- **Animace `specialWorkspaceIn`/`Out` platí i pro scratchpad `magic`.** Bez nich se dědí
  `fade` z `workspaces`; leafy i styl jsou ověřené ve `strings` na `.Hyprland-wrapped`,
  ve stubu nejsou (`hl.animation` je typované jako `fun(...): any`).
- **Směr animace se dá změřit bez oka**: pruh `grim -g "0,1080 5120x60"` pod finální
  pozicí okna, baseline před toggle a pak sled snímků; porovnává se odchylka ve sloupcích
  pod oknem proti sloupcům vedle něj (ty chytí jen `decoration:dim_special`). Naměřeno —
  `slidevert`: pod oknem 16,6 vs vedle 8,0 (okno tudy projede); `slidevert top`: pod oknem
  5,9 vs vedle 18,1 (neprojede). Odjezd stejnou metodou s baseline při otevřeném panelu.
- Ve waybaru se nový workspace neprojeví — `hyprland/workspaces` nemá `show-special`,
  takže `format-icons` se nemění.

Kontrola geometrie po nasazení (očekává se `3072×648` na `[1024, 56]`):

```bash
hyprctl clients -j | jq -r '.[] | select(.class=="quake-term")
    | "\(.at) \(.size) float=\(.floating) ws=\(.workspace.name)"'
```

### Kitty a SSH

Kitty hlásí `TERM=xterm-kitty`, ke kterému vzdálené stroje většinou nemají terminfo
(`unknown terminal type`). Funkce `ssh` v `dot_bash_aliases` proto uvnitř kitty volá
`kitten ssh`, který terminfo při připojení nahraje do `~/.terminfo` na serveru.

- **Holý alias nestačí.** `kitten ssh` mimo okno kitty končí chybou (`meant to run inside
  a kitty window`), proto funkce bez terminálu na stdin/stdout nebo mimo kitty volá
  obyčejné `ssh`. Skripty, git, scp a rsync volají binárku přímo a funkce se jich netýká.
- **Root na serveru terminfo nemá** — po `sudo -i` nebo `su` se hláška může vrátit. Pomůže
  systémový balíček `kitty-terminfo` na serveru, nebo jednorázově `TERM=xterm-256color`.
- `term xterm-256color` v `kitty.conf` se nepoužívá: programy by přišly o schopnosti,
  které terminfo kitty popisuje.

Kontrola configu bez nasazení (musí vypsat `[]`):

```bash
kitty +runpy 'from kitty.config import load_config; b=[]; load_config("dot_config/kitty/kitty.conf", accumulate_bad_lines=b); print(b)'
```

Běžící kitty načte změny přes `Ctrl+Shift+F5`. Test bez okna na ploše jde přes
`kitty --start-as=hidden` s `--listen-on` a `kitten @ get-text`.

### Audio

Stack je **PipeWire/WirePlumber**, ovládá se přes `wpctl`. **`pactl` na stroji není** — nesahat po pulseaudio nástrojích. Výstup `wpctl status` je lokalizovaný podle locale, takže **se neparsuje**; pro strojové čtení stavu použij `pw-dump | jq` (obojí je systémové).

`dot_local/bin/executable_hypr-audio-menu` (nasazeno jako `~/.local/bin/hypr-audio-menu`) — přepínač audio zařízení přes wofi:
- `hypr-audio-menu [output|input]` — `output` (výchozí) přepíná sinky, `input` mikrofony. Rozdíl je jen v `media.class` a metadata klíči, logika je společná.
- Zkratka `Super+Shift+A` je navázaná jen na `output`; bind pro `input` stačí doplnit jedním řádkem v `hyprland.lua`.
- Přezdívky zařízení jsou **data v `dot_config/hypr-audio/devices.conf`**, ne v skriptu. Formát `glob|ikona|název`, glob se porovnává s `node.name`, první match vyhrává. Nenamatchované zařízení spadne na `node.description` + generickou ikonu.
- Skript volá jen `wpctl set-default`. Běžící streamy přesouvat netřeba — WirePlumber má `linking.follow-default-target = true` (ověř přes `wpctl settings`), takže nepinnuté streamy následují změnu samy.
- `notify-send` je volaný podmíněně. Od zavedení mako (viz sekce Notifikace) se notifikace při přepnutí zařízení reálně zobrazí.

Waybar `pulseaudio` modul: levý klik = mute toggle, pravý klik = přepínač, scroll = hlasitost, tooltip = název zařízení. Multimediální klávesy hlasitosti (`XF86AudioRaiseVolume` a spol.) jsou v `hyprland.lua` a jdou přes `wpctl`; klávesy pro přehrávač (`XF86AudioPlay/Next/Prev`) jdou přes `playerctl`, viz sekce Přehrávač (MPRIS).

### Přehrávač (MPRIS)

Waybar modul **`mpris`** v `modules-center`, vlevo od hodin. Ukazuje, co zrovna hraje —
Firefox (YouTube Music v tabu), a bez jakékoli změny configu i případný dedikovaný klient
nebo Spotify. Modul je ve waybaru 0.15.0 z nixu **zkompilovaný** (binárka linkuje
`libplayerctl.so.2`), takže sám o sobě CLI `playerctl` nepotřebuje.

Stack: `nix profile install nixpkgs#playerctl` — přináší CLI `playerctl` (multimediální
klávesy) i démona `playerctld`, který běží jako `playerctld.service`.

| Akce | Co dělá |
|------|---------|
| levý klik | play/pause (vestavěné) |
| pravý klik | vyvolat okno přehrávače — `hypr-player raise` |
| boční tlačítko myši zpět | předchozí skladba (vestavěné, button 8) |
| boční tlačítko myši vpřed | další skladba (vestavěné, button 9) |
| prostřední klik | předchozí skladba (vestavěný default) |
| scroll | nic, u `mpris` se handler nenavěsí |
| `XF86AudioPlay` / `Pause` | play/pause |
| `XF86AudioNext` / `Prev` | další / předchozí |

`just players` vypíše, co modul právě vidí, `just player-raise` otestuje pravý klik bez myši,
`just restart-playerctld` po změně unitu.

Pasti:

- **`"player": "playerctld"` (default) není „sleduj aktivní přehrávač", ale doslova D-Bus proxy
  na jméno `org.mpris.MediaPlayer2.playerctld`.** Man page tvrdí opak, zdroják
  `src/modules/mpris/mpris.cpp` staví `playerctl_player_new_from_name` s instancí `"playerctld"`
  a **žádný fallback nemá** — seznam skutečných přehrávačů slouží jen pro zobrazované jméno,
  metadata i akce kliku jdou přes proxy. **Bez běžícího `playerctld` modul metadata nevidí.**
  Naměřeno: `playerctl -p playerctld status` → `No player could handle this command` před
  spuštěním démona, `Playing` po něm.
- **Nixová D-Bus aktivace playerctld nefunguje.** Aktivační soubor je
  v `~/.nix-profile/share/dbus-1/services/`, ale session `XDG_DATA_DIRS` ten adresář neobsahuje
  (`busctl --user list --activatable | grep playerctld` je prázdné) — **stejná příčina jako
  u `xdg-desktop-portal-hyprland`**. Proto systemd unit, ne spoléhání na aktivaci.
- **Boční tlačítka myši jsou vestavěná a v man page nezdokumentovaná.** Ve zdrojáku je natvrdo
  button 8 = previous, 9 = next. Konfigurovat je netřeba — `on-click-backward` by jen přidalo
  fork `sh -c` navíc.
- **Uživatelský `on-click-*` vestavěnou akci nahradí, nespustí navíc** (`return ALabel::handleToggle(e)`
  je před `builtin_action()`). Proto je přepsaný jen pravý klik, jehož default je „next track".
- **`tooltip-format` nepodporuje Pango markup** — jde přes `set_tooltip_text()`, ne
  `set_tooltip_markup()`. `<big>` jako u `clock` by se vypsalo doslova. `\n` funguje.
  `format` naopak přes `set_markup()` jde, takže `<i>` v `format-paused` funguje.
- **Metadata escapuje waybar sám** (`Glib::Markup::escape_text` včetně vnitřku `{dynamic}`),
  takže `&` nebo `<` v názvu skladby panel nerozbije.
- **Ikony v `player-icons` jsou znaky z private use area.** Při editaci configu přes nástroj,
  který PUA znaky nepřenese, se z nich stanou prázdné řetězce a modul je tiše vykreslí bez
  ikony. Kontrola kódových bodů:
  ```bash
  jq -r '.mpris."player-icons"[]' dot_config/waybar/config | python3 -c "import sys;[print('U+%04X'%ord(c)) for c in sys.stdin.read() if c!='\n']"
  ```
- **`{player}` je jméno bez instance** (`firefox`, ne `firefox.instance_1_214`) — klíče
  v `player-icons` se píšou takhle. `hypr-player` naopak potřebuje **instanci**, protože z ní
  skládá bus name; bere ji z `playerctl --list-all`, ne z proxy (přes proxy vrací
  `{{playerName}}` jen `playerctld`).
- **Firefox metadata závisí na MediaSession API konkrétního webu.** Netflix hlásí
  `xesam:title="Netflix"`, prázdného interpreta a `CanGoNext=false` — není to chyba modulu.
  YouTube Music MediaSession používá. Když by metadata chyběla, ověř `about:config` →
  `dom.media.mediasession.enabled`.
- **Modul se sám schová, když nehraje žádný přehrávač** (`event_box_.set_visible(false)`).
- **`modules-center` centruje celý box**, takže modul posouvá hodiny z geometrického středu.
  Fixuje to `min-length` == `max-length` == 62; bez nich by hodiny poskakovaly při každé změně
  skladby. Pro dynamickou šířku stačí oba řádky smazat.
- **Obal alba se zobrazit nedá** — waybar nemá placeholder pro `mpris:artUrl`.

`dot_local/bin/executable_hypr-player` (nasazeno jako `~/.local/bin/hypr-player`) řeší jen to,
co `playerctl` neumí — subcommand `raise` neexistuje. Pořadí je **napřed Hyprland, teprve pak
MPRIS `Raise`**, a to schválně:

- **MPRIS `Raise` na Firefoxu samo o sobě nefunguje.** Firefox ho implementuje přes
  xdg-activation a Hyprland tu žádost s `misc:focus_on_activate = false` (default) zahodí —
  okno se nepohne. Zapínat tu volbu globálně kvůli jednomu tlačítku by pustilo ke kradení
  fokusu všechny aplikace, proto se místo toho hledá okno podle `DesktopEntry` (u Firefoxu
  `firefox`), s jménem přehrávače jako zálohou.
- **Návratovým kódům se tu nedá věřit ani v jednom směru.** `busctl … Raise` vrátí úspěch,
  i když Hyprland aktivaci zahodí, a `hl.dsp.focus` na neexistující okno skončí s exit 0
  a jen warningem `window not found`. Skript proto **ověřuje výsledek** přes
  `hyprctl activewindow`, ne exit kód. Právě kvůli tomu původní verze vypadala funkčně
  v testu, kde bylo cílové okno náhodou už zaostřené.
- `hyprctl dispatch` bere v 0.56 **Lua** (`hl.dsp.focus({ window = "class:…" })`), ne staré
  `focuswindow class:…`, a **bez vlastního `hl.dispatch()`** — hyprctl si výraz obaluje sám
  a dvojité volání hodí `expected a dispatcher`.

### Notifikace

Démon je **mako** (`nix profile install nixpkgs#mako`), spouštěný jako systemd user service `mako.service` navěšená na `hyprland-session.target` — stejný vzor jako waybar a hyprpaper. Bez něj je `notify-send` no-op (což byl stav před jeho zavedením, viz podmíněné volání v `hypr-audio-menu`).

Config `dot_config/mako/config`, dokumentace `man 5 mako`:
- `anchor=top-center` — na 5120×1440 je výchozí top-right mimo zorné pole
- `outer-margin=40,10,10,10` — **není to výška waybaru**, i když se to tu dlouho tvrdilo. Mako exkluzivní zónu respektuje samo, takže `outer-margin` je gap navíc *pod* rezervovaným pruhem, ne náhrada za něj. Naměřeno při rezervaci 48 px: `outer-margin=0` → `y=48`, `=10` → `y=58`, `=48` → `y=96`. Hodnota je čistě estetická a **při změně geometrie panelu se tady nesahá na nic**. Namespace vrstvy je mimochodem `notifications`, ne `mako` — `hyprctl layers | grep mako` nic nenajde
- `layer=top` — notifikace nejdou přes fullscreen okna; pro opak `layer=overlay`
- criteria podle `urgency`; kritické mají `default-timeout=0`, takže nezmizí samy
- `on-button-left=dismiss` — pozor, s `actions=1` tím jsou akce notifikací nedostupné; pro jejich zpřístupnění změň na `invoke-default-action`

Režim **do-not-disturb** je mako *mode* (`[mode=do-not-disturb] invisible=1`), kritické notifikace přes něj projdou díky druhé criteria sekci.

`dot_local/bin/executable_hypr-dnd` (nasazeno jako `~/.local/bin/hypr-dnd`) — sdílený skript pro waybar i keybind:
- `hypr-dnd status` → jeden řádek JSON pro custom modul `custom/dnd` ve waybaru
- `hypr-dnd toggle` → `makoctl mode -t do-not-disturb` + `pkill -RTMIN+8 waybar`
- Waybar modul má `interval: once` a `signal: 8` — žádný polling, překresluje se jen na signál ze skriptu. **Číslo signálu musí sedět na `WAYBAR_SIGNAL` ve skriptu.**
- Když mako neběží, `status` spadne na „notifikace zapnuté" místo aby selhal.

Keybindy v `hyprland.lua` (`makoctl` volaný absolutní cestou přes `nixBin`, stejný důvod jako u wofi):

| Zkratka | Akce |
|---------|------|
| `Super+N` | zavřít poslední notifikaci |
| `Super+Shift+N` | zavřít všechny |
| `Super+Ctrl+N` | vyvolat poslední z historie |
| `Super+Alt+N` | přepnout do-not-disturb |

`just restart-mako` po změně configu, `just test-notify` pro vizuální kontrolu všech tří úrovní priority.

### Control center (QuickShell)

Popup panel s hlasitostí, přehrávačem, sítí a VPN, DND přepínačem a hodinami. `Super+C` nebo `just hud`.
Stack je **quickshell 0.3.0** (`nix profile install nixpkgs#quickshell`) — QML/Qt6 shell
framework, ne hotová aplikace; celý panel je QML v tomhle repu.

Jméno `hypr-hud` se propisuje na **pět míst zároveň** a musí sedět všude:

| kde | co |
|-----|-----|
| `dot_config/quickshell/hypr-hud/` | adresář configu (chezmoi → `~/.config/quickshell/hypr-hud/`) |
| `qs -c hypr-hud` | výběr configu na příkazové řádce |
| `WlrLayershell.namespace` v `Modules/HudPanel.qml` | jméno vrstvy pro `hyprctl layers` |
| `dot_config/systemd/user/hypr-hud.service` | autostart |
| `dot_local/bin/executable_hypr-hud` | vstupní brána (keybind, justfile, ruka) |

Vstupní bod je `shell.qml`, importy uvnitř configu jdou přes `import qs.Commons` /
`qs.Services` / `qs.Widgets` / `qs.Modules`. **Nikdy `import "root:/…"`** — rozbíjí to
qmlls i singletony. `qmldir` je nutný jen pro singletony (`Commons/`, `Services/`);
u `Widgets/` a `Modules/` by neúplný qmldir naopak typy schoval, protože bez něj se
kapitalizované `.qml` exportují samy.

#### `LD_LIBRARY_PATH`, nixové Qt a NVIDIA — naměřeno

Tohle je **třetí** případ té samé pasti v repu (po keepassxc a hyprpolkitagentu) a jediný,
kde nestačí proměnnou odstranit. Systémové Qt6 je 6.10.2, nixový quickshell chce 6.11.1,
a loader bere `LD_LIBRARY_PATH` dřív než `DT_RUNPATH` nixové binárky:

| env | `qs --version` | okno |
|-----|----------------|------|
| session (`/usr/lib/x86_64-linux-gnu:…`) | `libQt6Core.so.6: version 'Qt_6.11' not found` | — |
| bez `LD_LIBRARY_PATH` | OK | **ne** — `qt.qpa.wayland: EGL not available` → `Failed to create RHI` |
| bez + `__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/10_nvidia.json` | OK | **ne** — EGL pořád nedostupné |
| `LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu/gbm` (žádné Qt) | OK | **ne** — EGL pořád nedostupné |
| bez + `nixGL` 595.84, jádro 595.112.07 | OK | **ne** — verze nesedí, EGL nedostupné |
| bez + NVIDIA knihovny hostitele + systémový ICD, bez `GBM_BACKENDS_PATH` | OK | **ne** — `MESA-LOADER: failed to open …`, EGL nedostupné |
| **bez + `host-gl`** (totéž + `GBM_BACKENDS_PATH`) | **OK** | **OK** |

**`dot_local/bin/executable_host-gl` nahradil `nixGL`** (12/2026). Userspace NVIDIA musí
přesně sedět na verzi jaderného modulu; `nixGL` ji má zapečenou při instalaci, zatímco
driver aktualizuje apt, takže panel po updatu přestal fungovat — služba běžela, IPC
odpovídalo, jen se nevytvořilo okno. `host-gl` v `$XDG_RUNTIME_DIR/host-gl/<verze>/` založí
symlinky **jen na NVIDIA knihovny hostitele** a na ten adresář nastaví `LD_LIBRARY_PATH`
(plus `__EGL_VENDOR_LIBRARY_FILENAMES` na systémový ICD a `GBM_BACKENDS_PATH` na systémové
GBM backendy). **Testuj to vždy přes službu, ne z terminálu** — ten `GBM_BACKENDS_PATH`
dědí ze `start-hyprland-nix`, systemd ne, takže z terminálu projde i rozbitá varianta. Systémové Qt mezi nimi není, takže
se Qt najde přes `DT_RUNPATH`. Stávající `LD_LIBRARY_PATH` si odstraňuje sám.

Proto `hypr-hud.service` má `ExecStart` přes `host-gl` (`UnsetEnvironment=LD_LIBRARY_PATH`
zůstává), a `dot_local/bin/executable_qs` je shim ve stejném duchu jako `executable_keepassxc`.
`qs ipc call` nic nekreslí, tam stačí `unset`.
Na hyprpaper `UnsetEnvironment` pořád **nepatří** (viz sekce Tapeta) — rozhoduje se to per-service.

Když se panel přesto nevykreslí, porovnej `/sys/module/nvidia/version` s verzí
`/usr/lib/x86_64-linux-gnu/libEGL_nvidia.so.0` — po updatu driveru bez restartu se liší
a nepomůže nic než reboot.

#### Pasti

- **`NotificationServer` se v tomhle configu nesmí nikdy instancovat.** Quickshell je
  plnohodnotný notifikační démon: registraci `org.freedesktop.Notifications` sice teď mako
  vyhraje, ale quickshell to jméno **sleduje** a při `just restart-mako` by se ho tiše
  zmocnil a notifikace by přestaly chodit. DND proto jede přes skript, ne přes vlastní server.
  Kontrola:
  ```bash
  busctl --user list | grep org.freedesktop.Notifications   # musí být .mako-wrapped
  ```
  Ověřeno i po `systemctl --user restart mako.service` — jméno zůstalo mako.
- **`PwObjectTracker` je povinný.** Bez něj jsou u `PwNode` neplatné `volume`, `muted`
  i `properties` — hlasitost by byla pořád 0 a přezdívky by tiše spadly na fallback,
  protože `node.name` nejde přečíst. Trackují se **všechny** sinky, ne jen výchozí:
  čipy potřebují `node.name` i u neaktivních zařízení.
- **DND jen přes `~/.local/bin/hypr-dnd`, nikdy přímo `makoctl`.** Skript navíc posílá
  `pkill -RTMIN+8 waybar`; obejít ho znamená rozejít indikátor v panelu.
  Opačný směr (waybar/keybind → HUD) se musí **pollovat** — mako o změně režimu nic
  nevysílá a quickshell 0.3.0 nemá generické D-Bus API. Polling běží jen s otevřeným panelem.
- **`devices.conf` má teď dva konzumenty** — bashový glob v `hypr-audio-menu` a
  glob→`RegExp` v `Services/Audio.qml`. Změna formátu se dotkne obou.
- **`playerctld` běží**, takže `Mpris.players` vrací Firefox **dvakrát** (jednou přes proxy
  `org.mpris.MediaPlayer2.playerctld`). Filtruje se podle `dbusName`.
- **`MprisPlayer.position` není reaktivní** — musí ho šťouchat `FrameAnimation`. Ta má
  podmínku na otevřený panel, jinak by tikala na každý snímek i zavřená.
- **`IpcHandler` funkce bez anotace typů se tiše nezaregistruje.** Kontrola `just hud-ipc` —
  musí vypsat `toggle`, `open`, `close` i `state`.
- **Ikony patří do `Commons/Style.qml` jako `\uXXXX` escapy, ne jako znaky** — QML escapy
  umí, takže tady platí obrana popsaná v sekci Audio (ztracené PUA glyfy). Panel navíc na
  ikonu z `devices.conf` nespoléhá vůbec a na prázdné pole doplní vlastní; ta ochrana tam
  zůstává i po obnovení glyfů, protože `devices.conf` escapy neumí a může se to zopakovat.
- **Shadery nejsou.** `qsb` (`qt6.qtshadertools`) není v runtime closure a
  `Qt5Compat.GraphicalEffects` taky ne, takže žádný `ShaderEffect` s vlastním shaderem.
  `QtQuick.Shapes` (včetně `Shape.CurveRenderer`), `ShaderEffectSource` a `MultiEffect`
  fungují — ověřeno probe oknem. Glow je proto tři tahy `ShapePath` pod sebou a chromatická
  aberace tři `Text` přes sebe.
- **QTBUG-137166:** `Rectangle` s `color: "transparent"`, u kterého se sáhne na `border`,
  zneviditelní všechno pod sebou. Rámečky proto kreslí `Shape`; kde je `Rectangle` nutný,
  má neprůhlednou barvu nebo explicitní `border.width: 0`.
- **`Commons/Style.qml` potřebuje `import QtQuick`**, jinak načtení skončí na
  `color is not a type` — základní typ `color` a `Qt.rgba` přicházejí odtamtud, ne
  z `Quickshell`.
- **`WlrKeyboardFocus.Exclusive` rozbíjí focus grab.** S exkluzivní klávesnicí Hyprland
  přestane grab rušit, takže klik mimo panel ho nezavře — a nikde o tom není ani řádek
  v logu, grab je přitom `active = true`. Naměřeno syntetickým klikem přes `/dev/uinput`
  (`hl.dsp.cursor.move` na pozici + uinput BTN_LEFT; `wtype` umí jen klávesnici,
  `ydotool` na stroji není): `Exclusive` → panel zůstane otevřený, `OnDemand` i `None`
  → zavře se. Používá se **`OnDemand`** — vrstva si umí vzít klávesnici sama, takže
  Escape funguje i kdyby grab nestihl naběhnout. Zajímavost: i s `None` Escape projde,
  protože `CFocusGrab::start()` volá `refocusKeyboard()` a klávesnici grabnutému
  surface přidělí sám.
- **`HyprlandFocusGrab.active` se nesmí nabindovat na viditelnost okna**, i když to
  vypadá jako ta nejpřirozenější věc na světě. Dokumentace: *„It will not change to true
  until the grab begins, which requires at least one visible window."* Ve chvíli, kdy
  `hud.visible` přeskočí na true, surface ještě není namapovaný → grab nezačne, `active`
  zůstane false, a protože se `hud.visible` už nemění, binding se nikdy nepřevyhodnotí.
  Navenek to vypadá, že klik mimo panel prostě nefunguje, a v logu není nic. Do `active`
  navíc píše i kompozitor při zavření grabu, což by binding rozbilo tak jako tak.
  Řešení je imperativní nastavení z `Timer`u (50 ms) po `onVisibleChanged` — `Qt.callLater`
  nestačí, surface se commituje až s prvním snímkem. Diagnostika je
  `onActiveChanged: console.log(...)`, výstup jde do `journalctl --user -u hypr-hud`.
- **Binding loop u výběru přehrávače.** Původní „připnutí" (`pinned` odvozené z `player`
  a zároveň do něj vstupující) Qt zahlásilo jako smyčku. Teď je `player` čistě odvozená
  hodnota.

#### Umístění a vztah k mako

Naměřeno `hyprctl layers` po přechodu waybaru na centrovaný panel: waybar `1460 8 2200 40`,
mako (namespace `notifications`) `2342 88 436 …` top-center, panel `3080 56 560 540` na
overlay vrstvě. Panel je proto posunutý **800 px vpravo od středu** (`Style.hudOffsetX`) —
centrovaný by notifikace překryl, protože overlay je nad mako vrstvou `top`. Zrcadlení
doleva je změna jedné hodnoty na `-800`.

Odsazení pod waybarem **není napsané natvrdo**: `exclusionMode: ExclusionMode.Normal`
s `exclusiveZone: 0` respektuje cizí exkluzivní zóny, takže stačí `margins.top: 8`.
Ověřeno v praxi — když waybar začal plavat a jeho rezervace vzrostla ze 40 na 48, panel se
posunul z `y = 48` na `y = 56` sám a nikde se nic nepřepisovalo. Kdyby `hyprctl layers`
ukázal `y = 8`, znamenalo by to `ExclusionMode.Ignore`.

Blur zařizuje `hl.layer_rule` v `hyprland.lua`. Vrstvy, které si o globální blur řeknou, jsou
teď dvě — `hud-blur` (`^hypr-hud$`) a `waybar-blur` (`^waybar$`), obě s `ignore_alpha = 0.6`.
Práh je pod alfou výplně (HUD 0.88, panel waybaru taky 0.88), takže se rozmazává výplň, ale
ne průhledné okolí seříznutých rohů — a u waybaru ani prázdno vedle 2200px surface.

#### Síť a VPN

`dot_local/bin/executable_hypr-net` (nasazeno jako `~/.local/bin/hypr-net`) je jediné místo,
které volá `nmcli`. Čte ho HUD (`Services/Network.qml`) i waybar modul `custom/vpn`.
`Quickshell.Networking` nestačí, zná jen ethernet a Wi-Fi.

- `status` → JSON s ethernetem, konektivitou a všemi profily typu `vpn` a `wireguard`
- `toggle <uuid>` → připojit/odpojit, výsledek hlásí mako
- `forget <uuid>` → smazat heslo z klíčenky
- `watch`, `waybar` → proud událostí, žádný polling. V HUD běží jen s otevřeným panelem.

**Do repa nepatří žádné jméno, server, UUID ani certifikát VPN** — je veřejné. Postup importu
`.ovpn` je v `README.md`; certifikáty patří do `~/.pki/openvpn/<název>/`.

Heslo ke klíči (`cert-pass-flags` 1 = klíčenka, 2 = ptát se pokaždé) musí dodat skript,
protože tu neběží žádný NM secret agent (`nm-applet`). Ověří ho nejdřív lokálně přes
`openssl pkey` a porovná klíč s certifikátem, teprve pak ho uloží do gnome-keyringu a předá
NM rourou přes `passwd-file` — nikdy v argumentech ani na disku. Jiná tajemství (třeba
jméno a heslo) neumí, připojení skončí chybou z `nmcli`.

Pasti:

- **`nmcli connection import` vybalí certifikáty do
  `~/.local/share/networkmanagement/certificates/`** (naměřeno s pluginem 1.12.5) a nastaví
  `autoconnect=yes` i `never-default=no`, tedy VPN pro veškerý provoz.
- **Prompt není ve wofi s prázdným seznamem vidět** — je to placeholder a ten při fokusu
  zmizí. Výzva je proto jediná položka seznamu a `--exec-search` zařídí, že se vrátí
  napsaný text, ne ta položka.
- **`--cache-file /dev/null` u hesla nevynechávat**, wofi v dmenu režimu odeslaný text ukládá.
- **`LC_ALL=C.UTF-8`, ne `C`**: v holém `C` bash nerozbalí `\uXXXX` nad ASCII a místo ikony
  vypíše escape. K tomu `unset LANGUAGE`, jinak smí gettext překládat dál.
- **`watch` musí `gdbus monitor` zabít sám** (trap), jinak by po každém zavření panelu
  jeden zůstal viset. Kontrola: `pgrep -af 'gdbus monitor'` smí se zavřeným panelem ukázat
  jen ten od waybaru.
- Dialog zavře panel, protože by si s ním wofi konkurovalo o klávesnici.

#### Vzhled

Cyberpunk 2077 formální jazyk, paleta **Tokyo Night** (stejná jako mako a satty, ne
Catppuccin z waybaru). Signaturní žlutá `#fcee0a` se **nepoužívá** — její roli si dělí
`warn = #e0af68` (šrafy, indexy sekcí) a `accentHot = #7dcfff` (glow, rohové tiky).
Rohy jsou seříznuté pod 45°, ne zaoblené; panel má řez TL+BR, dlaždice TR+BL.
Popisky jsou anglicky, datum česky přes locale.

#### Kontrola po změně

```bash
just restart-hud
journalctl --user -u hypr-hud -n 30 --no-pager   # QML chyby chodí sem
just hud-ipc                                     # registrované IPC funkce
just hud-debug                                   # popředí s logy (zastaví službu)
hyprctl layers -j | jq -r '.[].levels | to_entries[] | .value[]
    | select(.namespace=="hypr-hud") | "\(.x) \(.y) \(.w) \(.h)"'
```

#### Další iterace

Wi-Fi, Bluetooth ani baterie v panelu nejsou (sekce Network umí jen ethernet a VPN), protože je stroj nemá (`rfkill list` prázdný,
UPower zná jen `DisplayDevice`). Pro budoucí dlaždici „Performance" je správný backend
**`power-profiles-daemon`** (běží, `CpuDriver: amd_pstate`) přes
`org.freedesktop.UPower.PowerProfiles`, **ne** sahání na cpufreq governory — s
`amd-pstate-epp` jsou stejně jen dva (`performance`, `powersave`) a skutečný knob je EPP.
Protože quickshell 0.3.0 nemá generické D-Bus API, půjde to přes `Process` +
`powerprofilesctl`.

### Screenshoty

Stack je **grim** (snímek) + **slurp** (výběr myší) + **satty** (anotace) + `wl-copy`,
vše z nixu (`nix profile install nixpkgs#grim nixpkgs#slurp nixpkgs#satty`). Portál se
obchází — grim mluví se screencopy protokolem přímo.

`dot_local/bin/executable_hypr-screenshot` (nasazeno jako `~/.local/bin/hypr-screenshot`):

- `hypr-screenshot [region|window|monitor|screen|pick] [save|edit]` — dvě poziční hodnoty,
  stejný idiom jako `hypr-audio-menu`. `save` uloží soubor, zkopíruje do schránky a pošle
  notifikaci; `edit` pošle snímek do satty, kde uložení a kopírování udělá až Enter.
- `hypr-screenshot hint [show|edit|hide]` — nápověda k submapu, volá ji `hl.on("keybinds.submap")`
- `hypr-screenshot last` — cesta k poslednímu snímku
- Cíl je `$(xdg-user-dir PICTURES)/Screenshots`, na tomhle stroji `~/Obrázky/Screenshots`.
  Poslední komponenta je schválně bez diakritiky kvůli globu a cestám v justfile.
- Barvy výběru (slurp) a satty jsou **Tokyo Night**, aby ladily s mako notifikací, která
  po uložení ukáže náhled. Config satty je `dot_config/satty/config.toml`.

| Zkratka | Akce |
|---------|------|
| `Print` | otevře submap `screenshot` |
| `Print` → `R` | výřez myší |
| `Print` → `W` | aktivní okno |
| `Print` → `M` | monitor s fokusem |
| `Print` → `A` | celá plocha (všechny monitory) |
| `Print` → `P` | výběr okna myší ze seznamu |
| `Print` → `E` → `R`/`W`/`M`/`A`/`P` | totéž, ale do satty (Enter uloží a zkopíruje) |
| `Print` → `Esc` nebo `Print` | odchod ze submapu (jiná klávesa ho nezavře, viz pasti) |

`just screenshot` / `just screenshot-edit` pro test bez zkratky, `just screenshots` otevře
adresář.

Pasti:

- **`hl.define_submap(jméno, reset, fn)`** — druhý argument je *jméno submapu, do kterého
  se skočí po vykonání libovolného bindu uvnitř*, ne klávesa. `"reset"` = návrat do default.
  Ověřeno v `src/config/lua/bindings/LuaBindingsToplevel.cpp`, wiki to nemá.
- **`pcall` tu potřeba není**, na rozdíl od `hl.layout.register` — reload zahazuje keybindy
  i celý Lua stav, takže se nic neregistruje dvakrát a tělo submapu se za běhu přepíše.
- **`catchall` s Lua bindy nepoužívat — spustí se navíc, ne až když nic netrefí.**
  V porovnávací smyčce `handleKeybinds` se `found` pro běžný bind nenastaví (nastavuje ho
  až druhá smyčka, která spouští dispatchery), takže strážce `if (found || …)` u catchallu
  je vždy nepravdivý a catchall skončí v `bindsHit` **spolu** s trefeným bindem — a protože
  je registrovaný poslední, doběhne po něm. U snímků to není vidět (reset do default je
  stejně žádoucí), ale přechod `Print` → `E` → `screenshot-edit` tím okamžitě spadl zpátky
  do default a submap přestal reagovat. Zvláštní větev `if (k->handler == "submap") break;`,
  která by tomu zabránila, se na Lua bindy nevztahuje: ty hlásí handler `__lua`
  (`hyprctl binds` je ukazuje jako `dispatcher=__lua`), ne `submap`.
  **Odchod ze submapu proto zařizuje `reset` argument `define_submap`** — po bindu, který
  submap sám nezměnil, se Hyprland vrátí do default. Snímek tak submap zavře, zatímco `E`
  (mění submap) v něm zůstane. Cenou je, že neznámá klávesa submap nezavře; proto nápověda
  visí s timeoutem 0 a připomíná `Esc`.
- **Uvnitř submapu žádné modifikátory** — Hyprland nefiltruje samostatné stisky
  modifikátorů, takže Shift stisknutý před klávesou má nejistý `modmask`. Proto je
  „do editoru" **druhý submap**, ne Shift.
- **`hl.dsp.exec_cmd` posílá stdout i stderr do `/dev/null`** (`Executor.cpp`) — selhaný
  keybind mlčí. Ladit se musí z terminálu, případně dočasně `exec 2> >(logger -t hypr-screenshot)`
  na začátku skriptu a číst `journalctl -t hypr-screenshot -f`.
- **`slurp` bez `</dev/null` může viset** — když stdin není TTY (a z keybindu není), čte
  z něj předdefinované obdélníky.
- **`.visible` v `hyprctl clients` neznamená „na aktuální ploše"** — okna na neaktivních
  workspace hlásí `visible=true`. Filtruje se přes `activeWorkspace.id` z `hyprctl monitors`.
- **Časové razítko má rozlišení na sekundy**, takže dva snímky za sebou by se srazily.
  Skript proto při kolizi přidá `-2`, `-3`… (naměřeno, ne teoretická obava).
- **grim snímá oblast obrazovky, ne okno.** V režimech `window`/`pick` se do snímku dostane
  cokoli, co cílové okno překrývá. `grim -T` (foreign toplevel) by to řešil, ale hyprctl
  potřebný handle nevystavuje.
- **Nativní `hl.notification.create` se kreslí u pravého okraje monitoru** a pozice se
  nekonfiguruje → na 5120×1440 mimo zorné pole. Proto jde nápověda přes mako. Zavírá se
  adresně přes `makoctl dismiss -n <id>` (ID z `notify-send -p`), protože `dismiss` bez `-n`
  by trefil poslední notifikaci — a tou už může být hláška o uloženém snímku.
- **`hl.permission` je no-op**, dokud je `ecosystem:enforce_permissions` vypnuté (default
  `false`), a pravidla se aplikují jen při prvním načtení configu — `just reload` je
  neprojeví. Zakomentované příklady v `hyprland.lua` míří na `/nix/store/[^/]+/…`, ne na
  `/usr/bin`, protože tady jde všechno z nixu.
- **Známé omezení: `xdg-desktop-portal-hyprland` neběží.** Systemd user `XDG_DATA_DIRS`
  neobsahuje `~/.nix-profile/share`, takže systémový portál nenajde `hyprland.portal` a jede
  jen `-gtk`. Screenshot a sdílení obrazovky **z prohlížeče** proto nefungují; `hypr-screenshot`
  portál nepotřebuje. Oprava = propagace `XDG_DATA_DIRS` + nová service do všech tří seznamů,
  samostatná změna.

Kontrola po změně submapu:

```bash
hyprctl binds -j | jq -r '.[] | select(.submap | startswith("screenshot")) | "\(.submap)\t\(.key)\t\(.dispatcher)"'
```

Očekává se 8 bindů v `screenshot` (E R W M A P escape Print) a 7 v `screenshot-edit`.
Za běhu `hyprctl submap` — po `Print` musí vrátit `screenshot`, po `E` pak `screenshot-edit`.

Na rozdíl od hyprpaperu a KeePassXC **satty žádné zvláštní zacházení s `LD_LIBRARY_PATH`
nepotřebuje** — ověřeno, se session hodnotou `/usr/lib/x86_64-linux-gnu` naběhne v pořádku
(GTK4 4.22.4 v nixu i systému, a GTK nemá runtime kontrolu verzí jako Qt).

### Keyring a hesla

Systémová klíčenka je **gnome-keyring** — vlastní `org.freedesktop.secrets` a jede ze
systémového `gnome-keyring-daemon.service`, repo do něj nijak nezasahuje. **KeePassXC** je
jen password manager: `keepassxc.service` na `hyprland-session.target` (stejný vzor jako
waybar/mako), `Super+Shift+K` vyvolá okno (aplikace je single-instance, běží schovaná v trayi).

**KeePassXC jako poskytovatel Secret Service se neosvědčil** (srpen–prosinec 2026), nevracet.
Zbyly po něm dvě věci, na které se nesmí zapomenout:

- **`.chezmoiremove`** maže z `$HOME` starý drop-in `gnome-keyring-daemon.service.d/override.conf`
  a user-level `org.freedesktop.secrets.service`. Samotné smazání ze zdroje by je tam nechalo.
- **V GUI KeePassXC musí být *Secret Service Integration* vypnutá**, jinak se s gnome-keyringem
  přetahuje o totéž jméno. Config není v chezmoi, takže to repo nezařídí.

KeePassXC je z nixu; snap má příliš těsný AppArmor profil (z `/run/user/1000/` vidí jen svůj
`snap.keepassxc/` adresář).

**Past: `LD_LIBRARY_PATH` vs. nix binárky.** `start-hyprland-nix` kvůli NVIDII nastavuje
`LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu` a dědí to všechno, co Hyprland spustí. Nixová
Qt aplikace si pak natáhne systémové Qt a spadne (`requires Qt 5.15.19, found Qt 5.15.18`).
Postižené jsou terminály i keybindy. (Do systemd a D-Bus aktivace už to **neteče** —
`import-environment` tu proměnnou nepřenáší, viz sekce Autostart.) Řeší se to na dvou
místech:

- `keepassxc.service` a `hyprpolkitagent.service` mají v `[Service]` řádek
  `UnsetEnvironment=LD_LIBRARY_PATH`, takže nezávisí na `~/.local/bin`
- `dot_local/bin/executable_keepassxc` je shim, který proměnnou odstraní a předá řízení
  nixové binárce. `~/.local/bin` je v `PATH` **před** `~/.nix-profile/bin`, takže stíní
  i holé `keepassxc` napsané v terminálu. Na shim míří keybind `Super+Shift+K`
  — proto **ne** přes `nixBin`, na rozdíl od wofi a makoctl.

To pořadí v `PATH` platilo dlouho **jen v terminálu** — `~/.profile` ho tam přidá, ale
`start-hyprland-nix` ne, takže PATH Hyprlandu (a tedy i wofi a všeho z keybindů) shim
míjel; ověřitelné v `/proc/<hyprland>/environ`. Proto míří keybindy na shim
absolutní cestou. Dorovnané je to až od doby, kdy `start-hyprland-nix` předsazuje
`~/.local/bin` — absolutní cesty zůstávají, protože nezávisí na tom, jestli je
`~/.local/bin` nasazený.

**Každá další nixová Qt/GTK aplikace bude potřebovat obojí.** A u Qt6 aplikace, která
sama kreslí okno, to nestačí — po odstranění proměnné Qt nenajde EGL a okno se nevykreslí.
Tam je potřeba ještě `host-gl`; naměřená tabulka je v sekci Control center.

**Past má i opačný směr:** systémový `LD_LIBRARY_PATH` neláme jen nixové aplikace, ale
i systémové, které mají privátní knihovny mimo `ld.so.cache` a shánějí je přes `$ORIGIN`.
Viz sekce LibreOffice.

**Třetí past: tray ikona závisí na pořadí startu.** Qt se rozhoduje mezi SNI
a starým X11 systrayem **v okamžiku vytvoření tray ikony**, tedy hned při startu, a zpětně
to nedožene. `org.kde.StatusNotifierWatcher` poskytuje waybar; oba unity ale startují
prakticky současně (naměřeno 16 ms rozdíl) a waybar to jméno registruje až ~400 ms po
startu procesu. Kdo prohraje závod, spadne na X11 systray, který v Hyprlandu nikdo nemá —
ikona pak **není nikde a nic se nezaloguje**, služba přitom běží.
Samotné `After=waybar.service` nestačí (systemd čeká na start procesu, ne na registraci
jména), proto je v unitu navíc

```
ExecStartPre=-/usr/bin/gdbus wait --session --timeout 10 org.kde.StatusNotifierWatcher
```

Prefix `-` je schválně: bez waybaru má keepassxc naběhnout i tak.
Timeout je krátký záměrně — naměřeno 370–395 ms na čtyřech boot cyklech, takže 10 s je
25násobná rezerva.
Kontrola, kdo je reálně v trayi (keepassxc tam musí mít vlastní `:1.N/StatusNotifierItem`,
`busctl --user list | grep keepassxc` dá odpovídající PID):

```bash
busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher \
  org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems
```

Stejný závod hrozí každé další tray aplikaci spouštěné z `hyprland-session.target`.

Druhá past: `hyprpolkitagent` se instaluje do `libexec/`, ne do `bin/`, takže
v `~/.nix-profile/bin/` není — `ExecStart` míří na `%h/.nix-profile/libexec/hyprpolkitagent`.

Kontrolní bod je `busctl --user list | grep org.freedesktop.secrets` — musí ukazovat na
`gnome-keyring-d`.

**Autologin klíčenku neodemkne.** `pam_gnome_keyring` ji odemyká heslem zadaným v GDM,
a při `gdm-autologin` žádné není — gnome-keyring se pak na heslo zeptá při prvním použití.
Totéž platí pro klíčenku s jiným heslem, než je přihlašovací; výchozí je ta zapsaná
v `~/.local/share/keyrings/default`, ne nutně `login`.

SSH agent je **gcr-ssh-agent** (`/run/user/1000/gcr/ssh`): sám nabízí klíče z `~/.ssh`
a passphrase si bere z klíčenky. KeePassXC do něj klíče vkládat neumí. `SSH_AUTH_SOCK` se
nastavuje ve `start-hyprland-nix` a musí být i v obou seznamech ve start hooku
(`dbus-update-activation-environment` i `import-environment`). Na stroji, kde byl kvůli
KeePassXC gcr agent zamaskovaný, ho jednorázově vrátí `just restore-gnome-keyring`.

Browser integrace: `~/.mozilla/native-messaging-hosts/org.keepassxc.keepassxc_browser.json`
míří na `~/.nix-profile/bin/keepassxc-proxy`. **Se snap Firefoxem to nefunguje** — jeho
AppArmor profil povoluje exec v `$HOME` jen pro cesty nezačínající tečkou
(`owner @{HOME}/[^s.]** rwklix`) a pro `/nix/store` nemá pravidlo žádné. Řešení je
Firefox mimo snap.

### LibreOffice

Systémový (debianí) LibreOffice, žádný nix. Přesto potřebuje shim — `LD_LIBRARY_PATH`
ze `start-hyprland-nix` ho **rozbije**, což je přesná inverze pasti ze sekce Keyring
a hesla: tam systémová cesta láme nixové Qt, tady láme systémovou aplikaci.

```
soffice.bin: error while loading shared libraries: libreglo.so: cannot open shared object file
```

Mechanismus (`LD_DEBUG=libs`), protože z hlášky se odhadnout nedá:

1. `soffice.bin` má `RUNPATH=$ORIGIN` a linkuje `libuno_sal.so.3`.
2. `LD_LIBRARY_PATH` má přednost před `DT_RUNPATH`, takže se ta knihovna najde jako
   **symlink** `/usr/lib/x86_64-linux-gnu/libuno_sal.so.3 → ../libreoffice/program/…`.
3. **`$ORIGIN` glibc odvozuje z cesty, kterou loader knihovnu otevřel, ne z realpath.**
   Rozbalí se tedy na `/usr/lib/x86_64-linux-gnu`, ne na `/usr/lib/libreoffice/program`.
4. Privátní `libreglo.so` a `libunoidllo.so` (balíček `uno-libs-private`) jsou jen
   v `program/` a v `ld.so.cache` nejsou (`ldconfig -p | grep reglo` → nic) → not found.

Naměřeno na `ldd /usr/lib/libreoffice/program/soffice.bin`:

| `LD_LIBRARY_PATH` | not found |
|---|---|
| nenastaveno | 0 |
| `/usr/lib/x86_64-linux-gnu` | 2 |
| `/usr/lib/x86_64-linux-gnu/gbm` | 0 |
| `/nonexistent` | 0 |

Rozhoduje tedy **přítomnost `/usr/lib/x86_64-linux-gnu`**, ne to, že je proměnná
nastavená. Zúžit ji ve `start-hyprland-nix` na podadresář `gbm` ale nejde — systémový
`libgbm.so.1` leží přímo v tom adresáři a hyprpaper na něm podle měření v sekci Tapeta
stojí.

Řešení je `dot_local/bin/executable_libreoffice` (`unset LD_LIBRARY_PATH` + `exec`
absolutní cestou na `/usr/lib/libreoffice/program/soffice`), stejný vzor jako
`executable_keepassxc`. Dvě specifika:

- **Shim musí pokrýt i zkratky.** `/usr/bin/lowriter` a spol. nevolají `libreoffice`, ale
  `/usr/lib/libreoffice/program/soffice` absolutní cestou, takže shim na `libreoffice` je
  mine. Jsou proto nasazené jako symlinky na tentýž skript a ten se podle `${0##*/}`
  rozhodne, jestli má dosadit `--writer`/`--calc`/… Zdrojově je to
  `dot_local/bin/symlink_{soffice,lowriter,localc,loimpress,lodraw,lomath}`.
- **`unopkg` pokrytý není** — je to jiná binárka a spouštět ji ručně z terminálu se
  reálně neděje; z běžícího LibreOffice se dědí už čisté prostředí.

Všech šest `libreoffice-*.desktop` má `Exec=libreoffice …` bez cesty, takže spuštění
z wofi jde přes `PATH` — a právě kvůli tomu musí být `~/.local/bin` v `PATH` Hyprlandu
(viz NVIDIA + Nix startup).

**Shim sám ale nestačí na „otevřít systémovým handlerem" z jiné aplikace.** Snap
Thunderbird (a snapy obecně) tu žádost neprovádí sám — předá ji `snap userd`
(`io.snapcraft.Launcher`), respektive `xdg-desktop-portal`. Ty běží na hostiteli jako
D-Bus aktivované procesy pod `user@1000.service`, takže jejich prostředí pochází ze
start hooku v `hyprland.lua`, ne z Hyprlandu — a dokud v něm byl `LD_LIBRARY_PATH`,
spouštěly LibreOffice rozbité. **Proto ta proměnná v `import-environment`
a `dbus-update-activation-environment` být nesmí** (viz sekce Autostart); hyprpaper ji
má adresně přes `Environment=`.

Diagnostika je čtení prostředí konkrétního launcheru, ne odhad — po změně tam musí být
`~/.local/bin` a žádný `LD_LIBRARY_PATH`:

```bash
for p in $(pgrep -f "xdg-desktop-portal$|snap userd"); do
  tr '\0' '\n' < /proc/$p/environ | grep -E "^(PATH|LD_LIBRARY_PATH)="
done
```

Pozor, tyhle procesy si prostředí drží od svého startu, takže se změna projeví až po
odhlášení — nebo po `dbus-update-activation-environment LD_LIBRARY_PATH=` (prázdná
hodnota je neškodná, naměřeno) a jejich zabití; znovu se aktivují samy.

Kontrola bez odhlášení, v simulovaném prostředí wofi:

```bash
env -i HOME="$HOME" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
  LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu:/usr/lib/x86_64-linux-gnu/gbm: \
  PATH="$HOME/.local/bin:$HOME/.nix-profile/bin:/usr/bin:/bin" \
  sh -c 'command -v libreoffice; libreoffice --version'
```

### Vzdálená plocha (RDP)

RDP do **běžící** Hyprland session, obdoba „Desktop Sharing“ v GNOME. Server je
[wayrdp](https://github.com/danilofalcao/wayrdp) (MIT, FreeRDP 3), jede jako `wayrdp.service`
na `hyprland-session.target` a poslouchá na **portu 3390**.

Proč zrovna tohle:

- **Hyprland vestavěné RDP nemá** a `gnome-remote-desktop` tu nepoběží — stojí na privátním
  D-Bus API Mutteru (`org.gnome.Mutter.RemoteDesktop`).
- **Portál cestou není.** `hyprland.portal` nabízí `Screenshot`, `ScreenCast`,
  `GlobalShortcuts` a `InputCapture`, `RemoteDesktop` ne (upstream PR
  hyprwm/xdg-desktop-portal-hyprland#448 je k 12/2026 otevřený). Proto nejde ani KRdp.
- wayrdp mluví s kompozitorem napřímo. Potřebné protokoly 0.56 má, ověřeno `strings`
  na `.Hyprland-wrapped`: `ext_output_image_capture_source_manager_v1`,
  `ext_image_copy_capture_manager_v1`, `zwlr_screencopy_manager_v1`,
  `zwlr_virtual_pointer_manager_v1`, `zwp_virtual_keyboard_manager_v1`.
- Alternativy: wayvnc je VNC (jiný klient než mstsc), Lamco RDP server je pod Business
  Source License.

**Port 3389 drží systémový `gnome-remote-desktop-daemon --system`** — to je GNOME Remote
Login přes GDM, který po přihlášení spustí *GNOME* session, ne Hyprland. Nechává se běžet,
wayrdp proto sedí na 3390. Přenastavení je proměnná `rdp_port` v `justfile` (rdp-setup
i ufw pravidla ji berou odtamtud).

**wayrdp sdílí existující session, přihlásit neumí.** Po odhlášení zanikne target, s ním
(`PartOf=`) i služba a port se zavře. RDP login do Hyprlandu neexistuje. Zamčená obrazovka
naopak nevadí — klient vidí zámek a heslo napíše virtuální klávesnicí. Socket activation
nepodporuje (port si binduje sám přes `listener->Open`). Capture session si otevře při
startu, ale snímky si vyžádá až s aktivním klientem (`if (s->peer_activated)` v hlavní
smyčce `rdp.c`), takže autostart naprázdno nic nestojí.

#### Balíček: `nix/wayrdp.nix`

V nixpkgs není, takže vlastní derivace, instalace `just install-wayrdp`
(`nix profile add --impure --expr` s `callPackage` nad registry nixpkgs). Adresář `nix/`
je v `.chezmoiignore`. Upgrade `--expr` instalace neumí — `nix profile remove wayrdp`
a znovu recept. Derivace řeší tři věci, na které by holý build narazil:

- **Makefile má natvrdo archovské cesty** k protokolům — přepisují se přes `makeFlags`
  (`STAGING`, `WLR`).
- **`LD_LIBRARY_PATH` řeší wrapper (`--unset`), ne shim ani `UnsetEnvironment=`.** Systém
  má `libfreerdp3` 3.32.2 přímo v `/usr/lib/x86_64-linux-gnu`, nix 3.33.1. Naměřeno
  `ldd` se session hodnotou: bez wrapperu se natáhnou systémové `libfreerdp3`,
  `libfreerdp-server3` i `libwinpr3`. Wrapper pokryje terminál i službu najednou.
  Na `PATH` přidává `openssl` — první start jím generuje self-signed certifikát.
- **Patch `ExtSecurity = FALSE`** v `src/rdp.c`. wayrdp chce čisté TLS a hesla ověřuje
  sám, NLA vypíná jen přes `FreeRDP_NlaSecurity`. FreeRDP 3.33 má ale v serverových
  defaultech `ExtSecurity = TRUE` (`libfreerdp/core/settings.c`) a protokol vybírá
  v pořadí RDSTLS → **HYBRID_EX** → HYBRID → TLS (`rdp_server_accept_nego`). Klient,
  který HYBRID_EX nabídne — xfreerdp i mstsc ve výchozím stavu — tak skončí na NLA
  a ta selže na `Could not find user in SAM database` (nixový OpenSSL navíc nemá MD4,
  tedy ani NTLM). Bez patche projde jen klient s `/sec:tls`. Je to chyba upstreamu,
  při bumpu commitu zkontrolovat, jestli ji neopravil (`--replace-fail` build shodí).

#### Konfigurace a přístup

`~/.config/wayrdp/wayrdp.conf` **nespravuje chezmoi** — obsahuje scrypt hash hesla a repo
je veřejné. Generuje ho `just rdp-setup` (heslo dvakrát bez echa, do `wayrdp --hash-password`
jde stdinem, ne argumentem). Username je `$USER`. Config se píše do dočasného souboru
z `mktemp` (0600), ověří se `wayrdp --check` přes `WAYRDP_CONFIG` a teprve pak se přes `mv`
nahradí — při chybě zůstane starý config a práva 0600 platí i tam, kde dřív byla volnější.

**Cesta je natvrdo `~/.config`, ne `$XDG_CONFIG_HOME`.** wayrdp `XDG_CONFIG_HOME` sám
respektuje, ale unit v `ConditionPathExists=` umí jen `%h`, takže s jiným XDG by recept
zapsal jinam, než kam se dívá služba, a ta by se tiše přeskočila. Proto unit nastavuje
`WAYRDP_CONFIG=%h/.config/wayrdp/wayrdp.conf` a justfile má stejnou cestu v `rdp_conf`.

Přístup omezuje **ufw** a **bind mimo loopback je jen za zapnutým ufw** — wayrdp nemá NLA,
lockout ani throttling, takže s vypnutým ufw by `bind = 0.0.0.0` otevřel port celé síti.
Na tomhle stroji byl ufw v době zavedení vypnutý (`ENABLED=no` v `/etc/ufw/ufw.conf`),
takže to není teoretická obava. Hlídá to `dot_local/bin/executable_wayrdp-guard`
(nasazeno jako `~/.local/bin/wayrdp-guard`), který čte jen world-readable
`/etc/ufw/ufw.conf` a `/etc/default/ufw`, takže sudo nepotřebuje:

| kde | co |
|-----|-----|
| `ExecStartPre=` ve `wayrdp.service` | `wayrdp-guard config` — mimo loopback bez ufw služba nenaběhne |
| `just rdp-setup` | zapíše `bind = 0.0.0.0` jen se zapnutým ufw, jinak `127.0.0.1` |
| `just rdp-firewall` | bez zapnutého ufw skončí; jinak přidá pravidla (3390 z `192.168.88.0/24` a na `wg0`) a přepne bind na `0.0.0.0` |
| `just rdp-firewall-off` | rollback — bind zpátky na `127.0.0.1`, pak smaže pravidla |
| `just rdp-check` | `wayrdp --check` + `wayrdp-guard config` |

ufw **samo nezapíná nic** — `sudo ufw enable` může odříznout SSH a jiné služby, je to ruční
krok. Pravidla jsou stav stroje a chtějí sudo.
Do internetu nevystavovat ani tak. Justfile volá guard ze zdroje (`rdp_guard`), ne
z `~/.local/bin`, aby fungoval i před `just apply` a z worktree. Guard hlídá jen stav
při startu — když se ufw vypne za běhu, služba běží dál až do restartu.

Unit má `ConditionPathExists=` na binárku i config, takže bez `install-wayrdp`
a `rdp-setup` se tiše přeskočí a po `just bootstrap` nepadá ve smyčce.

#### Omezení a pasti

- **Kurzor se nepřenáší.** Capture jde s `options = 0` a pointer update wayrdp neposílá.
  Klient kreslí vlastní šipku, která se nemění na textový kurzor apod.
- Jen první `wl_output` v nativním rozlišení (5120×1440), jeden klient naráz, bez schránky,
  klient musí umět RemoteFX.
- **Keymapa virtuální klávesnice je v unitu** (`XKB_DEFAULT_LAYOUT=us,cz`,
  `XKB_DEFAULT_OPTIONS=grp:win_space_toggle`) **a v proměnné `rdp_xkb` v `justfile`**
  (pro `rdp-setup` a `rdp-check`), obojí musí sedět na `kb_layout`/`kb_options`
  v `hyprland.lua`. Bez nich wayrdp hledá `/etc/X11/xorg.conf.d/00-keyboard.conf`, který tu
  není, a spadne na `us`. mstsc posílá Win kombinace (a tedy i `Win+Space`) jen ve
  fullscreenu.
- Kdyby se zapnulo `ecosystem:enforce_permissions`, potřebuje wayrdp `hl.permission`
  pro screencopy (binárka je `/nix/store/…-wayrdp-*/bin/.wayrdp-wrapped`).
- `wayrdp-probe` injektuje skutečný vstup (pohyb myši, Shift; s `--type`/`--binding` i text
  a `Super+W`) — jen s vědomím, co má fokus.

#### Kontrola

```bash
just rdp-check                       # kompozitor + config, neotevírá port
ss -ltnp | grep 3390                 # musí být .wayrdp-wrapped
just rdp-log                         # "login accepted/refused", "connected, serving 5120x1440"
```

Loopback test bez okna na ploše (klient ve Xvfb, testovací config přes `WAYRDP_CONFIG`
s jiným portem a `bind = 127.0.0.1`):

```bash
xvfb-run -a -s "-screen 0 5120x1440x24" \
  xfreerdp /v:127.0.0.1:3399 /u:test /p:… /cert:ignore /size:5120x1440
```

Klient spouštět s `env -u LD_LIBRARY_PATH -u WAYLAND_DISPLAY` — jinak si nixový xfreerdp
natáhne systémové knihovny, resp. se místo do Xvfb pokusí o Wayland.

### Apostrophe (markdown editor)

Systémový (debianí) Apostrophe 3.4-2, výchozí aplikace pro `text/markdown`. Bez shimu
otevře **prázdné bílé okno** — vypadá to jako GL/NVIDIA problém, ale není: stejně to
padá i bez `GDK_GL` a `LD_LIBRARY_PATH`. Ve stderr je

```
TypeError: cannot pickle 'ApostropheTextView' object
  File ".../apostrophe/text_view_markup_handler.py", line 142, in __init__
    Process(target=self.parse, args=(child_conn,), daemon=True).start()
```

**Python 3.14 změnil na Linuxu výchozí `multiprocessing` start method z `fork` na
`forkserver`.** Ten musí `target` picklovat a vázaná metoda s sebou táhne GTK widget.
Inicializace editoru se utne, okno už ale existuje. Ověřeno: s
`multiprocessing.set_start_method('fork')` naběhne a vykreslí se.

Oprava má tři části a **všechny jsou nutné**:

| soubor | proč |
|--------|------|
| `dot_local/bin/executable_apostrophe` | shim — nastaví `fork` a přes `runpy` spustí `/usr/bin/apostrophe` |
| `dot_local/share/dbus-1/services/org.gnome.gitlab.somas.Apostrophe.service.tmpl` | desktop soubor má `DBusActivatable=true` |
| `dot_config/modify_mimeapps.list` | `text/markdown` → `org.gnome.gitlab.somas.Apostrophe.desktop` (předtím ReText) |

**Shim v `PATH` sám nestačí.** Kvůli `DBusActivatable=true` spouští wofi i `xdg-open`
(přes gio) aplikaci D-Bus aktivací a systémový service soubor má `Exec=/usr/bin/apostrophe
--gapplication-service` absolutní cestou. User-level service soubor ho stíní; D-Bus service
soubory neumí `%h`, proto chezmoi template kvůli `homeDir`.

`mimeapps.list` je `modify_` skript, ne spravovaný soubor — zapisují si do něj aplikace
samy (Firefox, Thunderbird, …). Skript dostane aktuální obsah na stdin a jen vynutí klíče
ze slovníku `DEFAULTS` v sekci `[Default Applications]`; je idempotentní. Další výchozí
aplikace se přidávají tam.

Kontrola:

```bash
xdg-mime query default text/markdown        # org.gnome.gitlab.somas.Apostrophe.desktop
gio open CLAUDE.md; ps -eo args | grep 'set_start_method("fork")'   # běží přes shim
```

Pozor, **`pkill -f apostrophe` zabije i shell, ze kterého to spouštíš**, pokud jeho
příkazová řádka obsahuje slovo apostrophe (třeba v cestě). Hledej podle PID.

**Až vyjde opravený balíček, smazat všechny tři soubory** (z `modify_mimeapps.list` stačí
nechat záznam v `DEFAULTS`). Stejná past může potkat i jiné systémové Python aplikace
s `Process(target=self.metoda)` — prázdné okno u Python/GTK aplikace tedy znamená napřed
ji spustit z terminálu a číst traceback, ne ladit GL.

### Input layout

Klávesnice `us,cz`, přepínání `Win+Space` (`kb_options = "grp:win_space_toggle"`).
Na stejné hodnoty je nastavená keymapa virtuální klávesnice v `wayrdp.service` a v `rdp_xkb`
v `justfile` — při změně layoutu se přepisují všechna tři místa.
