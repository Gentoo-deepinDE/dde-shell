// SPDX-FileCopyrightText: 2026 UnionTech Software Technology Co., Ltd.
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import QtWayland.Compositor

import org.deepin.ds 1.0
import org.deepin.ds.dock 1.0
import org.deepin.dtk 1.0 as D

AppletDockItem {
    Accessible.id: "DockWidgetCluster_Pane"
    id: root

    readonly property bool fashionMode: Panel.fashionMode
    readonly property int dockSize: Panel.rootObject.dockSize
    readonly property int hoverInset: 3
    readonly property real taskbarRadius: Panel.rootObject.fashionDock.backgroundRadius
    readonly property real hoverBackgroundRadius: taskbarRadius - hoverInset
    readonly property int cardWidth: 150 + Math.max(0, dockSize / 4)
    readonly property bool columnLayout: useColumnLayout

    // The widget cluster is a single dock item. It lives in the right side
    // near the tray in classic left-aligned docks and in the left island in
    // centered/fashion docks; its internal order is driven by Widgets_Order.
    readonly property bool classicLeftLayout: Panel.itemAlignment === Dock.LeftAlignment
    dockOrder: classicLeftLayout ? 21 : 5
    shouldVisible: pageCount > 0
    readonly property int pageCount: sortedWidgets.count
    readonly property real effectiveHovered: rootHoverHandler.hovered
    property bool modelChanging: false
    readonly property int sourceCount: DockCompositor.cardPluginSurfaces.count
    property int surfacesRevision: 0
    property var widgetApplets: Panel.widgetApplets || []

    visible: shouldVisible
    implicitWidth: columnLayout ? cardWidth : Math.max(1, itemsLayout.implicitWidth)
    implicitHeight: columnLayout ? Math.max(1, itemsLayout.implicitHeight) : dockSize
    clip: true

    HoverHandler {
        id: rootHoverHandler
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
    }

    // Close the tooltip when the pointer leaves the whole dock. Tracking the
    // card surface alone is unreliable on X11 because the plugin surface is a
    // separate window, but the dock hover is stable.
    Connections {
        target: Panel
        function onContainsMouseChanged() {
            if (!Panel.containsMouse)
                cardToolTip.close()
        }
    }

    function updateCardWidgets() {
        const descriptors = []
        const seen = ({})
        for (let i = 0; i < DockCompositor.cardPluginSurfaces.count; ++i) {
            const surface = DockCompositor.cardPluginSurfaces.get(i).shellSurface
            if (!surface || !surface.itemKey || seen[surface.itemKey])
                continue
            seen[surface.itemKey] = true
            descriptors.push({
                surface: surface,
                userRank: widgetOrderRank(surface.itemKey),
                order: surface.cardOrder,
                created: i
            })
        }
        descriptors.sort((a, b) => {
            if (a.userRank !== b.userRank)
                return a.userRank < b.userRank ? -1 : 1
            return a.order - b.order || a.created - b.created
        })
        const widgets = descriptors.map(entry => {
            const surface = entry.surface
            return {
                pluginId: surface.pluginId || "",
                itemKey: surface.itemKey,
                displayName: surface.displayName || surface.pluginId || surface.itemKey,
                dccIcon: surface.dccIcon || ""
            }
        })
        Panel.setCardWidgets(widgets)
    }

    function widgetOrderRank(itemKey) {
        const order = Panel.widgetsOrder || []
        const index = order.indexOf(itemKey)
        return index >= 0 ? index : Number.MAX_VALUE
    }

    function findAppletItem(itemKey) {
        const applets = widgetApplets
        if (sourceCount < 0)
            return null
        for (let i = 0; i < applets.length; ++i) {
            const entry = applets[i]
            if (entry && entry.key === itemKey)
                return entry.item || null
        }
        return null
    }

    function findCardSurface(itemKey) {
        if (surfacesRevision < 0 || sourceCount < 0)
            return null
        const source = DockCompositor.cardPluginSurfaces
        for (let i = 0; i < source.count; ++i) {
            const surface = source.get(i).shellSurface
            if (surface && surface.itemKey === itemKey)
                return surface
        }
        return null
    }

    function visibleWidgetApplets() {
        const applets = widgetApplets
        const result = []
        for (let i = 0; i < applets.length; ++i) {
            const entry = applets[i]
            if (!entry || !entry.key || !entry.item)
                continue
            if (entry.item.shouldVisible === false)
                continue
            result.push(entry)
        }
        return result
    }

    // Build the ordered list of visible dock widgets: named child applets
    // (for example weather) and card surfaces share one ordering model.
    function desiredWidgets() {
        const order = Panel.widgetsOrder || []
        const applets = visibleWidgetApplets()
        const visibility = Panel.widgetsVisible || ({})
        const source = DockCompositor.cardPluginSurfaces
        const cards = []
        const seenCards = ({})

        for (let i = 0; i < source.count; ++i) {
            const surface = source.get(i).shellSurface
            if (!surface || !surface.itemKey || seenCards[surface.itemKey])
                continue
            seenCards[surface.itemKey] = true
            if (visibility[surface.itemKey] === false)
                continue
            cards.push({
                surface: surface,
                order: surface.cardOrder,
                created: i
            })
        }
        cards.sort((a, b) => a.order - b.order || a.created - b.created)

        const entries = []
        const seenKeys = ({})
        let fallback = 0
        function addEntry(kind, itemKey, surface, appletItem) {
            if (!itemKey || seenKeys[itemKey])
                return
            seenKeys[itemKey] = true
            entries.push({
                kind: kind,
                itemKey: itemKey,
                shellSurface: surface || null,
                appletItem: appletItem || null,
                userRank: order.indexOf(itemKey),
                fallback: fallback++
            })
        }

        for (let a = 0; a < applets.length; ++a)
            addEntry("applet", applets[a].key, null, applets[a].item)
        for (let c = 0; c < cards.length; ++c)
            addEntry("card", cards[c].surface.itemKey, cards[c].surface, null)

        entries.sort((a, b) => {
            if (a.userRank !== b.userRank) {
                if (a.userRank < 0)
                    return 1
                if (b.userRank < 0)
                    return -1
                return a.userRank - b.userRank
            }
            return a.fallback - b.fallback
        })
        return entries
    }

    function hasDesiredEntry(entries, itemKey, kind) {
        for (let i = 0; i < entries.length; ++i) {
            if (entries[i].itemKey === itemKey && entries[i].kind === kind)
                return true
        }
        return false
    }

    function syncSortedWidgets() {
        modelChanging = true
        const desired = desiredWidgets()

        for (let i = sortedWidgets.count - 1; i >= 0; --i) {
            const item = sortedWidgets.get(i)
            if (!hasDesiredEntry(desired, item.itemKey, item.kind))
                sortedWidgets.remove(i)
        }

        for (let target = 0; target < desired.length; ++target) {
            const want = desired[target]
            let current = -1
            for (let i = target; i < sortedWidgets.count; ++i) {
                const item = sortedWidgets.get(i)
                if (item.itemKey === want.itemKey && item.kind === want.kind) {
                    current = i
                    break
                }
            }

            if (current < 0) {
                sortedWidgets.insert(target, {
                    itemKey: want.itemKey,
                    kind: want.kind
                })
            } else if (current !== target) {
                sortedWidgets.move(current, target, 1)
            }
        }

        modelChanging = false
    }

    function ownsSurface(surface) {
        if (!surface)
            return false
        const surfaceId = `${surface.pluginId}::${surface.itemKey}`
        for (let i = 0; i < sortedWidgets.count; ++i) {
            const item = sortedWidgets.get(i)
            const card = item.kind === "card" ? findCardSurface(item.itemKey) : null
            if (card && `${card.pluginId}::${card.itemKey}` === surfaceId)
                return true
        }
        return false
    }

    onSourceCountChanged: {
        updateCardWidgets()
        modelChanging = true
        syncTimer.restart()
    }
    Component.onCompleted: {
        updateCardWidgets()
        syncTimer.restart()
    }

    ListModel {
        id: sortedWidgets
    }

    Timer {
        id: syncTimer

        interval: 50
        repeat: false
        onTriggered: root.syncSortedWidgets()
    }

    Connections {
        target: DockCompositor
        function onPluginSurfacesUpdated() {
            root.surfacesRevision++
            root.updateCardWidgets()
            root.modelChanging = true
            syncTimer.restart()
        }
    }

    Connections {
        target: Panel
        function onWidgetsVisibleChanged() {
            root.modelChanging = true
            syncTimer.restart()
        }
        function onWidgetsOrderChanged() {
            root.updateCardWidgets()
            root.modelChanging = true
            syncTimer.restart()
        }
        function onWidgetAppletsChanged() {
            root.modelChanging = true
            syncTimer.restart()
        }
    }

    AppletItemBackground {
        id: hoverBackground
        Accessible.id: "DockWidgetCluster_Pane_2"
        x: root.hoverInset
        y: root.hoverInset
        width: parent.width - root.hoverInset
        height: parent.height - root.hoverInset * 2
        radius: root.hoverBackgroundRadius
        enabled: false
        opacity: root.effectiveHovered ? 1 : 0
        D.ColorSelector.hovered: root.effectiveHovered

        Behavior on opacity {
            NumberAnimation {
                duration: 150
                easing.type: Easing.OutCubic
            }
        }
    }

    GridLayout {
        id: itemsLayout
        anchors.fill: parent
        columns: root.columnLayout ? 1 : Math.max(1, sortedWidgets.count)
        rows: root.columnLayout ? Math.max(1, sortedWidgets.count) : 1
        columnSpacing: 0
        rowSpacing: 0

        Repeater {
            model: sortedWidgets

            delegate: Item {
                id: widgetHost

                readonly property bool isCard: model.kind === "card"
                readonly property var plugin: isCard ? root.findCardSurface(model.itemKey) : null
                readonly property var appletItem: isCard ? null : root.findAppletItem(model.itemKey)
                readonly property point windowPosition: {
                    let item = widgetHost
                    let x = 0, y = 0
                    while (item.parent) {
                        x += item.x
                        y += item.y
                        item = item.parent
                    }
                    return Qt.point(x, y)
                }

                Layout.preferredWidth: root.columnLayout ? root.cardWidth
                    : (isCard ? root.cardWidth
                              : Math.max(1, appletItem && appletItem.implicitWidth
                                            ? appletItem.implicitWidth : root.cardWidth))
                Layout.preferredHeight: root.columnLayout
                    ? (isCard ? root.cardWidth
                              : Math.max(1, appletItem && appletItem.implicitHeight
                                            ? appletItem.implicitHeight : root.cardWidth))
                    : root.dockSize
                Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
                clip: isCard

                function updateSurfaceGeometry() {
                    if (!isCard || !plugin || !widgetHost.visible || !widgetHost.Window.window)
                        return
                    plugin.updatePluginGeometry(Qt.rect(Math.round(windowPosition.x),
                                                        Math.round(windowPosition.y),
                                                        Math.round(width),
                                                        Math.round(height)))
                    const globalPosition = widgetHost.mapToGlobal(0, 0)
                    plugin.setGlobalPos(Qt.point(Math.round(globalPosition.x),
                                                 Math.round(globalPosition.y)))
                    surfaceProxy.fixPosition()
                }

                Component.onCompleted: {
                    if (isCard)
                        Qt.callLater(updateSurfaceGeometry)
                }
                onVisibleChanged: if (isCard) Qt.callLater(updateSurfaceGeometry)
                onWindowPositionChanged: if (isCard) Qt.callLater(updateSurfaceGeometry)
                onWidthChanged: if (isCard) Qt.callLater(updateSurfaceGeometry)
                onHeightChanged: if (isCard) Qt.callLater(updateSurfaceGeometry)

                Control {
                    id: appletControl
                    anchors.fill: parent
                    visible: !widgetHost.isCard
                    padding: 0
                    contentItem: widgetHost.isCard ? null : widgetHost.appletItem

                    function adoptContent() {
                        if (contentItem)
                            contentItem.parent = this
                    }
                    onContentItemChanged: adoptContent()
                    Component.onCompleted: adoptContent()
                }

                ShellSurfaceItemProxy {
                    id: surfaceProxy
                    visible: widgetHost.isCard
                    readonly property size committedSize: visible && shellSurfaceItem.surface && hasSurfaceContent
                        ? shellSurfaceItem.surface.destinationSize : Qt.size(parent.width, parent.height)
                    width: committedSize.width
                    height: committedSize.height
                    shellSurface: widgetHost.isCard ? widgetHost.plugin : null
                }

                Connections {
                    target: widgetHost.isCard ? widgetHost.plugin : null
                    ignoreUnknownSignals: true

                    function onCardOrderChanged() {
                        root.modelChanging = true
                        syncTimer.restart()
                    }
                }
            }
        }
    }

    Connections {
        target: DockCompositor

        function onPopupCreated(popupSurface) {
            const isTooltip = popupSurface.popupType === Dock.TrayPopupTypeTooltip
            const isMenu = popupSurface.popupType === Dock.TrayPopupTypeMenu
            if (!isTooltip && !isMenu) {
                return
            }

            const surfaceId = `${popupSurface.pluginId}::${popupSurface.itemKey}`
            if (!DockCompositor.findSurfaceFromModel(DockCompositor.cardPluginSurfaces, surfaceId)) {
                return
            }
            if (!root.ownsSurface(popupSurface))
                return

            if (isTooltip) {
                cardToolTip.shellSurface = popupSurface
                cardToolTip.DockPanelPositioner.bounding = Qt.binding(function () {
                    return Qt.rect(cardToolTip.shellSurface.x, cardToolTip.shellSurface.y,
                                   cardToolTip.width, cardToolTip.height)
                })
                cardToolTip.open()
                return
            }

            cardToolTip.close()
            cardMenu.shellSurface = popupSurface
            cardMenu.DockPositioner.bounding = Qt.binding(function () {
                return Qt.rect(cardMenu.shellSurface.x, cardMenu.shellSurface.y,
                               cardMenu.width, cardMenu.height)
            })
            Panel.requestClosePopup()
            cardMenu.open()
            cardMenuContent.takeFocus()
        }
    }

    onShouldVisibleChanged: {
        if (!shouldVisible) {
            cardToolTip.close()
            cardMenu.close()
        }
    }

    // Card surfaces are not tray items, so their popups are not routed by the
    // tray's per-item handlers and have to be shown here. Both the tooltip and
    // the menu reuse the shared panel windows, whose WaylandOutputs are set up
    // by the tray applet.
    PanelToolTip {
        Accessible.id: "DockWidgetCluster_Pane_4"
        id: cardToolTip
        showDelay: 0

        property alias shellSurface: cardToolTipContent.shellSurface

        toolTipX: DockPanelPositioner.x
        toolTipY: DockPanelPositioner.y

        ShellSurfaceItemProxy {
            Accessible.id: "DockWidgetCluster_Pane_5"
            id: cardToolTipContent

            anchors.centerIn: parent
            autoClose: true
            onSurfaceDestroyed: cardToolTip.close()
        }
    }

    PanelMenu {
        Accessible.id: "DockWidgetCluster_Menu"
        id: cardMenu

        property alias shellSurface: cardMenuContent.shellSurface

        width: cardMenuContent.width
        height: cardMenuContent.height
        menuX: DockPositioner.x
        menuY: DockPositioner.y

        Item {
            anchors.fill: parent

            ShellSurfaceItemProxy {
                Accessible.id: "DockWidgetCluster_Pane_6"
                id: cardMenuContent

                anchors.centerIn: parent
                autoClose: true
                onSurfaceDestroyed: cardMenu.close()
            }

            Connections {
                target: cardMenu.menuWindow
                enabled: cardMenu.readyBinding

                function onUpdateGeometryFinished() {
                    if (!cardMenu.shellSurface) {
                        return
                    }

                    cardMenu.shellSurface.updatePluginGeometry(
                        Qt.rect(cardMenu.menuWindow.x, cardMenu.menuWindow.y, 0, 0))
                }
            }
        }
    }
}
