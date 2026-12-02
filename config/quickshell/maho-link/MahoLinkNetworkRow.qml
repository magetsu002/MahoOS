import QtQuick

Item {
    id: root
    required property var chrome
    required property var network
    property bool interactionEnabled: true
    property bool allowForget: true
    readonly property bool forgettable:
        root.allowForget
        && Boolean(network.saved)
        && !Boolean(network.active)
        && String(network.profileUuid || "") !== ""
    signal selected()
    signal forgetRequested()

    width: parent ? parent.width : 420
    height: 48

    Rectangle {
        id: rowHoverPlane
        anchors.fill: parent
        anchors.margins: 3
        radius: 15
        antialiasing: true
        color: chrome.theme.alpha(chrome.theme.foreground, 0.030)
        opacity: hover.containsMouse || hover.activeFocus ? 1 : 0

        Behavior on opacity {
            NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
        }
    }

    MahoWifiGlyph {
        id: networkIcon
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        width: 20
        height: 20
        glyphColor: chrome.textSecondary
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: 46
        anchors.right: status.left
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
            width: parent.width
            text: String(root.network.ssid || "")
            color: chrome.textPrimary
            elide: Text.ElideRight
            font.family: "Inter"
            font.pixelSize: 13
            font.weight: Font.Medium
        }

        Text {
            visible: Boolean(root.network.enterprise)
                || Boolean(root.network.active)
                || (Boolean(root.network.saved) && root.network.available === false)
            width: parent.width
            text: Boolean(root.network.active)
                ? "Current, saved"
                : Boolean(root.network.enterprise)
                    ? (root.network.available === false ? "Enterprise, saved" : "Enterprise authentication")
                    : "Saved network"
            color: chrome.textSecondary
            elide: Text.ElideRight
            font.family: "Inter"
            font.pixelSize: 9
        }
    }

    Row {
        id: status
        anchors.right: forgetButton.visible ? forgetButton.left : parent.right
        anchors.rightMargin: forgetButton.visible ? 4 : 15
        anchors.verticalCenter: parent.verticalCenter
        spacing: 9

        MahoSystemGlyph {
            anchors.verticalCenter: parent.verticalCenter
            visible: Boolean(root.network.secured)
            glyphColor: chrome.theme.alpha(chrome.textSecondary, 0.68)
            symbol: "lock"
            width: 15
            height: 15
        }

        MahoLinkSignal {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.network.available !== false
            chrome: root.chrome
            strength: Number(root.network.signal || 0)
        }

        MahoSystemGlyph {
            anchors.verticalCenter: parent.verticalCenter
            glyphColor: chrome.theme.alpha(chrome.textSecondary, 0.60)
            symbol: "next"
            width: 13
            height: 13
        }
    }

    Item {
        id: forgetButton
        z: 3
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        visible: root.forgettable
        width: visible ? 54 : 0
        height: 28

        Text {
            id: forgetGlow
            anchors.centerIn: parent
            text: "Forget"
            color: chrome.theme.alpha(chrome.theme.error, 0.62)
            opacity: forgetHover.containsMouse || forgetHover.activeFocus ? 0.48 : 0
            scale: 1.08
            font.family: "Inter"
            font.pixelSize: 9
            font.weight: Font.Medium

            Behavior on opacity {
                NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
            }
        }

        Text {
            anchors.centerIn: parent
            text: "Forget"
            color: chrome.theme.alpha(
                chrome.theme.error,
                forgetHover.containsMouse || forgetHover.activeFocus ? 1.0 : 0.84
            )
            font.family: "Inter"
            font.pixelSize: 9
            font.weight: forgetHover.containsMouse || forgetHover.activeFocus
                ? Font.DemiBold : Font.Medium

            Behavior on color {
                ColorAnimation { duration: 110 }
            }
        }

        MouseArea {
            id: forgetHover
            anchors.fill: parent
            enabled: root.interactionEnabled
            hoverEnabled: true
            activeFocusOnTab: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.forgetRequested()
            Keys.onReturnPressed: root.forgetRequested()
            Keys.onSpacePressed: root.forgetRequested()
        }
    }

    MouseArea {
        id: hover
        z: 1
        anchors.fill: parent
        enabled: root.interactionEnabled
        hoverEnabled: true
        activeFocusOnTab: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.selected()
        Keys.onReturnPressed: root.selected()
        Keys.onSpacePressed: root.selected()
    }
}
