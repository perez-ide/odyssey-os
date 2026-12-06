import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import theme

Window {
    id: root
    title: "Odyssey Summon"
    width: 640
    height: replyDrawer.visible ? Math.min(256, Math.max(126, 68 + replyTextItem.implicitHeight + 28)) : 56
    x: Math.round((Screen.width - width) / 2)
    y: Math.round(Screen.height * 0.22)
    visible: true
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Dialog
    color: "transparent"

    property string daemonUrl: "http://127.0.0.1:11435"
    property string modelState: "sleeping" // sleeping | waking | ready
    property string loadingMessage: "Waking Odyssey..."
    property string replyPreview: ""
    property bool isRunning: false
    property bool includeScreen: false

    readonly property color glassFill: Theme.darkMode ? "#BD242428" : "#C4FFFFFF"
    readonly property color glassBorder: Theme.darkMode ? "#33FFFFFF" : "#66FFFFFF"
    readonly property color glassSpecular: Theme.darkMode ? "#38FFFFFF" : "#A6FFFFFF"
    readonly property color pillFill: Theme.darkMode ? "#1FFFFFFF" : "#40FFFFFF"
    readonly property color pillHover: Theme.darkMode ? "#2EFFFFFF" : "#66FFFFFF"
    readonly property color pillPress: Theme.darkMode ? "#14FFFFFF" : "#80FFFFFF"
    readonly property color pillBorder: Theme.darkMode ? "#24FFFFFF" : "#4DFFFFFF"

    function refreshStatus() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", daemonUrl + "/status");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    Theme.applyDaemonStatus(data);
                    root.modelState = data.state || "ready";
                    root.loadingMessage = data.loading_message || "Waking Odyssey...";
                } catch (e) {}
            }
        };
        xhr.send();
    }

    function wakeDaemon() {
        root.modelState = "waking";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/wake");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    try {
                        var data = JSON.parse(xhr.responseText);
                        Theme.applyDaemonStatus(data);
                        root.modelState = data.state || "ready";
                        root.loadingMessage = data.loading_message || "Waking Odyssey...";
                    } catch (e) {
                        root.modelState = "ready";
                    }
                } else {
                    root.refreshStatus();
                }
            }
        };
        xhr.send("{}");
    }

    function submitPrompt(text) {
        var trimmed = (text || "").trim();
        if (trimmed.length === 0 || root.isRunning)
            return;
        root.isRunning = true;
        root.modelState = "waking";
        root.loadingMessage = "Thinking...";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/chat");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.isRunning = false;
                if (xhr.status === 200) {
                    try {
                        var res = JSON.parse(xhr.responseText);
                        if (res.state) {
                            Theme.applyDaemonStatus(res.state);
                        }
                        root.modelState = (res.state && res.state.state) ? res.state.state : "ready";
                        root.replyPreview = (res.reply || "").trim();
                    } catch (e) {
                        root.modelState = "ready";
                        root.replyPreview = "Invalid response from Odyssey daemon.";
                    }
                } else {
                    root.modelState = "sleeping";
                    root.replyPreview = "Odyssey daemon unreachable.";
                }
            }
        };
        xhr.send(JSON.stringify({
            prompt: trimmed,
            model_tier: "fast",
            session_id: "summon",
            include_screen: root.includeScreen
        }));
    }

    function openFullChat() {
        if (root.isRunning)
            return;
        root.isRunning = true;
        root.modelState = "waking";
        root.loadingMessage = "Opening Odyssey Assistant...";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/chat");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.isRunning = false;
                root.modelState = "ready";
                if (xhr.status === 200) {
                    Qt.quit();
                } else {
                    root.replyPreview = "Could not open Odyssey Assistant.";
                }
            }
        };
        xhr.send(JSON.stringify({
            prompt: "open odyssey-chat",
            model_tier: "fast",
            session_id: "summon"
        }));
    }

    Component.onCompleted: {
        wakeDaemon();
        promptInput.forceActiveFocus();
    }

    Shortcut {
        sequence: "Escape"
        onActivated: Qt.quit()
    }

    Rectangle {
        id: capsuleShell
        anchors.fill: parent
        radius: replyDrawer.visible ? 18 : 22
        color: root.glassFill
        border.color: root.glassBorder
        border.width: 1

        // Subtle top specular Liquid Glass rim highlight
        Rectangle {
            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, parent.width - (capsuleShell.radius * 2))
            height: 1
            color: root.glassSpecular
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Compact Spotlight search row
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 54
                Layout.leftMargin: 16
                Layout.rightMargin: 12
                spacing: 10

                // Spotlight search magnifier glyph + live status dot
                Item {
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20

                    Text {
                        anchors.centerIn: parent
                        text: "⌕"
                        font.family: Theme.fontFamily
                        font.pixelSize: 19
                        color: Theme.disabledText
                    }

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        color: root.modelState === "ready" ? Theme.readyDot : Theme.highlight
                    }
                }

                TextField {
                    id: promptInput
                    Layout.fillWidth: true
                    placeholderText: root.includeScreen ? "Ask Odyssey about what's on your screen..." : "Spotlight · Ask Odyssey..."
                    placeholderTextColor: Theme.placeholderText
                    color: Theme.text
                    selectionColor: Theme.selectionColor
                    selectedTextColor: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    background: Item {}
                    onAccepted: root.submitPrompt(text)
                }

                Button {
                    id: screenToggleBtn
                    text: root.includeScreen ? "Screen On" : "Screen"
                    enabled: !root.isRunning
                    implicitHeight: 30
                    leftPadding: 11
                    rightPadding: 11
                    onClicked: root.includeScreen = !root.includeScreen

                    contentItem: Text {
                        text: screenToggleBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: root.includeScreen ? Font.DemiBold : Font.Medium
                        color: root.includeScreen ? Theme.highlightedText : Theme.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 15
                        color: root.includeScreen
                            ? (screenToggleBtn.down ? Theme.highlightPressed : Theme.highlight)
                            : (screenToggleBtn.down ? root.pillPress : (screenToggleBtn.hovered ? root.pillHover : root.pillFill))
                        border.color: root.includeScreen ? "transparent" : root.pillBorder
                        border.width: 1
                    }
                }

                Button {
                    id: runBtn
                    text: root.isRunning ? "..." : "Run"
                    visible: promptInput.text.trim().length > 0 || root.isRunning
                    enabled: !root.isRunning && promptInput.text.trim().length > 0
                    implicitHeight: 30
                    leftPadding: 13
                    rightPadding: 13
                    onClicked: root.submitPrompt(promptInput.text)

                    contentItem: Text {
                        text: runBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Theme.highlightedText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 15
                        color: runBtn.down ? Theme.highlightPressed : Theme.highlight
                    }
                }

                Button {
                    id: openChatBtn
                    text: "Chat"
                    enabled: !root.isRunning
                    implicitHeight: 30
                    leftPadding: 12
                    rightPadding: 12
                    onClicked: root.openFullChat()

                    contentItem: Text {
                        text: openChatBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Theme.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 15
                        color: openChatBtn.down
                            ? root.pillPress
                            : (openChatBtn.hovered ? root.pillHover : root.pillFill)
                        border.color: root.pillBorder
                        border.width: 1
                    }
                }

                Button {
                    id: closeBtn
                    text: "×"
                    implicitWidth: 26
                    implicitHeight: 26
                    onClicked: Qt.quit()

                    contentItem: Text {
                        text: closeBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        color: Theme.disabledText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 13
                        color: closeBtn.down
                            ? root.pillPress
                            : (closeBtn.hovered ? root.pillHover : "transparent")
                    }
                }
            }

            // Hairline divider between search bar and translucent reply drawer
            Rectangle {
                Layout.fillWidth: true
                height: 1
                visible: replyDrawer.visible
                color: Theme.separator
            }

            // Translucent glass reply drawer
            Item {
                id: replyDrawer
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.modelState !== "ready" || root.replyPreview.length > 0

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    anchors.topMargin: 12
                    anchors.bottomMargin: 14
                    spacing: 10

                    BusyIndicator {
                        Layout.alignment: Qt.AlignTop
                        running: root.modelState !== "ready"
                        visible: running
                        implicitWidth: 16
                        implicitHeight: 16
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: replyTextItem.implicitHeight
                        clip: true

                        Text {
                            id: replyTextItem
                            width: parent.width
                            text: root.modelState !== "ready" ? root.loadingMessage : root.replyPreview
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }
}
