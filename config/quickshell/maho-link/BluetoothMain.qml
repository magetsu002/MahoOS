import QtQuick

Item {
    id: root
    required property var chrome
    required property var bluetooth
    signal detailsRequested(var device)
    signal pairRequested(var device)
    readonly property var primaryDevice: bluetooth.bluetoothEnabled && bluetooth.connectedDevices.length > 0
        ? bluetooth.connectedDevices[0] : null
    readonly property var pairedRows: bluetooth.bluetoothEnabled ? bluetooth.pairedDevices.filter(function(d) {
        return !root.primaryDevice || d.path !== root.primaryDevice.path
    }) : []
    readonly property var nearbyRows: bluetooth.bluetoothEnabled ? bluetooth.availableDevices : []
    readonly property int desiredHeight: !bluetooth.bluetoothEnabled ? 150
        : (primaryDevice ? 100 : 0) + 36 + Math.max(44, pairedRows.length * 48)
            + 18 + 36 + Math.max(64, nearbyRows.length * 48) + 24
    property int preferredBodyHeight: desiredHeight
    onDesiredHeightChanged: settle.restart()
    Timer { id: settle; interval: 350; onTriggered: root.preferredBodyHeight = root.desiredHeight }
    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: content
            width: parent.width
            spacing: 8
            BluetoothDeviceRow {
                width: parent.width
                visible: root.primaryDevice !== null
                featured: true
                device: root.primaryDevice || ({})
                chrome: root.chrome
                interactionEnabled: !root.bluetooth.busy
                onSelected: root.detailsRequested(root.primaryDevice)
            }
            Item {
                width: parent.width; height: 132
                visible: !root.bluetooth.bluetoothEnabled
                MahoSystemGlyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 15; width: 32; height: 32
                    symbol: "bluetooth"; glyphColor: chrome.textSecondary
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 60
                    text: !root.bluetooth.snapshotReady ? "Reading Bluetooth…"
                        : !root.bluetooth.available ? "Bluetooth unavailable"
                        : root.bluetooth.hardBlocked ? "Bluetooth is hardware blocked"
                        : root.bluetooth.softBlocked ? "Bluetooth is blocked"
                        : "Bluetooth is off"
                    color: chrome.textPrimary; font.family: "Inter"; font.pixelSize: 14
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 84
                    visible: root.bluetooth.available && !root.bluetooth.hardBlocked && root.bluetooth.snapshotReady
                    text: "Turn on Bluetooth to connect devices."
                    color: chrome.textSecondary; font.family: "Inter"; font.pixelSize: 11
                }
            }
            Item {
                width: parent.width; height: 28
                visible: root.bluetooth.bluetoothEnabled
                Text {
                    anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    text: "Paired devices"
                    font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium
                    color: chrome.textSecondary
                }
            }
            Column {
                width: parent.width
                visible: root.bluetooth.bluetoothEnabled
                Repeater {
                    model: root.pairedRows
                    delegate: Item {
                        required property var modelData
                        width: parent.width; height: 48
                        BluetoothDeviceRow {
                            anchors.fill: parent; chrome: root.chrome; device: modelData
                            interactionEnabled: !root.bluetooth.busy
                            onSelected: root.detailsRequested(modelData)
                        }
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 46
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            height: 1; color: chrome.theme.alpha(chrome.theme.foreground, 0.035)
                        }
                    }
                }
                Text {
                    visible: root.pairedRows.length === 0
                    width: parent.width; height: 44
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 12
                    text: root.primaryDevice ? "No other paired devices" : "No paired devices"
                    color: chrome.textSecondary; font.family: "Inter"; font.pixelSize: 12
                }
            }
            Item {
                width: parent.width; height: 12
                visible: root.bluetooth.bluetoothEnabled
                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.leftMargin: 12; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1; color: chrome.theme.alpha(chrome.theme.foreground, 0.055)
                }
            }
            Item {
                width: parent.width; height: 28
                visible: root.bluetooth.bluetoothEnabled
                Row {
                    anchors.left: parent.left; anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Nearby devices"; color: chrome.textSecondary
                        font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium
                    }
                    Item {
                        width: 15; height: 15
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.bluetooth.discovering
                        Item {
                            id: scanWheel
                            anchors.fill: parent
                            Repeater {
                                model: 8
                                delegate: Rectangle {
                                    required property int index
                                    width: 2; height: 2; radius: 1
                                    x: 6.5 + 5.5 * Math.cos(index * Math.PI/4)
                                    y: 6.5 + 5.5 * Math.sin(index * Math.PI/4)
                                    color: chrome.accent
                                    opacity: 0.2 + index * 0.1
                                }
                            }
                            RotationAnimation on rotation {
                                running: root.visible && root.enabled && chrome.shown && root.bluetooth.discovering
                                from: 0; to: 360; duration: 1200; loops: Animation.Infinite
                            }
                        }
                    }
                }
                Text {
                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    text: root.bluetooth.discovering ? "Stop scan" : "Find devices"
                    color: chrome.accent; font.family: "Inter"; font.pixelSize: 12
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -5
                        hoverEnabled: true; activeFocusOnTab: true
                        enabled: !root.bluetooth.busy
                        cursorShape: Qt.PointingHandCursor
                        function activate() {
                            if (root.bluetooth.discovering) root.bluetooth.stopDiscovery()
                            else root.bluetooth.startDiscovery()
                        }
                        onClicked: activate()
                        Keys.onReturnPressed: activate()
                        Keys.onSpacePressed: activate()
                    }
                }
            }
            Column {
                width: parent.width
                visible: root.bluetooth.bluetoothEnabled
                Repeater {
                    model: root.nearbyRows
                    delegate: Item {
                        required property var modelData
                        width: parent.width; height: 48
                        BluetoothDeviceRow {
                            anchors.fill: parent; chrome: root.chrome; device: modelData
                            actionLabel: "Pair"; interactionEnabled: !root.bluetooth.busy
                            onSelected: root.pairRequested(modelData)
                            onActionRequested: root.pairRequested(modelData)
                        }
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 46
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            height: 1; color: chrome.theme.alpha(chrome.theme.foreground, 0.035)
                        }
                    }
                }
                Column {
                    visible: root.nearbyRows.length === 0
                    width: parent.width
                    height: 64
                    spacing: 4
                    Item { width: 1; height: 6 }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.bluetooth.discovering ? "Searching for devices…" : "No nearby devices"
                        color: chrome.textPrimary
                        font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: root.bluetooth.discovering ? "Keep your device in pairing mode."
                            : "Put a device in pairing mode, then find devices."
                        color: chrome.textSecondary
                        font.family: "Inter"; font.pixelSize: 10
                    }
                }
            }
        }
    }
}
