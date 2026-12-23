import QtQuick

import qs.Commons
import qs.Services
import qs.Widgets

HudTile {
    id: section

    index: "03"
    label: "Network"
    accent: Style.accent
    attention: !Network.ethernet.connected

    readonly property bool online: Network.connectivity === "full"

    // --- ethernet, jen pro čtení ---
    Item {
        width: parent.width
        height: 26

        Text {
            id: ethIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            text: Style.iconEthernet
            color: Network.ethernet.connected ? Style.accent : Style.danger
            font.family: Style.fontFamily
            font.pixelSize: Style.fontTitle
        }

        Text {
            id: ethAddress
            anchors.left: ethIcon.right
            anchors.verticalCenter: parent.verticalCenter
            text: Network.ethernet.ip.length > 0 ? Network.ethernet.ip : "—"
            color: Network.ethernet.connected ? Style.text : Style.textDim
            font.family: Style.fontFamily
            font.pixelSize: Style.fontTitle
        }

        Text {
            anchors.left: ethAddress.right
            anchors.leftMargin: Style.spacingM
            anchors.right: ethState.left
            anchors.rightMargin: Style.spacingS
            anchors.verticalCenter: parent.verticalCenter
            text: Network.ethernet.iface
                  + (Network.ethernet.gateway.length > 0 ? "  via " + Network.ethernet.gateway : "")
            color: Style.textDim
            font.family: Style.fontFamily
            font.pixelSize: Style.fontLabel
            elide: Text.ElideRight
        }

        Text {
            id: ethState
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            // "unknown" hlásí NM, když je kontrola konektivity vypnutá — to
            // není výpadek, takže se ukáže jen stav linky.
            text: !Network.ethernet.connected ? "OFFLINE"
                : section.online ? "ONLINE"
                : Network.connectivity === "unknown" ? "LINK UP" : "LIMITED"
            color: !Network.ethernet.connected ? Style.danger
                 : section.online ? Style.ok : Style.warn
            font.family: Style.fontFamily
            font.pixelSize: Style.fontLabel
            font.letterSpacing: Style.labelSpacing
        }
    }

    // --- jeden řádek na VPN profil ---
    Repeater {
        model: Network.vpns

        Item {
            id: row
            required property var modelData

            readonly property bool on: modelData.state === "on"
            readonly property bool busy: modelData.state === "connecting"

            width: parent.width
            height: 26

            Text {
                id: vpnIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                text: Style.iconVpn
                color: row.on ? Style.ok : (row.busy ? Style.warn : Style.textDim)
                font.family: Style.fontFamily
                font.pixelSize: Style.fontTitle
            }

            Text {
                id: vpnName
                anchors.left: vpnIcon.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 260)
                text: row.modelData.name
                textFormat: Text.PlainText
                color: row.on ? Style.text : Style.textMuted
                font.family: Style.fontFamily
                font.pixelSize: Style.fontTitle
                elide: Text.ElideRight
            }

            Text {
                anchors.left: vpnName.right
                anchors.leftMargin: Style.spacingM
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.type === "wireguard" ? "WIREGUARD" : "VPN"
                color: Style.textDim
                font.family: Style.fontFamily
                font.pixelSize: Style.fontLabel
            }

            HudButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 74
                height: 26
                hPadding: Style.spacingS
                accent: Style.ok
                active: row.on
                enabled: !row.busy
                label: row.busy ? "…" : (row.on ? "ON" : "OFF")
                onClicked: {
                    Network.toggle(row.modelData.uuid);
                    section.flash();
                }
            }
        }
    }
}
