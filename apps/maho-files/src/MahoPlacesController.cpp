#include "MahoPlacesController.h"

#include "MahoDirectoryModel.h"

#include <KFilePlacesModel>
#include <QDir>
#include <QFileInfo>
#include <QSettings>
#include <Solid/OpticalDrive>

MahoPlacesController::MahoPlacesController(KFilePlacesModel *placesModel,
                                           MahoDirectoryModel *directoryModel,
                                           QObject *parent)
    : QObject(parent)
    , m_placesModel(placesModel)
    , m_directoryModel(directoryModel)
{
    Q_ASSERT(m_placesModel);
    Q_ASSERT(m_directoryModel);

    connect(m_placesModel, &KFilePlacesModel::setupDone, this,
            [this](const QModelIndex &index, bool success) {
        if (!m_pendingSetup.isValid() || index != m_pendingSetup)
            return;

        const QPersistentModelIndex pending = m_pendingSetup;
        const bool openAfterSetup = m_openAfterSetup;
        m_openAfterSetup = false;
        m_pendingSetup = QPersistentModelIndex();
        setBusyRow(-1);

        if (!success) {
            if (m_errorString.isEmpty())
                setErrorString(QStringLiteral("Could not mount this device."));
            return;
        }

        if (openAfterSetup) openIndex(pending);
    });

    connect(m_placesModel, &KFilePlacesModel::teardownDone, this,
            [this](const QModelIndex &index, Solid::ErrorType error, const QVariant &) {
        if (index != m_busyIndex) return;
        const QUrl deviceUrl = m_deviceUrl;
        setBusyRow(-1);
        if (error != Solid::NoError) {
            if (m_errorString.isEmpty()) setErrorString(QStringLiteral("Could not unmount this device."));
            return;
        }
        const QUrl current = m_directoryModel->currentUrl();
        if (deviceUrl.isLocalFile() && current.isLocalFile()) {
            const QString mount = QDir::cleanPath(deviceUrl.toLocalFile());
            const QString path = QDir::cleanPath(current.toLocalFile());
            if (path == mount || path.startsWith(mount + '/')) m_directoryModel->goHome();
        }
    });

    connect(m_placesModel, &KFilePlacesModel::errorMessage, this,
            [this](const QString &message) {
        // KFilePlacesModel also emits errorMessage for unrelated places.
        // The typed completion or row removal owns the busy state.
        setErrorString(message);
    });
    connect(m_directoryModel, &MahoDirectoryModel::currentUrlChanged, this, [this] {
        m_openAfterSetup = false;
        setErrorString({});
    });
    connect(m_directoryModel, &MahoDirectoryModel::activeTabChanged, this, [this] {
        m_openAfterSetup = false;
        setErrorString({});
    });
    connect(m_placesModel, &QAbstractItemModel::rowsRemoved, this, [this] {
        if (!m_busyIndex.isValid()) {
            m_pendingSetup = QPersistentModelIndex();
            m_openAfterSetup = false;
        }
        emit busyRowChanged();
    });
    connect(m_placesModel, &QAbstractItemModel::rowsInserted, this, [this] { emit busyRowChanged(); });
    connect(m_placesModel, &QAbstractItemModel::layoutChanged, this, [this] { emit busyRowChanged(); });
}

void MahoPlacesController::addBookmark(const QUrl &url)
{
    if(!url.isLocalFile()||!QFileInfo(url.toLocalFile()).isDir()) {setErrorString("Choose a local folder.");return;}
    if(!m_placesModel->bookmarkForUrl(url).isNull()) return;
    const QString label=QFileInfo(url.toLocalFile()).fileName();
    m_placesModel->addPlace(label.isEmpty()?url.toLocalFile():label,url,"folder");
    if(m_placesModel->bookmarkForUrl(url).isNull()) {setErrorString("Could not add bookmark.");return;}
    QSettings settings;auto owned=settings.value("FilesBookmarks/owned").toStringList();
    if(!owned.contains(url.toString())) {owned.append(url.toString());settings.setValue("FilesBookmarks/owned",owned);}
}
bool MahoPlacesController::canRemoveBookmark(const QUrl &url) const
{
    QSettings settings;
    return settings.value("FilesBookmarks/owned").toStringList().contains(url.toString()) && !m_placesModel->bookmarkForUrl(url).isNull();
}
void MahoPlacesController::removeBookmark(const QUrl &url)
{
    if(!canRemoveBookmark(url))return;
    for(int row=0;row<m_placesModel->rowCount();++row) {
        const auto index=m_placesModel->index(row,0);
        if(m_placesModel->url(index)==url&&!m_placesModel->isDevice(index)) {
            m_placesModel->removePlace(index);
            QSettings settings;auto owned=settings.value("FilesBookmarks/owned").toStringList();owned.removeAll(url.toString());settings.setValue("FilesBookmarks/owned",owned);
            return;
        }
    }
}
int MahoPlacesController::busyRow() const
{
    return m_busyIndex.isValid() ? m_busyIndex.row() : -1;
}

QString MahoPlacesController::errorString() const
{
    return m_errorString;
}

void MahoPlacesController::activate(int row)
{
    if (!m_placesModel)
        return;

    const QModelIndex index = m_placesModel->index(row, 0);
    if (!index.isValid())
        return;

    setErrorString({});

    if (m_placesModel->setupNeeded(index)) {
        if (m_busyIndex.isValid()) {
            setErrorString(QStringLiteral("A device operation is already running."));
            return;
        }
        m_openAfterSetup = true;
        m_pendingSetup = QPersistentModelIndex(index);
        setBusyRow(row);
        m_placesModel->requestSetup(index);
        return;
    }

    m_openAfterSetup = false;
    openIndex(index);
}

bool MahoPlacesController::canEject(int row) const
{
    if (!m_placesModel)
        return false;
    const QModelIndex index = m_placesModel->index(row, 0);
    return index.isValid() && index.data(KFilePlacesModel::EjectAllowedRole).toBool();
}

bool MahoPlacesController::canTeardown(int row) const
{
    if (!m_placesModel)
        return false;
    const QModelIndex index = m_placesModel->index(row, 0);
    return index.isValid() && m_placesModel->isTeardownAllowed(index);
}

void MahoPlacesController::eject(int row)
{
    if (!m_placesModel)
        return;
    if (m_busyIndex.isValid() || m_directoryModel->operationBusy()) {
        setErrorString(QStringLiteral("Finish the current operation before removing a device."));
        return;
    }
    const QModelIndex index = m_placesModel->index(row, 0);
    if (!index.isValid() || !canEject(row))
        return;
    setErrorString({});
    setBusyRow(row);
    auto device = m_placesModel->deviceForIndex(index);
    if (auto *drive = device.as<Solid::OpticalDrive>()) {
        connect(drive, &Solid::OpticalDrive::ejectDone, this,
                [this, pending=QPersistentModelIndex(index)](Solid::ErrorType error, const QVariant &, const QString &) {
            if (!pending.isValid() || pending != m_busyIndex) return;
            setBusyRow(-1);
            if (error != Solid::NoError && m_errorString.isEmpty())
                setErrorString(QStringLiteral("Could not eject this device."));
        }, Qt::SingleShotConnection);
    }
    m_placesModel->requestEject(index);
}

void MahoPlacesController::teardown(int row)
{
    if (!m_placesModel)
        return;
    if (m_busyIndex.isValid() || m_directoryModel->operationBusy()) {
        setErrorString(QStringLiteral("Finish the current operation before removing a device."));
        return;
    }
    const QModelIndex index = m_placesModel->index(row, 0);
    if (!index.isValid() || !canTeardown(row))
        return;
    setErrorString({});
    setBusyRow(row);
    m_placesModel->requestTeardown(index);
}

void MahoPlacesController::setBusyRow(int row)
{
    if (busyRow() == row) return;
    m_busyIndex = row < 0 ? QPersistentModelIndex() : QPersistentModelIndex(m_placesModel->index(row,0));
    m_deviceUrl = m_busyIndex.isValid() ? m_placesModel->url(m_busyIndex) : QUrl();
    emit busyRowChanged();
}

void MahoPlacesController::setErrorString(const QString &error)
{
    if (m_errorString == error)
        return;
    m_errorString = error;
    emit errorStringChanged();
}

void MahoPlacesController::openIndex(const QModelIndex &index)
{
    if (!index.isValid())
        return;

    const QUrl url = m_placesModel->url(index);
    if (!url.isValid() || url.isEmpty()) {
        setErrorString(QStringLiteral("This place is not available yet."));
        return;
    }

    m_directoryModel->openUrl(url);
}
