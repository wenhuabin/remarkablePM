#include <QtCore/QBuffer>
#include <QtCore/QCryptographicHash>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QSaveFile>
#include <QtGui/QImageReader>
#include <QtNetwork/QNetworkAccessManager>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QNetworkRequest>

#include <dlfcn.h>
#include <unistd.h>

namespace {
constexpr qint64 MaximumCoverBytes = 2 * 1024 * 1024;
constexpr qint64 MaximumCacheBytes = 48 * 1024 * 1024;
constexpr int MaximumImageEdge = 2048;
constexpr auto CacheDirectory = QLatin1String("/home/root/.local/share/remarkable-weread/shelf-cover-cache");

bool isShelfCover(const QUrl &url)
{
    const auto scheme = url.scheme();
    const auto host = url.host();
    const auto path = url.path();
    if (scheme != QLatin1String("https") && scheme != QLatin1String("http"))
        return false;

    const bool coverCdn = host.endsWith(QLatin1String(".weread.qq.com"))
        || host == QLatin1String("wfqqreader-1252317822.image.myqcloud.com");
    const bool importedBookCover = host == QLatin1String("res.weread.qq.com")
        && path.startsWith(QLatin1String("/wrepub/CB_"))
        && path.endsWith(QLatin1String("_parsecover"));
    return (coverCdn && path.contains(QLatin1String("/cover/"))) || importedBookCover;
}

QString cachePath(const QUrl &url)
{
    const auto key = QCryptographicHash::hash(url.toEncoded(), QCryptographicHash::Sha256);
    return CacheDirectory + QLatin1Char('/') + QString::fromLatin1(key.toHex()) + QStringLiteral(".img");
}

void trimCache()
{
    QDir directory(CacheDirectory);
    const auto entries = directory.entryInfoList({QStringLiteral("*.img")},
                                                  QDir::Files | QDir::NoSymLinks, QDir::Time);
    qint64 retained = 0;
    for (const auto &entry : entries) {
        retained += entry.size();
        if (retained > MaximumCacheBytes)
            directory.remove(entry.fileName());
    }
}

void cacheCover(QNetworkReply *reply, const QString &path)
{
    if (reply->error() != QNetworkReply::NoError
        || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 200)
        return;

    auto bytes = reply->peek(MaximumCoverBytes + 1);
    if (bytes.isEmpty() || bytes.size() > MaximumCoverBytes)
        return;

    QBuffer buffer(&bytes);
    buffer.open(QIODevice::ReadOnly);
    QImageReader image(&buffer);
    const auto size = image.size();
    if (!size.isValid() || size.width() > MaximumImageEdge || size.height() > MaximumImageEdge
        || image.read().isNull() || !QDir().mkpath(CacheDirectory))
        return;

    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
        return;

    trimCache();
    constexpr char message[] = "[weread-cover-cache] cover stored\n";
    write(STDERR_FILENO, message, sizeof(message) - 1);
}
} // namespace

QNetworkReply *QNetworkAccessManager::get(const QNetworkRequest &request)
{
    using Get = QNetworkReply *(*)(QNetworkAccessManager *, const QNetworkRequest &);
    static const auto original = reinterpret_cast<Get>(
        dlsym(RTLD_NEXT, "_ZN21QNetworkAccessManager3getERK15QNetworkRequest"));
    const auto url = request.url();
    if (!isShelfCover(url))
        return original(this, request);

    const auto path = cachePath(url);
    const QFileInfo existing(path);
    if (existing.isFile() && !existing.isSymLink() && existing.size() > 0) {
        QNetworkRequest local(request);
        local.setUrl(QUrl::fromLocalFile(path));
        constexpr char message[] = "[weread-cover-cache] cover served from disk\n";
        write(STDERR_FILENO, message, sizeof(message) - 1);
        return original(this, local);
    }

    auto *reply = original(this, request);
    QObject::connect(reply, &QNetworkReply::finished, reply, [reply, path] {
        cacheCover(reply, path);
    });
    return reply;
}
