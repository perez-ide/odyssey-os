import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: storeWindow
    width: 980
    height: 680
    minimumWidth: 740
    minimumHeight: 520
    visible: true
    title: "App Store"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property string activeSource: "all"        // all | apt | flatpak
    property string activeCategory: "discover" // discover | productivity | creative | media | developer | compatibility | installed
    property var installedMap: ({})
    property var installedAppImages: []
    property var installedFlatpaks: []
    property bool isSearching: false
    property bool isAskingAi: false
    property string installingPkg: ""
    property string installStatusText: ""
    property bool installStatusIsError: false
    property string aiRecommendation: ""

    property string pendingConfirmationId: ""
    property string pendingActionType: "install"
    property string pendingAppName: ""
    property string pendingPackageName: ""
    property string pendingSource: ""
    property string pendingIconKey: ""
    property string pendingIconPath: ""
    property string pendingReason: ""

    ListModel { id: appsModel }

    readonly property var sidebarItems: [
        { label: "Discover",          value: "discover",      glyph: "★", color: "#3385FF" },
        { label: "Work",              value: "productivity",  glyph: "◫", color: "#0A84FF" },
        { label: "Create",            value: "creative",      glyph: "✦", color: "#FF6B2C" },
        { label: "Play & Media",      value: "media",         glyph: "▶", color: "#E11D48" },
        { label: "Develop",           value: "developer",     glyph: "</>", color: "#6366F1" },
        { label: "Windows & Android", value: "compatibility", glyph: "⊞", color: "#10B981" },
        { label: "Installed",         value: "installed",     glyph: "✓", color: "#35BF56" }
    ]

    readonly property var curatedCatalog: [
        { name: "Firefox", packageName: "firefox-esr", appQuery: "firefox", source: "apt", category: "productivity", iconKey: "firefox", badge: "FF", badgeColor: "#FF7139", iconPath: "", summary: "Fast, private web browser by Mozilla" },
        { name: "Chromium", packageName: "chromium", appQuery: "chromium", source: "apt", category: "productivity", iconKey: "chromium", badge: "CR", badgeColor: "#4285F4", iconPath: "", summary: "Open-source browser with full Chrome extension support" },
        { name: "LibreOffice", packageName: "libreoffice", appQuery: "libreoffice", source: "apt", category: "productivity", iconKey: "libreoffice", badge: "LO", badgeColor: "#18A303", iconPath: "", summary: "Documents, spreadsheets, and presentations suite" },
        { name: "Obsidian", packageName: "md.obsidian.Obsidian", appQuery: "obsidian", source: "flatpak", iconKey: "obsidian", category: "productivity", badge: "OB", badgeColor: "#7C3AED", iconPath: "", summary: "Connected markdown notes and knowledge vault" },
        { name: "Thunderbird", packageName: "thunderbird", appQuery: "thunderbird", source: "apt", category: "productivity", iconKey: "thunderbird", badge: "TB", badgeColor: "#0A84FF", iconPath: "", summary: "Email, calendar, and contacts client" },
        { name: "Bitwarden", packageName: "com.bitwarden.desktop", appQuery: "bitwarden", source: "flatpak", iconKey: "bitwarden", category: "productivity", badge: "BW", badgeColor: "#175DDC", iconPath: "", summary: "Encrypted open-source password vault" },

        { name: "GIMP", packageName: "gimp", appQuery: "gimp", source: "apt", category: "creative", iconKey: "gimp", badge: "GP", badgeColor: "#6B5B45", iconPath: "", summary: "Photo retouching and raster image studio" },
        { name: "Kdenlive", packageName: "kdenlive", appQuery: "kdenlive", source: "apt", category: "creative", iconKey: "kdenlive", badge: "KD", badgeColor: "#527EB2", iconPath: "", summary: "Multi-track timeline video editor" },
        { name: "Inkscape", packageName: "inkscape", appQuery: "inkscape", source: "apt", category: "creative", iconKey: "inkscape", badge: "IK", badgeColor: "#323238", iconPath: "", summary: "Vector graphics and SVG illustration editor" },
        { name: "Blender", packageName: "blender", appQuery: "blender", source: "apt", category: "creative", iconKey: "blender", badge: "BL", badgeColor: "#EA7600", iconPath: "", summary: "3D modeling, animation, and rendering suite" },
        { name: "Audacity", packageName: "audacity", appQuery: "audacity", source: "apt", category: "creative", iconKey: "audacity", badge: "AU", badgeColor: "#1D4ED8", iconPath: "", summary: "Multi-track audio recorder and editor" },

        { name: "VLC", packageName: "vlc", appQuery: "vlc", source: "apt", category: "media", iconKey: "vlc", badge: "VL", badgeColor: "#FF8800", iconPath: "", summary: "Universal video, audio, and stream player" },
        { name: "OBS Studio", packageName: "obs-studio", appQuery: "obs", source: "apt", category: "media", iconKey: "obs", badge: "OB", badgeColor: "#302E31", iconPath: "", summary: "Screen recording and live streaming studio" },
        { name: "Spotify", packageName: "com.spotify.Client", appQuery: "spotify", source: "flatpak", category: "media", iconKey: "spotify", badge: "SP", badgeColor: "#1DB954", iconPath: "", summary: "Music and podcast streaming player" },

        { name: "Visual Studio Code", packageName: "com.visualstudio.code", appQuery: "code", source: "flatpak", category: "developer", iconKey: "vscode", badge: "VS", badgeColor: "#007ACC", iconPath: "", summary: "Code editor with IntelliSense and debugging" },
        { name: "Git", packageName: "git", appQuery: "git", source: "apt", category: "developer", iconKey: "git", badge: "GT", badgeColor: "#F05032", iconPath: "", summary: "Distributed version control CLI" },
        { name: "FileZilla", packageName: "filezilla", appQuery: "filezilla", source: "apt", category: "developer", iconKey: "filezilla", badge: "FZ", badgeColor: "#BF0000", iconPath: "", summary: "Fast FTP, FTPS, and SFTP file transfer" },

        { name: "Waydroid (Android)", packageName: "waydroid", appQuery: "waydroid", source: "apt", category: "compatibility", iconKey: "waydroid", badge: "AN", badgeColor: "#3DDC84", iconPath: "", summary: "Run Android apps seamlessly inside Cutefish Wayland" },
        { name: "Bottles", packageName: "com.usebottles.bottles", appQuery: "bottles", source: "flatpak", category: "compatibility", iconKey: "bottles", badge: "BT", badgeColor: "#8266FF", iconPath: "", summary: "Run Windows software in isolated Wine prefixes" },
        { name: "Wine", packageName: "wine", appQuery: "wine", source: "apt", category: "compatibility", iconKey: "wine", badge: "WN", badgeColor: "#722F37", iconPath: "", summary: "Compatibility layer for Windows .exe & .msi apps" }
    ]

    function sectionTitle() {
        if (searchBox.text.trim().length > 0) {
            return "Results for \"" + searchBox.text.trim() + "\"";
        }
        for (var i = 0; i < sidebarItems.length; i++) {
            if (sidebarItems[i].value === activeCategory) {
                return sidebarItems[i].label;
            }
        }
        return "Discover";
    }

    function iconUrlFor(iconKey, iconPath) {
        if (iconKey && iconKey.length > 0) {
            return Qt.resolvedUrl("icons/" + iconKey + ".svg");
        }
        return iconPath || "";
    }

    function populateCatalog() {
        appsModel.clear();
        for (var i = 0; i < curatedCatalog.length; i++) {
            var item = curatedCatalog[i];
            var isInstalled = !!storeWindow.installedMap[item.packageName];
            var catOk = false;
            if (storeWindow.activeCategory === "discover") {
                catOk = true;
            } else if (storeWindow.activeCategory === "installed") {
                catOk = isInstalled;
            } else {
                catOk = item.category === storeWindow.activeCategory;
            }
            var srcOk = storeWindow.activeSource === "all" || item.source === storeWindow.activeSource;
            if (catOk && srcOk) {
                appsModel.append(item);
            }
        }
        if (storeWindow.activeCategory === "installed") {
            var curatedSeen = {};
            for (var c = 0; c < curatedCatalog.length; c++) {
                curatedSeen[curatedCatalog[c].packageName] = true;
            }
            if (storeWindow.activeSource === "all") {
                for (var a = 0; a < storeWindow.installedAppImages.length; a++) {
                    var ai = storeWindow.installedAppImages[a];
                    var aiName = ai.name || ai.package_name || "AppImage";
                    appsModel.append({
                        name: aiName,
                        packageName: ai.package_name || aiName,
                        appQuery: aiName,
                        source: "appimage",
                        category: "installed",
                        iconKey: "",
                        badge: aiName.slice(0, 2).toUpperCase(),
                        badgeColor: "#0D7A58",
                        iconPath: ai.icon || "",
                        summary: "Installed AppImage"
                    });
                }
            }
            if (storeWindow.activeSource === "all" || storeWindow.activeSource === "flatpak") {
                for (var f = 0; f < storeWindow.installedFlatpaks.length; f++) {
                    var fpId = storeWindow.installedFlatpaks[f];
                    if (curatedSeen[fpId]) {
                        continue;
                    }
                    var fpShort = fpId.split(".").pop() || fpId;
                    appsModel.append({
                        name: fpShort,
                        packageName: fpId,
                        appQuery: fpShort,
                        source: "flatpak",
                        category: "installed",
                        iconKey: "",
                        badge: fpShort.slice(0, 2).toUpperCase(),
                        badgeColor: "#3385FF",
                        iconPath: "",
                        summary: fpId
                    });
                }
            }
        }
    }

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
                    var aiList = data.appimage || [];
                    for (var k = 0; k < aiList.length; k++) {
                        if (aiList[k] && aiList[k].package_name) {
                            nextMap[aiList[k].package_name] = true;
                        }
                    }
                    storeWindow.installedAppImages = aiList;
                    storeWindow.installedFlatpaks = fpList;
                    storeWindow.installedMap = nextMap;
                    if (storeWindow.activeCategory === "installed" && searchBox.text.trim().length === 0) {
                        storeWindow.populateCatalog();
                    }
                } catch (e) {}
            }
        };
        xhr.send();
    }

    function searchPackages(queryText) {
        var trimmed = (queryText || "").trim();
        if (trimmed.length === 0) {
            storeWindow.installStatusText = "";
            storeWindow.populateCatalog();
            return;
        }
        if (storeWindow.isSearching) {
            return;
        }
        storeWindow.isSearching = true;
        storeWindow.installStatusText = "";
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
                            iconKey: "",
                            badge: rawName.slice(0, 2).toUpperCase(),
                            badgeColor: src === "flatpak" ? "#3385FF" : "#4F596B",
                            iconPath: pkgs[i].icon || "",
                            summary: pkgs[i].summary || ""
                        });
                    }
                    if (pkgs.length === 0) {
                        storeWindow.installStatusIsError = false;
                        storeWindow.installStatusText = "No matching apps found for '" + trimmed + "'.";
                    }
                } catch (e) {
                    storeWindow.installStatusIsError = true;
                    storeWindow.installStatusText = "Failed to parse package search response.";
                }
            } else {
                storeWindow.installStatusIsError = true;
                storeWindow.installStatusText = "Package search failed (HTTP " + xhr.status + ").";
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
            prompt: "Recommend 2-3 good Debian/Linux (APT or Flatpak) apps for: " + trimmed + ". Keep it concise with package names.",
            model_tier: "fast",
            session_id: "store"
        }));
    }

    function openApp(appName) {
        storeWindow.installStatusIsError = false;
        storeWindow.installStatusText = "Opening " + appName + "...";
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
                        storeWindow.installStatusIsError = false;
                        storeWindow.installStatusText = "Opened " + (data.resolved_name || appName) + ".";
                    } else {
                        storeWindow.installStatusIsError = true;
                        storeWindow.installStatusText = data.error || ("Could not launch " + appName + ".");
                    }
                } catch (e) {
                    storeWindow.installStatusIsError = true;
                    storeWindow.installStatusText = "Invalid response launching app.";
                }
            } else {
                storeWindow.installStatusIsError = true;
                storeWindow.installStatusText = "Could not launch app (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ app_name: appName }));
    }

    function requestInstall(appName, pkg, source, iconKey) {
        if (storeWindow.installingPkg.length > 0) {
            return;
        }
        storeWindow.installStatusIsError = false;
        storeWindow.installStatusText = "";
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
                        storeWindow.pendingActionType = "install";
                        storeWindow.pendingAppName = appName || pkg;
                        storeWindow.pendingPackageName = pkg;
                        storeWindow.pendingSource = source;
                        storeWindow.pendingIconKey = iconKey || "";
                        storeWindow.pendingIconPath = "";
                        storeWindow.pendingReason = data.reason || ("Install " + (appName || pkg) + " via " + source.toUpperCase() + "?");
                        confirmSheet.open();
                    } else if (data.status === "executed") {
                        storeWindow.installStatusIsError = false;
                        storeWindow.installStatusText = "Installed " + (appName || pkg) + ".";
                        storeWindow.fetchInstalled();
                    } else {
                        storeWindow.installStatusIsError = true;
                        storeWindow.installStatusText = data.reason || "Install request was blocked.";
                    }
                } catch (e) {
                    storeWindow.installStatusIsError = true;
                    storeWindow.installStatusText = "Invalid daemon response.";
                }
            } else {
                storeWindow.installStatusIsError = true;
                storeWindow.installStatusText = "Could not queue install (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ package_name: pkg, source: source }));
    }

    function requestUninstall(appName, pkg, source, iconKey, iconPath) {
        if (storeWindow.installingPkg.length > 0) {
            return;
        }
        storeWindow.installStatusIsError = false;
        storeWindow.installStatusText = "";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", storeWindow.daemonUrl + "/packages/uninstall");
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
                        storeWindow.pendingActionType = "uninstall";
                        storeWindow.pendingAppName = appName || pkg;
                        storeWindow.pendingPackageName = pkg;
                        storeWindow.pendingSource = source;
                        storeWindow.pendingIconKey = iconKey || "";
                        storeWindow.pendingIconPath = iconPath || "";
                        storeWindow.pendingReason = "Delete " + (appName || pkg) + " (" + source.toUpperCase() + ") from this system?";
                        confirmSheet.open();
                    } else if (data.status === "executed") {
                        storeWindow.installStatusIsError = false;
                        storeWindow.installStatusText = "Deleted " + (appName || pkg) + ".";
                        storeWindow.fetchInstalled();
                    } else {
                        storeWindow.installStatusIsError = true;
                        storeWindow.installStatusText = data.reason || "Delete request was blocked.";
                    }
                } catch (e) {
                    storeWindow.installStatusIsError = true;
                    storeWindow.installStatusText = "Invalid daemon response.";
                }
            } else {
                storeWindow.installStatusIsError = true;
                storeWindow.installStatusText = "Could not delete app (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ package_name: pkg, source: source }));
    }

    function resolveConfirmation(approved) {
        var confId = storeWindow.pendingConfirmationId;
        var pkg = storeWindow.pendingPackageName;
        var isUninstall = storeWindow.pendingActionType === "uninstall";
        confirmSheet.close();
        if (!confId) {
            return;
        }
        if (approved) {
            storeWindow.installingPkg = pkg;
            storeWindow.installStatusIsError = false;
            storeWindow.installStatusText = (isUninstall ? "Deleting " : "Installing ") + (storeWindow.pendingAppName || pkg) + "...";
        }
        var xhr = new XMLHttpRequest();
        xhr.open("POST", storeWindow.daemonUrl + "/confirm");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            storeWindow.pendingConfirmationId = "";
            if (!approved) {
                storeWindow.installingPkg = "";
                storeWindow.installStatusIsError = false;
                storeWindow.installStatusText = isUninstall ? "Deletion cancelled." : "Installation cancelled.";
                return;
            }
            if (xhr.status === 200) {
                try {
                    var res = JSON.parse(xhr.responseText);
                    if (res.async) {
                        installPollTimer.start();
                        return;
                    }
                    storeWindow.installingPkg = "";
                    var out = res.output || {};
                    if (out.executed || out.dry_run) {
                        storeWindow.installStatusIsError = false;
                        storeWindow.installStatusText = (isUninstall ? "Deleted " : "Installed ") + (out.name || out.package_name || pkg) + ".";
                        storeWindow.fetchInstalled();
                    } else {
                        storeWindow.installStatusIsError = true;
                        storeWindow.installStatusText = (isUninstall ? "Delete failed: " : "Install failed: ") + (out.stderr || out.error || ("exit code " + out.returncode));
                    }
                } catch (e) {
                    storeWindow.installingPkg = "";
                    storeWindow.installStatusIsError = true;
                    storeWindow.installStatusText = "Install returned an invalid response.";
                }
            } else {
                storeWindow.installingPkg = "";
                storeWindow.installStatusIsError = true;
                storeWindow.installStatusText = "Confirmation failed (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ confirmation_id: confId, approved: approved }));
    }

    Timer {
        id: installPollTimer
        interval: 1000
        repeat: true
        onTriggered: {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", storeWindow.daemonUrl + "/packages/install-status");
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                    try {
                        var data = JSON.parse(xhr.responseText);
                        if (data.status === "installing") {
                            storeWindow.installStatusIsError = false;
                            storeWindow.installStatusText = data.message || "Installing...";
                        } else if (data.status === "installed") {
                            installPollTimer.stop();
                            storeWindow.installingPkg = "";
                            storeWindow.installStatusIsError = false;
                            storeWindow.installStatusText = data.message || "Installed successfully.";
                            storeWindow.fetchInstalled();
                        } else if (data.status === "error") {
                            installPollTimer.stop();
                            storeWindow.installingPkg = "";
                            storeWindow.installStatusIsError = true;
                            storeWindow.installStatusText = data.message || "Installation failed.";
                        }
                    } catch (e) {}
                }
            };
            xhr.send();
        }
    }

    Component.onCompleted: {
        populateCatalog();
        fetchInstalled();
    }

    // macOS-style modal install confirmation sheet
    Dialog {
        id: confirmSheet
        modal: true
        anchors.centerIn: parent
        width: 390
        padding: 20
        closePolicy: Popup.CloseOnEscape

        background: Rectangle {
            radius: Theme.bigRadius + 2
            color: Theme.secondBackground
            border.color: Theme.cardBorder
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Rectangle {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    radius: 13
                    color: sheetIconImg.status === Image.Ready ? "transparent" : Theme.highlight

                    Image {
                        id: sheetIconImg
                        anchors.fill: parent
                        source: storeWindow.iconUrlFor(storeWindow.pendingIconKey, storeWindow.pendingIconPath)
                        fillMode: Image.PreserveAspectFit
                        visible: status === Image.Ready
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: sheetIconImg.status !== Image.Ready
                        text: (storeWindow.pendingAppName || "AP").slice(0, 2).toUpperCase()
                        color: "#FFFFFF"
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        font.weight: Font.Bold
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Label {
                        text: (storeWindow.pendingActionType === "uninstall" ? "Delete " : "Install ") + storeWindow.pendingAppName + "?"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Label {
                        text: storeWindow.pendingPackageName + " · " + storeWindow.pendingSource.toUpperCase()
                        color: Theme.disabledText
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            Label {
                Layout.fillWidth: true
                text: storeWindow.pendingReason
                color: Theme.disabledText
                font.family: Theme.fontFamily
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }

                Button {
                    id: sheetCancelBtn
                    text: "Cancel"
                    implicitHeight: 34
                    leftPadding: 16
                    rightPadding: 16
                    onClicked: storeWindow.resolveConfirmation(false)

                    contentItem: Text {
                        text: sheetCancelBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: Theme.smallRadius
                        color: sheetCancelBtn.down ? Theme.buttonPressed : (sheetCancelBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground)
                        border.color: Theme.separator
                        border.width: 1
                    }
                }

                Button {
                    id: sheetInstallBtn
                    text: storeWindow.pendingActionType === "uninstall" ? "Delete" : "Install"
                    implicitHeight: 34
                    leftPadding: 18
                    rightPadding: 18
                    onClicked: storeWindow.resolveConfirmation(true)

                    contentItem: Text {
                        text: sheetInstallBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.highlightedText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: Theme.smallRadius
                        color: storeWindow.pendingActionType === "uninstall"
                            ? Theme.destructive
                            : (sheetInstallBtn.down ? Theme.highlightPressed : Theme.highlight)
                    }
                }
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // LEFT SIDEBAR (macOS App Store style)
        Rectangle {
            Layout.preferredWidth: 222
            Layout.fillHeight: true
            color: Theme.darkMode ? "#232326" : "#ECEEF4"

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                // Spotlight search capsule
                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: 9
                    color: Theme.secondBackground
                    border.color: searchBox.activeFocus ? Theme.highlight : Theme.cardBorder
                    border.width: searchBox.activeFocus ? 1.5 : 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        Text {
                            text: "⌕"
                            color: Theme.disabledText
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                        }

                        TextField {
                            id: searchBox
                            Layout.fillWidth: true
                            placeholderText: "Search"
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
                                    storeWindow.installStatusText = "";
                                    storeWindow.populateCatalog();
                                }
                            }
                        }

                        Button {
                            visible: searchBox.text.length > 0
                            text: "×"
                            implicitWidth: 18
                            implicitHeight: 18
                            onClicked: searchBox.text = ""
                            background: Item {}
                            contentItem: Text {
                                text: "×"
                                color: Theme.disabledText
                                font.pixelSize: 13
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }

                // Category navigation list
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    Repeater {
                        model: storeWindow.sidebarItems

                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 36
                            radius: 8
                            property bool selected: searchBox.text.trim().length === 0 && storeWindow.activeCategory === modelData.value
                            color: selected
                                ? (Theme.darkMode ? "#34343A" : "#DCE1EC")
                                : (navMouse.containsMouse ? (Theme.darkMode ? "#2B2B30" : "#E3E6EE") : "transparent")

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    searchBox.text = "";
                                    storeWindow.activeCategory = modelData.value;
                                    storeWindow.populateCatalog();
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Text {
                                    text: modelData.glyph
                                    color: modelData.color
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    Layout.preferredWidth: 20
                                    horizontalAlignment: Text.AlignHCenter
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: parent.parent.selected ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Ask Odyssey AI helper button (appears cleanly when searching or anytime)
                Button {
                    id: askAiBtn
                    Layout.fillWidth: true
                    text: storeWindow.isAskingAi ? "Asking Odyssey..." : "Ask AI Recommendations"
                    enabled: !storeWindow.isAskingAi && searchBox.text.trim().length > 0
                    visible: searchBox.text.trim().length > 0
                    implicitHeight: 32
                    onClicked: storeWindow.askAiSuggestions(searchBox.text)

                    contentItem: Text {
                        text: askAiBtn.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: askAiBtn.enabled ? Theme.highlightedText : Theme.disabledText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 8
                        color: !askAiBtn.enabled ? Theme.alternateBackground : (askAiBtn.down ? Theme.highlightPressed : Theme.highlight)
                    }
                }

                // Bottom source filter pill
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: 8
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
                                    radius: 6
                                    color: parent.selected ? Theme.segmentedPlate : "transparent"

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: parent.parent.selected ? Font.DemiBold : Font.Normal
                                        color: parent.parent.selected ? Theme.text : Theme.disabledText
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Hairline sidebar separator
        Rectangle {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: Theme.separator
        }

        // MAIN CONTENT CANVAS
        Flickable {
            id: mainScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: canvasCol.implicitHeight + 48
            clip: true
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: canvasCol
                width: mainScroll.width - 56
                x: 28
                y: 22
                spacing: 18

                // Page header + status pill
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Label {
                        Layout.fillWidth: true
                        text: storeWindow.sectionTitle()
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 26
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        visible: storeWindow.installStatusText.length > 0 || storeWindow.installingPkg.length > 0
                        height: 30
                        implicitWidth: statusPillRow.implicitWidth + 20
                        radius: 15
                        color: storeWindow.installStatusIsError ? Theme.destructiveSoft : Theme.secondBackground
                        border.color: storeWindow.installStatusIsError ? Theme.destructiveBorder : Theme.cardBorder
                        border.width: 1

                        RowLayout {
                            id: statusPillRow
                            anchors.centerIn: parent
                            spacing: 6

                            BusyIndicator {
                                running: storeWindow.installingPkg.length > 0
                                visible: running
                                implicitWidth: 14
                                implicitHeight: 14
                            }

                            Text {
                                text: storeWindow.installStatusText
                                color: storeWindow.installStatusIsError ? Theme.destructive : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }
                        }
                    }
                }

                // HERO FEATURED BANNER (Discover view)
                Rectangle {
                    visible: storeWindow.activeCategory === "discover" && searchBox.text.trim().length === 0
                    Layout.fillWidth: true
                    height: 158
                    radius: 16
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#0D5C45" }
                        GradientStop { position: 1.0; color: "#0B3A2E" }
                    }

                    property bool heroInstalled: !!storeWindow.installedMap["firefox-esr"] || !!storeWindow.installedMap["firefox"]
                    property bool heroInstalling: storeWindow.installingPkg === "firefox-esr"

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 24
                        spacing: 20

                        Image {
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 84
                            source: Qt.resolvedUrl("icons/firefox.svg")
                            fillMode: Image.PreserveAspectFit
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            Text {
                                text: "FEATURED BROWSER"
                                color: "#86EFAC"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.letterSpacing: 1.1
                            }

                            Text {
                                text: "Firefox"
                                color: "#FFFFFF"
                                font.family: Theme.fontFamily
                                font.pixelSize: 22
                                font.weight: Font.Bold
                            }

                            Text {
                                Layout.fillWidth: true
                                text: "Fast, private web browsing with strong tracking protection and rich extensions."
                                color: "#D1FAE5"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                wrapMode: Text.Wrap
                            }
                        }

                        Button {
                            id: heroBtn
                            text: parent.parent.heroInstalling ? "..." : (parent.parent.heroInstalled ? "OPEN" : "GET")
                            enabled: storeWindow.installingPkg.length === 0
                            implicitWidth: 82
                            implicitHeight: 34
                            onClicked: {
                                if (parent.parent.heroInstalled) {
                                    storeWindow.openApp("firefox");
                                } else {
                                    storeWindow.requestInstall("Firefox", "firefox-esr", "apt", "firefox");
                                }
                            }

                            contentItem: Text {
                                text: heroBtn.text
                                color: "#0B3A2E"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 17
                                color: heroBtn.down ? "#D1FAE5" : (heroBtn.hovered ? "#ECFDF5" : "#FFFFFF")
                            }
                        }
                    }
                }

                // AI suggestion card (when Ask AI used)
                Rectangle {
                    visible: storeWindow.aiRecommendation.length > 0
                    Layout.fillWidth: true
                    implicitHeight: aiRecCol.implicitHeight + 24
                    radius: 14
                    color: Theme.highlightSoft
                    border.color: Theme.highlightBorder
                    border.width: 1

                    Column {
                        id: aiRecCol
                        anchors.fill: parent
                        anchors.margins: 12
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
                                text: "×"
                                implicitWidth: 20
                                implicitHeight: 20
                                onClicked: storeWindow.aiRecommendation = ""
                                background: Item {}
                                contentItem: Text {
                                    text: "×"
                                    color: Theme.disabledText
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }

                        TextEdit {
                            width: parent.width
                            text: storeWindow.aiRecommendation
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }
                }

                // Empty installed placeholder
                Label {
                    visible: appsModel.count === 0 && !storeWindow.isSearching
                    Layout.fillWidth: true
                    Layout.topMargin: 24
                    text: storeWindow.activeCategory === "installed"
                        ? "No curated apps from this list are installed yet."
                        : "No apps to display."
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    horizontalAlignment: Text.AlignHCenter
                }

                // 2-COLUMN MACOS APP STORE GRID
                GridLayout {
                    Layout.fillWidth: true
                    columns: mainScroll.width >= 680 ? 2 : 1
                    columnSpacing: 16
                    rowSpacing: 14

                    Repeater {
                        model: appsModel

                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 86
                            radius: 14
                            color: Theme.secondBackground
                            border.color: cardMouse.containsMouse ? Theme.highlightBorder : Theme.cardBorder
                            border.width: 1

                            property bool isInstalled: !!storeWindow.installedMap[packageName]
                            property bool isBusyHere: storeWindow.installingPkg === packageName

                            MouseArea {
                                id: cardMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 14

                                // 54x54 macOS squircle SVG icon with clean fallback
                                Rectangle {
                                    Layout.preferredWidth: 54
                                    Layout.preferredHeight: 54
                                    radius: 13
                                    color: cardSvg.status === Image.Ready ? "transparent" : (badgeColor || Theme.highlight)

                                    Image {
                                        id: cardSvg
                                        anchors.fill: parent
                                        source: storeWindow.iconUrlFor(iconKey, iconPath)
                                        fillMode: Image.PreserveAspectFit
                                        visible: status === Image.Ready
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: cardSvg.status !== Image.Ready
                                        text: badge || name.slice(0, 2).toUpperCase()
                                        color: "#FFFFFF"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 16
                                        font.weight: Font.Bold
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            text: name
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: source === "flatpak" ? "Flathub" : (source === "appimage" ? "AppImage" : "APT")
                                            color: Theme.disabledText
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: summary
                                        color: Theme.disabledText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }

                                Button {
                                    id: pillDeleteBtn
                                    text: "Delete"
                                    visible: parent.parent.isInstalled && !parent.parent.isBusyHere
                                    enabled: storeWindow.installingPkg.length === 0
                                    implicitWidth: 64
                                    implicitHeight: 30
                                    onClicked: storeWindow.requestUninstall(name, packageName, source, iconKey, iconPath)

                                    contentItem: Text {
                                        text: pillDeleteBtn.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: Theme.destructive
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    background: Rectangle {
                                        radius: 15
                                        color: pillDeleteBtn.down ? Theme.buttonPressed : (pillDeleteBtn.hovered ? Theme.destructiveSoft : "transparent")
                                        border.color: Theme.destructiveBorder
                                        border.width: 1
                                    }
                                }

                                // macOS App Store pill button: GET / ... / OPEN
                                Button {
                                    id: pillActionBtn
                                    text: parent.parent.isBusyHere ? "..." : (parent.parent.isInstalled ? "OPEN" : "GET")
                                    enabled: storeWindow.installingPkg.length === 0
                                    implicitWidth: 70
                                    implicitHeight: 30
                                    onClicked: {
                                        if (parent.parent.isInstalled) {
                                            storeWindow.openApp(appQuery || name);
                                        } else {
                                            storeWindow.requestInstall(name, packageName, source, iconKey);
                                        }
                                    }

                                    contentItem: Text {
                                        text: pillActionBtn.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: parent.parent.isInstalled
                                            ? Theme.text
                                            : (pillActionBtn.enabled ? Theme.highlight : Theme.disabledText)
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    background: Rectangle {
                                        radius: 15
                                        color: parent.parent.isInstalled
                                            ? (pillActionBtn.down ? Theme.buttonPressed : (pillActionBtn.hovered ? Theme.buttonHovered : Theme.alternateBackground))
                                            : (pillActionBtn.down
                                                ? (Theme.darkMode ? "#264B7A" : "#D2E4FF")
                                                : (pillActionBtn.hovered
                                                    ? (Theme.darkMode ? "#203D63" : "#DCEAFF")
                                                    : (Theme.darkMode ? "#1A304E" : "#EBF2FF")))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
