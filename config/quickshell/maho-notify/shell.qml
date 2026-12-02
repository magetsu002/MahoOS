//@ pragma ShellId maho-notify

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    property bool centerOpen: false
    property bool centerPresented: false
    property bool centerDragging: false
    property bool adaptiveQuiet: false
    property string adaptiveContext: ""
    readonly property real centerMarginX: 16
    readonly property real centerMarginY: 46
    readonly property int centerWing: 44
    readonly property int centerScreenHeight: centerOverlay.screen ? centerOverlay.screen.height : 1000
    readonly property int centerScreenWidth: centerOverlay.screen ? centerOverlay.screen.width : 1600
    readonly property int centerBodyHeight: Math.min(820, Math.max(1, centerScreenHeight - centerWing * 2 - 24))
    readonly property int centerCarrierHeight: centerBodyHeight + centerWing * 2
    readonly property int centerWidth: Math.min(486, centerScreenWidth)
    readonly property int centerTop: Math.max(0, Math.round((centerScreenHeight - centerCarrierHeight) / 2))

    readonly property string stateBase: {
        const configured = Quickshell.env("XDG_STATE_HOME")
        return configured && String(configured) !== ""
            ? String(configured)
            : Quickshell.env("HOME") + "/.local/state"
    }
    readonly property string dockEdge:
        dockState.edge === "left" || dockState.edge === "right"
            || dockState.edge === "top" || dockState.edge === "bottom"
            ? dockState.edge : "top"
    readonly property real dockPosition: {
        const numeric = Number(dockState.position)
        if (!isFinite(numeric))
            return 0.5
        return Math.max(0.08, Math.min(0.92, numeric))
    }
    readonly property bool dockOccupiesRightSide:
        dockEdge === "right"
            || ((dockEdge === "top" || dockEdge === "bottom") && dockPosition > 0.5)

    function clamp(value, minimum, maximum) {
        return Math.max(minimum, Math.min(maximum, value))
    }

    function surfaceX(containerWidth, surfaceWidth, margin) {
        if (dockOccupiesRightSide)
            return margin
        return Math.max(margin, containerWidth - surfaceWidth - margin)
    }

    function centerSurfaceItem() {
        return centerLoader.item
    }

    function maximumCenterX() {
        const surface = centerSurfaceItem()
        const surfaceWidth = surface ? surface.width : 520
        return Math.max(centerMarginX, centerOverlay.width - surfaceWidth - centerMarginX)
    }

    function maximumCenterY() {
        const surface = centerSurfaceItem()
        const surfaceHeight = surface ? surface.height : 460
        return Math.max(centerMarginY, centerOverlay.height - surfaceHeight - centerMarginY)
    }

    function applyCenterPlacement() {
        const surface = centerSurfaceItem()
        if (!surface) return
        surface.x = 0
        surface.y = centerWing + Math.round((centerBodyHeight-surface.height)/2)
    }

    function persistCenterPlacement() {
        const surface = centerSurfaceItem()
        if (!surface)
            return
        const maxX = maximumCenterX()
        const maxY = maximumCenterY()
        surface.x = clamp(surface.x, centerMarginX, maxX)
        surface.y = clamp(surface.y, centerMarginY, maxY)
        const spanX = Math.max(0, maxX - centerMarginX)
        const spanY = Math.max(0, maxY - centerMarginY)
        centerPlacement.normalizedX = spanX > 0 ? (surface.x - centerMarginX) / spanX : 0.5
        centerPlacement.normalizedY = spanY > 0 ? (surface.y - centerMarginY) / spanY : 0.5
        centerPlacement.valid = true
    }

    FileView {
        path: root.stateBase + "/quickshell/by-shell/maho-shell/dock.json"
        watchChanges: true
        blockLoading: true
        onFileChanged: {
            reload()
            if (!centerPlacement.valid && root.centerOpen && !root.centerDragging)
                Qt.callLater(root.applyCenterPlacement)
        }

        JsonAdapter {
            id: dockState
            property int version: 1
            property string edge: "top"
            property real position: 0.5
        }
    }

    FileView {
        path: Quickshell.statePath("center-position.json")
        blockLoading: true
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: centerPlacement
            property int version: 1
            property bool valid: false
            property real normalizedX: 0.5
            property real normalizedY: 0.5
        }
    }

    NotifyTheme { id: theme }
    UpdateAttention { }
    AppIdentityResolver { id: appIdentityResolver }
    NotificationModel { id: notificationModel }

    // The center lives inside a Loader-owned Component. Bind through root-level
    // references so property names cannot self-resolve inside the Component.
    readonly property var centerThemeRef: theme
    readonly property var centerHistoryModelRef: historyModel
    readonly property var centerIdentityResolverRef: appIdentityResolver

    HistoryModel {
        id: historyModel
        adaptiveQuiet: root.adaptiveQuiet
        identityResolver: appIdentityResolver
        onDndEnabledChanged: {
            notificationModel.reconcilePresentation(historyModel, dndEnabled, root.adaptiveQuiet, root.adaptiveContext)
            if (!dndEnabled && !root.adaptiveQuiet)
                releaseUntilFree()
        }
        onReplayRequested: entry => {
            if (notificationModel.showHistoryEntry(entry))
                root.closeCenter()
        }
    }

    NotificationService {
        id: notificationService
        onNotificationReceived: notification => {
            const decision = historyModel.presentationDecision(
                notification, historyModel.dndEnabled, root.adaptiveQuiet, root.adaptiveContext
            )
            historyModel.record(
                notification, decision.held, decision.holdReason, decision.deliveryMode
            )
            notificationModel.enqueue(notification, decision.suppress)
        }
    }

    IpcHandler {
        target: "notify"

        function visibleCount(): int {
            return notificationModel.visibleCount
        }

        function queuedCount(): int {
            return notificationModel.queuedCount
        }

        function livePopupCount(): int {
            return notificationModel.livePopupCount
        }

        function droppedPopupCount(): int {
            return notificationModel.droppedPopupCount
        }

        function suppressedPopupCount(): int {
            return notificationModel.suppressedPopupCount
        }

        function historyCount(): int {
            return historyModel.retainedCount
        }

        function unreadCount(): int {
            return historyModel.unreadCount
        }

        function settingsStatus(): string {
            return JSON.stringify({
                dnd: historyModel.dndEnabled,
                adaptive_quiet: root.adaptiveQuiet,
                history_count: historyModel.retainedCount,
                unread_count: historyModel.unreadCount,
                visible_count: notificationModel.visibleCount,
                queued_count: notificationModel.queuedCount,
                live_count: notificationModel.livePopupCount,
                dropped_count: notificationModel.droppedPopupCount,
                suppressed_count: notificationModel.suppressedPopupCount,
                sound_status: historyModel.soundStatusText,
                event_audio: historyModel.eventAudioStatus,
                vesktop_audio: historyModel.vesktopAudioStatus
            })
        }

        function clearHistory(): bool {
            return historyModel.clearHistory()
        }

        function markAllRead(): bool {
            historyModel.markAllRead()
            return true
        }

        function clearReadHistory(): bool {
            return historyModel.clearReadHistory()
        }

        function dndStatus(): bool {
            return historyModel.dndEnabled
        }

        function audioStatus(): string {
            return JSON.stringify({
                quiet: historyModel.soundQuiet,
                system: historyModel.eventAudioStatus,
                vesktop: historyModel.vesktopAudioStatus,
                message: historyModel.soundStatusText
            })
        }

        function setDnd(enabled: bool): bool {
            return historyModel.setDnd(enabled)
        }

        function toggleDnd(): bool {
            return historyModel.toggleDnd()
        }

        function adaptiveQuietStatus(): bool {
            return root.adaptiveQuiet
        }

        function adaptiveQuietContext(): string {
            return root.adaptiveContext
        }

        function setAdaptiveQuietContext(context: string): string {
            const clean = String(context || "")
            root.adaptiveContext = clean === "Gaming" || clean === "Media" || clean === "Focus" ? clean : ""
            if (root.adaptiveContext !== "Gaming")
                historyModel.releaseGamingHolds()
            return root.adaptiveContext
        }

        function setAdaptiveQuiet(enabled: bool): bool {
            root.adaptiveQuiet = Boolean(enabled)
            if (!root.adaptiveQuiet) {
                root.adaptiveContext = ""
                historyModel.releaseGamingHolds()
                if (!historyModel.dndEnabled)
                    historyModel.releaseUntilFree()
            }
            return root.adaptiveQuiet
        }

        function setAdaptiveQuietState(enabled: bool, context: string): bool {
            setAdaptiveQuietContext(context)
            return setAdaptiveQuiet(enabled)
        }

        function historyPresentationAction(entryId: string, action: string): bool {
            return historyModel.presentationAction(entryId, action, root.adaptiveQuiet, root.adaptiveContext)
        }

        function openCenter(): bool {
            root.openCenter()
            return true
        }

        function closeCenter(): bool {
            root.closeCenter()
            return true
        }

        function toggleCenter(): bool {
            if (root.centerPresented && !centerHideDelay.running)
                root.closeCenter()
            else
                root.openCenter()
            return true
        }

        function centerStatus(): bool {
            return root.centerOpen
        }

        function centerGeometry(): string {
            const surface = centerLoader.item
            return JSON.stringify({open: root.centerOpen, presented: root.centerPresented,
                loaded: surface !== null, x: 0, y: root.centerTop + (surface ? surface.y : root.centerWing),
                width: root.centerWidth, height: surface ? surface.height : root.centerBodyHeight,
                carrierWidth: centerOverlay.width, carrierHeight: centerOverlay.height,
                progress: surface ? surface.revealProgress : 0, page: surface ? surface.page : "", tab: surface ? surface.tab : "", count: surface ? surface.visibleCount : 0})
        }

        function centerLoaded(): bool {
            return centerLoader.item !== null
        }

        function dismissFirst(): bool {
            return notificationModel.dismissFirst()
        }

        function invokeFirstAction(): bool {
            return notificationModel.invokeFirstAction()
        }
    }

    function openCenter() {
        centerRevealDelay.stop()
        centerHideDelay.stop()

        // Load the center tree only while it is presented. Keep the first frame
        // transparent, initialize the accepted UI state, then reveal it once the
        // synchronous loader has produced the surface.
        centerOpen = false
        centerPresented = true
        Qt.callLater(function() {
            const surface = root.centerSurfaceItem()
            if (!surface || centerHideDelay.running || !root.centerPresented)
                return
            surface.timeReference = new Date()
            surface.resetView()
            root.applyCenterPlacement()
            centerRevealDelay.restart()
        })
    }

    onAdaptiveQuietChanged: {
        notificationModel.reconcilePresentation(historyModel, historyModel.dndEnabled, adaptiveQuiet, adaptiveContext)
        if (!adaptiveQuiet) {
            historyModel.releaseGamingHolds()
            if (!historyModel.dndEnabled)
                historyModel.releaseUntilFree()
        }
    }

    function closeCenter() {
        centerRevealDelay.stop()
        centerDragging = false
        centerOpen = false
        centerHideDelay.restart()
    }

    Timer {
        id: centerHideDelay
        interval: 265
        onTriggered: {
            if (!root.centerOpen)
                root.centerPresented = false
        }
    }

    Timer {
        id: centerRevealDelay
        interval: 16
        onTriggered: {
            const surface = root.centerSurfaceItem()
            if (!surface || centerHideDelay.running || !root.centerPresented)
                return
            root.centerOpen = true
            Qt.callLater(root.applyCenterPlacement)
            surface.forceActiveFocus()
        }
    }


    PanelWindow {
        id: overlay

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        color: "transparent"
        aboveWindows: true
        WlrLayershell.namespace: "maho-notify-popup"
        WlrLayershell.layer: WlrLayer.Overlay
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        visible: notificationModel.presentationCount > 0
        mask: Region { item: popupStack }

        NotificationStack {
            id: popupStack
            x: root.surfaceX(overlay.width, width, 18)
            y: 18
            theme: theme
            notificationModel: notificationModel
            historyModel: historyModel
            identityResolver: appIdentityResolver
        }
    }

    // Bounded, left-edge anchored carrier. Only the center is redesigned.
    PanelWindow {
        id: centerOverlay
        anchors {
            top: true
            left: true
        }
        margins { top: root.centerTop }
        implicitWidth: root.centerWidth
        implicitHeight: root.centerCarrierHeight

        color: "transparent"
        aboveWindows: true
        WlrLayershell.namespace: "maho-notify-center"
        WlrLayershell.layer: WlrLayer.Overlay
        focusable: root.centerOpen
        exclusionMode: ExclusionMode.Ignore
        // Keep the compositor geometry stable; unload the history tree at rest.
        visible: true
        mask: Region { item: root.centerOpen ? centerLoader.item : null }
        WlrLayershell.keyboardFocus: root.centerOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onWidthChanged: {
            if (root.centerOpen && !root.centerDragging)
                Qt.callLater(root.applyCenterPlacement)
        }
        onHeightChanged: {
            if (root.centerOpen && !root.centerDragging)
                Qt.callLater(root.applyCenterPlacement)
        }

        Loader {
            id: centerLoader
            active: root.centerPresented
            asynchronous: false
            onLoaded: Qt.callLater(root.applyCenterPlacement)

            sourceComponent: Component {
                NotificationCenter {
                    x: 0
                    y: root.centerWing + Math.round((root.centerBodyHeight-height)/2)
                    width: root.centerWidth
                    organicWing: root.centerWing
                    theme: root.centerThemeRef
                    historyModel: root.centerHistoryModelRef
                    identityResolver: root.centerIdentityResolverRef
                    adaptiveQuiet: root.adaptiveQuiet
                    adaptiveContext: root.adaptiveContext
                    availableHeight: root.centerScreenHeight
                    shown: root.centerOpen
                    onHeightChanged: {
                        if (root.centerOpen && !root.centerDragging)
                            Qt.callLater(root.applyCenterPlacement)
                    }
                    onCloseRequested: root.closeCenter()
                    onAdaptiveQuietStopRequested: {
                        root.adaptiveQuiet = false
                        root.adaptiveContext = ""
                        historyModel.releaseGamingHolds()
                        if (!historyModel.dndEnabled)
                            historyModel.releaseUntilFree()
                    }
                }
            }
        }

    }
}
