# Source adresář se předává explicitně, ať nezáleží na XDG_DATA_HOME. Snap aplikace
# (třeba VSCode) ho přepisují na svůj sandbox a chezmoi pak hledá source jinde —
# v integrovaném terminálu by recepty padaly na "no such file or directory".
chezmoi := "chezmoi --source=" + justfile_directory()

# RDP (wayrdp). 3389 drží systémový gnome-remote-desktop (GNOME Remote Login přes GDM).
rdp_port := "3390"
rdp_lan := "192.168.88.0/24"
rdp_vpn_if := "wg0"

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
# Aktualizace = `nix profile remove wayrdp` + znovu tenhle recept (upgrade --expr neumí).
# Nainstalovat wayrdp (RDP server) z nix/wayrdp.nix — v nixpkgs není
install-wayrdp:
    nix profile add --impure --expr '(builtins.getFlake "nixpkgs").legacyPackages.x86_64-linux.callPackage {{ justfile_directory() }}/nix/wayrdp.nix {}'

# Nastavit RDP heslo a zapsat ~/.config/wayrdp/wayrdp.conf (mimo chezmoi, repo je veřejné)
rdp-setup:
    #!/usr/bin/env bash
    set -euo pipefail
    dir="${XDG_CONFIG_HOME:-$HOME/.config}/wayrdp"
    read -rsp "RDP heslo pro '$USER': " pw; echo
    read -rsp "Znovu: " pw2; echo
    [[ -n "$pw" && "$pw" == "$pw2" ]] || { echo "Hesla jsou prázdná nebo se liší." >&2; exit 1; }
    # Heslo jde stdinem, ne argumentem — v argv by bylo vidět v ps.
    hash=$(printf '%s\n' "$pw" | ~/.nix-profile/bin/wayrdp --hash-password)
    unset pw pw2
    install -d -m 700 "$dir"
    umask 077
    printf '%s\n' \
        "# Generováno 'just rdp-setup'. Nespravuje chezmoi — obsahuje hash hesla." \
        "port = {{ rdp_port }}" \
        "# Přístup omezuje ufw (just rdp-firewall), ne bind." \
        "bind = 0.0.0.0" \
        "username = $USER" \
        "password_hash = $hash" > "$dir/wayrdp.conf"
    XKB_DEFAULT_LAYOUT=us,cz XKB_DEFAULT_OPTIONS=grp:win_space_toggle ~/.nix-profile/bin/wayrdp --check
    systemctl --user restart wayrdp.service
    systemctl --user --no-pager status wayrdp.service | head -3

# Ověřit, že kompozitor i konfigurace stačí na RDP (neotevírá port)
rdp-check:
    XKB_DEFAULT_LAYOUT=us,cz XKB_DEFAULT_OPTIONS=grp:win_space_toggle ~/.nix-profile/bin/wayrdp --check

# Restartovat RDP server (odpojí připojeného klienta)
restart-rdp:
    systemctl --user restart wayrdp.service

# Log RDP serveru — přihlášení, odpojení, chyby vyjednávání
rdp-log:
    journalctl --user -u wayrdp.service -n 60 --no-pager

# Povolit RDP port v ufw z LAN a z WireGuardu (stav stroje, ne chezmoi; chce sudo)
rdp-firewall:
    sudo ufw allow from {{ rdp_lan }} to any port {{ rdp_port }} proto tcp comment 'wayrdp LAN'
    sudo ufw allow in on {{ rdp_vpn_if }} to any port {{ rdp_port }} proto tcp comment 'wayrdp WireGuard'
    sudo ufw status | grep {{ rdp_port }}

# Odebrat RDP pravidla z ufw (rollback rdp-firewall)
rdp-firewall-off:
    sudo ufw delete allow from {{ rdp_lan }} to any port {{ rdp_port }} proto tcp
    sudo ufw delete allow in on {{ rdp_vpn_if }} to any port {{ rdp_port }} proto tcp

# První nasazení na nový stroj: apply + enable
bootstrap: apply enable-services enable-keyring-integration
    @echo "Bootstrap dokončen."
