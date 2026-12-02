import QtQuick
import QtQuick.Controls

Item {
    id: center

    required property var theme
    required property var historyModel
    required property var identityResolver
    required property real availableHeight
    property bool adaptiveQuiet: false
    property string adaptiveContext: ""
    property bool shown: false
    property date timeReference: new Date()
    property string openMenuId: ""
    property bool controlMenuOpen: false

    signal closeRequested()
    signal adaptiveQuietStopRequested()

    width: 486
    height: Math.min(maxBodyHeight, targetHeight)
    Behavior on height { NumberAnimation { duration: 255; easing.type: Easing.OutCubic } }
    property real organicWing: 44
    property real revealProgress: shown ? 1 : 0
    readonly property real contentReveal: Math.max(0, Math.min(1, (revealProgress - 0.55) / 0.40))
    readonly property color shellFill: theme.alpha(theme.mix(theme.surfaceHigh, theme.background, 0.54), 0.72)
    readonly property color shellStroke: theme.alpha(theme.foreground, 0.105)
    readonly property color ambientWarm: theme.secondary
    readonly property color ambientCool: theme.tertiary
    readonly property color accent: theme.accent
    focus: shown
    opacity: Math.min(1, revealProgress * 5)
    Behavior on revealProgress {
        NumberAnimation {
            duration: center.shown ? 380 : 235
            easing.type: center.shown ? Easing.OutQuad : Easing.InQuad
        }
    }

    readonly property string focusContext: adaptiveContext.length > 0 ? adaptiveContext : historyModel.heldContext
    readonly property bool deliveryRestricted: historyModel.dndEnabled || adaptiveQuiet
    readonly property bool historyScrollbarDragging: historyScrollBar.pressed
    property string page: "main"
    property string tab: "recent"
    property var selectedEntry: null
    property string confirmation: ""
    readonly property var filteredEntries: historyModel.groupedEntries.filter(function(e) {
        return Boolean(e.held) === (center.tab === "held")
    })
    readonly property int visibleCount: filteredEntries.length
    readonly property real maxBodyHeight: Math.min(820, Math.max(1, availableHeight - 112))
    readonly property real targetHeight: page !== "main"
        ? Math.max(260, Math.min(maxBodyHeight, 116 + subcontent.implicitHeight))
        : Math.max(340, Math.min(maxBodyHeight, 204 + visibleCount * 108))
    function dismissMenus() {
        openMenuId = ""
        controlMenuOpen = false
    }
    function navigate(destination) {
        dismissMenus()
        page = destination
        forceActiveFocus()
    }
    function switchTab(value) {
        if (tab === value) return
        tab = value
        resetWheel()
        historyList.currentIndex = -1
        historyList.positionViewAtBeginning()
    }
    function selectEntry(entry) {
        if (!entry) return
        selectedEntry = Object.assign({}, entry)
        navigate("entry")
    }
    function back() {
        if (page === "confirm") navigate(confirmation === "reset" ? "rules" : "settings")
        else if (page === "rules") navigate("settings")
        else if (page === "entryRules") navigate("entry")
        else if (page !== "main") navigate("main")
        else closeRequested()
    }
    function resetView() {
        page = "main"; tab = "recent"; selectedEntry = null; confirmation = ""
        dismissMenus()
    }

    property double lastWheelTime: 0
    property real wheelGain: 1
    property int wheelDirection: 0
    function wheelDistance(delta, now) {
        const direction = delta > 0 ? 1 : -1
        const elapsed = now - lastWheelTime
        if (direction !== wheelDirection || elapsed > 220 || elapsed < 0)
            wheelGain = 1
        else wheelGain = Math.min(5, wheelGain + (elapsed < 75 ? .85 : .35))
        lastWheelTime = now
        wheelDirection = direction
        return Math.max(-800, Math.min(800, delta / 120 * 96 * wheelGain))
    }
    function resetWheel() { lastWheelTime = 0; wheelGain = 1; wheelDirection = 0 }
    function clampHistoryScroll() {
        if (!historyList)
            return
        const minimum = Number.isFinite(historyList.originY) ? historyList.originY : 0
        const maximum = Math.max(minimum, minimum + historyList.contentHeight - historyList.height)
        const bounded = Math.max(minimum, Math.min(maximum, historyList.contentY))
        if (Math.abs(historyList.contentY - bounded) > 0.5)
            historyList.contentY = bounded
    }

    function relativeTimestamp(timestamp) {
        const ageSeconds = Math.max(0, Math.floor((timeReference.getTime() - Number(timestamp)) / 1000))
        if (ageSeconds < 45)
            return "now"
        if (ageSeconds < 3600)
            return String(Math.floor(ageSeconds / 60)) + "m ago"
        if (ageSeconds < 86400)
            return String(Math.floor(ageSeconds / 3600)) + "h ago"
        return Qt.formatDate(new Date(Number(timestamp)), "MMM d")
    }

    function selectOffset(offset) {
        if (historyList.count <= 0)
            return
        historyList.currentIndex = Math.max(0, Math.min(historyList.count - 1, historyList.currentIndex + offset))
        historyList.positionViewAtIndex(historyList.currentIndex, ListView.Contain)
        openMenuId = ""
    }

    Keys.onEscapePressed: center.back()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_D) {
            historyModel.toggleDnd()
            event.accepted = true
        } else if (page === "main" && event.key === Qt.Key_R) {
            historyModel.markAllRead()
            event.accepted = true
        } else if (page === "main" && event.key === Qt.Key_Delete) {
            confirmation = "clear"; navigate("confirm")
            event.accepted = true
        } else if (page === "main" && (event.key === Qt.Key_Down || event.key === Qt.Key_J)) {
            selectOffset(1); event.accepted = true
        } else if (page === "main" && (event.key === Qt.Key_Up || event.key === Qt.Key_K)) {
            selectOffset(-1); event.accepted = true
        } else if (page === "main" && (event.key === Qt.Key_Return || event.key === Qt.Key_Space)
                   && historyList.currentItem && historyList.currentItem.entry) {
            selectEntry(historyList.currentItem.entry); event.accepted = true
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: center.shown
        onTriggered: center.timeReference = new Date()
    }

    Canvas {
        id: organicMaterial
        visible: true
        x: 0
        y: (center.height-center.maxBodyHeight)/2-center.organicWing
        width: center.width
        height: center.maxBodyHeight + 2 * center.organicWing
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        Connections {
            target: center
            function onRevealProgressChanged() { organicMaterial.requestPaint() }
            function onHeightChanged() { organicMaterial.requestPaint() }
            function onShellFillChanged() { organicMaterial.requestPaint() }
            function onShellStrokeChanged() { organicMaterial.requestPaint() }
            function onAccentChanged() { organicMaterial.requestPaint() }
            function onAmbientWarmChanged() { organicMaterial.requestPaint() }
            function onAmbientCoolChanged() { organicMaterial.requestPaint() }
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            const p = Math.max(0, Math.min(1, center.revealProgress))
            if (p <= 0.001) return
            const w = width, h = height, wing = center.organicWing
            // Single reversible stretch-and-settle pulse, entirely inside the
            // existing carrier. Final geometry and content positions are unchanged.
            const phase = Math.max(0, Math.min(1, (p - 0.68) / 0.32))
            const tension = Math.pow(Math.sin(Math.PI * phase), 2)
            const extent = Math.min(w, w * p + 12 * tension)
            // Mirror the approved right-edge material about the carrier center.
            ctx.translate(w, 0)
            ctx.scale(-1, 1)
            const left = w - extent
            const top = Math.max(0, wing + (center.maxBodyHeight-center.height)/2 + Math.min(156, center.height * 0.35) * Math.pow(1-p, 1.8) - 16 * tension)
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
            ctx.fillStyle = center.shellFill
            ctx.fill()
            // A stationary palette-derived ambient field, inside the same contour.
            // Real compositor blur remains visible underneath; no extra texture,
            // timer, shader, wallpaper capture or full-screen rendering surface.
            const bodyH = Math.max(1, bottom-top)
            const warm = ctx.createRadialGradient(w*0.10, top+bodyH*0.72, 0,
                                                  w*0.10, top+bodyH*0.72, w*0.83)
            warm.addColorStop(0, center.theme.alpha(center.ambientWarm, 0.20))
            warm.addColorStop(0.48, center.theme.alpha(center.ambientWarm, 0.085))
            warm.addColorStop(1, center.theme.alpha(center.ambientWarm, 0))
            ctx.fillStyle = warm
            ctx.fill()
            const cool = ctx.createRadialGradient(w*0.57, top+bodyH*0.28, 0,
                                                  w*0.57, top+bodyH*0.28, w*0.59)
            cool.addColorStop(0, center.theme.alpha(center.ambientCool, 0.12))
            cool.addColorStop(0.52, center.theme.alpha(center.accent, 0.055))
            cool.addColorStop(1, center.theme.alpha(center.ambientCool, 0))
            ctx.fillStyle = cool
            ctx.fill()
            ctx.strokeStyle = center.shellStroke
            ctx.lineWidth = 1
            ctx.stroke()
        }
    }

    Item {
        id: material
        anchors.fill: parent
        anchors.margins: 20
        clip: true
        enabled: center.shown
        opacity: center.contentReveal
        transform: Translate { x: -(1-center.revealProgress)*center.width }

        Item {
            id: header
            width: parent.width; height: 44
            Action {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                visible: center.page !== "main"
                width: 34; symbol: "back"; label: ""
                onTriggered: center.back()
            }
            Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: center.page === "main" ? 0 : 44
                anchors.rightMargin: center.page === "main" ? 78 : 44
                horizontalAlignment: center.page === "main" ? Text.AlignLeft : Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
                text: center.page === "settings" ? "Notification settings"
                    : center.page === "rules" ? "App rules"
                    : center.page === "entry" ? "Notification"
                    : center.page === "entryRules" ? "App delivery"
                    : center.page === "confirm" ? "Confirm" : "Notifications"
                color: theme.textPrimary; font.family: "Inter"
                font.pixelSize: center.page === "main" ? 20 : 18; font.weight: Font.DemiBold; elide: Text.ElideRight
            }
            Action {
                id: close
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 32; symbol: "close"; label: ""
                onTriggered: center.closeRequested()
            }
            Action {
                anchors.right: close.left; anchors.rightMargin: 5
                anchors.verticalCenter: parent.verticalCenter
                visible: center.page === "main"
                width: 34; symbol: "settings"; label: ""
                onTriggered: center.navigate("settings")
            }
        }
        Item {
            id: pages
            anchors.top: header.bottom; anchors.topMargin: 12
            anchors.bottom: parent.bottom
            width: parent.width
            Item {
                id: mainPage
                anchors.fill: parent
                enabled: center.page === "main"
                visible: enabled || opacity > 0.001
                opacity: enabled ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                Item {
                    id: dndRow
                    width: parent.width; height: 62
                    MahoSystemGlyph {
                        anchors.left: parent.left; anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22; symbol: "moon"
                        glyphColor: historyModel.dndEnabled ? theme.accent : theme.textSecondary
                    }
                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 46
                        anchors.right: toggle.left; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter; spacing: 3
                        Text {
                            width: parent.width; text: "Do Not Disturb"
                            color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 15; font.weight: Font.Medium
                        }
                        Text {
                            width: parent.width
                            text: historyModel.dndEnabled ? "Notifications silenced"
                                : center.adaptiveQuiet ? "Adaptive Focus is active" : "Notifications allowed"
                            color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11; elide: Text.ElideRight
                        }
                    }
                    Item {
                        id: toggle
                        anchors.right: parent.right; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 46; height: 36
                        Rectangle {
                            anchors.centerIn: parent
                            width: 38; height: 22; radius: 11
                            color: historyModel.dndEnabled ? theme.alpha(theme.accent, .80) : theme.alpha(theme.foreground,.22)
                            border.width: toggleHit.activeFocus ? 1 : 0; border.color: theme.foreground
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Rectangle {
                                width: 16; height: 16; radius: 8
                                anchors.verticalCenter: parent.verticalCenter
                                x: historyModel.dndEnabled ? 19 : 3
                                color: theme.foreground
                                Behavior on x { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                            }
                        }
                        MouseArea {
                            id: toggleHit
                            anchors.fill: parent; hoverEnabled: true; activeFocusOnTab: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: historyModel.toggleDnd()
                            Keys.onSpacePressed: event => { historyModel.toggleDnd(); event.accepted = true }
                            Keys.onReturnPressed: event => { historyModel.toggleDnd(); event.accepted = true }
                        }
                    }
                }
                Item {
                    id: tabs
                    anchors.top: dndRow.bottom; anchors.topMargin: 12
                    width: parent.width; height: 40
                    Row {
                        id: tabRow
                        spacing: 10
                        Repeater {
                            id: tabRepeater
                            model: ["recent","held"]
                            delegate: Item {
                                required property string modelData
                                width: tabText.implicitWidth + 18; height: 38
                                Text {
                                    id: tabText
                                    anchors.centerIn: parent
                                    text: modelData === "recent" ? "Recent" : "Held ("+historyModel.heldCount+")"
                                    font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium
                                    color: center.tab === modelData ? theme.textPrimary : theme.textSecondary
                                }
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true; activeFocusOnTab: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: center.switchTab(modelData)
                                    Keys.onReturnPressed: center.switchTab(modelData)
                                    Keys.onSpacePressed: center.switchTab(modelData)
                                }
                            }
                        }
                    }
                    Rectangle {
                        readonly property Item activeTab: tabRepeater.itemAt(center.tab === "recent" ? 0 : 1)
                        x: activeTab ? activeTab.x + (activeTab.width-width)/2 : 0
                        y: 36; width: 22; height: 2; radius: 1; color: theme.accent
                        Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    }
                    Item {
                        id: bulkAction
                        anchors.right: parent.right; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: bulkLabel.implicitWidth + 12; height: parent.height
                        enabled: center.tab === "held" ? historyModel.heldCount > 0 : historyModel.unreadCount > 0
                        opacity: enabled ? 1 : .48
                        function trigger() {
                            if (!enabled) return
                            if (center.tab === "held") {
                                historyModel.releaseAllHeld()
                                center.switchTab("recent")
                            } else historyModel.markAllRead()
                        }
                        Text {
                            id: bulkLabel
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: center.tab === "held" ? "Move all to Recent" : "Mark all read"
                            color: bulkHit.containsMouse || bulkHit.activeFocus
                                ? theme.mix(theme.accent, theme.foreground, .52) : theme.accent
                            font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium
                            Behavior on color { ColorAnimation { duration: 95 } }
                        }
                        MouseArea {
                            id: bulkHit; anchors.fill: parent; hoverEnabled: true; activeFocusOnTab: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bulkAction.trigger()
                            Keys.onReturnPressed: event => { bulkAction.trigger(); event.accepted = true }
                            Keys.onSpacePressed: event => { bulkAction.trigger(); event.accepted = true }
                        }
                    }
                }
                Rectangle {
                    anchors.top: tabs.bottom; anchors.topMargin: 4
                    width: parent.width; height: 1; color: theme.divider
                }
                ListView {
                    id: historyList
                    anchors.top: tabs.bottom; anchors.topMargin: 12
                    anchors.bottom: parent.bottom; width: parent.width
                    clip: true; spacing: 3; reuseItems: true; cacheBuffer: 250
                    boundsBehavior: Flickable.StopAtBounds
                    keyNavigationEnabled: true
                    model: center.filteredEntries
                    visible: historyModel.loaded && count > 0
                    onContentHeightChanged: Qt.callLater(center.clampHistoryScroll)
                    onHeightChanged: Qt.callLater(center.clampHistoryScroll)
                    onCountChanged: Qt.callLater(center.clampHistoryScroll)
                    ScrollBar.vertical: NotifyScrollBar {
                        id: historyScrollBar
                        theme: center.theme; viewMoving: historyList.moving
                        onPressedChanged: { if (pressed) historyList.cancelFlick() }
                    }
                    WheelHandler {
                        target: null
                        acceptedDevices: PointerDevice.Mouse
                        blocking: true
                        onWheel: event => {
                            if (event.angleDelta.y === 0 || event.pixelDelta.y !== 0) {
                                event.accepted = false
                                return
                            }
                            historyList.cancelFlick()
                            const delta = center.wheelDistance(event.angleDelta.y, Date.now())
                            const minY = historyList.originY
                            const maxY = Math.max(minY, minY + historyList.contentHeight-historyList.height)
                            historyList.contentY = Math.max(minY, Math.min(maxY, historyList.contentY-delta))
                            historyScrollBar.noteActivity()
                            event.accepted = true
                        }
                    }
                    delegate: HistoryRow {
                        required property var modelData
                        required property int index
                        width: historyList.width
                        enabled: mainPage.enabled && !center.historyScrollbarDragging
                        theme: center.theme; identityResolver: center.identityResolver; controller: center
                        entry: modelData
                        relativeTimestamp: center.relativeTimestamp(modelData.timestamp)
                        onActivated: { historyList.currentIndex = index; center.selectEntry(modelData) }
                        onMenuToggleRequested: entryId => center.selectEntry(modelData)
                    }
                }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: tabs.bottom; anchors.topMargin: 38
                    width: parent.width; spacing: 7
                    visible: !historyModel.loaded || historyList.count === 0
                    MahoSystemGlyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 32; height: 32; symbol: "bell"; glyphColor: theme.textSecondary
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: !historyModel.loaded ? "Loading notifications…" : center.tab === "held" ? "Nothing held" : "All clear"
                        color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 14
                    }
                }
            }
            Flickable {
                id: subPage
                anchors.fill: parent; clip: true
                enabled: center.page === "settings" || center.page === "rules" || center.page === "confirm" || center.page === "entry" || center.page === "entryRules"
                visible: enabled || opacity > .001; opacity: enabled ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                contentWidth: width; contentHeight: subcontent.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                onEnabledChanged: { if (enabled) contentY = 0 }
                Connections {
                    target: center
                    function onPageChanged() { if (subPage.enabled) subPage.contentY = 0 }
                }
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Column {
                    id: subcontent
                    width: parent.width; spacing: 8
                    Column {
                        width: parent.width; spacing: 12; visible: center.page === "settings"
                        Item {
                            width: parent.width; height: 54
                            MahoSystemGlyph {
                                anchors.left: parent.left; anchors.leftMargin: 11
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20; symbol: "moon"
                                glyphColor: center.adaptiveQuiet ? theme.accent : theme.textSecondary
                            }
                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 48
                                anchors.right: focusState.left; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                Text { text: "Adaptive Focus"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 14; font.weight: Font.Medium }
                                Text { width: parent.width; text: center.adaptiveQuiet ? "Pausing interruptions" : "Automatic interruption control"; elide: Text.ElideRight; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11 }
                            }
                            Text {
                                id: focusState
                                anchors.right: parent.right; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: center.adaptiveQuiet ? "Active" : "Inactive"
                                color: center.adaptiveQuiet ? theme.accent : theme.textSecondary
                                font.family: "Inter"; font.pixelSize: 12
                            }
                        }
                        Action {
                            width: parent.width; label: "Stop Adaptive Focus"; accent: true
                            visible: center.adaptiveQuiet
                            onTriggered: center.adaptiveQuietStopRequested()
                        }
                        Rectangle { width: parent.width; height: 1; color: theme.divider }
                        Action {
                            width: parent.width; height: 54; label: "App rules"; symbol: "next"; leadingSymbol: "settings"; alignedIcon: true
                            subtitle: "Manage notification delivery by app"
                            trailing: String(historyModel.policyCount)
                            onTriggered: center.navigate("rules")
                        }
                        Item { width: 1; height: 2 }
                        Action {
                            width: parent.width; height: 44; label: "Clear read history"; symbol: "trash"; alignedIcon: true
                            destructive: true
                            trailing: String(Math.max(0, historyModel.retainedCount-historyModel.unreadCount))
                            enabled: historyModel.retainedCount > historyModel.unreadCount
                            onTriggered: { center.confirmation = "clear"; center.navigate("confirm") }
                        }
                    }
                    Column {
                        width: parent.width; spacing: 8; visible: center.page === "rules"
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: "Manage which apps can interrupt you. Choose a notification to set its app rule."
                            color: theme.textSecondary; font.pixelSize: 12
                        }
                        Repeater {
                            model: Object.keys(historyModel.appPolicies)
                            delegate: Action {
                                required property string modelData
                                width: subcontent.width
                                label: "Remove " + modelData + " (" + center.modeLabel(historyModel.appPolicies[modelData]) + ")"
                                symbol: "close"
                                onTriggered: historyModel.setAppPolicy(modelData, "")
                            }
                        }
                        Text { visible: historyModel.policyCount === 0; text: "No custom rules"; color: theme.textSecondary; font.pixelSize: 12 }
                        Action {
                            width: parent.width; label: "Reset all app rules"; accent: true
                            enabled: historyModel.policyCount > 0
                            onTriggered: { center.confirmation = "reset"; center.navigate("confirm") }
                        }
                    }
                    Column {
                        width: parent.width; spacing: 16; visible: center.page === "confirm"
                        Text {
                            width: parent.width-16; x: 8; wrapMode: Text.WordWrap
                            font.family: "Inter"; font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.textPrimary
                            text: center.confirmation === "reset" ? "Reset all app rules?" : "Clear read history?"
                        }
                        Text {
                            width: parent.width-16; x: 8; wrapMode: Text.WordWrap
                            font.family: "Inter"; font.pixelSize: 12; color: theme.textSecondary
                            text: center.confirmation === "reset" ? "Apps will return to automatic delivery." : "Read notifications will be removed. Unread notifications will stay."
                        }
                        Row {
                            width: parent.width; spacing: 10
                            Action { width: (parent.width-10)/2; height: 42; label: "Cancel"; centered: true; onTriggered: center.back() }
                            Action {
                                width: (parent.width-10)/2; height: 42
                                label: center.confirmation === "reset" ? "Reset rules" : "Clear history"
                                destructive: true; centered: true
                                onTriggered: {
                                    if (center.confirmation === "reset") { historyModel.clearAppPolicies(); center.navigate("rules") }
                                    else { historyModel.clearReadHistory(); center.navigate("settings") }
                                }
                            }
                        }
                    }
                    Column {
                        width: parent.width; spacing: 16; visible: center.page === "entry"
                        Item {
                            width: parent.width; height: Math.max(44, identityText.implicitHeight)
                            AppIcon {
                                anchors.left: parent.left; anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                theme: center.theme; identityResolver: center.identityResolver
                                entry: center.selectedEntry || ({})
                                iconSize: 38; cornerRadius: 9
                                backgroundColor: theme.alpha(theme.accent,0.10); foregroundColor: theme.accent
                            }
                            Column {
                                id: identityText
                                anchors.left: parent.left; anchors.leftMargin: 58
                                anchors.right: parent.right; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Item {
                                    width: parent.width; height: 15
                                    Text {
                                        anchors.left: parent.left; anchors.right: entryTime.left; anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: center.selectedEntry ? String(center.selectedEntry.appName || "Notification") : ""
                                        textFormat: Text.PlainText; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11; elide: Text.ElideRight
                                    }
                                    Text {
                                        id: entryTime
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        text: center.selectedEntry ? center.relativeTimestamp(center.selectedEntry.timestamp) : ""
                                        color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10
                                    }
                                }
                                Text {
                                    width: parent.width; text: center.selectedEntry ? String(center.selectedEntry.summary || "Notification") : ""
                                    color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 16; font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap; textFormat: Text.PlainText
                                }
                            }
                        }
                        Text {
                            width: parent.width-16; x: 8
                            text: center.selectedEntry ? String(center.selectedEntry.body || "") : ""
                            visible: text.length > 0; wrapMode: Text.Wrap; textFormat: Text.PlainText
                            color: theme.textBody; font.family: "Inter"; font.pixelSize: 14
                        }
                        Text {
                            width: parent.width-16; x: 8; wrapMode: Text.Wrap; textFormat: Text.PlainText
                            text: center.selectedEntry && center.selectedEntry.held ? "Held: " + String(center.selectedEntry.holdReason || "Delivery delayed") : ""
                            visible: text.length > 0; color: theme.textSecondary; font.pixelSize: 11
                        }
                        Row {
                            width: parent.width; spacing: 10
                            Action {
                                width: (parent.width-10)/2; height: 40; label: "Mark as read"; centered: true
                                enabled: center.selectedEntry !== null
                                onTriggered: { historyModel.markEntryRead(String(center.selectedEntry.id)); center.navigate("main") }
                            }
                            Action {
                                width: (parent.width-10)/2; height: 40; label: "Open app"; primary: true; centered: true
                                enabled: center.selectedEntry !== null
                                onTriggered: { if (historyModel.activateEntry(String(center.selectedEntry.id))) center.closeRequested() }
                            }
                        }
                        Rectangle { width: parent.width; height: 1; color: theme.divider }
                        Action {
                            width: parent.width; height: 42; label: "App delivery settings"; symbol: "next"
                            enabled: center.selectedEntry !== null && Boolean(center.selectedEntry.appKey)
                            onTriggered: center.navigate("entryRules")
                        }
                    }
                    Column {
                        width: parent.width; spacing: 12; visible: center.page === "entryRules"
                        Item {
                            width: parent.width; height: 46
                            AppIcon {
                                anchors.left: parent.left; anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                theme: center.theme; identityResolver: center.identityResolver
                                entry: center.selectedEntry || ({})
                                iconSize: 36; cornerRadius: 9
                                backgroundColor: theme.alpha(theme.accent,0.10); foregroundColor: theme.accent
                            }
                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 56
                                anchors.right: parent.right; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                Text {
                                    width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                                    text: center.selectedEntry ? String(center.selectedEntry.appName || "This app") : ""
                                    color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 17; font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width; text: "Future notifications"
                                    color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11
                                }
                            }
                        }
                        Column {
                            width: parent.width; spacing: 0
                            Repeater {
                                model: [{key:"", label:"Automatic", description:"Follow Do Not Disturb and Adaptive Focus"},
                                        {key:"always-show", label:"Always show", description:"Allow popups even during Do Not Disturb"},
                                        {key:"hold-gaming", label:"Hold during gaming", description:"Save notifications while gaming"},
                                        {key:"history-only", label:"History only", description:"Save notifications without popups"}]
                                delegate: Item {
                                    required property var modelData
                                    required property int index
                                    readonly property bool chosen: center.selectedEntry !== null && historyModel.policyForKey(center.selectedEntry.appKey) === modelData.key
                                    width: parent.width; height: 56
                                    Rectangle {
                                        anchors.fill: parent; radius: 9
                                        color: preferenceHit.containsMouse || preferenceHit.activeFocus ? theme.alpha(theme.foreground,.065) : "transparent"
                                        border.width: preferenceHit.activeFocus ? 1 : 0; border.color: theme.accent
                                    }
                                    Column {
                                        anchors.left: parent.left; anchors.leftMargin: 8
                                        anchors.right: radio.left; anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                        Text {
                                            width: parent.width; text: modelData.label
                                            color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium
                                        }
                                        Text {
                                            width: parent.width; text: modelData.description
                                            color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11; elide: Text.ElideRight
                                        }
                                    }
                                    Rectangle {
                                        id: radio
                                        anchors.right: parent.right; anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 17; height: 17; radius: 8.5
                                        color: "transparent"; border.width: 1.5
                                        border.color: chosen ? theme.accent : theme.textSecondary
                                        Rectangle {
                                            anchors.centerIn: parent
                                            visible: chosen; width: 9; height: 9; radius: 4.5; color: theme.accent
                                        }
                                    }
                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        anchors.left: parent.left; anchors.leftMargin: 8
                                        anchors.right: parent.right; anchors.rightMargin: 8
                                        height: 1; color: theme.divider; visible: index < 3
                                    }
                                    MouseArea {
                                        id: preferenceHit
                                        anchors.fill: parent; hoverEnabled: true; activeFocusOnTab: true
                                        cursorShape: Qt.PointingHandCursor
                                        enabled: center.page === "entryRules" && center.selectedEntry !== null && Boolean(center.selectedEntry.appKey)
                                        function choose() { if (!chosen) historyModel.setAppPolicy(center.selectedEntry.appKey, modelData.key) }
                                        onClicked: choose()
                                        Keys.onReturnPressed: event => { choose(); event.accepted = true }
                                        Keys.onSpacePressed: event => { choose(); event.accepted = true }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    function modeLabel(mode) {
        return mode === "always-show" ? "Always show" : mode === "hold-gaming" ? "Hold during gaming" : "History only"
    }
    function applyAction(action) {
        if (!selectedEntry || !historyModel.presentationAction(String(selectedEntry.id), action, adaptiveQuiet, focusContext)) return
        navigate("main")
    }
    component SectionLabel: Text {
        width: parent.width; leftPadding: 8
        color: theme.textSecondary; font.family: "Inter"
        font.pixelSize: 12; font.weight: Font.Medium
    }
    component Action: Rectangle {
        id: action
        property string label: ""
        property string subtitle: ""
        property string trailing: ""
        property string symbol: ""
        property string leadingSymbol: ""
        property bool alignedIcon: false
        property bool destructive: false
        property bool accent: false
        property bool primary: false
        property bool centered: false
        readonly property bool navigation: symbol === "next" && label !== ""
        readonly property real luminance: .2126*theme.accent.r+.7152*theme.accent.g+.0722*theme.accent.b
        signal triggered()
        height: 40; radius: 9
        color: primary ? theme.alpha(theme.accent, enabled ? .85 : .15)
            : destructive ? theme.alpha(theme.error, hit.containsMouse || hit.activeFocus ? .17 : .09)
            : hit.containsMouse || hit.activeFocus ? theme.alpha(theme.foreground,.065) : "transparent"
        opacity: enabled ? 1 : .48
        border.width: hit.activeFocus ? 1 : 0; border.color: theme.accent
        MahoSystemGlyph {
            id: leading
            visible: action.leadingSymbol !== "" || (action.symbol !== "" && !action.navigation)
            width: action.alignedIcon ? 20 : 16; height: width
            anchors.verticalCenter: parent.verticalCenter
            x: action.label === "" ? (parent.width-width)/2 : action.alignedIcon ? 11 : 8
            symbol: action.leadingSymbol !== "" ? action.leadingSymbol : action.symbol; glyphColor: action.destructive ? theme.error : theme.textSecondary
        }
        MahoSystemGlyph {
            id: chevron
            visible: action.navigation; width: 15; height: 15
            anchors.right: parent.right; anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            symbol: "next"; glyphColor: theme.textSecondary
        }
        Text {
            id: trailingText
            anchors.right: parent.right; anchors.rightMargin: action.navigation ? 30 : 10
            anchors.verticalCenter: parent.verticalCenter
            text: action.trailing; visible: text.length > 0
            color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11
            textFormat: Text.PlainText
        }
        Column {
            visible: action.label !== ""
            anchors.left: parent.left; anchors.leftMargin: leading.visible ? 48 : 8
            anchors.right: parent.right
            anchors.rightMargin: (action.navigation ? 30 : 8) + (trailingText.visible ? trailingText.implicitWidth+10 : 0)
            anchors.verticalCenter: parent.verticalCenter; spacing: 3
            Text {
                width: parent.width; text: action.label
                horizontalAlignment: action.centered ? Text.AlignHCenter : Text.AlignLeft
                elide: Text.ElideRight
                color: action.primary ? (action.luminance > .48 ? "#171719" : "#ffffff") : action.destructive ? theme.error : action.accent ? theme.accent : theme.textPrimary
                font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium
                textFormat: Text.PlainText
            }
            Text {
                width: parent.width; visible: text.length > 0; text: action.subtitle
                elide: Text.ElideRight; color: theme.textSecondary
                font.family: "Inter"; font.pixelSize: 11; textFormat: Text.PlainText
            }
        }
        MouseArea {
            id: hit; anchors.fill: parent; hoverEnabled: true; activeFocusOnTab: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: action.triggered()
            Keys.onReturnPressed: event => { action.triggered(); event.accepted = true }
            Keys.onSpacePressed: event => { action.triggered(); event.accepted = true }
        }
    }
}
