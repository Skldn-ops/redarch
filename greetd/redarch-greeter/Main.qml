import QtQuick
import QtQuick.Controls.Basic

Window {
    id: win
    width: 1200; height: 750
    minimumWidth: 540; minimumHeight: 420
    visibility: auth.preview ? Window.Windowed : Window.FullScreen
    title: "RedArch · Вход"
    color: "#16101e"
    property color accent: "#d3b9ff"
    property bool busy: false
    property bool challenge: false
    property bool filled: false
    property string question: ""
    property bool paused: false
    property string account: ""
    property string pending: ""
    property int lang: 0
    property date now: new Date()
    property string message: ""
    property string extra: ""
    property bool compact: height < 620
    property real unit: Math.max(0.78,Math.min(1.7,height/850,width/1140))
    Timer { interval: 1000; running: true; repeat: true; onTriggered: {
        const d = new Date()
        if (d.getMinutes() !== win.now.getMinutes()) win.now = d
    }}
    Timer {
        id: inactivity
        interval: 90000
        onTriggered: { if (!win.busy && !win.paused) win.reset() }
    }
    function send() {
        if (busy || pending.length) return
        busy = true
        message = ""; extra = ""
        if (challenge || paused) {
            filled = false
            auth.confirm()
            return
        }
        const username = field.text
        if (!challenge) account = username.trim()
        field.clear()
        auth.submit(username)
    }
    function reset() {
        pending = ""
        field.clear()
        if (!busy) { busy = true; auth.back() }
        field.forceActiveFocus()
    }
    function changeLayout() {
        if (auth.layout(1-lang)) lang = 1-lang
        else message = "Не удалось переключить раскладку"
        field.forceActiveFocus()
    }
    function powerAction(action) {
        if (busy || challenge) return
        if (auth.preview) { message = "Управление питанием доступно при входе"; return }
        if (pending === action) { pending = ""; auth.power(action) }
        else pending = action
        confirmTimer.restart()
    }
    Timer { id: confirmTimer; interval: 4000; onTriggered: win.pending = "" }
    Connections {
        target: auth
        function onPrompt(label, secret, hint) {
            win.busy = false
            inactivity.restart()
            win.challenge = secret
            win.paused = auth.paused
            win.filled = false
            win.question = label
            win.extra = ""
            if (!secret) win.account = ""
            field.placeholderText = label
            field.clear()
            field.forceActiveFocus()
            win.message = hint
            if (hint.length) shake.restart()
        }
        function onEdited(filled) { win.filled = filled; inactivity.restart() }
        function onWaiting() { win.busy = true; win.filled = false }
        function onNotice(message) { win.extra = message }
    }
    Shortcut { sequence: "F2"; onActivated: auth.fallback() }
    Shortcut { sequence: "F3"; onActivated: win.changeLayout() }
    Shortcut { sequence: "Escape"; onActivated: win.reset() }

    component LabelText: Text {
        color: "#f7f2ff"
        font.family: "Inter"
        font.pixelSize: 15
        textFormat: Text.PlainText
    }
    component Pill: Button {
        id: pill
        implicitHeight: 38
        implicitWidth: caption.implicitWidth + 32
        hoverEnabled: true
        contentItem: LabelText {
            id: caption
            text: pill.text
            color: pill.down ? "#17111e" : "#f7f2ff"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 14
        }
        background: Rectangle {
            radius: height/2
            color: pill.down ? win.accent : pill.hovered ? "#a6543d69" : "#99231b30"
            border.color: pill.visualFocus ? win.accent : "#40d7c2ef"
            Behavior on color { ColorAnimation { duration: 130 } }
        }
    }

    Item {
        id: scene
        anchors.fill: parent
        Image {
            anchors.fill: parent; source: wallpaper
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 2560
        }
        Rectangle { anchors.fill: parent; color: "#59100919" }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#87120920" }
                GradientStop { position: 0.48; color: "#34120920" }
                GradientStop { position: 1; color: "#e10e0915" }
            }
        }
        Row {
            x: 32; y: 30; spacing: 12
            Canvas {
                width: 30; height: 26
                onPaint: {
                    const c = getContext("2d")
                    c.fillStyle = "#db5572"
                    c.beginPath(); c.moveTo(0,25); c.lineTo(13,1); c.lineTo(17,9); c.lineTo(8,25); c.fill()
                    c.fillStyle = "#d3b9ff"
                    c.beginPath(); c.moveTo(13,25); c.lineTo(19,13); c.lineTo(26,25); c.fill()
                }
            }
            LabelText { text: "REDARCH"; font.letterSpacing: 4; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 30; y: 24; spacing: 10
            LabelText {
                visible: auth.caps; text: "Caps Lock"; color: "#ffa7b5"
                anchors.verticalCenter: parent.verticalCenter
            }
            Pill { text: win.lang ? "RU   ·   F3" : "EN   ·   F3"; onClicked: win.changeLayout() }
        }
        Item {
            id: panel
            anchors.centerIn: parent
            width: 420; height: 328
            scale: win.unit
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 220 } }
            LabelText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDateTime(win.now,"HH:mm")
                font.pixelSize: 116; font.letterSpacing: -5; font.weight: Font.Light
            }
            LabelText {
                y: 145; anchors.horizontalCenter: parent.horizontalCenter
                text: win.now.toLocaleDateString(Qt.locale("ru_RU"), "dddd, d MMMM")
                font.pixelSize: 22; color: "#f1e6ff"
            }
            LabelText {
                y: 196; width: parent.width; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                text: win.challenge ? win.account : auth.preview ? "ПРЕДПРОСМОТР" : "ВХОД В СИСТЕМУ"
                font.letterSpacing: 2; font.pixelSize: 13; color: win.accent
            }
            Rectangle {
                id: box
                width: parent.width; height: 62; y: 223; radius: 22
                color: "#ec17121f"
                border.width: 1.5
                border.color: win.message.length ? "#db5572" : field.activeFocus ? win.accent : "#826e91"
                Behavior on border.color { ColorAnimation { duration: 140 } }
                SequentialAnimation on x {
                    id: shake; running: false
                    NumberAnimation { to: -5; duration: 55 }
                    NumberAnimation { to: 5; duration: 65 }
                    NumberAnimation { to: 0; duration: 55 }
                }
                TextField {
                    id: field
                    objectName: "username"
                    visible: !win.challenge && !win.paused
                    anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 68
                    background: null; color: "#f7f1ff"; selectionColor: "#8457b3"
                    font.family: "Inter"; font.pixelSize: 18
                    placeholderText: "Имя пользователя"; placeholderTextColor: "#bcaec9"
                    passwordMaskDelay: 0; focus: true; readOnly: win.busy
                    maximumLength: 1024
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
                    onTextEdited: inactivity.restart()
                    onAccepted: win.send()
                }
                LabelText {
                    visible: win.challenge || win.paused
                    x: 22; width: parent.width - 92; anchors.verticalCenter: parent.verticalCenter
                    text: win.filled ? "••••••" : win.question
                    font.pixelSize: 18; color: "#e1cfff"; elide: Text.ElideRight
                }
                Button {
                    width: 46; height: 46; x: parent.width - 54; y: 8
                    Accessible.name: "Продолжить"
                    hoverEnabled: true; enabled: !win.busy
                    onClicked: win.send()
                    background: Rectangle {
                        radius: 16; color: parent.hovered || parent.visualFocus ? "#eadbff" : win.accent
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                    contentItem: LabelText {
                        text: win.busy ? "…" : "→"; font.pixelSize: 25; color: "#20162e"
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
            LabelText {
                y: 296; width: parent.width; horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                text: win.message || win.extra || (win.challenge ? "Esc  ·  Сменить пользователя" : "")
                color: win.message ? "#ffb8c5" : "#e4d8f1"
            }
        }
        LabelText {
            visible: scene.width > 760 && !win.compact
            x: 32; anchors.bottom: parent.bottom; anchors.bottomMargin: 36
            text: auth.preview ? "F2   ·   Закрыть предпросмотр" : "F2   ·   Текстовый вход"
            color: "#dfd2eb"; font.pixelSize: 14
        }
        Row {
            visible: !win.challenge && !win.busy
            anchors.right: parent.right; anchors.rightMargin: 30
            anchors.bottom: parent.bottom; anchors.bottomMargin: win.compact ? 8 : 26
            spacing: 8
            Repeater {
                model: ["suspend","reboot","poweroff"]
                Pill {
                    text: win.pending === modelData ? "Подтвердить" : ["Сон","Перезагрузка","Выключение"][index]
                    onClicked: win.powerAction(modelData)
                }
            }
        }
        Timer {
            running: auth.preview && Qt.application.arguments.indexOf("--snapshot") >= 0
            interval: 1000
            onTriggered: scene.grabToImage(function(result){
                result.saveToFile("build/preview.png")
                Qt.quit()
            })
        }
    }
}
