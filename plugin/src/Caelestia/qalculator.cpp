#include "qalculator.hpp"

#include <qdir.h>
#include <qfileinfo.h>
#include <qloggingcategory.h>
#include <qnetworkaccessmanager.h>
#include <qnetworkreply.h>
#include <qnetworkrequest.h>
#include <qsavefile.h>
#include <qstringlist.h>
#include <qtconcurrentrun.h>
#include <qthreadpool.h>

#include <libqalculate/qalculate.h>

#include <ctime>

#include "util/i18n.hpp"

namespace caelestia::shell {

using Qt::StringLiterals::operator""_s;
using util::i18n::mark;

Q_LOGGING_CATEGORY(lcQalculator, "caelestia.qalculator", QtInfoMsg)

namespace {

// Fork: currency rates older than this are downloaded again, checked each time the launcher's calculator opens
constexpr time_t RATES_MAX_AGE = 24 * 60 * 60;
constexpr int RATES_TIMEOUT_MS = 15000;

} // namespace

QMutex Qalculator::s_calculatorMutex;

Qalculator::Qalculator(QObject* parent)
    : QObject(parent) {
    if (!CALCULATOR) {
        // Calculator constructor sets the global `calculator` pointer (CALCULATOR macro),
        // but we need to assign it to a var so compiler doesn't flag it as a leak
        static const auto* s_instance = new Calculator();
        Q_UNUSED(s_instance)
        CALCULATOR->loadExchangeRates();
        CALCULATOR->loadGlobalDefinitions();
        CALCULATOR->loadLocalDefinitions();
    }
}

void Qalculator::refreshExchangeRates() {
    const auto now = std::time(nullptr);
    if (m_ratesDownloads > 0) // one download at a time
        return;

    QList<QPair<QUrl, QString>> sources;
    {
        const QMutexLocker locker(&s_calculatorMutex);
        if (now - CALCULATOR->getExchangeRatesTime() < RATES_MAX_AGE)
            return;
        for (int i = 1;; ++i) {
            const auto url = CALCULATOR->getExchangeRatesUrl(i);
            if (url.empty())
                break;
            sources.append(
                { QUrl(QString::fromStdString(url)), QString::fromStdString(CALCULATOR->getExchangeRatesFileName(i)) });
        }
    }

    // Fork: downloaded here rather than with libqalculate's fetchExchangeRates, which has to hold the calculator lock
    // (it reports through the shared message queue), so every calculation waited for it: up to 15 s on a network that
    // hangs. The files are swapped in whole, then loaded under the lock, which is quick
    m_ratesDownloads = static_cast<int>(sources.size());
    if (!m_network)
        m_network = new QNetworkAccessManager(this);

    for (const auto& [url, file] : std::as_const(sources)) {
        QNetworkRequest request(url);
        request.setTransferTimeout(RATES_TIMEOUT_MS);
        auto* reply = m_network->get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply, file] {
            reply->deleteLater();
            QSaveFile out(file);
            if (reply->error() != QNetworkReply::NoError || !QDir().mkpath(QFileInfo(file).path()) ||
                !out.open(QIODevice::WriteOnly) || out.write(reply->readAll()) < 0 || !out.commit()) {
                qCWarning(lcQalculator) << "Failed to download exchange rates from" << reply->url().toString() << ":"
                                        << reply->errorString() << "- retrying next time the calculator opens";
            }

            if (--m_ratesDownloads > 0)
                return;
            // Load whatever arrived, even if a source failed: the others are newer than what's loaded
            QThreadPool::globalInstance()->start([] {
                const QMutexLocker locker(&s_calculatorMutex);
                CALCULATOR->loadExchangeRates();
                CALCULATOR->clearMessages();
            });
        });
    }
}

QString Qalculator::eval(const QString& expr, bool printExpr) {
    if (expr.isEmpty()) {
        return {};
    }

    const auto [formatted, raw] = evaluate(expr);
    return printExpr ? formatted : raw;
}

void Qalculator::evalAsync(const QString& expr) {
    const auto gen = ++m_generation;

    if (expr.isEmpty()) {
        clearResult();
        setBusy(false);
        return;
    }

    setBusy(true);

    QtConcurrent::run([expr] {
        return evaluate(expr);
    }).then(this, [this, gen](const QPair<QString, QString>& result) {
        applyResult(gen, result);
    });
}

QString Qalculator::result() const {
    return m_result;
}

QString Qalculator::rawResult() const {
    return m_rawResult;
}

bool Qalculator::busy() const {
    return m_busy;
}

QPair<QString, QString> Qalculator::evaluate(const QString& expr) {
    const QMutexLocker locker(&s_calculatorMutex);

    const EvaluationOptions eo;
    PrintOptions po;
    po.interval_display = INTERVAL_DISPLAY_SIGNIFICANT_DIGITS;

    std::string parsed;
    const std::string result = CALCULATOR->calculateAndPrint(
        CALCULATOR->unlocalizeExpression(expr.toStdString(), eo.parse_options), 100, eo, po, &parsed);

    QStringList messages;
    bool hasError = false;
    bool hasWarning = false;
    while (CALCULATOR->message()) {
        const auto* msg = CALCULATOR->message();
        if (!msg->message().empty()) {
            hasError = hasError || msg->type() == MESSAGE_ERROR;
            hasWarning = hasWarning || msg->type() == MESSAGE_WARNING;
            messages << QString::fromStdString(msg->message());
        }
        CALCULATOR->nextMessage();
    }

    const auto answer = u"%1 = %2"_s.arg(QString::fromStdString(parsed), QString::fromStdString(result));
    if (messages.isEmpty())
        return { answer, QString::fromStdString(result) };

    const auto joined = messages.join(u"; "_s);
    if (hasError)
        // TRANSLATORS: %1 = a message from Qalculate, we don't translate it
        return { mark(u"error: %1"_s, { joined }), joined };
    // Fork: a warning or note comes with a result (e.g. log(-1), or currency on old rates), so show and copy the result
    // with the message beside it. Upstream showed and copied only the message
    if (hasWarning)
        // TRANSLATORS: %1 = calculation and result, %2 = a message from Qalculate, we don't translate it
        return { mark(u"%1 (warning: %2)"_s, { answer, joined }), QString::fromStdString(result) };
    return { u"%1 (%2)"_s.arg(answer, joined), QString::fromStdString(result) };
}

void Qalculator::applyResult(quint64 gen, const QPair<QString, QString>& result) {
    if (gen != m_generation)
        return;

    const auto& [formatted, raw] = result;

    if (m_result != formatted) {
        m_result = formatted;
        emit resultChanged();
    }
    if (m_rawResult != raw) {
        m_rawResult = raw;
        emit rawResultChanged();
    }

    setBusy(false);
}

void Qalculator::clearResult() {
    if (!m_result.isEmpty()) {
        m_result.clear();
        emit resultChanged();
    }
    if (!m_rawResult.isEmpty()) {
        m_rawResult.clear();
        emit rawResultChanged();
    }
}

void Qalculator::setBusy(bool busy) {
    if (m_busy == busy)
        return;

    m_busy = busy;
    emit busyChanged();
}

} // namespace caelestia::shell
