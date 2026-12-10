// SPDX-FileCopyrightText: 2024 UnionTech Software Technology Co., Ltd.
//
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import org.deepin.ds.dock.tray 1.0 as DDT

Control {
    id: root
    property bool itemVisible: {
        if (DDT.TraySortOrderModel.isUpdating) {
            return false
        }
        if (model.sectionType === "collapsable") return !collapsed && model.visibility && model.dockVisible
        return model.sectionType !== "stashed" && model.visibility && model.dockVisible
    }
    property size visualSize: Qt.size(0, 0)

    property point visualPosition: DDT.TrayItemPositionRegister.visualPosition
    property bool isDragging: DDT.TraySortOrderModel.actionsAlwaysVisible
    property bool animationEnable: true

    onIsDraggingChanged: {
        animationEnable = !isDragging
        animationEnableTimer.start()
    }

    Timer {
        id: animationEnableTimer
        interval: 10
        repeat: false
        onTriggered: {
            animationEnable = true
        }
    }

    DDT.TrayItemPositionRegister.visualIndex: (model.sectionType !== "stashed") ? model.visualIndex : -1
    DDT.TrayItemPositionRegister.visualSize: (model.sectionType !== "stashed") ? Qt.size(width, height) : Qt.size(0, 0)
    DDT.TrayItemPositionRegister.surfaceId: model.surfaceId
    DDT.TrayItemPositionRegister.sectionType: model.sectionType

    // The three-island fashion mode splits the tray island into two rows:
    // tray icons on top and the date/time plugin below them. Both rows keep
    // their natural size and are centered inside the island.
    property bool dockIslandMode: false
    property real islandParentWidth: 0
    property real iconRowOffset: 0
    readonly property bool isDateTimeItem: model.surfaceId.indexOf("datetime") >= 0
    readonly property int islandRowHeight: Math.max(1, Math.floor(DDT.TrayItemPositionManager.dockHeight / 2))

    function findTrayContainer() {
        let p = parent
        while (p) {
            if (typeof p.setDateTimeWidth === "function")
                return p
            p = p.parent
        }
        return null
    }
    function updateDateTimeWidth() {
        if (!isDateTimeItem)
            return
        const container = findTrayContainer()
        if (container)
            container.setDateTimeWidth(width)
    }
    onWidthChanged: updateDateTimeWidth()
    Component.onCompleted: updateDateTimeWidth()

    width: visualSize.width !== 0 ? visualSize.width : DDT.TrayItemPositionManager.itemVisualSize.width
    height: visualSize.height !== 0 ? visualSize.height : DDT.TrayItemPositionManager.itemVisualSize.height

    x: dockIslandMode
        ? (isDateTimeItem
            ? Math.max(0, Math.round((islandParentWidth - width) / 2))
            : visualPosition.x + iconRowOffset)
        : visualPosition.x
    y: dockIslandMode
        ? (isDateTimeItem
            ? islandRowHeight + Math.max(0, Math.round((islandRowHeight - height) / 2))
            : Math.max(0, Math.round((islandRowHeight - height) / 2)))
        : visualPosition.y
    Behavior on x {
        enabled: isHorizontal && animationEnable
        NumberAnimation { duration: 200; easing.type: collapsed || !DDT.TraySortOrderModel.isCollapsing ? Easing.OutQuad : Easing.InQuad }
    }
    Behavior on y {
        enabled: !isHorizontal && animationEnable
        NumberAnimation { duration: 200; easing.type: collapsed || !DDT.TraySortOrderModel.isCollapsing ? Easing.OutQuad : Easing.InQuad }
    }
    states: [
        State {
            when: root.itemVisible
            PropertyChanges { target: root; opacity: 1.0 }
            PropertyChanges { target: root; scale: 1.0 }
            PropertyChanges { target: root; visible: true }
        },
        State {
            name: "item-invisible"
            when: !root.itemVisible
            PropertyChanges { target: root; opacity: 0 }
            PropertyChanges { target: root; scale: 0.2 }
        }
    ]
    transitions: [
        Transition {
            to: "item-invisible"
            SequentialAnimation {
                NumberAnimation { properties: "opacity,scale"; easing.type: Easing.OutQuad; duration: 200 }
                PropertyAction { target: root; property: "visible"; value: false }
                PropertyAction { target: DDT.TraySortOrderModel; property: "isCollapsing"; value: false }
            }
        },
        Transition {
            SequentialAnimation {
                NumberAnimation { properties: "opacity,scale"; easing.type: Easing.InQuad; duration: 200 }
                PropertyAction { target: DDT.TraySortOrderModel; property: "isCollapsing"; value: false }
            }
        }
    ]
}
