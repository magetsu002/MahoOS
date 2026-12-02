import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import QtCore

ApplicationWindow {
    id: root

    width: 1180
    height: 760
    minimumWidth: 320
    minimumHeight: 240
    visible: true
    title: "Maho Files"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint
    property bool closeBlockedByOperation: false
    property bool splitOpen: false
    property bool pendingViewport: false
    property var desiredViewport: ({grid:0,list:0})
    function saveTabViewport() {
        if (!pendingViewport) directoryModel.saveViewport(Math.max(0,grid.contentY-grid.originY),Math.max(0,listView.contentY-listView.originY))
    }
    function restoreTabViewport() {
        desiredViewport=directoryModel.tabViewport
        pendingViewport=true
        applyTabViewport()
    }
    function applyTabViewport() {
        if (!pendingViewport || directoryModel.loading) return
        Qt.callLater(function() {
            if (!pendingViewport || directoryModel.loading) return
            grid.contentY=root.boundedContentY(grid,grid.originY+Number(desiredViewport.grid||0))
            listView.contentY=root.boundedContentY(listView,listView.originY+Number(desiredViewport.list||0))
            pendingViewport=false
        })
    }
    function toggleSplit() {
        if (!splitOpen && width<700) return
        splitOpen=!splitOpen
        if(splitOpen) secondaryModel.openUrl(directoryModel.currentUrl)
    }
    onClosing: close => {
        saveTabViewport()
        if (directoryModel.operationBusy) {
            close.accepted = false
            closeBlockedByOperation = true
        }
    }

    property color baseBackground: mahoPalette.background
    property color surface: mahoPalette.surface
    property color surfaceElevated: mahoPalette.surfaceElevated
    property color foreground: mahoPalette.foreground
    property color muted: mahoPalette.muted
    property color accent: mahoPalette.accent
    property color borderColor: mahoPalette.border
    property bool lightMode: mahoPalette.mode === "light"

    property string viewMode: "grid"
    property bool preferencesLoaded: false
    Settings {
        id: filePreferences
        category: "FileBrowser"
        property string preferredView: "grid"
        property string preferredSort: "name"
        property bool descending: false
        property bool hiddenFiles: false
        property real preferredSidebarWidth: 228
    }
    Component.onCompleted: {
        viewMode = filePreferences.preferredView === "list" ? "list" : "grid"
        sidebarWidth = Math.max(180, Math.min(420, filePreferences.preferredSidebarWidth))
        directoryModel.sortKey = filePreferences.preferredSort
        directoryModel.sortDescending = filePreferences.descending
        directoryModel.showHidden = filePreferences.hiddenFiles
        preferencesLoaded = true
        restoreTabViewport()
    }
    onSidebarWidthChanged: if (preferencesLoaded) filePreferences.preferredSidebarWidth = sidebarWidth
    property bool searchVisible: false
    readonly property bool contentScrollbarDragging:
        gridScrollBar.pressed || listScrollBar.pressed || placesScrollBar.pressed

    onViewModeChanged: Qt.callLater(function() {
        if (preferencesLoaded) filePreferences.preferredView = viewMode
        const view = root.viewMode === "grid" ? grid : listView
        view.contentY = root.boundedContentY(view, view.contentY)
        if (root.selectedIndex >= 0)
            view.positionViewAtIndex(root.selectedIndex, root.viewMode === "grid" ? GridView.Contain : ListView.Contain)
    })
    property int selectedIndex: -1
    property int selectionAnchor: -1
    property var selectedIndexes: []
    property var resetSelectionUrls: []
    property url resetPrimaryUrl: ""
    property url resetAnchorUrl: ""
    property bool selectionDragPending: false
    property bool selectionDragActive: false
    property bool selectionDragAdditive: false
    property var selectionDragBaseline: []
    property real selectionDragStartX: 0
    property real selectionDragStartY: 0
    property real selectionDragCurrentX: 0
    property real selectionDragCurrentY: 0
    property real sidebarWidth: 228
    property string folderDropTargetUrl: ""

    readonly property int selectedCount: selectedIndexes.length
    readonly property bool trashView: String(directoryModel.currentUrl).indexOf("trash:") === 0

    readonly property bool narrowWindow: width < 700
    readonly property bool compactToolbar: width < 760
    readonly property bool tinyToolbar: width < 560
    readonly property real effectiveSidebarWidth: narrowWindow
        ? 0
        : Math.min(sidebarWidth, Math.max(180, width * 0.34))

    function alpha(color, amount) {
        return Qt.rgba(color.r, color.g, color.b, amount)
    }

    function mix(first, second, amount) {
        const t = Math.max(0, Math.min(1, amount))
        return Qt.rgba(
            first.r * (1 - t) + second.r * t,
            first.g * (1 - t) + second.g * t,
            first.b * (1 - t) + second.b * t,
            first.a * (1 - t) + second.a * t
        )
    }

    function icon(name) {
        return "image://mahoicons/" + encodeURIComponent(name)
    }

    function dropAction(drop, destination) {
        const formats = drop.formats || []
        const internalDrag = formats.indexOf("application/x-maho-files-internal-drag") >= 0
        return directoryModel.preferredDropAction(
            drop.urls, destination, drop.supportedActions, internalDrag)
    }

    function acceptDrop(drop, destination) {
        const action = dropAction(drop, destination)
        if (!drop.hasUrls || action === Qt.IgnoreAction
                || !directoryModel.canDropUrlsTo(drop.urls, destination)) {
            drop.accepted = false
            return false
        }
        drop.accept(action)
        return true
    }

    function performDrop(drop, destination) {
        const action = dropAction(drop, destination)
        if (!drop.hasUrls || action === Qt.IgnoreAction
                || !directoryModel.canDropUrlsTo(drop.urls, destination)) {
            drop.accepted = false
            return false
        }
        if (!directoryModel.dropUrls(drop.urls, destination, action)) {
            drop.accepted = false
            return false
        }
        drop.accept(action)
        return true
    }

    function showSearch() {
        searchVisible = true
        Qt.callLater(function() {
            searchField.forceActiveFocus()
            searchField.selectAll()
        })
    }

    function closeSearch() {
        searchField.text = ""
        directoryModel.searchQuery = ""
        searchVisible = false
        Qt.callLater(function() {
            if (root.viewMode === "grid")
                grid.forceActiveFocus()
            else
                listView.forceActiveFocus()
        })
    }

    function textEntryHasFocus() {
        const active = root.activeFocusItem
        return active === searchField || active === pathField || active === nameField || active === splitPath
    }

    function isSelected(index) {
        return selectedIndexes.indexOf(index) >= 0
    }

    function normalizedIndexes(indexes) {
        const unique = []
        for (let i = 0; i < indexes.length; ++i) {
            const row = Number(indexes[i])
            if (!isFinite(row) || row < 0 || unique.indexOf(row) >= 0)
                continue
            unique.push(row)
        }
        unique.sort(function(a, b) { return a - b })
        return unique
    }

    function applySelection(indexes, primaryIndex, preserveAnchor) {
        const next = normalizedIndexes(indexes)
        selectedIndexes = next
        selectedIndex = next.indexOf(primaryIndex) >= 0
            ? primaryIndex
            : (next.length > 0 ? next[next.length - 1] : -1)
        if (!preserveAnchor)
            selectionAnchor = selectedIndex
        directoryModel.setSelectedRows(next)
    }

    function clearSelection() {
        selectedIndexes = []
        selectedIndex = -1
        selectionAnchor = -1
        directoryModel.setSelectedRows([])
    }

    function selectSingle(index) {
        if (index < 0) {
            clearSelection()
            return
        }
        applySelection([index], index, false)
    }

    function selectClicked(index, modifiers) {
        if (index < 0)
            return

        const ctrl = (modifiers & Qt.ControlModifier) !== 0
        const shift = (modifiers & Qt.ShiftModifier) !== 0

        if (shift && selectionAnchor >= 0) {
            const first = Math.min(selectionAnchor, index)
            const last = Math.max(selectionAnchor, index)
            let range = []
            for (let row = first; row <= last; ++row)
                range.push(row)
            if (ctrl)
                range = selectedIndexes.concat(range)
            applySelection(range, index, true)
            return
        }

        if (ctrl) {
            const next = selectedIndexes.slice()
            const existing = next.indexOf(index)
            if (existing >= 0)
                next.splice(existing, 1)
            else
                next.push(index)
            applySelection(next, index, false)
            return
        }

        // Selection happens on release; native dragging already took its
        // selected group on mouse move. A plain click selects only this item.
        selectSingle(index)
    }

    function selectAllVisibleModelRows() {
        const count = viewMode === "grid" ? grid.count : listView.count
        const rows = []
        for (let row = 0; row < count; ++row)
            rows.push(row)
        applySelection(rows, rows.length > 0 ? rows[rows.length - 1] : -1, false)
    }

    function selectionViewAt(contentX, contentY) {
        const view = viewMode === "grid" ? grid : listView
        if (!view || !view.visible)
            return null
        const point = contentArea.mapToItem(view, contentX, contentY)
        if (point.x < 0 || point.y < 0 || point.x >= view.width || point.y >= view.height)
            return null
        return view
    }

    function rowAtContentPoint(view, contentX, contentY) {
        const point = contentArea.mapToItem(view, contentX, contentY)
        return view.indexAt(point.x + view.contentX, point.y + view.contentY)
    }

    function clampContentPointToView(view, contentX, contentY) {
        const topLeft = view.mapToItem(contentArea, 0, 0)
        const bottomRight = view.mapToItem(contentArea, view.width, view.height)
        return Qt.point(
            Math.max(topLeft.x, Math.min(bottomRight.x, contentX)),
            Math.max(topLeft.y, Math.min(bottomRight.y, contentY))
        )
    }

    function rowsInsideSelectionRect(view, left, top, right, bottom) {
        const a = contentArea.mapToItem(view, left, top)
        const b = contentArea.mapToItem(view, right, bottom)
        const x1 = Math.min(a.x, b.x)
        const y1 = Math.min(a.y, b.y)
        const x2 = Math.max(a.x, b.x)
        const y2 = Math.max(a.y, b.y)
        const rows = []

        for (let row = 0; row < view.count; ++row) {
            const item = view.itemAtIndex(row)
            if (!item || !item.visible)
                continue
            const point = item.mapToItem(view, 0, 0)
            if (point.x + item.width < x1 || point.x > x2
                    || point.y + item.height < y1 || point.y > y2)
                continue
            rows.push(row)
        }
        return rows
    }

    function beginBackgroundSelection(view, contentX, contentY, modifiers) {
        selectionDragPending = true
        selectionDragActive = false
        selectionDragAdditive = (modifiers & Qt.ControlModifier) !== 0
        selectionDragBaseline = selectionDragAdditive ? selectedIndexes.slice() : []
        const point = clampContentPointToView(view, contentX, contentY)
        selectionDragStartX = point.x
        selectionDragStartY = point.y
        selectionDragCurrentX = point.x
        selectionDragCurrentY = point.y
        if (!selectionDragAdditive)
            clearSelection()
    }

    function updateBackgroundSelection(view, contentX, contentY) {
        if (!selectionDragPending)
            return

        const point = clampContentPointToView(view, contentX, contentY)
        selectionDragCurrentX = point.x
        selectionDragCurrentY = point.y
        const dx = selectionDragCurrentX - selectionDragStartX
        const dy = selectionDragCurrentY - selectionDragStartY
        if (!selectionDragActive && Math.sqrt(dx * dx + dy * dy) < 5)
            return

        selectionDragActive = true
        const hits = rowsInsideSelectionRect(
            view,
            Math.min(selectionDragStartX, selectionDragCurrentX),
            Math.min(selectionDragStartY, selectionDragCurrentY),
            Math.max(selectionDragStartX, selectionDragCurrentX),
            Math.max(selectionDragStartY, selectionDragCurrentY)
        )
        const merged = selectionDragAdditive ? selectionDragBaseline.concat(hits) : hits
        applySelection(
            merged,
            hits.length > 0 ? hits[hits.length - 1]
                            : (selectionDragBaseline.length > 0
                                ? selectionDragBaseline[selectionDragBaseline.length - 1] : -1),
            true
        )
    }

    function endBackgroundSelection() {
        if (selectionDragActive && selectedIndex >= 0)
            selectionAnchor = selectedIndex

        // Commit the finished marquee selection before releasing pointer
        // ownership. This keeps the selection alive after M1 is released and
        // synchronizes native drag-out with the exact persistent group.
        directoryModel.setSelectedRows(selectedIndexes.slice())
        selectionDragPending = false
        selectionDragActive = false
        selectionDragBaseline = []
    }

    // Scale wheel travel by the amount of content that actually remains to
    // scroll. Short folders stay precise; very deep folders cover more ground
    // per notch. Pixel-delta touchpads receive only a softened multiplier.
    function adaptiveScrollMultiplier(view) {
        const viewport = Math.max(1, view.height)
        const scrollRange = Math.max(0, view.contentHeight - viewport)
        if (scrollRange <= 1)
            return 0.80

        const pages = scrollRange / viewport
        const scaled = 0.80 + 0.50 * (Math.log(1 + pages) / Math.LN2)
        return Math.max(0.80, Math.min(3.20, scaled))
    }

    function boundedContentY(view, targetY) {
        const minimum = Number.isFinite(view.originY) ? view.originY : 0
        const maximum = Math.max(minimum, minimum + view.contentHeight - view.height)
        return Math.max(minimum, Math.min(maximum, targetY))
    }

    function handleAdaptiveWheel(view, wheel, baseStep, animation) {
        const multiplier = adaptiveScrollMultiplier(view)
        const pixelY = wheel.pixelDelta ? wheel.pixelDelta.y : 0

        if (Math.abs(pixelY) > 0.5) {
            animation.stop()
            const touchFactor = Math.min(1.80, Math.sqrt(multiplier))
            view.contentY = boundedContentY(view,
                view.contentY - pixelY * touchFactor)
            wheel.accepted = true
            return
        }

        const notch = wheel.angleDelta ? wheel.angleDelta.y / 120 : 0
        if (Math.abs(notch) < 0.01)
            return

        const targetY = boundedContentY(view,
            view.contentY - notch * baseStep * multiplier)
        animation.stop()
        animation.from = view.contentY
        animation.to = targetY
        animation.start()
        wheel.accepted = true
    }

    function handleBrowseKey(event) {
        if (event.accepted || root.textEntryHasFocus() || namePopup.opened
                || morePopup.opened || contextPopup.opened || backgroundPopup.opened || openWithPopup.opened
                || deletePopup.opened || propertiesPopup.opened || bulkRenamePopup.opened)
            return

        if (event.key === Qt.Key_Escape && root.searchVisible) {
            root.closeSearch()
            event.accepted = true
            return
        }

        const blockedModifiers = Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier
        if ((event.modifiers & blockedModifiers) !== 0)
            return

        const view = viewMode === "grid" ? grid : listView
        const columns = viewMode === "grid" ? Math.max(1, Math.floor(grid.width / grid.cellWidth)) : 1
        let step = 0
        switch (event.key) {
        case Qt.Key_Left: step = -1; break
        case Qt.Key_Right: step = 1; break
        case Qt.Key_Up: step = -columns; break
        case Qt.Key_Down: step = columns; break
        case Qt.Key_PageUp: step = -Math.max(1, Math.floor(view.height / (viewMode === "grid" ? grid.cellHeight : 45))) * columns; break
        case Qt.Key_PageDown: step = Math.max(1, Math.floor(view.height / (viewMode === "grid" ? grid.cellHeight : 45))) * columns; break
        }
        if (step !== 0 || event.key === Qt.Key_Home || event.key === Qt.Key_End) {
            if (view.count > 0) {
                const next = event.key === Qt.Key_Home ? 0
                    : event.key === Qt.Key_End ? view.count-1
                    : selectedIndex < 0 ? 0 : Math.max(0, Math.min(view.count-1, selectedIndex+step))
                if ((event.modifiers & Qt.ShiftModifier) && selectionAnchor >= 0)
                    selectClicked(next, Qt.ShiftModifier)
                else
                    selectSingle(next)
                view.positionViewAtIndex(next, viewMode === "grid" ? GridView.Contain : ListView.Contain)
            }
            event.accepted = true
            return
        }

        const typed = String(event.text || "")
        if (typed.length === 0 || typed.charCodeAt(0) < 0x20
                || typed.charCodeAt(0) === 0x7f)
            return

        if (!root.searchVisible)
            searchField.text = typed
        else
            searchField.text += typed
        root.searchVisible = true
        directoryModel.searchQuery = searchField.text
        event.accepted = true

        Qt.callLater(function() {
            searchField.forceActiveFocus()
            searchField.cursorPosition = searchField.text.length
        })
    }

    readonly property color familyShell: mix(surfaceElevated, baseBackground, lightMode ? 0.28 : 0.48)
    readonly property color shellFill: alpha(familyShell, lightMode ? 0.76 : 0.70)
    readonly property color sidebarFill: alpha(mix(surfaceElevated, baseBackground, 0.55), lightMode ? 0.48 : 0.42)
    readonly property color toolbarFill: alpha(mix(surfaceElevated, baseBackground, 0.44), lightMode ? 0.38 : 0.30)
    readonly property color contentFill: alpha(mix(surface, baseBackground, 0.62), lightMode ? 0.26 : 0.18)
    readonly property color menuFill: alpha(mix(surfaceElevated, baseBackground, 0.36), lightMode ? 0.98 : 0.97)
    readonly property color hoverFill: alpha(foreground, lightMode ? 0.075 : 0.055)
    readonly property color selectedFill: alpha(mix(surfaceElevated, accent, 0.22), lightMode ? 0.54 : 0.48)
    readonly property color selectedRim: alpha(accent, 0.20)
    readonly property color quietRim: alpha(foreground, lightMode ? 0.18 : 0.16)
    readonly property color divider: alpha(foreground, lightMode ? 0.10 : 0.065)

    // One painted surface and one contour, shared by the window and its menus.
    // The region tints are clipped to that contour, rather than rectangular
    // children painting over the rounded corners.
    component FilesMaterial: Canvas {
        id: material
        property real cornerRadius: 24
        property color baseColor: root.shellFill
        property real topHeight: 0
        property real bottomHeight: 0
        property real sideWidth: 0
        property bool windowMaterial: false
        property real lighting: windowMaterial ? .62 : .45
        renderTarget: Canvas.Image
        antialiasing: true
        onBaseColorChanged: requestPaint()
        onCornerRadiusChanged: requestPaint()
        onTopHeightChanged: requestPaint()
        onBottomHeightChanged: requestPaint()
        onSideWidthChanged: requestPaint()
        onLightingChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        Connections {
            target: mahoPalette
            function onPaletteChanged() { material.requestPaint() }
        }
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.clearRect(0,0,width,height)
            if (width<2 || height<2) return
            const w=width, h=height, r=Math.min(cornerRadius,(w-1)/2,(h-1)/2)
            c.beginPath()
            c.moveTo(.5+r,.5); c.lineTo(w-.5-r,.5)
            c.quadraticCurveTo(w-.5,.5,w-.5,.5+r)
            c.lineTo(w-.5,h-.5-r); c.quadraticCurveTo(w-.5,h-.5,w-.5-r,h-.5)
            c.lineTo(.5+r,h-.5); c.quadraticCurveTo(.5,h-.5,.5,h-.5-r)
            c.lineTo(.5,.5+r); c.quadraticCurveTo(.5,.5,.5+r,.5)
            c.closePath()
            c.fillStyle=baseColor; c.fill()
            const extent=Math.max(h,w*.65)
            const warm=c.createRadialGradient(w*.10,h*.72,0,w*.10,h*.72,extent*.83)
            warm.addColorStop(0,root.alpha(mahoPalette.secondary,.20*lighting))
            warm.addColorStop(.48,root.alpha(mahoPalette.secondary,.085*lighting))
            warm.addColorStop(1,root.alpha(mahoPalette.secondary,0))
            c.fillStyle=warm; c.fill()
            const cool=c.createRadialGradient(w*.57,h*.28,0,w*.57,h*.28,extent*.59)
            cool.addColorStop(0,root.alpha(mahoPalette.tertiary,.12*lighting))
            cool.addColorStop(.52,root.alpha(root.accent,.055*lighting))
            cool.addColorStop(1,root.alpha(mahoPalette.tertiary,0))
            c.fillStyle=cool; c.fill()
            if (windowMaterial) {
                c.save(); c.clip()
                c.fillStyle=root.alpha(root.baseBackground,.12)
                c.fillRect(0,topHeight,w,Math.max(0,h-topHeight-bottomHeight))
                c.fillStyle=root.alpha(root.surfaceElevated,.15)
                c.fillRect(0,topHeight,sideWidth,Math.max(0,h-topHeight-bottomHeight))
                c.fillStyle=root.alpha(root.surfaceElevated,.13)
                c.fillRect(0,0,w,topHeight)
                c.fillRect(0,h-bottomHeight,w,bottomHeight)
                c.restore()
            }
            // A directional rim is a single stroke, not multiple inset borders.
            const rim=c.createLinearGradient(0,0,w*.35,h)
            rim.addColorStop(0,root.alpha(root.foreground,root.lightMode?.29:.25))
            rim.addColorStop(.38,root.alpha(root.foreground,.15))
            rim.addColorStop(1,root.alpha(root.foreground,.085))
            c.strokeStyle=rim; c.lineWidth=1; c.stroke()
        }
    }

    component ToolbarGlyph: Canvas {
        id: glyphCanvas
        required property string symbol
        property color strokeColor: root.foreground

        implicitWidth: 20
        implicitHeight: 20
        width: implicitWidth
        height: implicitHeight
        antialiasing: true

        onStrokeColorChanged: requestPaint()
        onSymbolChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = strokeColor
            ctx.fillStyle = strokeColor
            ctx.lineWidth = 1.8
            ctx.lineCap = "round"
            ctx.lineJoin = "round"

            if (symbol === "back") {
                ctx.beginPath()
                ctx.moveTo(12.5, 4.5)
                ctx.lineTo(6.5, 10)
                ctx.lineTo(12.5, 15.5)
                ctx.stroke()
            } else if (symbol === "forward") {
                ctx.beginPath()
                ctx.moveTo(7.5, 4.5)
                ctx.lineTo(13.5, 10)
                ctx.lineTo(7.5, 15.5)
                ctx.stroke()
            } else if (symbol === "up") {
                ctx.beginPath()
                ctx.moveTo(5, 12.5)
                ctx.lineTo(10, 7)
                ctx.lineTo(15, 12.5)
                ctx.stroke()
            } else if (symbol === "home") {
                ctx.beginPath()
                ctx.moveTo(4.5, 9.5)
                ctx.lineTo(10, 4.8)
                ctx.lineTo(15.5, 9.5)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(6.2, 8.4)
                ctx.lineTo(6.2, 15.3)
                ctx.lineTo(13.8, 15.3)
                ctx.lineTo(13.8, 8.4)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(9, 15.2)
                ctx.lineTo(9, 11.6)
                ctx.lineTo(11, 11.6)
                ctx.lineTo(11, 15.2)
                ctx.stroke()
            } else if (symbol === "search") {
                ctx.beginPath()
                ctx.arc(8.4, 8.4, 4.5, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(11.8, 11.8)
                ctx.lineTo(16, 16)
                ctx.stroke()
            } else if (symbol === "list") {
                for (let y of [5.5, 10, 14.5]) {
                    ctx.beginPath()
                    ctx.arc(4.7, y, 0.9, 0, Math.PI * 2)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(7.5, y)
                    ctx.lineTo(15.5, y)
                    ctx.stroke()
                }
            } else if (symbol === "grid") {
                ctx.lineWidth = 1.6
                ctx.strokeRect(4.2, 4.2, 4.5, 4.5)
                ctx.strokeRect(11.3, 4.2, 4.5, 4.5)
                ctx.strokeRect(4.2, 11.3, 4.5, 4.5)
                ctx.strokeRect(11.3, 11.3, 4.5, 4.5)
            } else if (symbol === "plus") {
                ctx.beginPath(); ctx.moveTo(5,10); ctx.lineTo(15,10)
                ctx.moveTo(10,5); ctx.lineTo(10,15); ctx.stroke()
            } else if (symbol === "close") {
                ctx.beginPath(); ctx.moveTo(6,6); ctx.lineTo(14,14)
                ctx.moveTo(14,6); ctx.lineTo(6,14); ctx.stroke()
            } else if (symbol === "check") {
                ctx.beginPath(); ctx.moveTo(5,10); ctx.lineTo(8.5,13.5)
                ctx.lineTo(15,6.5); ctx.stroke()
            } else if (symbol === "more") {
                for (let x of [5.2, 10, 14.8]) {
                    ctx.beginPath()
                    ctx.arc(x, 10, 1.25, 0, Math.PI * 2)
                    ctx.fill()
                }
            }
        }
    }

    component IconButton: Rectangle {
        id: button
        property string iconName: ""
        property string glyph: ""
        property bool enabledState: true
        property bool activeState: false
        property string tooltip: ""
        signal triggered()

        implicitWidth: 38
        implicitHeight: 38
        width: implicitWidth
        height: implicitHeight
        radius: 13
        color: activeState
            ? root.alpha(root.accent, root.lightMode ? 0.15 : 0.12)
            : buttonHover.hovered && enabledState ? root.hoverFill : "transparent"
        border.width: 0
        border.color: root.alpha(root.accent, 0.22)
        opacity: enabledState ? 1 : 0.30
        scale: buttonTap.pressed ? 0.94 : 1

        Behavior on color { ColorAnimation { duration: 80 } }
        Behavior on scale { NumberAnimation { duration: 105; easing.type: Easing.OutCubic } }

        ToolbarGlyph {
            anchors.centerIn: parent
            symbol: button.glyph
            visible: button.glyph.length > 0
            opacity: button.enabledState ? 0.96 : 0.48
        }

        Image {
            anchors.centerIn: parent
            width: 18
            height: 18
            visible: button.glyph.length === 0 && button.iconName.length > 0
            sourceSize: Qt.size(36, 36)
            source: visible ? root.icon(button.iconName) : ""
            opacity: button.enabledState ? 0.92 : 0.48
            smooth: true
            mipmap: true
        }

        HoverHandler { id: buttonHover }
        TapHandler {
            id: buttonTap
            enabled: button.enabledState
            onTapped: button.triggered()
        }

        ToolTip.visible: buttonHover.hovered && button.tooltip.length > 0
        ToolTip.text: button.tooltip
        ToolTip.delay: 500
    }

    component MenuAction: Item {
        id: menuAction
        required property string label
        property string iconName: ""
        property bool enabledState: true
        property bool destructive: false
        property bool checkedState: false
        signal triggered()

        width: Math.min(226, parent ? parent.width : 226)
        height: visible ? 34 : 0
        opacity: enabledState ? 1 : 0.38

        Rectangle {
            anchors.fill: parent
            radius: 11
            color: menuHover.hovered && menuAction.enabledState ? root.hoverFill : "transparent"
            Behavior on color { ColorAnimation { duration: 80 } }
        }

        Image {
            id: menuIcon
            visible: menuAction.iconName.length > 0
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 17
            height: 17
            sourceSize: Qt.size(34, 34)
            source: visible ? root.icon(menuAction.iconName) : ""
            opacity: 0.86
            smooth: true
            mipmap: true
        }

        Text {
            anchors.left: menuIcon.visible ? menuIcon.right : parent.left
            anchors.leftMargin: menuIcon.visible ? 10 : 12
            anchors.right: checkMark.visible ? checkMark.left : parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: menuAction.label
            color: menuAction.destructive ? root.mix(root.foreground, root.accent, 0.55) : root.foreground
            font.pixelSize: 13
            elide: Text.ElideRight
        }

        Text {
            id: checkMark
            visible: menuAction.checkedState
            anchors.right: parent.right
            anchors.rightMargin: 11
            anchors.verticalCenter: parent.verticalCenter
            text: "✓"
            color: root.accent
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }

        HoverHandler { id: menuHover }
        TapHandler {
            enabled: menuAction.enabledState
            onTapped: menuAction.triggered()
        }
    }

    component CompactActionButton: Rectangle {
        id: compactButton
        required property string label
        property bool primary: false
        signal triggered()

        implicitWidth: Math.max(76, compactLabel.implicitWidth + 28)
        implicitHeight: 36
        radius: 12
        color: compactButton.primary
            ? root.alpha(root.accent, compactHover.hovered ? 0.22 : 0.16)
            : compactHover.hovered ? root.hoverFill : root.alpha(root.foreground, 0.035)
        border.width: 1
        border.color: compactButton.primary ? root.alpha(root.accent, 0.28) : root.alpha(root.foreground, 0.08)
        scale: compactTap.pressed ? 0.96 : 1

        Text {
            id: compactLabel
            anchors.centerIn: parent
            text: compactButton.label
            color: root.foreground
            font.pixelSize: 12
            font.weight: compactButton.primary ? Font.DemiBold : Font.Normal
        }

        HoverHandler { id: compactHover }
        TapHandler {
            id: compactTap
            onTapped: compactButton.triggered()
        }
    }

    component WindowResizeHandle: Item {
        id: resizeHandle
        required property int edges
        required property int resizeCursor
        z: 1000

        HoverHandler { cursorShape: resizeHandle.resizeCursor }
        DragHandler {
            target: null
            acceptedButtons: Qt.LeftButton
            onActiveChanged: {
                if (active)
                    root.startSystemResize(resizeHandle.edges)
            }
        }
    }

    readonly property bool modalActionOpen: namePopup.opened || openWithPopup.opened
        || deletePopup.opened || propertiesPopup.opened || bulkRenamePopup.opened
    readonly property bool fileShortcutAllowed: !root.textEntryHasFocus() && !root.modalActionOpen
        && !contextPopup.opened && !backgroundPopup.opened && !morePopup.opened
    readonly property bool fileDragAllowed: fileShortcutAllowed && !contentScrollbarDragging
    Shortcut { sequence: "Alt+Left"; enabled: !root.modalActionOpen; onActivated: directoryModel.goBack() }
    Shortcut { sequence: "Alt+Right"; enabled: !root.modalActionOpen; onActivated: directoryModel.goForward() }
    Shortcut { sequence: "Alt+Up"; enabled: !root.modalActionOpen; onActivated: directoryModel.goUp() }
    Shortcut { sequence: "Ctrl+L"; enabled: !root.modalActionOpen; onActivated: { pathField.forceActiveFocus(); pathField.selectAll() } }
    Shortcut { sequence: "Ctrl+F"; enabled: !root.modalActionOpen; onActivated: root.showSearch() }
    Shortcut { sequence: "Ctrl+H"; enabled: !root.modalActionOpen; onActivated: directoryModel.showHidden = !directoryModel.showHidden }
    Shortcut { sequence: "Ctrl+Shift+R"; enabled: !root.modalActionOpen; onActivated: directoryModel.goRecent() }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: !root.modalActionOpen; onActivated: namePopup.beginNewFolder() }
    Shortcut { sequence: "F5"; enabled: !root.modalActionOpen; onActivated: directoryModel.reload() }
    Shortcut { sequence: "F2"; enabled: root.fileShortcutAllowed && !root.trashView && root.selectedCount > 0
        onActivated: root.selectedCount === 1 ? namePopup.beginRename(root.selectedIndex) : bulkRenamePopup.begin()
    }
    Shortcut { sequence: "Ctrl+T"; enabled: root.fileShortcutAllowed; onActivated: directoryModel.newTab() }
    Shortcut { sequence: "Ctrl+Shift+T"; enabled: !root.modalActionOpen && directoryModel.canReopenTab; onActivated: directoryModel.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+W"; enabled: root.fileShortcutAllowed; onActivated: directoryModel.tabs.length > 1 ? directoryModel.closeTab(directoryModel.activeTab) : root.close() }
    Shortcut { sequence: "Ctrl+Tab"; enabled: root.fileShortcutAllowed && directoryModel.tabs.length > 1; onActivated: directoryModel.switchTab((directoryModel.activeTab+1)%directoryModel.tabs.length) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: root.fileShortcutAllowed && directoryModel.tabs.length > 1; onActivated: directoryModel.switchTab((directoryModel.activeTab+directoryModel.tabs.length-1)%directoryModel.tabs.length) }
    Shortcut { sequence: "Ctrl+D"; enabled: root.fileShortcutAllowed; onActivated: placesController.addBookmark(directoryModel.currentUrl) }
    Shortcut { sequence: "F3"; enabled: !root.modalActionOpen; onActivated: root.toggleSplit() }
    Shortcut { sequence: "Ctrl+Shift+Z"; enabled: root.fileShortcutAllowed && directoryModel.canRedo; onActivated: directoryModel.redoLastOperation() }
    Shortcut { sequence: "Ctrl+Z"; enabled: root.fileShortcutAllowed && directoryModel.canUndo; onActivated: directoryModel.undoLastOperation() }
    Shortcut { sequence: "Ctrl+Shift+O"; enabled: root.fileShortcutAllowed && root.selectedCount === 1; onActivated: openWithPopup.openFor(root.selectedIndex) }
    Shortcut {
        sequence: "Delete"
        enabled: root.fileShortcutAllowed && !root.trashView && root.selectedCount > 0
        onActivated: {
            directoryModel.trashRows(root.selectedIndexes)
            root.clearSelection()
        }
    }
    Shortcut {
        sequence: "Shift+Delete"
        enabled: root.fileShortcutAllowed && !root.trashView && root.selectedCount > 0
        onActivated: deletePopup.confirmRows(root.selectedIndexes)
    }
    Shortcut { sequence: "Ctrl+C"; enabled: root.fileShortcutAllowed && root.selectedCount > 0; onActivated: directoryModel.copyRows(root.selectedIndexes, false) }
    Shortcut { sequence: "Ctrl+X"; enabled: root.fileShortcutAllowed && root.selectedCount > 0; onActivated: directoryModel.copyRows(root.selectedIndexes, true) }
    Shortcut { sequence: "Ctrl+V"; enabled: root.fileShortcutAllowed && directoryModel.canPaste; onActivated: directoryModel.paste() }
    Shortcut { sequence: "Ctrl+A"; enabled: root.fileShortcutAllowed; onActivated: root.selectAllVisibleModelRows() }

    Connections {
        target: directoryModel
        function onOperationBusyChanged() {
            if (!directoryModel.operationBusy) root.closeBlockedByOperation = false
        }
        function onSortChanged() {
            if (root.preferencesLoaded) {
                filePreferences.preferredSort = directoryModel.sortKey
                filePreferences.descending = directoryModel.sortDescending
            }
        }
        function onShowHiddenChanged() {
            if (root.preferencesLoaded) filePreferences.hiddenFiles = directoryModel.showHidden
        }
        function onTabAboutToChange() { root.saveTabViewport() }
        function onLoadingChanged() { root.applyTabViewport() }
        function onActiveTabChanged() {
            root.clearSelection()
            contextPopup.close()
            root.searchVisible = directoryModel.searchQuery.length > 0
            searchField.text = directoryModel.searchQuery
            root.restoreTabViewport()
        }
        function onCurrentUrlChanged() {
            contextPopup.close()
            namePopup.close()
            bulkRenamePopup.close()
            root.clearSelection()
            pathField.text = directoryModel.displayPath
            if (!directoryModel.searchQuery) {
                searchField.text = ""
                root.searchVisible = false
            }
        }
        function captureSelection() {
            root.resetSelectionUrls = root.selectedIndexes.map(row => directoryModel.urlAt(row))
            root.resetPrimaryUrl = directoryModel.urlAt(root.selectedIndex)
            root.resetAnchorUrl = directoryModel.urlAt(root.selectionAnchor)
        }
        function restoreSelection() {
            const rows = root.resetSelectionUrls.map(url => directoryModel.rowForUrl(url)).filter(row => row >= 0)
            root.applySelection(rows, directoryModel.rowForUrl(root.resetPrimaryUrl), false)
            const anchor = directoryModel.rowForUrl(root.resetAnchorUrl)
            if (anchor >= 0) root.selectionAnchor = anchor
            root.resetSelectionUrls = []
            if (contextPopup.opened) {
                contextPopup.targetIndex = directoryModel.rowForUrl(contextPopup.targetUrl)
                if (contextPopup.targetIndex < 0) contextPopup.close()
            }
        }
        function onModelAboutToBeReset() { captureSelection() }
        function onModelReset() { restoreSelection() }
        function onVisibleRowsAboutToChange() { captureSelection() }
        function onVisibleRowsChanged() { restoreSelection() }
        function onSearchQueryChanged() {
            if (!searchField.activeFocus || !directoryModel.searchQuery.length)
                searchField.text = directoryModel.searchQuery
        }
        function onSelectRowRequested(row) {
            root.selectSingle(row)
            Qt.callLater(function() {
                if (root.viewMode === "grid")
                    grid.positionViewAtIndex(row, GridView.Contain)
                else
                    listView.positionViewAtIndex(row, ListView.Contain)
            })
        }
        function onPropertiesReady(details, iconName) {
            if (!propertiesPopup.opened)
                return
            propertiesPopup.details = details
            propertiesPopup.iconName = iconName
        }
    }

    Popup {
        id: morePopup
        parent: Overlay.overlay
        padding: 8
        width: Math.min(242, Math.max(220, root.width - 24))
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        function openBelow(item) {
            const point = item.mapToItem(root.contentItem, item.width, item.height + 7)
            x = Math.max(12, Math.min(root.width - width - 12, point.x - width))
            y = Math.max(12, Math.min(root.height - height - 12, point.y))
            open()
        }

        background: FilesMaterial { cornerRadius: 18; baseColor: root.menuFill }

        height: Math.min(root.height-24, menuColumnmorePopup.implicitHeight+16)
        contentItem: Flickable {
            clip: true
            contentWidth: width
            contentHeight: menuColumnmorePopup.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
            id: menuColumnmorePopup
            width: parent.width
            spacing: 2

            MenuAction {
                label: "New Tab"
                iconName: "tab-new"
                onTriggered: { morePopup.close(); directoryModel.newTab() }
            }
            MenuAction {
                label: directoryModel.undoText
                iconName: "edit-undo"
                enabledState: directoryModel.canUndo
                onTriggered: { morePopup.close(); directoryModel.undoLastOperation() }
            }
            MenuAction {
                label: "Redo"
                iconName: "edit-redo"
                enabledState: directoryModel.canRedo
                onTriggered: { morePopup.close(); directoryModel.redoLastOperation() }
            }
            MenuAction {
                label: root.splitOpen ? "Close Split View" : "Split View"
                iconName: "view-split-left-right"
                onTriggered: { morePopup.close(); root.toggleSplit() }
            }
            MenuAction {
                label: "Open Terminal"
                iconName: "utilities-terminal"
                enabledState: String(directoryModel.currentUrl).indexOf("file:")===0
                onTriggered: { morePopup.close(); directoryModel.openTerminal(directoryModel.currentUrl) }
            }
            MenuAction {
                label: "Add Bookmark"
                iconName: "bookmark-new"
                enabledState: String(directoryModel.currentUrl).indexOf("file:")===0
                onTriggered: { morePopup.close(); placesController.addBookmark(directoryModel.currentUrl) }
            }
            MenuAction {
                label: "Reopen Closed Tab"
                iconName: "edit-undo"
                visible: directoryModel.canReopenTab
                onTriggered: { morePopup.close(); directoryModel.reopenClosedTab() }
            }
            MenuAction {
                label: "New Folder"
                iconName: "folder-new"
                enabledState: directoryModel.canMutateCurrentDirectory
                onTriggered: { morePopup.close(); namePopup.beginNewFolder() }
            }
            MenuAction {
                label: "New File"
                iconName: "document-new"
                enabledState: directoryModel.canMutateCurrentDirectory
                onTriggered: { morePopup.close(); namePopup.beginNewFile() }
            }
            MenuAction {
                label: "Paste"
                iconName: "edit-paste"
                enabledState: directoryModel.canPaste
                onTriggered: { morePopup.close(); directoryModel.paste() }
            }
            Rectangle { width: Math.min(226, morePopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                label: root.searchVisible ? "Hide Search" : "Search This Folder"
                iconName: "edit-find"
                checkedState: root.searchVisible
                onTriggered: {
                    morePopup.close()
                    if (root.searchVisible) {
                        root.searchVisible = false
                        directoryModel.searchQuery = ""
                    } else {
                        root.showSearch()
                    }
                }
            }
            MenuAction {
                label: directoryModel.showHidden ? "Hide Hidden Files" : "Show Hidden Files"
                iconName: "view-hidden"
                checkedState: directoryModel.showHidden
                onTriggered: { morePopup.close(); directoryModel.showHidden = !directoryModel.showHidden }
            }
            MenuAction {
                label: root.viewMode === "grid" ? "Switch to List View" : "Switch to Grid View"
                iconName: root.viewMode === "grid" ? "view-list-details" : "view-grid"
                onTriggered: {
                    morePopup.close()
                    root.viewMode = root.viewMode === "grid" ? "list" : "grid"
                }
            }
            Rectangle { width: Math.min(226, morePopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                label: "Sort by Name"
                enabledState: directoryModel.searchQuery.length === 0
                    && String(directoryModel.currentUrl).indexOf("timeline:") !== 0
                iconName: "view-sort-ascending"
                checkedState: directoryModel.sortKey === "name"
                onTriggered: { directoryModel.sortKey = "name" }
            }
            MenuAction {
                label: "Sort by Modified"
                enabledState: directoryModel.searchQuery.length === 0
                    && String(directoryModel.currentUrl).indexOf("timeline:") !== 0
                iconName: "view-sort-ascending"
                checkedState: directoryModel.sortKey === "modified"
                onTriggered: { directoryModel.sortKey = "modified" }
            }
            MenuAction {
                label: "Sort by Size"
                enabledState: directoryModel.searchQuery.length === 0
                    && String(directoryModel.currentUrl).indexOf("timeline:") !== 0
                iconName: "view-sort-ascending"
                checkedState: directoryModel.sortKey === "size"
                onTriggered: { directoryModel.sortKey = "size" }
            }
            MenuAction {
                label: "Sort by Type"
                enabledState: directoryModel.searchQuery.length === 0
                    && String(directoryModel.currentUrl).indexOf("timeline:") !== 0
                iconName: "view-sort-ascending"
                checkedState: directoryModel.sortKey === "type"
                onTriggered: { directoryModel.sortKey = "type" }
            }
            MenuAction {
                label: "Reverse Sort Order"
                enabledState: directoryModel.searchQuery.length === 0
                    && String(directoryModel.currentUrl).indexOf("timeline:") !== 0
                iconName: "view-sort-descending"
                checkedState: directoryModel.sortDescending
                onTriggered: { directoryModel.sortDescending = !directoryModel.sortDescending }
            }
            Rectangle { width: Math.min(226, morePopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                label: "Reload"
                iconName: "view-refresh"
                onTriggered: { morePopup.close(); directoryModel.reload() }
            }
            }
        }
    }

    Popup {
        id: contextPopup
        parent: Overlay.overlay
        padding: 8
        width: Math.min(242, Math.max(220, root.width - 24))
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        property url targetUrl: ""
        property int targetIndex: -1

        function openFor(index, item) {
            targetUrl = directoryModel.urlAt(index)
            targetIndex = index
            if (!root.isSelected(index))
                root.selectSingle(index)
            const point = item.mapToItem(root.contentItem, Math.min(item.width - 12, 110), 28)
            x = Math.max(12, Math.min(root.width - width - 12, point.x))
            y = Math.max(12, Math.min(root.height - height - 12, point.y))
            open()
        }

        background: FilesMaterial { cornerRadius: 18; baseColor: root.menuFill }

        height: Math.min(root.height-24, menuColumncontextPopup.implicitHeight+16)
        contentItem: Flickable {
            clip: true
            contentWidth: width
            contentHeight: menuColumncontextPopup.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
            id: menuColumncontextPopup
            width: parent.width
            spacing: 2

            MenuAction {
                label: "Open"
                iconName: "document-open"
                onTriggered: { contextPopup.close(); directoryModel.openIndex(contextPopup.targetIndex) }
            }
            MenuAction {
                label: "Open in New Tab"
                iconName: "document-open"
                visible: root.selectedCount === 1 && directoryModel.isDirectoryAt(contextPopup.targetIndex) && !root.trashView
                onTriggered: { const row=contextPopup.targetIndex; contextPopup.close(); directoryModel.openFolderInNewTab(row) }
            }
            MenuAction {
                label: "Open Containing Folder"
                iconName: "folder-open"
                visible: root.selectedCount === 1 && (directoryModel.searchQuery.length > 0 || String(directoryModel.currentUrl).indexOf("timeline:") === 0)
                enabledState: String(contextPopup.targetUrl).indexOf("file:") === 0
                onTriggered: { const row=contextPopup.targetIndex; contextPopup.close(); directoryModel.revealContainingFolder(row) }
            }
            MenuAction {
                label: "Rename"
                iconName: "edit-rename"
                enabledState: root.selectedCount === 1 && !root.trashView
                onTriggered: { const row = contextPopup.targetIndex; contextPopup.close(); namePopup.beginRename(row) }
            }
            MenuAction {
                visible: root.selectedCount > 1 && !root.trashView
                label: "Bulk Rename…"
                iconName: "edit-rename"
                onTriggered: { contextPopup.close(); bulkRenamePopup.begin() }
            }
            MenuAction {
                label: "Open With…"
                iconName: "maho-open-with"
                enabledState: root.selectedCount === 1 && !directoryModel.isDirectoryAt(contextPopup.targetIndex)
                onTriggered: {
                    const row = contextPopup.targetIndex
                    contextPopup.close()
                    openWithPopup.openFor(row)
                }
            }
            MenuAction {
                label: "Properties"
                iconName: "document-properties"
                enabledState: root.selectedCount > 0
                onTriggered: {
                    contextPopup.close()
                    propertiesPopup.details = ""
                    propertiesPopup.open()
                    directoryModel.requestSelectionProperties(root.selectedIndexes)
                }
            }
            MenuAction {
                label: "Open Terminal Here"
                iconName: "utilities-terminal"
                visible: root.selectedCount===1 && directoryModel.isDirectoryAt(contextPopup.targetIndex)
                onTriggered: { const url=contextPopup.targetUrl; contextPopup.close(); directoryModel.openTerminal(url) }
            }
            MenuAction {
                label: "Add Bookmark"
                iconName: "bookmark-new"
                visible: root.selectedCount===1 && directoryModel.isDirectoryAt(contextPopup.targetIndex)
                onTriggered: { const url=contextPopup.targetUrl; contextPopup.close(); placesController.addBookmark(url) }
            }
            Rectangle { width: Math.min(226, contextPopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                label: root.selectedCount > 1 ? "Copy " + root.selectedCount + " Items" : "Copy"
                iconName: "edit-copy"
                onTriggered: { contextPopup.close(); directoryModel.copyRows(root.selectedIndexes, false) }
            }
            MenuAction {
                label: root.selectedCount > 1 ? "Cut " + root.selectedCount + " Items" : "Cut"
                iconName: "edit-cut"
                onTriggered: { contextPopup.close(); directoryModel.copyRows(root.selectedIndexes, true) }
            }
            MenuAction {
                label: root.selectedCount > 1 ? "Duplicate " + root.selectedCount + " Items" : "Duplicate"
                iconName: "edit-copy"
                enabledState: root.selectedCount > 0
                onTriggered: { contextPopup.close(); directoryModel.duplicateRows(root.selectedIndexes) }
            }
            MenuAction {
                label: "Copy Path"
                iconName: "edit-copy-path"
                enabledState: root.selectedCount === 1
                onTriggered: { contextPopup.close(); directoryModel.copyPathIndex(contextPopup.targetIndex) }
            }
            MenuAction {
                label: "Paste Into Folder"
                iconName: "edit-paste"
                visible: root.selectedCount === 1 && directoryModel.isDirectoryAt(contextPopup.targetIndex) && !root.trashView
                enabledState: { const clipboardAvailable = directoryModel.canPaste; return contextPopup.opened && !directoryModel.operationBusy && directoryModel.canPasteInto(contextPopup.targetUrl) }
                onTriggered: { const url=contextPopup.targetUrl; contextPopup.close(); directoryModel.pasteInto(url) }
            }
            Rectangle { width: Math.min(226, contextPopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                visible: root.trashView
                label: "Restore to Original Location"
                iconName: "edit-undo"
                enabledState: root.selectedCount > 0 && !directoryModel.operationBusy
                onTriggered: { contextPopup.close(); directoryModel.restoreRows(root.selectedIndexes) }
            }
            MenuAction {
                visible: !root.trashView
                label: root.selectedCount > 1 ? "Move " + root.selectedCount + " Items to Trash" : "Move to Trash"
                iconName: "user-trash"
                destructive: true
                onTriggered: {
                    contextPopup.close()
                    directoryModel.trashRows(root.selectedIndexes)
                    root.clearSelection()
                }
            }
            MenuAction {
                visible: !root.trashView
                label: root.selectedCount > 1
                    ? "Delete " + root.selectedCount + " Items Permanently…"
                    : "Delete Permanently…"
                iconName: "edit-delete"
                destructive: true
                onTriggered: {
                    contextPopup.close()
                    deletePopup.confirmRows(root.selectedIndexes)
                }
            }
            }
        }
    }

    Popup {
        id: backgroundPopup
        parent: Overlay.overlay
        padding: 8
        width: Math.min(242, Math.max(220, root.width - 24))
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        function openAt(contentX, contentY) {
            const point = contentArea.mapToItem(root.contentItem, contentX, contentY)
            x = Math.max(12, Math.min(root.width - width - 12, point.x))
            y = Math.max(12, Math.min(root.height - height - 12, point.y))
            open()
        }

        background: FilesMaterial { cornerRadius: 18; baseColor: root.menuFill }

        contentItem: Column {
            spacing: 2

            MenuAction {
                label: "New Folder"
                iconName: "folder-new"
                enabledState: directoryModel.canMutateCurrentDirectory
                onTriggered: { backgroundPopup.close(); namePopup.beginNewFolder() }
            }
            MenuAction {
                label: "New File"
                iconName: "document-new"
                enabledState: directoryModel.canMutateCurrentDirectory
                onTriggered: { backgroundPopup.close(); namePopup.beginNewFile() }
            }
            MenuAction {
                label: "Paste"
                iconName: "edit-paste"
                enabledState: directoryModel.canPaste && directoryModel.canMutateCurrentDirectory
                onTriggered: { backgroundPopup.close(); directoryModel.paste() }
            }
            Rectangle { width: Math.min(226, backgroundPopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                label: root.searchVisible ? "Hide Search" : "Search This Folder"
                iconName: "edit-find"
                checkedState: root.searchVisible
                onTriggered: {
                    backgroundPopup.close()
                    if (root.searchVisible)
                        root.closeSearch()
                    else
                        root.showSearch()
                }
            }
            MenuAction {
                label: directoryModel.showHidden ? "Hide Hidden Files" : "Show Hidden Files"
                iconName: "view-hidden"
                checkedState: directoryModel.showHidden
                onTriggered: {
                    backgroundPopup.close()
                    directoryModel.showHidden = !directoryModel.showHidden
                }
            }
            MenuAction {
                label: root.viewMode === "grid" ? "Switch to List View" : "Switch to Grid View"
                iconName: root.viewMode === "grid" ? "view-list-details" : "view-grid"
                onTriggered: {
                    backgroundPopup.close()
                    root.viewMode = root.viewMode === "grid" ? "list" : "grid"
                }
            }
            Rectangle { width: Math.min(226, backgroundPopup.width - 16); height: 1; color: root.divider }
            MenuAction {
                label: "Reload"
                iconName: "view-refresh"
                onTriggered: { backgroundPopup.close(); directoryModel.reload() }
            }
        }
    }

    Popup {
        id: openWithPopup
        parent: Overlay.overlay
        modal: true
        focus: true
        padding: 16
        width: Math.min(438, Math.max(310, root.width - 28))
        height: Math.min(root.height - 20, 560, 170 + Math.max(1, Math.min(5, applications.length)) * 58 + (openError.length ? 32 : 0))
        anchors.centerIn: Overlay.overlay
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property int targetIndex: -1
        property url targetUrl: ""
        property var details: ({})
        property var applications: []
        property string openError: ""

        function openFor(row) {
            if (row < 0 || directoryModel.isDirectoryAt(row))
                return
            targetIndex = row
            details = directoryModel.openWithDetails(row)
            targetUrl = details.url || ""
            applications = details.applications || []
            rememberApplication.checked = false
            openError = ""
            openWithList.currentIndex = applications.length > 0 ? 0 : -1
            open()
            Qt.callLater(function() {
                if (applications.length > 0)
                    openWithList.forceActiveFocus()
            })
        }

        function launch(storageId) {
            const url = targetUrl
            if (rememberApplication.checked
                    && !directoryModel.setDefaultApplication(String(details.mimeType || ""), storageId)) {
                openError = directoryModel.operationMessage
                return
            }
            close()
            directoryModel.openWithApplicationUrl(url, storageId)
        }

        onClosed: {
            targetIndex = -1
            targetUrl = ""
            details = ({})
            applications = []
        }

        background: FilesMaterial { cornerRadius: 24; baseColor: root.menuFill }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    radius: 13
                    color: root.alpha(root.accent, root.lightMode ? 0.11 : 0.16)
                    border.width: 1
                    border.color: root.alpha(root.accent, 0.16)

                    Image {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        sourceSize: Qt.size(44, 44)
                        source: root.icon("maho-open-with")
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: "Open With"
                        color: root.foreground
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        text: String(openWithPopup.details.name || "")
                        color: root.alpha(root.muted, 0.90)
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
                    }
                }

                IconButton {
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: 12
                    iconName: "window-close"
                    tooltip: "Close"
                    onTriggered: openWithPopup.close()
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.divider }

            Text {
                visible: openWithPopup.applications.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: "No registered apps were found for this file type."
                color: root.alpha(root.muted, 0.90)
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.Wrap
            }

            ListView {
                id: openWithList
                visible: openWithPopup.applications.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                model: openWithPopup.applications
                boundsBehavior: Flickable.StopAtBounds
                focus: true
                keyNavigationEnabled: true
                Keys.onReturnPressed: {
                    if (currentIndex >= 0 && currentIndex < openWithPopup.applications.length)
                        openWithPopup.launch(openWithPopup.applications[currentIndex].storageId)
                }
                Keys.onEnterPressed: {
                    if (currentIndex >= 0 && currentIndex < openWithPopup.applications.length)
                        openWithPopup.launch(openWithPopup.applications[currentIndex].storageId)
                }

                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    width: openWithList.width
                    height: 54
                    radius: 15
                    color: appMouse.containsMouse || ListView.isCurrentItem
                        ? root.hoverFill
                        : "transparent"
                    border.width: 0
                    border.color: ListView.isCurrentItem
                        ? root.alpha(root.accent, 0.28)
                        : root.alpha(root.accent, 0.14)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 11
                        anchors.rightMargin: 11
                        spacing: 11

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 11
                            color: "transparent"

                            Image {
                                anchors.centerIn: parent
                                width: 30
                                height: 30
                                sourceSize: Qt.size(48, 48)
                                source: root.icon(modelData.iconName || "application-x-executable")
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                Layout.fillWidth: true
                                text: modelData.name || "Application"
                                color: root.foreground
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                            Text {
                                visible: String(modelData.genericName || "").length > 0
                                Layout.fillWidth: true
                                text: modelData.genericName || ""
                                color: root.alpha(root.muted, 0.78)
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            visible: modelData.isDefault === true
                            Layout.preferredWidth: defaultText.implicitWidth + 14
                            Layout.preferredHeight: 22
                            radius: 11
                            color: root.alpha(root.accent, root.lightMode ? 0.10 : 0.15)
                            Text {
                                id: defaultText
                                anchors.centerIn: parent
                                text: "Default"
                                color: root.alpha(root.foreground, 0.84)
                                font.pixelSize: 9
                                font.weight: Font.Medium
                            }
                        }


                    }

                    MouseArea {
                        id: appMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { openWithList.currentIndex = index; openWithPopup.launch(modelData.storageId) }
                    }
                }

                ScrollBar.vertical: MahoScrollBar {
                    thumbColor: root.alpha(root.foreground, 0.20)
                    thumbHoverColor: root.alpha(root.foreground, 0.36)
                    thumbPressedColor: root.alpha(root.foreground, 0.50)
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.divider }
            CheckBox {
                id: rememberApplication
                Layout.fillWidth: true
                visible: openWithPopup.applications.length > 0
                text: "Make default"
                font.pixelSize: 12
                spacing: 10
                padding: 3
                indicator: Rectangle {
                    x: rememberApplication.leftPadding
                    y: (rememberApplication.height-height)/2
                    width: 19; height: 19; radius: 6
                    color: rememberApplication.checked ? root.accent : root.alpha(root.foreground,.07)
                    border.width: rememberApplication.checked ? 0 : 1
                    border.color: root.alpha(root.foreground,.20)
                    ToolbarGlyph { anchors.centerIn: parent; symbol: "check"; visible: rememberApplication.checked; strokeColor: root.baseBackground; scale: .85 }
                }
                contentItem: Text {
                    text: rememberApplication.text
                    color: root.foreground
                    font: rememberApplication.font
                    leftPadding: rememberApplication.indicator.width+rememberApplication.spacing
                    verticalAlignment: Text.AlignVCenter
                }
                background: Item {}
            }
            Text {
                Layout.fillWidth: true
                visible: openWithPopup.openError.length > 0
                text: openWithPopup.openError
                color: root.accent
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
            CompactActionButton {
                Layout.alignment: Qt.AlignRight
                label: "Other application…"
                visible: openWithPopup.applications.length === 0
                onTriggered: {
                    const row = directoryModel.rowForUrl(openWithPopup.targetUrl)
                    openWithPopup.close()
                    if (row >= 0) directoryModel.openWithIndex(row)
                }
            }
        }
    }

    Popup {
        id: bookmarkPopup
        parent: Overlay.overlay
        padding: 8
        width: 238
        property url targetUrl: ""
        background: FilesMaterial { cornerRadius:18; baseColor:root.menuFill }
        contentItem: MenuAction {
            label: "Remove Bookmark"
            iconName: "edit-delete"
            onTriggered: { bookmarkPopup.close(); placesController.removeBookmark(bookmarkPopup.targetUrl) }
        }
    }

    Popup {
        id: propertiesPopup
        parent: Overlay.overlay
        modal: true
        focus: true
        padding: 18
        width: Math.min(440, Math.max(300, root.width - 24))
        anchors.centerIn: Overlay.overlay
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        property string details: ""
        property string iconName: "unknown"
        onClosed: directoryModel.cancelProperties()

        background: FilesMaterial { cornerRadius: 22; baseColor: root.menuFill }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Image {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    sourceSize: Qt.size(76, 76)
                    source: root.icon(propertiesPopup.iconName)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                Text {
                    Layout.fillWidth: true
                    text: "Properties"
                    color: root.foreground
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }
            }

            Text {
                Layout.fillWidth: true
                text: propertiesPopup.details
                color: root.alpha(root.foreground, 0.86)
                font.pixelSize: 12
                wrapMode: Text.Wrap
                lineHeight: 1.25
            }
        }
    }

    Popup {
        id: deletePopup
        parent: Overlay.overlay
        modal: true
        focus: true
        padding: 18
        width: Math.min(410, Math.max(290, root.width - 24))
        anchors.centerIn: Overlay.overlay
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        property string token: ""
        property var names: []

        function confirmRows(selectedRows) {
            const rows = root.normalizedIndexes(selectedRows)
            if (rows.length === 0)
                return
            const request = directoryModel.preparePermanentDelete(rows)
            const preparedToken = String(request.token || "")
            if (preparedToken === "")
                return
            token = preparedToken
            names = request.names || []
            open()
        }

        function targetSummary() {
            if (names.length <= 1)
                return ""
            const shown = []
            const limit = Math.min(names.length, 4)
            for (let i = 0; i < limit; ++i)
                shown.push(String(names[i]))
            if (names.length > limit)
                shown.push("…")
            return shown.join("  ·  ")
        }

        onClosed: {
            if (token !== "")
                directoryModel.cancelPermanentDelete(token)
            token = ""
            names = []
        }

        background: FilesMaterial { cornerRadius: 22; baseColor: root.menuFill }

        contentItem: ColumnLayout {
            spacing: 14

            Image {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                sourceSize: Qt.size(84, 84)
                source: root.icon("edit-delete")
            }

            Text {
                Layout.fillWidth: true
                text: deletePopup.names.length === 1
                    ? "Permanently delete “" + String(deletePopup.names[0]) + "”?"
                    : "Permanently delete " + deletePopup.names.length + " items?"
                color: root.foreground
                font.pixelSize: 16
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }

            Text {
                Layout.fillWidth: true
                visible: deletePopup.names.length > 1
                text: deletePopup.targetSummary()
                color: root.alpha(root.muted, 0.70)
                font.pixelSize: 11
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }

            Text {
                Layout.fillWidth: true
                text: "This is different from Trash and cannot be undone."
                color: root.alpha(root.muted, 0.82)
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                CompactActionButton { label: "Cancel"; onTriggered: deletePopup.close() }
                CompactActionButton {
                    label: "Delete"
                    primary: true
                    onTriggered: {
                        const confirmationToken = deletePopup.token
                        deletePopup.token = ""
                        deletePopup.names = []
                        deletePopup.close()
                        directoryModel.confirmPermanentDelete(confirmationToken)
                        root.clearSelection()
                    }
                }
            }
        }
    }

    Popup {
        id: namePopup
        parent: Overlay.overlay
        modal: true
        focus: true
        padding: 18
        width: Math.min(380, Math.max(280, root.width - 24))
        height: Math.min(root.height-16, 152 + (validationError.length ? 42 : 0))
        anchors.centerIn: Overlay.overlay
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string mode: "folder"
        property int targetIndex: -1
        property url targetUrl: ""
        property string targetIdentity: ""
        property string validationError: ""
        property int initialSelectionLength: -1

        function beginNewFolder() {
            mode = "folder"
            targetIndex = -1
            targetUrl = ""
            validationError = ""
            nameField.text = "New Folder"
            open()
            Qt.callLater(function() { nameField.forceActiveFocus(); nameField.selectAll() })
        }

        function beginNewFile() {
            mode = "file"
            targetIndex = -1
            targetUrl = ""
            validationError = ""
            nameField.text = "New File"
            open()
            Qt.callLater(function() { nameField.forceActiveFocus(); nameField.selectAll() })
        }

        function beginRename(row) {
            if (row < 0)
                return
            mode = "rename"
            targetIndex = row
            targetUrl = directoryModel.urlAt(row)
            targetIdentity = directoryModel.renameIdentity(row)
            validationError = ""
            initialSelectionLength = directoryModel.renameSelectionLength(row)
            nameField.text = directoryModel.nameAt(row)
            open()
            Qt.callLater(function() {
                nameField.forceActiveFocus()
                nameField.select(0, namePopup.initialSelectionLength)
            })
        }

        function submit() {
            if (directoryModel.operationBusy) {
                validationError = "Another file operation is running."
                return
            }
            if (mode === "rename" && !directoryModel.renameIdentityMatches(targetUrl, targetIdentity)) {
                validationError = "The original item changed. Reopen Rename."
                return
            }
            validationError = directoryModel.nameValidation(nameField.text, mode === "rename" ? targetUrl : "")
            if (validationError.length > 0) {
                nameField.forceActiveFocus()
                return
            }
            if (mode === "folder")
                directoryModel.createFolder(nameField.text)
            else if (mode === "file")
                directoryModel.createFile(nameField.text)
            else
                directoryModel.renameUrl(targetUrl, nameField.text)
            close()
        }

        background: FilesMaterial { cornerRadius: 22; baseColor: root.menuFill }

        contentItem: ColumnLayout {
            spacing: 12

            Text {
                Layout.fillWidth: true
                text: namePopup.mode === "folder"
                    ? "New Folder"
                    : namePopup.mode === "file" ? "New File" : "Rename"
                color: root.foreground
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                radius: 13
                color: root.alpha(root.foreground, nameField.activeFocus ? 0.075 : 0.045)
                border.width: 0

                TextField {
                    id: nameField
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    color: root.foreground
                    selectionColor: root.mix(root.surfaceElevated, root.accent, .58)
                    selectedTextColor: root.foreground
                    selectByMouse: true
                    background: Item {}
                    onTextEdited: namePopup.validationError = ""
                    Keys.onReturnPressed: event => { namePopup.submit(); event.accepted = true }
                    Keys.onEnterPressed: event => { namePopup.submit(); event.accepted = true }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: namePopup.validationError.length > 0
                Layout.preferredHeight: 32
                text: namePopup.validationError
                color: root.mix(root.foreground, root.accent, .65)
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                CompactActionButton { label: "Cancel"; onTriggered: namePopup.close() }
                CompactActionButton {
                    label: namePopup.mode === "rename" ? "Rename" : "Create"
                    primary: true
                    onTriggered: namePopup.submit()
                }
            }
        }
    }

    Popup {
        id: bulkRenamePopup
        parent: Overlay.overlay
        modal: true
        focus: true
        anchors.centerIn: Overlay.overlay
        padding: 18
        width: Math.min(root.width-24, 520)
        height: Math.min(root.height-24, 430)
        closePolicy: Popup.CloseOnEscape
        property var targets: []
        property var plan: ({})
        function refresh() {
            plan = renameMode.currentIndex===0 ? directoryModel.prepareBulkRename(targets,bulkPrefix.text)
                : directoryModel.prepareReplaceRename(targets,bulkPrefix.text,bulkReplacement.text,renameMode.currentIndex===2)
        }
        function begin() {
            targets = root.selectedIndexes.map(row => directoryModel.urlAt(row))
            renameMode.currentIndex=0
            bulkPrefix.text = "File"
            bulkReplacement.text=""
            refresh()
            open()
            Qt.callLater(function() { bulkPrefix.forceActiveFocus(); bulkPrefix.selectAll() })
        }
        function submit() {
            if (!plan.token || directoryModel.operationBusy) return
            const token = String(plan.token)
            directoryModel.confirmBulkRename(token)
            close()
        }
        onClosed: { directoryModel.cancelBulkRename(); targets=[]; plan=({}) }
        background: FilesMaterial { cornerRadius: 22; baseColor: root.menuFill }
        contentItem: ColumnLayout {
            spacing: 9
            Text { text: "Rename " + bulkRenamePopup.targets.length + " items"; color: root.foreground; font.pixelSize: 17; font.weight: Font.DemiBold }
            ComboBox {
                id: renameMode
                Layout.fillWidth: true
                model: ["Numbered names","Find and replace","Regular expression"]
                onActivated: { bulkPrefix.text=""; bulkRenamePopup.refresh() }
            }
            TextField {
                id: bulkPrefix
                Layout.fillWidth: true
                placeholderText: renameMode.currentIndex===0 ? "Name prefix" : "Find"
                color: root.foreground
                    selectionColor: root.mix(root.surfaceElevated, root.accent, .58)
                    selectedTextColor: root.foreground
                selectByMouse: true
                background: Rectangle { radius: 12; color: root.hoverFill }
                onTextEdited: bulkRenamePopup.refresh()
                onAccepted: bulkRenamePopup.submit()
            }
            TextField {
                id: bulkReplacement
                visible: renameMode.currentIndex!==0
                Layout.fillWidth: true
                placeholderText: "Replace with"
                color: root.foreground
                background: Rectangle { radius: 12; color: root.hoverFill }
                onTextEdited: bulkRenamePopup.refresh()
            }
            Text { Layout.fillWidth: true; visible: !!bulkRenamePopup.plan.error; text: bulkRenamePopup.plan.error || ""; color: root.accent; wrapMode: Text.Wrap; font.pixelSize: 12 }
            ListView {
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true; model: bulkRenamePopup.plan.preview || []
                delegate: RowLayout {
                    required property var modelData
                    width: ListView.view.width; height: 30
                    Text { Layout.fillWidth: true; text: modelData.oldName; color: root.muted; elide: Text.ElideMiddle; font.pixelSize: 12 }
                    Text { text: "→"; color: root.muted }
                    Text { Layout.fillWidth: true; text: modelData.newName; color: root.foreground; elide: Text.ElideMiddle; font.pixelSize: 12 }
                }
                ScrollBar.vertical: MahoScrollBar { thumbColor: root.alpha(root.foreground, 0.24) }
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                CompactActionButton { label: "Cancel"; onTriggered: bulkRenamePopup.close() }
                CompactActionButton { label: "Rename"; primary: true; enabled: !!bulkRenamePopup.plan.token && !directoryModel.operationBusy; opacity: enabled ? 1 : .45; onTriggered: bulkRenamePopup.submit() }
            }
        }
    }

    Rectangle {
        id: shell
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.min(28, Math.max(18, Math.min(root.width, root.height) * 0.06))
        color: "transparent"
        border.width: 0
        clip: true

        Keys.onPressed: function(event) { root.handleBrowseKey(event) }

        FilesMaterial {
            id: shellMaterial
            anchors.fill: parent
            cornerRadius: shell.radius
            windowMaterial: true
            topHeight: bodyLayout.y
            bottomHeight: footer.height
            sideWidth: root.effectiveSidebarWidth
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                id: toolbar
                Layout.fillWidth: true
                Layout.preferredHeight: root.height < 360 ? 58 : 72
                color: "transparent"

                DragHandler {
                    target: null
                    acceptedButtons: Qt.LeftButton
                    onActiveChanged: {
                        if (active)
                            root.startSystemMove()
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.divider
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.tinyToolbar ? 8 : 16
                    anchors.rightMargin: root.tinyToolbar ? 8 : 16
                    spacing: root.tinyToolbar ? 2 : 6

                    IconButton {
                        glyph: "back"
                        tooltip: "Back"
                        enabledState: directoryModel.canGoBack
                        onTriggered: directoryModel.goBack()
                    }
                    IconButton {
                        glyph: "forward"
                        tooltip: "Forward"
                        enabledState: directoryModel.canGoForward
                        onTriggered: directoryModel.goForward()
                    }
                    IconButton {
                        glyph: "up"
                        tooltip: "Up one folder"
                        visible: !root.tinyToolbar
                        onTriggered: directoryModel.goUp()
                    }
                    IconButton {
                        glyph: "home"
                        tooltip: "Home"
                        visible: !root.tinyToolbar
                        onTriggered: directoryModel.goHome()
                    }

                    Rectangle {
                        Layout.leftMargin: root.tinyToolbar ? 2 : 7
                        Layout.fillWidth: true
                        Layout.minimumWidth: 64
                        Layout.preferredHeight: root.height < 360 ? 38 : 44
                        radius: 16
                        color: root.alpha(root.foreground, pathField.activeFocus ? .075 : .045)
                        border.width: 0
                        Behavior on color { ColorAnimation { duration: 90 } }

                        Image {
                            anchors.left: parent.left
                            anchors.leftMargin: 13
                            anchors.verticalCenter: parent.verticalCenter
                            width: 17
                            height: 17
                            sourceSize: Qt.size(34, 34)
                            source: root.icon("folder-open")
                            opacity: 0.72
                            visible: parent.width >= 90
                        }

                        TextField {
                            id: pathField
                            anchors.fill: parent
                            anchors.leftMargin: parent.width >= 90 ? 38 : 10
                            anchors.rightMargin: 10
                            color: root.foreground
                    selectionColor: root.mix(root.surfaceElevated, root.accent, .58)
                    selectedTextColor: root.foreground
                            placeholderText: "Location"
                            placeholderTextColor: root.alpha(root.muted, 0.65)
                            font.pixelSize: 14
                            selectByMouse: true
                            background: Item {}

                            Component.onCompleted: text = directoryModel.displayPath
                            onActiveFocusChanged: {
                                if (activeFocus)
                                    selectAll()
                            }
                            onAccepted: {
                                directoryModel.openLocation(text)
                                text = directoryModel.displayPath
                                if (root.viewMode === "grid") grid.forceActiveFocus()
                                else listView.forceActiveFocus()
                            }
                            Keys.onEscapePressed: event => {
                                text = directoryModel.displayPath
                                if (root.viewMode === "grid") grid.forceActiveFocus()
                                else listView.forceActiveFocus()
                                event.accepted = true
                            }
                        }
                    }

                    IconButton {
                        glyph: "search"
                        tooltip: "Search"
                        activeState: root.searchVisible
                        onTriggered: {
                            if (root.searchVisible) {
                                root.closeSearch()
                            } else {
                                root.showSearch()
                            }
                        }
                    }

                    IconButton {
                        glyph: root.viewMode === "grid" ? "list" : "grid"
                        tooltip: root.viewMode === "grid" ? "List view" : "Grid view"
                        visible: !root.tinyToolbar
                        onTriggered: root.viewMode = root.viewMode === "grid" ? "list" : "grid"
                    }

                    IconButton {
                        glyph: "plus"
                        tooltip: "New tab (Ctrl+T)"
                        visible: !root.tinyToolbar
                        onTriggered: directoryModel.newTab()
                    }
                    IconButton {
                        id: moreButton
                        glyph: "more"
                        tooltip: "More"
                        onTriggered: morePopup.openBelow(moreButton)
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                visible: directoryModel.tabs.length > 1
                color: "transparent"
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                    ListView {
                        id: tabStrip
                        Layout.fillWidth: true; Layout.fillHeight: true
                        orientation: ListView.Horizontal; spacing: 5; clip: true
                        model: directoryModel.tabs
                        currentIndex: directoryModel.activeTab
                        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex,ListView.Contain)
                        delegate: Rectangle {
                            id: tab
                            required property int index
                            required property var modelData
                            width: Math.min(180,Math.max(100,tabStrip.width/Math.min(5,directoryModel.tabs.length)-5))
                            height: 34; radius: 10
                            color: index===directoryModel.activeTab ? root.alpha(root.foreground,.065) : tabHover.hovered ? root.hoverFill : "transparent"
                            Rectangle { anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(34,parent.width/3); height: 2; radius: 1; color: root.accent; visible: tab.index===directoryModel.activeTab }
                            Text { anchors.left: parent.left; anchors.right: tabClose.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 10; anchors.rightMargin: 4; text: tab.modelData.title; color: root.foreground; font.pixelSize: 12; elide: Text.ElideMiddle }
                            HoverHandler { id: tabHover }
                            MouseArea { anchors.left: parent.left; anchors.right: tabClose.left; anchors.top: parent.top; anchors.bottom: parent.bottom; onClicked: directoryModel.switchTab(tab.index) }
                            Rectangle {
                                id: tabClose
                                width: 24; height: 24; anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter; radius: 8
                                color: closeHover.hovered ? root.hoverFill : "transparent"
                                ToolbarGlyph { anchors.centerIn: parent; symbol: "close"; scale: .76; opacity: closeHover.hovered ? 1 : .64 }
                                HoverHandler { id: closeHover }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: directoryModel.closeTab(tab.index) }
                            }
                        }
                    }
                    IconButton { glyph: "plus"; tooltip: "New tab"; implicitWidth: 32; implicitHeight: 32; onTriggered: directoryModel.newTab() }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.searchVisible ? Math.min(54, Math.max(42, root.height * 0.13)) : 0
                visible: root.searchVisible
                color: "transparent"
                clip: true

                Behavior on Layout.preferredHeight {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.divider
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(180, Math.min(parent.width - 24, 620))
                    height: Math.min(38, parent.height - 8)
                    radius: 14
                    color: root.alpha(root.foreground, searchField.activeFocus ? .072 : .045)
                    border.width: 0
                    Behavior on color { ColorAnimation { duration: 90 } }

                    ToolbarGlyph {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "search"
                        opacity: .76
                    }

                    TextField {
                        id: searchField
                        anchors.fill: parent
                        anchors.leftMargin: 36
                        anchors.rightMargin: 42
                        color: root.foreground
                    selectionColor: root.mix(root.surfaceElevated, root.accent, .58)
                    selectedTextColor: root.foreground
                        placeholderText: "Search files"
                        placeholderTextColor: root.alpha(root.muted, 0.62)
                        background: Item {}
                        selectByMouse: true
                        onTextEdited: directoryModel.searchQuery = text
                        Keys.onEscapePressed: {
                            root.closeSearch()
                        }
                    }
                    IconButton {
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 30; implicitHeight: 30
                        glyph: "close"; tooltip: "Close search"
                        onTriggered: root.closeSearch()
                    }
                }
            }

            RowLayout {
                id: bodyLayout
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Rectangle {
                    Layout.preferredWidth: root.effectiveSidebarWidth
                    Layout.fillHeight: true
                    visible: !root.narrowWindow
                    color: "transparent"

                    Item {
                        id: recentPlace
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 12
                        height: 40

                        property bool exactCurrent: String(directoryModel.currentUrl) === "timeline:/recent"

                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: recentPlace.exactCurrent
                                ? root.selectedFill
                                : recentHover.hovered ? root.hoverFill : "transparent"
                            border.width: recentPlace.exactCurrent ? 1 : 0
                            border.color: root.selectedRim
                        }

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            spacing: 9

                            Image {
                                width: 18
                                height: 18
                                sourceSize: Qt.size(36, 36)
                                source: root.icon("document-open-recent")
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Recent"
                                color: root.foreground
                                font.pixelSize: 13
                            }
                        }

                        HoverHandler { id: recentHover }
                        TapHandler { onTapped: directoryModel.goRecent() }
                    }

                    ListView {
                        id: placesView
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: recentPlace.bottom
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 4
                        anchors.bottomMargin: 12
                        clip: true
                        model: placesModel
                        spacing: 2
                        onContentHeightChanged: contentY = root.boundedContentY(placesView, contentY)
                        onHeightChanged: contentY = root.boundedContentY(placesView, contentY)

                        ScrollBar.vertical: MahoScrollBar {
                            id: placesScrollBar
                            viewMoving: placesView.moving
                            thumbColor: root.alpha(root.foreground, 0.24)
                            thumbHoverColor: root.alpha(root.accent, 0.42)
                            thumbPressedColor: root.alpha(root.accent, 0.68)
                            trackColor: root.alpha(root.foreground, 0.045)
                        }

                        WheelHandler {
                            target: null
                            blocking: false
                            onWheel: placesScrollBar.noteActivity()
                        }

                        section.property: "group"
                        section.criteria: ViewSection.FullString

                        section.delegate: Item {
                            width: placesView.width
                            height: 38

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 6
                                text: section.toUpperCase()
                                color: root.alpha(root.muted, 0.65)
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.9
                            }
                        }

                        delegate: Item {
                            id: placeDelegate
                            required property int index
                            required property string display
                            required property url url
                            required property string iconName
                            required property bool isHidden

                            width: placesView.width
                            height: isHidden ? 0 : 38
                            visible: !isHidden

                            property bool exactCurrent: String(url) === String(directoryModel.currentUrl)
                            property bool deviceActionAvailable: placesController.canEject(index) || placesController.canTeardown(index)
                            property bool dropReady: false

                            Rectangle {
                                anchors.fill: parent
                                radius: 12
                                color: placeDelegate.dropReady
                                    ? root.alpha(root.accent, root.lightMode ? 0.18 : 0.22)
                                    : placeDelegate.exactCurrent
                                        ? root.selectedFill
                                        : placeHover.hovered ? root.hoverFill : "transparent"
                                border.width: placeDelegate.exactCurrent || placeDelegate.dropReady ? 1 : 0
                                border.color: placeDelegate.dropReady
                                    ? root.alpha(root.accent, 0.72)
                                    : root.selectedRim
                                Behavior on color { ColorAnimation { duration: 80 } }
                            }

                            Row {
                                anchors.left: parent.left
                                anchors.right: deviceAction.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.leftMargin: 10
                                anchors.rightMargin: 5
                                spacing: 9

                                Image {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 18
                                    height: 18
                                    sourceSize: Qt.size(36, 36)
                                    source: root.icon(placeDelegate.iconName)
                                    smooth: true
                                    mipmap: true
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 36
                                    text: placeDelegate.display
                                    color: root.foreground
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                id: deviceAction
                                anchors.right: parent.right
                                anchors.rightMargin: 5
                                anchors.verticalCenter: parent.verticalCenter
                                width: 26
                                height: 26
                                radius: 9
                                visible: placeDelegate.deviceActionAvailable || placesController.busyRow === placeDelegate.index
                                color: deviceHover.hovered ? root.hoverFill : "transparent"

                                Image {
                                    anchors.centerIn: parent
                                    width: 14
                                    height: 14
                                    source: root.icon("media-eject")
                                    visible: placesController.busyRow !== placeDelegate.index
                                    opacity: 0.72
                                }

                                BusyIndicator {
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    running: placesController.busyRow === placeDelegate.index
                                    visible: running
                                }

                                HoverHandler { id: deviceHover }
                                TapHandler {
                                    enabled: placesController.busyRow !== placeDelegate.index
                                    onTapped: {
                                        if (placesController.canEject(placeDelegate.index))
                                            placesController.eject(placeDelegate.index)
                                        else if (placesController.canTeardown(placeDelegate.index))
                                            placesController.teardown(placeDelegate.index)
                                    }
                                }
                            }

                            DropArea {
                                id: placeDrop
                                anchors.fill: parent
                                enabled: String(placeDelegate.url).length > 0
                                onEntered: function(drag) {
                                    placeDelegate.dropReady = root.acceptDrop(drag, placeDelegate.url)
                                }
                                onExited: placeDelegate.dropReady = false
                                onDropped: function(drop) {
                                    const accepted = root.performDrop(drop, placeDelegate.url)
                                    placeDelegate.dropReady = false
                                    if (!accepted)
                                        drop.accepted = false
                                }
                            }

                            HoverHandler { id: placeHover }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: {
                                    if(!placesController.canRemoveBookmark(placeDelegate.url))return
                                    bookmarkPopup.targetUrl=placeDelegate.url
                                    const pt=placeDelegate.mapToItem(root.contentItem,20,28)
                                    bookmarkPopup.x=Math.min(root.width-bookmarkPopup.width-8,pt.x)
                                    bookmarkPopup.y=Math.min(root.height-bookmarkPopup.height-8,pt.y)
                                    bookmarkPopup.open()
                                }
                            }
                            TapHandler {
                                acceptedButtons: Qt.LeftButton
                                enabled: !deviceHover.hovered
                                onTapped: placesController.activate(placeDelegate.index)
                            }
                        }
                    }
                }

                Item {
                    id: sidebarSplitter
                    Layout.preferredWidth: 7
                    Layout.fillHeight: true
                    visible: !root.narrowWindow
                    property real dragStartWidth: root.sidebarWidth

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: splitterHover.hovered || splitterDrag.active ? 2 : 1
                        color: splitterHover.hovered || splitterDrag.active
                            ? root.alpha(root.accent, 0.48)
                            : root.divider

                        Behavior on width { NumberAnimation { duration: 100 } }
                        Behavior on color { ColorAnimation { duration: 80 } }
                    }

                    HoverHandler {
                        id: splitterHover
                        cursorShape: Qt.SizeHorCursor
                    }

                    DragHandler {
                        id: splitterDrag
                        target: null
                        acceptedButtons: Qt.LeftButton
                        onActiveChanged: {
                            if (active)
                                sidebarSplitter.dragStartWidth = root.sidebarWidth
                        }
                        onTranslationChanged: {
                            if (active)
                                root.sidebarWidth = Math.max(180, Math.min(420, sidebarSplitter.dragStartWidth + translation.x))
                        }
                    }

                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        onDoubleTapped: root.sidebarWidth = 228
                    }
                }

                Rectangle {
                    id: contentArea
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: "transparent"
                    clip: true

                    GridView {
                        id: grid
                        objectName: "filesTestGrid"
                        z: 2
                        anchors.fill: parent
                        anchors.margins: root.width < 560 ? 10 : 18
                        cellWidth: root.width < 560 ? 112 : root.width < 820 ? 124 : 138
                        cellHeight: root.width < 560 ? 116 : root.width < 820 ? 120 : 124
                        clip: true
                        visible: root.viewMode === "grid"
                        model: directoryModel
                        boundsBehavior: Flickable.StopAtBounds
                        keyNavigationEnabled: false
                        focus: visible
                        Keys.onPressed: event => root.handleBrowseKey(event)

                        onContentHeightChanged: contentY = root.boundedContentY(grid, contentY)
                        onHeightChanged: contentY = root.boundedContentY(grid, contentY)

                        ScrollBar.vertical: MahoScrollBar {
                            id: gridScrollBar
                            viewMoving: grid.moving || gridWheelScroll.running
                            parent: contentArea
                            z: 90
                            anchors.top: grid.top
                            anchors.bottom: grid.bottom
                            anchors.right: grid.right
                            thumbColor: root.alpha(root.foreground, 0.24)
                            thumbHoverColor: root.alpha(root.accent, 0.44)
                            thumbPressedColor: root.alpha(root.accent, 0.72)
                            trackColor: root.alpha(root.foreground, 0.045)
                            onPressedChanged: {
                                if (pressed)
                                    gridWheelScroll.stop()
                            }
                        }

                        NumberAnimation {
                            id: gridWheelScroll
                            target: grid
                            property: "contentY"
                            duration: 105
                            easing.type: Easing.OutCubic
                        }

                        WheelHandler {
                            target: null
                            enabled: !gridScrollBar.pressed
                            blocking: true
                            onWheel: function(wheel) {
                                gridScrollBar.noteActivity()
                                root.handleAdaptiveWheel(
                                    grid,
                                    wheel,
                                    grid.cellHeight * 0.72,
                                    gridWheelScroll
                                )
                            }
                        }

                        delegate: Item {
                            id: fileDelegate
                            required property int index
                            required property string name
                            required property string parentPath
                            required property url url
                            required property string iconName
                            required property bool isDirectory
                            required property string mimeComment
                            required property string mimeType
                            required property url previewUrl
                            required property var modified
                            onModifiedChanged: {
                                if (!previewImage) return
                                previewImage.source = ""
                                previewImage.source = Qt.binding(function() { return fileDelegate.previewUrl })
                            }
                            Component.onCompleted: if (grid.visible) directoryModel.requestThumbnail(url)
                            onUrlChanged: if (grid.visible) directoryModel.requestThumbnail(url)
                            onVisibleChanged: if (visible && grid.visible) directoryModel.requestThumbnail(url)

                            width: grid.cellWidth
                            height: grid.cellHeight
                            // Explicit native DnD identity. The full-content DropArea is
                            // visually above this delegate, so C++ must not infer rows
                            // from the topmost hit item.
                            property int mahoFileRow: index
                            property bool selected: root.isSelected(index)
                            property bool folderDropReady: false

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 3
                                radius: 18
                                color: fileDelegate.folderDropReady
                                    ? root.alpha(root.accent, root.lightMode ? 0.18 : 0.22)
                                    : fileDelegate.selected
                                        ? root.selectedFill
                                        : fileHover.hovered ? root.hoverFill : "transparent"
                                border.width: fileDelegate.selected || fileDelegate.folderDropReady ? 1 : 0
                                border.color: fileDelegate.folderDropReady
                                    ? root.alpha(root.accent, 0.72)
                                    : root.selectedRim
                                Behavior on color { ColorAnimation { duration: 80 } }
                            }

                            Column {
                                anchors.fill: parent
                                anchors.topMargin: 10
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 7

                                Item {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: root.width < 560 ? 62 : 70
                                    height: width

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 12
                                        color: "transparent"
                                        clip: true
                                        visible: previewImage.status === Image.Ready

                                        Image {
                                            id: previewImage
                                            anchors.fill: parent
                                            source: fileDelegate.previewUrl
                                            cache: false
                                            sourceSize: Qt.size(140, 140)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            smooth: true
                                        }
                                    }

                                    Image {
                                        anchors.centerIn: parent
                                        width: root.width < 560 ? 54 : 62
                                        height: width
                                        visible: previewImage.status !== Image.Ready
                                        sourceSize: Qt.size(124, 124)
                                        source: root.icon(fileDelegate.iconName)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        mipmap: true
                                    }
                                }

                                Text {
                                    width: parent.width
                                    text: fileDelegate.name
                                    color: root.foreground
                                    horizontalAlignment: Text.AlignHCenter
                                    font.pixelSize: 12
                                    maximumLineCount: root.height < 330 || fileDelegate.parentPath.length > 0 ? 1 : 2
                                    wrapMode: Text.Wrap
                                    elide: Text.ElideMiddle
                                }
                                Text {
                                    width: parent.width
                                    visible: fileDelegate.parentPath.length > 0
                                    text: fileDelegate.parentPath
                                    color: root.muted
                                    font.pixelSize: 10
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideMiddle
                                }
                            }

                            HoverHandler { id: fileHover }
                            DropArea {
                                id: gridFolderDrop
                                anchors.fill: parent
                                enabled: fileDelegate.isDirectory
                                onEntered: function(drag) {
                                    fileDelegate.folderDropReady = root.acceptDrop(drag, fileDelegate.url)
                                    if (fileDelegate.folderDropReady)
                                        root.folderDropTargetUrl = String(fileDelegate.url)
                                }
                                onExited: {
                                    fileDelegate.folderDropReady = false
                                    if (root.folderDropTargetUrl === String(fileDelegate.url))
                                        root.folderDropTargetUrl = ""
                                }
                                onDropped: function(drop) {
                                    const accepted = root.performDrop(drop, fileDelegate.url)
                                    fileDelegate.folderDropReady = false
                                    if (root.folderDropTargetUrl === String(fileDelegate.url))
                                        root.folderDropTargetUrl = ""
                                    if (!accepted)
                                        drop.accepted = false
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.contentScrollbarDragging
                                acceptedButtons: Qt.LeftButton
                                onClicked: function(mouse) {
                                    grid.forceActiveFocus()
                                    root.selectClicked(fileDelegate.index, mouse.modifiers)
                                }
                                onDoubleClicked: function(mouse) {
                                    root.selectSingle(fileDelegate.index)
                                    directoryModel.openIndex(fileDelegate.index)
                                    mouse.accepted = true
                                }
                            }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                enabled: !root.contentScrollbarDragging
                                onTapped: contextPopup.openFor(fileDelegate.index, fileDelegate)
                            }
                        }

                        Keys.onReturnPressed: {
                            if (root.selectedIndex >= 0)
                                directoryModel.openIndex(root.selectedIndex)
                        }
                        Keys.onEnterPressed: {
                            if (root.selectedIndex >= 0)
                                directoryModel.openIndex(root.selectedIndex)
                        }
                    }

                    Item {
                        id: listPanel
                        z: 2
                        anchors.fill: parent
                        anchors.margins: root.width < 560 ? 8 : 16
                        visible: root.viewMode === "list"

                        Rectangle {
                            id: listHeader
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: 38
                            radius: 12
                            color: root.alpha(root.foreground, 0.025)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 12

                                Text { Layout.fillWidth: true; text: "Name"; color: root.alpha(root.muted, 0.72); font.pixelSize: 11 }
                                Text { visible: contentArea.width >= 520; Layout.preferredWidth: 100; text: "Size"; color: root.alpha(root.muted, 0.72); font.pixelSize: 11 }
                                Text { visible: contentArea.width >= 700; Layout.preferredWidth: 150; text: "Type"; color: root.alpha(root.muted, 0.72); font.pixelSize: 11 }
                                Text { visible: contentArea.width >= 880; Layout.preferredWidth: 180; text: "Modified"; color: root.alpha(root.muted, 0.72); font.pixelSize: 11 }
                            }
                        }

                        ListView {
                            id: listView
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: listHeader.bottom
                            anchors.bottom: parent.bottom
                            anchors.topMargin: 4
                            clip: true
                            model: directoryModel
                            spacing: 1
                            focus: visible
                            keyNavigationEnabled: false
                            Keys.onPressed: event => root.handleBrowseKey(event)

                            onContentHeightChanged: contentY = root.boundedContentY(listView, contentY)
                            onHeightChanged: contentY = root.boundedContentY(listView, contentY)

                            ScrollBar.vertical: MahoScrollBar {
                                id: listScrollBar
                                viewMoving: listView.moving || listWheelScroll.running
                                z: 90
                                thumbColor: root.alpha(root.foreground, 0.24)
                                thumbHoverColor: root.alpha(root.accent, 0.44)
                                thumbPressedColor: root.alpha(root.accent, 0.72)
                                trackColor: root.alpha(root.foreground, 0.045)
                                onPressedChanged: {
                                    if (pressed)
                                        listWheelScroll.stop()
                                }
                            }

                            NumberAnimation {
                                id: listWheelScroll
                                target: listView
                                property: "contentY"
                                duration: 105
                                easing.type: Easing.OutCubic
                            }

                            WheelHandler {
                                target: null
                                enabled: !listScrollBar.pressed
                                blocking: true
                                onWheel: function(wheel) {
                                    listScrollBar.noteActivity()
                                    root.handleAdaptiveWheel(
                                        listView,
                                        wheel,
                                        88,
                                        listWheelScroll
                                    )
                                }
                            }

                            delegate: Item {
                                id: listDelegate
                                required property int index
                                required property string name
                            required property string parentPath
                                required property url url
                                required property bool isDirectory
                                required property string iconName
                                required property string sizeText
                                required property string mimeComment
                                required property string modifiedText
                                required property url previewUrl
                            required property var modified
                            onModifiedChanged: {
                                if (!listPreviewImage) return
                                listPreviewImage.source = ""
                                listPreviewImage.source = Qt.binding(function() { return listDelegate.previewUrl })
                            }
                            Component.onCompleted: if (listView.visible) directoryModel.requestThumbnail(url)
                            onUrlChanged: if (listView.visible) directoryModel.requestThumbnail(url)
                            onVisibleChanged: if (visible && listView.visible) directoryModel.requestThumbnail(url)

                                width: listView.width
                                height: 44
                                property int mahoFileRow: index
                                property bool selected: root.isSelected(index)
                                property bool folderDropReady: false

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 11
                                    color: listDelegate.folderDropReady
                                        ? root.alpha(root.accent, root.lightMode ? 0.18 : 0.22)
                                        : listDelegate.selected
                                            ? root.selectedFill
                                            : listHover.hovered ? root.hoverFill : "transparent"
                                    border.width: listDelegate.selected || listDelegate.folderDropReady ? 1 : 0
                                    border.color: listDelegate.folderDropReady
                                        ? root.alpha(root.accent, 0.72)
                                        : root.selectedRim
                                    Behavior on color { ColorAnimation { duration: 80 } }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 14
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Image {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            sourceSize: Qt.size(48, 48)
                                            source: root.icon(listDelegate.iconName)
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            smooth: true
                                            Image {
                                                anchors.fill: parent
                                                id: listPreviewImage
                                                source: listDelegate.previewUrl
                                                cache: false
                                                sourceSize: Qt.size(48,48)
                                                fillMode: Image.PreserveAspectFit
                                                asynchronous: true
                                                visible: status === Image.Ready
                                            }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: listDelegate.name + (listDelegate.parentPath.length > 0 ? "  /  " + listDelegate.parentPath : "")
                                            color: root.foreground
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Text { visible: contentArea.width >= 520; Layout.preferredWidth: 100; text: listDelegate.sizeText; color: root.alpha(root.muted, 0.82); font.pixelSize: 11; elide: Text.ElideRight }
                                    Text { visible: contentArea.width >= 700; Layout.preferredWidth: 150; text: listDelegate.mimeComment; color: root.alpha(root.muted, 0.82); font.pixelSize: 11; elide: Text.ElideRight }
                                    Text { visible: contentArea.width >= 880; Layout.preferredWidth: 180; text: listDelegate.modifiedText; color: root.alpha(root.muted, 0.82); font.pixelSize: 11; elide: Text.ElideRight }
                                }

                                HoverHandler { id: listHover }
                                DropArea {
                                    id: listFolderDrop
                                    anchors.fill: parent
                                    enabled: listDelegate.isDirectory
                                    onEntered: function(drag) {
                                        listDelegate.folderDropReady = root.acceptDrop(drag, listDelegate.url)
                                        if (listDelegate.folderDropReady)
                                            root.folderDropTargetUrl = String(listDelegate.url)
                                    }
                                    onExited: {
                                        listDelegate.folderDropReady = false
                                        if (root.folderDropTargetUrl === String(listDelegate.url))
                                            root.folderDropTargetUrl = ""
                                    }
                                    onDropped: function(drop) {
                                        const accepted = root.performDrop(drop, listDelegate.url)
                                        listDelegate.folderDropReady = false
                                        if (root.folderDropTargetUrl === String(listDelegate.url))
                                            root.folderDropTargetUrl = ""
                                        if (!accepted)
                                            drop.accepted = false
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !root.contentScrollbarDragging
                                    acceptedButtons: Qt.LeftButton
                                    onClicked: function(mouse) {
                                        listView.forceActiveFocus()
                                    root.selectClicked(listDelegate.index, mouse.modifiers)
                                    }
                                    onDoubleClicked: function(mouse) {
                                        root.selectSingle(listDelegate.index)
                                        directoryModel.openIndex(listDelegate.index)
                                        mouse.accepted = true
                                    }
                                }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    enabled: !root.contentScrollbarDragging
                                    onTapped: contextPopup.openFor(listDelegate.index, listDelegate)
                                }
                            }

                            Keys.onReturnPressed: {
                                if (root.selectedIndex >= 0)
                                    directoryModel.openIndex(root.selectedIndex)
                            }
                            Keys.onEnterPressed: {
                                if (root.selectedIndex >= 0)
                                    directoryModel.openIndex(root.selectedIndex)
                            }
                        }
                    }

                    MouseArea {
                        id: rubberSelectInput
                        anchors.fill: parent
                        anchors.rightMargin: 12
                        z: 47
                        enabled: !root.contentScrollbarDragging
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        // Do not propagate the synthetic click generated when
                        // a marquee ends over a file. Doing so collapses the
                        // freshly selected group to the file under M1 release.
                        propagateComposedEvents: false
                        preventStealing: true
                        property var activeView: null

                        onPressed: function(mouse) {
                            const view = root.selectionViewAt(mouse.x, mouse.y)
                            if (!view || root.rowAtContentPoint(view, mouse.x, mouse.y) >= 0) {
                                mouse.accepted = false
                                activeView = null
                                return
                            }

                            if (mouse.button === Qt.RightButton) {
                                activeView = null
                                root.clearSelection()
                                backgroundPopup.openAt(mouse.x, mouse.y)
                                mouse.accepted = true
                                return
                            }

                            activeView = view
                            root.beginBackgroundSelection(view, mouse.x, mouse.y, mouse.modifiers)
                            mouse.accepted = true
                        }

                        onPositionChanged: function(mouse) {
                            if (pressed && activeView)
                                root.updateBackgroundSelection(activeView, mouse.x, mouse.y)
                        }

                        onReleased: function(mouse) {
                            if (activeView) {
                                root.endBackgroundSelection()
                                mouse.accepted = true
                            }
                            activeView = null
                        }

                        onCanceled: {
                            root.endBackgroundSelection()
                            activeView = null
                        }

                        onWheel: function(wheel) {
                            wheel.accepted = false
                        }
                    }

                    Rectangle {
                        id: rubberSelection
                        z: 48
                        visible: root.selectionDragActive
                        x: Math.min(root.selectionDragStartX, root.selectionDragCurrentX)
                        y: Math.min(root.selectionDragStartY, root.selectionDragCurrentY)
                        width: Math.abs(root.selectionDragCurrentX - root.selectionDragStartX)
                        height: Math.abs(root.selectionDragCurrentY - root.selectionDragStartY)
                        radius: 8
                        color: root.alpha(root.accent, root.lightMode ? 0.10 : 0.12)
                        border.width: 1
                        border.color: root.alpha(root.accent, 0.48)
                    }

                    DropArea {
                        id: contentDropArea
                        anchors.fill: parent
                        z: 1

                        onEntered: function(drag) {
                            root.acceptDrop(drag, directoryModel.currentUrl)
                        }

                        onDropped: function(drop) {
                            root.performDrop(drop, directoryModel.currentUrl)
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        z: 49
                        visible: contentDropArea.containsDrag && root.folderDropTargetUrl.length === 0
                        color: root.alpha(root.accent, 0.055)
                        border.width: 2
                        border.color: root.alpha(root.accent, 0.30)
                        radius: 18

                        Text {
                            anchors.centerIn: parent
                            text: "Drop files here"
                            color: root.foreground
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                        }
                    }

                    BusyIndicator {
                        anchors.centerIn: parent
                        running: directoryModel.loading && grid.count === 0
                        visible: running
                    }

                    Column {
                        anchors.centerIn: parent
                        width: Math.max(180, Math.min(parent.width - 40, 420))
                        spacing: 8
                        visible: !directoryModel.loading
                            && directoryModel.errorString.length === 0
                            && placesController.errorString.length === 0
                            && grid.count === 0

                        Image {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 42
                            height: 42
                            source: root.icon(directoryModel.searchQuery.length > 0 ? "edit-find" : "folder-open")
                            opacity: 0.70
                        }
                        Text {
                            width: parent.width
                            text: directoryModel.searchQuery.length > 0 ? "No results" : "This folder is empty"
                            color: root.foreground
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Text {
                            width: parent.width
                            visible: directoryModel.searchQuery.length > 0
                            text: "Try a different name, type, or path."
                            color: root.alpha(root.muted, 0.76)
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        width: Math.max(180, Math.min(parent.width - 40, 460))
                        spacing: 10
                        visible: grid.count === 0 && (directoryModel.errorString.length > 0 || placesController.errorString.length > 0)

                        Image {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 38
                            height: 38
                            source: root.icon("dialog-error")
                            opacity: 0.74
                        }
                        Text {
                            width: parent.width
                            text: "Couldn’t open this location"
                            color: root.foreground
                            font.pixelSize: root.width < 480 ? 15 : 18
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Text {
                            width: parent.width
                            text: placesController.errorString.length > 0 ? placesController.errorString : directoryModel.errorString
                            color: root.alpha(root.muted, 0.78)
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    visible: root.splitOpen && root.width>=700
                    color: root.divider
                }
                ColumnLayout {
                    visible: root.splitOpen && root.width>=700
                    Layout.preferredWidth: Math.max(220,(bodyLayout.width-root.effectiveSidebarWidth)*.42)
                    Layout.fillHeight: true
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        IconButton { glyph: "back"; tooltip: "Back"; enabledState: secondaryModel.canGoBack; onTriggered: secondaryModel.goBack() }
                        IconButton { glyph: "up"; tooltip: "Parent"; onTriggered: secondaryModel.goUp() }
                        TextField {
                            id: splitPath
                            Layout.fillWidth: true
                            text: secondaryModel.displayPath
                            color: root.foreground
                            selectByMouse: true
                            background: Rectangle { radius: 10; color: root.hoverFill }
                            onAccepted: secondaryModel.openLocation(text)
                            Connections { target:secondaryModel; function onCurrentUrlChanged(){ splitPath.text=secondaryModel.displayPath } }
                        }
                        IconButton { glyph:"close"; tooltip:"Close split view"; onTriggered:root.splitOpen=false }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        CompactActionButton { label:"Copy to"; enabled:root.selectedCount>0 && !directoryModel.operationBusy; onTriggered:directoryModel.transferSelection(root.selectedIndexes,secondaryModel.currentUrl,false) }
                        CompactActionButton { label:"Move to"; enabled:root.selectedCount>0 && !directoryModel.operationBusy; onTriggered:directoryModel.transferSelection(root.selectedIndexes,secondaryModel.currentUrl,true) }
                        CompactActionButton { label:"Swap"; onTriggered:{ const old=directoryModel.currentUrl; directoryModel.openUrl(secondaryModel.currentUrl); secondaryModel.openUrl(old) } }
                    }
                    ListView {
                        Layout.fillWidth: true; Layout.fillHeight:true
                        clip:true; model:secondaryModel
                        delegate: Rectangle {
                            required property string name
                            required property string iconName
                            required property bool isDirectory
                            required property int index
                            width: ListView.view.width; height:36; radius:8
                            color: splitHover.hovered?root.hoverFill:"transparent"
                            RowLayout {
                                anchors.fill:parent; anchors.margins:5
                                Image { Layout.preferredWidth:22; Layout.preferredHeight:22; source:root.icon(iconName) }
                                Text { Layout.fillWidth:true; text:name; color:root.foreground; elide:Text.ElideMiddle; font.pixelSize:12 }
                            }
                            HoverHandler { id:splitHover }
                            TapHandler { onDoubleTapped: secondaryModel.openIndex(index) }
                        }
                        ScrollBar.vertical: MahoScrollBar { thumbColor:root.alpha(root.foreground,.24) }
                        DropArea {
                            anchors.fill:parent
                            onDropped: function(drop) { root.performDrop(drop,secondaryModel.currentUrl) }
                        }
                    }
                    Text { Layout.fillWidth:true; visible:secondaryModel.errorString.length>0; text:secondaryModel.errorString; color:root.muted; wrapMode:Text.Wrap }
                }
            }

            Rectangle {
                id: footer
                Layout.fillWidth: true
                Layout.preferredHeight: root.height < 320 ? 32 : 40
                color: "transparent"

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: root.divider
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.tinyToolbar ? 10 : 20
                    anchors.rightMargin: root.tinyToolbar ? 10 : 20

                    Text {
                        text: root.selectedCount > 0
                            ? root.selectedCount + " selected / " + grid.count + (grid.count === 1 ? " item" : " items")
                            : grid.count + (grid.count === 1 ? " item" : " items")
                        color: root.alpha(root.muted, root.selectedCount > 0 ? 0.92 : 0.76)
                        font.pixelSize: 11
                    }

                    Item { Layout.fillWidth: true }

                    BusyIndicator {
                        Layout.preferredWidth: 16; Layout.preferredHeight: 16
                        visible: directoryModel.loading && !directoryModel.operationBusy
                        running: visible
                    }
                    Text {
                        visible: directoryModel.loading && !directoryModel.operationBusy
                        text: directoryModel.searchQuery.length > 0 ? "Searching…" : "Loading…"
                        color: root.muted
                        font.pixelSize: 11
                    }

                    Text {
                        visible: (root.closeBlockedByOperation || directoryModel.operationMessage.length > 0 || placesController.errorString.length > 0 || directoryModel.errorString.length > 0) && root.width >= 520
                            && !(directoryModel.loading && directoryModel.operationMessage.indexOf("Searching ") === 0)
                        Layout.maximumWidth: root.width * .48
                        text: root.closeBlockedByOperation ? "Finish or cancel the current operation before closing." : placesController.errorString || directoryModel.errorString || directoryModel.operationMessage
                        color: root.alpha(root.foreground, 0.72)
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: directoryModel.operationBusy && directoryModel.operationProgress >= 0
                        text: directoryModel.operationProgress + "%"
                        color: root.alpha(root.foreground, 0.74)
                        font.pixelSize: 11
                    }

                    BusyIndicator {
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        running: directoryModel.operationBusy && directoryModel.operationProgress < 0
                        visible: running
                    }

                    Rectangle {
                        visible: directoryModel.canCancelOperation
                        Layout.preferredWidth: 58
                        Layout.preferredHeight: 26
                        radius: 9
                        color: cancelOperationHover.hovered ? root.hoverFill : root.alpha(root.foreground, 0.035)
                        border.width: 1
                        border.color: root.alpha(root.foreground, 0.08)

                        Text {
                            anchors.centerIn: parent
                            text: "Cancel"
                            color: root.foreground
                            font.pixelSize: 11
                        }
                        HoverHandler { id: cancelOperationHover }
                        TapHandler { onTapped: directoryModel.cancelOperation() }
                    }

                    Text {
                        visible: directoryModel.showHidden && root.width >= 600
                        text: "Hidden visible"
                        color: root.alpha(root.accent, 0.82)
                        font.pixelSize: 11
                    }
                }
            }
        }
    }

    WindowResizeHandle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 7
        edges: Qt.LeftEdge
        resizeCursor: Qt.SizeHorCursor
    }
    WindowResizeHandle {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 7
        edges: Qt.RightEdge
        resizeCursor: Qt.SizeHorCursor
    }
    WindowResizeHandle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 7
        edges: Qt.TopEdge
        resizeCursor: Qt.SizeVerCursor
    }
    WindowResizeHandle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 7
        edges: Qt.BottomEdge
        resizeCursor: Qt.SizeVerCursor
    }

    WindowResizeHandle {
        anchors.left: parent.left
        anchors.top: parent.top
        width: 13
        height: 13
        edges: Qt.LeftEdge | Qt.TopEdge
        resizeCursor: Qt.SizeFDiagCursor
    }
    WindowResizeHandle {
        anchors.right: parent.right
        anchors.top: parent.top
        width: 13
        height: 13
        edges: Qt.RightEdge | Qt.TopEdge
        resizeCursor: Qt.SizeBDiagCursor
    }
    WindowResizeHandle {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: 13
        height: 13
        edges: Qt.LeftEdge | Qt.BottomEdge
        resizeCursor: Qt.SizeBDiagCursor
    }
    WindowResizeHandle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 13
        height: 13
        edges: Qt.RightEdge | Qt.BottomEdge
        resizeCursor: Qt.SizeFDiagCursor
    }
}
