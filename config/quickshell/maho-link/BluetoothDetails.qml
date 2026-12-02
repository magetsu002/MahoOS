import QtQuick

Item {
    id: root
    required property var chrome
    required property var bluetooth
    required property var device
    signal forgetRequested()
    readonly property var fields: {
        const rows = [
            ["Device type", String(device.type || "Bluetooth Device")],
            ["Saved device", device.trusted ? "Trusted" : device.paired ? "Paired" : "Not saved"]
        ]
        if (String(device.quality || "") !== "") rows.push(["Connection quality", String(device.quality)])
        if (device.battery !== null && device.battery !== undefined) rows.push(["Battery", String(device.battery) + "%"])
        return rows
    }
    readonly property int preferredBodyHeight: 82 + fields.length*34 + 42 + 38 + 36
    Flickable {
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: content
            width: parent.width; spacing: 12
            BluetoothDeviceRow {
                width: parent.width; featured: true; device: root.device
                chrome: root.chrome; interactionEnabled: false
            }
            Column {
                width: parent.width
                Repeater {
                    model: root.fields
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: parent.width; height: 34
                        Text {
                            anchors.left: parent.left; anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData[0]; color: chrome.textSecondary
                            font.family: "Inter"; font.pixelSize: 12
                        }
                        Text {
                            anchors.right: parent.right; anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width*0.55; horizontalAlignment: Text.AlignRight
                            text: modelData[1]; elide: Text.ElideRight
                            color: chrome.textPrimary; font.family: "Inter"; font.pixelSize: 12
                        }
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 16
                            anchors.right: parent.right; anchors.rightMargin: 16
                            anchors.bottom: parent.bottom; height: 1
                            visible: index < root.fields.length-1
                            color: chrome.theme.alpha(chrome.theme.foreground, 0.035)
                        }
                    }
                }
            }
            Row {
                width: parent.width; spacing: 10
                MahoLinkButton {
                    width: root.device.connected ? (parent.width-10)/2 : parent.width
                    chrome: root.chrome
                    label: root.bluetooth.activeAction === "reconnect" ? "Reconnecting…"
                        : root.bluetooth.activeAction === "connect" ? "Connecting…"
                        : root.device.connected ? "Reconnect" : "Connect"
                    enabled: !root.bluetooth.busy
                    primary: !root.device.connected
                    onClicked: {
                        if (root.device.connected) root.bluetooth.reconnectDevice(root.device)
                        else root.bluetooth.connectDevice(root.device)
                    }
                }
                MahoLinkButton {
                    width: (parent.width-10)/2; visible: Boolean(root.device.connected)
                    chrome: root.chrome; destructive: true
                    label: root.bluetooth.activeAction === "disconnect" ? "Disconnecting…" : "Disconnect"
                    enabled: !root.bluetooth.busy
                    onClicked: root.bluetooth.disconnectDevice(root.device)
                }
            }
            MahoLinkButton {
                width: parent.width; chrome: root.chrome
                label: "Forget device"; destructive: true
                enabled: !root.bluetooth.busy
                onClicked: root.forgetRequested()
            }
        }
    }
}
