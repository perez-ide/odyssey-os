import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: setupWindow
    width: 720
    height: 600
    minimumWidth: 600
    minimumHeight: 500
    visible: true
    title: "Odyssey OS Setup"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property int currentStep: 0 // 0: Welcome | 1: Appearance | 2: Local AI | 3: Ready
    property bool selectedDarkMode: Theme.darkMode
    property int selectedAccentIndex: 0
    property string hardwareSummaryText: "Scanning hardware specifications..."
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
                        + (hw.cpu_cores || 4) + " CPU cores · "
                        + (hw.gpu || "Integrated GPU") + " · "
                        + (hw.free_disk_gb || "?") + " GB free";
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

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Top step progress strip (Cutefish OOBE rhythm)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 60

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dialogMargin
                anchors.rightMargin: Theme.dialogMargin
                spacing: 12

                Label {
                    text: "Odyssey OS"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                Row {
                    spacing: 8
                    Repeater {
                        model: ["Welcome", "Appearance", "Local AI", "Ready"]
                        delegate: Rectangle {
                            property bool isActive: setupWindow.currentStep === index
                            property bool isPast: setupWindow.currentStep > index
                            height: 26
                            width: stepTxt.implicitWidth + 18
                            radius: 13
                            color: isActive ? Theme.highlight : (isPast ? Theme.highlightSoft : Theme.alternateBackground)
                            border.color: isPast ? Theme.highlightBorder : "transparent"
                            border.width: 1

                            Text {
                                id: stepTxt
                                anchors.centerIn: parent
                                text: (index + 1) + ". " + modelData
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: parent.isActive ? Font.DemiBold : Font.Normal
                                color: parent.isActive ? Theme.highlightedText : (parent.isPast ? Theme.highlight : Theme.disabledText)
                            }
                        }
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

        // Main step body
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.dialogMargin
            currentIndex: setupWindow.currentStep

            // STEP 0: Welcome
            ColumnLayout {
                spacing: 18

                Item { Layout.fillHeight: true }

                Image {
                    Layout.alignment: Qt.AlignHCenter
                    source: "../../desktop/plymouth/odyssey/logo.png"
                    fillMode: Image.PreserveAspectFit
                    Layout.preferredWidth: 300
                    Layout.preferredHeight: 74
                    visible: status === Image.Ready
                }

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Welcome to Odyssey OS"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                }

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.maximumWidth: 520
                    text: "A clean Cutefish 1.0 Wayland desktop with built-in local AI, WebKit browsing, and seamless Linux, Windows, and Android app support."
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 8
                    spacing: 12

                    Repeater {
                        model: [
                            { title: "100% Offline AI", desc: "Local LLM & Screen Vision" },
                            { title: "Cutefish 1.0 UI", desc: "Crisp Light & Dark Wayland" },
                            { title: "Universal Apps", desc: "APT · Flathub · Wine · Android" }
                        ]
                        delegate: Rectangle {
                            Layout.preferredWidth: 188
                            height: 76
                            radius: Theme.bigRadius
                            color: Theme.secondBackground
                            border.color: Theme.cardBorder
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                width: parent.width - 20
                                spacing: 4
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData.title
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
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

                Item { Layout.fillHeight: true }
            }

            // STEP 1: Appearance (Light/Dark + Cutefish Accent Color)
            ColumnLayout {
                spacing: 18

                Label {
                    text: "Choose Your Look"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                }

                Label {
                    text: "Pick a theme and accent color. Changes apply live across Cutefish and Odyssey apps."
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Repeater {
                        model: [
                            { label: "Light Mode", dark: false, bg: "#F5F6FA", card: "#FFFFFF", fg: "#323238" },
                            { label: "Dark Mode",  dark: true,  bg: "#1C1C1D", card: "#2C2C2D", fg: "#FFFFFF" }
                        ]
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 150
                            radius: Theme.bigRadius
                            property bool selected: setupWindow.selectedDarkMode === modelData.dark
                            color: selected ? Theme.highlightSoft : Theme.secondBackground
                            border.color: selected ? Theme.highlight : Theme.cardBorder
                            border.width: selected ? 2 : 1

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: setupWindow.applyAppearance(modelData.dark, setupWindow.selectedAccentIndex)
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 10

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.mediumRadius
                                    color: modelData.bg
                                    border.color: Theme.cardBorder
                                    border.width: 1

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width * 0.68
                                        height: parent.height * 0.54
                                        radius: Theme.smallRadius
                                        color: modelData.card
                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 8
                                            Rectangle {
                                                width: 14
                                                height: 14
                                                radius: 7
                                                color: Theme.highlight
                                            }
                                            Rectangle {
                                                width: 56
                                                height: 10
                                                radius: 5
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: modelData.fg
                                                opacity: 0.75
                                            }
                                        }
                                    }
                                }

                                Label {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: parent.parent.selected ? Font.DemiBold : Font.Normal
                                }
                            }
                        }
                    }
                }

                Label {
                    text: "Accent Color"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }

                RowLayout {
                    spacing: 12
                    Repeater {
                        model: setupWindow.accentSwatches
                        delegate: Rectangle {
                            width: 34
                            height: 34
                            radius: 17
                            color: modelData.hex
                            border.color: setupWindow.selectedAccentIndex === modelData.idx ? Theme.text : "transparent"
                            border.width: 2.5

                            Rectangle {
                                anchors.centerIn: parent
                                width: 10
                                height: 10
                                radius: 5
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
                    Item { Layout.fillWidth: true }
                }

                Item { Layout.fillHeight: true }
            }

            // STEP 2: Hardware-Aware Local AI Download
            ColumnLayout {
                spacing: Theme.cardGap

                Label {
                    text: "Set Up Local AI for Your PC"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                }

                Label {
                    text: setupWindow.hardwareSummaryText
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: profilesModel
                    spacing: Theme.cardGap
                    clip: true

                    delegate: Rectangle {
                        width: ListView.view.width
                        height: 84
                        radius: Theme.bigRadius
                        property bool isSelected: setupWindow.selectedTier === tier
                        color: isSelected ? Theme.highlightSoft : Theme.secondBackground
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
                            anchors.margins: Theme.cardPadH
                            spacing: Theme.cardGap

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
                                spacing: 4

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
                                        implicitHeight: 20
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

            // STEP 3: Ready to Go
            ColumnLayout {
                spacing: 16

                Item { Layout.fillHeight: true }

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "You're All Set!"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                }

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Here are three quick ways to get started on Odyssey OS:"
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 520
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 10

                    Repeater {
                        model: [
                            { title: "Meta + Space · Liquid Glass Spotlight", desc: "Summon Odyssey anywhere to ask questions, open apps, or toggle settings." },
                            { title: "Screen Awareness · Ask About Anything", desc: "Toggle 'Screen' in Summon or Assistant so Odyssey sees your active desktop." },
                            { title: "Software Center · Linux, Windows & Android", desc: "Browse curated APT/Flathub apps, Wine/Bottles, WebKit Browser, and Waydroid." }
                        ]
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 68
                            radius: Theme.bigRadius
                            color: Theme.secondBackground
                            border.color: Theme.cardBorder
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: Theme.cardPadH
                                spacing: 4
                                Text {
                                    text: modelData.title
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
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

                Item { Layout.fillHeight: true }
            }
        }

        // Bottom Navigation Bar
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 68

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: Theme.separator
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dialogMargin
                anchors.rightMargin: Theme.dialogMargin
                spacing: 10

                Button {
                    id: backBtn
                    text: "Back"
                    visible: setupWindow.currentStep > 0 && setupWindow.currentStep < 3
                    enabled: !setupWindow.isBusy
                    implicitHeight: 36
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
                        radius: Theme.smallRadius
                        color: backBtn.down ? Theme.buttonPressed : (backBtn.hovered ? Theme.buttonHovered : Theme.secondBackground)
                        border.color: Theme.separator
                        border.width: 1
                    }
                }

                Button {
                    id: skipBtn
                    text: "Skip for now"
                    visible: setupWindow.currentStep === 2
                    enabled: !setupWindow.isBusy
                    implicitHeight: 36
                    leftPadding: 14
                    rightPadding: 14
                    onClicked: setupWindow.skipAiSetup()

                    contentItem: Text {
                        text: skipBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.disabledText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: Theme.smallRadius
                        color: skipBtn.down ? Theme.buttonPressed : (skipBtn.hovered ? Theme.buttonHovered : Theme.secondBackground)
                        border.color: Theme.separator
                        border.width: 1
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
                    implicitHeight: 36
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
                        radius: Theme.smallRadius
                        color: !nextBtn.enabled
                            ? Theme.alternateBackground
                            : (nextBtn.down ? Theme.highlightPressed : Theme.highlight)
                    }
                }
            }
        }
    }
}
