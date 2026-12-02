import QtQuick

Item {
    id: root
    required property var chrome
    property int strength: 0
    property color barColor: chrome.accent

    readonly property int activeBars: strength >= 80 ? 4 : strength >= 58 ? 3 : strength >= 32 ? 2 : strength > 0 ? 1 : 0

    width: 26
    height: 20

    Repeater {
        model: 4

        Rectangle {
            required property int index
            width: 3.5
            height: 5 + index * 4
            x: 2 + index * 5.5
            y: root.height - height - 1
            radius: 1.75
            antialiasing: true
            color: index < root.activeBars
                ? root.barColor
                : root.chrome.theme.alpha(root.chrome.textSecondary, 0.20)
        }
    }
}
