import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: chatWindow
    width: 820
    height: 600
    minimumWidth: 540
    minimumHeight: 420
    visible: true
    title: "Odyssey Assistant"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property string sessionId: "chat"
    property string activeTier: "fast"
    property string activeModelLabel: "Qwen3-1.7B"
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
            sender: "You",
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
                        sender: "Odyssey",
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
                        sender: "Odyssey",
                        role: "assistant",
                        body: "Error parsing response from Odyssey daemon.",
                        isError: true
                    });
                }
            } else {
                var detail = xhr.status === 0 ? "daemon unreachable" : ("HTTP " + xhr.status);
                messagesModel.append({
                    sender: "Odyssey",
                    role: "assistant",
                    body: "Could not reach Odyssey daemon (" + detail + ").",
                    isError: true
                });
            }
            chatWindow.scrollToBottom();
        };
        xhr.send(JSON.stringify({
            prompt: trimmed,
            model_tier: chatWindow.activeTier,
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
                        sender: "Odyssey",
                        role: "assistant",
                        body: "Approved and executed action.",
                        isError: false
                    });
                    chatWindow.scrollToBottom();
                } else if (xhr.status === 200 && !approved) {
                    messagesModel.append({
                        sender: "Odyssey",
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
                            sender: role === "user" ? "You" : "Odyssey",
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
        padding: 16
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            radius: Theme.bigRadius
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
                    text: "Tier: " + chatWindow.activeTier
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
                    text: "Close"
                    implicitHeight: 32
                    leftPadding: 14
                    rightPadding: 14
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
                        radius: Theme.smallRadius
                        color: aboutCloseBtn.down ? Theme.highlightPressed : Theme.highlight
                    }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Header strip with Cutefish segmented tier selector & hairline separator
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 58

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dialogMargin
                anchors.rightMargin: Theme.dialogMargin
                spacing: Theme.largeSpacing

                Label {
                    Layout.fillWidth: true
                    text: "Odyssey Assistant"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }

                // Cutefish SegmentedControl (track radius mediumRadius=10, inner plate gap 2 -> radius 8)
                Rectangle {
                    Layout.preferredWidth: 148
                    Layout.preferredHeight: 32
                    radius: Theme.mediumRadius
                    color: Theme.segmentedTrack

                    Row {
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 2

                        Repeater {
                            model: [
                                { label: "Fast", value: "fast" },
                                { label: "Heavy", value: "heavy" }
                            ]

                            delegate: MouseArea {
                                width: (parent.width - 2) / 2
                                height: parent.height
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: chatWindow.activeTier = modelData.value

                                property bool selected: chatWindow.activeTier === modelData.value

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.smallRadius
                                    color: parent.selected ? Theme.segmentedPlate : "transparent"
                                    border.color: parent.selected ? Theme.segmentedEdge : "transparent"
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: parent.parent.selected ? Font.DemiBold : Font.Normal
                                        color: parent.parent.selected ? Theme.text : Theme.disabledText
                                    }
                                }
                            }
                        }
                    }
                }

                Button {
                    id: newChatBtn
                    text: "New Chat"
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
                        radius: Theme.mediumRadius
                        color: newChatBtn.down
                            ? Theme.buttonPressed
                            : (newChatBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground)
                        border.color: Theme.separator
                        border.width: 1
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Theme.headerSeparator
            }
        }

        // Body content
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.dialogMargin
            spacing: Theme.cardGap

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Empty welcome state
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 32, 500)
                    spacing: 14
                    visible: messagesModel.count === 0 && !chatWindow.isSending

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: "What can I help you with?"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                    }

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Ask a question, write something, or control Cutefish desktop."
                        color: Theme.disabledText
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }

                    GridLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 4
                        columns: 2
                        rowSpacing: 10
                        columnSpacing: 10

                        Repeater {
                            model: [
                                "What's the time?",
                                "Write a short cover letter",
                                "Open terminal",
                                "Switch to dark mode"
                            ]

                            delegate: Button {
                                id: chipBtn
                                text: modelData
                                Layout.preferredWidth: 230
                                implicitHeight: 44
                                onClicked: chatWindow.sendMessage(modelData)

                                contentItem: Text {
                                    text: chipBtn.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    color: Theme.text
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                }

                                background: Rectangle {
                                    radius: Theme.bigRadius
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

                // Message list
                ListView {
                    id: messageList
                    anchors.fill: parent
                    visible: messagesModel.count > 0 || chatWindow.isSending
                    model: messagesModel
                    spacing: Theme.cardGap
                    clip: true
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Item {
                        id: msgWrapper
                        width: messageList.width
                        height: bubbleRect.height

                        property bool isUser: role === "user"
                        property real maxBubbleWidth: isUser ? Math.min(width * 0.78, 560) : Math.min(width * 0.88, 660)
                        property real headerMinWidth: isUser ? 60 : 190

                        Text {
                            id: bodyMeasure
                            visible: false
                            text: body
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                        }

                        property real contentColWidth: Math.max(
                            Math.min(maxBubbleWidth - (Theme.cardPadH * 2), Math.max(headerMinWidth, bodyMeasure.implicitWidth)),
                            88
                        )

                        Rectangle {
                            id: bubbleRect
                            width: msgWrapper.contentColWidth + (Theme.cardPadH * 2)
                            height: bubbleCol.implicitHeight + (Theme.cardPadV * 2)
                            anchors.right: msgWrapper.isUser ? parent.right : undefined
                            anchors.left: msgWrapper.isUser ? undefined : parent.left
                            radius: Theme.bigRadius
                            color: isError
                                ? Theme.destructiveSoft
                                : (msgWrapper.isUser ? Theme.highlightSoft : Theme.secondBackground)
                            border.color: isError
                                ? Theme.destructiveBorder
                                : (msgWrapper.isUser ? Theme.highlightBorder : Theme.cardBorder)
                            border.width: 1

                            Column {
                                id: bubbleCol
                                anchors.fill: parent
                                anchors.leftMargin: Theme.cardPadH
                                anchors.rightMargin: Theme.cardPadH
                                anchors.topMargin: Theme.cardPadV
                                anchors.bottomMargin: Theme.cardPadV
                                spacing: 6

                                RowLayout {
                                    width: parent.width
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        text: sender
                                        color: isError ? Theme.destructive : Theme.highlight
                                        font.family: Theme.fontFamily
                                        font.weight: Font.DemiBold
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }

                                    Button {
                                        id: copyBtn
                                        visible: !msgWrapper.isUser && !isError
                                        property bool recentlyCopied: false
                                        text: recentlyCopied ? "Copied" : "Copy"
                                        implicitHeight: 22
                                        leftPadding: 8
                                        rightPadding: 8

                                        Timer {
                                            id: copyResetTimer
                                            interval: 1500
                                            onTriggered: copyBtn.recentlyCopied = false
                                        }

                                        onClicked: {
                                            bodyEdit.selectAll();
                                            bodyEdit.copy();
                                            bodyEdit.deselect();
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
                                            radius: Theme.smallSpacing
                                            color: copyBtn.hovered ? Theme.alternateBackground : "transparent"
                                            border.color: copyBtn.hovered ? Theme.separator : "transparent"
                                        }
                                    }
                                }

                                TextEdit {
                                    id: bodyEdit
                                    width: parent.width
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
                            }
                        }
                    }

                    footer: Item {
                        width: messageList.width
                        height: chatWindow.isSending ? 52 : 8
                        visible: true

                        Rectangle {
                            visible: chatWindow.isSending
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.topMargin: 6
                            width: thinkingRow.implicitWidth + (Theme.cardPadH * 2)
                            height: 36
                            radius: Theme.bigRadius
                            color: Theme.secondBackground
                            border.color: Theme.cardBorder
                            border.width: 1

                            RowLayout {
                                id: thinkingRow
                                anchors.centerIn: parent
                                spacing: 8

                                BusyIndicator {
                                    running: chatWindow.isSending
                                    implicitWidth: 16
                                    implicitHeight: 16
                                }

                                Text {
                                    text: "Odyssey is thinking..."
                                    color: Theme.disabledText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                }
                            }
                        }
                    }
                }
            }

            // Confirmation banner (Deny left / Approve right per Cutefish design-rules.md)
            Rectangle {
                visible: chatWindow.pendingConfirmationId.length > 0
                Layout.fillWidth: true
                height: 60
                radius: Theme.bigRadius
                color: Theme.warningBg
                border.color: Theme.warningBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.cardPadH
                    anchors.rightMargin: Theme.cardPadH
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
                        id: denyBtn
                        text: "Deny"
                        implicitHeight: 32
                        leftPadding: 12
                        rightPadding: 12
                        onClicked: chatWindow.resolveConfirmation(false)
                        contentItem: Text {
                            text: denyBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: Theme.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: Theme.smallRadius
                            color: denyBtn.down ? Theme.buttonPressed : Theme.secondBackground
                            border.color: Theme.separator
                            border.width: 1
                        }
                    }

                    Button {
                        id: approveBtn
                        text: "Approve"
                        implicitHeight: 32
                        leftPadding: 14
                        rightPadding: 14
                        onClicked: chatWindow.resolveConfirmation(true)
                        contentItem: Text {
                            text: approveBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: Theme.highlightedText
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: Theme.smallRadius
                            color: approveBtn.down ? Theme.highlightPressed : Theme.highlight
                        }
                    }
                }
            }

            // Privacy indicator when Screen Vision/OCR capture is armed
            Rectangle {
                visible: chatWindow.includeScreen
                Layout.fillWidth: true
                height: 32
                radius: Theme.mediumRadius
                color: Theme.highlightSoft
                border.color: Theme.highlightBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.cardPadH
                    anchors.rightMargin: Theme.cardPadH
                    spacing: 8

                    Rectangle {
                        width: 7
                        height: 7
                        radius: 3.5
                        color: Theme.highlight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: "Screen awareness enabled — your current desktop screen will be shared with your next message."
                        color: Theme.highlight
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
            }

            // Composer card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.min(Math.max(inputScroll.implicitHeight + 16, 52), 136)
                radius: Theme.bigRadius
                color: Theme.secondBackground
                border.color: chatInput.activeFocus ? Theme.highlight : Theme.fieldBorder
                border.width: chatInput.activeFocus ? 1.5 : 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.cardPadH
                    anchors.rightMargin: 8
                    anchors.topMargin: 8
                    anchors.bottomMargin: 8
                    spacing: 8

                    Button {
                        id: chatScreenBtn
                        Layout.alignment: Qt.AlignBottom
                        text: chatWindow.includeScreen ? "Screen On" : "Screen"
                        enabled: !chatWindow.isSending
                        implicitHeight: 36
                        leftPadding: 11
                        rightPadding: 11
                        onClicked: chatWindow.includeScreen = !chatWindow.includeScreen

                        contentItem: Text {
                            text: chatScreenBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: chatWindow.includeScreen ? Theme.highlightedText : Theme.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            radius: Theme.smallRadius
                            color: chatWindow.includeScreen
                                ? (chatScreenBtn.down ? Theme.highlightPressed : Theme.highlight)
                                : (chatScreenBtn.down ? Theme.buttonPressed : (chatScreenBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground))
                            border.color: chatWindow.includeScreen ? "transparent" : Theme.separator
                            border.width: 1
                        }
                    }

                    ScrollView {
                        id: inputScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: Math.min(Math.max(chatInput.contentHeight + 8, 36), 120)
                        clip: true

                        TextArea {
                            id: chatInput
                            width: inputScroll.availableWidth
                            placeholderText: "Message Odyssey..."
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

                    Button {
                        id: sendBtn
                        Layout.alignment: Qt.AlignBottom
                        text: chatWindow.isSending ? "..." : "Send"
                        enabled: !chatWindow.isSending && chatInput.text.trim().length > 0
                        implicitWidth: 72
                        implicitHeight: 36
                        onClicked: chatWindow.submitCurrentInput()

                        contentItem: Text {
                            text: sendBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: sendBtn.enabled ? Theme.highlightedText : Theme.disabledText
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            radius: Theme.smallRadius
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
