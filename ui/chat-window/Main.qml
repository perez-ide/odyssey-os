import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: chatWindow
    width: 860
    height: 640
    minimumWidth: 560
    minimumHeight: 460
    visible: true
    title: "Odyssey"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property string sessionId: "chat"
    property bool thinkMode: false
    property string activeModelLabel: "Qwen3-4B"
    property var conversationHistory: []
    property bool isSending: false
    property bool includeScreen: false
    property string pendingConfirmationId: ""
    property string pendingReason: ""

    ListModel { id: messagesModel }

    function scrollToBottom() {
        Qt.callLater(function() {
            if (messageList.count > 0) {
                messageList.positionViewAtEnd();
            }
        });
    }

    function refreshStatus() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", daemonUrl + "/status");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    Theme.applyDaemonStatus(data);
                    if (data.active_model) {
                        chatWindow.activeModelLabel = data.active_model;
                    } else if (data.fast_model) {
                        chatWindow.activeModelLabel = data.fast_model;
                    }
                } catch (e) {}
            }
        };
        xhr.send();
    }

    function sendMessage(text) {
        var trimmed = (text || "").trim();
        if (trimmed.length === 0 || chatWindow.isSending) {
            return;
        }

        messagesModel.append({
            role: "user",
            body: trimmed,
            isError: false
        });
        chatWindow.isSending = true;
        chatWindow.scrollToBottom();

        var priorHistory = chatWindow.conversationHistory.slice(-20);
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/chat");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            chatWindow.isSending = false;
            if (xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    if (data.state) {
                        Theme.applyDaemonStatus(data.state);
                    }
                    if (data.model) {
                        chatWindow.activeModelLabel = data.model;
                    }
                    var replyText = (data.reply || "").trim();
                    if (replyText.length === 0) {
                        replyText = "(No response)";
                    }
                    messagesModel.append({
                        role: "assistant",
                        body: replyText,
                        isError: false
                    });
                    var updated = chatWindow.conversationHistory.slice();
                    updated.push({ role: "user", content: trimmed });
                    updated.push({ role: "assistant", content: replyText });
                    chatWindow.conversationHistory = updated;

                    var tools = data.tool_results || [];
                    for (var i = 0; i < tools.length; i++) {
                        if (tools[i].status === "confirmation_required") {
                            chatWindow.pendingConfirmationId = tools[i].confirmation_id || "";
                            chatWindow.pendingReason = tools[i].reason || "Confirmation required.";
                        }
                    }
                } catch (e) {
                    messagesModel.append({
                        role: "assistant",
                        body: "Error parsing response from Odyssey daemon.",
                        isError: true
                    });
                }
            } else {
                var detail = xhr.status === 0 ? "daemon unreachable" : ("HTTP " + xhr.status);
                messagesModel.append({
                    role: "assistant",
                    body: "Could not reach Odyssey daemon (" + detail + ").",
                    isError: true
                });
            }
            chatWindow.scrollToBottom();
        };
        xhr.send(JSON.stringify({
            prompt: trimmed,
            model_tier: chatWindow.thinkMode ? "heavy" : "fast",
            session_id: chatWindow.sessionId,
            history: priorHistory,
            include_screen: chatWindow.includeScreen
        }));
    }

    function submitCurrentInput() {
        var text = chatInput.text;
        if (!text || text.trim().length === 0 || chatWindow.isSending) {
            return;
        }
        chatInput.text = "";
        chatWindow.sendMessage(text);
    }

    function newChat() {
        if (chatWindow.isSending) {
            return;
        }
        messagesModel.clear();
        chatWindow.conversationHistory = [];
        chatWindow.pendingConfirmationId = "";
        chatWindow.pendingReason = "";
        var xhr = new XMLHttpRequest();
        xhr.open("DELETE", daemonUrl + "/history?session_id=" + encodeURIComponent(chatWindow.sessionId));
        xhr.send();
        chatInput.forceActiveFocus();
    }

    function resolveConfirmation(approved) {
        var confId = chatWindow.pendingConfirmationId;
        var xhr = new XMLHttpRequest();
        xhr.open("POST", daemonUrl + "/confirm");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                chatWindow.pendingConfirmationId = "";
                chatWindow.pendingReason = "";
                if (xhr.status === 200 && approved) {
                    messagesModel.append({
                        role: "assistant",
                        body: "Approved and executed action.",
                        isError: false
                    });
                    chatWindow.scrollToBottom();
                } else if (xhr.status === 200 && !approved) {
                    messagesModel.append({
                        role: "assistant",
                        body: "Action cancelled.",
                        isError: false
                    });
                    chatWindow.scrollToBottom();
                }
            }
        };
        xhr.send(JSON.stringify({ confirmation_id: confId, approved: approved }));
    }

    function loadHistory() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", daemonUrl + "/history?session_id=" + encodeURIComponent(chatWindow.sessionId));
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    var entries = data.entries || [];
                    var restored = [];
                    messagesModel.clear();
                    for (var i = 0; i < entries.length; i++) {
                        var item = entries[i];
                        var content = (item.content || "").trim();
                        if (!item || content.length === 0) {
                            continue;
                        }
                        var role = item.role === "user" ? "user" : "assistant";
                        messagesModel.append({
                            role: role,
                            body: content,
                            isError: false
                        });
                        restored.push({ role: role, content: content });
                    }
                    chatWindow.conversationHistory = restored.slice(-20);
                    chatWindow.scrollToBottom();
                } catch (e) {}
            }
        };
        xhr.send();
    }

    Component.onCompleted: {
        refreshStatus();
        loadHistory();
        chatInput.forceActiveFocus();
    }

    menuBar: MenuBar {
        Menu {
            title: "Odyssey"
            MenuItem {
                text: "About Odyssey Assistant"
                onTriggered: aboutDialog.open()
            }
        }
    }

    Dialog {
        id: aboutDialog
        modal: true
        anchors.centerIn: parent
        width: 340
        padding: 18
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            radius: 18
            color: Theme.secondBackground
            border.color: Theme.cardBorder
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 12

            Label {
                text: "Odyssey Assistant"
                color: Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Label {
                    text: "Model: " + chatWindow.activeModelLabel
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                }

                Label {
                    text: "Mode: " + (chatWindow.thinkMode ? "Think (Reasoning)" : "Fast")
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                }

                Label {
                    text: "100% Local · Offline"
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Button {
                    id: aboutCloseBtn
                    text: "Done"
                    implicitHeight: 32
                    leftPadding: 16
                    rightPadding: 16
                    onClicked: aboutDialog.close()

                    contentItem: Text {
                        text: aboutCloseBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Theme.highlightedText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 16
                        color: aboutCloseBtn.down ? Theme.highlightPressed : Theme.highlight
                    }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Minimal Gemini-like top header with iOS circular New Chat button
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 54

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 10

                Text {
                    text: "✦"
                    color: "#0D7A58"
                    font.family: Theme.fontFamily
                    font.pixelSize: 18
                }

                Label {
                    Layout.fillWidth: true
                    text: "Odyssey"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }

                Button {
                    id: newChatBtn
                    text: "+ New chat"
                    enabled: !chatWindow.isSending
                    implicitHeight: 32
                    leftPadding: 14
                    rightPadding: 14
                    onClicked: chatWindow.newChat()

                    contentItem: Text {
                        text: newChatBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: newChatBtn.enabled ? Theme.text : Theme.disabledText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 16
                        color: newChatBtn.down
                            ? Theme.buttonPressed
                            : (newChatBtn.hovered ? Theme.buttonHovered : Theme.secondBackground)
                        border.color: Theme.cardBorder
                        border.width: 1
                    }
                }
            }
        }

        // Centered Gemini reading canvas
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Gemini-inspired Welcome Screen
            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 620)
                spacing: 18
                visible: messagesModel.count === 0 && !chatWindow.isSending

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 48
                    height: 48
                    radius: 24
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#0D7A58" }
                        GradientStop { position: 1.0; color: "#3385FF" }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "✦"
                        color: "#FFFFFF"
                        font.family: Theme.fontFamily
                        font.pixelSize: 22
                    }
                }

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Hello, how can I help?"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 28
                    font.weight: Font.DemiBold
                }

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Ask anything, write & reason locally, or control Odyssey OS."
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                }

                // iOS-style floating prompt pills
                Flow {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    spacing: 10

                    Repeater {
                        model: [
                            "Open YouTube on browser",
                            "Switch to dark mode",
                            "Write a short cover letter",
                            "Summarize my recent files"
                        ]

                        delegate: Button {
                            id: chipBtn
                            text: modelData
                            implicitHeight: 38
                            leftPadding: 16
                            rightPadding: 16
                            onClicked: chatWindow.sendMessage(modelData)

                            contentItem: Text {
                                text: chipBtn.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                color: Theme.text
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 19
                                color: chipBtn.down
                                    ? Theme.highlightSoft
                                    : (chipBtn.hovered ? Theme.alternateBackground : Theme.secondBackground)
                                border.color: chipBtn.hovered ? Theme.highlightBorder : Theme.cardBorder
                                border.width: 1
                            }
                        }
                    }
                }
            }

            // Editorial Gemini + iOS message list
            ListView {
                id: messageList
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 40, 740)
                visible: messagesModel.count > 0 || chatWindow.isSending
                model: messagesModel
                spacing: 18
                topMargin: 8
                bottomMargin: 16
                clip: true
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Item {
                    id: msgRow
                    width: messageList.width
                    height: isUser ? userPill.height : assistantBlock.implicitHeight

                    property bool isUser: role === "user"

                    // iOS-style tinted pill for User messages
                    Text {
                        id: userMeasure
                        visible: false
                        text: body
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                    }

                    Rectangle {
                        id: userPill
                        visible: msgRow.isUser
                        anchors.right: parent.right
                        width: Math.min(parent.width * 0.76, Math.max(64, userMeasure.implicitWidth + 32))
                        height: userBody.implicitHeight + 22
                        radius: 20
                        color: Theme.darkMode ? "#24344D" : "#E8F1FF"

                        TextEdit {
                            id: userBody
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            anchors.topMargin: 11
                            anchors.bottomMargin: 11
                            text: body
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                        }
                    }

                    // Clean borderless Gemini editorial block for Assistant messages
                    RowLayout {
                        id: assistantBlock
                        visible: !msgRow.isUser
                        width: parent.width
                        spacing: 14

                        Rectangle {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 2
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            radius: 14
                            color: isError ? Theme.destructiveSoft : (Theme.darkMode ? "#1E2E29" : "#E7F6F0")

                            Text {
                                anchors.centerIn: parent
                                text: "✦"
                                color: isError ? Theme.destructive : "#0D7A58"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            TextEdit {
                                id: assistantBody
                                Layout.fillWidth: true
                                text: body
                                readOnly: true
                                selectByMouse: true
                                selectionColor: Theme.selectionColor
                                selectedTextColor: Theme.text
                                wrapMode: TextEdit.Wrap
                                color: isError ? Theme.destructive : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                            }

                            RowLayout {
                                visible: !isError
                                spacing: 8

                                Button {
                                    id: copyBtn
                                    property bool recentlyCopied: false
                                    text: recentlyCopied ? "Copied" : "Copy"
                                    implicitHeight: 24
                                    leftPadding: 10
                                    rightPadding: 10

                                    Timer {
                                        id: copyResetTimer
                                        interval: 1500
                                        onTriggered: copyBtn.recentlyCopied = false
                                    }

                                    onClicked: {
                                        assistantBody.selectAll();
                                        assistantBody.copy();
                                        assistantBody.deselect();
                                        copyBtn.recentlyCopied = true;
                                        copyResetTimer.restart();
                                    }

                                    contentItem: Text {
                                        text: copyBtn.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: copyBtn.recentlyCopied ? Theme.highlight : Theme.disabledText
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    background: Rectangle {
                                        radius: 12
                                        color: copyBtn.hovered ? Theme.alternateBackground : "transparent"
                                    }
                                }
                            }
                        }
                    }
                }

                footer: Item {
                    width: messageList.width
                    height: chatWindow.isSending ? 44 : 8

                    RowLayout {
                        visible: chatWindow.isSending
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        BusyIndicator {
                            running: chatWindow.isSending
                            implicitWidth: 16
                            implicitHeight: 16
                        }

                        Text {
                            text: chatWindow.thinkMode ? "Odyssey is thinking deeply..." : "Odyssey is thinking..."
                            color: Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }
                }
            }
        }

        // Bottom floating Gemini + iOS composer zone
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: 740
            Layout.leftMargin: 20
            Layout.rightMargin: 20
            Layout.bottomMargin: 18
            spacing: 8

            // Confirmation card (when action requires approval)
            Rectangle {
                visible: chatWindow.pendingConfirmationId.length > 0
                Layout.fillWidth: true
                height: 58
                radius: 16
                color: Theme.warningBg
                border.color: Theme.warningBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        text: chatWindow.pendingReason
                        color: Theme.warningText
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }

                    Button {
                        text: "Deny"
                        implicitHeight: 30
                        leftPadding: 12
                        rightPadding: 12
                        onClicked: chatWindow.resolveConfirmation(false)
                        contentItem: Text {
                            text: parent.text
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: 15
                            color: Theme.secondBackground
                            border.color: Theme.separator
                            border.width: 1
                        }
                    }

                    Button {
                        text: "Approve"
                        implicitHeight: 30
                        leftPadding: 14
                        rightPadding: 14
                        onClicked: chatWindow.resolveConfirmation(true)
                        contentItem: Text {
                            text: parent.text
                            color: Theme.highlightedText
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: 15
                            color: Theme.highlight
                        }
                    }
                }
            }

            // Screen awareness privacy pill
            Rectangle {
                visible: chatWindow.includeScreen
                Layout.fillWidth: true
                height: 30
                radius: 15
                color: Theme.highlightSoft
                border.color: Theme.highlightBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: Theme.highlight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: "Screen awareness enabled — desktop context will be attached to your next message."
                        color: Theme.highlight
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }

            // Floating rounded iOS/Gemini composer pill
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: composerCol.implicitHeight + 20
                radius: 24
                color: Theme.secondBackground
                border.color: chatInput.activeFocus ? Theme.highlight : Theme.cardBorder
                border.width: chatInput.activeFocus ? 1.5 : 1

                ColumnLayout {
                    id: composerCol
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    anchors.bottomMargin: 10
                    spacing: 8

                    ScrollView {
                        id: inputScroll
                        Layout.fillWidth: true
                        implicitHeight: Math.min(Math.max(chatInput.contentHeight + 4, 28), 110)
                        clip: true

                        TextArea {
                            id: chatInput
                            width: inputScroll.availableWidth
                            placeholderText: chatWindow.thinkMode ? "Ask Odyssey to think through a problem..." : "Ask Odyssey..."
                            placeholderTextColor: Theme.placeholderText
                            color: Theme.text
                            selectionColor: Theme.selectionColor
                            selectedTextColor: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            wrapMode: TextArea.Wrap
                            background: Item {}
                            Keys.onPressed: {
                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                        && !(event.modifiers & Qt.ShiftModifier)) {
                                    event.accepted = true;
                                    chatWindow.submitCurrentInput();
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        // ChatGPT/Gemini style "Think" pill
                        Button {
                            id: thinkBtn
                            text: "Think"
                            enabled: !chatWindow.isSending
                            implicitHeight: 30
                            leftPadding: 12
                            rightPadding: 12
                            onClicked: chatWindow.thinkMode = !chatWindow.thinkMode

                            contentItem: Text {
                                text: thinkBtn.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: chatWindow.thinkMode ? Font.DemiBold : Font.Medium
                                color: chatWindow.thinkMode ? Theme.highlightedText : Theme.text
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 15
                                color: chatWindow.thinkMode
                                    ? (thinkBtn.down ? Theme.highlightPressed : Theme.highlight)
                                    : (thinkBtn.down ? Theme.buttonPressed : (thinkBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground))
                                border.color: chatWindow.thinkMode ? "transparent" : Theme.separator
                                border.width: 1
                            }
                        }

                        // On-demand Screen awareness pill
                        Button {
                            id: screenBtn
                            text: "Screen"
                            enabled: !chatWindow.isSending
                            implicitHeight: 30
                            leftPadding: 12
                            rightPadding: 12
                            onClicked: chatWindow.includeScreen = !chatWindow.includeScreen

                            contentItem: Text {
                                text: screenBtn.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: chatWindow.includeScreen ? Font.DemiBold : Font.Medium
                                color: chatWindow.includeScreen ? Theme.highlightedText : Theme.text
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 15
                                color: chatWindow.includeScreen
                                    ? (screenBtn.down ? Theme.highlightPressed : Theme.highlight)
                                    : (screenBtn.down ? Theme.buttonPressed : (screenBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground))
                                border.color: chatWindow.includeScreen ? "transparent" : Theme.separator
                                border.width: 1
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Circular iOS Send button
                        Button {
                            id: sendBtn
                            text: chatWindow.isSending ? "…" : "↑"
                            enabled: !chatWindow.isSending && chatInput.text.trim().length > 0
                            implicitWidth: 34
                            implicitHeight: 34
                            onClicked: chatWindow.submitCurrentInput()

                            contentItem: Text {
                                text: sendBtn.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                color: sendBtn.enabled ? Theme.highlightedText : Theme.disabledText
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 17
                                color: !sendBtn.enabled
                                    ? Theme.alternateBackground
                                    : (sendBtn.down ? Theme.highlightPressed : Theme.highlight)
                            }
                        }
                    }
                }
            }
        }
    }
}
