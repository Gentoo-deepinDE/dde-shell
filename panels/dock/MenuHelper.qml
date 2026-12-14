// SPDX-FileCopyrightText: 2023-2026 UnionTech Software Technology Co., Ltd.
//
// SPDX-License-Identifier: GPL-3.0-or-later

pragma Singleton
import QtQuick
import Qt.labs.platform

Item {
    property var activeMenu: null

    signal menuClosed()
    Connections {
        target: activeMenu
        function onAboutToHide() {
            activeMenu = null
            menuClosed()
        }
    }

    // Keep the parameters untyped: Qt 6.12 turns a Loader-created DS.Menu
    // passed to a `Menu`-typed argument into null, so menu.open() then threw
    // "Cannot call method 'open' of null".
    function openMenu(menu, targetItem) {
        if (!menu || typeof menu.open !== "function")
            return
        if (activeMenu) {
            activeMenu.close()
        }
        activeMenu = menu
        // A Menu created inside a view delegate has no QObject parent chain
        // leading to the panel window.  Passing the anchor item lets
        // QQuickLabsPlatformMenu::findWindow() use its window() directly.
        if (targetItem)
            menu.open(targetItem)
        else
            menu.open()
    }
    function closeMenu(menu) {
        if (menu && typeof menu.close === "function")
            menu.close()
    }
    function closeCurrent() {
        if (activeMenu) {
           closeMenu(activeMenu)
        }
    }
}
