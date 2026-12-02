#pragma once

#include <QAbstractListModel>
#include <QDate>
#include <QEvent>
#include <QFileInfo>
#include <QPointF>
#include <QPointer>
#include <QTimer>
#include <QSet>
#include <QHash>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <optional>

#include <KCoreDirLister>
#include <KFileItem>
#include <KIO/ListJob>

class KJob;
class QQuickItem;
class QQuickWindow;
namespace KIO {
class DirectorySizeJob;
}

class MahoDirectoryModel final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QUrl currentUrl READ currentUrl NOTIFY currentUrlChanged)
    Q_PROPERTY(QVariantList tabs READ tabs NOTIFY tabsChanged)
    Q_PROPERTY(int activeTab READ activeTab NOTIFY activeTabChanged)
    Q_PROPERTY(bool canReopenTab READ canReopenTab NOTIFY closedTabsChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY undoChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY undoChanged)
    Q_PROPERTY(QVariantMap tabViewport READ tabViewport NOTIFY activeTabChanged)
    Q_PROPERTY(QString undoText READ undoText NOTIFY undoChanged)
    Q_PROPERTY(QString displayPath READ displayPath NOTIFY currentUrlChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)
    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY historyChanged)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY historyChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY showHiddenChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
    Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY sortChanged)
    Q_PROPERTY(bool sortDescending READ sortDescending WRITE setSortDescending NOTIFY sortChanged)
    Q_PROPERTY(bool operationBusy READ operationBusy NOTIFY operationBusyChanged)
    Q_PROPERTY(int operationProgress READ operationProgress NOTIFY operationProgressChanged)
    Q_PROPERTY(bool canCancelOperation READ canCancelOperation NOTIFY operationBusyChanged)
    Q_PROPERTY(QString operationMessage READ operationMessage NOTIFY operationMessageChanged)
    Q_PROPERTY(bool canPaste READ canPaste NOTIFY canPasteChanged)
    Q_PROPERTY(bool canMutateCurrentDirectory READ canMutateCurrentDirectory NOTIFY currentUrlChanged)

public:
    enum Role {
        NameRole = Qt::UserRole + 1,
        UrlRole,
        IconNameRole,
        DirectoryRole,
        HiddenRole,
        SizeRole,
        SizeTextRole,
        MimeTypeRole,
        MimeCommentRole,
        ModifiedRole,
        ModifiedTextRole,
        LocalRole,
        PreviewUrlRole,
        ParentPathRole,
    };
    Q_ENUM(Role)

    explicit MahoDirectoryModel(QObject *parent = nullptr, bool passive = false);
    ~MahoDirectoryModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    QUrl currentUrl() const;
    QVariantList tabs() const;
    int activeTab() const { return m_activeTab; }
    bool canUndo() const;
    QString undoText() const;
    Q_INVOKABLE void newTab();
    Q_INVOKABLE void openFolderInNewTab(int row);
    Q_INVOKABLE void revealContainingFolder(int row);
    Q_INVOKABLE void reopenClosedTab();
    bool canReopenTab() const { return !m_closedTabs.isEmpty() && m_tabs.size()<24; }
    Q_INVOKABLE void switchTab(int tab);
    Q_INVOKABLE void closeTab(int tab);
    Q_INVOKABLE void undoLastOperation();
    bool canRedo() const;
    Q_INVOKABLE void redoLastOperation();
    QVariantMap tabViewport() const;
    Q_INVOKABLE void saveViewport(double grid, double list);
    Q_INVOKABLE QVariantList sessionTabs() const;
    Q_INVOKABLE void restoreSession(const QVariantList &tabs, int active);
    Q_INVOKABLE void openTerminal(const QUrl &url);
    Q_INVOKABLE void requestSelectionProperties(const QVariantList &rows);
    Q_INVOKABLE void transferSelection(const QVariantList &rows, const QUrl &destination, bool move);
    Q_INVOKABLE QVariantMap prepareReplaceRename(const QVariantList &urls, const QString &find, const QString &replacement, bool regex);
    Q_INVOKABLE QVariantMap prepareBulkRename(const QVariantList &urls, const QString &prefix);
    Q_INVOKABLE void confirmBulkRename(const QString &token);
    Q_INVOKABLE void cancelBulkRename();
    QString displayPath() const;
    bool loading() const;
    QString errorString() const;
    bool canGoBack() const;
    bool canGoForward() const;
    bool showHidden() const;
    QString searchQuery() const;
    QString sortKey() const;
    bool sortDescending() const;
    bool operationBusy() const;
    int operationProgress() const;
    bool canCancelOperation() const;
    QString operationMessage() const;
    bool canPaste() const;
    bool canMutateCurrentDirectory() const;

    Q_INVOKABLE void openUrl(const QUrl &url);
    Q_INVOKABLE void openLocation(const QString &location);
    Q_INVOKABLE void openIndex(int row);
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void goUp();
    Q_INVOKABLE void goHome();
    Q_INVOKABLE void goRecent();
    Q_INVOKABLE void reload();
    Q_INVOKABLE void setShowHidden(bool show);
    Q_INVOKABLE void setSearchQuery(const QString &query);
    Q_INVOKABLE void setSortKey(const QString &key);
    Q_INVOKABLE void setSortDescending(bool descending);

    Q_INVOKABLE QUrl urlAt(int row) const;
    Q_INVOKABLE int rowForUrl(const QUrl &url) const;
    Q_INVOKABLE QString nameAt(int row) const;
    Q_INVOKABLE int renameSelectionLength(int row) const;
    Q_INVOKABLE void requestThumbnail(const QUrl &url);
    Q_INVOKABLE QString nameValidation(const QString &name, const QUrl &renameTarget = {}) const;
    Q_INVOKABLE QString iconNameAt(int row) const;
    Q_INVOKABLE bool isDirectoryAt(int row) const;
    Q_INVOKABLE void createFolder(const QString &name);
    Q_INVOKABLE void createFile(const QString &name);
    Q_INVOKABLE void renameIndex(int row, const QString &name);
    Q_INVOKABLE void renameUrl(const QUrl &url, const QString &name);
    Q_INVOKABLE QString renameIdentity(int row) const;
    Q_INVOKABLE bool renameIdentityMatches(const QUrl &url, const QString &identity) const;
    Q_INVOKABLE void trashIndex(int row);
    Q_INVOKABLE void trashRows(const QVariantList &rows);
    Q_INVOKABLE void restoreRows(const QVariantList &rows);
    Q_INVOKABLE QVariantMap preparePermanentDelete(const QVariantList &rows);
    Q_INVOKABLE void confirmPermanentDelete(const QString &token);
    Q_INVOKABLE void cancelPermanentDelete(const QString &token);
    Q_INVOKABLE void copyIndex(int row, bool cut = false);
    Q_INVOKABLE void copyRows(const QVariantList &rows, bool cut = false);
    Q_INVOKABLE void setSelectedRows(const QVariantList &rows);
    Q_INVOKABLE void copyPathIndex(int row);
    Q_INVOKABLE void duplicateIndex(int row);
    Q_INVOKABLE void duplicateRows(const QVariantList &rows);
    Q_INVOKABLE void openWithIndex(int row);
    Q_INVOKABLE QVariantMap openWithDetails(int row) const;
    Q_INVOKABLE void openWithApplicationUrl(const QUrl &url, const QString &storageId);
    Q_INVOKABLE bool setDefaultApplication(const QString &mimeType, const QString &storageId);
    Q_INVOKABLE QString propertiesText(int row) const;
    Q_INVOKABLE void requestProperties(int row);
    Q_INVOKABLE void cancelProperties();
    Q_INVOKABLE bool canDropUrlsTo(const QVariantList &values, const QUrl &destination) const;
    Q_INVOKABLE int preferredDropAction(
        const QVariantList &values,
        const QUrl &destination,
        int supportedActions,
        bool internalDrag) const;
    Q_INVOKABLE bool dropUrls(const QVariantList &values, const QUrl &destination, int action);
    Q_INVOKABLE void paste();
    Q_INVOKABLE bool canPasteInto(const QUrl &destination) const;
    Q_INVOKABLE void pasteInto(const QUrl &destination);
    Q_INVOKABLE void cancelOperation();

signals:
    void tabsChanged();
    void tabAboutToChange();
    void closedTabsChanged();
    void activeTabChanged();
    void undoChanged();
    void visibleRowsAboutToChange();
    void visibleRowsChanged();
    void currentUrlChanged();
    void loadingChanged();
    void errorStringChanged();
    void historyChanged();
    void showHiddenChanged();
    void searchQueryChanged();
    void sortChanged();
    void operationBusyChanged();
    void operationProgressChanged();
    void operationMessageChanged();
    void canPasteChanged();
    void selectRowRequested(int row);
    void propertiesReady(const QString &details, const QString &iconName);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private slots:
    void onThumbnailReady(uint handle, const QStringList &uris);

private:
    struct PermanentDeleteTarget {
        QUrl url;
        QString name;
        quint64 device = 0;
        quint64 inode = 0;
        quint32 mode = 0;
    };

    struct TabState { QUrl url; QVector<QUrl> history; int historyIndex = -1; QString search; double grid=0; double list=0; };
    void saveCurrentTab();
    void activateTab(int tab);
    void appendTab(const QUrl &url);
    void navigate(const QUrl &url, bool recordHistory);
    void navigateTimeline(const QUrl &url, bool recordHistory);
    void recordNavigation(const QUrl &url, bool recordHistory);
    void cancelRecentJob();
    void publishRecentItems();
    void publishSearchItems();
    QUrl cachedThumbnail(const KFileItem &item) const;
    void flushThumbnailQueue();
    void updateVisibleItems(QVector<KFileItem> wanted, bool stableDuringDiscovery = false);
    bool searchBefore(const KFileItem &left, const KFileItem &right, const QString &query) const;
    void cancelSearchJob();
    void startSearchJob();
    QDate timelineDate(const QUrl &url) const;
    void setCurrentUrl(const QUrl &url);
    void setLoading(bool loading);
    void setErrorString(const QString &error);
    void setOperationBusy(bool busy);
    void setOperationProgress(int progress);
    void setOperationMessage(const QString &message);
    void rebuildFromLister();
    void rebuildVisibleItems();
    void sortItems(QVector<KFileItem> &items) const;
    void sortRecentItems(QVector<KFileItem> &items) const;
    void sortSearchItems(QVector<KFileItem> &items, const QString &query) const;
    QString propertiesTextForItem(const KFileItem &item, const QString &sizeText) const;
    int searchRank(const KFileItem &item, const QString &query) const;
    QString searchDisplayName(const KFileItem &item) const;
    QVector<int> normalizedRows(const QVariantList &rows) const;
    QList<QUrl> urlsForRows(const QVector<int> &rows) const;
    void startDragForRow(int row);
    int fileRowAt(QQuickWindow *window, const QPointF &scenePosition) const;
    int fileRowAtItem(QQuickItem *root, const QPointF &scenePosition) const;
    void watchJob(KJob *job, const QString &successMessage, const QUrl &selectUrl = {},
                  int undoKind = -1, const QList<QUrl> &undoSources = {}, const QUrl &undoDestination = {});
    QUrl childUrl(const QString &name) const;
    QUrl validatedChildUrl(const QString &name, QString *error) const;
    QList<QUrl> dropUrlsFromValues(const QVariantList &values) const;
    bool validateDrop(
        const QList<QUrl> &urls,
        const QUrl &destination,
        QString *error,
        bool rejectSameParent = true) const;
    static QString canonicalLocalPath(const QFileInfo &info);
    static bool isSameOrDescendantPath(const QString &ancestor, const QString &candidate);
    static bool localDeviceId(const QString &path, quint64 *device, bool followSymlinks = true);
    static bool capturePermanentDeleteTarget(
        const KFileItem &item, PermanentDeleteTarget *target, QString *error);
    static bool permanentDeleteTargetMatches(const PermanentDeleteTarget &target);
    Qt::DropAction resolvedDropAction(
        const QList<QUrl> &urls,
        const QUrl &destination,
        Qt::DropActions supportedActions,
        bool internalDrag,
        Qt::KeyboardModifiers modifiers) const;
    static Qt::DropAction naturalDragAction(const QList<QUrl> &urls);

    KCoreDirLister m_lister;
    QPointer<KIO::ListJob> m_recentJob;
    QPointer<KIO::ListJob> m_searchJob;
    QPointer<KIO::DirectorySizeJob> m_propertiesJob;
    QPointer<KJob> m_activeOperation;
    QTimer m_searchDebounce;
    QTimer m_recentPublishTimer;
    QTimer m_searchPublishTimer;
    QTimer m_directoryPublishTimer;
    bool m_keepDirectorySnapshot = false;
    QTimer m_thumbnailTimer;
    QHash<QUrl, QString> m_thumbnailQueue;
    QHash<QUrl, qint64> m_thumbnailRequested;
    QHash<QUrl, qint64> m_thumbnailRequestTime;
    QHash<QUrl, QPair<qint64, QUrl>> m_thumbnails;
    quint64 m_searchMatchCount = 0;
    QDate m_recentTargetDate;
    bool m_recentRolling = false;
    QVector<KFileItem> m_sourceItems;
    QVector<KFileItem> m_searchItems;
    QVector<KFileItem> m_items;
    QUrl m_currentUrl;
    QUrl m_searchRootUrl;
    QString m_searchSnapshotQuery;
    bool m_keepSearchSnapshot = false;
    QVector<TabState> m_tabs { TabState{} };
    QVector<TabState> m_closedTabs;
    int m_activeTab = 0;
    QSet<quint64> m_ownedUndoSerials;
    QHash<quint64, PermanentDeleteTarget> m_undoCreatedItems;
    struct RenameRecord { PermanentDeleteTarget target; QUrl original; };
    QHash<quint64,RenameRecord> m_renameUndo;
    std::optional<RenameRecord> m_redoRename;
    bool m_redoRunning=false;
    bool m_undoBusy = false;
    QString m_bulkToken;
    QString m_bulkPrefix;
    QList<PermanentDeleteTarget> m_bulkTargets;
    QList<QUrl> m_bulkDestinations;
    QVector<QUrl> m_history;
    int m_historyIndex = -1;
    QUrl m_dragCandidateUrl;
    QPointF m_dragStartPosition;
    QVector<int> m_selectedRows;
    quint64 m_clipboardGeneration = 0;
    bool m_loading = false;
    QString m_errorString;
    bool m_showHidden = false;
    QString m_searchQuery;
    QString m_sortKey = QStringLiteral("name");
    bool m_sortDescending = false;
    bool m_operationBusy = false;
    int m_operationProgress = -1;
    QString m_operationMessage;
    QUrl m_pendingSelectionUrl;
    QString m_pendingPermanentDeleteToken;
    QList<PermanentDeleteTarget> m_pendingPermanentDeleteTargets;
    qint64 m_pendingPermanentDeleteCreatedMs = 0;
};
