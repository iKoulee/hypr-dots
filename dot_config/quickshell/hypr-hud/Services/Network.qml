pragma Singleton

import QtQuick

import Quickshell
import Quickshell.Io

// Síť a VPN přes ~/.local/bin/hypr-net, který jediný volá nmcli.
//
// Quickshell.Networking se nepoužívá schválně: zná jen ethernet a Wi-Fi, VPN
// profily v něm nejsou vůbec. Dva zdroje stavu pro jednu dlaždici nemají smysl.
//
// `hypr-net watch` vypíše řádek při každé změně v NetworkManageru, takže tu na
// rozdíl od Dnd.qml není žádný polling. Běží jen s otevřeným panelem.
Singleton {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/hypr-net"

    property var ethernet: ({ iface: "", ip: "", gateway: "", connected: false })
    property string connectivity: "unknown"
    property var vpns: []

    // Panel nastavuje podle své viditelnosti (viz HudPanel.qml).
    property bool watching: false

    // Když watch hlásí změnu během čtení, čtení se po doběhnutí zopakuje —
    // restart běžícího procesu by při dávce signálů nikdy nedoběhl.
    property bool stale: false

    Process {
        id: statusProc
        command: [root.script, "status"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(this.text);
                    root.ethernet = j.ethernet;
                    root.connectivity = j.connectivity;
                    root.vpns = j.vpns;
                } catch (e) {
                    // NetworkManager neběží — raději nic než zastaralý stav.
                    root.ethernet = { iface: "", ip: "", gateway: "", connected: false };
                    root.connectivity = "unknown";
                    root.vpns = [];
                }
            }
        }

        onExited: {
            if (root.stale) {
                root.stale = false;
                statusProc.running = true;
            }
        }
    }

    // První řádek přijde hned po spuštění, takže se otevřením panelu i obnoví.
    Process {
        command: [root.script, "watch"]
        running: root.watching
        stdout: SplitParser {
            onRead: root.refresh()
        }
    }

    function refresh() {
        if (statusProc.running)
            stale = true;
        else
            statusProc.running = true;
    }

    // Odpojeně: skript se může ptát na heslo a panel si přitom zavře, výsledek
    // proto hlásí notifikací, ne návratovým kódem.
    function toggle(uuid) {
        Quickshell.execDetached([script, "toggle", uuid]);
    }

    Component.onCompleted: refresh()
}
