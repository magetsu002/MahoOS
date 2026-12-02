import QtQuick

Item {
    id: root
    required property var chrome
    required property var device
    property string actionLabel: ""
    property bool interactionEnabled: true
    property bool featured: false
    signal selected()
    signal actionRequested()
    height: featured ? 82 : 48
    Rectangle {
        anchors.fill: parent
        anchors.margins: 2
        radius: 10
        color: chrome.theme.alpha(chrome.theme.foreground, 0.055)
        visible: hit.containsMouse || hit.activeFocus
    }
    MahoSystemGlyph {
        id: glyph
        anchors.left: parent.left
        anchors.leftMargin: featured ? 12 : 14
        anchors.verticalCenter: parent.verticalCenter
        width: featured ? 34 : 20
        height: width
        symbol: ["headphones","speaker","keyboard","mouse","controller","phone","computer"].indexOf(String(root.device.kind)) >= 0
            ? String(root.device.kind) : "bluetooth"
        glyphColor: root.device.connected ? chrome.accent : chrome.textSecondary
    }
    Column {
        anchors.left: parent.left
        anchors.leftMargin: featured ? 60 : 46
        anchors.right: trailing.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: featured ? 5 : 3
        Text {
            width: parent.width
            text: String(root.device.name || "Bluetooth Device")
            color: chrome.textPrimary
            font.family: "Inter"
            font.pixelSize: root.featured ? 19 : 13
            font.weight: root.featured ? Font.DemiBold : Font.Medium
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: root.device.connected
                ? "Connected" + (root.device.battery !== null && root.device.battery !== undefined
                    ? ", " + String(root.device.battery) + "% battery" : "")
                : String(root.device.type || "Bluetooth Device")
            color: root.device.connected ? chrome.theme.alpha(chrome.accent, 0.85) : chrome.textSecondary
            font.family: "Inter"; font.pixelSize: root.featured ? 11 : 10
            elide: Text.ElideRight
        }
    }
    Item {
        id: trailing
        anchors.right: parent.right; anchors.rightMargin: 15
        anchors.verticalCenter: parent.verticalCenter
        width: root.actionLabel !== "" ? 60 : 13
        height: 32
        MahoSystemGlyph {
            anchors.centerIn: parent
            width: 13; height: 13
            symbol: "next"
            glyphColor: chrome.textSecondary
            visible: root.actionLabel === "" && root.interactionEnabled
        }
        Text {
            anchors.centerIn: parent
            visible: root.actionLabel !== ""
            text: root.actionLabel
            color: chrome.accent; font.family: "Inter"; font.pixelSize: 12
            font.weight: Font.Medium
        }
    }
    MouseArea {
        id: hit
        anchors.fill: parent
        enabled: root.interactionEnabled
        hoverEnabled: true
        activeFocusOnTab: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        function activate() {
            if (root.actionLabel !== "") root.actionRequested()
            else root.selected()
        }
        onClicked: activate()
        Keys.onReturnPressed: activate()
        Keys.onSpacePressed: activate()
    }
}
