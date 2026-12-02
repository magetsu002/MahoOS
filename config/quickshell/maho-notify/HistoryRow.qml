import QtQuick
import Quickshell.Services.Notifications

Rectangle {
    id: row

    required property var theme
    required property var entry
    required property var identityResolver
    required property var controller
    property string relativeTimestamp: ""
    property bool expanded: false
    property bool menuOpen: false
    readonly property bool unread: Number(entry.groupUnread || 0) > 0
    readonly property bool critical: Number(entry.urgency) === Number(NotificationUrgency.Critical)
    readonly property bool held: Boolean(entry.held)

    signal activated()
    signal menuToggleRequested(string entryId)

    implicitHeight: Math.max(textColumn.implicitHeight, 38) + 24
    radius: 10
    antialiasing: true
    color: historyHover.hovered || row.menuOpen ? theme.alpha(theme.foreground, 0.055) : "transparent"
    border.width: row.critical ? 1 : 0
    border.color: row.critical ? theme.criticalRim : theme.rowRim
    scale: 1
    clip: false
    z: row.menuOpen ? 30 : 0

    Behavior on color { ColorAnimation { duration: 145; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: 145; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 105; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 58
        anchors.rightMargin: 10
        anchors.bottom: parent.bottom
        height: 1
        color: theme.divider
    }
    Rectangle {
        x: 3
        y: 21
        width: 4; height: 4; radius: 2
        visible: row.unread
        color: theme.accent
    }

    HoverHandler { id: historyHover }
    TapHandler {
        id: historyTap
        enabled: !controller.historyScrollbarDragging
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: {
            if (row.menuOpen) {
                row.menuToggleRequested(String(entry.id))
                return
            }
            row.activated()
        }
    }

    Item {
        id: content
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.topMargin: 12
        anchors.bottomMargin: 12

        // Keep every application identity inside one fixed optical lane.
        // Icons with different intrinsic artwork no longer shift the text grid
        // or look high/low relative to multi-line notification copy.
        Item {
            id: iconLane
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 36

            AppIcon {
                id: appIcon
                anchors.top: parent.top
                anchors.topMargin: 2
                anchors.horizontalCenter: parent.horizontalCenter
                theme: row.theme
                identityResolver: row.identityResolver
                entry: row.entry
                iconSize: 34
                cornerRadius: 9
                backgroundColor: theme.alpha(row.critical ? theme.error : theme.accent, 0.10)
                foregroundColor: row.critical ? theme.error : theme.accent
            }
        }

        Column {
            id: textColumn
            anchors.left: iconLane.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            Item {
                width: parent.width; height: 15
                Text {
                    anchors.left: parent.left; anchors.right: timeLabel.left
                    anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    text: (entry.appName || "Notification") + (Number(entry.groupCount || 1)>1 ? "  ("+entry.groupCount+")" : "")
                    color: theme.textSecondary
                    font.family: "Inter"; font.pixelSize: 10; font.weight: Font.Medium
                    elide: Text.ElideRight; textFormat: Text.PlainText
                }
                Text {
                    id: timeLabel
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: row.relativeTimestamp
                    color: theme.textSecondary
                    font.family: "Inter"; font.pixelSize: 10
                    textFormat: Text.PlainText
                }
            }
            Text {
                width: parent.width
                text: entry.summary || entry.appName || "Notification"
                color: theme.textPrimary
                font.family: "Inter"; font.pixelSize: 13
                font.weight: Font.DemiBold
                maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
                textFormat: Text.PlainText
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: entry.body || ""
                color: theme.textBody
                font.family: "Inter"; font.pixelSize: 12
                lineHeight: 1.15; wrapMode: Text.Wrap
                maximumLineCount: row.expanded ? 6 : 2; elide: Text.ElideRight
                textFormat: Text.PlainText
            }
            Text {
                width: parent.width
                visible: row.held && controller.tab !== "held"
                text: entry.holdReason ? "Held, " + String(entry.holdReason) : "Held"
                color: theme.heldTagText; font.pixelSize: 10
                textFormat: Text.PlainText
            }
        }
    }

    function menuAnchorFor(target) {
        return row.mapToItem(target, row.width - 16, 18)
    }
}
