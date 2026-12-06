import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: storeWindow
    width: 920
    height: 640
    minimumWidth: 660
    minimumHeight: 480
    visible: true
    title: "Odyssey Software Center"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property string activeSource: "all"       // all | apt | flatpak
    property string activeCategory: "discover" // discover | productivity | creative | media | developer | windows | android
    property var installedMap: ({})
    property bool isSearching: false
    property bool isAskingAi: false
    property bool isInstalling: false
    property string aiRecommendation: ""
    property string pendingConfirmationId: ""
    property string pendingReason: ""
    property string statusMessage: ""
    property bool statusIsError: false

    ListModel { id: appsModel }

    readonly property var curatedCatalog: [
        { name: "Firefox", packageName: "org.mozilla.firefox", appQuery: "firefox", source: "flatpak", category: "productivity", badge: "FF", badgeColor: "#FF7139", iconPath: "", summary: "Fast, private web browser by Mozilla (Flathub)" },
        { name: "LibreOffice", packageName: "org.libreoffice.LibreOffice", appQuery: "libreoffice", source: "flatpak", category: "productivity", badge: "LO", badgeColor: "#18A303", iconPath: "", summary: "Full office suite for documents, spreadsheets, and slides (Flathub)" },
        { name: "Obsidian", packageName: "md.obsidian.Obsidian", appQuery: "obsidian", source: "flatpak", category: "productivity", badge: "OB", badgeColor: "#7C3AED", iconPath: "", summary: "Connected markdown notes and personal knowledge base (Flathub)" },
        { name: "Thunderbird", packageName: "org.mozilla.Thunderbird", appQuery: "thunderbird", source: "flatpak", category: "productivity", badge: "TB", badgeColor: "#0A84FF", iconPath: "", summary: "Email, calendar, and contacts client (Flathub)" },
        { name: "Bitwarden", packageName: "com.bitwarden.desktop", appQuery: "bitwarden", source: "flatpak", category: "productivity", badge: "BW", badgeColor: "#175DDC", iconPath: "", summary: "Open-source password manager and vault (Flathub)" },

        { name: "GIMP", packageName: "org.gimp.GIMP", appQuery: "gimp", source: "flatpak", category: "creative", badge: "GP", badgeColor: "#6B5B45", iconPath: "", summary: "Photo retouching and image editing studio (Flathub)" },
        { name: "Kdenlive", packageName: "org.kde.kdenlive", appQuery: "kdenlive", source: "flatpak", category: "creative", badge: "KD", badgeColor: "#527EB2", iconPath: "", summary: "Multi-track timeline video editor (Flathub)" },
        { name: "Inkscape", packageName: "org.inkscape.Inkscape", appQuery: "inkscape", source: "flatpak", category: "creative", badge: "IK", badgeColor: "#323238", iconPath: "", summary: "Vector graphics and illustration editor (Flathub)" },
        { name: "Blender", packageName: "org.blender.Blender", appQuery: "blender", source: "flatpak", category: "creative", badge: "BL", badgeColor: "#EA7600", iconPath: "", summary: "3D modeling, animation, rendering, and VFX suite (Flathub)" },
        { name: "Audacity", packageName: "org.audacityteam.Audacity", appQuery: "audacity", source: "flatpak", category: "creative", badge: "AU", badgeColor: "#0000CC", iconPath: "", summary: "Multi-track audio recorder and editor (Flathub)" },

        { name: "VLC", packageName: "vlc", appQuery: "vlc", source: "apt", category: "media", badge: "VL", badgeColor: "#FF8800", iconPath: "", summary: "Plays virtually any video, audio file, or stream (Debian APT)" },
        { name: "OBS Studio", packageName: "com.obsproject.Studio", appQuery: "obs", source: "flatpak", category: "media", badge: "OB", badgeColor: "#302E31", iconPath: "", summary: "Screen recording and live streaming studio (Flathub)" },
        { name: "Spotify", packageName: "com.spotify.Client", appQuery: "spotify", source: "flatpak", category: "media", badge: "SP", badgeColor: "#1DB954", iconPath: "", summary: "Music and podcast streaming player (Flathub)" },

        { name: "Visual Studio Code", packageName: "com.visualstudio.code", appQuery: "code", source: "flatpak", category: "developer", badge: "VS", badgeColor: "#007ACC", iconPath: "", summary: "Code editor with debugging and extensions (Flathub)" },
        { name: "Git", packageName: "git", appQuery: "git", source: "apt", category: "developer", badge: "GT", badgeColor: "#F05032", iconPath: "", summary: "Fast distributed version control CLI (Debian APT)" },
        { name: "FileZilla", packageName: "org.filezillaproject.Filezilla", appQuery: "filezilla", source: "flatpak", category: "developer", badge: "FZ", badgeColor: "#BF0000", iconPath: "", summary: "FTP, FTPS, and SFTP file transfer client (Flathub)" },

        { name: "Bottles", packageName: "com.usebottles.bottles", appQuery: "bottles", source: "flatpak", category: "windows", badge: "BT", badgeColor: "#8266FF", iconPath: "", summary: "Run Windows software easily in isolated Wine environments (Flathub)" },
        { name: "Wine", packageName: "wine", appQuery: "wine", source: "apt", category: "windows", badge: "WN", badgeColor: "#722F37", iconPath: "", summary: "Compatibility layer to launch Windows .exe and .msi installers (Debian APT)" },

        { name: "Waydroid (Android)", packageName: "waydroid", appQuery: "waydroid", source: "apt", category: "android", badge: "AN", badgeColor: "#3DDC84", iconPath: "", summary: "Run Android apps seamlessly inside Cutefish Wayland" }
    ]

    function fetchInstalled() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", storeWindow.daemonUrl + "/packages/installed");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    var nextMap = {};
                    var aptList = data.apt || [];
                    for (var i = 0; i < aptList.length; i++) {
                        nextMap[aptList[i]] = true;
                    }
                    var fpList = data.flatpak || [];
                    for (var j = 0; j < fpList.length; j++) {
                        nextMap[fpList[j]] = true;
                    }
                    storeWindow.installedMap = nextMap;
                } catch (e) {}
            }
        };
        xhr.send();
    }

    function openApp(appName) {
        storeWindow.statusIsError = false;
        storeWindow.statusMessage = "Launching " + appName + "...";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", storeWindow.daemonUrl + "/apps/open");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            if (xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    if (data.executed) {
                        storeWindow.statusIsError = false;
                        storeWindow.statusMessage = "Opened " + (data.resolved_name || appName) + ".";
                    } else {
                        storeWindow.statusIsError = true;
                        storeWindow.statusMessage = data.error || ("Could not launch " + appName + ".");
                    }
                } catch (e) {
                    storeWindow.statusIsError = true;
                    storeWindow.statusMessage = "Invalid response launching app.";
                }
            } else {
                storeWindow.statusIsError = true;
                storeWindow.statusMessage = "Could not launch app (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ app_name: appName }));
    }

    function populateCatalog() {
        appsModel.clear();
        for (var i = 0; i < curatedCatalog.length; i++) {
            var item = curatedCatalog[i];
            var catOk = storeWindow.activeCategory === "discover" || item.category === storeWindow.activeCategory;
            var srcOk = storeWindow.activeSource === "all" || item.source === storeWindow.activeSource;
            if (catOk && srcOk) {
                appsModel.append(item);
            }
        }
    }

    function searchPackages(queryText) {
        var trimmed = (queryText || "").trim();
        if (trimmed.length === 0) {
            storeWindow.statusMessage = "";
            storeWindow.populateCatalog();
            return;
        }
        if (storeWindow.isSearching) {
            return;
        }
        storeWindow.isSearching = true;
        storeWindow.statusMessage = "";
        var url = storeWindow.daemonUrl + "/packages/search?q="
            + encodeURIComponent(trimmed)
            + "&source=" + encodeURIComponent(storeWindow.activeSource);
        var xhr = new XMLHttpRequest();
        xhr.open("GET", url);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            storeWindow.isSearching = false;
            if (xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    var pkgs = data.packages || [];
                    appsModel.clear();
                    for (var i = 0; i < pkgs.length; i++) {
                        var rawName = pkgs[i].name || pkgs[i].package_name || "App";
                        var src = pkgs[i].source || "apt";
                        appsModel.append({
                            name: rawName,
                            packageName: pkgs[i].package_name || rawName,
                            appQuery: rawName,
                            source: src,
                            category: "",
                            badge: rawName.slice(0, 2).toUpperCase(),
                            badgeColor: src === "flatpak" ? "#3385FF" : "#4F596B",
                            iconPath: pkgs[i].icon || "",
                            summary: pkgs[i].summary || ""
                        });
                    }
                    if (pkgs.length === 0) {
                        storeWindow.statusIsError = false;
                        storeWindow.statusMessage = "No matching APT or Flatpak packages found for '" + trimmed + "'.";
                    }
                } catch (e) {
                    storeWindow.statusIsError = true;
                    storeWindow.statusMessage = "Failed to parse package search response.";
                }
            } else {
                storeWindow.statusIsError = true;
                storeWindow.statusMessage = "Package search failed (HTTP " + xhr.status + ").";
            }
        };
        xhr.send();
    }

    function askAiSuggestions(queryText) {
        var trimmed = (queryText || "").trim();
        if (trimmed.length === 0 || storeWindow.isAskingAi) {
            return;
        }
        storeWindow.isAskingAi = true;
        storeWindow.aiRecommendation = "";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", storeWindow.daemonUrl + "/chat");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            storeWindow.isAskingAi = false;
            if (xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    if (data.state) {
                        Theme.applyDaemonStatus(data.state);
                    }
                    storeWindow.aiRecommendation = (data.reply || "").trim();
                } catch (e) {
                    storeWindow.aiRecommendation = "Could not parse AI recommendation.";
                }
            } else {
                storeWindow.aiRecommendation = "Odyssey daemon unreachable for AI suggestions.";
            }
        };
        xhr.send(JSON.stringify({
            prompt: "Recommend 2-3 good Debian/Linux (APT or Flatpak) apps for: " + trimmed + ". Keep it brief with package names.",
            model_tier: "fast",
            session_id: "store"
        }));
    }

    function requestInstall(pkg, source) {
        if (storeWindow.isInstalling) {
            return;
        }
        storeWindow.statusIsError = false;
        storeWindow.statusMessage = "";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", storeWindow.daemonUrl + "/packages/install");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            if (xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    if (data.status === "confirmation_required") {
                        storeWindow.pendingConfirmationId = data.confirmation_id || "";
                        storeWindow.pendingReason = data.reason || ("Confirm installing " + pkg + " from " + source + ".");
                    } else if (data.status === "executed") {
                        storeWindow.statusIsError = false;
                        storeWindow.statusMessage = "Installed " + pkg + " (" + source + ").";
                    } else {
                        storeWindow.statusIsError = true;
                        storeWindow.statusMessage = data.reason || "Install request was blocked.";
                    }
                } catch (e) {
                    storeWindow.statusIsError = true;
                    storeWindow.statusMessage = "Invalid daemon response for install request.";
                }
            } else {
                storeWindow.statusIsError = true;
                storeWindow.statusMessage = "Could not queue install (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ package_name: pkg, source: source }));
    }

    function resolveConfirmation(approved) {
        var confId = storeWindow.pendingConfirmationId;
        if (!confId || storeWindow.isInstalling) {
            return;
        }
        if (approved) {
            storeWindow.isInstalling = true;
            storeWindow.statusIsError = false;
            storeWindow.statusMessage = "Installing package...";
        }
        var xhr = new XMLHttpRequest();
        xhr.open("POST", storeWindow.daemonUrl + "/confirm");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            storeWindow.isInstalling = false;
            storeWindow.pendingConfirmationId = "";
            storeWindow.pendingReason = "";
            if (!approved) {
                storeWindow.statusIsError = false;
                storeWindow.statusMessage = "Installation cancelled.";
                return;
            }
            if (xhr.status === 200) {
                try {
                    var res = JSON.parse(xhr.responseText);
                    var out = res.output || {};
                    if (out.executed) {
                        storeWindow.statusIsError = false;
                        storeWindow.statusMessage = "Installed " + (out.package_name || "package") + " (" + (out.source || "") + ").";
                        storeWindow.fetchInstalled();
                    } else {
                        storeWindow.statusIsError = true;
                        storeWindow.statusMessage = "Install failed: " + (out.stderr || out.error || ("exit code " + out.returncode));
                    }
                } catch (e) {
                    storeWindow.statusIsError = true;
                    storeWindow.statusMessage = "Install finished with unparseable response.";
                }
            } else {
                storeWindow.statusIsError = true;
                storeWindow.statusMessage = "Confirmation failed (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ confirmation_id: confId, approved: approved }));
    }

    Component.onCompleted: {
        populateCatalog();
        fetchInstalled();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Header strip with Cutefish segmented source filter & 1px header hairline
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 62

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dialogMargin
                anchors.rightMargin: Theme.dialogMargin
                spacing: Theme.largeSpacing

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Label {
                        text: "Odyssey Software Center"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }

                    Label {
                        text: "Curated everyday apps, Flathub, and Debian APT"
                        color: Theme.disabledText
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                    }
                }

                // Cutefish SegmentedControl (All | APT | Flatpak)
                Rectangle {
                    Layout.preferredWidth: 224
                    Layout.preferredHeight: 32
                    radius: Theme.mediumRadius
                    color: Theme.segmentedTrack

                    Row {
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 2

                        Repeater {
                            model: [
                                { label: "All", value: "all" },
                                { label: "APT", value: "apt" },
                                { label: "Flatpak", value: "flatpak" }
                            ]

                            delegate: MouseArea {
                                width: (parent.width - 4) / 3
                                height: parent.height
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    storeWindow.activeSource = modelData.value;
                                    if (searchBox.text.trim().length > 0) {
                                        storeWindow.searchPackages(searchBox.text);
                                    } else {
                                        storeWindow.populateCatalog();
                                    }
                                }

                                property bool selected: storeWindow.activeSource === modelData.value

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
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Theme.headerSeparator
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.dialogMargin
            spacing: Theme.cardGap

            // Category pills for browsing curated apps
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: searchBox.text.trim().length === 0

                Repeater {
                    model: [
                        { label: "Discover", value: "discover" },
                        { label: "Productivity", value: "productivity" },
                        { label: "Creative", value: "creative" },
                        { label: "Media", value: "media" },
                        { label: "Developer", value: "developer" },
                        { label: "Windows Apps", value: "windows" },
                        { label: "Android", value: "android" }
                    ]

                    delegate: Button {
                        id: catBtn
                        text: modelData.label
                        property bool selected: storeWindow.activeCategory === modelData.value
                        implicitHeight: 30
                        leftPadding: 12
                        rightPadding: 12
                        onClicked: {
                            storeWindow.activeCategory = modelData.value;
                            storeWindow.populateCatalog();
                        }

                        contentItem: Text {
                            text: catBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: catBtn.selected ? Font.DemiBold : Font.Normal
                            color: catBtn.selected ? Theme.highlightedText : Theme.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            radius: Theme.smallRadius
                            color: catBtn.selected
                                ? Theme.highlight
                                : (catBtn.hovered ? Theme.alternateBackground : Theme.secondBackground)
                            border.color: catBtn.selected ? Theme.highlight : Theme.cardBorder
                            border.width: 1
                        }
                    }
                }

                Item { Layout.fillWidth: true }
            }

            // Search + Ask AI row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: Theme.smallRadius
                    color: Theme.secondBackground
                    border.color: searchBox.activeFocus ? Theme.highlight : Theme.fieldBorder
                    border.width: searchBox.activeFocus ? 1.5 : 1

                    TextField {
                        id: searchBox
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        placeholderText: "Search apps or describe what you need (e.g. 'vlc' or 'video editor')..."
                        placeholderTextColor: Theme.placeholderText
                        color: Theme.text
                        selectionColor: Theme.selectionColor
                        selectedTextColor: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        background: Item {}
                        onAccepted: storeWindow.searchPackages(text)
                        onTextChanged: {
                            if (text.trim().length === 0) {
                                storeWindow.statusMessage = "";
                                storeWindow.populateCatalog();
                            }
                        }
                    }
                }

                Button {
                    id: searchBtn
                    text: storeWindow.isSearching ? "Searching..." : "Search"
                    enabled: !storeWindow.isSearching
                    implicitHeight: 38
                    leftPadding: 16
                    rightPadding: 16
                    onClicked: storeWindow.searchPackages(searchBox.text)

                    contentItem: Text {
                        text: searchBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Theme.highlightedText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: Theme.mediumRadius
                        color: searchBtn.down ? Theme.highlightPressed : Theme.highlight
                    }
                }

                Button {
                    id: aiBtn
                    text: storeWindow.isAskingAi ? "Thinking..." : "Ask AI"
                    enabled: !storeWindow.isAskingAi && searchBox.text.trim().length > 0
                    implicitHeight: 38
                    leftPadding: 14
                    rightPadding: 14
                    onClicked: storeWindow.askAiSuggestions(searchBox.text)

                    contentItem: Text {
                        text: aiBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: aiBtn.enabled ? Theme.text : Theme.disabledText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: Theme.mediumRadius
                        color: !aiBtn.enabled
                            ? Theme.alternateBackground
                            : (aiBtn.down ? Theme.buttonPressed : (aiBtn.hovered ? Theme.buttonHovered : Theme.secondBackground))
                        border.color: Theme.separator
                        border.width: 1
                    }
                }
            }

            // AI suggestion card
            Rectangle {
                visible: storeWindow.aiRecommendation.length > 0
                Layout.fillWidth: true
                implicitHeight: aiRecCol.implicitHeight + (Theme.cardPadV * 2)
                radius: Theme.bigRadius
                color: Theme.highlightSoft
                border.color: Theme.highlightBorder
                border.width: 1

                Column {
                    id: aiRecCol
                    anchors.fill: parent
                    anchors.leftMargin: Theme.cardPadH
                    anchors.rightMargin: Theme.cardPadH
                    anchors.topMargin: Theme.cardPadV
                    anchors.bottomMargin: Theme.cardPadV
                    spacing: 6

                    RowLayout {
                        width: parent.width
                        Text {
                            Layout.fillWidth: true
                            text: "Odyssey AI Recommendations"
                            color: Theme.highlight
                            font.family: Theme.fontFamily
                            font.weight: Font.DemiBold
                            font.pixelSize: 12
                        }
                        Button {
                            id: dismissAiBtn
                            text: "×"
                            implicitWidth: 22
                            implicitHeight: 22
                            onClicked: storeWindow.aiRecommendation = ""
                            contentItem: Text {
                                text: dismissAiBtn.text
                                color: Theme.disabledText
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                radius: Theme.smallSpacing
                                color: dismissAiBtn.hovered ? Theme.buttonHovered : "transparent"
                            }
                        }
                    }

                    TextEdit {
                        width: parent.width
                        text: storeWindow.aiRecommendation
                        readOnly: true
                        selectByMouse: true
                        selectionColor: Theme.selectionColor
                        selectedTextColor: Theme.text
                        wrapMode: TextEdit.Wrap
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                    }
                }
            }

            // Confirmation banner (Deny left / Approve right per Cutefish design-rules.md)
            Rectangle {
                visible: storeWindow.pendingConfirmationId.length > 0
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
                        text: storeWindow.pendingReason
                        color: Theme.warningText
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }

                    Button {
                        id: storeDenyBtn
                        text: "Deny"
                        enabled: !storeWindow.isInstalling
                        implicitHeight: 32
                        leftPadding: 12
                        rightPadding: 12
                        onClicked: storeWindow.resolveConfirmation(false)
                        contentItem: Text {
                            text: storeDenyBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: Theme.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: Theme.smallRadius
                            color: storeDenyBtn.down ? Theme.buttonPressed : Theme.secondBackground
                            border.color: Theme.separator
                            border.width: 1
                        }
                    }

                    Button {
                        id: storeApproveBtn
                        text: "Approve"
                        enabled: !storeWindow.isInstalling
                        implicitHeight: 32
                        leftPadding: 14
                        rightPadding: 14
                        onClicked: storeWindow.resolveConfirmation(true)
                        contentItem: Text {
                            text: storeApproveBtn.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: Theme.highlightedText
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            radius: Theme.smallRadius
                            color: storeApproveBtn.down ? Theme.highlightPressed : Theme.highlight
                        }
                    }
                }
            }

            // Status / progress banner
            Rectangle {
                visible: storeWindow.statusMessage.length > 0 || storeWindow.isInstalling
                Layout.fillWidth: true
                height: 40
                radius: Theme.mediumRadius
                color: storeWindow.statusIsError ? Theme.destructiveSoft : Theme.secondBackground
                border.color: storeWindow.statusIsError ? Theme.destructiveBorder : Theme.cardBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.cardPadH
                    anchors.rightMargin: Theme.cardPadH
                    spacing: 8

                    BusyIndicator {
                        running: storeWindow.isInstalling
                        visible: running
                        implicitWidth: 16
                        implicitHeight: 16
                    }

                    Text {
                        Layout.fillWidth: true
                        text: storeWindow.statusMessage
                        color: storeWindow.statusIsError ? Theme.destructive : Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        elide: Text.ElideRight
                    }
                }
            }

            // Apps / packages card list
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                model: appsModel
                spacing: Theme.cardGap
                clip: true
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    width: ListView.view.width
                    height: 70
                    radius: Theme.bigRadius
                    color: Theme.secondBackground
                    border.color: Theme.cardBorder
                    border.width: 1

                    property bool isInstalled: !!storeWindow.installedMap[packageName]

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.cardPadH
                        anchors.rightMargin: Theme.cardPadH
                        anchors.topMargin: Theme.cardPadV
                        anchors.bottomMargin: Theme.cardPadV
                        spacing: Theme.cardGap

                        // Real app icon image when available, with Cutefish color badge fallback
                        Rectangle {
                            Layout.preferredWidth: 42
                            Layout.preferredHeight: 42
                            radius: Theme.mediumRadius
                            color: iconImg.status === Image.Ready ? "transparent" : (badgeColor || Theme.highlight)

                            Image {
                                id: iconImg
                                anchors.fill: parent
                                source: iconPath || ""
                                fillMode: Image.PreserveAspectFit
                                visible: status === Image.Ready
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: iconImg.status !== Image.Ready
                                text: badge || name.slice(0, 2).toUpperCase()
                                color: "#FFFFFF"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: 4

                            RowLayout {
                                spacing: 8
                                Text {
                                    text: name
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.weight: Font.DemiBold
                                    font.pixelSize: 14
                                }
                                Rectangle {
                                    radius: 6
                                    color: source === "flatpak" ? Theme.badgeFlatpakBg : Theme.badgeAptBg
                                    implicitWidth: badgeTxt.implicitWidth + 12
                                    implicitHeight: 20
                                    Text {
                                        id: badgeTxt
                                        anchors.centerIn: parent
                                        text: source.toUpperCase()
                                        color: source === "flatpak" ? Theme.badgeFlatpakText : Theme.badgeAptText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                                Rectangle {
                                    visible: isInstalled
                                    radius: 6
                                    color: Theme.highlightSoft
                                    border.color: Theme.highlightBorder
                                    border.width: 1
                                    implicitWidth: installedTxt.implicitWidth + 12
                                    implicitHeight: 20
                                    Text {
                                        id: installedTxt
                                        anchors.centerIn: parent
                                        text: "Installed"
                                        color: Theme.highlight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                                Text {
                                    visible: packageName !== name
                                    text: packageName
                                    color: Theme.disabledText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                }
                            }

                            Text {
                                width: parent.width
                                text: summary
                                color: Theme.disabledText
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        Button {
                            id: actionBtn
                            text: isInstalled ? "Open" : "Install"
                            enabled: !storeWindow.isInstalling
                            implicitHeight: 32
                            leftPadding: 14
                            rightPadding: 14
                            onClicked: {
                                if (isInstalled) {
                                    storeWindow.openApp(appQuery || name);
                                } else {
                                    storeWindow.requestInstall(packageName, source);
                                }
                            }

                            contentItem: Text {
                                text: actionBtn.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: isInstalled
                                    ? Theme.text
                                    : (actionBtn.enabled ? Theme.highlightedText : Theme.disabledText)
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: Theme.smallRadius
                                color: isInstalled
                                    ? (actionBtn.down ? Theme.buttonPressed : (actionBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground))
                                    : (!actionBtn.enabled
                                        ? Theme.alternateBackground
                                        : (actionBtn.down ? Theme.highlightPressed : Theme.highlight))
                                border.color: isInstalled ? Theme.separator : "transparent"
                                border.width: isInstalled ? 1 : 0
                            }
                        }
                    }
                }
            }
        }
    }
}
