import QtQuick

Item {
    id: root
    required property var chrome
    required property var wifi

    signal networkSelected(var network)
    signal detailsRequested(var network)
    signal manualRequested()

    property string networkTab: "nearby"
    readonly property var nearbyNetworks: {
        const rows = root.wifi.wifiEnabled && root.wifi.networks
            ? root.wifi.networks : []
        return rows.filter(function(row) {
            return row && row.available !== false
        })
    }
    readonly property var savedNetworkRows:
        root.wifi.savedNetworks ? root.wifi.savedNetworks : []
    readonly property var displayNetworks:
        root.networkTab === "saved" ? root.savedNetworkRows : root.nearbyNetworks
    readonly property int networkCount: root.displayNetworks.length
    readonly property bool emptyState: networkCount === 0
    property int settledCount: networkCount
    readonly property int listWanted: (settledCount === 0 ? 120 : settledCount * 48 + 8)
        + (networkTab === "nearby" ? 50 : 0)
    readonly property int preferredBodyHeight: 131 + listWanted
    onNetworkCountChanged: sizeDebounce.restart()
    onNetworkTabChanged: { sizeDebounce.stop(); settledCount = networkCount }
    Timer { id: sizeDebounce; interval: 350; onTriggered: root.settledCount = root.networkCount }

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
    readonly property color glassLowlight: chrome.theme.alpha(chrome.theme.background, 0.085)
    readonly property color separator: chrome.theme.alpha(chrome.theme.foreground, 0.028)

    anchors.fill: parent

    Column {
        anchors.fill: parent
        spacing: 10

        Rectangle {
            id: currentCard
            width: parent.width
            height: 82
            radius: 20
            antialiasing: true
            scale: currentHover.pressed && currentNetwork ? 0.997 : 1
            readonly property var currentNetwork: root.wifi.currentNetwork
            color: "transparent"
            border.width: 0
            border.color: root.glassStroke

            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }


            Rectangle {
                id: currentHoverPlane
                anchors.fill: parent
                radius: parent.radius
                antialiasing: true
                color: chrome.theme.alpha(chrome.accent, 0.075)
                opacity: (currentHover.containsMouse || currentHover.activeFocus)
                    && currentCard.currentNetwork ? 1 : 0

                Behavior on opacity {
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
            }


            MahoWifiGlyph {
                id: currentIcon
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 34
                disabled: !currentCard.currentNetwork
                glyphColor: currentCard.currentNetwork ? chrome.accent : chrome.textSecondary
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 60
                anchors.right: signalGroup.left
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                Text {
                    width: parent.width
                    text: currentCard.currentNetwork
                        ? String(currentCard.currentNetwork.ssid || "Wi-Fi")
                        : root.wifi.wifiEnabled ? "Not Connected" : "Wi-Fi Off"
                    color: chrome.textPrimary
                    elide: Text.ElideRight
                    font.family: "Inter"
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                }

                Text {
                    width: parent.width
                    text: currentCard.currentNetwork
                        ? (root.wifi.connectivity && root.wifi.connectivity.captivePortal
                            ? "Connected, sign-in required"
                            : "Connected, " + String(currentCard.currentNetwork.quality || ""))
                        : root.wifi.available
                            ? (root.wifi.wifiEnabled ? "Choose a network below" : "Enable Wi-Fi to scan")
                            : "Wi-Fi service unavailable"
                    color: currentCard.currentNetwork
                        ? chrome.theme.alpha(chrome.accent, 0.78)
                        : chrome.theme.alpha(chrome.textSecondary, 0.70)
                    elide: Text.ElideRight
                    font.family: "Inter"
                    font.pixelSize: 11
                    font.weight: currentCard.currentNetwork ? Font.Medium : Font.Normal
                }

                Text {
                    width: parent.width
                    visible: Boolean(root.wifi.ethernet && root.wifi.ethernet.relevant)
                    text: "Ethernet: " + String(root.wifi.ethernet.state || "Disconnected")
                        + (root.wifi.ethernet.connected && root.wifi.ethernet.ipv4
                            ? ", " + String(root.wifi.ethernet.ipv4) : "")
                    color: root.wifi.ethernet && root.wifi.ethernet.connected
                        ? chrome.theme.alpha(chrome.accent, 0.72)
                        : chrome.theme.alpha(chrome.textSecondary, 0.52)
                    elide: Text.ElideRight
                    font.family: "Inter"
                    font.pixelSize: 9
                }
            }

            Row {
                id: signalGroup
                anchors.right: parent.right
                anchors.rightMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                visible: currentCard.currentNetwork !== null

                MahoSystemGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Boolean(currentCard.currentNetwork && currentCard.currentNetwork.secured)
                    glyphColor: chrome.theme.alpha(chrome.textSecondary, 0.74)
                    symbol: "lock"
                    width: 15
                    height: 15
                }
                MahoLinkSignal {
                    anchors.verticalCenter: parent.verticalCenter
                    chrome: root.chrome
                    strength: Number(currentCard.currentNetwork ? currentCard.currentNetwork.signal : 0)
                }
            }

            MouseArea {
                id: currentHover
                z: 1
                anchors.fill: parent
                enabled: currentCard.currentNetwork !== null
                hoverEnabled: true
                activeFocusOnTab: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.detailsRequested(currentCard.currentNetwork)
                Keys.onReturnPressed: root.detailsRequested(currentCard.currentNetwork)
                Keys.onSpacePressed: root.detailsRequested(currentCard.currentNetwork)
            }

            Rectangle {
                id: portalLoginButton
                z: 3
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 9
                visible: Boolean(root.wifi.currentNetwork
                    && root.wifi.connectivity && root.wifi.connectivity.loginAvailable)
                width: visible ? 78 : 0
                height: 24
                radius: 10
                antialiasing: true
                color: portalLoginHover.containsMouse || portalLoginHover.activeFocus
                    ? chrome.theme.alpha(chrome.accent, 0.15)
                    : chrome.theme.alpha(chrome.accent, 0.09)
                border.width: 1
                border.color: chrome.theme.alpha(chrome.accent, 0.16)

                Text {
                    anchors.centerIn: parent
                    text: "Open Login"
                    color: chrome.theme.alpha(chrome.accent, 0.94)
                    font.family: "Inter"
                    font.pixelSize: 9
                    font.weight: Font.Medium
                }

                MouseArea {
                    id: portalLoginHover
                    anchors.fill: parent
                    enabled: !root.wifi.busy
                    hoverEnabled: true
                    activeFocusOnTab: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.wifi.openCaptivePortal()
                    Keys.onReturnPressed: root.wifi.openCaptivePortal()
                    Keys.onSpacePressed: root.wifi.openCaptivePortal()
                }
            }
        }

        Item {
            width: parent.width
            height: 29

            Row {
                id: networkTabs
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                height: 24
                spacing: 17

                Item {
                    width: 43
                    height: 24

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -2
                        text: "Nearby"
                        color: root.networkTab === "nearby"
                            ? chrome.theme.alpha(chrome.textPrimary, 0.96)
                            : chrome.textSecondary
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.weight: root.networkTab === "nearby" ? Font.DemiBold : Font.Medium
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: root.networkTab === "nearby" ? 23 : 0
                        height: 2
                        radius: 1
                        color: chrome.theme.alpha(chrome.accent, 0.86)

                        Behavior on width {
                            NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        activeFocusOnTab: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.networkTab = "nearby"
                        Keys.onReturnPressed: root.networkTab = "nearby"
                        Keys.onSpacePressed: root.networkTab = "nearby"
                    }
                }

                Item {
                    width: 42
                    height: 24

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -2
                        text: "Saved"
                        color: root.networkTab === "saved"
                            ? chrome.theme.alpha(chrome.textPrimary, 0.96)
                            : chrome.textSecondary
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.weight: root.networkTab === "saved" ? Font.DemiBold : Font.Medium
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: root.networkTab === "saved" ? 22 : 0
                        height: 2
                        radius: 1
                        color: chrome.theme.alpha(chrome.accent, 0.86)

                        Behavior on width {
                            NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        activeFocusOnTab: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.networkTab = "saved"
                        Keys.onReturnPressed: root.networkTab = "saved"
                        Keys.onSpacePressed: root.networkTab = "saved"
                    }
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 18
                spacing: 7
                visible: root.networkTab === "nearby"

                Item {
                    id: scanStatusLane
                    width: 7
                    height: 18
                    visible: root.wifi.busy

                    Rectangle {
                        anchors.centerIn: parent
                        width: 7
                        height: 7
                        radius: 4
                        antialiasing: true
                        color: chrome.accent
                        opacity: 0.72

                        SequentialAnimation on opacity {
                            running: root.wifi.busy
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.26; duration: 620; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0.82; duration: 620; easing.type: Easing.InOutSine }
                        }
                    }
                }

                Text {
                    height: 18
                    verticalAlignment: Text.AlignVCenter
                    text: root.wifi.scanning ? "Scanning…"
                        : root.wifi.busy ? "Working…" : "Refresh"
                    color: root.wifi.wifiEnabled
                        ? chrome.theme.alpha(chrome.accent, 0.90)
                        : chrome.theme.alpha(chrome.textSecondary, 0.40)
                    font.family: "Inter"
                    font.pixelSize: 10
                    font.weight: Font.Medium

                    MouseArea {
                        id: refreshHover
                        anchors.fill: parent
                        anchors.margins: -8
                        enabled: root.wifi.wifiEnabled && !root.wifi.busy
                        hoverEnabled: true
                        activeFocusOnTab: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.wifi.rescan()
                        Keys.onReturnPressed: root.wifi.rescan()
                        Keys.onSpacePressed: root.wifi.rescan()
                    }
                }
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.networkTab === "saved"
                text: root.savedNetworkRows.length === 1
                    ? "1 network"
                    : String(root.savedNetworkRows.length) + " networks"
                color: chrome.theme.alpha(chrome.textSecondary, 0.50)
                font.family: "Inter"
                font.pixelSize: 9
            }
        }

        Rectangle {
            id: networksCard
            width: parent.width
            height: Math.max(1, root.height - 131)
            radius: 19
            antialiasing: true
            color: "transparent"
            border.width: 0
            border.color: root.glassStroke



            ListView {
                id: networksList
                anchors.fill: parent
                anchors.topMargin: 4
                anchors.bottomMargin: otherRow.visible ? 50 : 4
                clip: true
                model: root.networkTab === "saved"
                    ? root.savedNetworkRows
                    : (root.wifi.wifiEnabled ? root.nearbyNetworks : [])
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    required property var modelData
                    width: networksList.width
                    height: 48

                    MahoLinkNetworkRow {
                        anchors.fill: parent
                        chrome: root.chrome
                        network: modelData
                        interactionEnabled: !root.wifi.busy
                        allowForget: root.networkTab === "saved"
                        onSelected: {
                            if (Boolean(modelData.active) && root.wifi.currentNetwork)
                                root.detailsRequested(root.wifi.currentNetwork)
                            else
                                root.networkSelected(modelData)
                        }
                        onForgetRequested:
                            root.wifi.forgetSaved(String(modelData.profileUuid || ""))
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.leftMargin: 46
                        anchors.right: parent.right
                        anchors.rightMargin: 18
                        anchors.bottom: parent.bottom
                        height: 1
                        color: root.separator
                    }
                }

                Column {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 54, 330)
                    spacing: 7
                    visible: networksList.count === 0

                    Item {
                        id: scanRing
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 42
                        height: 42

                        Repeater {
                            model: 16
                            Rectangle {
                                required property int index
                                readonly property real angle: index * Math.PI * 2 / 16
                                width: 2
                                height: 2
                                radius: 1
                                antialiasing: true
                                x: scanRing.width / 2 + Math.cos(angle) * 18 - width / 2
                                y: scanRing.height / 2 + Math.sin(angle) * 18 - height / 2
                                color: chrome.theme.alpha(
                                    root.wifi.busy ? chrome.accent : chrome.textSecondary,
                                    0.50
                                )
                                opacity: root.wifi.busy
                                    ? 0.28 + ((index % 4) * 0.15)
                                    : 0.48
                            }
                        }

                        MahoWifiGlyph {
                            anchors.centerIn: parent
                            width: 20
                            height: 20
                            disabled: !root.wifi.wifiEnabled
                            glyphColor: chrome.theme.alpha(
                                root.wifi.busy ? chrome.accent : chrome.textSecondary,
                                root.wifi.busy ? 0.82 : 0.56
                            )
                        }
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.networkTab === "saved"
                            ? (root.wifi.savedNetworks && root.wifi.savedNetworks.length === 0
                                ? "No Saved Networks" : "")
                            : !root.wifi.available ? "Wi-Fi service unavailable"
                                : !root.wifi.wifiEnabled ? "Wi-Fi is turned off"
                                : !root.wifi.snapshotReady ? "Reading Wi-Fi…"
                                : root.wifi.scanState === "warming" ? "Refreshing nearby networks…"
                                : root.wifi.currentNetwork ? "No other networks found" : "No networks found"
                        color: chrome.theme.alpha(chrome.textPrimary, 0.88)
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        visible: root.wifi.available && root.wifi.wifiEnabled && root.wifi.snapshotReady
                        text: root.networkTab === "saved"
                            ? "Networks you’ve joined before will appear here."
                            : root.wifi.scanState === "warming" && root.wifi.currentNetwork
                                ? "Your connection stays active while nearby networks are refreshed."
                                : root.wifi.scanState === "warming"
                                    ? "Looking for nearby networks."
                                    : root.wifi.currentNetwork
                                        ? "You’re connected. Refresh to scan for nearby networks again."
                                        : "Refresh the scan or move closer to a wireless network."
                        color: chrome.textSecondary
                        font.family: "Inter"
                        font.pixelSize: 9
                        lineHeight: 1.25
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                anchors.bottom: otherRow.top
                height: 1
                visible: otherRow.visible
                color: root.separator
            }

            Item {
                id: otherRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                visible: root.networkTab === "nearby"
                height: visible ? 46 : 0

                Rectangle {
                    id: otherHoverPlane
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 15
                    antialiasing: true
                    color: chrome.theme.alpha(chrome.theme.foreground, 0.030)
                    opacity: otherHover.containsMouse || otherHover.activeFocus ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: 125; easing.type: Easing.OutCubic }
                    }
                }

                MahoSystemGlyph {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    glyphColor: chrome.accent
                    symbol: "plus"
                    width: 19
                    height: 19
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 46
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Other Network…"
                    color: chrome.textPrimary
                    font.family: "Inter"
                    font.pixelSize: 12
                    font.weight: Font.Medium
                }

                MahoSystemGlyph {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    glyphColor: chrome.textSecondary
                    symbol: "next"
                    width: 13
                    height: 13
                }

                MouseArea {
                    id: otherHover
                    anchors.fill: parent
                    enabled: root.wifi.wifiEnabled && !root.wifi.busy
                    hoverEnabled: true
                    activeFocusOnTab: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.manualRequested()
                    Keys.onReturnPressed: root.manualRequested()
                    Keys.onSpacePressed: root.manualRequested()
                }
            }
        }
    }
}
