import QtQuick

Item {
    id: root
    required property var chrome
    required property var wifi
    required property var network
    signal backRequested()

    readonly property color glassLow: chrome.theme.alpha(
        chrome.mix(chrome.theme.surfaceHigh, chrome.theme.background, 0.64),
        0.42
    )
    readonly property color glassRaised: chrome.theme.alpha(
        chrome.mix(chrome.theme.surfaceHigh, chrome.theme.background, 0.48),
        0.54
    )
    readonly property color glassInteractive: chrome.theme.alpha(
        chrome.mix(chrome.theme.surfaceHigh, chrome.theme.background, 0.56),
        0.47
    )
    readonly property color glassStroke: chrome.theme.alpha(chrome.theme.foreground, 0.055)
    readonly property color glassHighlight: chrome.theme.alpha(chrome.theme.foreground, 0.050)
    readonly property color separator: chrome.theme.alpha(chrome.theme.foreground, 0.028)

    anchors.fill: parent

    Column {
        anchors.fill: parent
        spacing: 13

        Rectangle {
            width: parent.width
            height: 82
            radius: 20
            antialiasing: true
            color: "transparent"
            border.width: 0
            border.color: root.glassStroke



            MahoWifiGlyph {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 34
                glyphColor: chrome.accent
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 60
                anchors.right: parent.right
                anchors.rightMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                Text {
                    width: parent.width
                    text: String(root.network.ssid || "Wi-Fi")
                    color: chrome.textPrimary
                    elide: Text.ElideRight
                    font.family: "Inter"
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                }

                Text {
                    width: parent.width
                    text: root.network.quality
                        ? "Connected, " + String(root.network.quality)
                        : "Connected"
                    color: chrome.theme.alpha(chrome.accent, 0.78)
                    elide: Text.ElideRight
                    font.family: "Inter"
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 170
            radius: 19
            antialiasing: true
            color: "transparent"
            border.width: 0
            border.color: root.glassStroke



            Column {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 1
                anchors.bottomMargin: 1

                Repeater {
                    model: [
                        ["Signal", String(root.network.signal || 0) + "%"],
                        ["Security", String(root.network.security || "Unknown")],
                        ["Band", String(root.network.band || "Unknown")],
                        ["IPv4", String(root.network.ipv4 || "Unavailable")],
                        ["Router", String(root.network.gateway || "Unavailable")]
                    ]

                    Item {
                        required property var modelData
                        required property int index
                        width: parent.width
                        height: 33.6

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData[0]
                            color: chrome.textSecondary
                            font.family: "Inter"
                            font.pixelSize: 12
                        }

                        Text {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width * 0.64
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideMiddle
                            text: modelData[1]
                            color: chrome.theme.alpha(chrome.textPrimary, 0.90)
                            font.family: "Inter"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: 2
                            anchors.right: parent.right
                            anchors.rightMargin: 2
                            anchors.bottom: parent.bottom
                            height: 1
                            visible: index < 4
                            color: root.separator
                        }
                    }
                }
            }
        }

        Row {
            width: parent.width
            spacing: 10
            MahoLinkButton {
                width: (parent.width - 10) / 2
                height: 42
                chrome: root.chrome
                label: root.wifi.activeAction === "reconnect" ? "Reconnecting…" : "Reconnect"
                enabled: !root.wifi.busy && root.wifi.currentNetwork !== null
                onClicked: root.wifi.reconnect()
            }
            MahoLinkButton {
                width: (parent.width - 10) / 2
                height: 42
                chrome: root.chrome
                label: root.wifi.activeAction === "disconnect" ? "Disconnecting…" : "Disconnect"
                destructive: true
                enabled: !root.wifi.busy
                onClicked: root.wifi.disconnect()
            }
        }
    }
}
