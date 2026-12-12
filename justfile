# Source adresář se předává explicitně, ať nezáleží na XDG_DATA_HOME. Snap aplikace
# (třeba VSCode) ho přepisují na svůj sandbox a chezmoi pak hledá source jinde —
# v integrovaném terminálu by recepty padaly na "no such file or directory".
chezmoi := "chezmoi --source=" + justfile_directory()

# RDP (wayrdp). 3389 drží systémový gnome-remote-desktop (GNOME Remote Login přes GDM).
rdp_port := "3390"
rdp_lan := "192.168.88.0/24"
rdp_vpn_if := "wg0"
# Config natvrdo v ~/.config, stejně jako WAYRDP_CONFIG a ConditionPathExists ve wayrdp.service.
rdp_conf := env_var("HOME") / ".config/wayrdp/wayrdp.conf"
# Keymapa virtuální klávesnice — musí sedět na hyprland.lua i Environment= ve wayrdp.service.
rdp_xkb := "XKB_DEFAULT_LAYOUT=us,cz XKB_DEFAULT_OPTIONS=grp:win_space_toggle"
# Ze zdroje, ne z ~/.local/bin: recept musí fungovat i před `just apply` a z worktree.
rdp_guard := justfile_directory() / "dot_local/bin/executable_wayrdp-guard"

default:
    @just --list

# Nasadit dotfiles (první spuštění nebo po změnách)
apply:
    {{ chezmoi }} apply

# Zobrazit co by se změnilo před nasazením
diff:
    {{ chezmoi }} diff

# Aktuální stav nasazených souborů
status:
    {{ chezmoi }} status

# Povolit a spustit systemd user services
enable-services:
    systemctl --user daemon-reload
    systemctl --user enable --now waybar.service hyprpaper.service mako.service keepassxc.service hyprpolkitagent.service playerctld.service hypr-hud.service wayrdp.service

# Zakázat systemd user services
disable-services:
    systemctl --user disable --now waybar.service hyprpaper.service mako.service keepassxc.service hyprpolkitagent.service playerctld.service hypr-hud.service wayrdp.service

# Reload Hyprland konfigurace (bez restartu)
reload:
    hyprctl reload

# Restartovat panel
restart-waybar:
    systemctl --user restart waybar.service

# Znovu načíst waybar (config i CSS) bez restartu služby.
# on-sigusr2 má default "reload", viz waybar(5). Po změně geometrie
# (width, height, margin) použij radši restart-waybar.
reload-waybar:
    pkill -SIGUSR2 waybar

# Log panelu — sem chodí chyby GTK3 CSS ("Theme parsing error") i geometrie
waybar-log:
    journalctl --user -u waybar.service -n 60 --no-pager

# Restartovat notifikační démon (po změně dot_config/mako/config)
restart-mako:
    systemctl --user restart mako.service

# Restartovat tapetu (po změně dot_config/hypr/hyprpaper.conf)
restart-hyprpaper:
    systemctl --user restart hyprpaper.service

# Restartovat KeePassXC (databáze se pak musí znovu odemknout)
restart-keepassxc:
    systemctl --user restart keepassxc.service

# Restartovat control center (po změně QML v dot_config/quickshell/hypr-hud)
restart-hud:
    systemctl --user restart hypr-hud.service

# Otevřít/zavřít control center (test bez klávesové zkratky)
hud:
    ~/.local/bin/hypr-hud toggle

# hyprctl dispatch bere v 0.56 Lua a výraz si obaluje sám — žádné hl.dispatch().
# Vyvolat/schovat quake terminál (test bez klávesové zkratky)
quake:
    hyprctl dispatch "hl.dsp.workspace.toggle_special('quake')"

# Zavřít control center (záchranná brzda, kdyby držel klávesnici)
hud-close:
    ~/.local/bin/hypr-hud close

# Vypsat registrované IPC cíle a funkce (kontrola po změně shell.qml)
hud-ipc:
    ~/.local/bin/hypr-hud show

# Spustit control center na popředí s logy (dvě instance by si přebily IPC cíl)
hud-debug:
    systemctl --user stop hypr-hud.service
    ~/.local/bin/hypr-hud run

# Přepnout na openssh agenta místo gcr (kvůli SSH klíčům z KeePassXC)
enable-keyring-integration:
    # Není to chezmoi, je to stav stroje — proto samostatný recept, ať to jde zopakovat.
    systemctl --user mask --now gcr-ssh-agent.socket gcr-ssh-agent.service
    systemctl --user enable --now ssh-agent.socket
    systemctl --user daemon-reload
    @echo "Hotovo. Odhlásit a přihlásit, pak ověřit: echo \$SSH_AUTH_SOCK"

# Vrátit zpět na gcr-ssh-agent (rollback fáze SSH agenta)
disable-keyring-integration:
    systemctl --user disable --now ssh-agent.socket
    systemctl --user unmask gcr-ssh-agent.socket gcr-ssh-agent.service
    systemctl --user daemon-reload

# Vyzkoušet zobrazení notifikací (low / normal / critical)
test-notify:
    notify-send -u low "Nízká priorita" "Zmizí za 3 sekundy"
    notify-send -u normal "Normální priorita" "Zmizí za 5 sekund"
    notify-send -u critical "Kritická priorita" "Zůstane, dokud ji nezavřeš"

# Otevřít přepínač audio výstupů (test bez klávesové zkratky)
audio:
    ~/.local/bin/hypr-audio-menu output

# Otevřít potvrzovací dialog odhlášení (test tlačítek napájení ve waybaru)
power:
    ~/.local/bin/hypr-power logout

# Screenshot výřezu myší (test bez klávesové zkratky)
screenshot:
    ~/.local/bin/hypr-screenshot region save

# Screenshot výřezu rovnou do anotačního editoru satty
screenshot-edit:
    ~/.local/bin/hypr-screenshot region edit

# Otevřít adresář se screenshoty
screenshots:
    xdg-open "$(xdg-user-dir PICTURES)/Screenshots"

# Restartovat playerctld (bez něj modul "mpris" ve waybaru nevidí metadata)
restart-playerctld:
    systemctl --user restart playerctld.service

# Co waybar modul "mpris" právě vidí (diagnostika metadat)
players:
    @~/.nix-profile/bin/playerctl --list-all || echo "žádný MPRIS přehrávač"
    @~/.nix-profile/bin/playerctl -p playerctld metadata || true

# Vyvolat okno aktivního přehrávače (test pravého kliku ve waybaru)
player-raise:
    ~/.local/bin/hypr-player raise

# callPackage přes registry nixpkgs, stejný jako zbytek profilu; --impure kvůli getFlake.
# Cesta jako řetězec (`/. + "…"`), ne holý path literál — ten by na mezeře v cestě spadl.
# Aktualizace = `nix profile remove wayrdp` + znovu tenhle recept (upgrade --expr neumí).
# Nainstalovat wayrdp (RDP server) z nix/wayrdp.nix — v nixpkgs není
install-wayrdp:
    nix profile add --impure --expr '(builtins.getFlake "nixpkgs").legacyPackages.x86_64-linux.callPackage (/. + "{{ justfile_directory() }}/nix/wayrdp.nix") {}'

# Nastavit RDP heslo a zapsat ~/.config/wayrdp/wayrdp.conf (mimo chezmoi, repo je veřejné)
rdp-setup:
    #!/usr/bin/env bash
    set -euo pipefail
    conf="{{ rdp_conf }}"
    dir="${conf%/*}"
    read -rsp "RDP heslo pro '$USER': " pw; echo
    read -rsp "Znovu: " pw2; echo
    [[ -n "$pw" && "$pw" == "$pw2" ]] || { echo "Hesla jsou prázdná nebo se liší." >&2; exit 1; }
    # Heslo jde stdinem, ne argumentem — v argv by bylo vidět v ps.
    hash=$(printf '%s\n' "$pw" | ~/.nix-profile/bin/wayrdp --hash-password)
    unset pw pw2
    # Na síť jen za zapnutým ufw, jinak loopback. Přepínají to rdp-firewall / rdp-firewall-off.
    if "{{ rdp_guard }}" firewall 2>/dev/null; then
        bind=0.0.0.0
    else
        bind=127.0.0.1
        echo "ufw není zapnutý → bind = 127.0.0.1. Ze sítě to otevře až 'just rdp-firewall'." >&2
    fi
    install -d -m 700 "$dir"
    # mktemp zakládá 0600 a mv práva přenese, takže hash nezůstane čitelný ani
    # po starším configu s volnějšími právy (umask by na existující soubor nesáhl).
    tmp=$(mktemp "$dir/.wayrdp.conf.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    printf '%s\n' \
        "# Generováno 'just rdp-setup'. Nespravuje chezmoi — obsahuje hash hesla." \
        "port = {{ rdp_port }}" \
        "# 0.0.0.0 jen za zapnutým ufw (just rdp-firewall), jinak 127.0.0.1. Hlídá wayrdp-guard." \
        "bind = $bind" \
        "username = $USER" \
        "password_hash = $hash" > "$tmp"
    # Nanečisto proti dočasnému souboru — při chybě zůstane platný config beze změny.
    env {{ rdp_xkb }} WAYRDP_CONFIG="$tmp" ~/.nix-profile/bin/wayrdp --check
    mv -f "$tmp" "$conf"
    trap - EXIT
    systemctl --user restart wayrdp.service
    # `status` vrací 3, když služba neběží; výpis je tu jen pro informaci.
    systemctl --user --no-pager status wayrdp.service | head -3 || true

# Ověřit, že kompozitor i konfigurace stačí na RDP (neotevírá port)
rdp-check:
    env {{ rdp_xkb }} WAYRDP_CONFIG="{{ rdp_conf }}" ~/.nix-profile/bin/wayrdp --check
    "{{ rdp_guard }}" config "{{ rdp_conf }}"

# Restartovat RDP server (odpojí připojeného klienta)
restart-rdp:
    systemctl --user restart wayrdp.service

# Log RDP serveru — přihlášení, odpojení, chyby vyjednávání
rdp-log:
    journalctl --user -u wayrdp.service -n 60 --no-pager

# Povolit RDP port v ufw z LAN a z WireGuardu a pustit wayrdp na síť (stav stroje; chce sudo)
rdp-firewall:
    #!/usr/bin/env bash
    set -euo pipefail
    # ufw se tu schválně nezapíná — může odříznout SSH a jiné služby, to je ruční krok.
    "{{ rdp_guard }}" firewall || { echo "Zapni ufw ručně ('sudo ufw enable', pozor na SSH) a recept zopakuj." >&2; exit 1; }
    sudo ufw allow from {{ rdp_lan }} to any port {{ rdp_port }} proto tcp comment 'wayrdp LAN'
    sudo ufw allow in on {{ rdp_vpn_if }} to any port {{ rdp_port }} proto tcp comment 'wayrdp WireGuard'
    sudo ufw status | grep {{ rdp_port }}
    if [[ -f "{{ rdp_conf }}" ]]; then
        sed -i -E 's/^([[:space:]]*bind[[:space:]]*=).*/\1 0.0.0.0/' "{{ rdp_conf }}"
        systemctl --user restart wayrdp.service
    fi

# Odebrat RDP pravidla z ufw a vrátit wayrdp na loopback (rollback rdp-firewall)
rdp-firewall-off:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -f "{{ rdp_conf }}" ]]; then
        sed -i -E 's/^([[:space:]]*bind[[:space:]]*=).*/\1 127.0.0.1/' "{{ rdp_conf }}"
        systemctl --user restart wayrdp.service
    fi
    sudo ufw delete allow from {{ rdp_lan }} to any port {{ rdp_port }} proto tcp
    sudo ufw delete allow in on {{ rdp_vpn_if }} to any port {{ rdp_port }} proto tcp

# První nasazení na nový stroj: apply + enable
bootstrap: apply enable-services enable-keyring-integration
    @echo "Bootstrap dokončen."
