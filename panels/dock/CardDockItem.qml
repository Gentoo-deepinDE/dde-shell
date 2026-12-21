// SPDX-FileCopyrightText: 2026 UnionTech Software Technology Co., Ltd.
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Window 2.15
import QtWayland.Compositor

import org.deepin.ds 1.0
import org.deepin.ds.dock 1.0
import org.deepin.dtk 1.0 as D

AppletDockItem {
    Accessible.id: "CardDockArea_" + widgetSide + "_Pane"
    id: root

    // "before" renders card widgets that come before the weather applet in the
    // saved widget order, "after" renders the rest. Together they let the
    // weather applet sit at either end or between card widgets.
    property string widgetSide: "after"

    readonly property bool fashionMode: Panel.fashionMode
    readonly property int dockSize: Panel.rootObject.dockSize
    readonly property int hoverInset: 3
    readonly property real taskbarRadius: Panel.rootObject.fashionDock.backgroundRadius
    readonly property real hoverBackgroundRadius: taskbarRadius - hoverInset
    readonly property int adaptiveCardLeftWidth: 150 + Math.max(0, dockSize / 4)
    readonly property bool dockHovered: Panel.containsMouse
    readonly property bool columnLayout: useColumnLayout

    // Classic left-aligned docks place weather on the right side next to the
    // tray; centered/fashion docks keep weather at the end of the left part.
    // The two card areas sit on either side of the weather applet accordingly.
    readonly property bool classicLeftLayout: Panel.itemAlignment === Dock.LeftAlignment
    dockOrder: classicLeftLayout ? (widgetSide === "before" ? 20 : 22)
                                 : (widgetSide === "before" ? 5 : 11)
    shouldVisible: pageCount > 0
    readonly property int pageCount: sortedCards.count
    property bool contentHovered: false
    readonly property bool effectiveHovered: rootHoverHandler.hovered || contentHovered
    property bool modelChanging: false

    // Close the tooltip when the pointer leaves the whole dock.  Tracking the
    // card surface alone is unreliable on X11 because the plugin surface is a
    // separate window, but the dock hover is stable.
    onDockHoveredChanged: {
        if (!dockHovered)
            cardToolTip.close()
    }

    readonly property int sourceCount: DockCompositor.cardPluginSurfaces.count

    visible: shouldVisible
    implicitWidth: columnLayout ? adaptiveCardLeftWidth : pageCount * adaptiveCardLeftWidth
    implicitHeight: columnLayout ? pageCount * adaptiveCardLeftWidth : dockSize
    clip: true

    function updateContentHovered() {
        let hovered = false
        for (let i = 0; i < sortedCards.count; ++i) {
            const host = sortedCards.get(i).host
            if (host && host.surfaceHovered) {
                hovered = true
                break
            }
        }
        contentHovered = hovered
    }

    function surfaceIdOf(surface) {
        return surface ? `${surface.pluginId}::${surface.itemKey}` : ""
    }

    // Publish every available card surface to the dock backend so the Control
    // Center can list widget plugins and toggle them independently. Both card
    // areas compute the same full sorted list; DockPanel deduplicates it.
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

    function isBeforeWeather(itemKey) {
        const order = Panel.widgetsOrder || []
        if (order.length === 0)
            return false
        const weatherIndex = order.indexOf("applet:org.deepin.ds.weather")
        if (weatherIndex < 0)
            return false
        const cardIndex = order.indexOf(itemKey)
        return cardIndex >= 0 && cardIndex < weatherIndex
    }

    function ownsSurface(surface) {
        if (!surface)
            return false
        const surfaceId = `${surface.pluginId}::${surface.itemKey}`
        for (let i = 0; i < sortedCards.count; ++i) {
            const card = sortedCards.get(i).shellSurface
            if (card && `${card.pluginId}::${card.itemKey}` === surfaceId)
                return true
        }
        return false
    }

    // Cards follow the user-defined widget order first, then the order their
    // plugin reports, ascending. Hidden widgets stay alive in the compositor
    // but are omitted from the visible row.
    function desiredSurfaces() {
        const source = DockCompositor.cardPluginSurfaces
        const visibility = Panel.widgetsVisible || ({})
        const cards = []

        for (let i = 0; i < source.count; ++i) {
            const surface = source.get(i).shellSurface
            if (!surface)
                continue
            if (visibility[surface.itemKey] === false)
                continue
            if ((widgetSide === "before") !== isBeforeWeather(surface.itemKey))
                continue
            cards.push({
                surface: surface,
                pageIndex: i,
                userRank: widgetOrderRank(surface.itemKey),
                order: surface.cardOrder,
                created: i
            })
        }

        cards.sort((a, b) => {
            if (a.userRank !== b.userRank)
                return a.userRank < b.userRank ? -1 : 1
            return a.order - b.order || a.created - b.created
        })
        return cards.map(entry => entry.surface)
    }

    function syncSortedCards() {
        modelChanging = true
        const desired = desiredSurfaces()

        for (let i = sortedCards.count - 1; i >= 0; --i) {
            if (desired.indexOf(sortedCards.get(i).shellSurface) < 0) {
                sortedCards.remove(i)
            }
        }

        for (let target = 0; target < desired.length; ++target) {
            const surface = desired[target]
            let current = -1
            for (let i = target; i < sortedCards.count; ++i) {
                if (sortedCards.get(i).shellSurface === surface) {
                    current = i
                    break
                }
            }

            if (current < 0) {
                sortedCards.insert(target, { shellSurface: surface })
            } else if (current !== target) {
                sortedCards.move(current, target, 1)
            }
        }

        modelChanging = false
        updateContentHovered()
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

    // Sorted view of DockCompositor.cardPluginSurfaces, see syncSortedCards().
    ListModel {
        id: sortedCards
    }

    Timer {
        id: syncTimer

        interval: 50
        repeat: false
        onTriggered: root.syncSortedCards()
    }

    Connections {
        target: DockCompositor
        function onPluginSurfacesUpdated() {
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
    }

    HoverHandler {
        id: rootHoverHandler
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
    }

    AppletItemBackground {
        id: hoverBackground
        Accessible.id: "CardDockArea_" + widgetSide + "_Pane_2"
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

    Grid {
        id: cardsLayout
        anchors.fill: parent
        columns: root.columnLayout ? 1 : Math.max(1, sortedCards.count)
        rows: root.columnLayout ? Math.max(1, sortedCards.count) : 1

        Repeater {
            model: sortedCards

            delegate: Item {
                id: surfaceHost

                width: root.columnLayout ? cardsLayout.width : root.adaptiveCardLeftWidth
                height: root.columnLayout ? root.adaptiveCardLeftWidth : cardsLayout.height
                clip: true

                property var plugin: model.shellSurface
                property Item surfaceItem: surfaceProxy
                readonly property bool surfaceHovered: surfaceProxy.hovered
                readonly property point windowPosition: {
                    let item = surfaceHost
                    let x = 0, y = 0
                    while (item.parent) {
                        x += item.x
                        y += item.y
                        item = item.parent
                    }
                    return Qt.point(x, y)
                }

                function updateSurfaceGeometry() {
                    if (!plugin || !surfaceHost.visible || !surfaceHost.Window.window) {
                        return
                    }

                    plugin.updatePluginGeometry(Qt.rect(Math.round(windowPosition.x),
                                                        Math.round(windowPosition.y),
                                                        Math.round(width),
                                                        Math.round(height)))
                    const globalPosition = surfaceHost.mapToGlobal(0, 0)
                    plugin.setGlobalPos(Qt.point(Math.round(globalPosition.x),
                                                 Math.round(globalPosition.y)))
                    surfaceProxy.fixPosition()
                }

                function updateAnimation() {
                    surfaceHost.updateSurfaceGeometry()
                }

                Component.onCompleted: updateSurfaceGeometry()
                onVisibleChanged: {
                    Qt.callLater(surfaceHost.updateSurfaceGeometry)
                    root.updateContentHovered()
                }
                onWindowPositionChanged: Qt.callLater(surfaceHost.updateSurfaceGeometry)
                onWidthChanged: Qt.callLater(surfaceHost.updateSurfaceGeometry)
                onHeightChanged: Qt.callLater(surfaceHost.updateSurfaceGeometry)
                onSurfaceHoveredChanged: {
                    if (surfaceHovered) {
                        updateSurfaceGeometry()
                    }
                    root.updateContentHovered()
                }

                ShellSurfaceItemProxy {
                    Accessible.id: "CardDockArea_" + widgetSide + "_Pane_3"
                    id: surfaceProxy
                    readonly property size committedSize: shellSurfaceItem.surface && hasSurfaceContent
                        ? shellSurfaceItem.surface.destinationSize : Qt.size(parent.width, parent.height)
                    width: committedSize.width
                    height: committedSize.height
                    shellSurface: surfaceHost.plugin
                }

                Connections {
                    target: surfaceHost.plugin
                    ignoreUnknownSignals: true

                    function onCardOrderChanged() {
                        root.modelChanging = true
                        syncTimer.restart()
                    }
                }

                Component.onDestruction: Qt.callLater(root.updateContentHovered)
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

    // The popups belong to the currently hovered card, hide them as soon as
    // the whole card area goes away.
    onShouldVisibleChanged: {
        if (!shouldVisible) {
            cardToolTip.close()
            cardMenu.close()
        }
    }

    // Card surfaces are not tray items, so their popups are not routed by the
    // tray's per-item handlers and have to be shown here.  Both the tooltip and
    // the menu reuse the shared panel windows, whose WaylandOutputs are set up
    // by the tray applet.
    PanelToolTip {
        Accessible.id: "CardDockArea_" + widgetSide + "_Pane_4"
        id: cardToolTip
        showDelay: 0

        property alias shellSurface: cardToolTipContent.shellSurface

        toolTipX: DockPanelPositioner.x
        toolTipY: DockPanelPositioner.y

        ShellSurfaceItemProxy {
            Accessible.id: "CardDockArea_" + widgetSide + "_Pane_5"
            id: cardToolTipContent

            anchors.centerIn: parent
            autoClose: true
            onSurfaceDestroyed: cardToolTip.close()
        }
    }

    PanelMenu {
        Accessible.id: "CardDockArea_" + widgetSide + "_Menu"
        id: cardMenu

        property alias shellSurface: cardMenuContent.shellSurface

        width: cardMenuContent.width
        height: cardMenuContent.height
        menuX: DockPositioner.x
        menuY: DockPositioner.y

        Item {
            anchors.fill: parent

            ShellSurfaceItemProxy {
                Accessible.id: "CardDockArea_" + widgetSide + "_Pane_6"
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
