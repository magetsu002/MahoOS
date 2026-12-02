import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "PointerSelectionPolicy.js" as PointerSelectionPolicy

PanelWindow {
    id: root

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    focusable: true
    WlrLayershell.namespace: "maho-launcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    mask: Region { item: root.shown ? pocketHit : null }

    readonly property int surfaceWidth: 760
    readonly property int surfaceHeight: 790
    readonly property real pocketWing: 44
    property real revealProgress: shown ? 1 : 0
    readonly property real contentReveal: Math.max(0, Math.min(1, (revealProgress - 0.48) / 0.46))
    Behavior on revealProgress {
        NumberAnimation { duration: root.shown ? 245 : 145; easing.type: root.shown ? Easing.OutQuad : Easing.InQuad }
    }

    LauncherTheme { id: theme }
    LauncherBackend {
        id: backend
        query: searchInput.text
        onCloseRequested: root.closeLauncher()
        onModelChanged: Qt.callLater(function() {
            root.resetResultsToTop()
        })
    }

    FileView {
        id: positionFile
        path: Quickshell.statePath("launcher-position.json")
        blockLoading: true
        atomicWrites: true
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: launcherPlacement
            property int version: 1
            property bool valid: false
            property real normalizedX: 0.5
            property real normalizedY: 0.5
        }
    }

    property bool shown: false
    property bool closing: false
    property bool modeChanging: false
    property bool quickActionsOpen: false
    property int pendingMode: 0
    property int previousMode: 0
    property bool pointerSelectionEnabled: false
    property bool pointerAnchorValid: false
    property real pointerAnchorX: 0
    property real pointerAnchorY: 0
    property bool userPositioned: false
    readonly property real surfaceMargin: 20
    readonly property real pointerMovementThreshold: 4

    // Edge pocket is centered on the physical top edge; saved floating placement is untouched.
    function applySavedPosition() {}

    readonly property real resultMaxY: Math.max(0, resultList.contentHeight - resultList.height)
    readonly property bool resultsScrollable: resultMaxY > 6
    readonly property bool resultsAtBottom: resultsScrollable && resultList.contentY >= resultMaxY - 10

    function resetPointerAuthority() {
        pointerSelectionEnabled = false
        if (pointerTracker.hovered) {
            pointerAnchorX = pointerTracker.point.position.x
            pointerAnchorY = pointerTracker.point.position.y
            pointerAnchorValid = true
        } else {
            pointerAnchorValid = false
        }
    }

    function resetResultsToTop() {
        resultPageScroll.stop()
        resetPointerAuthority()
        resultList.currentIndex = PointerSelectionPolicy.topIndex(resultList.count)
        if (resultList.currentIndex >= 0)
            resultList.positionViewAtBeginning()
    }

    function observePointer(pointerX, pointerY) {
        if (!shown || closing)
            return
        if (!pointerAnchorValid) {
            pointerAnchorX = pointerX
            pointerAnchorY = pointerY
            pointerAnchorValid = true
            return
        }
        if (!pointerSelectionEnabled && PointerSelectionPolicy.movedEnough(
                pointerAnchorX, pointerAnchorY, pointerX, pointerY,
                pointerMovementThreshold))
            pointerSelectionEnabled = true
    }

    function acceptPointerHover(rowIndex) {
        resultList.currentIndex = PointerSelectionPolicy.hoverIndex(
            resultList.currentIndex, rowIndex, pointerSelectionEnabled)
    }

    function closeLauncher() {
        if (closing)
            return
        closing = true
        quickActionsOpen = false
        shown = false
        closeTimer.restart()
    }

    function focusSearch() {
        quickActionsOpen = false
        searchInput.forceActiveFocus()
    }

    function switchMode(index) {
        if (index < 0 || index > 2)
            return
        quickActionsOpen = false
        if (index === backend.mode && !modeChanging) {
            searchInput.forceActiveFocus()
            return
        }
        previousMode = backend.mode
        pendingMode = index
        modeChanging = true
        modeSwap.restart()
    }

    function scrollResultsTo(targetY) {
        if (!root.resultsScrollable)
            return
        const bounded = Math.max(0, Math.min(root.resultMaxY, targetY))
        resultPageScroll.stop()
        resultPageScroll.from = resultList.contentY
        resultPageScroll.to = bounded
        resultPageScroll.start()

        if (resultList.count > 0) {
            const visualCenter = bounded + resultList.height * 0.38
            const row = Math.max(0, Math.min(resultList.count - 1, Math.floor(visualCenter / 58)))
            resultList.currentIndex = row
        }
    }

    function pageResults() {
        if (!root.resultsScrollable)
            return
        if (root.resultsAtBottom) {
            root.scrollResultsTo(0)
            return
        }
        root.scrollResultsTo(resultList.contentY + resultList.height * 0.76)
    }

    function goAppsHome() {
        quickActionsOpen = false
        if (backend.mode !== 0) {
            searchInput.text = ""
            root.switchMode(0)
            return
        }
        if (searchInput.text.length > 0) {
            searchInput.text = ""
            Qt.callLater(function() { searchInput.forceActiveFocus() })
            return
        }
        if (resultList.contentY > 4) {
            root.scrollResultsTo(0)
            return
        }
        searchInput.forceActiveFocus()
    }

    function runQuickCommand(action) {
        const allowed = ["terminal", "files", "lock", "diagnostics"]
        if (allowed.indexOf(action) < 0)
            return
        quickActionsOpen = false
        Quickshell.execDetached(["python3", backend.backendPath, "command", action])
        root.closeLauncher()
    }

    function moveSelection(delta) {
        quickActionsOpen = false
        if (resultList.count <= 0)
            return
        resetPointerAuthority()
        const current = Math.max(0, resultList.currentIndex)
        const next = Math.max(0, Math.min(resultList.count - 1, current + delta))
        resultList.currentIndex = next
        resultList.positionViewAtIndex(next, ListView.Contain)
    }

    function activateItem(index) {
        quickActionsOpen = false
        const authoritativeRow = backend.itemAt(index)
        if (!authoritativeRow)
            return
        resultList.currentIndex = PointerSelectionPolicy.clickIndex(index)
        backend.activate(authoritativeRow)
    }

    function activateSelected() {
        activateItem(resultList.currentIndex)
    }

    NumberAnimation {
        id: resultPageScroll
        target: resultList
        property: "contentY"
        duration: 310
        easing.type: Easing.OutCubic
    }

    Timer {
        id: closeTimer
        interval: 160
        onTriggered: Qt.quit()
    }

    Timer {
        id: modeSwap
        interval: 96
        onTriggered: {
            backend.mode = root.pendingMode
            searchInput.text = ""
            root.resetResultsToTop()
            root.modeChanging = false
            Qt.callLater(function() { searchInput.forceActiveFocus() })
        }
    }

    Component.onCompleted: {
        root.pendingMode = backend.mode
        Qt.callLater(function() {
            root.applySavedPosition()
            root.resetResultsToTop()
            root.shown = true
            searchInput.forceActiveFocus()
        })
    }

    Item {
        id: motionLayer
        width: Math.max(1, Math.min(root.surfaceWidth, root.width - 2 * root.pocketWing - 4))
        height: Math.max(1, Math.min(root.surfaceHeight, root.height - 20))
        x: Math.round((root.width - width) / 2)
        y: 0

        Item {
            id: pocketHit
            width: motionLayer.width
            height: Math.max(1, motionLayer.height * root.revealProgress)
        }

        HoverHandler {
            id: pointerTracker
            onPointChanged: root.observePointer(point.position.x, point.position.y)
        }

        MahoTopPocketMaterial {
            x: -root.pocketWing
            width: motionLayer.width + 2 * root.pocketWing
            height: motionLayer.height
            wing: root.pocketWing
            progress: root.revealProgress
            baseColor: theme.shellFill
            rimColor: theme.shellRim
            warmColor: theme.secondary
            coolColor: theme.tertiary
            accentColor: theme.accent
        }

        Item {
            id: materialPanel
            anchors.fill: parent
            clip: true
            opacity: root.contentReveal
            enabled: root.shown
            transform: Translate { y: -motionLayer.height * (1-root.revealProgress) }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: function(mouse) {
                    if (root.quickActionsOpen)
                        root.quickActionsOpen = false
                    mouse.accepted = true
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 18
                anchors.bottomMargin: 14
                spacing: 12

                Item {
                    id: header
                    z: 4
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40

                    LauncherIconButton {
                        z: 5
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        theme: theme
                        symbol: "grid"
                        emphasized: backend.mode === 0 && searchInput.text.length === 0 && resultList.contentY <= 4
                        onActivated: root.goAppsHome()
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "Launcher"
                        color: theme.textPrimary
                        font.family: "Inter, Noto Sans, sans-serif"
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        renderType: Text.NativeRendering
                    }

                    LauncherIconButton {
                        z: 5
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: theme
                        symbol: "controls"
                        emphasized: root.quickActionsOpen
                        onActivated: {
                            root.quickActionsOpen = !root.quickActionsOpen
                            if (!root.quickActionsOpen)
                                searchInput.forceActiveFocus()
                        }
                    }
                }

                Rectangle {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: 17
                    antialiasing: true
                    color: searchInput.activeFocus ? theme.searchFocusedFill : theme.searchFill
                    border.width: 0
                    border.color: "transparent"

                    Behavior on color { ColorAnimation { duration: 185; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 185; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 17
                        anchors.rightMargin: 17
                        spacing: 13

                        Canvas {
                            id: searchSymbol
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            Layout.alignment: Qt.AlignVCenter
                            property color ink: theme.searchGlyph
                            onInkChanged: requestPaint()
                            onPaint: {
                                const c = getContext("2d")
                                c.reset()
                                c.clearRect(0, 0, width, height)
                                c.strokeStyle = ink
                                c.lineWidth = 1.65
                                c.lineCap = "round"
                                c.beginPath(); c.arc(9, 9, 5.7, 0, 2 * Math.PI); c.stroke()
                                c.beginPath(); c.moveTo(13.2, 13.2); c.lineTo(18.2, 18.2); c.stroke()
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: searchInput.text.length === 0
                                text: backend.mode === 0 ? "Search apps" : (backend.mode === 1 ? "Search files" : "Search commands")
                                color: theme.alpha(theme.foreground, 0.52)
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 14
                                renderType: Text.NativeRendering
                            }

                            TextInput {
                                id: searchInput
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                color: theme.textPrimary
                                selectionColor: theme.alpha(theme.accent, 0.34)
                                selectedTextColor: theme.textPrimary
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 14
                                renderType: Text.NativeRendering
                                clip: true
                                focus: true
                                activeFocusOnTab: true

                                onTextChanged: root.quickActionsOpen = false

                                Keys.onPressed: function(event) {
                                    if (event.key === Qt.Key_Escape) {
                                        if (root.quickActionsOpen)
                                            root.quickActionsOpen = false
                                        else
                                            root.closeLauncher()
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Up) {
                                        root.moveSelection(-1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Down) {
                                        root.moveSelection(1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        root.activateSelected()
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier)) {
                                        root.switchMode((backend.mode + 1) % 3)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                                        root.switchMode((backend.mode + 2) % 3)
                                        event.accepted = true
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    id: modeShelf
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    radius: 16
                    antialiasing: true
                    color: "transparent"
                    border.width: 0
                    border.color: theme.segmentRim

                    property int visualMode: root.modeChanging ? root.pendingMode : backend.mode
                    property real segmentWidth: (width - 4) / 3

                    Rectangle {
                        id: selectedSegment
                        x: 2 + modeShelf.visualMode * modeShelf.segmentWidth + (modeShelf.segmentWidth-width)/2
                        y: parent.height - 3
                        width: 24
                        height: 2
                        radius: 1
                        color: theme.accent

                        Behavior on x {
                            NumberAnimation { duration: 245; easing.type: Easing.OutCubic }
                        }
                    }

                    Row {
                        anchors.fill: parent
                        anchors.margins: 2

                        Repeater {
                            model: ["Apps", "Files", "Commands"]

                            Item {
                                required property int index
                                required property string modelData
                                width: modeShelf.segmentWidth
                                height: modeShelf.height - 4
                                readonly property bool active: modeShelf.visualMode === index

                                Text {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: segmentHover.hovered && !parent.active ? -1 : 0
                                    text: parent.modelData
                                    color: parent.active
                                        ? theme.textPrimary
                                        : theme.alpha(theme.muted, segmentHover.hovered ? 0.90 : 0.76)
                                    font.family: "Inter, Noto Sans, sans-serif"
                                    font.pixelSize: 11
                                    font.weight: parent.active ? Font.DemiBold : Font.Medium
                                    renderType: Text.NativeRendering

                                    Behavior on color { ColorAnimation { duration: 170 } }
                                    Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                }

                                HoverHandler {
                                    id: segmentHover
                                    cursorShape: Qt.PointingHandCursor
                                }
                                TapHandler {
                                    acceptedButtons: Qt.LeftButton
                                    gesturePolicy: TapHandler.ReleaseWithinBounds
                                    onTapped: root.switchMode(index)
                                }

                                scale: segmentHover.hovered ? 1.006 : 1
                                Behavior on scale { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }

                Rectangle {
                    id: resultsViewport
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 522
                    radius: 18
                    antialiasing: true
                    color: "transparent"
                    border.width: 0
                    border.color: theme.resultsRim
                    clip: true

                    Item {
                        id: resultMotion
                        anchors.fill: parent
                        HoverHandler {
                            id: edgePointer
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        }
                        readonly property real edgeZone: 58
                        readonly property real edgeY: edgePointer.point.position.y - resultList.y
                        readonly property real edgeSpeed: {
                            if (!root.shown || root.closing || root.modeChanging || root.quickActionsOpen
                                    || !root.pointerSelectionEnabled || !edgePointer.hovered
                                    || !root.resultsScrollable || resultList.dragging || resultList.flicking
                                    || resultPageScroll.running)
                                return 0
                            const y = edgeY
                            if (y < 0 || y > resultMotion.height - resultList.y) return 0
                            if (y < edgeZone && resultList.contentY > resultList.originY + 0.5)
                                return -Math.min(1, (edgeZone-y)/edgeZone) * 11
                            if (y > resultList.height-edgeZone && resultList.contentY < resultList.originY + root.resultMaxY - 0.5)
                                return Math.min(1, (y-resultList.height+edgeZone)/edgeZone) * 11
                            return 0
                        }
                        Timer {
                            interval: 16
                            repeat: true
                            running: Math.abs(resultMotion.edgeSpeed) > 0.05
                            onTriggered: {
                                const lo = resultList.originY
                                const hi = lo + root.resultMaxY
                                resultList.contentY = Math.max(lo, Math.min(hi,
                                    resultList.contentY + resultMotion.edgeSpeed))
                            }
                        }
                        opacity: root.modeChanging ? 0 : 1
                        transform: Translate {
                            x: root.modeChanging
                                ? (root.pendingMode > root.previousMode ? 10 : -10)
                                : 0
                            Behavior on x {
                                NumberAnimation { duration: 205; easing.type: Easing.OutCubic }
                            }
                        }

                        Behavior on opacity { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }

                        ListView {
                            id: resultList
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.topMargin: 2
                            height: Math.max(0, Math.floor((parent.height - 4) / 58) * 58)
                            clip: true
                            spacing: 0
                            model: backend.activeModel
                            currentIndex: count > 0 ? 0 : -1
                            boundsBehavior: Flickable.StopAtBounds
                            keyNavigationEnabled: false
                            highlightFollowsCurrentItem: true
                            highlightMoveDuration: root.pointerSelectionEnabled ? 65 : 145
                            highlightResizeDuration: 65
                            highlightMoveVelocity: -1

                            highlight: Item {
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    radius: 10
                                    color: theme.alpha(theme.accent,.12)
                                }
                            }

                            delegate: LauncherResultRow {
                                width: ListView.view.width
                                theme: theme
                                selected: ListView.isCurrentItem
                                onHovered: function(rowIndex) { root.acceptPointerHover(rowIndex) }
                                onActivated: function(rowIndex) {
                                    root.activateItem(rowIndex)
                                }
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            visible: resultList.count === 0
                            spacing: 5

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: backend.mode === 0 && backend.appIndexBusy
                                    ? "Loading applications..."
                                    : (backend.mode === 1 && backend.fileSearchBusy ? "Searching files..." : "Nothing found")
                                color: theme.alpha(theme.foreground, 0.82)
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: backend.mode === 0
                                    ? (backend.appIndexBusy ? "Reading installed desktop entries" : "Try a different application name")
                                    : (backend.mode === 1 ? "Search your home folder" : "No command matches this search")
                                color: theme.alpha(theme.muted, 0.64)
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32

                    Rectangle {
                        id: footerControl
                        anchors.centerIn: parent
                        width: Math.max(116, footerLabel.implicitWidth + 42)
                        height: 28
                        radius: 14
                        antialiasing: true
                        color: footerHover.hovered && root.resultsScrollable ? theme.controlHover : "transparent"
                        border.width: footerHover.hovered && root.resultsScrollable ? 1 : 0
                        border.color: theme.controlRim
                        opacity: resultList.count > 0 ? 1 : 0
                        scale: footerTap.pressed ? 0.975 : (footerHover.hovered && root.resultsScrollable ? 1.012 : 1)

                        Behavior on width { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 160 } }
                        Behavior on scale { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            Text {
                                id: footerLabel
                                text: {
                                    if (!root.resultsScrollable)
                                        return resultList.count + (backend.mode === 0 ? " apps" : (backend.mode === 1 ? " results" : " commands"))
                                    if (root.resultsAtBottom)
                                        return "Back to top"
                                    return backend.mode === 0 ? "Show more apps" : (backend.mode === 1 ? "Show more files" : "Show more commands")
                                }
                                color: theme.alpha(theme.muted, footerHover.hovered && root.resultsScrollable ? 0.92 : 0.74)
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                                renderType: Text.NativeRendering
                                Behavior on color { ColorAnimation { duration: 145 } }
                            }

                            Item {
                                width: root.resultsScrollable ? 12 : 0
                                height: 12
                                visible: root.resultsScrollable
                                rotation: root.resultsAtBottom ? 180 : 0
                                opacity: footerHover.hovered ? 0.88 : 0.68

                                Behavior on width { NumberAnimation { duration: 160 } }
                                Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 140 } }

                                Rectangle {
                                    width: 6
                                    height: 1.4
                                    radius: 0.7
                                    x: 1
                                    y: 5
                                    rotation: 42
                                    color: theme.muted
                                    antialiasing: true
                                }
                                Rectangle {
                                    width: 6
                                    height: 1.4
                                    radius: 0.7
                                    x: 5
                                    y: 5
                                    rotation: -42
                                    color: theme.muted
                                    antialiasing: true
                                }
                            }
                        }

                        HoverHandler {
                            id: footerHover
                            cursorShape: root.resultsScrollable ? Qt.PointingHandCursor : Qt.ArrowCursor
                        }
                        TapHandler {
                            id: footerTap
                            enabled: root.resultsScrollable
                            acceptedButtons: Qt.LeftButton
                            gesturePolicy: TapHandler.ReleaseWithinBounds
                            onTapped: root.pageResults()
                        }
                    }
                }
            }

            Rectangle {
                id: quickActions
                z: 30
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 64
                anchors.rightMargin: 20
                width: 232
                height: 190
                radius: 19
                antialiasing: true
                color: theme.alpha(theme.insetColor, 0.90)
                border.width: 1
                border.color: theme.alpha(theme.foreground, 0.075)
                opacity: root.quickActionsOpen ? 1 : 0
                visible: opacity > 0.001
                scale: root.quickActionsOpen ? 1 : 0.97
                clip: true

                transform: Translate {
                    y: root.quickActionsOpen ? 0 : -7
                    Behavior on y { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                }

                Behavior on opacity { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    antialiasing: true
                    color: "transparent"
                    gradient: Gradient {
                        GradientStop { position: 0; color: theme.alpha(theme.foreground, 0.035) }
                        GradientStop { position: 0.42; color: "transparent" }
                        GradientStop { position: 1; color: theme.alpha(theme.accent, 0.022) }
                    }
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 2

                    Text {
                        text: "Quick actions"
                        color: theme.alpha(theme.muted, 0.70)
                        font.family: "Inter, Noto Sans, sans-serif"
                        font.pixelSize: 9
                        font.weight: Font.Medium
                        leftPadding: 8
                        height: 24
                        verticalAlignment: Text.AlignVCenter
                    }

                    Repeater {
                        model: [
                            { "id": "terminal", "name": "Terminal", "icon": "utilities-terminal" },
                            { "id": "files", "name": "Files", "icon": "system-file-manager" },
                            { "id": "lock", "name": "Lock Screen", "icon": "system-lock-screen" },
                            { "id": "diagnostics", "name": "Diagnostics", "icon": "utilities-system-monitor" }
                        ]

                        Rectangle {
                            required property var modelData
                            width: 212
                            height: 36
                            radius: 11
                            antialiasing: true
                            color: quickHover.hovered ? theme.controlHover : "transparent"
                            scale: quickTap.pressed ? 0.985 : 1

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                            IconImage {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18
                                height: 18
                                source: Quickshell.iconPath(parent.modelData.icon, "")
                                asynchronous: true
                                mipmap: true
                                opacity: quickHover.hovered ? 0.96 : 0.76
                                Behavior on opacity { NumberAnimation { duration: 130 } }
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 40
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.name
                                color: theme.textPrimary
                                opacity: quickHover.hovered ? 1 : 0.88
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                renderType: Text.NativeRendering
                                Behavior on opacity { NumberAnimation { duration: 130 } }
                            }

                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 11
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: -1
                                text: "›"
                                color: theme.alpha(theme.muted, quickHover.hovered ? 0.74 : 0.46)
                                font.family: "Inter, Noto Sans, sans-serif"
                                font.pixelSize: 16
                                renderType: Text.NativeRendering
                                Behavior on color { ColorAnimation { duration: 130 } }
                            }

                            HoverHandler {
                                id: quickHover
                                cursorShape: Qt.PointingHandCursor
                            }
                            TapHandler {
                                id: quickTap
                                acceptedButtons: Qt.LeftButton
                                gesturePolicy: TapHandler.ReleaseWithinBounds
                                onTapped: root.runQuickCommand(parent.modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
