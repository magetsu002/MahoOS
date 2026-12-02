#include <gio/gio.h>
#include <gio/gdesktopappinfo.h>

#include "MahoDirectoryModel.h"

#include <QClipboard>
#include <QCryptographicHash>
#include <QImageReader>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QStandardPaths>
#include <QMimeDatabase>
#include <QSet>
#include <QCollator>
#include <QDateTime>
#include <KIO/ApplicationLauncherJob>
#include <KApplicationTrader>
#include <KService>
#include <KIO/JobUiDelegateFactory>
#include <KIO/JobUiDelegate>
#include <KIO/OpenUrlJob>
#include <KJobUiDelegate>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <fcntl.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <QDrag>
#include <QFileInfo>
#include <QStorageInfo>
#include <QGuiApplication>
#include <QFontMetrics>
#include <QPixmap>
#include <QPalette>
#include <QPainter>
#include <QIcon>
#include <QLocale>
#include <QMimeData>
#include <QMouseEvent>
#include <QQuickItem>
#include <QQuickWindow>
#include <QScreen>
#include <QStyleHints>
#include <QUrl>
#include <QUuid>

#include <KIO/CopyJob>
#include <KIO/DeleteJob>
#include <KIO/DirectorySizeJob>
#include <KIO/Global>
#include <KIO/Job>
#include <KIO/ListJob>
#include <KIO/MkdirJob>
#include <KIO/RestoreJob>
#include <KIO/BatchRenameJob>
#include <KIO/FileUndoManager>
#include <KIO/StoredTransferJob>
#include <KJob>

#include <algorithm>
#include <cmath>
#include <utility>
#include <memory>

#include <sys/stat.h>

namespace {
constexpr int kMaximumSearchResults = 2000;
constexpr qint64 kPermanentDeleteTokenLifetimeMs = 5 * 60 * 1000;
constexpr auto kInternalDragMimeType = "application/x-maho-files-internal-drag";
constexpr auto kGnomeClipboardFormat = "x-special/gnome-copied-files";

// KIO's default clipboard updater rewrites every source to the target path on
// successful CopyJob::Move, even entries skipped in a conflict dialog. It also
// discards cut intent and can rewrite a newer selection. Maho owns clipboard
// state for this process, while the native job UI factory still owns dialogs.
class MahoClipboardJobExtension final : public KIO::JobUiDelegate
{
public:
    explicit MahoClipboardJobExtension(QObject *parent)
        : KIO::JobUiDelegate(KJobUiDelegate::AutoHandlingDisabled)
        , previous(KIO::defaultJobUiDelegateExtension())
    {
        setParent(parent);
        KIO::setDefaultJobUiDelegateExtension(this);
    }
    ~MahoClipboardJobExtension() override
    {
        if (KIO::defaultJobUiDelegateExtension()==this)
            KIO::setDefaultJobUiDelegateExtension(previous);
    }
    KIO::ClipboardUpdater *createClipboardUpdater(KIO::Job *, ClipboardUpdaterMode) override { return nullptr; }
    void updateUrlInClipboard(const QUrl &, const QUrl &) override {}
private:
    KIO::JobUiDelegateExtension *previous;
};

void installClipboardJobExtension()
{
    static QPointer<MahoClipboardJobExtension> extension;
    if (!extension && QCoreApplication::instance())
        extension = new MahoClipboardJobExtension(QCoreApplication::instance());
}

// Use the same public GIO association API as Thunar. KDE remains the
// fallback for KIO-only locations and desktop entries not available to GIO.
bool blenderFilename(const QUrl &url)
{
    const QString name=url.fileName().toLower();
    const qsizetype dot=name.lastIndexOf(".blend");
    if (dot<0) return false;
    const QString tail=name.mid(dot+6);
    return tail.isEmpty() || (tail.size()<=3 && std::all_of(tail.cbegin(),tail.cend(),[](QChar c){return c.isDigit();}));
}

QString curatedIcon(const KFileItem &item)
{
    if (item.isDir()) return item.iconName();
    const auto type=item.mimetype();
    if (blenderFilename(item.url())) return QStringLiteral("application-x-blender");
    if (type=="application/pdf") return QStringLiteral("maho-type-pdf");
    if (type.startsWith("audio/")) return QStringLiteral("maho-type-audio");
    if (type.startsWith("video/")) return QStringLiteral("maho-type-video");
    if (type.startsWith("image/")) return QStringLiteral("maho-type-image");
    if (type.contains("zip") || type.contains("compressed") || type.contains("tar") || type.contains("archive") || type.contains("zstd")) return QStringLiteral("maho-type-archive");
    if (type.startsWith("text/") && (type.contains("python") || type.contains("script") || type.contains("c++") || type.contains("javascript") || type.contains("x-c"))) return QStringLiteral("maho-type-code");
    if (type=="application/octet-stream" || item.iconName()=="unknown" || item.iconName()=="application-octet-stream") return QStringLiteral("maho-type-generic");
    if (type=="text/plain") return QStringLiteral("maho-type-text");
    return item.iconName();
}

QString gioContentType(const QUrl &url, const QString &fallback)
{
    if (!url.isLocalFile()) return fallback;
    GFile *file=g_file_new_for_uri(url.toEncoded().constData());
    GFileInfo *info=g_file_query_info(file,G_FILE_ATTRIBUTE_STANDARD_CONTENT_TYPE,
                                     G_FILE_QUERY_INFO_NONE,nullptr,nullptr);
    QString type=fallback;
    if (info) {
        const char *content=g_file_info_get_content_type(info);
        if (content && *content) type=QString::fromUtf8(content);
        g_object_unref(info);
    }
    g_object_unref(file);
    // Blender backups retain the project extension plus a generation number;
    // compressed project files may otherwise be classified as generic Zstd.
    if (blenderFilename(url) && (type=="application/zstd" || type=="application/x-zstd"
            || type=="application/octet-stream" || type=="application/x-blender"))
        return QStringLiteral("application/x-blender");
    return type;
}

GAppInfo *gioDefault(const QUrl &url,const QString &type)
{
    GAppInfo *app=type.isEmpty()?nullptr:g_app_info_get_default_for_type(type.toUtf8().constData(),!url.isLocalFile());
    if (!app && type=="application/x-blender") {
        GDesktopAppInfo *entry=g_desktop_app_info_new("blender.desktop");
        if (entry) app=G_APP_INFO(entry);
    }
    if (!app && url.isLocalFile()) {
        GFile *file=g_file_new_for_uri(url.toEncoded().constData());
        app=g_file_query_default_handler(file,nullptr,nullptr);
        g_object_unref(file);
    }
    return app;
}

QString appId(GAppInfo *app)
{
    return app?QString::fromUtf8(g_app_info_get_id(app)):QString();
}

bool gioLaunch(GAppInfo *app,const QUrl &url,QString *error)
{
    GError *err=nullptr;
    GFile *file=g_file_new_for_uri(url.toEncoded().constData());
    GList *files=g_list_append(nullptr,file);
    GAppLaunchContext *context=g_app_launch_context_new();
    const bool ok=g_app_info_launch(app,files,context,&err);
    if (err) { if(error) *error=QString::fromUtf8(err->message); g_error_free(err); }
    g_object_unref(context);
    g_list_free(files);
    g_object_unref(file);
    return ok;
}

bool recentBefore(const KFileItem &left, const KFileItem &right)
{
    const auto a = left.time(KFileItem::ModificationTime);
    const auto b = right.time(KFileItem::ModificationTime);
    return a != b ? a > b : left.url().toEncoded() < right.url().toEncoded();
}

struct FileClipboard {
    QList<QUrl> urls;
    bool cut = false;
};

FileClipboard fileClipboard(const QMimeData *mime)
{
    if (!mime)
        return {};
    if (mime->hasFormat(QString::fromLatin1(kGnomeClipboardFormat))) {
        const auto lines = mime->data(QString::fromLatin1(kGnomeClipboardFormat)).split('\n');
        if (lines.isEmpty())
            return {};
        const QByteArray verb = lines.first().trimmed();
        if (verb != "cut" && verb != "copy")
            return {};
        FileClipboard result;
        result.cut = verb == "cut";
        for (qsizetype i = 1; i < lines.size(); ++i) {
            const QByteArray line = lines.at(i).trimmed();
            if (line.isEmpty())
                continue;
            const QUrl url = QUrl::fromEncoded(line, QUrl::StrictMode);
            if (!url.isValid() || url.isRelative() || url.scheme().isEmpty())
                return {};
            if (!result.urls.contains(url))
                result.urls.append(url);
        }
        // Conflicting KDE/GNOME intent or targets must not cause an unintended move.
        if (mime->hasFormat(QStringLiteral("application/x-kde-cutselection"))
            && (mime->data(QStringLiteral("application/x-kde-cutselection")) == "1") != result.cut)
            return {};
        if (mime->hasUrls() && mime->urls() != result.urls)
            return {};
        return result;
    }
    return {mime->urls(), mime->data(QStringLiteral("application/x-kde-cutselection")) == "1"};
}
}

MahoDirectoryModel::MahoDirectoryModel(QObject *parent, bool passive)
    : QAbstractListModel(parent)
    , m_lister(this)
{
    installClipboardJobExtension();
    m_lister.setAutoUpdate(true);
    m_lister.setAutoErrorHandlingEnabled(false);
    m_lister.setDelayedMimeTypes(false);
    m_lister.setRequestMimeTypeWhileListing(true);
    m_lister.setShowHiddenFiles(m_showHidden);

    m_thumbnailTimer.setSingleShot(true);
    m_thumbnailTimer.setInterval(90);
    connect(&m_thumbnailTimer,&QTimer::timeout,this,&MahoDirectoryModel::flushThumbnailQueue);
    QDBusConnection::sessionBus().connect(QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
        QStringLiteral("/org/freedesktop/thumbnails/Thumbnailer1"),
        QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),QStringLiteral("Ready"),
        this,SLOT(onThumbnailReady(uint,QStringList)));
    m_recentPublishTimer.setSingleShot(true);
    m_recentPublishTimer.setInterval(180);
    connect(&m_recentPublishTimer, &QTimer::timeout, this, &MahoDirectoryModel::publishRecentItems);
    m_searchPublishTimer.setSingleShot(true);
    m_searchPublishTimer.setInterval(160);
    connect(&m_searchPublishTimer, &QTimer::timeout, this, &MahoDirectoryModel::publishSearchItems);
    m_directoryPublishTimer.setSingleShot(true);
    m_directoryPublishTimer.setInterval(65);
    connect(&m_directoryPublishTimer, &QTimer::timeout, this, &MahoDirectoryModel::rebuildFromLister);
    m_searchDebounce.setSingleShot(true);
    m_searchDebounce.setInterval(180);
    connect(&m_searchDebounce, &QTimer::timeout, this, &MahoDirectoryModel::startSearchJob);

    connect(&m_lister, &KCoreDirLister::started, this, [this](const QUrl &) {
        if (m_searchQuery.isEmpty() && m_currentUrl.scheme() != QStringLiteral("timeline")) {
            setErrorString({});
            setLoading(true);
        }
    });

    connect(&m_lister, &KCoreDirLister::clear, this, [this]() {
        if (m_currentUrl.scheme() == QStringLiteral("timeline"))
            return;
        // Explicit navigation owns visible clearing; a same-location refresh
        // keeps the current snapshot until the lister provides fresh entries.
        m_sourceItems.clear();
    });

    connect(&m_lister, &KCoreDirLister::itemsAdded, this,
            [this](const QUrl &, const KFileItemList &) {
        if (!m_directoryPublishTimer.isActive()) m_directoryPublishTimer.start();
    });

    connect(&m_lister, &KCoreDirLister::itemsDeleted, this,
            [this](const KFileItemList &) {
        if (!m_directoryPublishTimer.isActive()) m_directoryPublishTimer.start();
    });

    connect(&m_lister, &KCoreDirLister::refreshItems, this,
            [this](const QList<QPair<KFileItem, KFileItem>> &) {
        if (!m_directoryPublishTimer.isActive()) m_directoryPublishTimer.start();
    });

    connect(&m_lister, &KCoreDirLister::completed, this, [this]() {
        m_directoryPublishTimer.stop();
        m_keepDirectorySnapshot=false;
        rebuildFromLister();
        if (m_searchQuery.isEmpty() && !m_recentJob)
            setLoading(false);
    });

    connect(&m_lister, &KCoreDirLister::canceled, this, [this]() {
        m_keepDirectorySnapshot=false;
        if (!m_recentJob && !m_searchJob)
            setLoading(false);
    });

    connect(&m_lister, &KCoreDirLister::jobError, this, [this](KIO::Job *job) {
        if (!m_searchQuery.isEmpty() || m_currentUrl.scheme() == QStringLiteral("timeline"))
            return;
        m_keepDirectorySnapshot=false;
        m_sourceItems.clear();
        updateVisibleItems({});
        setLoading(false);
        setErrorString(job ? job->errorString() : QStringLiteral("Could not read this location."));
    });

    connect(&m_lister, &KCoreDirLister::redirection, this,
            [this](const QUrl &, const QUrl &newUrl) {
        setCurrentUrl(newUrl);
        if (m_historyIndex >= 0 && m_historyIndex < m_history.size()) {
            m_history[m_historyIndex] = newUrl;
            emit historyChanged();
        }
    });

    if (QGuiApplication::clipboard()) {
        connect(QGuiApplication::clipboard(), &QClipboard::dataChanged,
                this, [this]() { ++m_clipboardGeneration; emit canPasteChanged(); });
    }

    if (!passive && QGuiApplication::instance())
        QGuiApplication::instance()->installEventFilter(this);
    auto *undo=KIO::FileUndoManager::self();
    connect(undo,&KIO::FileUndoManager::undoAvailable,this,&MahoDirectoryModel::undoChanged);
    connect(undo,&KIO::FileUndoManager::undoTextChanged,this,&MahoDirectoryModel::undoChanged);
    connect(undo,&KIO::FileUndoManager::redoAvailable,this,&MahoDirectoryModel::undoChanged);
    connect(undo,&KIO::FileUndoManager::undoJobFinished,this,[this] {
        if (!m_undoBusy) return;
        m_undoBusy=false;
        if(m_redoRunning) {
            m_redoRunning=false;
            if(m_redoRename && permanentDeleteTargetMatches(m_redoRename->target)) {
                const auto serial=KIO::FileUndoManager::self()->currentCommandSerialNumber();
                m_ownedUndoSerials.insert(serial);m_renameUndo.insert(serial,*m_redoRename);
            }
            m_redoRename.reset();
        } else if(m_redoRename) {
            auto original=m_redoRename->target; original.url=m_redoRename->original;
            if(!permanentDeleteTargetMatches(original)) m_redoRename.reset();
        }
        setOperationBusy(false);
        setOperationProgress(-1);
        reload();
        setOperationMessage(QStringLiteral("Undo finished. Review the affected folder."));
        emit undoChanged();
    });

    if(!passive) navigate(QUrl::fromLocalFile(QDir::homePath()), true);
}

MahoDirectoryModel::~MahoDirectoryModel()
{
    // KCoreDirLister emits clear() from its destructor. Because m_lister is
    // declared before the item arrays, C++ destroys those arrays first unless
    // callbacks are severed while every member is still alive. The old order
    // let the clear lambda access freed QList storage during normal shutdown.
    disconnect(&m_lister, nullptr, this, nullptr);
    cancelRecentJob();
    cancelSearchJob();
    if (m_propertiesJob) {
        KIO::DirectorySizeJob *job = m_propertiesJob.data();
        m_propertiesJob.clear();
        job->kill(KJob::Quietly);
    }
    if (m_activeOperation) {
        KJob *job = m_activeOperation.data();
        m_activeOperation.clear();
        disconnect(job, nullptr, this, nullptr);
        job->kill(KJob::Quietly);
    }
}

int MahoDirectoryModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_items.size();
}

QVariant MahoDirectoryModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_items.size())
        return {};

    const KFileItem &item = m_items.at(index.row());

    switch (role) {
    case Qt::DisplayRole:
    case NameRole:
        return item.url().isLocalFile() ? item.url().fileName() : item.text();
    case ParentPathRole:
        return searchDisplayName(item);
    case UrlRole:
        return item.url();
    case IconNameRole:
        return curatedIcon(item);
    case DirectoryRole:
        return item.isDir();
    case HiddenRole:
        return item.isHidden();
    case SizeRole:
        return QVariant::fromValue<qulonglong>(item.size());
    case SizeTextRole:
        return item.isDir() ? QString() : QLocale().formattedDataSize(item.size());
    case MimeTypeRole:
        return item.mimetype();
    case MimeCommentRole:
        return item.mimeComment();
    case ModifiedRole:
        return item.time(KFileItem::ModificationTime);
    case ModifiedTextRole:
        return item.timeString(KFileItem::ModificationTime);
    case LocalRole:
        return item.url().isLocalFile();
    case PreviewUrlRole: {
        const auto thumbnail=m_thumbnails.constFind(item.url());
        if (thumbnail!=m_thumbnails.cend()
            && thumbnail->first==item.time(KFileItem::ModificationTime).toSecsSinceEpoch())
            return thumbnail->second;
        if (item.url().isLocalFile() && item.mimetype().startsWith(QStringLiteral("image/"))
            && item.size()<=8*1024*1024)
            return item.url();
        return QUrl();
    }
    default:
        return {};
    }
}

QHash<int, QByteArray> MahoDirectoryModel::roleNames() const
{
    return {
        {NameRole, "name"},
        {UrlRole, "url"},
        {IconNameRole, "iconName"},
        {DirectoryRole, "isDirectory"},
        {HiddenRole, "isHidden"},
        {SizeRole, "size"},
        {SizeTextRole, "sizeText"},
        {MimeTypeRole, "mimeType"},
        {MimeCommentRole, "mimeComment"},
        {ModifiedRole, "modified"},
        {ModifiedTextRole, "modifiedText"},
        {LocalRole, "isLocal"},
        {PreviewUrlRole, "previewUrl"},
        {ParentPathRole, "parentPath"},
    };
}

QVariantList MahoDirectoryModel::tabs() const
{
    QVariantList result;
    for (int i=0;i<m_tabs.size();++i) {
        const QUrl url=i==m_activeTab?m_currentUrl:m_tabs.at(i).url;
        QString title=url.fileName();
        if (url.scheme()=="timeline") title=QStringLiteral("Recent");
        if (url.scheme()=="trash") title=QStringLiteral("Trash");
        if (url.isLocalFile() && url.toLocalFile()==QDir::homePath()) title=QStringLiteral("Home");
        if (title.isEmpty()) title=url.toDisplayString(QUrl::PreferLocalFile);
        result.append(QVariantMap{{"title",title},{"url",url}});
    }
    return result;
}
void MahoDirectoryModel::saveCurrentTab()
{
    emit tabAboutToChange();
    if (m_activeTab>=0 && m_activeTab<m_tabs.size())
        m_tabs[m_activeTab]={m_currentUrl,m_history,m_historyIndex,m_searchQuery,m_tabs[m_activeTab].grid,m_tabs[m_activeTab].list};
}
QVariantMap MahoDirectoryModel::tabViewport() const
{
    const auto &t=m_tabs.at(m_activeTab);
    return {{"grid",t.grid},{"list",t.list}};
}
void MahoDirectoryModel::saveViewport(double grid,double list)
{
    if(std::isfinite(grid)&&std::isfinite(list)) {
        m_tabs[m_activeTab].grid=std::clamp(grid,0.,1.e9);
        m_tabs[m_activeTab].list=std::clamp(list,0.,1.e9);
    }
}
QVariantList MahoDirectoryModel::sessionTabs() const
{
    QVariantList result;
    for(int i=0;i<m_tabs.size();++i) {
        auto t=m_tabs.at(i);
        if(i==m_activeTab) {t.url=m_currentUrl;t.search=m_searchQuery;}
        if(!t.url.isLocalFile()) continue;
        result.append(QVariantMap{{"url",t.url.toString()},{"search",t.search},{"grid",t.grid},{"list",t.list},{"active",i==m_activeTab}});
    }
    return result;
}
void MahoDirectoryModel::restoreSession(const QVariantList &tabs,int active)
{
    QVector<TabState> restored; int selected=0;
    for(const auto &v:tabs) {
        const auto t=v.toMap();const QUrl url(t.value("url").toString());
        if(!url.isLocalFile()||!QFileInfo(url.toLocalFile()).isDir()) continue;
        if(t.value("active").toBool()) selected=restored.size();
        auto bound=[](double v){return std::isfinite(v)?std::clamp(v,0.,1.e9):0.;};
        restored.append({url,{url},0,t.value("search").toString().left(512),bound(t.value("grid").toDouble()),bound(t.value("list").toDouble())});
        if(restored.size()>=24) break;
    }
    if(restored.isEmpty()) return;
    Q_UNUSED(active);
    m_tabs=restored; activateTab(std::min(selected,int(m_tabs.size())-1));
}
void MahoDirectoryModel::openTerminal(const QUrl &url)
{
    if(!url.isLocalFile()||!QFileInfo(url.toLocalFile()).isDir()) {setOperationMessage("Choose a local folder.");return;}
    const auto terminal=QStandardPaths::findExecutable("kitty");
    if(terminal.isEmpty()||!QProcess::startDetached(terminal,{"--directory",url.toLocalFile()},url.toLocalFile())) setOperationMessage("Could not launch Kitty.");
}
void MahoDirectoryModel::transferSelection(const QVariantList &rows,const QUrl &destination,bool move)
{
    QVariantList urls; for(const auto &u:urlsForRows(normalizedRows(rows))) urls.append(u);
    dropUrls(urls,destination,move?Qt::MoveAction:Qt::CopyAction);
}
void MahoDirectoryModel::activateTab(int tab)
{
    m_activeTab=tab;
    const TabState state=m_tabs.at(tab);
    m_history=state.history;
    m_historyIndex=state.historyIndex;
    if (!m_searchQuery.isEmpty()) setSearchQuery({});
    navigate(state.url,false);
    if (!state.search.isEmpty()) setSearchQuery(state.search);
    emit historyChanged();
    emit activeTabChanged();
    emit tabsChanged();
}
void MahoDirectoryModel::newTab()
{
    appendTab(m_currentUrl.isEmpty()?QUrl::fromLocalFile(QDir::homePath()):m_currentUrl);
}
void MahoDirectoryModel::appendTab(const QUrl &url)
{
    if (m_tabs.size()>=24) { setOperationMessage(QStringLiteral("Tab limit reached.")); return; }
    saveCurrentTab();
    m_tabs.append(TabState{url,{url},0,{}});
    activateTab(m_tabs.size()-1);
    emit closedTabsChanged();
}
void MahoDirectoryModel::openFolderInNewTab(int row)
{
    if (!isDirectoryAt(row)) return;
    const QUrl url=urlAt(row);
    if (url.isLocalFile() && !QFileInfo(url.toLocalFile()).isDir()) {
        setOperationMessage(QStringLiteral("That folder is no longer available."));
        return;
    }
    appendTab(url);
}
void MahoDirectoryModel::revealContainingFolder(int row)
{
    const QUrl url=urlAt(row);
    if (!url.isLocalFile()) return;
    const QFileInfo info(url.toLocalFile());
    if (!info.exists() && !info.isSymLink()) {
        setOperationMessage(QStringLiteral("The selected item is no longer available."));
        return;
    }
    navigate(QUrl::fromLocalFile(info.absolutePath()),true);
    m_pendingSelectionUrl=url;
    const int existing=rowForUrl(url);
    if (existing>=0) {
        m_pendingSelectionUrl=QUrl();
        emit selectRowRequested(existing);
    }
}
void MahoDirectoryModel::reopenClosedTab()
{
    if (!canReopenTab()) return;
    saveCurrentTab();
    const auto restored=m_closedTabs.takeLast();
    m_tabs.append(restored);
    activateTab(m_tabs.size()-1);
    emit closedTabsChanged();
}
void MahoDirectoryModel::switchTab(int tab)
{
    if (tab<0 || tab>=m_tabs.size() || tab==m_activeTab) return;
    saveCurrentTab();
    activateTab(tab);
}
void MahoDirectoryModel::closeTab(int tab)
{
    if (tab<0 || tab>=m_tabs.size() || m_tabs.size()==1) return;
    saveCurrentTab();
    const bool active=tab==m_activeTab;
    m_closedTabs.append(m_tabs.at(tab));
    if (m_closedTabs.size()>16) m_closedTabs.removeFirst();
    m_tabs.removeAt(tab);
    emit closedTabsChanged();
    if (active) activateTab(std::min(tab,int(m_tabs.size())-1));
    else {
        if (tab<m_activeTab) { --m_activeTab; emit activeTabChanged(); }
        emit tabsChanged();
    }
}
bool MahoDirectoryModel::canUndo() const
{
    auto *manager=KIO::FileUndoManager::self();
    return !m_operationBusy && manager->isUndoAvailable()
        && m_ownedUndoSerials.contains(manager->currentCommandSerialNumber());
}
QString MahoDirectoryModel::undoText() const
{
    return canUndo()?KIO::FileUndoManager::self()->undoText():QStringLiteral("Undo");
}
bool MahoDirectoryModel::canRedo() const
{
    return !m_operationBusy && m_redoRename.has_value() && KIO::FileUndoManager::self()->isRedoAvailable();
}
void MahoDirectoryModel::redoLastOperation()
{
    if(!canRedo()) return;
    auto original=m_redoRename->target; original.url=m_redoRename->original;
    const QFileInfo dest(m_redoRename->target.url.toLocalFile());
    if(!permanentDeleteTargetMatches(original)||dest.exists()||dest.isSymLink()) {
        m_redoRename.reset();setOperationMessage("Redo refused: source or destination changed.");emit undoChanged();return;
    }
    m_redoRunning=true;m_undoBusy=true;setOperationBusy(true);setOperationProgress(-1);
    KIO::FileUndoManager::self()->redo();
}
void MahoDirectoryModel::undoLastOperation()
{
    if (!canUndo()) return;
    auto *manager=KIO::FileUndoManager::self();
    const quint64 serial=manager->currentCommandSerialNumber();
    if (m_undoCreatedItems.contains(serial)) {
        const auto target=m_undoCreatedItems.value(serial);
        const QFileInfo item(target.url.toLocalFile());
        const bool empty=item.isDir()
            ? QDir(item.absoluteFilePath()).entryList(QDir::AllEntries|QDir::Hidden|QDir::System|QDir::NoDotAndDotDot).isEmpty()
            : item.isFile() && item.size()==0;
        if (!permanentDeleteTargetMatches(target) || !empty) {
            m_ownedUndoSerials.remove(serial);
            m_undoCreatedItems.remove(serial);
            setOperationMessage(QStringLiteral("Undo refused: the created item changed or now contains data."));
            emit undoChanged();
            return;
        }
    }
    m_redoRename.reset();
    if(m_renameUndo.contains(serial)&&permanentDeleteTargetMatches(m_renameUndo.value(serial).target)) m_redoRename=m_renameUndo.value(serial);
    m_renameUndo.remove(serial);
    m_ownedUndoSerials.remove(serial);
    m_undoCreatedItems.remove(serial);
    m_undoBusy=true;
    setOperationBusy(true);
    setOperationProgress(-1);
    setOperationMessage(QStringLiteral("Undoing last file operation…"));
    emit undoChanged();
    manager->undo();
}

QUrl MahoDirectoryModel::currentUrl() const
{
    return m_currentUrl;
}

QString MahoDirectoryModel::displayPath() const
{
    if (m_currentUrl.scheme() == QStringLiteral("timeline")) {
        const QString tail = m_currentUrl.path().section(
            QLatin1Char('/'), -1, -1, QString::SectionSkipEmpty);
        if (tail == QStringLiteral("recent"))
            return QStringLiteral("Recent Files");

        const QDate date = timelineDate(m_currentUrl);
        if (date == QDate::currentDate())
            return QStringLiteral("Modified Today");
        if (date == QDate::currentDate().addDays(-1))
            return QStringLiteral("Modified Yesterday");
        if (date.isValid())
            return QStringLiteral("Modified %1").arg(QLocale().toString(date, QLocale::ShortFormat));
        return QStringLiteral("Recent Files");
    }

    if (m_currentUrl.isLocalFile())
        return QDir::toNativeSeparators(m_currentUrl.toLocalFile());
    return m_currentUrl.toDisplayString(QUrl::PreferLocalFile);
}

bool MahoDirectoryModel::loading() const
{
    return m_loading;
}

QString MahoDirectoryModel::errorString() const
{
    return m_errorString;
}

bool MahoDirectoryModel::canGoBack() const
{
    return m_historyIndex > 0;
}

bool MahoDirectoryModel::canGoForward() const
{
    return m_historyIndex >= 0 && m_historyIndex + 1 < m_history.size();
}

bool MahoDirectoryModel::showHidden() const
{
    return m_showHidden;
}

QString MahoDirectoryModel::searchQuery() const
{
    return m_searchQuery;
}

QString MahoDirectoryModel::sortKey() const
{
    return m_sortKey;
}

bool MahoDirectoryModel::sortDescending() const
{
    return m_sortDescending;
}

bool MahoDirectoryModel::operationBusy() const
{
    return m_operationBusy;
}

int MahoDirectoryModel::operationProgress() const
{
    return m_operationProgress;
}

bool MahoDirectoryModel::canCancelOperation() const
{
    return !m_activeOperation.isNull();
}

QString MahoDirectoryModel::operationMessage() const
{
    return m_operationMessage;
}

bool MahoDirectoryModel::canPaste() const
{
    if (m_operationBusy || !canMutateCurrentDirectory())
        return false;

    const QClipboard *clipboard = QGuiApplication::clipboard();
    const QMimeData *mime = clipboard ? clipboard->mimeData() : nullptr;
    return !fileClipboard(mime).urls.isEmpty();
}

bool MahoDirectoryModel::canMutateCurrentDirectory() const
{
    if (!m_currentUrl.isLocalFile())
        return false;

    const QFileInfo directory(m_currentUrl.toLocalFile());
    return directory.exists() && directory.isDir() && directory.isWritable();
}

void MahoDirectoryModel::openUrl(const QUrl &url)
{
    navigate(url, true);
}

void MahoDirectoryModel::openLocation(const QString &location)
{
    const QString base = m_currentUrl.isLocalFile() ? m_currentUrl.toLocalFile() : QDir::homePath();
    QString input = location.trimmed();
    if (input.isEmpty())
        return;
    if (input == QStringLiteral("~") || input.startsWith(QStringLiteral("~/")))
        input.replace(0, 1, QDir::homePath());
    const QUrl url = QUrl::fromUserInput(input, base, QUrl::AssumeLocalFile);
    navigate(url, true);
}

void MahoDirectoryModel::openIndex(int row)
{
    if (row < 0 || row >= m_items.size())
        return;

    const KFileItem item = m_items.at(row);
    if (item.url().isLocalFile() && !QFileInfo::exists(item.url().toLocalFile())) {
        setOperationMessage(QStringLiteral("The selected item is no longer available.")); return;
    }
    if (item.isDir()) {
        navigate(item.url(), true);
        return;
    }

    // Do not create a second association authority. Use the same XDG default as Settings.
    if (item.url().isLocalFile()) {
        if (GAppInfo *app=gioDefault(item.url(),gioContentType(item.url(),item.mimetype()))) {
            QString error;
            const bool ok=gioLaunch(app,item.url(),&error);
            g_object_unref(app);
            if (!ok) setOperationMessage(error);
            return;
        }
    }
    auto *job = new KIO::OpenUrlJob(item.url(), item.mimetype(), this);
    job->setUiDelegate(KIO::createDefaultJobUiDelegate(
        KJobUiDelegate::AutoHandlingEnabled, nullptr));
    connect(job, &KJob::result, this, [this, item](KJob *completed) {
        if (completed->error()) {
            setOperationMessage(QStringLiteral("Could not open %1: %2")
                .arg(item.text(), completed->errorString()));
        }
    });
    job->start();
}

void MahoDirectoryModel::goBack()
{
    if (!canGoBack())
        return;
    --m_historyIndex;
    emit historyChanged();
    navigate(m_history.at(m_historyIndex), false);
}

void MahoDirectoryModel::goForward()
{
    if (!canGoForward())
        return;
    ++m_historyIndex;
    emit historyChanged();
    navigate(m_history.at(m_historyIndex), false);
}

void MahoDirectoryModel::goUp()
{
    if (!m_currentUrl.isValid())
        return;

    if (m_currentUrl.scheme() == QStringLiteral("timeline")) {
        goHome();
        return;
    }

    QUrl parent = m_currentUrl.adjusted(QUrl::StripTrailingSlash);
    parent = parent.adjusted(QUrl::RemoveFilename);
    if (parent.isValid() && !parent.isEmpty() && parent != m_currentUrl)
        navigate(parent, true);
}

void MahoDirectoryModel::goHome()
{
    navigate(QUrl::fromLocalFile(QDir::homePath()), true);
}

void MahoDirectoryModel::goRecent()
{
    navigate(QUrl(QStringLiteral("timeline:/recent")), true);
}

void MahoDirectoryModel::reload()
{
    if (!m_currentUrl.isValid())
        return;

    if (!m_searchQuery.isEmpty() && m_currentUrl.isLocalFile()) {
        m_searchDebounce.stop();
        startSearchJob();
        return;
    }

    navigate(m_currentUrl, false);
}

void MahoDirectoryModel::setShowHidden(bool show)
{
    if (m_showHidden == show)
        return;

    m_showHidden = show;
    m_lister.setShowHiddenFiles(show);
    emit showHiddenChanged();

    if (!m_searchQuery.isEmpty() && m_currentUrl.isLocalFile()) {
        m_searchDebounce.start();
        return;
    }

    reload();
}

void MahoDirectoryModel::setSortKey(const QString &key)
{
    const QString normalized = key.trimmed().toLower();
    if (normalized != QStringLiteral("name")
        && normalized != QStringLiteral("modified")
        && normalized != QStringLiteral("size")
        && normalized != QStringLiteral("type")) {
        setOperationMessage(QStringLiteral("That sort mode is not supported."));
        return;
    }
    if (m_sortKey == normalized)
        return;

    m_sortKey = normalized;
    if (m_currentUrl.scheme() != QStringLiteral("timeline") && m_searchQuery.isEmpty()) {
        sortItems(m_sourceItems);
        rebuildVisibleItems();
    }
    emit sortChanged();
}

void MahoDirectoryModel::setSortDescending(bool descending)
{
    if (m_sortDescending == descending)
        return;
    m_sortDescending = descending;
    if (m_currentUrl.scheme() != QStringLiteral("timeline") && m_searchQuery.isEmpty()) {
        sortItems(m_sourceItems);
        rebuildVisibleItems();
    }
    emit sortChanged();
}

void MahoDirectoryModel::setSearchQuery(const QString &query)
{
    const QString normalized = query.trimmed();
    if (m_searchQuery == normalized)
        return;

    cancelSearchJob();
    m_searchDebounce.stop();
    m_searchQuery = normalized;
    m_searchSnapshotQuery.clear();
    m_keepSearchSnapshot = false;
    emit searchQueryChanged();

    if (m_searchQuery.isEmpty()) {
        m_searchItems.clear();
        setLoading(false);
        setErrorString({});
        setOperationMessage({});
        if (m_currentUrl.scheme() == QStringLiteral("timeline")) {
            setLoading(bool(m_recentJob));
            publishRecentItems();
        } else
            rebuildVisibleItems();
        return;
    }

    if (!m_currentUrl.isLocalFile()) {
        if (m_currentUrl.scheme() == QStringLiteral("timeline"))
            publishRecentItems();
        else
            rebuildVisibleItems();
        return;
    }

    updateVisibleItems({});

    setLoading(true);
    setErrorString({});
    setOperationMessage(QStringLiteral("Searching %1 and subfolders…").arg(displayPath()));
    m_searchDebounce.start();
}

QUrl MahoDirectoryModel::urlAt(int row) const
{
    return row >= 0 && row < m_items.size() ? m_items.at(row).url() : QUrl();
}

int MahoDirectoryModel::rowForUrl(const QUrl &url) const
{
    for (int row = 0; row < m_items.size(); ++row)
        if (m_items.at(row).url() == url)
            return row;
    return -1;
}

int MahoDirectoryModel::renameSelectionLength(int row) const
{
    const QString name = nameAt(row);
    if (isDirectoryAt(row))
        return name.size();
    // A leading dot alone is not an extension; a recognized compound suffix is.
    const QString suffix = QMimeDatabase().suffixForFileName(name);
    if (!suffix.isEmpty() && name.size() > suffix.size() + 1)
        return name.size() - suffix.size() - 1;
    const qsizetype dot = name.lastIndexOf(QLatin1Char('.'));
    return dot > 0 && dot < name.size()-1 ? dot : name.size();
}

QString MahoDirectoryModel::nameValidation(const QString &name, const QUrl &renameTarget) const
{
    if (name.trimmed().isEmpty())
        return QStringLiteral("Name cannot be empty.");
    if (name == "." || name == ".." || name.contains(QLatin1Char('/')) || name.contains(QChar::Null))
        return QStringLiteral("That name is not valid here.");
    if (name.toUtf8().size() > 255)
        return QStringLiteral("Name is too long (maximum 255 bytes).");
    if (renameTarget.isEmpty()) {
        QString error;
        validatedChildUrl(name, &error);
        return error;
    }
    const int row = rowForUrl(renameTarget);
    if (row < 0)
        return QStringLiteral("The selected item is no longer available.");
    if (!renameTarget.isLocalFile())
        return QStringLiteral("Rename is available for local files.");
    const QFileInfo original(renameTarget.toLocalFile());
    if (!original.exists() && !original.isSymLink())
        return QStringLiteral("The selected item is no longer available.");
    if (name != original.fileName()) {
        const QFileInfo target(original.dir().filePath(name));
        if (target.exists() || target.isSymLink())
            return QStringLiteral("An item named %1 already exists.").arg(name);
    }
    return {};
}

QString MahoDirectoryModel::nameAt(int row) const
{
    if (row < 0 || row >= m_items.size())
        return {};
    const auto &item=m_items.at(row);
    return item.url().isLocalFile() ? item.url().fileName() : item.text();
}

QString MahoDirectoryModel::iconNameAt(int row) const
{
    if (row < 0 || row >= m_items.size())
        return {};
    return curatedIcon(m_items.at(row));
}

bool MahoDirectoryModel::isDirectoryAt(int row) const
{
    return row >= 0 && row < m_items.size() && m_items.at(row).isDir();
}

void MahoDirectoryModel::createFolder(const QString &name)
{
    QString error;
    const QUrl destination = validatedChildUrl(name, &error);
    if (!destination.isValid()) {
        setOperationMessage(error);
        return;
    }

    watchJob(KIO::mkdir(destination), QStringLiteral("Folder created"), destination,
             KIO::FileUndoManager::Mkdir, {}, destination);
}

void MahoDirectoryModel::createFile(const QString &name)
{
    QString error;
    const QUrl destination = validatedChildUrl(name, &error);
    if (!destination.isValid()) {
        setOperationMessage(error);
        return;
    }

    auto *job = KIO::storedPut(QByteArray(), destination, -1, KIO::HideProgressInfo);
    watchJob(job, QStringLiteral("File created"), destination,
             KIO::FileUndoManager::Put, {}, destination);
}

QString MahoDirectoryModel::renameIdentity(int row) const
{
    if (row < 0 || row >= m_items.size()) return {};
    PermanentDeleteTarget target;
    if (!capturePermanentDeleteTarget(m_items.at(row), &target, nullptr)) return {};
    return QStringLiteral("%1:%2:%3").arg(target.device).arg(target.inode).arg(target.mode);
}

bool MahoDirectoryModel::renameIdentityMatches(const QUrl &url, const QString &identity) const
{
    return !identity.isEmpty() && renameIdentity(rowForUrl(url)) == identity;
}

void MahoDirectoryModel::renameUrl(const QUrl &url, const QString &name)
{
    const int row = rowForUrl(url);
    if (row < 0) {
        setOperationMessage(QStringLiteral("The selected item is no longer available."));
        return;
    }
    renameIndex(row, name);
}

void MahoDirectoryModel::renameIndex(int row, const QString &name)
{
    if (row < 0 || row >= m_items.size())
        return;

    const QString trimmed = name;
    if (trimmed.trimmed().isEmpty()) {
        setOperationMessage(QStringLiteral("Name cannot be empty."));
        return;
    }

    const KFileItem item = m_items.at(row);
    if (item.url().isLocalFile()) {
        const QFileInfo source(item.url().toLocalFile());
        if (!source.exists() && !source.isSymLink()) {
            setOperationMessage(QStringLiteral("%1 is no longer available. Reload this folder.").arg(item.text()));
            return;
        }
    }

    if (trimmed == QStringLiteral(".") || trimmed == QStringLiteral("..")
        || trimmed.contains(QLatin1Char('/')) || trimmed.contains(QChar::Null)
        || trimmed.toUtf8().size() > 255) {
        setOperationMessage(QStringLiteral("That name is not valid here."));
        return;
    }

    QUrl destination = item.url();
    QString path = destination.path();
    const qsizetype slash = path.lastIndexOf(QLatin1Char('/'));
    path = (slash >= 0 ? path.left(slash + 1) : QStringLiteral("/")) + trimmed;
    destination.setPath(path);

    if (destination == item.url())
        return;

    if (destination.isLocalFile()) {
        const QFileInfo target(destination.toLocalFile());
        if (target.exists() || target.isSymLink()) {
            setOperationMessage(QStringLiteral("An item named %1 already exists.").arg(trimmed));
            return;
        }
    }

    watchJob(KIO::moveAs(item.url(), destination, KIO::HideProgressInfo),
             QStringLiteral("Renamed to %1").arg(trimmed), destination,
             KIO::FileUndoManager::Rename, {item.url()}, destination);
}

QVariantMap MahoDirectoryModel::prepareBulkRename(const QVariantList &values, const QString &prefix)
{
    cancelBulkRename();
    QVariantList preview;
    auto fail=[](const QString &message) { return QVariantMap{{"error",message}}; };
    if (values.size()<2 || values.size()>500)
        return fail(QStringLiteral("Select 2–500 items."));
    if (prefix.trimmed().isEmpty() || prefix.contains('/') || prefix.contains('#')
        || prefix.contains(QChar::Null) || prefix=="." || prefix=="..")
        return fail(QStringLiteral("Enter a valid name prefix without / or #."));
    QSet<QUrl> targets;
    QString parent;
    QList<PermanentDeleteTarget> captured;
    for (int i=0;i<values.size();++i) {
        const QUrl url=values.at(i).toUrl();
        const int row=rowForUrl(url);
        if (row<0 || !url.isLocalFile() || targets.contains(url))
            return fail(QStringLiteral("A selected item is no longer available."));
        targets.insert(url);
        const QFileInfo info(url.toLocalFile());
        if (i==0) parent=info.absolutePath();
        if (info.absolutePath()!=parent)
            return fail(QStringLiteral("Bulk rename requires items from the same folder."));
        PermanentDeleteTarget target;
        QString error;
        if (!capturePermanentDeleteTarget(m_items.at(row),&target,&error)) return fail(error);
        captured.append(target);
        const QString name=info.fileName();
        const QString extension=name.mid(renameSelectionLength(row));
        // Restrict this first version to extensions with an unambiguous native
        // KIO batch-rename interpretation. Individual rename remains unrestricted.
        if (!info.isDir() && !extension.isEmpty()
            && QMimeDatabase().suffixForFileName(name)!=extension.mid(1))
            return fail(QStringLiteral("Use individual rename for an unrecognized extension: %1").arg(name));
        if (!info.isDir() && name.startsWith('.'))
            return fail(QStringLiteral("Use individual rename for hidden files."));
        const QString next=prefix+QStringLiteral("-%1").arg(i+1,3,10,QChar('0'))+extension;
        const QFileInfo dest(info.dir().filePath(next));
        if (next.toUtf8().size()>255 || dest.exists() || dest.isSymLink())
            return fail(QStringLiteral("Target already exists or is invalid: %1").arg(next));
        preview.append(QVariantMap{{"oldName",name},{"newName",next}});
    }
    m_bulkTargets=captured;
    m_bulkPrefix=prefix;
    m_bulkToken=QUuid::createUuid().toString(QUuid::WithoutBraces);
    return {{"token",m_bulkToken},{"preview",preview}};
}
void MahoDirectoryModel::cancelBulkRename()
{
    m_bulkToken.clear(); m_bulkPrefix.clear(); m_bulkTargets.clear(); m_bulkDestinations.clear();
}
QVariantMap MahoDirectoryModel::prepareReplaceRename(const QVariantList &values,const QString &find,const QString &replacement,bool regex)
{
    cancelBulkRename();auto fail=[](const QString &s){return QVariantMap{{"error",s}};};
    if(values.size()<2||values.size()>500||find.isEmpty())return fail("Select 2–500 items and enter a search pattern.");
    if(find.size()>256||replacement.size()>255)return fail("Pattern is too long.");
    QRegularExpression expression(find);if(regex&&!expression.isValid())return fail(expression.errorString());
    QList<PermanentDeleteTarget> captured;QList<QUrl> destinations;QSet<QUrl> unique;QVariantList preview;QString parent;
    for(const auto &value:values){
        const auto url=value.toUrl();const int row=rowForUrl(url);
        if(row<0||!url.isLocalFile())return fail("A selected item is unavailable.");
        const QFileInfo info(url.toLocalFile());if(parent.isEmpty())parent=info.absolutePath();
        if(parent!=info.absolutePath())return fail("Select items from the same folder.");
        QString stem=info.fileName().left(renameSelectionLength(row));const QString suffix=info.fileName().mid(stem.size());
        if(regex)stem.replace(expression,replacement);else stem.replace(find,replacement);
        const QString next=stem+suffix;if(next==info.fileName())continue;
        if(next.trimmed().isEmpty()||next=="."||next==".."||next.contains('/')||next.contains(QChar::Null)||next.toUtf8().size()>255)return fail("Invalid resulting name: "+next);
        const QFileInfo dest(info.dir().filePath(next));const auto target=QUrl::fromLocalFile(dest.absoluteFilePath());
        if(dest.exists()||dest.isSymLink()||unique.contains(target))return fail("Target already exists: "+next);
        PermanentDeleteTarget identity;if(!capturePermanentDeleteTarget(m_items.at(row),&identity,nullptr))return fail("Cannot verify original item.");
        captured.append(identity);destinations.append(target);unique.insert(target);preview.append(QVariantMap{{"oldName",info.fileName()},{"newName",next}});
    }
    if(captured.isEmpty())return fail("No names would change.");
    m_bulkTargets=captured;m_bulkDestinations=destinations;m_bulkToken=QUuid::createUuid().toString(QUuid::WithoutBraces);
    return {{"token",m_bulkToken},{"preview",preview}};
}
void MahoDirectoryModel::confirmBulkRename(const QString &token)
{
    if (token.isEmpty() || token!=m_bulkToken || m_operationBusy) return;
    const auto captured=m_bulkTargets;
    const QString prefix=m_bulkPrefix;
    const auto destinations=m_bulkDestinations;
    cancelBulkRename();
    if(!destinations.isEmpty()){
        for(int i=0;i<captured.size();++i){
            const QFileInfo dest(destinations.at(i).toLocalFile());
            if(!permanentDeleteTargetMatches(captured.at(i))||dest.exists()||dest.isSymLink()){setOperationMessage("A rename target changed. Reopen the preview.");return;}
        }
        auto renameSafe=[](const QUrl &from,const QUrl &to){return syscall(SYS_renameat2,AT_FDCWD,QFile::encodeName(from.toLocalFile()).constData(),AT_FDCWD,QFile::encodeName(to.toLocalFile()).constData(),1U)==0;};
        int done=0;for(;done<captured.size();++done)if(!permanentDeleteTargetMatches(captured.at(done))||!renameSafe(captured.at(done).url,destinations.at(done)))break;
        const bool complete=done==captured.size();bool rollback=true;
        if(!complete)for(int i=done-1;i>=0;--i){auto identity=captured.at(i);identity.url=destinations.at(i);if(!permanentDeleteTargetMatches(identity)||!renameSafe(destinations.at(i),captured.at(i).url))rollback=false;}
        m_ownedUndoSerials.clear();m_undoCreatedItems.clear();m_renameUndo.clear();m_redoRename.reset();
        reload();emit undoChanged();setOperationMessage(complete?QStringLiteral("Renamed %1 items").arg(done):rollback?"Rename failed; changes reverted.":"Rename partially completed; review folder.");return;
    }
    QVariantList values;
    for (const auto &target:captured) {
        if (!permanentDeleteTargetMatches(target)) {
            setOperationMessage(QStringLiteral("A bulk rename target changed. Reopen the preview."));
            return;
        }
        values.append(target.url);
    }
    const QVariantMap checked=prepareBulkRename(values,prefix);
    if (!checked.value("error").toString().isEmpty()) {
        setOperationMessage(checked.value("error").toString()); return;
    }
    cancelBulkRename();
    QList<QUrl> urls;
    for (const auto &target:captured) urls.append(target.url);
    auto *job=KIO::batchRename(urls,prefix+"-###",1,QChar('#'),KIO::HideProgressInfo);
    watchJob(job,QStringLiteral("Renamed %1 items").arg(urls.size()),{},
             KIO::FileUndoManager::BatchRename,urls,{});
}

void MahoDirectoryModel::trashIndex(int row)
{
    trashRows(QVariantList { row });
}

void MahoDirectoryModel::trashRows(const QVariantList &rows)
{
    const QVector<int> normalized = normalizedRows(rows);
    if (normalized.isEmpty())
        return;

    const QList<QUrl> urls = urlsForRows(normalized);
    if (urls.size() != normalized.size()) {
        setOperationMessage(QStringLiteral("Trash is currently available for local files only."));
        return;
    }
    for (const QUrl &url : urls) {
        if (!url.isLocalFile()) {
            setOperationMessage(QStringLiteral("Trash is currently available for local files only."));
            return;
        }
        const QFileInfo source(url.toLocalFile());
        if (!source.exists() && !source.isSymLink()) {
            setOperationMessage(QStringLiteral("A selected item is no longer available. Reload this folder."));
            return;
        }
    }

    const QString success = normalized.size() == 1
        ? QStringLiteral("Moved %1 to Trash").arg(m_items.at(normalized.first()).text())
        : QStringLiteral("Moved %1 items to Trash").arg(normalized.size());
    watchJob(KIO::trash(urls, KIO::HideProgressInfo), success,
             {}, KIO::FileUndoManager::Trash, urls, QUrl("trash:/"));
}

void MahoDirectoryModel::restoreRows(const QVariantList &rows)
{
    const auto normalized = normalizedRows(rows);
    const auto urls = urlsForRows(normalized);
    if (urls.isEmpty() || urls.size() != normalized.size())
        return;
    for (const auto &url : urls) {
        // Restrict restoration to top-level entries in KIO's trash namespace.
        if (url.scheme() != QStringLiteral("trash") || url.path().count(QLatin1Char('/')) != 1) {
            setOperationMessage(QStringLiteral("Select items in the Trash root to restore them."));
            return;
        }
    }
    watchJob(KIO::restoreFromTrash(urls, KIO::HideProgressInfo),
             QStringLiteral("Restored %1 item(s) from Trash").arg(urls.size()));
}

QVariantMap MahoDirectoryModel::preparePermanentDelete(const QVariantList &rows)
{
    m_pendingPermanentDeleteToken.clear();
    m_pendingPermanentDeleteTargets.clear();
    m_pendingPermanentDeleteCreatedMs = 0;

    const QVector<int> normalized = normalizedRows(rows);
    if (normalized.isEmpty())
        return {};

    QList<PermanentDeleteTarget> targets;
    QVariantList names;
    targets.reserve(normalized.size());
    names.reserve(normalized.size());

    for (const int row : normalized) {
        if (row < 0 || row >= m_items.size())
            return {};

        PermanentDeleteTarget target;
        QString error;
        if (!capturePermanentDeleteTarget(m_items.at(row), &target, &error)) {
            setOperationMessage(error);
            return {};
        }
        targets.append(target);
        names.append(target.name);
    }

    m_pendingPermanentDeleteToken = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_pendingPermanentDeleteTargets = targets;
    m_pendingPermanentDeleteCreatedMs = QDateTime::currentMSecsSinceEpoch();

    return {
        {QStringLiteral("token"), m_pendingPermanentDeleteToken},
        {QStringLiteral("count"), targets.size()},
        {QStringLiteral("names"), names},
    };
}

void MahoDirectoryModel::confirmPermanentDelete(const QString &token)
{
    if (token.isEmpty() || token != m_pendingPermanentDeleteToken
        || m_pendingPermanentDeleteTargets.isEmpty()) {
        setOperationMessage(QStringLiteral("That permanent-delete confirmation is no longer valid. Review the selection and try again."));
        return;
    }

    const QList<PermanentDeleteTarget> targets = m_pendingPermanentDeleteTargets;
    const qint64 preparedAt = m_pendingPermanentDeleteCreatedMs;
    m_pendingPermanentDeleteToken.clear();
    m_pendingPermanentDeleteTargets.clear();
    m_pendingPermanentDeleteCreatedMs = 0;

    if (preparedAt <= 0
        || QDateTime::currentMSecsSinceEpoch() - preparedAt > kPermanentDeleteTokenLifetimeMs) {
        setOperationMessage(QStringLiteral("That permanent-delete confirmation expired. Review the selection and try again."));
        return;
    }

    QList<QUrl> urls;
    urls.reserve(targets.size());
    for (const PermanentDeleteTarget &target : targets) {
        if (!permanentDeleteTargetMatches(target)) {
            setOperationMessage(QStringLiteral("A permanent-delete target changed or is no longer available. Review the selection and try again."));
            return;
        }
        urls.append(target.url);
    }

    const QString success = targets.size() == 1
        ? QStringLiteral("Permanently deleted %1").arg(targets.first().name)
        : QStringLiteral("Permanently deleted %1 items").arg(targets.size());
    watchJob(KIO::del(urls, KIO::HideProgressInfo), success);
}

void MahoDirectoryModel::cancelPermanentDelete(const QString &token)
{
    if (token.isEmpty() || token != m_pendingPermanentDeleteToken)
        return;
    m_pendingPermanentDeleteToken.clear();
    m_pendingPermanentDeleteTargets.clear();
    m_pendingPermanentDeleteCreatedMs = 0;
}

void MahoDirectoryModel::copyIndex(int row, bool cut)
{
    copyRows(QVariantList { row }, cut);
}

void MahoDirectoryModel::copyRows(const QVariantList &rows, bool cut)
{
    if (!QGuiApplication::clipboard())
        return;

    const QVector<int> normalized = normalizedRows(rows);
    const QList<QUrl> urls = urlsForRows(normalized);
    if (urls.isEmpty())
        return;

    auto *mime = new QMimeData;
    mime->setUrls(urls);
    mime->setData(QStringLiteral("application/x-kde-cutselection"), cut ? QByteArrayLiteral("1") : QByteArrayLiteral("0"));
    QByteArray gnome = cut ? QByteArrayLiteral("cut") : QByteArrayLiteral("copy");
    for (const QUrl &url : urls)
        gnome += '\n' + url.toEncoded();
    mime->setData(QString::fromLatin1(kGnomeClipboardFormat), gnome);
    QGuiApplication::clipboard()->setMimeData(mime);

    if (normalized.size() == 1) {
        setOperationMessage(cut
            ? QStringLiteral("Ready to move %1").arg(m_items.at(normalized.first()).text())
            : QStringLiteral("Copied %1").arg(m_items.at(normalized.first()).text()));
    } else {
        setOperationMessage(cut
            ? QStringLiteral("Ready to move %1 items").arg(normalized.size())
            : QStringLiteral("Copied %1 items").arg(normalized.size()));
    }
    emit canPasteChanged();
}

void MahoDirectoryModel::setSelectedRows(const QVariantList &rows)
{
    m_selectedRows = normalizedRows(rows);
}

void MahoDirectoryModel::copyPathIndex(int row)
{
    if (row < 0 || row >= m_items.size() || !QGuiApplication::clipboard())
        return;

    const QUrl url = m_items.at(row).url();
    const QString value = url.isLocalFile()
        ? QDir::toNativeSeparators(url.toLocalFile())
        : url.toDisplayString(QUrl::PreferLocalFile);
    QGuiApplication::clipboard()->setText(value);
    setOperationMessage(QStringLiteral("Path copied"));
}

void MahoDirectoryModel::duplicateIndex(int row)
{
    if (row < 0 || row >= m_items.size())
        return;

    const KFileItem item = m_items.at(row);
    if (!item.url().isLocalFile()) {
        setOperationMessage(QStringLiteral("Duplicate is available for local files and folders only."));
        return;
    }

    const QFileInfo sourceInfo(item.url().toLocalFile());
    if (!sourceInfo.exists() && !sourceInfo.isSymLink()) {
        setOperationMessage(QStringLiteral("A selected item is no longer available. Reload the source folder."));
        return;
    }

    const QFileInfo parentInfo(sourceInfo.absolutePath());
    if (!parentInfo.exists() || !parentInfo.isDir() || !parentInfo.isWritable()) {
        setOperationMessage(QStringLiteral("Duplicate is available beside items in a writable local folder."));
        return;
    }

    const QString original = sourceInfo.fileName();
    const int stemLength = renameSelectionLength(row);
    const QString base = original.left(stemLength);
    const QString suffix = original.mid(stemLength);

    QDir destinationDir(canonicalLocalPath(parentInfo));
    QString candidate;
    int copyNumber = 1;
    do {
        const QString tag = copyNumber == 1
            ? QStringLiteral(" copy")
            : QStringLiteral(" copy %1").arg(copyNumber);
        candidate = base + tag + suffix;
        if (candidate.toUtf8().size() > 255) {
            setOperationMessage(QStringLiteral("The duplicate name would be too long."));
            return;
        }
        ++copyNumber;
    } while (destinationDir.exists(candidate) || QFileInfo(destinationDir.filePath(candidate)).isSymLink());

    const QUrl destination = QUrl::fromLocalFile(destinationDir.filePath(candidate));
    watchJob(KIO::copyAs(item.url(), destination, KIO::HideProgressInfo),
             QStringLiteral("Duplicated %1").arg(item.text()));
}

void MahoDirectoryModel::duplicateRows(const QVariantList &rows)
{
    const QVector<int> normalized = normalizedRows(rows);
    if (normalized.isEmpty())
        return;
    if (normalized.size() == 1) {
        duplicateIndex(normalized.first());
        return;
    }

    const QList<QUrl> urls = urlsForRows(normalized);
    if (urls.size() != normalized.size()) {
        setOperationMessage(QStringLiteral("Duplicate is available for local files and folders only."));
        return;
    }

    QString commonParent;
    for (const QUrl &url : urls) {
        if (!url.isLocalFile()) {
            setOperationMessage(QStringLiteral("Duplicate is available for local files and folders only."));
            return;
        }
        const QFileInfo sourceInfo(url.toLocalFile());
        if (!sourceInfo.exists() && !sourceInfo.isSymLink()) {
            setOperationMessage(QStringLiteral("A selected item is no longer available. Reload the source folder."));
            return;
        }

        const QFileInfo parentInfo(sourceInfo.absolutePath());
        if (!parentInfo.exists() || !parentInfo.isDir() || !parentInfo.isWritable()) {
            setOperationMessage(QStringLiteral("Duplicate is available beside items in a writable local folder."));
            return;
        }
        const QString parent = canonicalLocalPath(parentInfo);
        if (commonParent.isEmpty())
            commonParent = parent;
        else if (parent != commonParent) {
            setOperationMessage(QStringLiteral("Duplicate the selected items separately when they come from different folders."));
            return;
        }
    }

    auto *job = KIO::copy(urls, QUrl::fromLocalFile(commonParent), KIO::HideProgressInfo);
    // Duplicate is intentionally collision-safe by definition: every selected
    // source already exists beside its destination. KIO chooses unique sibling
    // names; this never grants overwrite authority to ordinary copy/move.
    job->setAutoRename(true);
    watchJob(job, QStringLiteral("Duplicated %1 items").arg(normalized.size()));
}

void MahoDirectoryModel::openWithIndex(int row)
{
    if (row < 0 || row >= m_items.size())
        return;

    // KIO's native Open With dialog uses the desktop's XDG MIME association
    // authority. Maho Settings reads and changes that same authority through
    // xdg-mime; Files deliberately owns no second default-handler registry.
    auto *job = new KIO::ApplicationLauncherJob(this);
    job->setUrls({m_items.at(row).url()});
    job->setUiDelegate(KIO::createDefaultJobUiDelegate(
        KJobUiDelegate::AutoHandlingEnabled, nullptr));
    connect(job, &KJob::result, this, [this](KJob *completed) {
        if (completed->error() && completed->error() != KJob::KilledJobError)
            setOperationMessage(completed->errorString());
    });
    job->start();
}

QVariantMap MahoDirectoryModel::openWithDetails(int row) const
{
    QVariantMap result;
    if (row < 0 || row >= m_items.size())
        return result;

    const KFileItem &item = m_items.at(row);
    result.insert(QStringLiteral("name"), item.url().isLocalFile() ? item.url().fileName() : item.name());
    result.insert(QStringLiteral("url"), item.url());
    const QString contentType=gioContentType(item.url(),item.mimetype());
    result.insert(QStringLiteral("mimeType"), contentType);
    result.insert(QStringLiteral("mimeComment"), item.mimeComment());
    QVariantList applications;
    QSet<QString> seen;
    GAppInfo *preferred=gioDefault(item.url(),contentType);
    const QString preferredId=appId(preferred);
    GAppInfo *explicitDefault=g_app_info_get_default_for_type(contentType.toUtf8().constData(),!item.url().isLocalFile());
    const QString defaultId=appId(explicitDefault);
    if (explicitDefault) g_object_unref(explicitDefault);
    const auto append=[&](GAppInfo *app) {
        const QString id=appId(app);
        if (id.isEmpty() || seen.contains(id) || (!g_app_info_should_show(app) && id!=preferredId)
            || (!item.url().isLocalFile() && !g_app_info_supports_uris(app))) return;
        seen.insert(id);
        QVariantMap row;
        row["name"]=QString::fromUtf8(g_app_info_get_display_name(app));
        row["genericName"]=QString::fromUtf8(g_app_info_get_description(app));
        row["storageId"]=id;
        row["isDefault"]=id==defaultId;
        if (GIcon *icon=g_app_info_get_icon(app); icon && G_IS_THEMED_ICON(icon)) {
            const auto names=g_themed_icon_get_names(G_THEMED_ICON(icon));
            if (names && names[0]) row["iconName"]=QString::fromUtf8(names[0]);
        }
        applications.append(row);
    };
    if (preferred) { append(preferred); g_object_unref(preferred); }
    if (!contentType.isEmpty()) {
        GList *recommended=g_app_info_get_recommended_for_type(contentType.toUtf8().constData());
        for (GList *it=recommended;it;it=it->next) append(G_APP_INFO(it->data));
        g_list_free_full(recommended,g_object_unref);
        GList *fallback=g_app_info_get_all_for_type(contentType.toUtf8().constData());
        for (GList *it=fallback;it;it=it->next) append(G_APP_INFO(it->data));
        g_list_free_full(fallback,g_object_unref);
        // Preserve KDE service coverage for entries not advertised through GIO.
        for (const auto &service:KApplicationTrader::queryByMimeType(contentType)) {
            if (!service || service->noDisplay() || seen.contains(service->storageId())) continue;
            if (auto *entry=g_desktop_app_info_new(service->storageId().toUtf8().constData())) {
                append(G_APP_INFO(entry)); g_object_unref(entry);
            } else if (item.url().isLocalFile()) {
                QVariantMap row;
                row["name"]=service->name(); row["genericName"]=service->genericName();
                row["iconName"]=service->icon(); row["storageId"]=service->storageId();
                row["isDefault"]=false;
                seen.insert(service->storageId()); applications.append(row);
            }
        }
    }
    result.insert(QStringLiteral("applications"), applications);
    return result;
}

bool MahoDirectoryModel::setDefaultApplication(const QString &mimeType, const QString &storageId)
{
    GDesktopAppInfo *entry=g_desktop_app_info_new(storageId.toUtf8().constData());
    if (!entry || mimeType.isEmpty()) {
        if(entry) g_object_unref(entry);
        setOperationMessage(QStringLiteral("That application is no longer available."));
        return false;
    }
    GError *error=nullptr;
    const bool ok=g_app_info_set_as_default_for_type(G_APP_INFO(entry),mimeType.toUtf8().constData(),&error);
    if (!ok) setOperationMessage(error?QString::fromUtf8(error->message):QStringLiteral("Could not set the default application."));
    else setOperationMessage(QStringLiteral("%1 is now the default for %2").arg(QString::fromUtf8(g_app_info_get_name(G_APP_INFO(entry))),mimeType));
    if(error) g_error_free(error);
    g_object_unref(entry);
    return ok;
}

void MahoDirectoryModel::openWithApplicationUrl(const QUrl &url, const QString &storageId)
{
    if (!url.isValid() || url.isEmpty() || storageId.trimmed().isEmpty())
        return;

    if (url.isLocalFile()) {
        if (!QFileInfo::exists(url.toLocalFile())) {
            setOperationMessage(QStringLiteral("The selected file is no longer available."));
            return;
        }
        if (auto *entry=g_desktop_app_info_new(storageId.toUtf8().constData())) {
            QString error;
            const bool ok=gioLaunch(G_APP_INFO(entry),url,&error);
            if (ok) {
                const auto type=gioContentType(url,{});
                if (!type.isEmpty()) g_app_info_set_as_last_used_for_type(G_APP_INFO(entry),type.toUtf8().constData(),nullptr);
            } else setOperationMessage(error);
            g_object_unref(entry);
            return;
        }
    }
    const KService::Ptr service = KService::serviceByStorageId(storageId);
    if (!service) {
        setOperationMessage(QStringLiteral("That application is no longer available."));
        return;
    }

    auto *job = new KIO::ApplicationLauncherJob(service, this);
    job->setUrls({url});
    job->setUiDelegate(KIO::createDefaultJobUiDelegate(
        KJobUiDelegate::AutoHandlingEnabled, nullptr));
    connect(job, &KJob::result, this, [this, job, service]() {
        if (job->error() && job->error() != KJob::KilledJobError)
            setOperationMessage(job->errorString().isEmpty()
                ? QStringLiteral("Could not open with %1.").arg(service->name())
                : job->errorString());
    });
    job->start();
}

QString MahoDirectoryModel::propertiesTextForItem(const KFileItem &item, const QString &sizeText) const
{
    QStringList lines;
    lines << QStringLiteral("Name: %1").arg(item.text());
    const QString type = item.mimeComment().isEmpty() ? item.mimetype() : item.mimeComment();
    lines << QStringLiteral("Type: %1").arg(type);
    if (!item.mimetype().isEmpty())
        lines << QStringLiteral("MIME: %1").arg(item.mimetype());
    if (!sizeText.isEmpty())
        lines << QStringLiteral("Size: %1").arg(sizeText);

    const auto addTime = [&lines](const QString &label, const QDateTime &time) {
        if (time.isValid())
            lines << QStringLiteral("%1: %2").arg(label, QLocale().toString(time, QLocale::LongFormat));
    };
    addTime(QStringLiteral("Modified"), item.time(KFileItem::ModificationTime));
    addTime(QStringLiteral("Created"), item.time(KFileItem::CreationTime));
    addTime(QStringLiteral("Accessed"), item.time(KFileItem::AccessTime));

    lines << QStringLiteral("Location: %1").arg(
        item.url().isLocalFile()
            ? QDir::toNativeSeparators(item.url().toLocalFile())
            : item.url().toDisplayString(QUrl::PreferLocalFile));
    return lines.join(QLatin1Char('\n'));
}

QString MahoDirectoryModel::propertiesText(int row) const
{
    if (row < 0 || row >= m_items.size())
        return {};

    const KFileItem item = m_items.at(row);
    const QString sizeText = item.isDir()
        ? QStringLiteral("Calculating…")
        : KIO::convertSize(item.size());
    return propertiesTextForItem(item, sizeText);
}

void MahoDirectoryModel::requestProperties(int row)
{
    cancelProperties();

    if (row < 0 || row >= m_items.size())
        return;

    const KFileItem item = m_items.at(row);
    emit propertiesReady(propertiesText(row), item.iconName());
    if (!item.isDir())
        return;

    KIO::DirectorySizeJob *job = KIO::directorySize(item.url());
    job->setUiDelegate(nullptr);
    m_propertiesJob = job;
    connect(job, &KJob::result, this, [this, job, item](KJob *completed) {
        if (m_propertiesJob != job)
            return;
        m_propertiesJob.clear();

        QString details;
        if (completed->error()) {
            details = propertiesTextForItem(item, QStringLiteral("Unavailable"));
            details += QStringLiteral("\nSize error: %1").arg(completed->errorString());
        } else {
            details = propertiesTextForItem(item, KIO::convertSize(job->totalSize()));
            details += QStringLiteral("\nContents: %1 file%2, %3 folder%4")
                .arg(job->totalFiles())
                .arg(job->totalFiles() == 1 ? QString() : QStringLiteral("s"))
                .arg(job->totalSubdirs())
                .arg(job->totalSubdirs() == 1 ? QString() : QStringLiteral("s"));
        }
        emit propertiesReady(details, item.iconName());
    });
}

void MahoDirectoryModel::requestSelectionProperties(const QVariantList &rows)
{
    cancelProperties();const auto normalized=normalizedRows(rows);
    if(normalized.size()==1){requestProperties(normalized.first());return;}
    if(normalized.isEmpty())return;
    KFileItemList items;for(int row:normalized)items.append(m_items.at(row));
    const QString title=QStringLiteral("%1 selected items").arg(items.size());
    emit propertiesReady(title+"\nCalculating…","folder");
    auto *job=KIO::directorySize(items);job->setUiDelegate(nullptr);m_propertiesJob=job;
    connect(job,&KJob::result,this,[this,job,title](KJob *done){
        if(m_propertiesJob!=job)return;m_propertiesJob.clear();
        emit propertiesReady(done->error()?title+"\n"+done->errorString():title+QStringLiteral("\nSize: %1\nFiles: %2\nFolders: %3").arg(KIO::convertSize(job->totalSize())).arg(job->totalFiles()).arg(job->totalSubdirs()),"folder");
    });
}
void MahoDirectoryModel::cancelProperties()
{
    if (!m_propertiesJob)
        return;

    KIO::DirectorySizeJob *job = m_propertiesJob.data();
    m_propertiesJob.clear();
    disconnect(job, nullptr, this, nullptr);
    job->kill(KJob::Quietly);
}

bool MahoDirectoryModel::canDropUrlsTo(const QVariantList &values, const QUrl &destination) const
{
    const QList<QUrl> urls = dropUrlsFromValues(values);
    return !m_operationBusy && validateDrop(urls, destination, nullptr);
}

int MahoDirectoryModel::preferredDropAction(
    const QVariantList &values,
    const QUrl &destination,
    int supportedActions,
    bool internalDrag) const
{
    const QList<QUrl> urls = dropUrlsFromValues(values);
    if (m_operationBusy || !validateDrop(urls, destination, nullptr))
        return Qt::IgnoreAction;

    return resolvedDropAction(
        urls,
        destination,
        static_cast<Qt::DropActions>(supportedActions),
        internalDrag,
        QGuiApplication::keyboardModifiers());
}

bool MahoDirectoryModel::dropUrls(const QVariantList &values, const QUrl &destination, int action)
{
    if (m_operationBusy) {
        setOperationMessage(QStringLiteral("Finish or cancel the current operation first."));
        return false;
    }
    const QList<QUrl> urls = dropUrlsFromValues(values);
    QString error;
    if (!validateDrop(urls, destination, &error)) {
        setOperationMessage(error);
        return false;
    }

    const auto dropAction = static_cast<Qt::DropAction>(action);
    if (dropAction != Qt::CopyAction && dropAction != Qt::MoveAction) {
        setOperationMessage(QStringLiteral("This drop action is not supported."));
        return false;
    }

    KIO::CopyJob *job = dropAction == Qt::MoveAction
        ? KIO::move(urls, destination, KIO::HideProgressInfo)
        : KIO::copy(urls, destination, KIO::HideProgressInfo);
    job->setUiDelegate(KIO::createDefaultJobUiDelegate(
        KJobUiDelegate::AutoHandlingEnabled, nullptr));
    watchJob(job, dropAction == Qt::MoveAction
        ? QStringLiteral("Moved here")
        : QStringLiteral("Copied here"));
    return m_activeOperation == job;
}

void MahoDirectoryModel::paste()
{
    pasteInto(m_currentUrl);
}

bool MahoDirectoryModel::canPasteInto(const QUrl &destination) const
{
    if (m_operationBusy || !destination.isLocalFile()) return false;
    const QFileInfo dir(destination.toLocalFile());
    if (!dir.isDir() || !dir.isWritable()) return false;
    const auto *clipboard=QGuiApplication::clipboard();
    const auto payload=fileClipboard(clipboard?clipboard->mimeData():nullptr);
    return !payload.urls.isEmpty() && validateDrop(payload.urls,destination,nullptr,payload.cut);
}

void MahoDirectoryModel::pasteInto(const QUrl &destination)
{
    if (m_operationBusy) { setOperationMessage(QStringLiteral("Finish or cancel the current operation first.")); return; }
    const QClipboard *clipboard = QGuiApplication::clipboard();
    const QMimeData *mime = clipboard ? clipboard->mimeData() : nullptr;
    const FileClipboard payload = fileClipboard(mime);
    if (payload.urls.isEmpty()) {
        setOperationMessage(QStringLiteral("Nothing to paste."));
        return;
    }

    if (!destination.isLocalFile()) {
        setOperationMessage(QStringLiteral("Paste is available from a writable local folder."));
        return;
    }

    const QList<QUrl> urls = payload.urls;
    const bool cut = payload.cut;

    QString dropError;
    if (!validateDrop(urls, destination, &dropError, cut)) {
        setOperationMessage(dropError);
        return;
    }

    KIO::CopyJob *job = cut
        ? KIO::move(urls, destination, KIO::HideProgressInfo)
        : KIO::copy(urls, destination, KIO::HideProgressInfo);
    job->setUiDelegate(KIO::createDefaultJobUiDelegate(
        KJobUiDelegate::AutoHandlingEnabled, nullptr));

    if (cut) {
        const quint64 generation = m_clipboardGeneration;
        auto moved = std::make_shared<QSet<QUrl>>();
        connect(job, &KIO::CopyJob::copyingDone, this, [moved](KIO::Job *, const QUrl &from, const QUrl &, const QDateTime &, bool, bool) { moved->insert(from); });
        connect(job, &KIO::CopyJob::copyingLinkDone, this, [moved](KIO::Job *, const QUrl &from, const QString &, const QUrl &) { moved->insert(from); });
        connect(job, &KJob::result, this, [this, generation, urls, moved](KJob *completed) {
            // Never erase a newer clipboard selection made during a move.
            if (generation != m_clipboardGeneration || !QGuiApplication::clipboard()) return;
            // A successful KIO result can include skipped items. Retain the
            // untouched sources in the clipboard, including after cancellation.
            QList<QUrl> remaining;
            for (const auto &url : urls) {
                if ((completed->error() && !moved->contains(url)) || !url.isLocalFile() || QFileInfo::exists(url.toLocalFile()) || QFileInfo(url.toLocalFile()).isSymLink())
                    remaining.append(url);
            }
            if (remaining == urls) return;
            if (remaining.isEmpty()) { QGuiApplication::clipboard()->clear(); return; }
            auto *data = new QMimeData;
            data->setUrls(remaining);
            data->setData(QStringLiteral("application/x-kde-cutselection"), "1");
            QByteArray gnome("cut");
            for (const auto &url : remaining) gnome += '\n' + url.toEncoded();
            data->setData(QString::fromLatin1(kGnomeClipboardFormat), gnome);
            QGuiApplication::clipboard()->setMimeData(data);
        });
    }
    watchJob(job, cut ? QStringLiteral("Moved here") : QStringLiteral("Pasted here"));
}

void MahoDirectoryModel::cancelOperation()
{
    if (!m_activeOperation)
        return;
    KJob *job=m_activeOperation.data();
    if (!job->kill(KJob::EmitResult))
        setOperationMessage(QStringLiteral("This operation cannot be cancelled at this stage."));
}

bool MahoDirectoryModel::eventFilter(QObject *watched, QEvent *event)
{
    auto *window = qobject_cast<QQuickWindow *>(watched);
    if (!window)
        return QAbstractListModel::eventFilter(watched, event);

    switch (event->type()) {
    case QEvent::MouseButtonPress: {
        auto *mouse = static_cast<QMouseEvent *>(event);
        m_dragCandidateUrl = QUrl();
        if (mouse->button() != Qt::LeftButton || !window->property("fileDragAllowed").toBool())
            break;
        m_dragCandidateUrl = urlAt(fileRowAt(window, mouse->position()));
        m_dragStartPosition = mouse->position();
        break;
    }
    case QEvent::MouseMove: {
        auto *mouse = static_cast<QMouseEvent *>(event);
        if (m_dragCandidateUrl.isEmpty() || !(mouse->buttons() & Qt::LeftButton))
            break;

        const int threshold = QGuiApplication::styleHints()->startDragDistance();
        const QPointF delta = mouse->position() - m_dragStartPosition;
        if (std::abs(delta.x()) + std::abs(delta.y()) < threshold)
            break;

        const int row = rowForUrl(m_dragCandidateUrl);
        m_dragCandidateUrl = QUrl();
        if (row >= 0) {
            startDragForRow(row);
            return true;
        }
        break;
    }
    case QEvent::MouseButtonRelease:
    case QEvent::Leave:
        m_dragCandidateUrl = QUrl();
        break;
    default:
        break;
    }

    return QAbstractListModel::eventFilter(watched, event);
}

void MahoDirectoryModel::navigate(const QUrl &url, bool recordHistory)
{
    if (!url.isValid() || url.isEmpty()) {
        setErrorString(QStringLiteral("That location is not available."));
        return;
    }

    if ((url != m_currentUrl || recordHistory) && !m_searchQuery.isEmpty()) {
        m_searchDebounce.stop();
        cancelSearchJob();
        m_searchQuery.clear();
        m_searchItems.clear();
        setOperationMessage({});
        emit searchQueryChanged();
    }

    if (url.scheme() == QStringLiteral("timeline")) {
        navigateTimeline(url, recordHistory);
        return;
    }

    cancelRecentJob();
    cancelSearchJob();
    m_directoryPublishTimer.stop();
    const bool changed = url != m_currentUrl;
    const bool wasSearch = !m_searchSnapshotQuery.isEmpty();
    m_searchSnapshotQuery.clear();
    m_keepSearchSnapshot = false;
    recordNavigation(url, recordHistory);
    setCurrentUrl(url);
    if (changed || wasSearch) {
        m_sourceItems.clear();
        updateVisibleItems({});
    }
    setLoading(true);
    setErrorString({});
    m_keepDirectorySnapshot=!changed && !wasSearch && !m_items.isEmpty() && m_searchQuery.isEmpty();
    m_lister.openUrl(url, KCoreDirLister::Reload);
}

void MahoDirectoryModel::navigateTimeline(const QUrl &url, bool recordHistory)
{
    const QString recentTail = url.path().section(
        QLatin1Char('/'), -1, -1, QString::SectionSkipEmpty);
    const bool rollingRecent = recentTail == QStringLiteral("recent");
    const QDate targetDate = timelineDate(url);
    if (!rollingRecent && !targetDate.isValid()) {
        setErrorString(QStringLiteral("This recent-files view is not valid."));
        return;
    }

    cancelSearchJob();
    cancelRecentJob();
    m_directoryPublishTimer.stop();
    m_lister.stop();
    recordNavigation(url, recordHistory);
    setCurrentUrl(url);
    setErrorString({});
    setLoading(true);

    beginResetModel();
    m_sourceItems.clear();
    m_items.clear();
    endResetModel();

    m_recentTargetDate = targetDate;
    m_recentRolling = rollingRecent;
    const auto listFlags = m_showHidden
        ? KIO::ListJob::ListFlag::IncludeHidden
        : KIO::ListJob::ListFlag::ExcludeHidden;

    KIO::ListJob *job = KIO::listRecursive(
        QUrl::fromLocalFile(QDir::homePath()),
        KIO::HideProgressInfo,
        listFlags);
    job->setUiDelegate(nullptr);
    m_recentJob = job;

    connect(job, &KIO::ListJob::entries, this,
            [this, job](KIO::Job *sourceJob, const KIO::UDSEntryList &entries) {
        if (m_recentJob != job)
            return;

        auto *listJob = static_cast<KIO::ListJob *>(sourceJob);
        bool changed = false;
        for (const KIO::UDSEntry &entry : entries) {
            KFileItem item(entry, listJob->url(), false, true);
            if (item.isNull() || item.text() == QStringLiteral(".") || item.text() == QStringLiteral(".."))
                continue;
            if (item.isDir())
                continue;

            const QDate modified = item.time(KFileItem::ModificationTime).date();
            if (m_recentRolling) {
                const QDate oldest = QDate::currentDate().addDays(-6);
                if (!modified.isValid() || modified < oldest || modified > QDate::currentDate())
                    continue;
            } else if (modified != m_recentTargetDate) {
                continue;
            }

            // Maintain a bounded top-500 heap, not the first 500 visited.
            if (m_sourceItems.size() < 500) {
                m_sourceItems.append(item);
                std::push_heap(m_sourceItems.begin(), m_sourceItems.end(), recentBefore);
                changed = true;
            } else if (recentBefore(item, m_sourceItems.front())) {
                std::pop_heap(m_sourceItems.begin(), m_sourceItems.end(), recentBefore);
                m_sourceItems.back() = item;
                std::push_heap(m_sourceItems.begin(), m_sourceItems.end(), recentBefore);
                changed = true;
            }
        }

        if (changed && !m_recentPublishTimer.isActive())
            m_recentPublishTimer.start();
    });

    connect(job, &KJob::result, this, [this, job](KJob *completed) {
        if (m_recentJob != job)
            return;

        m_recentJob.clear();
        if (completed->error())
            setErrorString(completed->errorString());
        m_recentPublishTimer.stop();
        sortRecentItems(m_sourceItems);
        publishRecentItems();
        setLoading(false);
    });
}

void MahoDirectoryModel::recordNavigation(const QUrl &url, bool recordHistory)
{
    if (!recordHistory || (m_historyIndex >= 0 && m_history.at(m_historyIndex) == url))
        return;

    if (m_historyIndex + 1 < m_history.size())
        m_history.resize(m_historyIndex + 1);

    if (m_history.isEmpty() || m_history.constLast() != url)
        m_history.append(url);

    if (m_history.size()>256) m_history.remove(0,m_history.size()-256);
    m_historyIndex = m_history.size() - 1;
    emit historyChanged();

    if (!m_searchQuery.isEmpty()) {
        m_searchDebounce.stop();
        cancelSearchJob();
        m_searchQuery.clear();
        m_searchItems.clear();
        setOperationMessage({});
        emit searchQueryChanged();
    }
}

void MahoDirectoryModel::publishRecentItems()
{
    if (m_currentUrl.scheme() != QStringLiteral("timeline"))
        return;
    QVector<KFileItem> wanted;
    QSet<QUrl> seen;
    for (const auto &item : std::as_const(m_sourceItems)) {
        if (seen.contains(item.url()))
            continue;
        if (!m_searchQuery.isEmpty() && !item.text().contains(m_searchQuery, Qt::CaseInsensitive)
            && !item.mimeComment().contains(m_searchQuery, Qt::CaseInsensitive))
            continue;
        seen.insert(item.url());
        wanted.append(item);
    }
    sortRecentItems(wanted);
    updateVisibleItems(std::move(wanted), bool(m_recentJob));
}

void MahoDirectoryModel::updateVisibleItems(QVector<KFileItem> wanted, bool stableDuringDiscovery)
{
    QHash<QUrl, int> wantedIndex;
    QVector<KFileItem> unique;
    unique.reserve(wanted.size());
    for (const auto &item : std::as_const(wanted)) {
        if (wantedIndex.contains(item.url())) continue;
        wantedIndex.insert(item.url(), unique.size());
        unique.append(item);
    }
    wanted = std::move(unique);
    if (stableDuringDiscovery) {
        QVector<KFileItem> stable;
        stable.reserve(wanted.size());
        QSet<QUrl> retained;
        for (const auto &item : std::as_const(m_items)) {
            const auto it = wantedIndex.constFind(item.url());
            if (it != wantedIndex.cend()) {
                stable.append(wanted.at(*it));
                retained.insert(item.url());
            }
        }
        for (const auto &item : std::as_const(wanted))
            if (!retained.contains(item.url())) stable.append(item);
        wanted = std::move(stable);
    }
    wantedIndex.clear();
    for (int i=0; i<wanted.size(); ++i) wantedIndex.insert(wanted.at(i).url(), i);
    bool sameOrder = wanted.size() == m_items.size();
    if (sameOrder)
        for (int i=0; i<wanted.size(); ++i)
            if (wanted.at(i).url() != m_items.at(i).url()) { sameOrder = false; break; }

    if (!sameOrder) {
        emit visibleRowsAboutToChange();
        for (int last=m_items.size()-1; last>=0;) {
            if (wantedIndex.contains(m_items.at(last).url())) { --last; continue; }
            int first=last;
            while (first>0 && !wantedIndex.contains(m_items.at(first-1).url())) --first;
            beginRemoveRows({}, first, last);
            m_items.remove(first,last-first+1);
            endRemoveRows();
            last=first-1;
        }
        QSet<QUrl> existing;
        for (const auto &item : std::as_const(m_items)) existing.insert(item.url());
        QVector<KFileItem> additions;
        for (const auto &item : std::as_const(wanted))
            if (!existing.contains(item.url())) additions.append(item);
        if (!additions.isEmpty()) {
            const int start=m_items.size();
            beginInsertRows({}, start, start+additions.size()-1);
            m_items.append(additions);
            endInsertRows();
        }
        bool reorder = false;
        for (int i=0;i<wanted.size();++i)
            if (m_items.at(i).url()!=wanted.at(i).url()) { reorder=true; break; }
        if (reorder) {
            emit layoutAboutToBeChanged({}, QAbstractItemModel::VerticalSortHint);
            const auto oldIndexes=persistentIndexList();
            QModelIndexList newIndexes;
            for (const auto &old : oldIndexes)
                newIndexes.append(index(wantedIndex.value(m_items.at(old.row()).url()),0));
            // Retain old metadata until dataChanged below.
            QVector<KFileItem> ordered(wanted.size());
            for (const auto &item : std::as_const(m_items))
                ordered[wantedIndex.value(item.url())]=item;
            m_items=std::move(ordered);
            changePersistentIndexList(oldIndexes,newIndexes);
            emit layoutChanged({}, QAbstractItemModel::VerticalSortHint);
        }
        emit visibleRowsChanged();
    }
    int firstChanged=-1;
    for (int i=0;i<wanted.size();++i) {
        const bool changed=!m_items.at(i).cmp(wanted.at(i));
        if (changed) {
            const QUrl changedUrl=wanted.at(i).url();
            const bool hadPreview=m_thumbnailRequested.contains(changedUrl);
            m_thumbnailRequested.remove(changedUrl);
            m_thumbnailRequestTime.remove(changedUrl);
            m_thumbnails.remove(changedUrl);
            m_items[i]=wanted.at(i);
            if (hadPreview) QTimer::singleShot(0,this,[this,changedUrl]{requestThumbnail(changedUrl);});
            if (firstChanged<0) firstChanged=i;
        } else if (firstChanged>=0) {
            emit dataChanged(index(firstChanged,0),index(i-1,0));
            firstChanged=-1;
        }
    }
    if (firstChanged>=0) emit dataChanged(index(firstChanged,0),index(wanted.size()-1,0));
}

QUrl MahoDirectoryModel::cachedThumbnail(const KFileItem &item) const
{
    if (!item.url().isLocalFile()) return {};
    const QByteArray encoded=item.url().toEncoded();
    const QString hash=QString::fromLatin1(QCryptographicHash::hash(encoded,QCryptographicHash::Md5).toHex());
    const QString root=QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)+"/thumbnails/";
    for (const auto &flavor:{QStringLiteral("large"),QStringLiteral("normal"),QStringLiteral("x-large")}) {
        const QString path=root+flavor+"/"+hash+".png";
        const QFileInfo info(path);
        if (!info.isFile() || info.isSymLink() || info.size()>16*1024*1024) continue;
        QImageReader reader(path,"png");
        const QSize size=reader.size();
        if (!size.isValid() || size.width()>2048 || size.height()>2048) continue;
        // Qt's PNG header text API truncates keys containing a colon; decoded
        // QImage metadata preserves the freedesktop Thumb:: fields.
        const QImage image=reader.read();
        if (image.isNull() || image.text("Thumb::URI")!=QString::fromUtf8(encoded)) continue;
        bool ok=false;
        const auto mtime=image.text("Thumb::MTime").toLongLong(&ok);
        if (!ok || mtime!=item.time(KFileItem::ModificationTime).toSecsSinceEpoch()) continue;
        const QString sizeText=image.text("Thumb::Size");
        if (!sizeText.isEmpty()) {
            const auto bytes=sizeText.toULongLong(&ok);
            if (!ok || bytes!=item.size()) continue;
        }
        return QUrl::fromLocalFile(path);
    }
    return {};
}

void MahoDirectoryModel::requestThumbnail(const QUrl &url)
{
    const int row=rowForUrl(url);
    if (row<0 || !url.isLocalFile()) return;
    const auto &item=m_items.at(row);
    if (item.isDir()) return;
    const auto type=item.mimetype();
    if (!type.startsWith("image/") && !type.startsWith("video/") && type!="application/pdf") return;
    const qint64 mtime=item.time(KFileItem::ModificationTime).toSecsSinceEpoch();
    const qint64 now=QDateTime::currentMSecsSinceEpoch();
    if (m_thumbnailRequested.value(url,-1)==mtime
        && (m_thumbnails.contains(url) || now-m_thumbnailRequestTime.value(url,0)<30000)) return;
    if (m_thumbnailRequested.size()>=4096) {
        m_thumbnailRequested.clear(); m_thumbnailRequestTime.clear();
    }
    if (const QUrl cached=cachedThumbnail(item); !cached.isEmpty()) {
        m_thumbnailRequested[url]=mtime;
        m_thumbnailRequestTime[url]=now;
        if (m_thumbnails.size()>=4096) m_thumbnails.clear();
        m_thumbnails[url]={mtime,cached};
        emit dataChanged(index(row,0),index(row,0),{PreviewUrlRole});
        return;
    }
    // Desktop service is optional. It owns decoding, resource limits and cache
    // publication; Maho never invokes arbitrary thumbnailer command lines.
    if (m_thumbnailQueue.size()>=64 || item.size()>256*1024*1024) return;
    m_thumbnailRequested[url]=mtime;
    m_thumbnailRequestTime[url]=now;
    m_thumbnailQueue[url]=type;
    if (!m_thumbnailTimer.isActive()) m_thumbnailTimer.start();
}

void MahoDirectoryModel::flushThumbnailQueue()
{
    QStringList uris,types;
    for (auto it=m_thumbnailQueue.cbegin();it!=m_thumbnailQueue.cend();++it) {
        if (rowForUrl(it.key())<0) {
            m_thumbnailRequested.remove(it.key()); m_thumbnailRequestTime.remove(it.key()); continue;
        }
        uris.append(QString::fromUtf8(it.key().toEncoded())); types.append(it.value());
    }
    m_thumbnailQueue.clear();
    if (uris.isEmpty()) return;
    auto message=QDBusMessage::createMethodCall("org.freedesktop.thumbnails.Thumbnailer1",
        "/org/freedesktop/thumbnails/Thumbnailer1","org.freedesktop.thumbnails.Thumbnailer1","Queue");
    message << uris << types << QStringLiteral("large") << QStringLiteral("foreground") << uint(0);
    QDBusConnection::sessionBus().asyncCall(message,3000);
}

void MahoDirectoryModel::onThumbnailReady(uint, const QStringList &uris)
{
    for (const auto &uri:uris) {
        const QUrl url=QUrl::fromEncoded(uri.toUtf8());
        const int row=rowForUrl(url);
        if (row<0 || !m_thumbnailRequested.contains(url)) continue;
        const auto &item=m_items.at(row);
        const auto cached=cachedThumbnail(item);
        if (cached.isEmpty()) continue;
        if (m_thumbnails.size()>=4096) m_thumbnails.clear();
        m_thumbnails[url]={item.time(KFileItem::ModificationTime).toSecsSinceEpoch(),cached};
        emit dataChanged(index(row,0),index(row,0),{PreviewUrlRole});
    }
}

void MahoDirectoryModel::publishSearchItems()
{
    if (m_searchQuery.isEmpty() || m_currentUrl != m_searchRootUrl || (m_keepSearchSnapshot && m_searchJob)) return;
    auto wanted=m_searchItems;
    sortSearchItems(wanted,m_searchQuery);
    updateVisibleItems(std::move(wanted),bool(m_searchJob));
}

void MahoDirectoryModel::cancelRecentJob()
{
    m_recentPublishTimer.stop();
    if (!m_recentJob)
        return;

    KIO::ListJob *job = m_recentJob.data();
    m_recentJob.clear();
    job->kill();
}

void MahoDirectoryModel::cancelSearchJob()
{
    m_searchPublishTimer.stop();
    if (!m_searchJob)
        return;

    KIO::ListJob *job = m_searchJob.data();
    m_searchJob.clear();
    job->kill();
}

void MahoDirectoryModel::startSearchJob()
{
    cancelSearchJob();

    if (m_searchQuery.isEmpty() || !m_currentUrl.isLocalFile()) {
        rebuildVisibleItems();
        return;
    }

    m_keepSearchSnapshot = m_searchRootUrl == m_currentUrl && m_searchSnapshotQuery == m_searchQuery && !m_items.isEmpty();
    m_searchRootUrl = m_currentUrl;
    m_searchSnapshotQuery = m_searchQuery;
    m_searchItems.clear();
    m_searchMatchCount=0;
    if (!m_keepSearchSnapshot) updateVisibleItems({});

    setLoading(true);
    setErrorString({});
    setOperationMessage(QStringLiteral("Searching %1 and subfolders…").arg(displayPath()));

    const QString query = m_searchQuery;
    const QUrl rootUrl = m_searchRootUrl;
    const auto listFlags = m_showHidden
        ? KIO::ListJob::ListFlag::IncludeHidden
        : KIO::ListJob::ListFlag::ExcludeHidden;

    KIO::ListJob *job = KIO::listRecursive(rootUrl, KIO::HideProgressInfo, listFlags);
    job->setUiDelegate(nullptr);
    m_searchJob = job;

    connect(job, &KIO::ListJob::entries, this,
            [this, job, query](KIO::Job *sourceJob, const KIO::UDSEntryList &entries) {
        if (m_searchJob != job || m_searchQuery != query)
            return;

        auto *listJob = static_cast<KIO::ListJob *>(sourceJob);
        bool changed = false;

        for (const KIO::UDSEntry &entry : entries) {
            KFileItem item(entry, listJob->url(), false, true);
            if (item.isNull() || item.text() == QStringLiteral(".") || item.text() == QStringLiteral(".."))
                continue;
            if (searchRank(item, query) < 0)
                continue;

            ++m_searchMatchCount;
            const auto before = [this,&query](const KFileItem &a,const KFileItem &b) {
                return searchBefore(a,b,query);
            };
            if (m_searchItems.size()<kMaximumSearchResults) {
                m_searchItems.append(item);
                std::push_heap(m_searchItems.begin(),m_searchItems.end(),before);
                changed=true;
            } else if (before(item,m_searchItems.front())) {
                std::pop_heap(m_searchItems.begin(),m_searchItems.end(),before);
                m_searchItems.back()=item;
                std::push_heap(m_searchItems.begin(),m_searchItems.end(),before);
                changed=true;
            }
        }
        if (changed && !m_searchPublishTimer.isActive()) m_searchPublishTimer.start();
    });

    connect(job, &KJob::result, this, [this, job, query, rootUrl](KJob *completed) {
        if (m_searchJob != job || m_searchQuery != query || m_searchRootUrl != rootUrl)
            return;

        m_searchJob.clear();
        m_keepSearchSnapshot = false;

        if (completed->error())
            setErrorString(completed->errorString());

        m_searchPublishTimer.stop();
        publishSearchItems();
        setLoading(false);

        const QString scope = rootUrl.toLocalFile() == QDir::homePath()
            ? QStringLiteral("Home")
            : QDir::toNativeSeparators(rootUrl.toLocalFile());
        const QString suffix = m_searchMatchCount > quint64(kMaximumSearchResults)
            ? QStringLiteral(" (best %1 of %2)").arg(kMaximumSearchResults).arg(m_searchMatchCount)
            : QString();
        setOperationMessage(QStringLiteral("%1 result%2 in %3 + subfolders%4")
            .arg(m_searchItems.size())
            .arg(m_searchItems.size() == 1 ? QString() : QStringLiteral("s"))
            .arg(scope, suffix));
    });
}

QDate MahoDirectoryModel::timelineDate(const QUrl &url) const
{
    if (url.scheme() != QStringLiteral("timeline"))
        return {};

    QString tail = url.path().section(QLatin1Char('/'), -1, -1, QString::SectionSkipEmpty);
    if (tail == QStringLiteral("today"))
        return QDate::currentDate();
    if (tail == QStringLiteral("yesterday"))
        return QDate::currentDate().addDays(-1);

    return QDate::fromString(tail, Qt::ISODate);
}

void MahoDirectoryModel::setCurrentUrl(const QUrl &url)
{
    if (m_currentUrl == url)
        return;
    m_currentUrl = url;
    m_pendingSelectionUrl = QUrl();
    emit currentUrlChanged();
    emit tabsChanged();
    emit canPasteChanged();
}

void MahoDirectoryModel::setLoading(bool loading)
{
    if (m_loading == loading)
        return;
    m_loading = loading;
    emit loadingChanged();
}

void MahoDirectoryModel::setErrorString(const QString &error)
{
    if (m_errorString == error)
        return;
    m_errorString = error;
    emit errorStringChanged();
}

void MahoDirectoryModel::setOperationBusy(bool busy)
{
    if (m_operationBusy == busy)
        return;
    m_operationBusy = busy;
    emit operationBusyChanged();
    emit canPasteChanged();
    emit undoChanged();
}

void MahoDirectoryModel::setOperationProgress(int progress)
{
    const int normalized = progress < 0 ? -1 : std::clamp(progress, 0, 100);
    if (m_operationProgress == normalized)
        return;
    m_operationProgress = normalized;
    emit operationProgressChanged();
}

void MahoDirectoryModel::setOperationMessage(const QString &message)
{
    if (m_operationMessage == message)
        return;
    m_operationMessage = message;
    emit operationMessageChanged();
}

void MahoDirectoryModel::rebuildFromLister()
{
    if (m_currentUrl.scheme() == QStringLiteral("timeline") || m_keepDirectorySnapshot)
        return;
    const KFileItemList listed = m_lister.items(KCoreDirLister::FilteredItems);

    m_sourceItems.clear();
    m_sourceItems.reserve(listed.size());
    for (const KFileItem &item : listed)
        m_sourceItems.append(item);
    sortItems(m_sourceItems);

    if (m_searchQuery.isEmpty())
        rebuildVisibleItems();
}

void MahoDirectoryModel::rebuildVisibleItems()
{
    QVector<KFileItem> visible;
    visible.reserve(m_sourceItems.size());

    for (const KFileItem &item : m_sourceItems) {
        if (!m_searchQuery.isEmpty()) {
            const bool nameMatches = item.text().contains(m_searchQuery, Qt::CaseInsensitive);
            const bool typeMatches = item.mimeComment().contains(m_searchQuery, Qt::CaseInsensitive);
            if (!nameMatches && !typeMatches)
                continue;
        }
        visible.append(item);
    }

    updateVisibleItems(std::move(visible));

    if (m_pendingSelectionUrl.isValid() && m_searchQuery.isEmpty()) {
        for (int row = 0; row < m_items.size(); ++row) {
            if (m_items.at(row).url() == m_pendingSelectionUrl) {
                m_pendingSelectionUrl = QUrl();
                emit selectRowRequested(row);
                break;
            }
        }
    }
}

void MahoDirectoryModel::sortItems(QVector<KFileItem> &items) const
{
    QCollator names(QLocale().language() == QLocale::C ? QLocale(QLocale::English) : QLocale());
    names.setNumericMode(true);
    names.setCaseSensitivity(Qt::CaseInsensitive);
    std::stable_sort(items.begin(), items.end(), [this, &names](const KFileItem &left, const KFileItem &right) {
        if (left.isDir() != right.isDir())
            return left.isDir();

        int comparison = 0;
        if (m_sortKey == QStringLiteral("modified")) {
            const QDateTime a = left.time(KFileItem::ModificationTime);
            const QDateTime b = right.time(KFileItem::ModificationTime);
            comparison = a < b ? -1 : (a > b ? 1 : 0);
        } else if (m_sortKey == QStringLiteral("size")) {
            comparison = left.size() < right.size() ? -1 : (left.size() > right.size() ? 1 : 0);
        } else if (m_sortKey == QStringLiteral("type")) {
            comparison = QString::localeAwareCompare(left.mimeComment(), right.mimeComment());
        } else {
            comparison = names.compare(left.text(), right.text());
        }

        if (comparison == 0)
            comparison = names.compare(left.text(), right.text());
        return m_sortDescending ? comparison > 0 : comparison < 0;
    });
}

void MahoDirectoryModel::sortRecentItems(QVector<KFileItem> &items) const
{
    std::sort(items.begin(), items.end(), [](const KFileItem &left, const KFileItem &right) {
        const QDateTime leftTime = left.time(KFileItem::ModificationTime);
        const QDateTime rightTime = right.time(KFileItem::ModificationTime);
        if (leftTime != rightTime)
            return leftTime > rightTime;
        return QString::localeAwareCompare(left.text(), right.text()) < 0;
    });
}

bool MahoDirectoryModel::searchBefore(const KFileItem &left, const KFileItem &right, const QString &query) const
{
    const int a=searchRank(left,query), b=searchRank(right,query);
    if (a!=b) return a<b;
    const auto lp=left.url().toDisplayString(QUrl::PreferLocalFile);
    const auto rp=right.url().toDisplayString(QUrl::PreferLocalFile);
    if (lp.size()!=rp.size()) return lp.size()<rp.size();
    return lp<rp;
}

void MahoDirectoryModel::sortSearchItems(QVector<KFileItem> &items, const QString &query) const
{
    std::sort(items.begin(),items.end(),[this,&query](const auto &a,const auto &b){return searchBefore(a,b,query);});
}

int MahoDirectoryModel::searchRank(const KFileItem &item, const QString &query) const
{
    const QString needle = query.trimmed().toCaseFolded();
    if (needle.isEmpty())
        return 0;

    const QString name = item.url().fileName().toCaseFolded();
    if (name == needle)
        return 0;
    if (name.startsWith(needle))
        return 10;
    if (name.contains(needle))
        return 20;

    const QString localPath = item.url().isLocalFile() && m_searchRootUrl.isLocalFile()
        ? QDir(m_searchRootUrl.toLocalFile()).relativeFilePath(item.url().toLocalFile()).toCaseFolded()
        : item.url().toDisplayString(QUrl::PreferLocalFile).toCaseFolded();
    if (localPath.contains(needle))
        return 40;

    if (item.mimeComment().toCaseFolded().contains(needle))
        return 60;
    if (item.mimetype().toCaseFolded().contains(needle))
        return 70;

    return -1;
}

QString MahoDirectoryModel::searchDisplayName(const KFileItem &item) const
{
    if (m_searchQuery.isEmpty() || !m_searchRootUrl.isLocalFile() || !item.url().isLocalFile())
        return {};

    const QString rootPath = QDir::cleanPath(m_searchRootUrl.toLocalFile());
    const QString parentPath = QFileInfo(item.url().toLocalFile()).absolutePath();
    QString relativeParent = QDir(rootPath).relativeFilePath(parentPath);

    if (relativeParent.isEmpty() || relativeParent == QStringLiteral("."))
        return {};

    if (relativeParent.startsWith(QStringLiteral("../")))
        relativeParent = QDir::toNativeSeparators(parentPath);
    else
        relativeParent = QDir::toNativeSeparators(relativeParent);

    return relativeParent;
}

QVector<int> MahoDirectoryModel::normalizedRows(const QVariantList &rows) const
{
    QVector<int> normalized;
    normalized.reserve(rows.size());
    for (const QVariant &value : rows) {
        bool ok = false;
        const int row = value.toInt(&ok);
        if (!ok || row < 0 || row >= m_items.size())
            continue;
        if (!normalized.contains(row))
            normalized.append(row);
    }
    std::sort(normalized.begin(), normalized.end());
    return normalized;
}

QList<QUrl> MahoDirectoryModel::urlsForRows(const QVector<int> &rows) const
{
    QList<QUrl> urls;
    urls.reserve(rows.size());
    for (const int row : rows) {
        if (row < 0 || row >= m_items.size())
            continue;
        const QUrl url = m_items.at(row).url();
        if (url.isValid() && !url.isEmpty())
            urls.append(url);
    }
    return urls;
}

void MahoDirectoryModel::startDragForRow(int row)
{
    if (row < 0 || row >= m_items.size())
        return;

    QVector<int> rows { row };
    if (m_selectedRows.size() > 1 && m_selectedRows.contains(row))
        rows = m_selectedRows;

    const QList<QUrl> urls = urlsForRows(rows);
    if (urls.isEmpty())
        return;

    auto *mime = new QMimeData;
    mime->setUrls(urls);
    mime->setData(QString::fromLatin1(kInternalDragMimeType), QByteArrayLiteral("1"));
    QStringList displayUrls;
    displayUrls.reserve(urls.size());
    for (const QUrl &url : urls)
        displayUrls.append(url.toDisplayString(QUrl::PreferLocalFile));
    mime->setText(displayUrls.join(QLatin1Char('\n')));

    QDrag drag(this);
    drag.setMimeData(mime);

    // Native Wayland drags otherwise collapse to only the compositor cursor/action
    // badge. Give the drag an explicit high-DPI card so the user can see the exact
    // item being carried; multi-selection adds a compact count badge.
    const KFileItem &primary = m_items.at(row);
    constexpr int logicalWidth = 228;
    constexpr int logicalHeight = 72;
    const qreal dpr = std::max<qreal>(1.0, QGuiApplication::primaryScreen()
        ? QGuiApplication::primaryScreen()->devicePixelRatio()
        : 1.0);
    QPixmap preview(QSize(qRound(logicalWidth * dpr), qRound(logicalHeight * dpr)));
    preview.setDevicePixelRatio(dpr);
    preview.fill(Qt::transparent);

    QPainter painter(&preview);
    painter.setRenderHint(QPainter::Antialiasing, true);
    const QPalette palette = QGuiApplication::palette();
    QColor card = palette.color(QPalette::Window);
    card.setAlpha(238);
    QColor rim = palette.color(QPalette::Mid);
    rim.setAlpha(150);
    painter.setPen(QPen(rim, 1));
    painter.setBrush(card);
    painter.drawRoundedRect(QRectF(0.5, 0.5, logicalWidth - 1.0, logicalHeight - 1.0), 16, 16);

    const QIcon icon = QIcon::fromTheme(
        primary.iconName(), QIcon::fromTheme(primary.isDir()
            ? QStringLiteral("folder")
            : QStringLiteral("text-x-generic")));
    const QPixmap iconPixmap = icon.pixmap(QSize(qRound(46 * dpr), qRound(46 * dpr)));
    painter.drawPixmap(QRectF(13, 13, 46, 46), iconPixmap, QRectF(iconPixmap.rect()));

    QFont nameFont = QGuiApplication::font();
    nameFont.setPixelSize(13);
    nameFont.setWeight(QFont::Medium);
    painter.setFont(nameFont);
    painter.setPen(palette.color(QPalette::WindowText));
    const QFontMetrics metrics(nameFont);
    const QString label = metrics.elidedText(primary.name(), Qt::ElideMiddle, 142);
    painter.drawText(QRectF(70, 18, 144, 20), Qt::AlignLeft | Qt::AlignVCenter, label);

    QFont detailFont = nameFont;
    detailFont.setPixelSize(10);
    detailFont.setWeight(QFont::Normal);
    painter.setFont(detailFont);
    QColor detail = palette.color(QPalette::WindowText);
    detail.setAlpha(165);
    painter.setPen(detail);
    const QString detailText = rows.size() > 1
        ? QStringLiteral("%1 items").arg(rows.size())
        : primary.mimeComment();
    painter.drawText(QRectF(70, 40, 144, 17), Qt::AlignLeft | Qt::AlignVCenter, detailText);

    if (rows.size() > 1) {
        const QString count = QString::number(rows.size());
        QFont badgeFont = nameFont;
        badgeFont.setPixelSize(10);
        badgeFont.setWeight(QFont::DemiBold);
        painter.setFont(badgeFont);
        const int badgeWidth = std::max(24, QFontMetrics(badgeFont).horizontalAdvance(count) + 14);
        QColor badge = palette.color(QPalette::Highlight);
        badge.setAlpha(238);
        painter.setPen(Qt::NoPen);
        painter.setBrush(badge);
        painter.drawRoundedRect(QRectF(logicalWidth - badgeWidth - 8, 7, badgeWidth, 24), 12, 12);
        painter.setPen(palette.color(QPalette::HighlightedText));
        painter.drawText(QRectF(logicalWidth - badgeWidth - 8, 7, badgeWidth, 24), Qt::AlignCenter, count);
    }
    painter.end();

    drag.setPixmap(preview);
    drag.setHotSpot(QPoint(24, 24));
    drag.exec(Qt::CopyAction | Qt::MoveAction, naturalDragAction(urls));
}

int MahoDirectoryModel::fileRowAt(QQuickWindow *window, const QPointF &scenePosition) const
{
    if (!window || !window->contentItem())
        return -1;

    // The content DropArea intentionally sits above the delegates so inbound
    // drops remain reliable. A normal childAt() hit therefore sees that overlay
    // first and can never discover the file underneath it. Walk every visible
    // visual branch under the pointer and look only for the explicit file-row
    // marker instead of treating the topmost overlay as authoritative.
    return fileRowAtItem(window->contentItem(), scenePosition);
}

int MahoDirectoryModel::fileRowAtItem(QQuickItem *root, const QPointF &scenePosition) const
{
    if (!root || !root->isVisible() || root->opacity() <= 0.0)
        return -1;

    const QPointF local = root->mapFromScene(scenePosition);
    if (!root->contains(local))
        return -1;

    auto children = root->childItems();
    std::stable_sort(children.begin(), children.end(), [](QQuickItem *left, QQuickItem *right) {
        return left->z() > right->z();
    });
    for (QQuickItem *child : children) {
        const int row = fileRowAtItem(child, scenePosition);
        if (row >= 0)
            return row;
    }

    const QVariant rowValue = root->property("mahoFileRow");
    if (!rowValue.isValid())
        return -1;

    bool ok = false;
    const int row = rowValue.toInt(&ok);
    return ok && row >= 0 && row < m_items.size() ? row : -1;
}

void MahoDirectoryModel::watchJob(KJob *job, const QString &successMessage, const QUrl &selectUrl,
                                  int undoKind, const QList<QUrl> &undoSources, const QUrl &undoDestination)
{
    if (!job)
        return;

    if (m_operationBusy) {
        job->kill(KJob::Quietly);
        setOperationMessage(QStringLiteral("Wait for the current file operation to finish or cancel it."));
        return;
    }

    if (!job->uiDelegate()) {
        job->setUiDelegate(KIO::createDefaultJobUiDelegate(
            KJobUiDelegate::AutoHandlingEnabled, nullptr));
    }

    auto *undo=KIO::FileUndoManager::self();
    m_redoRename.reset();
    const quint64 previousSerial=undo->currentCommandSerialNumber();
    bool recorded=false;
    if (undoKind>=0) {
        if (auto *kio=qobject_cast<KIO::Job*>(job)) {
            undo->recordJob(static_cast<KIO::FileUndoManager::CommandType>(undoKind),undoSources,undoDestination,kio);
            recorded=true;
        }
    } else if (auto *copy=qobject_cast<KIO::CopyJob*>(job)) {
        bool safe=copy->destUrl().isLocalFile();
        const QFileInfo destination(copy->destUrl().toLocalFile());
        for (const auto &source:copy->srcUrls()) {
            if (!source.isLocalFile() || QFileInfo(source.toLocalFile()).isDir()) { safe=false; break; }
            const QFileInfo target(destination.isDir()?QDir(destination.absoluteFilePath()).filePath(source.fileName()):destination.absoluteFilePath());
            if (target.exists() || target.isSymLink()) { safe=false; break; }
        }
        if (safe) { undo->recordCopyJob(copy); recorded=true; }
    }
    QList<QUrl> moveSources;
    if (auto *copy=qobject_cast<KIO::CopyJob*>(job); copy && copy->operationMode()==KIO::CopyJob::Move)
        moveSources=copy->srcUrls();
    const QUrl operationLocation=m_currentUrl;
    m_activeOperation = job;
    setOperationBusy(true);
    setOperationProgress(-1);
    setOperationMessage({});

    connect(job, &KJob::percentChanged, this,
            [this, job](KJob *, unsigned long percent) {
        if (m_activeOperation == job)
            setOperationProgress(static_cast<int>(percent));
    });

    connect(job, &KJob::result, this, [this, successMessage, selectUrl, recorded, previousSerial, operationLocation, undoKind, undoDestination, moveSources, undoSources](KJob *completed) {
        if (m_activeOperation != completed)
            return;
        m_activeOperation.clear();
        setOperationBusy(false);
        setOperationProgress(-1);
        if (completed->error()) {
            m_ownedUndoSerials.clear();
            m_undoCreatedItems.clear();
            m_renameUndo.clear();
            reload();
            setOperationMessage(completed->error()==KJob::KilledJobError
                ?QStringLiteral("Operation cancelled. Completed transfers may remain."):completed->errorString());
            emit undoChanged();
            return;
        }
        const quint64 serial=KIO::FileUndoManager::self()->currentCommandSerialNumber();
        while (m_ownedUndoSerials.size()>=128) {
            const quint64 oldest=*std::min_element(m_ownedUndoSerials.cbegin(),m_ownedUndoSerials.cend());
            m_ownedUndoSerials.remove(oldest);
            m_undoCreatedItems.remove(oldest);
            m_renameUndo.remove(oldest);
        }
        if (recorded && serial!=previousSerial) {
            if (undoKind==KIO::FileUndoManager::Mkdir || undoKind==KIO::FileUndoManager::Put) {
                PermanentDeleteTarget target;
                QString error;
                const KFileItem item(undoDestination);
                if (capturePermanentDeleteTarget(item,&target,&error)) {
                    m_undoCreatedItems.insert(serial,target);
                    m_ownedUndoSerials.insert(serial);
                }
            } else {
                m_ownedUndoSerials.insert(serial);
                if(undoKind==KIO::FileUndoManager::Rename && undoSources.size()==1 && undoDestination.isLocalFile()) {
                    PermanentDeleteTarget target;
                    if(capturePermanentDeleteTarget(KFileItem(undoDestination),&target,nullptr)) m_renameUndo.insert(serial,{target,undoSources.first()});
                }
            }
        } else if (!recorded) {
            m_ownedUndoSerials.clear();
            m_undoCreatedItems.clear();
            m_renameUndo.clear();
        }
        if (operationLocation==m_currentUrl && selectUrl.isValid() && !selectUrl.isEmpty())
            m_pendingSelectionUrl = selectUrl;
        reload();
        int remaining=0;
        for (const auto &source:moveSources) {
            if (source.isLocalFile() && (QFileInfo::exists(source.toLocalFile()) || QFileInfo(source.toLocalFile()).isSymLink())) ++remaining;
        }
        setOperationMessage(remaining > 0
            ? QStringLiteral("%1 source item(s) remain. Review skipped or incomplete moves.").arg(remaining)
            : successMessage);
        emit undoChanged();
    });
}

QUrl MahoDirectoryModel::childUrl(const QString &name) const
{
    if (!m_currentUrl.isLocalFile())
        return {};

    QUrl destination = m_currentUrl;
    QString path = destination.path();
    if (!path.endsWith(QLatin1Char('/')))
        path += QLatin1Char('/');
    path += name;
    destination.setPath(path);
    return destination;
}

QUrl MahoDirectoryModel::validatedChildUrl(const QString &name, QString *error) const
{
    const QString trimmed = name;
    auto reject = [error](const QString &message) {
        if (error)
            *error = message;
        return QUrl();
    };

    if (trimmed.trimmed().isEmpty())
        return reject(QStringLiteral("Name cannot be empty."));
    if (trimmed == QStringLiteral(".") || trimmed == QStringLiteral("..")
        || trimmed.contains(QLatin1Char('/')) || trimmed.contains(QChar::Null)
        || trimmed.toUtf8().size() > 255) {
        return reject(QStringLiteral("That name is not valid here."));
    }
    if (!canMutateCurrentDirectory())
        return reject(QStringLiteral("Create items from a writable local folder."));

    const QUrl destination = childUrl(trimmed);
    if (!destination.isValid() || !destination.isLocalFile())
        return reject(QStringLiteral("Create items from a writable local folder."));

    const QFileInfo target(destination.toLocalFile());
    if (target.exists() || target.isSymLink())
        return reject(QStringLiteral("An item named %1 already exists.").arg(trimmed));

    return destination;
}

QList<QUrl> MahoDirectoryModel::dropUrlsFromValues(const QVariantList &values) const
{
    QList<QUrl> urls;
    urls.reserve(values.size());
    for (const QVariant &value : values) {
        const QUrl url = value.toUrl();
        if (url.isValid() && !url.isEmpty() && !urls.contains(url))
            urls.append(url);
    }
    return urls;
}

QString MahoDirectoryModel::canonicalLocalPath(const QFileInfo &info)
{
    const QString canonical = info.canonicalFilePath();
    return QDir::cleanPath(canonical.isEmpty() ? info.absoluteFilePath() : canonical);
}

bool MahoDirectoryModel::isSameOrDescendantPath(const QString &ancestor, const QString &candidate)
{
    const QString normalizedAncestor = QDir::cleanPath(ancestor);
    const QString normalizedCandidate = QDir::cleanPath(candidate);
    if (normalizedAncestor.isEmpty() || normalizedCandidate.isEmpty())
        return false;
    if (normalizedAncestor == normalizedCandidate)
        return true;
    if (normalizedAncestor == QStringLiteral("/"))
        return normalizedCandidate.startsWith(QLatin1Char('/'));

    QString prefix = normalizedAncestor;
    if (!prefix.endsWith(QLatin1Char('/')))
        prefix += QLatin1Char('/');
    return normalizedCandidate.startsWith(prefix);
}

bool MahoDirectoryModel::localDeviceId(const QString &path, quint64 *device, bool followSymlinks)
{
    if (!device || path.isEmpty())
        return false;

    const QByteArray encoded = QFile::encodeName(QDir::cleanPath(path));
    struct stat metadata {};
    const int result = followSymlinks
        ? ::stat(encoded.constData(), &metadata)
        : ::lstat(encoded.constData(), &metadata);
    if (result != 0)
        return false;

    *device = static_cast<quint64>(metadata.st_dev);
    return true;
}

bool MahoDirectoryModel::capturePermanentDeleteTarget(
    const KFileItem &item,
    PermanentDeleteTarget *target,
    QString *error)
{
    auto reject = [error](const QString &message) {
        if (error)
            *error = message;
        return false;
    };

    if (!target || !item.url().isLocalFile())
        return reject(QStringLiteral("Permanent delete is currently available for local files only."));

    const QString path = item.url().toLocalFile();
    const QByteArray encoded = QFile::encodeName(path);
    struct stat metadata {};
    if (::lstat(encoded.constData(), &metadata) != 0)
        return reject(QStringLiteral("A selected item is no longer available. Reload this folder."));

    target->url = item.url();
    target->name = item.text();
    target->device = static_cast<quint64>(metadata.st_dev);
    target->inode = static_cast<quint64>(metadata.st_ino);
    target->mode = static_cast<quint32>(metadata.st_mode & S_IFMT);
    return true;
}

bool MahoDirectoryModel::permanentDeleteTargetMatches(const PermanentDeleteTarget &target)
{
    if (!target.url.isLocalFile())
        return false;

    const QByteArray encoded = QFile::encodeName(target.url.toLocalFile());
    struct stat metadata {};
    if (::lstat(encoded.constData(), &metadata) != 0)
        return false;

    return static_cast<quint64>(metadata.st_dev) == target.device
        && static_cast<quint64>(metadata.st_ino) == target.inode
        && static_cast<quint32>(metadata.st_mode & S_IFMT) == target.mode;
}

Qt::DropAction MahoDirectoryModel::resolvedDropAction(
    const QList<QUrl> &urls,
    const QUrl &destination,
    Qt::DropActions supportedActions,
    bool internalDrag,
    Qt::KeyboardModifiers modifiers) const
{
    const bool copySupported = supportedActions.testFlag(Qt::CopyAction);
    const bool moveSupported = supportedActions.testFlag(Qt::MoveAction);
    if (!copySupported && !moveSupported)
        return Qt::IgnoreAction;

    const bool explicitCopy = modifiers.testFlag(Qt::ControlModifier);
    const bool explicitMove = modifiers.testFlag(Qt::ShiftModifier) && !explicitCopy;
    if (explicitCopy)
        return copySupported ? Qt::CopyAction : Qt::IgnoreAction;
    if (explicitMove)
        return internalDrag && moveSupported ? Qt::MoveAction : Qt::IgnoreAction;

    // External, remote and otherwise ambiguous payloads default to copy.  Move
    // is a natural default only for Maho Files' own URL drag when every local
    // source and the actual destination live on the same filesystem device.
    if (!internalDrag)
        return copySupported ? Qt::CopyAction : Qt::IgnoreAction;
    if (!destination.isLocalFile())
        return copySupported ? Qt::CopyAction : Qt::IgnoreAction;

    quint64 destinationDevice = 0;
    if (!localDeviceId(destination.toLocalFile(), &destinationDevice, true))
        return copySupported ? Qt::CopyAction : Qt::IgnoreAction;

    for (const QUrl &url : urls) {
        if (!url.isLocalFile())
            return copySupported ? Qt::CopyAction : Qt::IgnoreAction;
        quint64 sourceDevice = 0;
        if (!localDeviceId(url.toLocalFile(), &sourceDevice, false)
            || sourceDevice != destinationDevice) {
            return copySupported ? Qt::CopyAction : Qt::IgnoreAction;
        }
    }

    if (moveSupported)
        return Qt::MoveAction;
    return copySupported ? Qt::CopyAction : Qt::IgnoreAction;
}

bool MahoDirectoryModel::validateDrop(
    const QList<QUrl> &urls,
    const QUrl &destination,
    QString *error,
    bool rejectSameParent) const
{
    auto reject = [error](const QString &message) {
        if (error)
            *error = message;
        return false;
    };

    if (urls.isEmpty())
        return reject(QStringLiteral("The drop did not contain files."));
    if (!destination.isLocalFile())
        return reject(QStringLiteral("Drop files into a writable local folder."));

    const QFileInfo destinationInfo(destination.toLocalFile());
    if (!destinationInfo.exists() || !destinationInfo.isDir())
        return reject(QStringLiteral("The drop destination is not a folder."));
    if (!destinationInfo.isWritable())
        return reject(QStringLiteral("The destination folder is not writable."));

    const QString destinationPath = canonicalLocalPath(destinationInfo);

    QSet<QString> sourcePaths;
    for (const QUrl &url : urls) {
        if (!url.isValid() || url.isEmpty())
            return reject(QStringLiteral("The drop contains an invalid item."));
        if (!url.isLocalFile())
            continue;

        const QFileInfo sourceInfo(url.toLocalFile());
        if (!sourceInfo.exists() && !sourceInfo.isSymLink())
            return reject(QStringLiteral("A source item is no longer available. Reload the source folder."));
        const QString sourcePath = canonicalLocalPath(sourceInfo);
        const QString lexicalPath = QDir::cleanPath(sourceInfo.absoluteFilePath());
        if (sourcePaths.contains(lexicalPath)) return reject(QStringLiteral("The same source occurs more than once."));
        sourcePaths.insert(lexicalPath);
        if (sourcePath == destinationPath)
            return reject(QStringLiteral("An item cannot be dropped onto itself."));

        const QString sourceParent = canonicalLocalPath(QFileInfo(sourceInfo.absolutePath()));
        if (rejectSameParent && sourceParent == destinationPath)
            return reject(QStringLiteral("Those items are already in this folder."));

        if (sourceInfo.isDir()
            && isSameOrDescendantPath(sourcePath, destinationPath)) {
            return reject(QStringLiteral("A folder cannot be moved or copied into its own descendant."));
        }
    }
    for (const auto &path : std::as_const(sourcePaths)) {
        QString parent = QFileInfo(path).absolutePath();
        while (!parent.isEmpty() && parent != path) {
            if (sourcePaths.contains(parent))
                return reject(QStringLiteral("Select either a folder or its contents, not both."));
            const QString next = QFileInfo(parent).absolutePath();
            if (next == parent) break;
            parent = next;
        }
    }

    return true;
}

Qt::DropAction MahoDirectoryModel::naturalDragAction(const QList<QUrl> &urls)
{
    if (urls.isEmpty())
        return Qt::CopyAction;

    QByteArray device;
    for (const QUrl &url : urls) {
        if (!url.isLocalFile())
            return Qt::CopyAction;
        const QStorageInfo storage(QFileInfo(url.toLocalFile()).absolutePath());
        if (!storage.isValid() || !storage.isReady())
            return Qt::CopyAction;
        if (device.isEmpty())
            device = storage.device();
        else if (storage.device() != device)
            return Qt::CopyAction;
    }
    return Qt::MoveAction;
}
