#if (defined(MEMORY_TEST) || defined(REDARCH_TEST_ONLY_SOCKET)) && !defined(main)
#error Test transport must not be used by the login executable
#endif
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QLocalSocket>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>
#include <QProcess>
#include <QFile>
#include <QDir>
#include <QWindow>
#include <cstring>
#include <sys/resource.h>
#include <unistd.h>
#include <QKeyEvent>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <cerrno>
#include "secret.h"

// One outstanding request. The server may split a frame over several reads.
class Login : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool preview READ demo CONSTANT)
    Q_PROPERTY(bool paused READ isPaused NOTIFY pauseChanged)
    Q_PROPERTY(bool caps READ caps NOTIFY leds)
    enum State { User, Connecting, Creating, Question, Answering, Starting, Cancelling };
    State state = User;
    bool mock, capsOn = false;
    QString user, failure;
#ifdef MEMORY_TEST
    MemorySocket socket;
#else
    QLocalSocket socket;
#endif
    QByteArray buffer;
    QTimer watchdog, ledTimer;

    SecretFrame secret;
    bool paused = false;

    bool trustedPeer() const {
#ifdef REDARCH_TEST_ONLY_SOCKET
        return true; // Only the standalone test with its private server.
#else
        ucred peer{};
        socklen_t len = sizeof(peer);
        return getsockopt(socket.socketDescriptor(),SOL_SOCKET,SO_PEERCRED,&peer,&len)==0
            && len==sizeof(peer) && peer.uid==0 && peer.pid>0;
#endif
    }
    void reset(const QString &reason) {
        if (state == User) { emit prompt("Имя пользователя", false, reason); return; }
        secret.clear();
        paused = true; emit pauseChanged();
        state = User;
        watchdog.stop();
        socket.abort();
        buffer.clear();
        user.clear();
        emit prompt("Продолжить · Enter", false, reason);
    }
    void send(State next, QJsonObject msg) {
        state = next;
        QByteArray body = QJsonDocument(msg).toJson(QJsonDocument::Compact);
        quint32 size = body.size();
        watchdog.start(60000);
        if (socket.write(reinterpret_cast<const char*>(&size), 4) != 4 ||
            socket.write(body) != body.size()) reset("Ошибка связи с greetd · F2 для выхода");
        body.fill(0);
    }
    void cancel(QString reason) {
        secret.clear();
        failure = reason;
        send(Cancelling, {{"type","cancel_session"}});
    }
    void receive() {
        if (state == User) return;
        buffer += socket.readAll();
        if (buffer.size() < 4) return;
        quint32 n;
        std::memcpy(&n, buffer.constData(), 4);
        if (!n || n > 1024*1024) return reset("Некорректный ответ greetd");
        if (buffer.size() < 4+n) return;
        if (buffer.size()!=4+n) return reset("Лишние данные greetd");
        QJsonParseError err;
        auto doc = QJsonDocument::fromJson(buffer.mid(4,n),&err);
        if (err.error != QJsonParseError::NoError || !doc.isObject())
            return reset("Некорректный JSON");
        const auto obj = doc.object();
        buffer.remove(0,4+n);
        watchdog.stop();
        const auto type = obj.value("type").toString();
        if (state == Cancelling) return reset(failure);
        if (type == "error") {
            cancel(obj.value("error_type").toString() == "auth_error"
                   ? "Вход отклонён. Проверь данные и раскладку."
                   : "Ошибка сеанса greetd · F2 для текстового входа");
        } else if (type == "auth_message" && (state == Creating || state == Answering)) {
            const auto kind = obj.value("auth_message_type").toString();
            if (!obj.value("auth_message").isString()) return reset("Некорректный запрос PAM");
            if (kind == "info" || kind == "error") {
                emit notice(kind=="info" ? "Сообщение PAM" : "Проверка PAM не пройдена");
                send(Answering, {{"type","post_auth_message_response"},{"response",QJsonValue::Null}});
            } else if (kind == "secret" || kind == "visible") {
                state = Question;
                secret.clear();
                emit prompt(kind=="secret" ? "Пароль или код PAM" : "Ответ PAM", true, "");
            } else cancel("Неизвестный запрос PAM");
        } else if (type == "success" && (state == Creating || state == Answering)) {
            send(Starting, {{"type","start_session"},{"cmd",QJsonArray{"/usr/bin/start-hyprland"}},
                            {"env",QJsonArray{}}});
        } else if (type == "success" && state == Starting) {
            emit accepted();
        } else reset("Неожиданный ответ greetd");
    }
public:
    explicit Login(bool preview) : mock(preview) {
        watchdog.setSingleShot(true);
        connect(&watchdog,&QTimer::timeout,this,[this]{ reset("Истекло время ожидания"); });
        connect(&socket,&QLocalSocket::connected,this,[this]{
            if (!trustedPeer()) return reset("Не удалось проверить сокет greetd");
            send(Creating, {{"type","create_session"},{"username",user}});
        });
        socket.setReadBufferSize(1024*1024+4);
        connect(&socket,&QLocalSocket::disconnected,this,[this]{
            if (state!=User) reset("Соединение закрыто");
        });
        connect(&socket,&QLocalSocket::readyRead,this,&Login::receive);
        connect(&socket,&QLocalSocket::errorOccurred,this,[this]{
            if (state != User) reset("Нет связи с greetd · F2 для текстового входа");
        });
        connect(&ledTimer,&QTimer::timeout,this,[this]{
            bool on = false;
            QDir ledsDir("/sys/class/leds");
            for (const auto &name: ledsDir.entryList({"*::capslock"},QDir::Dirs)) {
                QFile f(ledsDir.filePath(name+"/brightness"));
                if (f.open(QIODevice::ReadOnly) && f.readAll().trimmed().toInt()) on = true;
            }
            if (on != capsOn) { capsOn = on; emit leds(); }
        });
        ledTimer.start(1000);
    }

    ~Login() override {
    QObject::disconnect(&socket, nullptr, this, nullptr);

    watchdog.stop();
    ledTimer.stop();

    state = User;
    secret.clear();
    socket.abort();
}

    bool demo() const { return mock; }
    bool caps() const { return capsOn; }
    bool isPaused() const { return paused; }
    bool protectedMemory() const { return secret.ready(); }
    bool eventFilter(QObject *target, QEvent *e) override {
        if (!qobject_cast<QWindow*>(target)) return false;
        if (state == Question && e->type()==QEvent::WindowDeactivate) {
            emit waiting(); back(); return false;
        }
        if (state==User && !paused) return false;
        if (e->type()==QEvent::InputMethod || e->type()==QEvent::KeyRelease) return true;
        if (e->type()!=QEvent::KeyPress && e->type()!=QEvent::ShortcutOverride) return false;
        auto *key=static_cast<QKeyEvent*>(e);
        if (key->key()==Qt::Key_F2 || key->key()==Qt::Key_F3 || key->key()==Qt::Key_Escape)
            return false;
        if (e->type()==QEvent::ShortcutOverride) { e->accept(); return true; }
        if (state!=Question && !paused) return true;
        if (key->key()==Qt::Key_Return || key->key()==Qt::Key_Enter) {
            if (!key->isAutoRepeat()) confirm();
            return true;
        }
        if (paused || (key->modifiers() & (Qt::ControlModifier | Qt::MetaModifier))) return true;
        if (key->key()==Qt::Key_Backspace) secret.erase();
        else if (!secret.append(key->text())) { reset("Недопустимый ввод или превышен лимит"); return true; }
        emit edited(!secret.empty());
        return true;
    }
    Q_INVOKABLE void confirm() {
        if (paused) {
            paused=false; emit pauseChanged();
            emit prompt("Имя пользователя",false,"");
            return;
        }
        if (state!=Question) return;
        if (mock) return reset("Предпросмотр · вход отключён");
        state=Answering;
        emit waiting();
        watchdog.start(60000);
        const bool ok=secret.transmit([this](const char *p,int n){
#ifdef MEMORY_TEST
            return socket.write(p,n)==n;
#else
            if (socket.bytesToWrite()!=0 || !trustedPeer()) return false;
            ssize_t sent;
            do {
                sent=::send(socket.socketDescriptor(),p,n,MSG_NOSIGNAL|MSG_DONTWAIT);
            } while (sent<0 && errno==EINTR);
            return sent==n; // Never retry a partial frame on another connection.
#endif
        });
        if (!ok) reset("Ошибка отправки ответа");
    }
    Q_INVOKABLE void submit(QString input) {
        if (paused) { confirm(); return; }
        if (state == User) {
            user = input.trimmed();
            if (user.isEmpty()) return reset("Введи имя пользователя");
            if (mock) {
                state = Question;
                emit prompt("Тестовый пароль",true,"Только тестовые данные");
                return;
            }
            state = Connecting;
            watchdog.start(8000);
            socket.connectToServer(qEnvironmentVariable("GREETD_SOCK"));
        }
    }
    Q_INVOKABLE void back() {
        if (paused) { confirm(); return; }
        if (state == Question && !mock) cancel("");
        else if (state == User || mock) reset("");
    }
    Q_INVOKABLE void fallback() { if (state != Starting) QCoreApplication::exit(2); }
    Q_INVOKABLE bool layout(int index) {
        return mock || QProcess::execute("/usr/bin/swaymsg",{"input","type:keyboard",
                        "xkb_switch_layout",QString::number(index == 1 ? 1 : 0)}) == 0;
    }
    Q_INVOKABLE void power(QString action) {
        if (mock || state != User || (action!="poweroff" && action!="reboot" && action!="suspend")) return;
        auto p = new QProcess(this);
        connect(p,&QProcess::finished,this,[this,p](int code){
            if (code) emit notice("Действие недоступно · проверь права logind");
            p->deleteLater();
        });
        p->start("/usr/bin/systemctl",{"--no-ask-password",action});
    }
signals:
    void prompt(QString label, bool secret, QString message);
    void notice(QString message);
    void accepted();
    void leds();
    void pauseChanged();
    void edited(bool filled);
    void waiting();
};

int main(int argc, char **argv) {
    // Reject Qt argument injection and privileged launches before Qt starts.
    bool live = argc==2 && !std::strcmp(argv[1],"--live");
    if (argc!=1 && !live && !(argc==2 && (!std::strcmp(argv[1],"--preview")
        || !std::strcmp(argv[1],"--snapshot")))) return 2;
    if (live && (!getuid() || getuid()!=geteuid() || getgid()!=getegid()
                 || qEnvironmentVariableIsEmpty("GREETD_SOCK"))) return 2;
    rlimit limit{0,0};
    if (setrlimit(RLIMIT_CORE,&limit) || prctl(PR_SET_DUMPABLE,0L,0L,0L,0L)) return 2;
    QGuiApplication app(argc,argv);
    app.setApplicationName("redarch-greeter");
    if (prctl(PR_GET_DUMPABLE,0L,0L,0L,0L)!=0) return 2;
    if (live && app.platformName()!="wayland") return 2;
    Login login(!live);
    if (!login.protectedMemory()) return 2;
    app.installEventFilter(&login);
    QQmlApplicationEngine engine;
    auto wallpaper = live ? QString("/usr/local/share/redarch-greeter/wallpaper.png")
        : QDir(QCoreApplication::applicationDirPath()).absoluteFilePath("../../../.config/hypr/wallpaper.png");
    engine.rootContext()->setContextProperty("auth",&login);
    engine.rootContext()->setContextProperty("wallpaper",QUrl::fromLocalFile(wallpaper));
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty()) return 2;
    auto window = qobject_cast<QWindow*>(engine.rootObjects().first());
    if (!window) return 2;
    QObject::connect(&login,&Login::accepted,&app,[]{ QCoreApplication::exit(10); });
    return app.exec();
}
#include "main.moc"
