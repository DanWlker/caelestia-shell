#include "failedunits.hpp"

#include <qdatetime.h>
#include <qdbusargument.h>
#include <qdbusconnection.h>
#include <qdbusextratypes.h>
#include <qdbusmessage.h>
#include <qdbuspendingcall.h>
#include <qdbuspendingreply.h>
#include <qloggingcategory.h>
#include <qtimer.h>

#include <memory>

#include "core/toaster.hpp"
#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcFailedUnits, "caelestia.services.failedunits", QtInfoMsg)

} // namespace

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;
using util::i18n::mark;

namespace {

const QString k_service = u"org.freedesktop.systemd1"_s;
const QString k_path = u"/org/freedesktop/systemd1"_s;
const QString k_managerIface = u"org.freedesktop.systemd1.Manager"_s;
const QString k_unitIface = u"org.freedesktop.systemd1.Unit"_s;
// systemd calls a service started once its program launches, though it may exit straight after: how long it must keep
// running after that before a restart counts as working
constexpr int k_restartSettleMs = 1000;

QDBusMessage managerCall(const QString& method, const QVariantList& args = {}) {
    auto msg = QDBusMessage::createMethodCall(k_service, k_path, k_managerIface, method);
    msg.setArguments(args);
    return msg;
}

QDBusMessage unitPropertiesCall(const QString& path) {
    auto msg = QDBusMessage::createMethodCall(k_service, path, u"org.freedesktop.DBus.Properties"_s, u"GetAll"_s);
    msg.setArguments({ k_unitIface });
    return msg;
}

QVariantMap unitProperties(const QDBusMessage& reply) {
    return qdbus_cast<QVariantMap>(reply.arguments().value(0).value<QDBusArgument>());
}

} // namespace

FailedUnits::FailedUnits(QObject* parent)
    : QObject(parent) {
    // A unit changing state often changes several properties at once: one re-read for the burst. Not restarted by later
    // signals, so a unit that keeps changing can't hold the re-read off
    m_refreshTimer.setSingleShot(true);
    m_refreshTimer.setInterval(500);
    connect(&m_refreshTimer, &QTimer::timeout, this, qOverload<>(&FailedUnits::refresh));

    for (const auto scope : { Scope::System, Scope::User }) {
        auto conn = bus(scope);
        if (!conn.isConnected()) {
            qCWarning(lcFailedUnits) << "Bus not connected:" << conn.lastError().message();
            continue;
        }
        // systemd only sends unit signals to clients that subscribe
        conn.asyncCall(managerCall(u"Subscribe"_s));
        // Any unit's state changing (empty path = every unit)
        if (!conn.connect(k_service, QString(), u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s,
                { k_unitIface }, QString(), this, SLOT(scheduleRefresh())))
            qCWarning(lcFailedUnits) << "Failed to watch units:" << conn.lastError().message();
        conn.connect(k_service, k_path, k_managerIface, u"UnitRemoved"_s, this, SLOT(scheduleRefresh()));
    }
    // A slot for each bus, as job paths are only unique per bus
    bus(Scope::System)
        .connect(k_service, k_path, k_managerIface, u"JobRemoved"_s, this,
            SLOT(handleSystemJobRemoved(uint, QDBusObjectPath, QString, QString)));
    bus(Scope::User)
        .connect(k_service, k_path, k_managerIface, u"JobRemoved"_s, this,
            SLOT(handleUserJobRemoved(uint, QDBusObjectPath, QString, QString)));

    refresh();
}

void FailedUnits::restart(const QVariantMap& unit) {
    const auto scope = unit.value(u"user"_s).toBool() ? Scope::User : Scope::System;
    const auto name = unit.value(u"name"_s).toString();
    act(unit, u"RestartUnit"_s, { u"replace"_s }, [this, scope, name](const QDBusMessage& reply) {
        // Still busy until the job finishes
        m_restartJobs.insert({ scope, reply.arguments().value(0).value<QDBusObjectPath>().path() }, name);
    });
}

void FailedUnits::dismiss(const QVariantMap& unit) {
    const auto key =
        Key{ unit.value(u"user"_s).toBool() ? Scope::User : Scope::System, unit.value(u"name"_s).toString() };
    act(unit, u"ResetFailedUnit"_s, {}, [this, key](const QDBusMessage&) {
        setBusy(key, false);
    });
}

void FailedUnits::scheduleRefresh() {
    if (!m_refreshTimer.isActive())
        m_refreshTimer.start();
}

void FailedUnits::handleSystemJobRemoved(
    uint /*id*/, const QDBusObjectPath& job, const QString& /*unit*/, const QString& result) {
    restartFinished(Scope::System, job.path(), result);
}

void FailedUnits::handleUserJobRemoved(
    uint /*id*/, const QDBusObjectPath& job, const QString& /*unit*/, const QString& result) {
    restartFinished(Scope::User, job.path(), result);
}

QDBusConnection FailedUnits::bus(Scope scope) {
    return scope == Scope::User ? QDBusConnection::sessionBus() : QDBusConnection::systemBus();
}

// Without blocking: the bar would freeze while systemd is slow (e.g. during a daemon-reload). done gets the reply, or
// the error reply
void FailedUnits::call(
    Scope scope, const QDBusMessage& msg, const std::function<void(const QDBusMessage&)>& done, int timeout) {
    auto* watcher = new QDBusPendingCallWatcher(bus(scope).asyncCall(msg, timeout), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [done](QDBusPendingCallWatcher* self) {
        self->deleteLater();
        done(QDBusPendingReply<>(*self).reply());
    });
}

void FailedUnits::restartFinished(Scope scope, const QString& job, const QString& result) {
    const auto unit = m_restartJobs.take({ scope, job });
    if (unit.isNull())
        return; // not a restart from here

    if (result != u"done"_s) {
        // e.g. failed (couldn't start), timeout, dependency
        Toaster::instance()->toast(
            mark(u"Service failed to restart"_s), u"%1 (%2)"_s.arg(unit, result), u"error"_s, Toast::Type::Error);
        setBusy({ scope, unit }, false);
        return;
    }
    QTimer::singleShot(k_restartSettleMs, this, [this, scope, unit] {
        checkRestarted(scope, unit);
    });
}

void FailedUnits::checkRestarted(Scope scope, const QString& unit) {
    const auto couldNotCheck = [this, scope, unit](const QDBusMessage& error) {
        Toaster::instance()->toast(mark(u"Couldn't check the restarted service"_s),
            u"%1: %2"_s.arg(unit, error.errorMessage()), u"warning"_s, Toast::Type::Warning);
        setBusy({ scope, unit }, false);
    };
    call(scope, managerCall(u"GetUnit"_s, { unit }), [=, this](const QDBusMessage& reply) {
        if (reply.type() == QDBusMessage::ErrorMessage)
            return couldNotCheck(reply);
        const auto path = reply.arguments().value(0).value<QDBusObjectPath>().path();
        call(scope, unitPropertiesCall(path), [=, this](const QDBusMessage& propsReply) {
            if (propsReply.type() == QDBusMessage::ErrorMessage)
                return couldNotCheck(propsReply);
            const auto props = unitProperties(propsReply);
            // A unit set to restart itself on failure waits in auto-restart (or auto-restart-queued) between tries
            if (props.value(u"ActiveState"_s) == u"failed"_s ||
                props.value(u"SubState"_s).toString().startsWith(u"auto-restart"_s))
                Toaster::instance()->toast(mark(u"Service failed again"_s), unit, u"error"_s, Toast::Type::Error);
            else
                Toaster::instance()->toast(mark(u"Service restarted"_s), unit, u"restart_alt"_s, Toast::Type::Success);
            setBusy({ scope, unit }, false);
        });
    });
}

void FailedUnits::refresh() {
    refresh(Scope::System);
    refresh(Scope::User);
}

void FailedUnits::refresh(Scope scope) {
    const auto index = static_cast<size_t>(scope);
    const auto generation = ++m_refreshGeneration.at(index);
    call(scope, managerCall(u"ListUnitsFiltered"_s, { QStringList{ u"failed"_s } }),
        [=, this](const QDBusMessage& reply) {
            if (reply.type() == QDBusMessage::ErrorMessage) {
                // Keeps the last list rather than dropping this bus's failures
                qCWarning(lcFailedUnits) << "Failed to list units:" << reply.errorMessage();
                return;
            }

            // a(ssssssouso): name, description, load state, active state, sub state, followed, path, job id, type, path
            struct Read {
                QList<QVariantMap> units;
                qsizetype pending = 0;
            };
            const auto read = std::make_shared<Read>();
            QList<QString> paths;
            const auto arg = reply.arguments().value(0).value<QDBusArgument>();
            arg.beginArray();
            while (!arg.atEnd()) {
                QString name, description, load, active, sub, following, jobType;
                QDBusObjectPath path, jobPath;
                uint jobId = 0;
                arg.beginStructure();
                arg >> name >> description >> load >> active >> sub >> following >> path >> jobId >> jobType >> jobPath;
                arg.endStructure();
                read->units.append(
                    { { u"name"_s, name }, { u"description"_s, description }, { u"user"_s, scope == Scope::User } });
                paths.append(path.path());
            }
            arg.endArray();

            const auto finish = [this, scope, index, generation, read] {
                if (generation != m_refreshGeneration.at(index))
                    return; // a newer read started meanwhile
                // A unit whose properties couldn't be read is gone already
                read->units.removeIf([](const QVariantMap& unit) {
                    return !unit.contains(u"failedAt"_s);
                });
                m_found.at(index) = read->units;
                publish();
            };
            read->pending = paths.size();
            if (paths.isEmpty())
                return finish();
            for (qsizetype i = 0; i < paths.size(); i++) {
                call(scope, unitPropertiesCall(paths.at(i)), [read, i, finish](const QDBusMessage& propsReply) {
                    if (propsReply.type() != QDBusMessage::ErrorMessage) {
                        const auto props = unitProperties(propsReply);
                        const auto failedAt = props.value(u"StateChangeTimestamp"_s).toULongLong(); // µs
                        auto& unit = read->units[i];
                        unit.insert(
                            u"failedAt"_s, QDateTime::fromMSecsSinceEpoch(static_cast<qint64>(failedAt / 1000)));
                        unit.insert(u"canRestart"_s, props.value(u"CanStart"_s).toBool());
                    }
                    if (--read->pending == 0)
                        finish();
                });
            }
        });
}

void FailedUnits::publish() {
    QVariantList units;
    for (const auto scope : { Scope::System, Scope::User })
        for (auto unit : m_found.at(static_cast<size_t>(scope))) {
            unit.insert(u"busy"_s, m_busy.contains({ scope, unit.value(u"name"_s).toString() }));
            units.append(unit);
        }
    if (units != m_units) {
        m_units = units;
        emit unitsChanged();
    }
}

void FailedUnits::setBusy(const Key& unit, bool busy) {
    if (busy)
        m_busy.insert(unit);
    else
        m_busy.remove(unit);
    publish();
}

void FailedUnits::act(const QVariantMap& unit, const QString& method, const QVariantList& extraArgs,
    const std::function<void(const QDBusMessage&)>& onReply) {
    const auto name = unit.value(u"name"_s).toString();
    const auto key = Key{ unit.value(u"user"_s).toBool() ? Scope::User : Scope::System, name };
    if (m_busy.contains(key))
        return;
    setBusy(key, true);

    auto msg = managerCall(method, QVariantList{ name } + extraArgs);
    msg.setInteractiveAuthorizationAllowed(true); // system units: lets polkit ask for a password
    // Long enough to type the password
    constexpr int timeout = 5 * 60 * 1000;
    call(
        key.first, msg,
        [this, key, onReply](const QDBusMessage& reply) {
            if (reply.type() == QDBusMessage::ErrorMessage) {
                qCWarning(lcFailedUnits) << "Failed to act on" << key.second << ":" << reply.errorMessage();
                Toaster::instance()->toast(
                    mark(u"Service action failed"_s), reply.errorMessage(), u"error"_s, Toast::Type::Error);
                setBusy(key, false);
            } else {
                onReply(reply);
            }
        },
        timeout);
}

} // namespace caelestia::shell::services
