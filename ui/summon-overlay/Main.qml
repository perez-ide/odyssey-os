import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import theme

Window {
    id: root
    title: "Odyssey Summon"
    width: 660
    height: replyCard.visible
        ? (root.pendingConfirmation !== null
            ? Math.min(350, Math.max(198, 94 + 8 + replyTextItem.implicitHeight + 82))
            : Math.min(316, Math.max(158, 94 + 8 + replyTextItem.implicitHeight + 36)))
        : 94
    x: Math.round((Screen.width - width) / 2)
    y: Math.round(Screen.height * 0.20)
    visible: true
    // Qt.Tool keeps Summon as an OS extension overlay instead of showing up as an app in the dock/taskbar.
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"

    property string daemonUrl: "http://127.0.0.1:11435"
    property string modelState: "ready" // ready | waking | sleeping (wakes silently on open)
    property string loadingMessage: "Waking Odyssey..."
    property string replyPreview: ""
    property var pendingConfirmation: null
    property bool isRunning: false
    property bool includeScreen: false
    property bool thinkMode: false
    property bool hasBeenActive: false

    onActiveChanged: {
        if (active) {
            root.hasBeenActive = true;
        } else if (root.hasBeenActive) {
            Qt.quit();
        }
    }

    // Ultra-clear Liquid Glass palette layered on top of Cutefish GPU blur/refraction
    readonly property color glassFill: Theme.darkMode ? "#2E16161C" : "#45FFFFFF"
    readonly property color pillGlassFill: Theme.darkMode ? "#4C1A1A22" : "#68FFFFFF"
    readonly property color glassBorder: Theme.darkMode ? "#55FFFFFF" : "#A0FFFFFF"
    readonly property color glassSpecular: Theme.darkMode ? "#66FFFFFF" : "#CCFFFFFF"
    readonly property color pillHover: Theme.darkMode ? "#68262632" : "#88FFFFFF"
    readonly property color pillPress: Theme.darkMode ? "#80323242" : "#A8FFFFFF"
    readonly property color pillBorder: Theme.darkMode ? "#40FFFFFF" : "#88FFFFFF"

    component GlassPill: Button {
        id: pillBtn
        property string iconPath: ""
        property bool active: false

        implicitHeight: 32
        leftPadding: 12
        rightPadding: 13

        contentItem: Row {
            spacing: 6

            Image {
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                source: pillBtn.iconPath
                sourceSize.width: 28
                sourceSize.height: 28
                fillMode: Image.PreserveAspectFit
                visible: pillBtn.iconPath.length > 0
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: pillBtn.text
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: pillBtn.active ? Font.DemiBold : Font.Medium
                color: pillBtn.active ? Theme.highlightedText : Theme.text
            }
        }

        background: Rectangle {
            radius: 16
            color: pillBtn.active
                ? (pillBtn.down ? Theme.highlightPressed : Theme.highlight)
                : (pillBtn.down ? root.pillPress : (pillBtn.hovered ? root.pillHover : root.pillGlassFill))
            border.color: pillBtn.active ? "transparent" : root.pillBorder
            border.width: 1
        }
    }

    function refreshStatus() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", daemonUrl + "/status");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    Theme.applyDaemonStatus(data);
                    root.modelState = data.state || "sleeping";
                } catch (e) {}
            }
        };
        xhr.send();
    }

    function wakeDaemon() {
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
                    } catch (e) {
                        root.modelState = "ready";
                    }
                } else {
                    refreshStatus();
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
        root.replyPreview = "";
        root.pendingConfirmation = null;
        root.modelState = "waking";
        root.loadingMessage = root.thinkMode ? "Thinking deeply..." : "Thinking...";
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
                        root.pendingConfirmation = res.pending_confirmation || null;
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
            model_tier: root.thinkMode ? "heavy" : "fast",
            session_id: "summon",
            include_screen: root.includeScreen
        }));
    }

    function confirmAction(approved) {
        if (!root.pendingConfirmation || root.isRunning)
            return;
        var confId = root.pendingConfirmation.confirmation_id || "";
        if (!confId)
            return;
        root.isRunning = true;
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/confirm");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.isRunning = false;
                root.pendingConfirmation = null;
                root.modelState = "ready";
                if (xhr.status === 200) {
                    try {
                        var res = JSON.parse(xhr.responseText);
                        if (!approved) {
                            root.replyPreview = "Action cancelled.";
                        } else if (res.output && res.output.error) {
                            root.replyPreview = "Failed: " + res.output.error;
                        } else if (res.output && res.output.name && res.tool === "install_appimage") {
                            root.replyPreview = "Added " + res.output.name + " to the app drawer and /Applications.";
                        } else if (res.async && res.output && res.output.package_name) {
                            root.replyPreview = "Installing " + res.output.package_name + "...";
                        } else {
                            root.replyPreview = res.reply || "Approved and executed action.";
                        }
                    } catch (e) {
                        root.replyPreview = approved ? "Approved and executed action." : "Action cancelled.";
                    }
                } else {
                    root.replyPreview = "Confirmation request failed.";
                }
            }
        };
        xhr.send(JSON.stringify({ confirmation_id: confId, approved: approved }));
    }

    function openFullChat() {
        if (root.isRunning)
            return;
        root.isRunning = true;
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/apps/open");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.isRunning = false;
                if (xhr.status === 200) {
                    Qt.quit();
                } else {
                    root.replyPreview = "Could not open Odyssey Assistant.";
                }
            }
        };
        xhr.send(JSON.stringify({ app_name: "odyssey-chat" }));
    }

    Component.onCompleted: {
        wakeDaemon();
        promptInput.forceActiveFocus();
    }

    Shortcut {
        sequence: "Escape"
        onActivated: Qt.quit()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // Primary Liquid Glass Spotlight input capsule
        Rectangle {
            id: inputBar
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            radius: 27
            color: root.glassFill
            border.color: root.glassBorder
            border.width: 1

            // Top specular highlight rim
            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 1
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(0, parent.width - 54)
                height: 1
                color: root.glassSpecular
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 12
                spacing: 10

                // Odyssey star emblem + live ready dot
                Item {
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20

                    Text {
                        anchors.centerIn: parent
                        text: "✦"
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        color: root.thinkMode ? Theme.highlight : Theme.text
                    }

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        color: root.modelState === "ready" ? Theme.readyDot : Theme.highlight
                    }
                }

                TextField {
                    id: promptInput
                    Layout.fillWidth: true
                    placeholderText: root.includeScreen
                        ? "Ask Odyssey about your screen..."
                        : (root.thinkMode ? "Ask Odyssey to think deeply..." : "Ask Odyssey anything...")
                    placeholderTextColor: Theme.placeholderText
                    color: Theme.text
                    selectionColor: Theme.selectionColor
                    selectedTextColor: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    background: Item {}
                    onAccepted: root.submitPrompt(text)
                }

                Button {
                    id: runBtn
                    text: root.isRunning ? "…" : "↑"
                    visible: promptInput.text.trim().length > 0 || root.isRunning
                    enabled: !root.isRunning && promptInput.text.trim().length > 0
                    implicitWidth: 30
                    implicitHeight: 30
                    onClicked: root.submitPrompt(promptInput.text)

                    contentItem: Text {
                        text: runBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        color: Theme.highlightedText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 15
                        color: runBtn.down ? Theme.highlightPressed : Theme.highlight
                    }
                }
            }
        }

        // Detached right-aligned floating glass pills beneath the input bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item { Layout.fillWidth: true }

            GlassPill {
                id: thinkToggleBtn
                text: "Think"
                active: root.thinkMode
                enabled: !root.isRunning
                iconPath: Qt.resolvedUrl((Theme.darkMode || root.thinkMode) ? "icons/think.svg" : "icons/think-dark.svg")
                onClicked: root.thinkMode = !root.thinkMode
            }

            GlassPill {
                id: screenToggleBtn
                text: "Screen"
                active: root.includeScreen
                enabled: !root.isRunning
                iconPath: Qt.resolvedUrl((Theme.darkMode || root.includeScreen) ? "icons/screen.svg" : "icons/screen-dark.svg")
                onClicked: root.includeScreen = !root.includeScreen
            }

            GlassPill {
                id: openChatBtn
                text: "Chat"
                active: false
                enabled: !root.isRunning
                iconPath: Qt.resolvedUrl(Theme.darkMode ? "icons/chat.svg" : "icons/chat-dark.svg")
                onClicked: root.openFullChat()
            }
        }

        // Detached floating Liquid Glass reply & confirmation card
        Rectangle {
            id: replyCard
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.modelState !== "ready" || root.replyPreview.length > 0 || root.pendingConfirmation !== null
            radius: 20
            color: root.glassFill
            border.color: root.glassBorder
            border.width: 1

            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 1
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(0, parent.width - 40)
                height: 1
                color: root.glassSpecular
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 12
                anchors.bottomMargin: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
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
                            lineHeight: 1.35
                            wrapMode: Text.Wrap
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.pendingConfirmation !== null
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        text: (root.pendingConfirmation && root.pendingConfirmation.reason)
                            ? root.pendingConfirmation.reason
                            : "Confirmation required to run this action."
                        color: Theme.disabledText
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Button {
                        id: denyBtn
                        text: "Deny"
                        enabled: !root.isRunning
                        implicitHeight: 28
                        leftPadding: 12
                        rightPadding: 12
                        onClicked: root.confirmAction(false)

                        contentItem: Text {
                            text: denyBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Theme.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            radius: 14
                            color: denyBtn.down ? root.pillPress : (denyBtn.hovered ? root.pillHover : root.pillGlassFill)
                            border.color: root.pillBorder
                            border.width: 1
                        }
                    }

                    Button {
                        id: approveBtn
                        text: "Approve"
                        enabled: !root.isRunning
                        implicitHeight: 28
                        leftPadding: 14
                        rightPadding: 14
                        onClicked: root.confirmAction(true)

                        contentItem: Text {
                            text: approveBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: Theme.highlightedText
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            radius: 14
                            color: approveBtn.down ? Theme.highlightPressed : Theme.highlight
                        }
                    }
                }
            }
        }
    }
}
