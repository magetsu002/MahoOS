import QtQuick

Item {
    id: root
    required property var chrome
    required property var bluetooth
    required property var device
    signal cancelRequested()
    signal confirmed()
    Column {
        anchors.centerIn: parent
        width: parent.width - 16
        spacing: 14
        MahoSystemGlyph {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 34; height: 34
            symbol: "bluetooth"; glyphColor: chrome.theme.error
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "Forget " + String(device && device.name ? device.name : "this device") + "?"
            color: chrome.textPrimary
            font.family: "Inter"; font.pixelSize: 17; font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "You'll need to pair this device again to use it."
            color: chrome.textSecondary
            font.family: "Inter"; font.pixelSize: 12
        }
        Row {
            width: parent.width; spacing: 10
            MahoLinkButton {
                width: (parent.width-10)/2; chrome: root.chrome
                label: "Cancel"; onClicked: root.cancelRequested()
            }
            MahoLinkButton {
                width: (parent.width-10)/2; chrome: root.chrome
                label: root.bluetooth.activeAction === "forget" ? "Forgetting…" : "Forget device"
                destructive: true; enabled: !root.bluetooth.busy
                onClicked: root.confirmed()
            }
        }
    }
}
