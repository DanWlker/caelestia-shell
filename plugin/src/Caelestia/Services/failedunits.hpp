#pragma once

#include <qdbusconnection.h>
#include <qdbusextratypes.h>
#include <qdbusmessage.h>
#include <qhash.h>
#include <qlist.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qset.h>
#include <qstring.h>
#include <qtimer.h>
#include <qvariant.h>

#include <array>
#include <functional>

namespace caelestia::shell::services {

// Fork: systemd units (system and user) in the failed state, re-read whenever systemd reports a unit changing
class FailedUnits : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // [{ name, description, user, failedAt, canRestart, busy }]: user is false for system units, failedAt is when it
    // failed, canRestart is false for units systemd won't start by request (e.g. scopes), busy while a restart or
    // dismiss of it is still running
    Q_PROPERTY(QVariantList units READ units NOTIFY unitsChanged)

public:
    explicit FailedUnits(QObject* parent = nullptr);

    [[nodiscard]] QVariantList units() const { return m_units; }

    // unit is an entry of units. A system unit asks for a password first (through the shell's polkit agent). A toast
    // says how the restart went
    Q_INVOKABLE void restart(const QVariantMap& unit);
    Q_INVOKABLE void dismiss(const QVariantMap& unit); // systemctl reset-failed

signals:
    void unitsChanged();

private slots:
    void scheduleRefresh();
    void handleSystemJobRemoved(uint id, const QDBusObjectPath& job, const QString& unit, const QString& result);
    void handleUserJobRemoved(uint id, const QDBusObjectPath& job, const QString& unit, const QString& result);

private:
    enum class Scope : quint8 {
        System,
        User,
    };
    using Key = QPair<Scope, QString>; // a unit name or job path, which are only unique per bus

    static QDBusConnection bus(Scope scope);
    void call(
        Scope scope, const QDBusMessage& msg, const std::function<void(const QDBusMessage&)>& done, int timeout = -1);
    void refresh();
    void refresh(Scope scope);
    void publish();
    void act(const QVariantMap& unit, const QString& method, const QVariantList& extraArgs,
        const std::function<void(const QDBusMessage&)>& onReply);
    void restartFinished(Scope scope, const QString& job, const QString& result);
    void checkRestarted(Scope scope, const QString& unit);
    void setBusy(const Key& unit, bool busy);

    QTimer m_refreshTimer;
    std::array<QList<QVariantMap>, 2> m_found;    // per scope, as last read (without busy)
    std::array<quint64, 2> m_refreshGeneration{}; // per scope, to drop a read that a newer one overtook
    QSet<Key> m_busy;                             // units with a restart or dismiss running
    QHash<Key, QString> m_restartJobs;            // job of a restart still running -> its unit
    QVariantList m_units;
};

} // namespace caelestia::shell::services
