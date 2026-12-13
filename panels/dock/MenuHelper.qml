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
    function openMenu(menu) {
        if (activeMenu) {
            activeMenu.close()
        }
        activeMenu = menu
        menu.open()
    }
    function closeMenu(menu) {
        menu.close()
    }
    function closeCurrent() {
        if (activeMenu) {
           closeMenu(activeMenu)
        }
    }
}
