import QtQuick

Item {
    id: root

    required property var theme
    required property var wifi
    required property var bluetooth
    required property real availableHeight
    property real availableWidth: 486
    readonly property bool edgePocket: true
    property real organicWing: 44
    readonly property real organicContentOffset: edgePocket ? (1 - revealProgress) * width : 0
    readonly property real contentReveal: edgePocket ? Math.max(0, Math.min(1, (revealProgress - 0.55) / 0.40)) : 0.18 + 0.82 * revealProgress
    property bool shown: false
    property string section: "wifi"
    property string page: "main"
    // Keep the carrier and canvas fixed; only the visible contour changes.
    readonly property real maxPocketBody: Math.min(652, Math.max(500, availableHeight - 40))
    readonly property real targetPocketBody: page === "password"
        ? Math.min(maxPocketBody, 320)
        : page === "details" ? Math.min(maxPocketBody, 435)
        : page === "manual" ? Math.min(maxPocketBody, 300)
        : page === "main" ? Math.min(maxPocketBody, Math.max(355, 88 + mainView.preferredBodyHeight))
        : maxPocketBody
    property var selectedNetwork: null
    property var selectedBluetoothDevice: null
    property string pairingStage: "Pairing…"

    signal closeRequested()
    signal sectionRequested(string mode)
    function clearWifiInteraction() { enterpriseView.clearInteraction() }

    readonly property bool compactMain:
        section === "wifi"
        && page === "main"
        && wifi.snapshotReady
        && wifi.wifiEnabled
        && wifi.networks
        && wifi.networks.length === 0

    readonly property var activeState: section === "bluetooth" ? bluetooth : wifi
    readonly property string statusError: section === "bluetooth" ? bluetooth.errorText : wifi.errorText
    readonly property string statusMessage: section === "bluetooth" ? bluetooth.actionMessage : wifi.actionMessage

    width: edgePocket ? Math.min(486, Math.max(1, availableWidth)) : 486
    height: section === "bluetooth"
        ? Math.min(maxPocketBody, page === "main" ? Math.max(320, 88 + bluetoothMain.preferredBodyHeight)
            : page === "details" ? 88 + bluetoothDetails.preferredBodyHeight
            : page === "forget" ? 315 : 550)
        : targetPocketBody
    focus: shown
    opacity: edgePocket ? Math.min(1, revealProgress * 5) : (shown ? 1 : 0)
    property real revealProgress: shown ? 1 : 0
    Behavior on height {
        enabled: root.shown
        NumberAnimation { duration: root.edgePocket ? 255 : 86; easing.type: Easing.OutCubic }
    }
    Behavior on opacity {
        // Opening snaps only after placement/status are authoritative, avoiding
        // the one-frame staged intro artifact. Dismissal keeps a tiny fade.
        enabled: !root.edgePocket && !root.shown
        NumberAnimation {
            duration: 26
            easing.type: Easing.OutCubic
        }
    }
    Behavior on revealProgress {
        NumberAnimation {
            duration: root.edgePocket ? (root.shown ? 380 : 235) : (root.shown ? 265 : 110)
            easing.type: root.edgePocket ? (root.shown ? Easing.OutQuad : Easing.InQuad) : Easing.OutCubic
        }
    }

    readonly property color textPrimary: theme.foreground
    readonly property color textSecondary: theme.alpha(theme.muted, 0.78)
    readonly property color insetColor: mix(theme.surfaceHigh, theme.background, 0.36)
    readonly property color accent: stableAccent(theme.primary)
    readonly property color ambientWarm: theme.secondary
    readonly property color ambientCool: theme.tertiary

    // Hyprland supplies diffusion behind this material; QML supplies tint,
    // depth and contrast. Keep one quiet translucent wash so blurred content
    // becomes color/liquidity instead of readable background detail.
    readonly property color neutralGlass: mix(theme.surfaceHigh, theme.background, 0.54)
    readonly property color shellFill: theme.alpha(neutralGlass, 0.72)
    readonly property color shellStroke: theme.alpha(theme.foreground, 0.105)

    function mix(a, b, amount) {
        const t = Math.max(0, Math.min(1, amount))
        return Qt.rgba(
            a.r * (1 - t) + b.r * t,
            a.g * (1 - t) + b.g * t,
            a.b * (1 - t) + b.b * t,
            a.a * (1 - t) + b.a * t
        )
    }

    function stableAccent(source) {
        const saturation = source.hsvSaturation
        if (saturation < 0.08)
            return mix(theme.foreground, theme.surfaceHigh, 0.38)
        const hue = source.hsvHue < 0 ? 0 : source.hsvHue
        return Qt.hsva(
            hue,
            Math.max(0.20, Math.min(0.62, saturation)),
            Math.max(0.62, Math.min(0.88, source.hsvValue)),
            1
        )
    }

    function goBack() {
        if (section === "wifi" && page !== "main") {
            wifi.cancelPendingConnection()
            if (page === "enterprise")
                enterpriseView.clearInteraction()
        }
        if (page === "main") {
            closeRequested()
            return
        }
        if (section === "bluetooth" && page === "forget") {
            page = "details"
            return
        }
        if (section === "bluetooth" && page === "pairing") {
            if (selectedBluetoothDevice)
                bluetooth.cancelPairing(selectedBluetoothDevice)
            page = "main"
            selectedBluetoothDevice = null
            return
        }
        page = "main"
        selectedNetwork = null
        selectedBluetoothDevice = null
    }

    function selectNetwork(network) {
        wifi.errorText = ""
        wifi.actionMessage = ""
        if (network.saved && String(network.profileUuid || "") !== "") {
            wifi.connectSaved(String(network.profileUuid))
            return
        }
        if (network.enterprise) {
            enterpriseView.clearInteraction()
            selectedNetwork = network
            page = "enterprise"
            return
        }
        if (network.secured) {
            selectedNetwork = network
            page = "password"
            return
        }
        wifi.connectNetwork(network.ssid, "", false)
    }

    function selectBluetoothDevice(device) {
        if (!device)
            return
        selectedBluetoothDevice = device
        page = "details"
    }

    function pairBluetoothDevice(device) {
        if (!device || bluetooth.busy)
            return
        selectedBluetoothDevice = device
        pairingStage = "Pairing…"
        page = "pairing"
        if (!bluetooth.pairDevice(device)) {
            page = "main"
            selectedBluetoothDevice = null
        }
    }

    function syncSelectedBluetoothDevice() {
        if (!selectedBluetoothDevice || !selectedBluetoothDevice.path)
            return
        const path = String(selectedBluetoothDevice.path)
        const sources = [bluetooth.pairedDevices || [], bluetooth.availableDevices || [], bluetooth.connectedDevices || []]
        for (let s = 0; s < sources.length; ++s) {
            for (let i = 0; i < sources[s].length; ++i) {
                if (String(sources[s][i].path || "") === path) {
                    selectedBluetoothDevice = sources[s][i]
                    return
                }
            }
        }
    }

    onShownChanged: {
        if (!shown) {
            wifi.cancelPendingConnection()
            enterpriseView.clearInteraction()
        }
        if (!shown && section === "bluetooth" && page === "pairing"
                && bluetooth.pairingActive && selectedBluetoothDevice) {
            bluetooth.cancelPairing(selectedBluetoothDevice)
            page = "main"
            selectedBluetoothDevice = null
        }
    }

    Keys.onEscapePressed: root.closeRequested()

    Connections {
        target: root.wifi
        function onActionMessageChanged() {
            if (root.section === "wifi" && root.wifi.actionMessage !== "" && root.page !== "main") {
                root.page = "main"
                root.selectedNetwork = null
            }
        }
        function onActionFinished(action, succeeded) {
            if (action === "connect-enterprise") {
                enterpriseView.clearInteraction()
                if (succeeded && root.section === "wifi") {
                    root.page = "main"
                    root.selectedNetwork = null
                }
            }
        }
        function onAvailableChanged() {
            if (root.section === "wifi" && !root.wifi.available && root.page === "enterprise") {
                root.wifi.cancelPendingConnection()
                enterpriseView.clearInteraction()
            }
        }
        function onWifiEnabledChanged() {
            if (root.section === "wifi" && !root.wifi.wifiEnabled && root.page !== "main") {
                root.page = "main"
                root.selectedNetwork = null
            }
        }
    }

    Connections {
        target: root.bluetooth

        function onBluetoothEnabledChanged() {
            if (root.section === "bluetooth" && !root.bluetooth.bluetoothEnabled && root.page !== "main") {
                root.page = "main"
                root.selectedBluetoothDevice = null
            }
        }
        function onPairedDevicesChanged() { root.syncSelectedBluetoothDevice() }
        function onAvailableDevicesChanged() { root.syncSelectedBluetoothDevice() }
        function onConnectedDevicesChanged() { root.syncSelectedBluetoothDevice() }

        function onActionSucceeded(action, devicePath) {
            if (root.section !== "bluetooth")
                return
            if (action === "pair" && root.page === "pairing" && root.selectedBluetoothDevice) {
                root.pairingStage = "Connecting…"
                if (!root.bluetooth.connectDevice(root.selectedBluetoothDevice))
                    root.page = "main"
                return
            }
            if (action === "connect") {
                if (root.page === "pairing")
                    root.page = "details"
                return
            }
            if (action === "disconnect")
                return
            if (action === "forget") {
                root.page = "main"
                root.selectedBluetoothDevice = null
            }
        }

        function onActionFailed(action, devicePath) {
            if (root.section === "bluetooth" && root.page === "pairing" && (action === "pair" || action === "connect")) {
                root.page = "main"
                root.selectedBluetoothDevice = null
            }
        }
    }

    Rectangle {
        id: shellMaterial
        visible: !root.edgePocket
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width + (root.edgePocket ? 28 : 0)
        radius: root.edgePocket ? 28 : 24
        antialiasing: true
        color: root.shellFill
        border.width: 1
        border.color: root.shellStroke

    }

    // A single software-rendered contour, with concave shoulders at the screen edge.
    // Only this bounded canvas is repainted during the reveal.
    Canvas {
        id: organicMaterial
        visible: root.edgePocket
        x: 0
        y: (root.height - root.maxPocketBody) / 2 - root.organicWing
        width: root.width
        height: root.maxPocketBody + 2 * root.organicWing
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        Connections {
            target: root
            function onRevealProgressChanged() { if (root.edgePocket) organicMaterial.requestPaint() }
            function onHeightChanged() { if (root.edgePocket) organicMaterial.requestPaint() }
            function onShellFillChanged() { organicMaterial.requestPaint() }
            function onShellStrokeChanged() { organicMaterial.requestPaint() }
            function onAccentChanged() { organicMaterial.requestPaint() }
            function onAmbientWarmChanged() { organicMaterial.requestPaint() }
            function onAmbientCoolChanged() { organicMaterial.requestPaint() }
            function onEdgePocketChanged() { organicMaterial.requestPaint() }
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            const p = Math.max(0, Math.min(1, root.revealProgress))
            if (p <= 0.001) return
            const w = width, h = height, wing = root.organicWing
            // Single reversible stretch-and-settle pulse, entirely inside the
            // existing carrier. Final geometry and content positions are unchanged.
            const phase = Math.max(0, Math.min(1, (p - 0.68) / 0.32))
            const tension = Math.pow(Math.sin(Math.PI * phase), 2)
            const extent = Math.min(w, w * p + 12 * tension)
            const left = w - extent
            const top = Math.max(0, wing + (root.maxPocketBody-root.height)/2 + Math.min(156, root.height * 0.35) * Math.pow(1-p, 1.8) - 16 * tension)
            const bottom = h - top
            const shoulder = Math.min(wing, extent * 0.35, top)
            const r = Math.min(34, extent * 0.36, (bottom-top)*0.45)
            ctx.beginPath()
            ctx.moveTo(w, top - shoulder)
            ctx.bezierCurveTo(w, top - shoulder * 0.38, w - shoulder * 0.38, top, w - shoulder, top)
            ctx.lineTo(left + r, top)
            ctx.quadraticCurveTo(left, top, left, top+r)
            ctx.lineTo(left, bottom-r)
            ctx.quadraticCurveTo(left, bottom, left+r, bottom)
            ctx.lineTo(w-shoulder, bottom)
            ctx.bezierCurveTo(w-shoulder*0.38, bottom, w, bottom+shoulder*0.38, w, bottom+shoulder)
            // Fill closes implicitly; stroke stays open so no line is painted against the physical edge.
            ctx.fillStyle = root.shellFill
            ctx.fill()
            // A stationary palette-derived ambient field, inside the same contour.
            // Real compositor blur remains visible underneath; no extra texture,
            // timer, shader, wallpaper capture or full-screen rendering surface.
            const bodyH = Math.max(1, bottom-top)
            const warm = ctx.createRadialGradient(w*0.10, top+bodyH*0.72, 0,
                                                  w*0.10, top+bodyH*0.72, w*0.83)
            warm.addColorStop(0, root.theme.alpha(root.ambientWarm, 0.20))
            warm.addColorStop(0.48, root.theme.alpha(root.ambientWarm, 0.085))
            warm.addColorStop(1, root.theme.alpha(root.ambientWarm, 0))
            ctx.fillStyle = warm
            ctx.fill()
            const cool = ctx.createRadialGradient(w*0.57, top+bodyH*0.28, 0,
                                                  w*0.57, top+bodyH*0.28, w*0.59)
            cool.addColorStop(0, root.theme.alpha(root.ambientCool, 0.12))
            cool.addColorStop(0.52, root.theme.alpha(root.accent, 0.055))
            cool.addColorStop(1, root.theme.alpha(root.ambientCool, 0))
            ctx.fillStyle = cool
            ctx.fill()
            ctx.strokeStyle = root.shellStroke
            ctx.lineWidth = 1
            ctx.stroke()
        }
    }

    // Prevent the full-screen outside-click catcher from receiving blank panel clicks.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onClicked: function(mouse) { mouse.accepted = true }
    }

    Item {
        id: header
        z: 2
        opacity: root.contentReveal
        transform: Translate {
            x: root.organicContentOffset
            y: root.edgePocket ? 0 : -14 * (1 - root.revealProgress)
        }
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 18
        height: 40

        Rectangle {
            visible: root.page !== "main"
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            radius: 10
            antialiasing: true
            color: backHover.containsMouse || backHover.activeFocus
                ? theme.alpha(theme.foreground, 0.045)
                : "transparent"

            Text {
                visible: !root.edgePocket
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -1
                text: "‹"
                color: root.textPrimary
                font.family: "Inter"
                font.pixelSize: 28
                font.weight: Font.Light
            }

            MahoSystemGlyph {
                anchors.centerIn: parent
                glyphColor: root.textPrimary
                visible: root.edgePocket
                symbol: "back"
                width: 17
                height: 17
            }

            MouseArea {
                id: backHover
                anchors.fill: parent
                hoverEnabled: true
                activeFocusOnTab: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.goBack()
                Keys.onReturnPressed: root.goBack()
                Keys.onSpacePressed: root.goBack()
            }
        }

        Item {
            id: sectionSelector
            visible: root.page === "main"
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: selectorRow.width
            height: 40

            Row {
                id: selectorRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Repeater {
                    id: selectorTabs
                    model: ["wifi", "bluetooth"]
                    delegate: Item {
                        required property string modelData
                        readonly property bool selected: root.section === modelData
                        width: labelRow.implicitWidth + 20
                        height: 40
                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 3
                            anchors.bottomMargin: 5
                            radius: 7
                            color: theme.alpha(theme.foreground, 0.045)
                            opacity: tabMouse.containsMouse || tabMouse.activeFocus ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                            border.width: tabMouse.activeFocus ? 1 : 0
                            border.color: theme.alpha(root.accent, 0.65)
                        }
                        Row {
                            id: labelRow
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -2
                            spacing: 7
                            MahoSystemGlyph {
                                width: 17; height: 17
                                anchors.verticalCenter: parent.verticalCenter
                                symbol: modelData
                                glyphColor: selected ? root.accent : root.textSecondary
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData === "wifi" ? "Wi-Fi" : "Bluetooth"
                                color: selected ? root.textPrimary : root.textSecondary
                                font.family: "Inter"; font.pixelSize: 14
                                font.weight: Font.Medium
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            activeFocusOnTab: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { if (!selected) root.sectionRequested(modelData) }
                            Keys.onReturnPressed: { if (!selected) root.sectionRequested(modelData) }
                            Keys.onSpacePressed: { if (!selected) root.sectionRequested(modelData) }
                        }
                    }
                }
            }

            Rectangle {
                readonly property Item activeTab: selectorTabs.count === 2
                    ? selectorTabs.itemAt(root.section === "wifi" ? 0 : 1) : null
                x: activeTab ? activeTab.x + (activeTab.width - width) / 2 : 0
                y: parent.height - 3
                width: 22; height: 2; radius: 1
                color: root.accent
                Behavior on x {
                    enabled: root.shown && sectionSelector.visible
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }
            }
        }

        Text {
            visible: root.page !== "main"
            anchors.centerIn: parent
            width: parent.width - 150
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.section === "bluetooth"
                ? (root.page === "details" && root.selectedBluetoothDevice
                    ? "Device Details"
                    : root.page === "forget" ? "Forget Device" : "Bluetooth")
                : root.page === "main" ? "Wi-Fi"
                    : root.page === "password" ? "Join Network"
                    : root.page === "enterprise" ? "Enterprise Wi-Fi"
                    : root.page === "manual" ? "Other Network"
                    : "Network Details"
            color: root.textPrimary
            font.family: "Inter"
            font.pixelSize: 18
            font.weight: Font.DemiBold
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Item {
                id: wifiToggleTrack
                visible: root.page === "main"
                readonly property bool isBluetooth: root.section === "bluetooth"
                readonly property bool powered: isBluetooth ? root.bluetooth.bluetoothEnabled : root.wifi.wifiEnabled
                readonly property bool actionable: isBluetooth
                    ? root.bluetooth.available && root.bluetooth.powerActionable && !root.bluetooth.busy
                    : root.wifi.available && !root.wifi.busy
                function toggle() {
                    if (!actionable) return
                    if (isBluetooth) root.bluetooth.setBluetoothEnabled(!powered)
                    else root.wifi.setWifiEnabled(!powered)
                }
                width: visible ? 46 : 0
                height: 32
                opacity: actionable ? 1 : 0.48

                // One flat track and one solid thumb. No stacked translucent
                // outlines or shadow circles at fractional display scale.
                Rectangle {
                    id: togglePill
                    anchors.centerIn: parent
                    width: 38
                    height: 22
                    radius: 11
                    antialiasing: true
                    color: wifiToggleTrack.powered
                        ? theme.alpha(root.accent, toggleHover.containsMouse ? 0.93 : 0.80)
                        : theme.alpha(root.textSecondary, toggleHover.containsMouse ? 0.32 : 0.22)
                    border.width: toggleHover.activeFocus ? 1 : 0
                    border.color: theme.foreground
                    Behavior on color { ColorAnimation { duration: 140 } }

                    Rectangle {
                        width: 16
                        height: 16
                        radius: 8
                        antialiasing: true
                        anchors.verticalCenter: parent.verticalCenter
                        x: wifiToggleTrack.powered ? parent.width - width - 3 : 3
                        color: wifiToggleTrack.powered ? theme.foreground : theme.alpha(theme.foreground, 0.76)
                        Behavior on x { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                    }
                }

                MouseArea {
                    id: toggleHover
                    anchors.fill: parent
                    enabled: wifiToggleTrack.actionable
                    hoverEnabled: true
                    activeFocusOnTab: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: wifiToggleTrack.toggle()
                    Keys.onReturnPressed: wifiToggleTrack.toggle()
                    Keys.onSpacePressed: wifiToggleTrack.toggle()
                }
            }

            Rectangle {
                width: 32
                height: 32
                radius: 10
                antialiasing: true
                color: closeHover.containsMouse || closeHover.activeFocus
                    ? theme.alpha(theme.foreground, 0.045)
                    : "transparent"

                Text {
                    visible: !root.edgePocket
                    anchors.centerIn: parent
                    text: "×"
                    color: theme.alpha(root.textSecondary, 0.88)
                    font.family: "Inter"
                    font.pixelSize: 20
                }

                MahoSystemGlyph {
                    anchors.centerIn: parent
                    glyphColor: theme.alpha(root.textSecondary, 0.88)
                    visible: root.edgePocket
                    symbol: "close"
                    width: 15
                    height: 15
                }

                MouseArea {
                    id: closeHover
                    anchors.fill: parent
                    hoverEnabled: true
                    activeFocusOnTab: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                    Keys.onReturnPressed: root.closeRequested()
                    Keys.onSpacePressed: root.closeRequested()
                }
            }
        }
    }

    Item {
        id: body
        clip: root.edgePocket
        z: 2
        opacity: root.contentReveal
        transform: Translate {
            x: root.organicContentOffset
            y: root.edgePocket ? 0 : -14 * (1 - root.revealProgress)
        }
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 12
        anchors.bottomMargin: 18

        MahoLinkMain {
            id: mainView
            anchors.fill: parent
            readonly property bool activePage: root.section === "wifi" && root.page === "main"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown && root.edgePocket
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            wifi: root.wifi
            onNetworkSelected: function(network) { root.selectNetwork(network) }
            onDetailsRequested: function(network) {
                root.selectedNetwork = network
                root.page = "details"
            }
            onManualRequested: root.page = "manual"
        }

        MahoLinkPassword {
            anchors.fill: parent
            readonly property bool activePage: root.section === "wifi" && root.page === "password"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown && root.edgePocket
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            wifi: root.wifi
            network: root.selectedNetwork || ({"ssid": "Wi-Fi"})
            onBackRequested: root.goBack()
        }

        MahoLinkEnterprise {
            id: enterpriseView
            anchors.fill: parent
            visible: root.section === "wifi" && root.page === "enterprise"
            chrome: root
            wifi: root.wifi
            network: root.selectedNetwork || ({"ssid": "Enterprise Wi-Fi", "enterprise": true})
            onBackRequested: root.goBack()
        }

        MahoLinkManual {
            anchors.fill: parent
            readonly property bool activePage: root.section === "wifi" && root.page === "manual"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown && root.edgePocket
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            wifi: root.wifi
            onBackRequested: root.goBack()
        }

        MahoLinkDetails {
            anchors.fill: parent
            readonly property bool activePage: root.section === "wifi" && root.page === "details"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown && root.edgePocket
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            wifi: root.wifi
            network: root.selectedNetwork || root.wifi.currentNetwork || ({"ssid": "Wi-Fi"})
            onBackRequested: root.goBack()
        }

        BluetoothMain {
            id: bluetoothMain
            anchors.fill: parent
            readonly property bool activePage: root.section === "bluetooth" && root.page === "main"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            bluetooth: root.bluetooth
            onDetailsRequested: function(device) { root.selectBluetoothDevice(device) }
            onPairRequested: function(device) { root.pairBluetoothDevice(device) }
        }

        BluetoothPairing {
            id: bluetoothPairing
            anchors.fill: parent
            readonly property bool activePage: root.section === "bluetooth" && root.page === "pairing"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            bluetooth: root.bluetooth
            device: root.selectedBluetoothDevice || ({"name": "Bluetooth Device"})
            stage: root.pairingStage
            onCancelRequested: {
                root.page = "main"
                root.selectedBluetoothDevice = null
            }
        }

        BluetoothDetails {
            id: bluetoothDetails
            anchors.fill: parent
            readonly property bool activePage: root.section === "bluetooth" && root.page === "details"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            bluetooth: root.bluetooth
            // Display-only snapshot: keep the outgoing page's last real device
            // through its fade. The active selection is still cleared immediately
            // and this page is disabled as soon as navigation leaves it.
            device: ({"name": "Bluetooth Device", "type": "Bluetooth Device"})
            Binding {
                target: bluetoothDetails
                property: "device"
                value: root.selectedBluetoothDevice || ({"name": "Bluetooth Device", "type": "Bluetooth Device"})
                when: bluetoothDetails.activePage
                restoreMode: Binding.RestoreNone
            }
            onForgetRequested: root.page = "forget"
        }

        BluetoothForgetConfirmation {
            id: bluetoothForget
            anchors.fill: parent
            readonly property bool activePage: root.section === "bluetooth" && root.page === "forget"
            enabled: activePage
            visible: activePage || opacity > 0.001
            opacity: activePage ? 1 : 0
            Behavior on opacity {
                enabled: root.shown
                NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
            }
            chrome: root
            bluetooth: root.bluetooth
            device: root.selectedBluetoothDevice || ({"name": "Bluetooth Device"})
            onCancelRequested: root.page = "details"
            onConfirmed: root.bluetooth.forgetDevice(root.selectedBluetoothDevice)
        }
    }

    Rectangle {
        z: 5
        opacity: root.contentReveal
        transform: Translate {
            x: root.organicContentOffset
            y: root.edgePocket ? 0 : -14 * (1 - root.revealProgress)
        }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 14
        width: Math.min(parent.width - 48, statusText.implicitWidth + 28)
        height: 34
        radius: 17
        antialiasing: true
        visible: statusText.text !== ""
        color: theme.alpha(root.statusError !== "" ? theme.error : root.accent, 0.15)
        border.width: 1
        border.color: theme.alpha(root.statusError !== "" ? theme.error : root.accent, 0.18)

        Text {
            id: statusText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, root.width - 72)
            elide: Text.ElideRight
            text: root.statusError !== "" ? root.statusError
                : root.section === "bluetooth" && root.page === "main"
                    && (root.statusMessage === "Looking for nearby devices…" || root.statusMessage === "Discovery stopped.")
                    ? "" : root.statusMessage
            color: root.statusError !== "" ? theme.error : root.textPrimary
            font.family: "Inter"
            font.pixelSize: 11
        }
    }
}
