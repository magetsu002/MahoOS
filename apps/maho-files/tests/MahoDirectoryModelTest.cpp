#include "MahoDirectoryModel.h"

#include <QApplication>
#include <QImage>
#include <QImageWriter>
#include <QCryptographicHash>
#include <QClipboard>
#include <QDir>
#include <QMimeData>
#include <QStandardPaths>
#include <QFile>
#include <QFileInfo>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QAbstractItemModelTester>
#include <KIO/RenameDialog>
#include <QTimer>
#include <QTcpServer>
#include <QTcpSocket>

#include <sys/stat.h>

class MahoDirectoryModelTest final : public QObject
{
    Q_OBJECT

private:
    static QUrl dirUrl(const QString &path)
    {
        return QUrl::fromLocalFile(path);
    }

    static QVariantList urls(std::initializer_list<QUrl> values)
    {
        QVariantList result;
        for (const QUrl &url : values)
            result.append(url);
        return result;
    }

    static void writeFile(const QString &path, const QByteArray &contents = "x")
    {
        QFile file(path);
        QVERIFY2(file.open(QIODevice::WriteOnly | QIODevice::Truncate),
                 qPrintable(file.errorString()));
        QCOMPARE(file.write(contents), contents.size());
    }

    static void openAndSettle(MahoDirectoryModel &model, const QString &path)
    {
        model.openUrl(dirUrl(path));
        QTRY_COMPARE_WITH_TIMEOUT(model.currentUrl(), dirUrl(path), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(), 5000);
    }

    static int findRow(const MahoDirectoryModel &model, const QString &name)
    {
        for (int row = 0; row < model.rowCount(); ++row) {
            if (model.data(model.index(row, 0), MahoDirectoryModel::NameRole).toString() == name)
                return row;
        }
        return -1;
    }

    static int findRowByUrl(const MahoDirectoryModel &model, const QUrl &url)
    {
        for (int row = 0; row < model.rowCount(); ++row) {
            if (model.data(model.index(row, 0), MahoDirectoryModel::UrlRole).toUrl() == url)
                return row;
        }
        return -1;
    }

private slots:
    void sessionRestoresLocalTabsAndViewport()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QVERIFY(QDir().mkpath(temp.filePath("other")));
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.saveViewport(125,70);
        model.newTab();
        openAndSettle(model,temp.filePath("other"));
        model.saveViewport(40,90);
        auto saved=model.sessionTabs();
        QCOMPARE(saved.size(),2);
        MahoDirectoryModel restored;
        restored.restoreSession(saved,0);
        QCOMPARE(restored.activeTab(),1);
        QCOMPARE(restored.currentUrl(),dirUrl(temp.filePath("other")));
        QCOMPARE(restored.tabViewport().value("list").toDouble(),90.);
        restored.switchTab(0);
        QCOMPARE(restored.currentUrl(),dirUrl(temp.path()));
        QCOMPARE(restored.tabViewport().value("grid").toDouble(),125.);
    }

    void replaceRenameChecksPreviewAndCollisions()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("old-a.txt"),"a");
        writeFile(temp.filePath("old-b.txt"),"b");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        const QVariantList urls{dirUrl(temp.filePath("old-a.txt")),dirUrl(temp.filePath("old-b.txt"))};
        QVERIFY(!model.prepareReplaceRename(urls,"[","new",true).value("error").toString().isEmpty());
        auto plan=model.prepareReplaceRename(urls,"^old-","new-",true);
        QVERIFY2(!plan.value("token").toString().isEmpty(),qPrintable(plan.value("error").toString()));
        QCOMPARE(plan.value("preview").toList().size(),2);
        writeFile(temp.filePath("new-b.txt"),"sentinel");
        model.confirmBulkRename(plan.value("token").toString());
        QVERIFY(QFileInfo::exists(temp.filePath("old-a.txt")));
        QVERIFY(QFile::remove(temp.filePath("new-b.txt")));
        plan=model.prepareReplaceRename(urls,"old-","new-",false);
        QVERIFY(!plan.value("token").toString().isEmpty());
        model.confirmBulkRename(plan.value("token").toString());
        QVERIFY(QFileInfo::exists(temp.filePath("new-a.txt")));
        QVERIFY(QFileInfo::exists(temp.filePath("new-b.txt")));
        QVERIFY(!model.canUndo());
    }

    void redoVerifiedRename()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("original.txt"),"data");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.renameIndex(findRow(model,"original.txt"),"renamed.txt");
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QTRY_VERIFY_WITH_TIMEOUT(model.canUndo(),5000);
        model.undoLastOperation();
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY(QFileInfo::exists(temp.filePath("original.txt")));
        QVERIFY(model.canRedo());
        model.redoLastOperation();
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY(QFileInfo::exists(temp.filePath("renamed.txt")));
        QVERIFY(!QFileInfo::exists(temp.filePath("original.txt")));
        QVERIFY(model.canUndo());
    }

    void multiPropertiesReportsCombinedSize()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("a.txt"),"aaa");
        writeFile(temp.filePath("b.txt"),"bbbb");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QSignalSpy props(&model,&MahoDirectoryModel::propertiesReady);
        model.requestSelectionProperties({0,1});
        QTRY_VERIFY_WITH_TIMEOUT(props.size()>=2,5000);
        QVERIFY(props.last().at(0).toString().contains("2 selected items"));
        QVERIFY(props.last().at(0).toString().contains("Size:"));
    }

    void tabsRestoreSearchAndReopenClosedHistory()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString folder=temp.filePath("folder");
        QVERIFY(QDir().mkpath(folder));
        writeFile(folder+"/needle.txt");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setSearchQuery("needle");
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QCOMPARE(model.rowCount(),1);
        model.newTab();
        QVERIFY(model.searchQuery().isEmpty());
        openAndSettle(model,folder);
        model.switchTab(0);
        QCOMPARE(model.searchQuery(),QString("needle"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QCOMPARE(model.rowCount(),1);
        model.closeTab(0);
        QCOMPARE(model.currentUrl(),dirUrl(folder));
        QVERIFY(model.canReopenTab());
        model.reopenClosedTab();
        QCOMPARE(model.currentUrl(),dirUrl(temp.path()));
        QCOMPARE(model.searchQuery(),QString("needle"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QCOMPARE(model.rowCount(),1);
        QVERIFY(!model.canReopenTab());
    }

    void revealNestedResultSelectsActualFile()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QVERIFY(QDir().mkpath(temp.filePath("nested")));
        const QString path=temp.filePath("nested/needle.txt");
        writeFile(path);
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setSearchQuery("needle");
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QSignalSpy selected(&model,&MahoDirectoryModel::selectRowRequested);
        model.revealContainingFolder(findRowByUrl(model,dirUrl(path)));
        QCOMPARE(model.currentUrl(),dirUrl(temp.filePath("nested")));
        QVERIFY(model.searchQuery().isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),5000);
        QTRY_VERIFY_WITH_TIMEOUT(!selected.isEmpty(),5000);
        QCOMPARE(model.urlAt(selected.last().at(0).toInt()),dirUrl(path));
        model.goBack();
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),5000);
        model.openFolderInNewTab(findRow(model,"nested"));
        QCOMPARE(model.tabs().size(),2);
        QCOMPARE(model.currentUrl(),dirUrl(temp.filePath("nested")));
    }

    void pasteIntoFolderDoesNotChangeLocation()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString folder=temp.filePath("folder");
        QVERIFY(QDir().mkpath(folder));
        const QString source=temp.filePath("source.txt");
        writeFile(source,"contents");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.copyIndex(findRow(model,"source.txt"),true);
        QVERIFY(model.canPasteInto(dirUrl(folder)));
        model.pasteInto(dirUrl(folder));
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QCOMPARE(model.currentUrl(),dirUrl(temp.path()));
        QVERIFY(!QFileInfo::exists(source));
        QVERIFY(QFileInfo::exists(folder+"/source.txt"));
        QVERIFY(!model.canPasteInto(dirUrl(folder)));
    }

    void newerClipboardSelectionSurvivesCutTransfer()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString src=temp.filePath("src"), dest=temp.filePath("dest");
        QVERIFY(QDir().mkpath(src)); QVERIFY(QDir().mkpath(dest));
        writeFile(src+"/source.txt"); writeFile(src+"/other.txt");
        MahoDirectoryModel model;
        openAndSettle(model,src);
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),2,5000);
        model.copyIndex(findRow(model,"source.txt"),true);
        openAndSettle(model,dest);
        model.paste();
        QVERIFY(model.operationBusy());
        auto *replacement = new QMimeData;
        replacement->setText("new clipboard selection");
        QApplication::clipboard()->setMimeData(replacement);
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QCOMPARE(QApplication::clipboard()->text(),QString("new clipboard selection"));
        QVERIFY(QFileInfo::exists(dest+"/source.txt"));
    }

    void interruptedLoopbackListingRecovers()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("local.txt"));
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost,0));
        bool connected=false;
        connect(&server,&QTcpServer::newConnection,&server,[&]{
            auto *socket=server.nextPendingConnection();
            connected=true;
            // FTP worker receives EOF rather than a greeting: simulated remote loss.
            socket->abort();
            socket->deleteLater();
        });
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.openUrl(QUrl(QString("ftp://127.0.0.1:%1/").arg(server.serverPort())));
        QTRY_VERIFY_WITH_TIMEOUT(connected,8000);
        // Navigate away even if a worker would otherwise retry.
        model.openUrl(dirUrl(temp.path()));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),8000);
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),1,5000);
        QCOMPARE(model.nameAt(0),QString("local.txt"));
        QVERIFY(model.errorString().isEmpty());
    }

    void thumbnailWithWrongSourceSizeIsRejected()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const auto url=dirUrl(temp.filePath("test.pdf"));
        writeFile(url.toLocalFile(),"%PDF-1.4\n");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRowByUrl(model,url)>=0,5000);
        const int row=findRowByUrl(model,url);
        const auto mtime=model.data(model.index(row,0),MahoDirectoryModel::ModifiedRole).toDateTime().toSecsSinceEpoch();
        const QString folder=QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)+"/thumbnails/large";
        QVERIFY(QDir().mkpath(folder));
        const QString path=folder+"/"+QString::fromLatin1(QCryptographicHash::hash(url.toEncoded(),QCryptographicHash::Md5).toHex())+".png";
        QImage image(32,32,QImage::Format_ARGB32);
        image.fill(Qt::blue);
        image.setText("Thumb::URI",QString::fromUtf8(url.toEncoded()));
        image.setText("Thumb::MTime",QString::number(mtime));
        image.setText("Thumb::Size","999999");
        QVERIFY(image.save(path));
        model.requestThumbnail(url);
        QVERIFY(model.data(model.index(row,0),MahoDirectoryModel::PreviewUrlRole).toUrl().isEmpty());
        QVERIFY(QFile::remove(path));
    }

    void busyDropIsRejectedBeforeAcceptingExternalPayload()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString src=temp.filePath("src"), dest=temp.filePath("dest");
        QVERIFY(QDir().mkpath(src)); QVERIFY(QDir().mkpath(dest));
        writeFile(src+"/first.txt","first"); writeFile(src+"/second.txt","second");
        MahoDirectoryModel model;
        openAndSettle(model,dest);
        QVERIFY(model.dropUrls({dirUrl(src+"/first.txt")},dirUrl(dest),Qt::CopyAction));
        QVERIFY(model.operationBusy());
        QVERIFY(!model.canDropUrlsTo({dirUrl(src+"/second.txt")},dirUrl(dest)));
        QCOMPARE(model.preferredDropAction({dirUrl(src+"/second.txt")},dirUrl(dest),Qt::CopyAction,false),int(Qt::IgnoreAction));
        QVERIFY(!model.dropUrls({dirUrl(src+"/second.txt")},dirUrl(dest),Qt::CopyAction));
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY(QFileInfo::exists(dest+"/first.txt"));
        QVERIFY(!QFileInfo::exists(dest+"/second.txt"));
        QVERIFY(QFileInfo::exists(src+"/second.txt"));
    }

    void overlappingTransferSourcesAreRejected()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QVERIFY(QDir().mkpath(temp.filePath("folder")));
        QVERIFY(QDir().mkpath(temp.filePath("dest")));
        writeFile(temp.filePath("folder/child.txt"));
        MahoDirectoryModel model;
        const QVariantList sources{dirUrl(temp.filePath("folder")),dirUrl(temp.filePath("folder/child.txt"))};
        QVERIFY(!model.canDropUrlsTo(sources,dirUrl(temp.filePath("dest"))));
        QVERIFY(!model.dropUrls(sources,dirUrl(temp.filePath("dest")),Qt::MoveAction));
        QVERIFY(QFileInfo::exists(temp.filePath("folder/child.txt")));
    }

    void conflictDialogsPreserveSkippedSourcesAndHonorOverwrite()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString src=temp.filePath("src"), dest=temp.filePath("dest");
        QVERIFY(QDir().mkpath(src)); QVERIFY(QDir().mkpath(dest));
        writeFile(src+"/collision.txt","new"); writeFile(src+"/other.txt","other");
        writeFile(dest+"/collision.txt","sentinel");
        MahoDirectoryModel model;
        openAndSettle(model,src);
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),2,5000);
        model.copyRows({findRow(model,"collision.txt"),findRow(model,"other.txt")},true);
        openAndSettle(model,dest);
        bool sawDialog=false;
        QTimer click;
        connect(&click,&QTimer::timeout,&model,[&] {
            for (auto *widget: QApplication::topLevelWidgets()) {
                if (auto *dialog=qobject_cast<KIO::RenameDialog*>(widget); dialog && dialog->isVisible()) {
                    sawDialog=true; dialog->skipPressed(); return;
                }
            }
        });
        click.start(25);
        model.paste();
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),8000);
        click.stop();
        QVERIFY(sawDialog);
        QVERIFY(QFileInfo::exists(src+"/collision.txt"));
        QVERIFY(!QFileInfo::exists(src+"/other.txt"));
        QVERIFY(QFileInfo::exists(dest+"/other.txt"));
        QFile sentinel(dest+"/collision.txt"); QVERIFY(sentinel.open(QIODevice::ReadOnly));
        QCOMPARE(sentinel.readAll(),QByteArray("sentinel")); sentinel.close();
        QCOMPARE(QApplication::clipboard()->mimeData()->urls(),QList<QUrl>{dirUrl(src+"/collision.txt")});
        disconnect(&click,nullptr,&model,nullptr);
        sawDialog=false;
        connect(&click,&QTimer::timeout,&model,[&] {
            for(auto *widget:QApplication::topLevelWidgets()) {
                if (auto *dialog=qobject_cast<KIO::RenameDialog*>(widget); dialog && dialog->isVisible()) {
                    sawDialog=true; dialog->overwritePressed(); return;
                }
            }
        });
        click.start(25);
        QVERIFY(model.dropUrls({dirUrl(src+"/collision.txt")},dirUrl(dest),Qt::CopyAction));
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),8000);
        click.stop();
        QVERIFY(sawDialog);
        QFile overwritten(dest+"/collision.txt"); QVERIFY(overwritten.open(QIODevice::ReadOnly));
        QCOMPARE(overwritten.readAll(),QByteArray("new"));
        QVERIFY(QFileInfo::exists(src+"/collision.txt"));
        QVERIFY(!model.canUndo());
    }

    void failedLocationRecoversWithoutStaleRows()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("present.txt"));
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QCOMPARE(model.rowCount(),1);
        model.openUrl(dirUrl(temp.filePath("missing")));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),5000);
        QTRY_VERIFY_WITH_TIMEOUT(!model.errorString().isEmpty(),5000);
        QCOMPARE(model.rowCount(),0);
        model.goBack();
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),5000);
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),1,5000);
        QVERIFY(model.errorString().isEmpty());
    }

    void repeatedNavigationMaintainsModelInvariants()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString one=temp.filePath("one"),two=temp.filePath("two");
        QVERIFY(QDir().mkpath(one)); QVERIFY(QDir().mkpath(two));
        for(int i=0;i<30;++i) { writeFile(one+QString("/a%1.txt").arg(i)); writeFile(two+QString("/b%1.txt").arg(i)); }
        MahoDirectoryModel model;
        QAbstractItemModelTester tester(&model,QAbstractItemModelTester::FailureReportingMode::QtTest);
        for(int i=0;i<24;++i) {
            openAndSettle(model,i%2?one:two);
            QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),30,5000);
            model.setSortDescending(i%3==0);
            QCOMPARE(model.rowCount(),30);
        }
        for(int i=0;i<10;++i) {
            model.openUrl(dirUrl(one));
            model.openUrl(dirUrl(two));
        }
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),5000);
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),30,5000);
        QVERIFY(model.nameAt(0).startsWith('b'));
    }

    void explicitCurrentLocationExitsRecursiveSearch()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QVERIFY(QDir().mkpath(temp.filePath("nested")));
        writeFile(temp.filePath("nested/needle.txt"));
        writeFile(temp.filePath("other.txt"));
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setSearchQuery("needle");
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QCOMPARE(model.rowCount(),1);
        model.openUrl(dirUrl(temp.path()));
        QVERIFY(model.searchQuery().isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),5000);
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),2,5000);
        QVERIFY(findRow(model,"other.txt")>=0);
        QVERIFY(findRow(model,"needle.txt")<0);
    }

    void refreshingSearchRetainsSurvivingPersistentIndex()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("needle.txt"));
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setSearchQuery("needle");
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QPersistentModelIndex selected(model.index(0,0));
        QVERIFY(selected.isValid());
        QSignalSpy resets(&model,&QAbstractItemModel::modelReset);
        writeFile(temp.filePath("needle2.txt"));
        model.reload();
        QVERIFY(selected.isValid());
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        QCOMPARE(model.rowCount(),2);
        QVERIFY(selected.isValid());
        QCOMPARE(selected.data(MahoDirectoryModel::UrlRole).toUrl(),dirUrl(temp.filePath("needle.txt")));
        QCOMPARE(resets.count(),0);
    }

    void renameIdentityRejectsReplacedFile()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString path=temp.filePath("original.txt");
        writeFile(path,"original");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model,"original.txt")>=0,5000);
        const auto identity=model.renameIdentity(findRow(model,"original.txt"));
        QVERIFY(!identity.isEmpty());
        QVERIFY(model.renameIdentityMatches(dirUrl(path),identity));
        QVERIFY(QFile::rename(path,temp.filePath("retained.txt")));
        writeFile(path,"replacement");
        QVERIFY(!model.renameIdentityMatches(dirUrl(path),identity));
    }

    void duplicateUsesActualSuffixAndAvoidsDanglingLinks()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath(".env"),"original");
        QVERIFY(QFile::link(temp.filePath("missing"),temp.filePath(".env copy")));
        writeFile(temp.filePath("report.v2.txt"),"report");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setShowHidden(true);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model,".env")>=0,5000);
        model.duplicateIndex(findRow(model,".env"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY(QFileInfo(temp.filePath(".env copy")).isSymLink());
        QVERIFY(QFileInfo::exists(temp.filePath(".env copy 2")));
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model,"report.v2.txt")>=0,5000);
        model.duplicateIndex(findRow(model,"report.v2.txt"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY(QFileInfo::exists(temp.filePath("report.v2 copy.txt")));
    }

    void nestedSearchUsesActualBasenameAndCuratedIcons()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QVERIFY(QDir().mkpath(temp.filePath("nested")));
        const QUrl pdf=dirUrl(temp.filePath("nested/needle.pdf"));
        writeFile(pdf.toLocalFile(),"%PDF-1.4\n");
        const QUrl backup=dirUrl(temp.filePath("nested/needle.blend1"));
        writeFile(backup.toLocalFile(),"fixture");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setSearchQuery("needle");
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),10000);
        const int row=findRowByUrl(model,pdf);
        QVERIFY(row>=0);
        QCOMPARE(model.nameAt(row),QString("needle.pdf"));
        QCOMPARE(model.data(model.index(row,0),MahoDirectoryModel::NameRole).toString(),QString("needle.pdf"));
        QCOMPARE(model.data(model.index(row,0),MahoDirectoryModel::ParentPathRole).toString(),QString("nested"));
        QCOMPARE(model.iconNameAt(row),QString("maho-type-pdf"));
        const int b=findRowByUrl(model,backup);
        QVERIFY(b>=0);
        QCOMPARE(model.iconNameAt(b),QString("application-x-blender"));
        QCOMPARE(model.renameSelectionLength(b),6);
    }

    void undoCreationRefusesModifiedFile()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.createFile("created.txt");
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QTRY_VERIFY_WITH_TIMEOUT(model.canUndo(),5000);
        writeFile(temp.filePath("created.txt"),"new user data");
        model.undoLastOperation();
        QVERIFY(!model.operationBusy());
        QVERIFY(QFileInfo::exists(temp.filePath("created.txt")));
        QVERIFY(model.operationMessage().contains("Undo refused"));
    }

    void sharedThumbnailCacheValidatesSourceMetadata()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const auto url=dirUrl(temp.filePath("preview.pdf"));
        writeFile(url.toLocalFile(),"%PDF-1.4\n");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRowByUrl(model,url)>=0,5000);
        const int row=findRowByUrl(model,url);
        QCOMPARE(model.data(model.index(row,0),MahoDirectoryModel::MimeTypeRole).toString(),QString("application/pdf"));
        const auto mtime=model.data(model.index(row,0),MahoDirectoryModel::ModifiedRole).toDateTime().toSecsSinceEpoch();
        const QString folder=QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)+"/thumbnails/large";
        QVERIFY(QDir().mkpath(folder));
        const QString thumbnail=folder+"/"+QString::fromLatin1(QCryptographicHash::hash(url.toEncoded(),QCryptographicHash::Md5).toHex())+".png";
        QImage image(32,32,QImage::Format_ARGB32);
        image.fill(Qt::blue);
        image.setText("Thumb::URI",QString::fromUtf8(url.toEncoded()));
        image.setText("Thumb::MTime",QString::number(mtime));
        QVERIFY(image.save(thumbnail));
        model.requestThumbnail(url);
        QCOMPARE(model.data(model.index(row,0),MahoDirectoryModel::PreviewUrlRole).toUrl(),dirUrl(thumbnail));
        QVERIFY(QFile::remove(thumbnail));
    }

    void gioDesktopAssociationRoundTrip()
    {
        const QString config=QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
        QVERIFY2(config.contains("test-xdg-config"),qPrintable(config));
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString data=QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
        QVERIFY(data.contains("test-xdg-data"));
        QVERIFY(QDir().mkpath(data+"/applications"));
        const QString id="maho-files-fixture-viewer.desktop";
        const QString script=temp.filePath("viewer.sh"), result=temp.filePath("opened.txt");
        writeFile(script,("#!/bin/sh\nprintf '%s' \"$1\" > '"+result+"'\n").toUtf8());
        QVERIFY(QFile::setPermissions(script,QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
        const QString desktop=data+"/applications/"+id;
        writeFile(desktop,("[Desktop Entry]\nType=Application\nName=Maho Test Viewer\nExec="+script+" %f\nMimeType=text/plain;\nTerminal=false\n").toUtf8());
        const QString file=temp.filePath("document.txt");
        writeFile(file,"test document");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model,"document.txt")>=0,5000);
        QVERIFY2(model.setDefaultApplication("text/plain",id),qPrintable(model.operationMessage()));
        const auto details=model.openWithDetails(findRow(model,"document.txt"));
        const auto apps=details.value("applications").toList();
        QVERIFY(!apps.isEmpty());
        QCOMPARE(apps.first().toMap().value("storageId").toString(),id);
        QVERIFY(apps.first().toMap().value("isDefault").toBool());
        model.openIndex(findRow(model,"document.txt"));
        QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(result),5000);
        QFile opened(result); QVERIFY(opened.open(QIODevice::ReadOnly));
        QCOMPARE(opened.readAll(),file.toUtf8());
        QVERIFY(QFile::remove(desktop));
    }

    void largeDirectoryUpdatesKeepPersistentIndexes()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        for (int i=0;i<600;++i) writeFile(temp.filePath(QString("item-%1.txt").arg(i,4,10,QChar('0'))));
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),600,5000);
        const QUrl target=dirUrl(temp.filePath("item-0300.txt"));
        QPersistentModelIndex persistent(model.index(findRowByUrl(model,target),0));
        QSignalSpy resets(&model,&QAbstractItemModel::modelReset);
        writeFile(temp.filePath("item-0000-extra.txt"));
        model.reload();
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),601,5000);
        QVERIFY(persistent.isValid());
        QCOMPARE(persistent.data(MahoDirectoryModel::UrlRole).toUrl(),target);
        model.setSortDescending(true);
        QCOMPARE(persistent.data(MahoDirectoryModel::UrlRole).toUrl(),target);
        QCOMPARE(resets.count(),0);
    }

    void searchCapKeepsBestMatchAndAvoidsRepeatedResets()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        for (int i=0;i<2020;++i) writeFile(temp.filePath(QString("needle-%1.txt").arg(i,4,10,QChar('0'))));
        QVERIFY(QDir().mkpath(temp.filePath("nested")));
        const QUrl exact=dirUrl(temp.filePath("nested/needle"));
        writeFile(exact.toLocalFile());
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        model.setSearchQuery("needle");
        QSignalSpy resets(&model,&QAbstractItemModel::modelReset);
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(),20000);
        QCOMPARE(model.rowCount(),2000);
        QCOMPARE(model.urlAt(0),exact);
        QCOMPARE(resets.count(),0);
        QVERIFY(model.operationMessage().contains("best 2000 of"));
    }

    void tabsKeepIndependentHistory()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const auto a=dirUrl(temp.filePath("first")), b=dirUrl(temp.filePath("second")), c=dirUrl(temp.filePath("third"));
        QVERIFY(QDir().mkpath(a.toLocalFile()));
        QVERIFY(QDir().mkpath(b.toLocalFile()));
        QVERIFY(QDir().mkpath(c.toLocalFile()));
        MahoDirectoryModel model;
        openAndSettle(model,a.toLocalFile());
        openAndSettle(model,b.toLocalFile());
        model.newTab();
        QCOMPARE(model.tabs().size(),2);
        QCOMPARE(model.activeTab(),1);
        QVERIFY(!model.canGoBack());
        openAndSettle(model,c.toLocalFile());
        model.switchTab(0);
        QCOMPARE(model.currentUrl(),b);
        model.goBack();
        QCOMPARE(model.currentUrl(),a);
        model.switchTab(1);
        QCOMPARE(model.currentUrl(),c);
        model.goBack();
        QCOMPARE(model.currentUrl(),b);
        model.closeTab(1);
        QCOMPARE(model.currentUrl(),a);
        QCOMPARE(model.tabs().size(),1);
    }

    void bulkRenamePreviewRejectsConflictsAndSupportsUndo()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const auto a=dirUrl(temp.filePath("a.txt")), b=dirUrl(temp.filePath("b.pdf"));
        writeFile(a.toLocalFile(),"first");
        writeFile(b.toLocalFile(),"second");
        MahoDirectoryModel model;
        openAndSettle(model,temp.path());
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(),2,5000);
        const QVariantList targets{a,b};
        writeFile(temp.filePath("Photo-001.txt"),"sentinel");
        QVERIFY(!model.prepareBulkRename(targets,"Photo").value("error").toString().isEmpty());
        QVERIFY(QFile::remove(temp.filePath("Photo-001.txt")));
        const auto plan=model.prepareBulkRename(targets,"Photo");
        QVERIFY2(!plan.value("token").toString().isEmpty(),qPrintable(plan.value("error").toString()));
        QCOMPARE(plan.value("preview").toList().at(0).toMap().value("newName").toString(),QString("Photo-001.txt"));
        model.confirmBulkRename(plan.value("token").toString());
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY2(QFileInfo::exists(temp.filePath("Photo-001.txt")),qPrintable(model.operationMessage()));
        QVERIFY(QFileInfo::exists(temp.filePath("Photo-002.pdf")));
        QTRY_VERIFY_WITH_TIMEOUT(model.canUndo(),3000);
        model.undoLastOperation();
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QVERIFY(QFileInfo::exists(a.toLocalFile()));
        QVERIFY(QFileInfo::exists(b.toLocalFile()));
    }

    void cancellationPreservesConflictSentinel()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString source=temp.filePath("source"),dest=temp.filePath("dest");
        QVERIFY(QDir().mkpath(source));
        QVERIFY(QDir().mkpath(dest));
        writeFile(source+"/file.txt","source");
        writeFile(dest+"/file.txt","sentinel");
        MahoDirectoryModel model;
        openAndSettle(model,source);
        model.dropUrls({dirUrl(source+"/file.txt")},dirUrl(dest),Qt::CopyAction);
        QVERIFY(model.operationBusy());
        model.cancelOperation();
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(),5000);
        QFile sentinel(dest+"/file.txt");
        QVERIFY(sentinel.open(QIODevice::ReadOnly));
        QCOMPARE(sentinel.readAll(),QByteArray("sentinel"));
        QVERIFY(QFileInfo::exists(source+"/file.txt"));
        QVERIFY(!model.canUndo());
    }

    void recentUsesNewestBoundedSnapshotWithoutRepeatedResets()
    {
        QTemporaryDir fixture(QDir::homePath() + "/recent-fixture-XXXXXX");
        QVERIFY(fixture.isValid());
        const QDateTime older = QDateTime::currentDateTime().addDays(-3);
        for (int i = 0; i < 520; ++i) {
            const QString path = fixture.filePath(QString("older-%1.txt").arg(i,4,10,QChar('0')));
            writeFile(path);
            QFile f(path);
            QVERIFY(f.open(QIODevice::ReadWrite));
            QVERIFY(f.setFileTime(older, QFileDevice::FileModificationTime));
        }
        QVERIFY(QDir().mkpath(fixture.filePath("nested")));
        const QString latest = fixture.filePath("nested/zzz-newest.txt");
        writeFile(latest);
        MahoDirectoryModel model;
        openAndSettle(model, fixture.path());
        model.goRecent();
        QSignalSpy resetSpy(&model, &QAbstractItemModel::modelReset);
        QSignalSpy insertedSpy(&model, &QAbstractItemModel::rowsInserted);
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(), 15000);
        QCOMPARE(model.rowCount(), 500);
        QVERIFY(findRowByUrl(model, dirUrl(latest)) >= 0);
        QCOMPARE(model.urlAt(0), dirUrl(latest));
        QCOMPARE(resetSpy.count(), 0);
        QVERIFY(insertedSpy.count() > 0);
        model.setSearchQuery("zzz-newest");
        QCOMPARE(model.rowCount(), 1);
        QCOMPARE(model.urlAt(0), dirUrl(latest));
        model.setSearchQuery("");
        QCOMPARE(model.rowCount(), 500);
        QCOMPARE(resetSpy.count(), 0);
    }

    void filenameEditingKeepsExtensionsAndExactNames()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("report.txt"));
        writeFile(temp.filePath(".env"));
        writeFile(temp.filePath("archive.tar.gz"));
        QVERIFY(QDir().mkpath(temp.filePath("folder.v1")));
        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        model.setShowHidden(true);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, ".env") >= 0, 5000);
        QCOMPARE(model.renameSelectionLength(findRow(model,"report.txt")), 6);
        QCOMPARE(model.renameSelectionLength(findRow(model,".env")), 4);
        QCOMPARE(model.renameSelectionLength(findRow(model,"archive.tar.gz")), 7);
        QCOMPARE(model.renameSelectionLength(findRow(model,"folder.v1")), 9);
        QVERIFY(!model.nameValidation("bad/name").isEmpty());
        QVERIFY(!model.nameValidation("report.txt").isEmpty());
        QVERIFY(!model.nameValidation(QString(256, QChar('x'))).isEmpty());
        const QUrl original = dirUrl(temp.filePath("report.txt"));
        QVERIFY(model.nameValidation("renamed.md", original).isEmpty());
        model.renameUrl(original, "renamed.md");
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(), 5000);
        QVERIFY(QFileInfo::exists(temp.filePath("renamed.md")));
        model.createFile("exact name ");
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(), 5000);
        QVERIFY(QFileInfo::exists(temp.filePath("exact name ")));
    }

    void restoreTrashToOriginalLocation()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString name = QFileInfo(temp.path()).fileName() + "-restore-fixture.txt";
        const QString path = temp.filePath(name);
        writeFile(path, "recoverable");
        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model,name) >= 0, 5000);
        model.trashIndex(findRow(model,name));
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(), 5000);
        QVERIFY(!QFileInfo::exists(path));
        model.openUrl(QUrl("trash:/"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model,name) >= 0, 5000);
        model.restoreRows({findRow(model,name)});
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(), 5000);
        QVERIFY2(QFileInfo::exists(path), qPrintable(model.operationMessage()));
        QFile restored(path);
        QVERIFY(restored.open(QIODevice::ReadOnly));
        QCOMPARE(restored.readAll(), QByteArray("recoverable"));
    }

    void thunarClipboardInteroperability()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString source = temp.filePath("source file.txt");
        const QString dest = temp.filePath("destination");
        writeFile(source, "payload");
        QVERIFY(QDir().mkpath(dest));

        MahoDirectoryModel model;
        openAndSettle(model, dest);
        auto *mime = new QMimeData;
        mime->setData("x-special/gnome-copied-files",
                      QByteArray("cut\n") + dirUrl(source).toEncoded());
        QApplication::clipboard()->setMimeData(mime);
        QVERIFY(model.canPaste());
        model.paste();
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(), 5000);
        QVERIFY(!QFileInfo::exists(source));
        QVERIFY(QFileInfo::exists(dest + "/source file.txt"));
        QVERIFY(!model.canPaste());

        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, "source file.txt") >= 0, 5000);
        model.copyIndex(findRow(model, "source file.txt"), true);
        const auto *published = QApplication::clipboard()->mimeData();
        QCOMPARE(published->data("x-special/gnome-copied-files"),
                 QByteArray("cut\n") + dirUrl(dest + "/source file.txt").toEncoded());
        model.paste();
        QCOMPARE(model.operationMessage(), QStringLiteral("Those items are already in this folder."));
        QVERIFY(QFileInfo::exists(dest + "/source file.txt"));
        QVERIFY(model.canPaste());

        auto *conflicting = new QMimeData;
        conflicting->setUrls({dirUrl(dest + "/source file.txt")});
        conflicting->setData("application/x-kde-cutselection", "0");
        conflicting->setData("x-special/gnome-copied-files",
                             QByteArray("cut\n") + dirUrl(dest + "/source file.txt").toEncoded());
        QApplication::clipboard()->setMimeData(conflicting);
        QVERIFY(!model.canPaste());
    }

    void backForwardClearSearchAndPreserveForwardHistory()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString first = temp.filePath("first");
        const QString second = temp.filePath("second");
        QVERIFY(QDir().mkpath(first));
        QVERIFY(QDir().mkpath(second));
        writeFile(first + "/first.txt");
        writeFile(second + "/second.txt");
        MahoDirectoryModel model;
        openAndSettle(model, first);
        openAndSettle(model, second);
        model.setSearchQuery("second");
        model.goBack();
        QCOMPARE(model.currentUrl(), dirUrl(first));
        QVERIFY(model.searchQuery().isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, "first.txt") >= 0, 5000);
        QVERIFY(model.canGoForward());
        model.openUrl(dirUrl(first));
        QVERIFY(model.canGoForward());
        model.setSearchQuery("first");
        model.goForward();
        QCOMPARE(model.currentUrl(), dirUrl(second));
        QVERIFY(model.searchQuery().isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, "second.txt") >= 0, 5000);
    }

    void naturalSortAndStableRenameAfterResort()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath("file1.txt"));
        writeFile(temp.filePath("file2.txt"));
        writeFile(temp.filePath("file10.txt"));
        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(), 3, 5000);
        QCOMPARE(model.nameAt(0), QStringLiteral("file1.txt"));
        QCOMPARE(model.nameAt(1), QStringLiteral("file2.txt"));
        QCOMPARE(model.nameAt(2), QStringLiteral("file10.txt"));
        const QUrl target = model.urlAt(0);
        model.setSortDescending(true);
        QCOMPARE(model.rowForUrl(target), 2);
        model.renameUrl(target, "renamed.txt");
        QTRY_VERIFY_WITH_TIMEOUT(!model.operationBusy(), 5000);
        QVERIFY(QFileInfo::exists(temp.filePath("renamed.txt")));
        QVERIFY(!QFileInfo::exists(temp.filePath("file1.txt")));
        QVERIFY(QFileInfo::exists(temp.filePath("file10.txt")));
        model.renameUrl(target, "wrong.txt");
        QCOMPARE(model.operationMessage(), QStringLiteral("The selected item is no longer available."));
        QVERIFY(!QFileInfo::exists(temp.filePath("wrong.txt")));
    }

    void createFileUsesBackendAndRejectsBadTargets()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());

        QSignalSpy selectionSpy(&model, &MahoDirectoryModel::selectRowRequested);
        model.createFile(QStringLiteral("created.txt"));
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("File created"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(temp.filePath(QStringLiteral("created.txt"))), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(selectionSpy.count() > 0, 5000);

        model.createFile(QStringLiteral("   "));
        QCOMPARE(model.operationMessage(), QStringLiteral("Name cannot be empty."));

        model.createFile(QStringLiteral("../escape"));
        QCOMPARE(model.operationMessage(), QStringLiteral("That name is not valid here."));

        writeFile(temp.filePath(QStringLiteral("exists.txt")));
        model.createFile(QStringLiteral("exists.txt"));
        QCOMPARE(model.operationMessage(), QStringLiteral("An item named exists.txt already exists."));

        const QString locked = temp.filePath(QStringLiteral("locked"));
        QVERIFY(QDir().mkdir(locked));
        QVERIFY(QFile::setPermissions(
            locked,
            QFileDevice::ReadOwner | QFileDevice::ExeOwner));
        openAndSettle(model, locked);
        QVERIFY(!model.canMutateCurrentDirectory());
        model.createFile(QStringLiteral("blocked.txt"));
        QCOMPARE(model.operationMessage(), QStringLiteral("Create items from a writable local folder."));
        QVERIFY(!QFileInfo::exists(locked + QStringLiteral("/blocked.txt")));

        QVERIFY(QFile::setPermissions(
            locked,
            QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner));
    }

    void renameConflictAndStalePathsFailClosed()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());

        const QString current = temp.filePath(QStringLiteral("current"));
        const QString destination = temp.filePath(QStringLiteral("destination"));
        QVERIFY(QDir().mkpath(current));
        QVERIFY(QDir().mkpath(destination));

        writeFile(current + QStringLiteral("/source.txt"), "source");
        writeFile(current + QStringLiteral("/existing.txt"), "existing");

        MahoDirectoryModel model;
        openAndSettle(model, current);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("source.txt")) >= 0, 5000);

        model.renameIndex(findRow(model, QStringLiteral("source.txt")), QStringLiteral("renamed.txt"));
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Renamed to renamed.txt"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(current + QStringLiteral("/renamed.txt")), 5000);

        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("renamed.txt")) >= 0, 5000);
        model.renameIndex(findRow(model, QStringLiteral("renamed.txt")), QStringLiteral("existing.txt"));
        QCOMPARE(model.operationMessage(), QStringLiteral("An item named existing.txt already exists."));
        QVERIFY(QFileInfo::exists(current + QStringLiteral("/renamed.txt")));
        QCOMPARE(QFile(current + QStringLiteral("/existing.txt")).size(), 8);

        const QString staleSource = temp.filePath(QStringLiteral("stale.txt"));
        writeFile(staleSource, "stale");
        const QVariantList staleUrls = urls({dirUrl(staleSource)});
        QVERIFY(model.canDropUrlsTo(staleUrls, dirUrl(destination)));
        QVERIFY(QFile::remove(staleSource));
        QVERIFY(!model.canDropUrlsTo(staleUrls, dirUrl(destination)));
        model.dropUrls(staleUrls, dirUrl(destination), Qt::MoveAction);
        QCOMPARE(model.operationMessage(),
                 QStringLiteral("A source item is no longer available. Reload the source folder."));

        const QString staleDestination = temp.filePath(QStringLiteral("gone-destination"));
        QVERIFY(QDir().mkpath(staleDestination));
        writeFile(temp.filePath(QStringLiteral("fresh.txt")), "fresh");
        const QVariantList freshUrls = urls({dirUrl(temp.filePath(QStringLiteral("fresh.txt")))});
        QVERIFY(QDir().rmdir(staleDestination));
        QVERIFY(!model.canDropUrlsTo(freshUrls, dirUrl(staleDestination)));
        model.dropUrls(freshUrls, dirUrl(staleDestination), Qt::CopyAction);
        QCOMPARE(model.operationMessage(), QStringLiteral("The drop destination is not a folder."));
    }

    void clipboardPayloadCarriesFilesFoldersAndCutState()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QVERIFY(QDir().mkpath(temp.filePath(QStringLiteral("folder"))));
        writeFile(temp.filePath(QStringLiteral("file.txt")), "payload");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("file.txt")) >= 0, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("folder")) >= 0, 5000);

        const QVariantList rows {
            findRow(model, QStringLiteral("file.txt")),
            findRow(model, QStringLiteral("folder")),
        };

        model.copyRows(rows, false);
        const QMimeData *copyMime = QApplication::clipboard()->mimeData();
        QVERIFY(copyMime);
        QCOMPARE(copyMime->urls().size(), 2);
        QVERIFY(copyMime->urls().contains(dirUrl(temp.filePath(QStringLiteral("file.txt")))));
        QVERIFY(copyMime->urls().contains(dirUrl(temp.filePath(QStringLiteral("folder")))));
        QCOMPARE(copyMime->data(QStringLiteral("application/x-kde-cutselection")), QByteArrayLiteral("0"));

        model.copyRows(rows, true);
        const QMimeData *cutMime = QApplication::clipboard()->mimeData();
        QVERIFY(cutMime);
        QCOMPARE(cutMime->urls().size(), 2);
        QCOMPARE(cutMime->data(QStringLiteral("application/x-kde-cutselection")), QByteArrayLiteral("1"));
    }

    void trashAndPermanentDeleteAreDistinct()
    {
        const QString trashBase =
            QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
            + QStringLiteral("/Trash");

        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString trashName = QFileInfo(temp.path()).fileName() + "-trash-me.txt";
        writeFile(temp.filePath(trashName), "trash");
        writeFile(temp.filePath(QStringLiteral("delete-me.txt")), "delete");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, trashName) >= 0, 5000);

        model.trashRows(QVariantList { findRow(model, trashName) });
        QTRY_VERIFY_WITH_TIMEOUT(!QFileInfo::exists(temp.filePath(trashName)), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(model.operationMessage().contains(QStringLiteral("Trash")), 5000);

        const QString trashRoot = trashBase + QStringLiteral("/files");
        QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(trashRoot + QStringLiteral("/") + trashName), 5000);

        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("delete-me.txt")) >= 0, 5000);
        const QVariantMap deleteRequest = model.preparePermanentDelete(
            QVariantList { findRow(model, QStringLiteral("delete-me.txt")) });
        QVERIFY(!deleteRequest.value(QStringLiteral("token")).toString().isEmpty());
        QCOMPARE(deleteRequest.value(QStringLiteral("count")).toInt(), 1);
        model.confirmPermanentDelete(deleteRequest.value(QStringLiteral("token")).toString());
        QTRY_COMPARE_WITH_TIMEOUT(
            model.operationMessage(),
            QStringLiteral("Permanently deleted delete-me.txt"),
            5000);
        QTRY_VERIFY_WITH_TIMEOUT(!QFileInfo::exists(temp.filePath(QStringLiteral("delete-me.txt"))), 5000);
        QVERIFY(!QFileInfo::exists(trashRoot + QStringLiteral("/delete-me.txt")));
    }

    void permanentDeleteConfirmationUsesStableTargets()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath(QStringLiteral("B.txt")), "target-b");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_COMPARE_WITH_TIMEOUT(findRow(model, QStringLiteral("B.txt")), 0, 5000);

        const QVariantMap request = model.preparePermanentDelete(
            QVariantList { findRow(model, QStringLiteral("B.txt")) });
        const QString token = request.value(QStringLiteral("token")).toString();
        QVERIFY(!token.isEmpty());
        QCOMPARE(request.value(QStringLiteral("names")).toList(), QVariantList { QStringLiteral("B.txt") });

        // Simulate asynchronous directory churn while the confirmation is open:
        // A sorts before B, so the original row 0 no longer identifies B.
        writeFile(temp.filePath(QStringLiteral("A.txt")), "must-survive");
        model.reload();
        QTRY_COMPARE_WITH_TIMEOUT(findRow(model, QStringLiteral("A.txt")), 0, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("B.txt")) > 0, 5000);

        model.confirmPermanentDelete(token);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Permanently deleted B.txt"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!QFileInfo::exists(temp.filePath(QStringLiteral("B.txt"))), 5000);
        QVERIFY(QFileInfo::exists(temp.filePath(QStringLiteral("A.txt"))));
        QCOMPARE(QFile(temp.filePath(QStringLiteral("A.txt"))).size(), 12);
    }

    void permanentDeleteFailsClosedWhenTargetChanges()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath(QStringLiteral("removed.txt")), "removed");
        writeFile(temp.filePath(QStringLiteral("replace.txt")), "original");
        writeFile(temp.filePath(QStringLiteral("sentinel.txt")), "safe");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("removed.txt")) >= 0, 5000);

        const QVariantMap removedRequest = model.preparePermanentDelete(
            QVariantList { findRow(model, QStringLiteral("removed.txt")) });
        QVERIFY(QFile::remove(temp.filePath(QStringLiteral("removed.txt"))));
        model.confirmPermanentDelete(removedRequest.value(QStringLiteral("token")).toString());
        QCOMPARE(
            model.operationMessage(),
            QStringLiteral("A permanent-delete target changed or is no longer available. Review the selection and try again."));
        QVERIFY(QFileInfo::exists(temp.filePath(QStringLiteral("sentinel.txt"))));

        model.reload();
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("replace.txt")) >= 0, 5000);
        const QVariantMap replacedRequest = model.preparePermanentDelete(
            QVariantList { findRow(model, QStringLiteral("replace.txt")) });

        // Keep the original inode alive at another pathname so replacement at
        // the confirmed pathname is guaranteed to have a different identity.
        const QString originalHeld = temp.filePath(QStringLiteral("replace-original-held.txt"));
        QVERIFY(QFile::rename(temp.filePath(QStringLiteral("replace.txt")), originalHeld));
        writeFile(temp.filePath(QStringLiteral("replace.txt")), "replacement-must-survive");

        model.confirmPermanentDelete(replacedRequest.value(QStringLiteral("token")).toString());
        QCOMPARE(
            model.operationMessage(),
            QStringLiteral("A permanent-delete target changed or is no longer available. Review the selection and try again."));
        QVERIFY(QFileInfo::exists(temp.filePath(QStringLiteral("replace.txt"))));
        QCOMPARE(QFile(temp.filePath(QStringLiteral("replace.txt"))).size(), 24);
        QVERIFY(QFileInfo::exists(originalHeld));
        QVERIFY(QFileInfo::exists(temp.filePath(QStringLiteral("sentinel.txt"))));
    }

    void permanentDeleteSurvivesResortNavigationAndMultiSelection()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString first = temp.filePath(QStringLiteral("first"));
        const QString other = temp.filePath(QStringLiteral("other"));
        QVERIFY(QDir().mkpath(first));
        QVERIFY(QDir().mkpath(other));
        writeFile(first + QStringLiteral("/B.txt"), "b");
        writeFile(first + QStringLiteral("/C.txt"), "c");
        writeFile(other + QStringLiteral("/safe.txt"), "safe");

        MahoDirectoryModel model;
        openAndSettle(model, first);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("B.txt")) >= 0, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("C.txt")) >= 0, 5000);

        const QVariantMap request = model.preparePermanentDelete(QVariantList {
            findRow(model, QStringLiteral("B.txt")),
            findRow(model, QStringLiteral("C.txt")),
        });
        const QString token = request.value(QStringLiteral("token")).toString();
        QCOMPARE(request.value(QStringLiteral("count")).toInt(), 2);
        QVERIFY(!token.isEmpty());

        model.setSortDescending(true);
        writeFile(first + QStringLiteral("/A.txt"), "safe-a");
        model.reload();
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("A.txt")) >= 0, 5000);
        openAndSettle(model, other);

        model.confirmPermanentDelete(token);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Permanently deleted 2 items"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!QFileInfo::exists(first + QStringLiteral("/B.txt")), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(!QFileInfo::exists(first + QStringLiteral("/C.txt")), 5000);
        QVERIFY(QFileInfo::exists(first + QStringLiteral("/A.txt")));
        QVERIFY(QFileInfo::exists(other + QStringLiteral("/safe.txt")));
    }

    void duplicatesMultipleSelectedItemsWithoutOverwrite()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath(QStringLiteral("one.txt")), "one");
        writeFile(temp.filePath(QStringLiteral("two.txt")), "two");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("one.txt")) >= 0, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("two.txt")) >= 0, 5000);

        const int before = QDir(temp.path()).entryList(
            QDir::Files | QDir::NoDotAndDotDot).size();
        model.duplicateRows(QVariantList {
            findRow(model, QStringLiteral("one.txt")),
            findRow(model, QStringLiteral("two.txt")),
        });
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Duplicated 2 items"), 5000);
        QTRY_COMPARE_WITH_TIMEOUT(
            QDir(temp.path()).entryList(QDir::Files | QDir::NoDotAndDotDot).size(),
            before + 2,
            5000);
        QCOMPARE(QFile(temp.filePath(QStringLiteral("one.txt"))).size(), 3);
        QCOMPARE(QFile(temp.filePath(QStringLiteral("two.txt"))).size(), 3);
    }

    void duplicateSearchResultStaysBesideSource()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        const QString nested = temp.filePath(QStringLiteral("nested"));
        const QString other = temp.filePath(QStringLiteral("other"));
        QVERIFY(QDir().mkpath(nested));
        QVERIFY(QDir().mkpath(other));
        writeFile(nested + QStringLiteral("/needle.txt"), "nested");
        writeFile(other + QStringLiteral("/needle-other.txt"), "other");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        model.setSearchQuery(QStringLiteral("needle.txt"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(), 5000);
        const QUrl nestedNeedle = dirUrl(nested + QStringLiteral("/needle.txt"));
        QTRY_VERIFY_WITH_TIMEOUT(findRowByUrl(model, nestedNeedle) >= 0, 5000);

        model.duplicateIndex(findRowByUrl(model, nestedNeedle));
        QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(nested + QStringLiteral("/needle copy.txt")), 5000);
        QVERIFY(!QFileInfo::exists(temp.filePath(QStringLiteral("needle copy.txt"))));

        model.setSearchQuery(QStringLiteral("needle"));
        QTRY_VERIFY_WITH_TIMEOUT(!model.loading(), 5000);
        const QUrl otherNeedle = dirUrl(other + QStringLiteral("/needle-other.txt"));
        QTRY_VERIFY_WITH_TIMEOUT(findRowByUrl(model, nestedNeedle) >= 0, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(findRowByUrl(model, otherNeedle) >= 0, 5000);
        model.duplicateRows(QVariantList {
            findRowByUrl(model, nestedNeedle),
            findRowByUrl(model, otherNeedle),
        });
        QCOMPARE(
            model.operationMessage(),
            QStringLiteral("Duplicate the selected items separately when they come from different folders."));
        QVERIFY(!QFileInfo::exists(other + QStringLiteral("/needle-other copy.txt")));
    }

    void sortingAndPropertiesAreTruthful()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath(QStringLiteral("small.txt")), "x");
        writeFile(temp.filePath(QStringLiteral("large.txt")), "123456789");
        QVERIFY(QDir().mkpath(temp.filePath(QStringLiteral("folder"))));
        writeFile(temp.filePath(QStringLiteral("folder/inside.txt")), "contents");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("small.txt")) >= 0, 5000);

        model.setSortKey(QStringLiteral("size"));
        model.setSortDescending(true);
        const int largeRow = findRow(model, QStringLiteral("large.txt"));
        const int smallRow = findRow(model, QStringLiteral("small.txt"));
        QVERIFY(largeRow >= 0);
        QVERIFY(smallRow >= 0);
        QVERIFY(largeRow < smallRow);

        const QString fileDetails = model.propertiesText(largeRow);
        QVERIFY(fileDetails.contains(QStringLiteral("Name: large.txt")));
        QVERIFY(fileDetails.contains(QStringLiteral("Type:")));
        QVERIFY(fileDetails.contains(QStringLiteral("MIME:")));
        QVERIFY(fileDetails.contains(QStringLiteral("Size:")));
        QVERIFY(fileDetails.contains(QStringLiteral("Modified:")));
        QVERIFY(fileDetails.contains(QStringLiteral("Location:")));

        QSignalSpy propertiesSpy(&model, &MahoDirectoryModel::propertiesReady);
        model.requestProperties(findRow(model, QStringLiteral("folder")));
        QTRY_VERIFY_WITH_TIMEOUT(propertiesSpy.count() >= 2, 5000);
        const QList<QVariant> finalProperties = propertiesSpy.at(propertiesSpy.count() - 1);
        const QString folderDetails = finalProperties.at(0).toString();
        QVERIFY(folderDetails.contains(QStringLiteral("Size:")));
        QVERIFY(!folderDetails.contains(QStringLiteral("Calculating")));
        QVERIFY(folderDetails.contains(QStringLiteral("Contents: 1 file")));
    }

    void openWithDetailsExposeAuthoritativeApplicationIdentity()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        writeFile(temp.filePath(QStringLiteral("sample.txt")), "open-with");

        MahoDirectoryModel model;
        openAndSettle(model, temp.path());
        QTRY_VERIFY_WITH_TIMEOUT(findRow(model, QStringLiteral("sample.txt")) >= 0, 5000);

        const QVariantMap details = model.openWithDetails(findRow(model, QStringLiteral("sample.txt")));
        QCOMPARE(details.value(QStringLiteral("name")).toString(), QStringLiteral("sample.txt"));
        QCOMPARE(details.value(QStringLiteral("url")).toUrl(), QUrl::fromLocalFile(temp.filePath(QStringLiteral("sample.txt"))));
        QVERIFY(!details.value(QStringLiteral("mimeType")).toString().isEmpty());
        QVERIFY(details.contains(QStringLiteral("applications")));

        const QVariantList applications = details.value(QStringLiteral("applications")).toList();
        for (const QVariant &value : applications) {
            const QVariantMap app = value.toMap();
            QVERIFY(!app.value(QStringLiteral("name")).toString().isEmpty());
            QVERIFY(!app.value(QStringLiteral("storageId")).toString().isEmpty());
            QVERIFY(app.contains(QStringLiteral("isDefault")));
        }
    }

    void staleCurrentDirectoryFailsMutations()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());

        const QString current = temp.filePath(QStringLiteral("stale-current"));
        QVERIFY(QDir().mkpath(current));

        MahoDirectoryModel model;
        openAndSettle(model, current);
        QVERIFY(model.canMutateCurrentDirectory());

        QVERIFY(QDir().rmdir(current));
        QVERIFY(!model.canMutateCurrentDirectory());
        model.createFile(QStringLiteral("blocked.txt"));
        QCOMPARE(model.operationMessage(), QStringLiteral("Create items from a writable local folder."));
        QVERIFY(!QFileInfo::exists(current + QStringLiteral("/blocked.txt")));
    }

    void validatesRealFolderDestinations()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());

        const QString src = temp.filePath(QStringLiteral("src"));
        const QString dest = temp.filePath(QStringLiteral("dest"));
        const QString folder = src + QStringLiteral("/folder");
        const QString child = folder + QStringLiteral("/child");
        QVERIFY(QDir().mkpath(child));
        QVERIFY(QDir().mkpath(dest));

        const QString first = src + QStringLiteral("/a.txt");
        const QString second = src + QStringLiteral("/b.txt");
        writeFile(first);
        writeFile(second);

        MahoDirectoryModel model;
        QVERIFY(model.canDropUrlsTo(urls({dirUrl(first)}), dirUrl(dest)));
        QVERIFY(model.canDropUrlsTo(urls({dirUrl(folder)}), dirUrl(dest)));
        QVERIFY(model.canDropUrlsTo(urls({dirUrl(first), dirUrl(second)}), dirUrl(dest)));

        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(folder)}), dirUrl(folder)));
        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(folder)}), dirUrl(child)));
        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(QStringLiteral("/"))}), dirUrl(child)));

        const QString alias = src + QStringLiteral("/folder-alias");
        QVERIFY(QFile::link(folder, alias));
        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(alias)}), dirUrl(child)));
        QVERIFY(!model.canDropUrlsTo(
            urls({dirUrl(folder + QStringLiteral("/../folder"))}), dirUrl(folder)));

        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(first)}), dirUrl(src)));
        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(first)}), QUrl(QStringLiteral("https://example.invalid/"))));

        const QString locked = temp.filePath(QStringLiteral("locked-dest"));
        QVERIFY(QDir().mkdir(locked));
        QVERIFY(QFile::setPermissions(
            locked,
            QFileDevice::ReadOwner | QFileDevice::ExeOwner));
        QVERIFY(!model.canDropUrlsTo(urls({dirUrl(first)}), dirUrl(locked)));
        QVERIFY(QFile::setPermissions(
            locked,
            QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner));
    }

    void targetSideDragDefaultsRespectFilesystemIdentity()
    {
        QTemporaryDir source;
        QVERIFY(source.isValid());
        QTemporaryDir sameFilesystemDestination;
        QVERIFY(sameFilesystemDestination.isValid());
        QTemporaryDir differentFilesystemDestination(
            QStringLiteral("/dev/shm/maho-files-crossfs-XXXXXX"));
        QVERIFY2(differentFilesystemDestination.isValid(), "A writable /dev/shm is required for the cross-filesystem regression test.");

        const QString sourcePath = source.filePath(QStringLiteral("drag.txt"));
        writeFile(sourcePath, "drag-payload");
        const QVariantList payload = urls({dirUrl(sourcePath)});
        const int supported = Qt::CopyAction | Qt::MoveAction;

        struct stat sourceFs {};
        struct stat crossFs {};
        const QByteArray sourceDirBytes = QFile::encodeName(source.path());
        const QByteArray crossDirBytes = QFile::encodeName(differentFilesystemDestination.path());
        QCOMPARE(::stat(sourceDirBytes.constData(), &sourceFs), 0);
        QCOMPARE(::stat(crossDirBytes.constData(), &crossFs), 0);
        QVERIFY2(sourceFs.st_dev != crossFs.st_dev, "/tmp and /dev/shm unexpectedly resolve to the same filesystem device.");

        MahoDirectoryModel model;
        openAndSettle(model, source.path());

        QCOMPARE(
            model.preferredDropAction(
                payload, dirUrl(sameFilesystemDestination.path()), supported, true),
            static_cast<int>(Qt::MoveAction));
        QCOMPARE(
            model.preferredDropAction(
                payload, dirUrl(sameFilesystemDestination.path()), supported, false),
            static_cast<int>(Qt::CopyAction));

        const QString sameSourcePath = source.filePath(QStringLiteral("same-device.txt"));
        writeFile(sameSourcePath, "same-device");
        const QVariantList samePayload = urls({dirUrl(sameSourcePath)});
        const int sameAction = model.preferredDropAction(
            samePayload, dirUrl(sameFilesystemDestination.path()), supported, true);
        QCOMPARE(sameAction, static_cast<int>(Qt::MoveAction));
        model.dropUrls(samePayload, dirUrl(sameFilesystemDestination.path()), sameAction);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Moved here"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(
            QFileInfo::exists(sameFilesystemDestination.filePath(QStringLiteral("same-device.txt"))),
            5000);
        QVERIFY(!QFileInfo::exists(sameSourcePath));
        QCOMPARE(
            model.preferredDropAction(
                payload, dirUrl(differentFilesystemDestination.path()), supported, true),
            static_cast<int>(Qt::CopyAction));

        const int crossAction = model.preferredDropAction(
            payload, dirUrl(differentFilesystemDestination.path()), supported, true);
        model.dropUrls(payload, dirUrl(differentFilesystemDestination.path()), crossAction);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Copied here"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(
            QFileInfo::exists(differentFilesystemDestination.filePath(QStringLiteral("drag.txt"))),
            5000);
        QVERIFY(QFileInfo::exists(sourcePath));
        QCOMPARE(QFile(sourcePath).size(), 12);
    }

    void executesCopyMoveAndMultiMoveThroughKio()
    {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());

        const QString current = temp.filePath(QStringLiteral("current"));
        const QString source = temp.filePath(QStringLiteral("source"));
        const QString moveDest = temp.filePath(QStringLiteral("move-dest"));
        const QString copyDest = temp.filePath(QStringLiteral("copy-dest"));
        const QString multiDest = temp.filePath(QStringLiteral("multi-dest"));
        QVERIFY(QDir().mkpath(current));
        QVERIFY(QDir().mkpath(source));
        QVERIFY(QDir().mkpath(moveDest));
        QVERIFY(QDir().mkpath(copyDest));
        QVERIFY(QDir().mkpath(multiDest));

        MahoDirectoryModel model;
        openAndSettle(model, current);

        const QString moveFile = source + QStringLiteral("/move.txt");
        writeFile(moveFile, "move");
        model.dropUrls(urls({dirUrl(moveFile)}), dirUrl(moveDest), Qt::MoveAction);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Moved here"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(QFileInfo::exists(moveDest + QStringLiteral("/move.txt")), 5000);
        QVERIFY(!QFileInfo::exists(moveFile));

        const QString copyFolder = source + QStringLiteral("/copy-folder");
        QVERIFY(QDir().mkpath(copyFolder));
        writeFile(copyFolder + QStringLiteral("/inside.txt"), "copy");
        model.dropUrls(urls({dirUrl(copyFolder)}), dirUrl(copyDest), Qt::CopyAction);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Copied here"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(
            QFileInfo::exists(copyDest + QStringLiteral("/copy-folder/inside.txt")), 5000);
        QVERIFY(QFileInfo::exists(copyFolder + QStringLiteral("/inside.txt")));

        const QString multiA = source + QStringLiteral("/multi-a.txt");
        const QString multiB = source + QStringLiteral("/multi-b.txt");
        writeFile(multiA, "a");
        writeFile(multiB, "b");
        model.dropUrls(
            urls({dirUrl(multiA), dirUrl(multiB)}),
            dirUrl(multiDest),
            Qt::MoveAction);
        QTRY_COMPARE_WITH_TIMEOUT(model.operationMessage(), QStringLiteral("Moved here"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(
            QFileInfo::exists(multiDest + QStringLiteral("/multi-a.txt"))
                && QFileInfo::exists(multiDest + QStringLiteral("/multi-b.txt")),
            5000);
        QVERIFY(!QFileInfo::exists(multiA));
        QVERIFY(!QFileInfo::exists(multiB));
    }
};

QTEST_MAIN(MahoDirectoryModelTest)
#include "MahoDirectoryModelTest.moc"
