import QtQuick

Item {
    id: root
    required property var chrome
    required property var wifi
    required property var network
    signal backRequested()

    property string password: passwordInput.text
    onEnabledChanged: {
        if (!enabled) passwordInput.clear()
        else Qt.callLater(function() { if (root.enabled && root.visible) passwordInput.forceActiveFocus() })
    }
    Connections {
        target: chrome
        function onShownChanged() { if (!chrome.shown) passwordInput.clear() }
    }

    readonly property color glassRaised: chrome.theme.alpha(
        chrome.mix(chrome.theme.surfaceHigh, chrome.theme.background, 0.48),
        0.54
    )
    readonly property color glassInteractive: chrome.theme.alpha(
        chrome.mix(chrome.theme.surfaceHigh, chrome.theme.background, 0.56),
        0.35
    )
    readonly property color glassStroke: chrome.theme.alpha(chrome.theme.foreground, 0.055)
    readonly property color glassHighlight: chrome.theme.alpha(chrome.theme.foreground, 0.050)

    anchors.fill: parent

    Column {
        anchors.fill: parent
        spacing: 12

        Rectangle {
            width: parent.width
            height: 60
            radius: 19
            antialiasing: true
            color: "transparent"
            border.width: 0
            border.color: root.glassStroke


            MahoWifiGlyph {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 30
                height: 30
                glyphColor: chrome.accent
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 54
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Text {
                    width: parent.width
                    text: String(root.network.ssid || "Wi-Fi")
                    color: chrome.textPrimary
                    elide: Text.ElideRight
                    font.family: "Inter"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }

                Text {
                    text: "Secured network"
                    color: chrome.textSecondary
                    font.family: "Inter"
                    font.pixelSize: 10
                }
            }
        }

        Text {
            width: parent.width
            text: "Password"
            wrapMode: Text.WordWrap
            color: chrome.textSecondary
            font.family: "Inter"
            font.pixelSize: 12
            lineHeight: 1.25
        }

        Rectangle {
            width: parent.width
            height: 44
            radius: 10
            antialiasing: true
            color: root.glassInteractive
            border.width: 1
            border.color: passwordInput.activeFocus
                ? chrome.theme.alpha(chrome.accent, 0.65)
                : root.glassStroke

            Behavior on border.color { ColorAnimation { duration: 120 } }



            TextInput {
                id: passwordInput
                anchors.fill: parent
                anchors.leftMargin: 15
                anchors.rightMargin: 15
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                passwordCharacter: "•"
                color: chrome.textPrimary
                selectionColor: chrome.theme.alpha(chrome.accent, 0.36)
                selectedTextColor: chrome.textPrimary
                font.family: "Inter"
                font.pixelSize: 13
                focus: true
                Keys.onReturnPressed: {
                    if (text.length > 0 && !root.wifi.busy)
                        root.wifi.connectNetwork(root.network.ssid, text, false)
                }
            }

            Text {
                visible: passwordInput.text.length === 0
                anchors.left: parent.left
                anchors.leftMargin: 15
                anchors.verticalCenter: parent.verticalCenter
                text: "Password"
                color: chrome.textSecondary
                font.family: "Inter"
                font.pixelSize: 13
            }
        }

        Row {
            width: parent.width
            spacing: 10

            MahoLinkButton {
                width: (parent.width - 10) / 2
                chrome: root.chrome
                label: "Cancel"
                onClicked: root.backRequested()
            }

            MahoLinkButton {
                width: (parent.width - 10) / 2
                chrome: root.chrome
                label: root.wifi.busy ? "Connecting…" : "Connect"
                primary: true
                enabled: passwordInput.text.length > 0 && !root.wifi.busy
                onClicked: root.wifi.connectNetwork(root.network.ssid, passwordInput.text, false)
            }
        }
    }
}
