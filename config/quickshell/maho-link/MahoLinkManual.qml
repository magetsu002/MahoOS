import QtQuick

Item {
    id: root
    required property var chrome
    required property var wifi
    signal backRequested()
    onEnabledChanged: {
        if (!enabled) { ssidInput.clear(); hiddenPassword.clear() }
        else Qt.callLater(function() { if (root.enabled && root.visible) ssidInput.forceActiveFocus() })
    }
    Connections {
        target: chrome
        function onShownChanged() { if (!chrome.shown) { ssidInput.clear(); hiddenPassword.clear() } }
    }

    readonly property color glassLow: chrome.theme.alpha(
        chrome.mix(chrome.theme.surfaceHigh, chrome.theme.background, 0.64),
        0.42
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
        spacing: 14

        Text {
            width: parent.width
            text: "Join a hidden or other Wi-Fi network."
            wrapMode: Text.WordWrap
            color: chrome.textSecondary
            font.family: "Inter"
            font.pixelSize: 13
        }


        Rectangle {
            width: parent.width
            height: 44
            radius: 10
            antialiasing: true
            color: root.glassInteractive
            border.width: 1
            border.color: ssidInput.activeFocus
                ? chrome.theme.alpha(chrome.accent, 0.65)
                : root.glassStroke

            Behavior on border.color { ColorAnimation { duration: 120 } }



            TextInput {
                id: ssidInput
                anchors.fill: parent
                anchors.leftMargin: 15
                anchors.rightMargin: 15
                verticalAlignment: TextInput.AlignVCenter
                color: chrome.textPrimary
                selectionColor: chrome.theme.alpha(chrome.accent, 0.36)
                selectedTextColor: chrome.textPrimary
                font.family: "Inter"
                font.pixelSize: 13
                focus: true
            }

            Text {
                visible: ssidInput.text.length === 0
                anchors.left: parent.left
                anchors.leftMargin: 15
                anchors.verticalCenter: parent.verticalCenter
                text: "Network name"
                color: chrome.textSecondary
                font.family: "Inter"
                font.pixelSize: 13
            }
        }

        Rectangle {
            width: parent.width
            height: 44
            radius: 10
            antialiasing: true
            color: root.glassInteractive
            border.width: 1
            border.color: hiddenPassword.activeFocus
                ? chrome.theme.alpha(chrome.accent, 0.65)
                : root.glassStroke

            Behavior on border.color { ColorAnimation { duration: 120 } }



            TextInput {
                id: hiddenPassword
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
            }

            Text {
                visible: hiddenPassword.text.length === 0
                anchors.left: parent.left
                anchors.leftMargin: 15
                anchors.verticalCenter: parent.verticalCenter
                text: "Password (leave empty for open network)"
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
                enabled: ssidInput.text.trim().length > 0 && !root.wifi.busy
                onClicked: root.wifi.connectNetwork(ssidInput.text.trim(), hiddenPassword.text, true)
            }
        }
    }
}
