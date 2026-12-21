// SPDX-FileCopyrightText: 2023 - 2026 UnionTech Software Technology Co., Ltd.
//
// SPDX-License-Identifier: GPL-3.0-or-later

#include "docksettings.h"
#include "dsglobal.h"
#include "constants.h"
#include "dockpanel.h"
#include "dockdbusproxy.h"

#include <QObject>
#include <QJsonObject>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QDir>
#include <QFile>
#include <QLocale>
#include <QSet>
#include <algorithm>
#include <limits>
#include <DConfig>

#ifdef HAVE_DDE_API_EVENTLOGGER
#include <dde-api/eventlogger.hpp>
#endif

#include <DWindowManagerHelper>
#include <appletbridge.h>

DGUI_USE_NAMESPACE
DS_USE_NAMESPACE
namespace {
constexpr auto DockVersionV1 = "1.0";
constexpr qint64 EVENT_LOGGER_TRAY_PLUGIN_LIST = 1000610007;

QList<DS_NAMESPACE::DAppletDock *> dockApplets(dock::DockPanel *panel)
{
    QList<DS_NAMESPACE::DAppletDock *> list;
    if (!panel) return list;

    for (auto *applet : panel->applets()) {
        if (applet->pluginMetaData().value("dock").toMap().value("version").toString() == DockVersionV1) {
            if (auto dockApplet = qobject_cast<DS_NAMESPACE::DAppletDock *>(applet)) {
                list.append(dockApplet);
            }
        }
    }
    return list;
}
}
namespace dock {
DockDBusProxy::DockDBusProxy(DockPanel* parent)
    : QObject(parent)
    , m_oldDockApplet(nullptr)
    , m_trayApplet(nullptr)
{
    registerPluginInfoMetaType();

    connect(DockSettings::instance(), &DockSettings::pluginsVisibleChanged, this, [this] (const QVariantMap &pluginsVisible) {
        updateDockPluginsVisible(pluginsVisible);
    });
    connect(parent, &DockPanel::rootObjectChanged, this, [this]() {
        auto pluginsVisible = DockSettings::instance()->pluginsVisible();
        updateDockPluginsVisible(pluginsVisible);
    });
    connect(parent, &DockPanel::cardWidgetsChanged, this, &DockDBusProxy::widgetsChanged);
    connect(DockSettings::instance(), &DockSettings::widgetsVisibleChanged, this, &DockDBusProxy::widgetsChanged);
    connect(DockSettings::instance(), &DockSettings::widgetsOrderChanged, this, &DockDBusProxy::widgetsChanged);

    for (auto *dockApplet : dockApplets(parent)) {
        connect(dockApplet, &DS_NAMESPACE::DAppletDock::supportedChanged, this, [this]() {
            auto pluginsVisible = DockSettings::instance()->pluginsVisible();
            updateDockPluginsVisible(pluginsVisible);
            Q_EMIT pluginsChanged();
        });
    }

    // TODO: DQmlGlobal maybe missing a  signal which named `appletListChanged`?
    QTimer *timer = new QTimer(this);
    timer->setInterval(1000);
    connect(timer, &QTimer::timeout, this, [this, timer] {
        if (trayApplet()) {
            timer->stop();
            timer->deleteLater();
            // Log the initial plugin list after 30s delay to ensure the list has fully loaded
            QTimer::singleShot(30000, this, [this]() {
                logInitialPluginState();
            });
        }
    });
    timer->start();
}

DockPanel* DockDBusProxy::parent() const
{
    return static_cast<DockPanel*>(QObject::parent());
}

QObject *DockDBusProxy::trayApplet()
{
    DAppletBridge bridge("org.deepin.ds.dock.tray");
    QObject *currentApplet = bridge.applet();
    if (m_trayApplet.data() == currentApplet) {
        return m_trayApplet.data();
    }

    if (m_trayApplet) {
        QObject::disconnect(m_trayApplet.data(), SIGNAL(pluginsChanged()), this, SIGNAL(pluginsChanged()));
    }

    m_trayApplet = currentApplet;
    if (m_trayApplet) {
        QObject::connect(m_trayApplet.data(), SIGNAL(pluginsChanged()), this, SIGNAL(pluginsChanged()), Qt::UniqueConnection);
    }
    return m_trayApplet.data();
}

QString DockDBusProxy::getAppID(const QString &desktopfile)
{
    if (desktopfile.startsWith("internal/folders/")) return desktopfile;
    const QString desktopLeft = "/applications/";
    const QString desktopSuffix = ".desktop";
    return desktopfile.mid(desktopfile.lastIndexOf(desktopLeft) + desktopLeft.size(), desktopfile.lastIndexOf(desktopSuffix) - desktopfile.lastIndexOf(desktopLeft) - desktopLeft.size());
}

QRect DockDBusProxy::geometry()
{
    return parent()->window() ? parent()->contentRectOnScreen() : QRect();
}

void DockDBusProxy::updateDockPluginsVisible(const QVariantMap &pluginsVisible)
{
    for (auto *dockApplet : dockApplets(parent())) {
        if (!dockApplet->isSupported()) {
            continue;
        }
        DockItemInfo itemInfo = dockApplet->dockItemInfo();
        QString itemKey = itemInfo.itemKey;
        if (pluginsVisible.contains(itemKey)) {
           dockApplet->setVisible(pluginsVisible[itemKey].toBool());
        } else {
            auto settingPluginsVisible = DockSettings::instance()->pluginsVisible();
            settingPluginsVisible[itemKey] = true;
            DockSettings::instance()->setPluginsVisible(settingPluginsVisible);
        }
    }
}

QRect DockDBusProxy::frontendWindowRect()
{
    return parent()->frontendWindowRect();
}

Position DockDBusProxy::position()
{
    return parent()->position();
}

void DockDBusProxy::setPosition(Position position)
{
    parent()->setPosition(position);
}

HideMode DockDBusProxy::hideMode()
{
    return parent()->hideMode();
}

void DockDBusProxy::setHideMode(HideMode mode)
{
    parent()->setHideMode(mode);
}

HideState DockDBusProxy::hideState()
{
    return parent()->hideState();
}

uint DockDBusProxy::windowSizeEfficient()
{
    return parent()->dockSize();
}

void DockDBusProxy::setWindowSizeEfficient(uint size)
{
    qDebug() << size;
    parent()->setDockSize(size);
}

uint DockDBusProxy::windowSizeFashion()
{
    return parent()->dockSize();
}

void DockDBusProxy::setWindowSizeFashion(uint size)
{
    parent()->setDockSize(size);
}

int DockDBusProxy::displayMode()
{
    return parent()->itemAlignment();
}

void DockDBusProxy::setDisplayMode(int displayMode)
{
    parent()->setItemAlignment(static_cast<ItemAlignment>(displayMode));
}

bool DockDBusProxy::RequestDock(const QString &desktopFile, int index) {
    Q_UNUSED(index);
    QString id = getAppID(desktopFile);
    if (id.isEmpty())
        return false;

    DAppletBridge bridge("org.deepin.ds.dock.taskmanager");
    auto appletItem = bridge.applet();
    if (nullptr == appletItem)
        return false;
    bool res = true;
    QMetaObject::invokeMethod(appletItem, "RequestDock", Qt::DirectConnection, Q_RETURN_ARG(bool, res), Q_ARG(QString, id));
    return res;
}

bool DockDBusProxy::IsDocked(const QString &desktopFile)
{
    QString id = getAppID(desktopFile);
    if (id.isEmpty())
        return false;

    DAppletBridge bridge("org.deepin.ds.dock.taskmanager");
    auto appletItem = bridge.applet();
    if (nullptr == appletItem)
        return false;
    bool res = true;
    QMetaObject::invokeMethod(appletItem, "IsDocked", Qt::DirectConnection, Q_RETURN_ARG(bool, res), Q_ARG(QString, id));
    return res;
}

bool DockDBusProxy::RequestUndock(const QString &desktopFile)
{
    QString id = getAppID(desktopFile);
    DAppletBridge bridge("org.deepin.ds.dock.taskmanager");
    auto appletItem = bridge.applet();
    if (nullptr == appletItem)
        return false;
    bool res = true;
    QMetaObject::invokeMethod(appletItem, "RequestUndock", Qt::DirectConnection, Q_RETURN_ARG(bool, res), Q_ARG(QString, id));
    return res;
}

void DockDBusProxy::ActivateWindow(uint32_t win)
{
    qDebug() << "ActivateWindow" << win;
    
    // 通过 taskmanager 来激活窗口，避免直接依赖 X11Utils
    DAppletBridge bridge("org.deepin.ds.dock.taskmanager");
    auto appletItem = bridge.applet();
    if (appletItem) {
        QMetaObject::invokeMethod(appletItem, "activateWindow", Qt::QueuedConnection, Q_ARG(uint32_t, win));
    } else {
        qWarning() << "Cannot activate window: taskmanager applet not available";
    }
}

QStringList DockDBusProxy::GetLoadedPlugins()
{
    // TODO: implement this function
    return QStringList();
}

static QString localizedPluginName(const QJsonObject &plugin)
{
    const QString locale = QLocale::system().name();
    const QString language = locale.section(QLatin1Char('_'), 0, 0);
    const QStringList candidates = {
        QStringLiteral("Name[%1]").arg(locale),
        QStringLiteral("Name[%1]").arg(language),
        QStringLiteral("Name[zh_CN]"),
        QStringLiteral("Name"),
    };
    for (const QString &key : candidates) {
        const QString value = plugin.value(key).toString().trimmed();
        if (!value.isEmpty()) {
            return value;
        }
    }
    return {};
}

Dtk::Core::DConfig *DockDBusProxy::appletConfig(const QString &pluginId)
{
    auto it = m_appletConfigs.constFind(pluginId);
    if (it != m_appletConfigs.constEnd()) {
        return it.value();
    }
    auto *config = Dtk::Core::DConfig::create(QStringLiteral("org.deepin.dde.shell"),
                                              QStringLiteral("org.deepin.dde.shell"),
                                              QLatin1Char('/') + pluginId,
                                              this);
    m_appletConfigs.insert(pluginId, config);
    if (config && config->isValid()) {
        connect(config, &Dtk::Core::DConfig::valueChanged, this, [this](const QString &key) {
            if (key == QLatin1String("enable")) {
                Q_EMIT widgetsChanged();
            }
        });
    }
    return config;
}

DockItemInfos DockDBusProxy::widgets()
{
    DockItemInfos infos;
    QSet<QString> seen;

    // Dock widget applets are DDE Shell child applets of the dock that carry
    // plugin metadata naming them for users. Their enabled state is the shared
    // per-applet DConfig switch.
    QDir pluginRoot(QStringLiteral("/usr/share/dde-shell"));
    const QStringList pluginDirs = pluginRoot.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &dirName : pluginDirs) {
        QFile metadataFile(pluginRoot.filePath(dirName + QStringLiteral("/metadata.json")));
        if (!metadataFile.open(QIODevice::ReadOnly)) {
            continue;
        }
        QJsonParseError error;
        const QJsonDocument document = QJsonDocument::fromJson(metadataFile.readAll(), &error);
        if (error.error != QJsonParseError::NoError || !document.isObject()) {
            continue;
        }
        const QJsonObject plugin = document.object().value(QStringLiteral("Plugin")).toObject();
        if (plugin.value(QStringLiteral("Parent")).toString() != QLatin1String("org.deepin.ds.dock")) {
            continue;
        }
        const QString displayName = localizedPluginName(plugin);
        const QString pluginId = plugin.value(QStringLiteral("Id")).toString().trimmed();
        if (displayName.isEmpty() || pluginId.isEmpty() || seen.contains(QStringLiteral("applet:") + pluginId)) {
            continue;
        }
        DockItemInfo info;
        info.name = pluginId;
        info.displayName = displayName;
        info.itemKey = QStringLiteral("applet:") + pluginId;
        info.settingKey = QStringLiteral("applet");
        info.dccIcon.clear();
        auto *config = appletConfig(pluginId);
        info.visible = !config || !config->isValid() || config->value(QStringLiteral("enable"), true).toBool();
        seen.insert(info.itemKey);
        infos.append(info);
    }

    // Card widgets are tray plugins exposing a card surface to the dock
    // compositor. DockPanel receives their descriptors from CardLeftDockArea.
    const QVariantMap widgetsVisible = DockSettings::instance()->widgetsVisible();
    for (const QVariant &value : parent()->cardWidgets()) {
        const QVariantMap card = value.toMap();
        const QString itemKey = card.value(QStringLiteral("itemKey")).toString().trimmed();
        if (itemKey.isEmpty() || seen.contains(itemKey)) {
            continue;
        }
        DockItemInfo info;
        info.name = card.value(QStringLiteral("pluginId")).toString();
        info.displayName = card.value(QStringLiteral("displayName")).toString().trimmed();
        if (info.displayName.isEmpty()) {
            info.displayName = info.name;
        }
        info.itemKey = itemKey;
        info.settingKey = QStringLiteral("card");
        info.dccIcon = card.value(QStringLiteral("dccIcon")).toString();
        info.visible = widgetsVisible.value(itemKey, true).toBool();
        seen.insert(itemKey);
        infos.append(info);
    }

    const QStringList order = DockSettings::instance()->widgetsOrder();
    if (!order.isEmpty()) {
        QHash<QString, int> ranks;
        for (int i = 0; i < order.size(); ++i) {
            ranks.insert(order.at(i), i);
        }
        std::stable_sort(infos.begin(), infos.end(), [&ranks](const DockItemInfo &left, const DockItemInfo &right) {
            const int leftRank = ranks.value(left.itemKey, std::numeric_limits<int>::max());
            const int rightRank = ranks.value(right.itemKey, std::numeric_limits<int>::max());
            return leftRank < rightRank;
        });
    }

    return infos;
}

void DockDBusProxy::setWidgetVisible(const QString &itemKey, bool visible)
{
    if (itemKey.startsWith(QLatin1String("applet:"))) {
        const QString pluginId = itemKey.mid(QStringLiteral("applet:").size());
        if (auto *config = appletConfig(pluginId); config && config->isValid()) {
            config->setValue(QStringLiteral("enable"), visible);
        }
        Q_EMIT widgetsChanged();
        return;
    }

    QVariantMap widgetsVisible = DockSettings::instance()->widgetsVisible();
    widgetsVisible.insert(itemKey, visible);
    DockSettings::instance()->setWidgetsVisible(widgetsVisible);
}

void DockDBusProxy::setWidgetOrder(const QStringList &itemKeys)
{
    QStringList order;
    order.reserve(itemKeys.size());
    for (const QString &key : itemKeys) {
        const QString trimmed = key.trimmed();
        if (!trimmed.isEmpty() && !order.contains(trimmed)) {
            order.append(trimmed);
        }
    }
    DockSettings::instance()->setWidgetsOrder(order);
}

DockItemInfos DockDBusProxy::plugins()
{
    DockItemInfos iteminfos;
    if (auto *tray = trayApplet()) {
        QMetaObject::invokeMethod(tray, "dockItemInfos", Qt::DirectConnection, qReturnArg(iteminfos));
    }

    for (auto *dockApplet : dockApplets(parent())) {
        if (!dockApplet->isSupported()) {
            continue;
        }
        iteminfos.append(dockApplet->dockItemInfo());
    }

    return iteminfos;
}

void DockDBusProxy::logInitialPluginState()
{
    QStringList visibleItemKeys;
    for (const auto &info : plugins()) {
        if (info.visible) {
            visibleItemKeys.append(info.itemKey);
        }
    }

#ifdef HAVE_DDE_API_EVENTLOGGER
    DDE_EventLogger::EventLogger::instance().writeEventLog(
        DDE_EventLogger::EventLoggerData(EVENT_LOGGER_TRAY_PLUGIN_LIST, QStringLiteral("dock_init"), {
            {QStringLiteral("tray_plugin_list"), visibleItemKeys.join(QStringLiteral(","))}
        }));
#endif
}

void DockDBusProxy::logCurrentVisiblePluginList(const QString &changedItemKey, bool changedVisible)
{
    QStringList visibleItemKeys;
    for (const auto &info : plugins()) {
        if (info.itemKey == changedItemKey) {
            if (changedVisible)
                visibleItemKeys.append(info.itemKey);
        } else if (info.visible) {
            visibleItemKeys.append(info.itemKey);
        }
    }

#ifdef HAVE_DDE_API_EVENTLOGGER
    DDE_EventLogger::EventLogger::instance().writeEventLog(
        DDE_EventLogger::EventLoggerData(EVENT_LOGGER_TRAY_PLUGIN_LIST, QStringLiteral("dock_plugins_changed"), {
            {QStringLiteral("tray_plugin_list"), visibleItemKeys.join(QStringLiteral(","))}
        }));
#endif
}

void DockDBusProxy::ReloadPlugins()
{
    parent()->ReloadPlugins();
}

void DockDBusProxy::callShow()
{
    parent()->callShow();
}

void DockDBusProxy::setItemOnDock(const QString &settingKey, const QString &itemKey, bool visible)
{
    for (auto *dockApplet : dockApplets(parent())) {
        if (dockApplet->dockItemInfo().itemKey == itemKey) {
            dockApplet->setVisible(visible);
            auto pluginsVisible = DockSettings::instance()->pluginsVisible();
            pluginsVisible[itemKey] = visible;
            DockSettings::instance()->setPluginsVisible(pluginsVisible);
            Q_EMIT pluginVisibleChanged(itemKey, visible);
            logCurrentVisiblePluginList(itemKey, visible);
            return;
        }
    }

    if (auto *tray = trayApplet()) {
        Q_EMIT pluginVisibleChanged(itemKey, visible);
        QMetaObject::invokeMethod(tray, "setItemOnDock", Qt::QueuedConnection, settingKey, itemKey, visible);
        logCurrentVisiblePluginList(itemKey, visible);
    }
}

void DockDBusProxy::setPluginVisible(const QString &pluginName, bool visible)
{
    // TODO: implement this function
    Q_UNUSED(pluginName)
    Q_UNUSED(visible)
}

bool DockDBusProxy::getPluginVisible(const QString &pluginName)
{
    // TODO: implement this function
    Q_UNUSED(pluginName)
    return true;
}

QString DockDBusProxy::getPluginKey(const QString &pluginName)
{
    // TODO: implement this function
    Q_UNUSED(pluginName)
    return QString();
}

void DockDBusProxy::resizeDock(int offset, bool dragging)
{
    Q_UNUSED(dragging)
    parent()->setIsResizing(true);
    parent()->setDockSize(offset);
    parent()->setIsResizing(false);
}

bool DockDBusProxy::showInPrimary() const
{
    return parent()->showInPrimary();
}

void DockDBusProxy::setShowInPrimary(bool newShowInPrimary)
{
    if (parent()->showInPrimary() == newShowInPrimary)
        return;

    parent()->setShowInPrimary(newShowInPrimary);
}

bool DockDBusProxy::locked() const
{
    return parent()->locked();
}

void DockDBusProxy::setLocked(bool newLocked)
{
    if (parent()->locked() == newLocked)
        return;

    parent()->setLocked(newLocked);
}

}
