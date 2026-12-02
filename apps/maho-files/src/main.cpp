#include "MahoDirectoryModel.h"
#include "MahoPalette.h"
#include "MahoPlacesController.h"

#include <QApplication>
#include <QCommandLineParser>
#include <QCommandLineOption>
#include <QFileInfo>
#include <QDir>
#include <QSettings>
#include <QIcon>
#include <QImage>
#include <QPainter>
#include <QPainterPath>
#include <QLinearGradient>
#include <QPixmap>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QQuickStyle>
#include <QTimer>
#include <QUrl>
#ifdef MAHO_FILES_TEST_HARNESS
#include <QTest>
#include <QQuickWindow>
#include <QQuickItem>
#include <QTemporaryDir>
#include <QFile>
#include <QElapsedTimer>
#endif

#include <KFilePlacesModel>

#include <cstring>
#include <iostream>

#ifndef MAHO_FILES_SOURCE_FINGERPRINT
#error "Maho Files must be built with an embedded source fingerprint"
#endif

[[gnu::used]] static constexpr char kMahoFilesArtifactProvenance[] =
    "MAHO_FILES_SOURCE_FINGERPRINT=" MAHO_FILES_SOURCE_FINGERPRINT;

class ThemeIconProvider final : public QQuickImageProvider
{
public:
    explicit ThemeIconProvider(MahoPalette *palette)
        : QQuickImageProvider(QQuickImageProvider::Pixmap)
        , m_palette(palette)
    {
    }

    QPixmap requestPixmap(const QString &id, QSize *size, const QSize &requestedSize) override
    {
        const QString decoded = QUrl::fromPercentEncoding(id.toUtf8());
        QIcon icon;

        if (QFileInfo::exists(decoded))
            icon = QIcon(decoded);
        else
            icon = QIcon::fromTheme(decoded);

        if (icon.isNull())
            icon = QIcon::fromTheme(QStringLiteral("unknown"));

        QSize target = requestedSize.isValid() ? requestedSize : QSize(64, 64);
        if (target.width() <= 0)
            target.setWidth(64);
        if (target.height() <= 0)
            target.setHeight(64);

        QPixmap pixmap;
        if (decoded == QStringLiteral("maho-open-with"))
            pixmap = renderOpenWith(target, m_palette ? m_palette->foreground() : QColor(Qt::white));
        else if (decoded.startsWith(QStringLiteral("maho-type-")))
            pixmap = renderFileType(decoded.mid(10), target);
        else if (m_palette && shouldTintUiIcon(decoded))
            pixmap = renderUiIcon(icon, target, m_palette->foreground());
        else
            pixmap = renderArtwork(icon, target);

        if (size)
            *size = pixmap.size();
        return pixmap;
    }

private:
    static QPixmap renderOpenWith(const QSize &target, const QColor &foreground)
    {
        const QSize hi = multipliedSize(target, 2);
        QPixmap result(hi);
        result.fill(Qt::transparent);
        QPainter p(&result);
        p.setRenderHint(QPainter::Antialiasing);
        const qreal scale = qMin(hi.width(), hi.height()) / 24.0;
        p.translate((hi.width() - 24 * scale) / 2, (hi.height() - 24 * scale) / 2);
        p.scale(scale, scale);
        p.setPen(QPen(foreground, 1.8, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p.setBrush(Qt::NoBrush);
        // Application window with an outward arrow, not a tinted solid theme icon.
        QPainterPath window;
        window.moveTo(12, 4);
        window.lineTo(5.5, 4);
        window.quadTo(3, 4, 3, 6.5);
        window.lineTo(3, 18.5);
        window.quadTo(3, 21, 5.5, 21);
        window.lineTo(17.5, 21);
        window.quadTo(20, 21, 20, 18.5);
        window.lineTo(20, 12);
        p.drawPath(window);
        p.drawLine(QPointF(10, 14), QPointF(21, 3));
        p.drawPolyline(QPolygonF{QPointF(15, 3), QPointF(21, 3), QPointF(21, 9)});
        p.end();
        return result.scaled(target, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }

    static QPixmap renderFileType(const QString &kind, const QSize &target)
    {
        // A single document silhouette, subtle paper shading and readable
        // semantic glyphs. Keep real application and folder artwork untouched.
        const QSize hi=multipliedSize(target,2);
        QPixmap result(hi); result.fill(Qt::transparent);
        QPainter p(&result); p.setRenderHint(QPainter::Antialiasing);
        const qreal scale=qMin(hi.width(),hi.height())/64.0;
        p.translate((hi.width()-64*scale)/2,(hi.height()-64*scale)/2);
        p.scale(scale,scale);
        QColor tint("#8c99aa");
        if (kind=="pdf") tint=QColor("#c46b68");
        else if (kind=="audio") tint=QColor("#a08bc9");
        else if (kind=="video") tint=QColor("#6b9cb7");
        else if (kind=="image") tint=QColor("#76a69c");
        else if (kind=="archive") tint=QColor("#bc9b73");
        else if (kind=="code") tint=QColor("#7b9eb7");
        QPainterPath page;
        page.moveTo(15,4); page.lineTo(37,4); page.lineTo(53,20);
        page.lineTo(53,55); page.quadTo(53,60,48,60);
        page.lineTo(15,60); page.quadTo(10,60,10,55);
        page.lineTo(10,9); page.quadTo(10,4,15,4); page.closeSubpath();
        QLinearGradient paper(10,4,53,60);
        paper.setColorAt(0,tint.lighter(149)); paper.setColorAt(1,tint.darker(110));
        p.setPen(Qt::NoPen); p.setBrush(paper); p.drawPath(page);
        QPainterPath fold; fold.moveTo(37,4); fold.lineTo(37,16);
        fold.quadTo(37,20,41,20); fold.lineTo(53,20); fold.closeSubpath();
        p.setBrush(tint.lighter(170)); p.drawPath(fold);
        QColor ink("#263344"); ink.setAlpha(210);
        p.setPen(QPen(ink,2.6,Qt::SolidLine,Qt::RoundCap,Qt::RoundJoin));
        p.setBrush(Qt::NoBrush);
        if (kind=="pdf") {
            QFont font; font.setPixelSize(13); font.setWeight(QFont::DemiBold);
            p.setFont(font); p.drawText(QRectF(11,29,41,23),Qt::AlignCenter,"PDF");
        } else if (kind=="audio") {
            p.drawLine(QPointF(35,25),QPointF(35,43)); p.drawLine(QPointF(35,25),QPointF(44,29));
            p.setBrush(ink); p.drawEllipse(QRectF(25,39,10,7));
        } else if (kind=="video") {
            QPainterPath tri; tri.moveTo(27,28); tri.lineTo(41,36); tri.lineTo(27,44); tri.closeSubpath();
            p.setBrush(ink); p.drawPath(tri);
        } else if (kind=="archive") {
            for(int i=0;i<8;++i) p.drawLine(QPointF(30+(i%2)*3,14+i*4),QPointF(34+(i%2)*3,14+i*4));
            p.drawRoundedRect(QRectF(28,47,10,6),2,2);
        } else if (kind=="image") {
            p.drawRoundedRect(QRectF(19,28,25,20),3,3);
            p.drawEllipse(QRectF(25,32,4,4)); QPainterPath hills; hills.moveTo(20,45); hills.lineTo(29,38); hills.lineTo(34,43); hills.lineTo(39,36); hills.lineTo(44,43); p.drawPath(hills);
        } else if (kind=="code") {
            QPainterPath code; code.moveTo(27,30);code.lineTo(20,37);code.lineTo(27,44);code.moveTo(38,30);code.lineTo(45,37);code.lineTo(38,44);code.moveTo(35,28);code.lineTo(30,46);p.drawPath(code);
        } else {
            p.drawLine(QPointF(20,30),QPointF(43,30)); p.drawLine(QPointF(20,37),QPointF(43,37));p.drawLine(QPointF(20,44),QPointF(34,44));
        }
        p.end();
        return result.scaled(target,Qt::KeepAspectRatio,Qt::SmoothTransformation);
    }

    static QSize multipliedSize(const QSize &size, int factor)
    {
        return QSize(qMax(1, size.width() * factor),
                     qMax(1, size.height() * factor));
    }

    static QPixmap renderArtwork(const QIcon &icon, const QSize &target)
    {
        // Ask the icon engine for a larger source first. SVG themes render at the
        // larger size directly, while raster themes can select a denser asset.
        // The explicit high-quality downsample is sharper than letting several
        // layers independently stretch a small pixmap.
        const QSize sourceSize = multipliedSize(target, 2);
        const QPixmap source = icon.pixmap(sourceSize);
        if (source.isNull())
            return {};

        if (source.size() == target)
            return source;

        return source.scaled(target,
                             Qt::KeepAspectRatio,
                             Qt::SmoothTransformation);
    }

    static QRect visibleAlphaBounds(const QImage &image)
    {
        if (image.isNull())
            return {};

        int left = image.width();
        int top = image.height();
        int right = -1;
        int bottom = -1;

        for (int y = 0; y < image.height(); ++y) {
            const auto *scanline = reinterpret_cast<const QRgb *>(image.constScanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                // Ignore tiny antialiasing dust at the outer SVG viewport edge.
                if (qAlpha(scanline[x]) <= 10)
                    continue;

                left = qMin(left, x);
                top = qMin(top, y);
                right = qMax(right, x);
                bottom = qMax(bottom, y);
            }
        }

        if (right < left || bottom < top)
            return {};

        return QRect(QPoint(left, top), QPoint(right, bottom));
    }

    static QPixmap renderUiIcon(const QIcon &icon,
                                const QSize &target,
                                const QColor &foreground)
    {
        // UI icons need stronger optical normalization than file artwork. Theme
        // SVGs often contain large transparent viewBox padding which made a
        // nominal 17 px menu icon look like a 6–8 px speck. Render large, tint,
        // crop the transparent bounds, then place the unchanged shape into a
        // consistent optical box.
        const QSize sourceSize = multipliedSize(target, 4);
        QPixmap source = icon.pixmap(sourceSize);
        if (source.isNull())
            return {};

        QPixmap tinted(source.size());
        tinted.fill(Qt::transparent);

        {
            QPainter painter(&tinted);
            painter.setRenderHint(QPainter::Antialiasing, true);
            painter.setRenderHint(QPainter::SmoothPixmapTransform, true);
            painter.drawPixmap(0, 0, source);
            painter.setCompositionMode(QPainter::CompositionMode_SourceIn);

            QColor tint = foreground;
            tint.setAlphaF(0.96);
            painter.fillRect(tinted.rect(), tint);
        }

        const QImage image = tinted.toImage().convertToFormat(QImage::Format_ARGB32_Premultiplied);
        const QRect bounds = visibleAlphaBounds(image);
        if (bounds.isEmpty())
            return tinted.scaled(target,
                                 Qt::KeepAspectRatio,
                                 Qt::SmoothTransformation);

        const QPixmap cropped = QPixmap::fromImage(image.copy(bounds));

        // Leave a small, consistent optical inset. This keeps menu/sidebar
        // actions visually equal to the 20 px Maho toolbar glyphs without
        // changing the original icon silhouette.
        const QSize opticalBox(qMax(1, qRound(target.width() * 0.92)),
                               qMax(1, qRound(target.height() * 0.92)));
        const QPixmap scaled = cropped.scaled(opticalBox,
                                              Qt::KeepAspectRatio,
                                              Qt::SmoothTransformation);

        QPixmap normalized(target);
        normalized.fill(Qt::transparent);

        {
            QPainter painter(&normalized);
            painter.setRenderHint(QPainter::Antialiasing, true);
            painter.setRenderHint(QPainter::SmoothPixmapTransform, true);
            const QPoint origin((target.width() - scaled.width()) / 2,
                                (target.height() - scaled.height()) / 2);
            painter.drawPixmap(origin, scaled);
        }

        return normalized;
    }

    static bool shouldTintUiIcon(const QString &name)
    {
        if (name.startsWith(QStringLiteral("go-"))
            || name.startsWith(QStringLiteral("edit-"))
            || name.startsWith(QStringLiteral("view-"))) {
            return true;
        }

        if (name.contains(QStringLiteral("recent"), Qt::CaseInsensitive)
            || name.contains(QStringLiteral("timeline"), Qt::CaseInsensitive)
            || name.contains(QStringLiteral("calendar"), Qt::CaseInsensitive)) {
            return true;
        }

        return name == QStringLiteral("application-menu")
            || name == QStringLiteral("folder-new")
            || name == QStringLiteral("folder-open")
            || name == QStringLiteral("document-new")
            || name == QStringLiteral("document-open")
            || name == QStringLiteral("document-properties")
            || name == QStringLiteral("user-trash")
            || name == QStringLiteral("media-eject")
            || name == QStringLiteral("dialog-error")
            || name == QStringLiteral("tab-new")
            || name == QStringLiteral("window-close")
            || name == QStringLiteral("system-run");
    }

    MahoPalette *m_palette = nullptr;
};

int main(int argc, char *argv[])
{
    if (argc == 2 && std::strcmp(argv[1], "--source-fingerprint") == 0) {
        std::cout << MAHO_FILES_SOURCE_FINGERPRINT << '\n';
        return 0;
    }

    QCoreApplication::setOrganizationName(QStringLiteral("MahoOS"));
    QCoreApplication::setOrganizationDomain(QStringLiteral("maho.local"));
    QCoreApplication::setApplicationName(QStringLiteral("Maho Files"));
    QApplication::setDesktopFileName(QStringLiteral("io.maho.Files"));

    QApplication application(argc, argv);

    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Maho Files — native QML frontend over KDE KIO"));
    parser.addHelpOption();
    parser.addVersionOption();
    const QCommandLineOption shutdownTestOption(
        QStringLiteral("test-shutdown-after-load"),
        QStringLiteral("Exit after the initial model load for shutdown diagnostics."));
    parser.addOption(shutdownTestOption);
#ifdef MAHO_FILES_TEST_HARNESS
    const QCommandLineOption uiTestOption("test-ui-interactions","Exercise UI input against isolated disposable files.");
    parser.addOption(uiTestOption);
#endif
    parser.addPositionalArgument(QStringLiteral("location"), QStringLiteral("Folder or KIO URL to open."), QStringLiteral("[location]"));
    parser.process(application);

    MahoDirectoryModel directoryModel;
    MahoDirectoryModel secondaryModel(nullptr,true);
    MahoPalette palette;
    KFilePlacesModel placesModel;
    MahoPlacesController placesController(&placesModel, &directoryModel);

    const QStringList positional = parser.positionalArguments();
    bool sessionEnabled=!parser.isSet(shutdownTestOption);
#ifdef MAHO_FILES_TEST_HARNESS
    sessionEnabled=sessionEnabled&&!parser.isSet(uiTestOption);
#endif
    const bool restore=sessionEnabled&&(positional.isEmpty()||positional.constFirst()==QDir::homePath());
    QSettings session;
    if(restore) directoryModel.restoreSession(session.value("FilesSession/tabs").toList(),0);
    else if(!positional.isEmpty()) directoryModel.openLocation(positional.constFirst());
    if(restore) QObject::connect(&application,&QCoreApplication::aboutToQuit,&directoryModel,[&] {
        QSettings settings;settings.setValue("FilesSession/tabs",directoryModel.sessionTabs());settings.sync();
    });

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("mahoicons"), new ThemeIconProvider(&palette));
    engine.rootContext()->setContextProperty(QStringLiteral("directoryModel"), &directoryModel);
    engine.rootContext()->setContextProperty(QStringLiteral("secondaryModel"), &secondaryModel);
    engine.rootContext()->setContextProperty(QStringLiteral("placesModel"), &placesModel);
    engine.rootContext()->setContextProperty(QStringLiteral("placesController"), &placesController);
    engine.rootContext()->setContextProperty(QStringLiteral("mahoPalette"), &palette);

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &application, []() { QCoreApplication::exit(1); },
                     Qt::QueuedConnection);

    engine.loadFromModule(QStringLiteral("Maho.Files"), QStringLiteral("Main"));
#ifdef MAHO_FILES_TEST_HARNESS
    if (parser.isSet(uiTestOption)) {
        // No personal files are touched. CTest supplies isolated XDG paths.
        QTemporaryDir fixture;
        if (!fixture.isValid() || engine.rootObjects().isEmpty()) return 1;
        QFile file(fixture.filePath("sample.txt"));
        if (!file.open(QIODevice::WriteOnly) || file.write("fixture")!=7) return 1;
        file.close();
        auto *window=qobject_cast<QQuickWindow*>(engine.rootObjects().first());
        if (!window) return 1;
        window->setProperty("viewMode","grid");
        window->requestActivate();
        directoryModel.openUrl(QUrl::fromLocalFile(fixture.path()));
        const auto waitFor=[](auto predicate) {
            QElapsedTimer elapsed; elapsed.start();
            while (!predicate() && elapsed.elapsed()<5000) QTest::qWait(25);
            return predicate();
        };
        const auto check=[](bool ok,const char *what) {
            std::cout << (ok?"PASS ":"FAIL ") << what << std::endl;
            return ok;
        };
        if (!check(waitFor([&]{return !directoryModel.loading() && directoryModel.rowCount()==1;}),"fixture loaded")) return 1;
        QTest::qWait(100);
        auto *grid=window->findChild<QQuickItem*>("filesTestGrid");
        if (!grid) return 1;
        const QPoint pos=grid->mapToScene(QPointF(45,45)).toPoint();
        QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,pos);
        if (!check(waitFor([&]{return window->property("selectedCount").toInt()==1;}),"mouse selects grid item")) return 1;
        QTest::keyClick(window,Qt::Key_F2);
        if (!check(waitFor([&]{return window->property("modalActionOpen").toBool();}),"F2 opens rename")) return 1;
        QTest::keyClick(window,Qt::Key_A,Qt::ControlModifier);
        for (const auto ch : QStringLiteral("renamed.txt")) QTest::keyClick(window,ch.toLatin1());
        QTest::keyClick(window,Qt::Key_Return);
        if (!check(waitFor([&]{return !directoryModel.operationBusy() && QFileInfo::exists(fixture.filePath("renamed.txt"));}),"rename accepts full filename")) return 1;
        QTest::keyClick(window,Qt::Key_T,Qt::ControlModifier);
        if (!check(waitFor([&]{return directoryModel.tabs().size()==2;}),"Ctrl+T creates tab")) return 1;
        QTest::keyClick(window,Qt::Key_W,Qt::ControlModifier);
        if (!check(waitFor([&]{return directoryModel.tabs().size()==1;}),"Ctrl+W closes tab")) return 1;
        QTest::keyClick(window,Qt::Key_F,Qt::ControlModifier);
        if (!check(waitFor([&]{return window->property("searchVisible").toBool();}),"Ctrl+F opens search")) return 1;
        for (const auto ch : QStringLiteral("renamed")) QTest::keyClick(window,ch.toLatin1());
        if (!check(waitFor([&]{return directoryModel.searchQuery()=="renamed" && !directoryModel.loading() && directoryModel.rowCount()==1;}),"typing searches fixture")) return 1;
        QTest::keyClick(window,Qt::Key_Escape);
        if (!check(waitFor([&]{return directoryModel.searchQuery().isEmpty() && !window->property("searchVisible").toBool();}),"Escape exits search")) return 1;
        return 0;
    }
#endif
    if (parser.isSet(shutdownTestOption))
        QTimer::singleShot(350, &application, &QCoreApplication::quit);
    return application.exec();
}
