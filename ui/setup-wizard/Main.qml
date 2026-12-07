import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: setupWindow
    width: 760
    height: 560
    minimumWidth: 660
    minimumHeight: 500
    visible: true
    title: "Odyssey OS Setup"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property int currentStep: 0 // 0: Welcome | 1: Appearance | 2: Local AI | 3: Ready
    property bool selectedDarkMode: Theme.darkMode
    property int selectedAccentIndex: 0
    property string hardwareSummaryText: "Scanning hardware..."
    property string selectedTier: "standard"
    property string downloadStatus: "idle" // idle | downloading | completed | skipped | error
    property int downloadPercent: 0
    property string progressMessage: ""
    property bool isBusy: downloadStatus === "downloading"

    readonly property var accentSwatches: [
        { name: "Blue",   hex: "#3385FF", idx: 0 },
        { name: "Red",    hex: "#FF5C6D", idx: 1 },
        { name: "Green",  hex: "#35BF56", idx: 2 },
        { name: "Purple", hex: "#8266FF", idx: 3 },
        { name: "Pink",   hex: "#CA64AC", idx: 4 },
        { name: "Orange", hex: "#FEA042", idx: 5 },
        { name: "Slate",  hex: "#4F596B", idx: 6 }
    ]

    ListModel { id: profilesModel }

    function loadHardware() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", setupWindow.daemonUrl + "/setup/hardware");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    var hw = data.hardware || {};
                    setupWindow.hardwareSummaryText = (hw.total_ram_gb || "8.0") + " GB RAM · "
                        + (hw.cpu_cores || 4) + " Cores · "
                        + (hw.gpu || "Integrated GPU") + " · "
                        + (hw.free_disk_gb || "?") + " GB Free";
                    setupWindow.selectedTier = hw.recommended_tier || "standard";
                    profilesModel.clear();
                    var list = data.profiles || [];
                    for (var i = 0; i < list.length; i++) {
                        profilesModel.append({
                            tier: list[i].tier || "standard",
                            title: list[i].title || "",
                            summary: list[i].summary || "",
                            downloadGb: list[i].download_gb || 0,
                            recommended: !!list[i].recommended
                        });
                    }
                } catch (e) {
                    setupWindow.hardwareSummaryText = "Could not parse hardware profile.";
                }
            } else if (xhr.readyState === XMLHttpRequest.DONE) {
                setupWindow.hardwareSummaryText = "Waiting for odyssey-daemon...";
            }
        };
        xhr.send();
    }

    function applyAppearance(darkMode, accentIndex) {
        setupWindow.selectedDarkMode = darkMode;
        setupWindow.selectedAccentIndex = accentIndex;
        var xhr = new XMLHttpRequest();
        xhr.open("POST", setupWindow.daemonUrl + "/appearance/theme");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    if (data.state) {
                        Theme.applyDaemonStatus(data.state);
                    }
                } catch (e) {}
            }
        };
        xhr.send(JSON.stringify({ dark_mode: darkMode, accent_index: accentIndex }));
    }

    function startDownload() {
        if (setupWindow.isBusy) {
            return;
        }
        setupWindow.downloadStatus = "downloading";
        setupWindow.progressMessage = "Starting model download...";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", setupWindow.daemonUrl + "/setup/download");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    try {
                        var data = JSON.parse(xhr.responseText);
                        setupWindow.downloadStatus = data.status || "downloading";
                        setupWindow.downloadPercent = data.percent || 0;
                        setupWindow.progressMessage = data.message || "";
                        if (setupWindow.downloadStatus === "completed") {
                            setupWindow.currentStep = 3;
                        } else {
                            pollTimer.start();
                        }
                    } catch (e) {
                        setupWindow.downloadStatus = "error";
                        setupWindow.progressMessage = "Invalid daemon response.";
                    }
                } else {
                    setupWindow.downloadStatus = "error";
                    setupWindow.progressMessage = "Failed to start download (HTTP " + xhr.status + ").";
                }
            }
        };
        xhr.send(JSON.stringify({ tier: setupWindow.selectedTier }));
    }

    function skipAiSetup() {
        if (setupWindow.isBusy) {
            return;
        }
        var xhr = new XMLHttpRequest();
        xhr.open("POST", setupWindow.daemonUrl + "/setup/skip");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                setupWindow.downloadStatus = "skipped";
                setupWindow.currentStep = 3;
            }
        };
        xhr.send("{}");
    }

    Timer {
        id: pollTimer
        interval: 800
        repeat: true
        onTriggered: {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", setupWindow.daemonUrl + "/setup/progress");
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                    try {
                        var data = JSON.parse(xhr.responseText);
                        setupWindow.downloadStatus = data.status || "downloading";
                        setupWindow.downloadPercent = data.percent || 0;
                        setupWindow.progressMessage = data.message || "";
                        if (setupWindow.downloadStatus === "completed" || setupWindow.downloadStatus === "error") {
                            pollTimer.stop();
                            if (setupWindow.downloadStatus === "completed") {
                                setupWindow.currentStep = 3;
                            }
                        }
                    } catch (e) {}
                }
            };
            xhr.send();
        }
    }

    Component.onCompleted: {
        loadHardware();
    }

    // Subtle ambient top glow matching macOS Setup Assistant aesthetic
    Rectangle {
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width * 0.9
        height: 220
        opacity: Theme.darkMode ? 0.14 : 0.10
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.highlight }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Main centered step content
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: setupWindow.currentStep

            // STEP 0: Welcome (macOS Setup Assistant hero)
            Item {
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 72, 600)
                    spacing: 18

                    // Odyssey OS App Emblem
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 76
                        height: 76
                        radius: 20
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.lighter(Theme.highlight, 1.18) }
                            GradientStop { position: 1.0; color: Qt.darker(Theme.highlight, 1.25) }
                        }
                        border.color: Qt.rgba(1, 1, 1, Theme.darkMode ? 0.22 : 0.45)
                        border.width: 1

                        Canvas {
                            anchors.centerIn: parent
                            width: 40
                            height: 40
                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.reset();
                                ctx.fillStyle = "#FFFFFF";
                                ctx.beginPath();
                                ctx.moveTo(20, 3);
                                ctx.quadraticCurveTo(22, 18, 37, 20);
                                ctx.quadraticCurveTo(22, 22, 20, 37);
                                ctx.quadraticCurveTo(18, 22, 3, 20);
                                ctx.quadraticCurveTo(18, 18, 20, 3);
                                ctx.closePath();
                                ctx.fill();
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "Welcome to Odyssey OS"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 28
                            font.weight: Font.Bold
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 480
                            Layout.alignment: Qt.AlignHCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: "A clean Cutefish Wayland desktop with built-in local AI, Chromium, and seamless Linux, Windows, and Android app support."
                            color: Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            lineHeight: 1.35
                            wrapMode: Text.Wrap
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 10
                        spacing: 12

                        Repeater {
                            model: [
                                { badge: "AI",  tint: "#3385FF", title: "100% Offline AI",  desc: "Local LLM & screen vision" },
                                { badge: "UI",  tint: "#8266FF", title: "Cutefish Desktop", desc: "Smooth Light & Dark Wayland" },
                                { badge: "APP", tint: "#35BF56", title: "Universal Apps",   desc: "APT · Flathub · Wine · Android" }
                            ]
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 180
                                height: 102
                                radius: 14
                                color: Theme.darkMode ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(1, 1, 1, 0.78)
                                border.color: Theme.cardBorder
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 6

                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 30
                                        height: 22
                                        radius: 7
                                        color: Qt.rgba(Qt.color(modelData.tint).r, Qt.color(modelData.tint).g, Qt.color(modelData.tint).b, Theme.darkMode ? 0.22 : 0.14)
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.badge
                                            color: modelData.tint
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.title
                                        color: Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.desc
                                        color: Theme.disabledText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // STEP 1: Appearance (macOS Light/Dark mini-desktop preview + Accent)
            Item {
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 72, 580)
                    spacing: 20

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "Choose Your Look"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 24
                            font.weight: Font.Bold
                        }

                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "Select light or dark appearance and an accent color. Changes apply live."
                            color: Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        Repeater {
                            model: [
                                { label: "Light", dark: false, wallTop: "#C6D5F7", wallBot: "#EED7DE", bar: "#EBFFFFFF", win: "#FFFFFF", winBar: "#F2F3F7", fg: "#323238" },
                                { label: "Dark",  dark: true,  wallTop: "#282C3C", wallBot: "#3A2C3B", bar: "#CC1E1E20", win: "#28282B", winBar: "#323235", fg: "#FFFFFF" }
                            ]
                            delegate: ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                property bool selected: setupWindow.selectedDarkMode === modelData.dark

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 148
                                    radius: 14
                                    color: "transparent"
                                    border.color: parent.selected ? Theme.highlight : Theme.cardBorder
                                    border.width: parent.selected ? 2.5 : 1

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        radius: 10
                                        clip: true
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: modelData.wallTop }
                                            GradientStop { position: 1.0; color: modelData.wallBot }
                                        }

                                        // Mini top bar
                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            height: 12
                                            color: modelData.bar
                                        }

                                        // Mini macOS window
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: parent.width * 0.66
                                            height: parent.height * 0.56
                                            radius: 8
                                            color: modelData.win
                                            border.color: Qt.rgba(0, 0, 0, modelData.dark ? 0.35 : 0.10)
                                            border.width: 1

                                            Rectangle {
                                                anchors.top: parent.top
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                height: 16
                                                radius: 8
                                                color: modelData.winBar
                                                Rectangle {
                                                    anchors.bottom: parent.bottom
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    height: 8
                                                    color: parent.color
                                                }
                                                Row {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: 7
                                                    spacing: 4
                                                    Rectangle { width: 5; height: 5; radius: 2.5; color: "#FF5F57" }
                                                    Rectangle { width: 5; height: 5; radius: 2.5; color: "#FEBC2E" }
                                                    Rectangle { width: 5; height: 5; radius: 2.5; color: "#28C840" }
                                                }
                                            }

                                            // Mini accent pill inside window
                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                anchors.right: parent.right
                                                anchors.margins: 10
                                                width: 34
                                                height: 11
                                                radius: 5.5
                                                color: Theme.highlight
                                            }
                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.top: parent.top
                                                anchors.topMargin: 26
                                                anchors.leftMargin: 12
                                                width: 64
                                                height: 7
                                                radius: 3.5
                                                color: modelData.fg
                                                opacity: 0.45
                                            }
                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.top: parent.top
                                                anchors.topMargin: 38
                                                anchors.leftMargin: 12
                                                width: 44
                                                height: 6
                                                radius: 3
                                                color: modelData.fg
                                                opacity: 0.25
                                            }
                                        }

                                        // Mini dock
                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: 6
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: 68
                                            height: 10
                                            radius: 5
                                            color: modelData.bar
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: setupWindow.applyAppearance(modelData.dark, setupWindow.selectedAccentIndex)
                                    }
                                }

                                Label {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.label
                                    color: parent.selected ? Theme.text : Theme.disabledText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: parent.selected ? Font.DemiBold : Font.Normal
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 10

                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Accent Color"
                            color: Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 12
                            Repeater {
                                model: setupWindow.accentSwatches
                                delegate: Rectangle {
                                    width: 28
                                    height: 28
                                    radius: 14
                                    color: modelData.hex
                                    border.color: setupWindow.selectedAccentIndex === modelData.idx ? Theme.text : "transparent"
                                    border.width: 2

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: "#FFFFFF"
                                        visible: setupWindow.selectedAccentIndex === modelData.idx
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: setupWindow.applyAppearance(setupWindow.selectedDarkMode, modelData.idx)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // STEP 2: Hardware-Aware Local AI Download
            Item {
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 72, 580)
                    height: Math.min(parent.height - 32, 390)
                    spacing: 14

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "Set Up Local AI"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 24
                            font.weight: Font.Bold
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            radius: 999
                            color: Theme.darkMode ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.05)
                            border.color: Theme.cardBorder
                            border.width: 1
                            implicitWidth: hwLabel.implicitWidth + 22
                            implicitHeight: 26

                            Text {
                                id: hwLabel
                                anchors.centerIn: parent
                                text: setupWindow.hardwareSummaryText
                                color: Theme.disabledText
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }
                        }
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: profilesModel
                        spacing: 10
                        clip: true

                        delegate: Rectangle {
                            width: ListView.view.width
                            height: 80
                            radius: 13
                            property bool isSelected: setupWindow.selectedTier === tier
                            color: isSelected
                                ? Theme.highlightSoft
                                : (Theme.darkMode ? Qt.rgba(1, 1, 1, 0.04) : Qt.rgba(1, 1, 1, 0.78))
                            border.color: isSelected ? Theme.highlight : Theme.cardBorder
                            border.width: isSelected ? 1.5 : 1

                            MouseArea {
                                anchors.fill: parent
                                enabled: !setupWindow.isBusy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: setupWindow.selectedTier = tier
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    radius: 9
                                    color: parent.parent.isSelected ? Theme.highlight : "transparent"
                                    border.color: parent.parent.isSelected ? Theme.highlight : Theme.separator
                                    border.width: 1.5

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 6
                                        height: 6
                                        radius: 3
                                        color: "#FFFFFF"
                                        visible: parent.parent.parent.isSelected
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: title
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                        }
                                        Rectangle {
                                            visible: recommended
                                            radius: 6
                                            color: Theme.highlight
                                            implicitWidth: recTxt.implicitWidth + 12
                                            implicitHeight: 19
                                            Text {
                                                id: recTxt
                                                anchors.centerIn: parent
                                                text: "Recommended"
                                                color: Theme.highlightedText
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: summary
                                        color: Theme.disabledText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        wrapMode: Text.Wrap
                                    }
                                }

                                Text {
                                    text: downloadGb + " GB"
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: setupWindow.progressMessage.length > 0 || setupWindow.isBusy

                        ProgressBar {
                            Layout.fillWidth: true
                            from: 0
                            to: 100
                            value: setupWindow.downloadPercent
                        }

                        Text {
                            Layout.fillWidth: true
                            text: setupWindow.progressMessage + (setupWindow.isBusy ? (" (" + setupWindow.downloadPercent + "%)") : "")
                            color: setupWindow.downloadStatus === "error" ? Theme.destructive : Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // STEP 3: Ready to Go
            Item {
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 72, 540)
                    spacing: 16

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 56
                        height: 56
                        radius: 28
                        color: Qt.rgba(0.208, 0.749, 0.337, Theme.darkMode ? 0.22 : 0.14)
                        border.color: "#35BF56"
                        border.width: 1.5

                        Text {
                            anchors.centerIn: parent
                            text: "✓"
                            color: "#35BF56"
                            font.pixelSize: 24
                            font.weight: Font.Bold
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "You're All Set"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 26
                            font.weight: Font.Bold
                        }

                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "Three quick ways to get started on Odyssey OS:"
                            color: Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 10

                        Repeater {
                            model: [
                                { key: "⌘ Space", title: "Odyssey Summon", desc: "Ask questions, launch apps, or toggle settings anywhere." },
                                { key: "Screen",  title: "Screen Awareness", desc: "Share your active desktop with Odyssey in Summon or Chat." },
                                { key: "Apps",    title: "Software Center", desc: "Install Linux, Chromium, Wine, and Android apps in one place." }
                            ]
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 64
                                radius: 13
                                color: Theme.darkMode ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(1, 1, 1, 0.78)
                                border.color: Theme.cardBorder
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 14

                                    Rectangle {
                                        Layout.preferredWidth: 68
                                        Layout.preferredHeight: 32
                                        radius: 8
                                        color: Theme.highlightSoft
                                        border.color: Theme.highlightBorder
                                        border.width: 1

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.key
                                            color: Theme.highlight
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.title
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.desc
                                            color: Theme.disabledText
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // macOS Setup Assistant Footer Bar
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 64

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: Theme.headerSeparator
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 10

                Button {
                    id: backBtn
                    text: "Back"
                    visible: setupWindow.currentStep > 0 && setupWindow.currentStep < 3
                    enabled: !setupWindow.isBusy
                    implicitHeight: 34
                    leftPadding: 14
                    rightPadding: 14
                    onClicked: setupWindow.currentStep = Math.max(0, setupWindow.currentStep - 1)

                    contentItem: Text {
                        text: backBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 8
                        color: backBtn.down ? Theme.buttonPressed : (backBtn.hovered ? Theme.buttonHovered : Theme.secondBackground)
                        border.color: Theme.cardBorder
                        border.width: 1
                    }
                }

                Button {
                    id: skipBtn
                    text: "Skip for now"
                    visible: setupWindow.currentStep === 2
                    enabled: !setupWindow.isBusy
                    implicitHeight: 34
                    leftPadding: 10
                    rightPadding: 10
                    onClicked: setupWindow.skipAiSetup()

                    contentItem: Text {
                        text: skipBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: skipBtn.hovered ? Theme.text : Theme.disabledText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 8
                        color: skipBtn.hovered ? Theme.alternateBackground : "transparent"
                    }
                }

                Item { Layout.fillWidth: true }

                Button {
                    id: nextBtn
                    text: setupWindow.currentStep === 0
                        ? "Get Started"
                        : (setupWindow.currentStep === 1
                            ? "Continue"
                            : (setupWindow.currentStep === 2
                                ? (setupWindow.isBusy ? "Downloading..." : "Download & Continue")
                                : "Start Using Odyssey"))
                    enabled: !setupWindow.isBusy
                    implicitHeight: 34
                    leftPadding: 18
                    rightPadding: 18
                    onClicked: {
                        if (setupWindow.currentStep < 2) {
                            setupWindow.currentStep += 1;
                        } else if (setupWindow.currentStep === 2) {
                            setupWindow.startDownload();
                        } else {
                            Qt.quit();
                        }
                    }

                    contentItem: Text {
                        text: nextBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Theme.highlightedText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 8
                        color: !nextBtn.enabled
                            ? Theme.alternateBackground
                            : (nextBtn.down ? Theme.highlightPressed : Theme.highlight)
                    }
                }
            }

            // Centered macOS-style step indicator dots
            Row {
                anchors.centerIn: parent
                spacing: 7
                Repeater {
                    model: 4
                    delegate: Rectangle {
                        property bool active: setupWindow.currentStep === index
                        width: active ? 20 : 7
                        height: 7
                        radius: 3.5
                        color: active
                            ? Theme.highlight
                            : (setupWindow.currentStep > index ? Qt.rgba(Theme.highlight.r, Theme.highlight.g, Theme.highlight.b, 0.45) : Theme.separator)
                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }
    }
}
