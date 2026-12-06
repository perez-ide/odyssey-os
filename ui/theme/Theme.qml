pragma Singleton
import QtQuick
import QtQuick.Controls.Basic

QtObject {
    id: theme

    property string daemonUrl: "http://127.0.0.1:11435"
    property bool daemonDarkMode: false
    property bool hasDaemonTheme: false
    property string accentHex: "#3385FF"

    readonly property bool systemKnown: (typeof Application !== "undefined")
        && Application.styleHints
        && Application.styleHints.colorScheme !== undefined
        && Application.styleHints.colorScheme !== Qt.ColorScheme.Unknown
    readonly property bool systemDark: (typeof Application !== "undefined")
        && Application.styleHints
        && Application.styleHints.colorScheme === Qt.ColorScheme.Dark
    readonly property bool darkMode: systemKnown ? systemDark : daemonDarkMode

    function applyDaemonStatus(data) {
        if (!data)
            return;
        if (data.theme === "dark") {
            daemonDarkMode = true;
            hasDaemonTheme = true;
        } else if (data.theme === "light") {
            daemonDarkMode = false;
            hasDaemonTheme = true;
        }
        if (data.accent_color && typeof data.accent_color === "string" && data.accent_color.length > 0) {
            accentHex = data.accent_color;
        }
    }

    function syncFromDaemon() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", daemonUrl + "/status");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    applyDaemonStatus(JSON.parse(xhr.responseText));
                } catch (e) {}
            }
        };
        xhr.send();
    }

    property Timer _syncTimer: Timer {
        interval: 1500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: theme.syncFromDaemon()
    }

    // Cutefish 1.0 Design Rules radii & spacing
    readonly property int smallRadius: 8
    readonly property int mediumRadius: 10
    readonly property int bigRadius: 12
    readonly property int windowRadius: 14

    readonly property int smallSpacing: 6
    readonly property int mediumSpacing: 9
    readonly property int largeSpacing: 12
    readonly property int cardPadH: 16
    readonly property int cardPadV: 12
    readonly property int cardGap: 12
    readonly property int dialogMargin: 16

    // Official Cutefish 1.0 Theme::light() & Theme::dark() ColorId roles
    readonly property color background: darkMode ? "#1C1C1D" : "#F5F6FA"
    readonly property color secondBackground: darkMode ? "#2C2C2D" : "#FFFFFF"
    readonly property color alternateBackground: darkMode ? "#3C3C3D" : "#F2F4F5"

    readonly property color buttonHovered: darkMode ? "#48484A" : "#E5E7EA"
    readonly property color buttonPressed: darkMode ? "#424244" : "#DCDEE1"

    readonly property color text: darkMode ? "#FFFFFF" : "#323238"
    readonly property color disabledText: darkMode ? "#888888" : "#64646E"
    readonly property color placeholderText: darkMode ? "#66FFFFFF" : "#66323238"

    readonly property color highlight: Qt.color(accentHex)
    readonly property color highlightPressed: Qt.darker(highlight, 1.15)
    readonly property color highlightSoft: Qt.rgba(highlight.r, highlight.g, highlight.b, darkMode ? 0.20 : 0.10)
    readonly property color highlightBorder: Qt.rgba(highlight.r, highlight.g, highlight.b, darkMode ? 0.42 : 0.28)
    readonly property color highlightedText: "#FFFFFF"
    readonly property color focusRing: Qt.rgba(highlight.r, highlight.g, highlight.b, 0.35)
    readonly property color selectionColor: Qt.rgba(highlight.r, highlight.g, highlight.b, 0.28)

    readonly property color destructive: darkMode ? "#FF453A" : "#D92D20"
    readonly property color destructiveSoft: darkMode ? "#26FF453A" : "#14D92D20"
    readonly property color destructiveBorder: darkMode ? "#66FF453A" : "#4DD92D20"

    readonly property color warningBg: darkMode ? "#2C2514" : "#FEF9E7"
    readonly property color warningText: darkMode ? "#FDE68A" : "#92400E"
    readonly property color warningBorder: darkMode ? "#66F59E0B" : "#66D97706"

    readonly property color separator: darkMode ? "#4D888888" : "#1A64646E"
    readonly property color headerSeparator: darkMode ? "#1FFFFFFF" : "#14323238"
    readonly property color cardBorder: darkMode ? "#24FFFFFF" : "#16323238"
    readonly property color fieldBorder: darkMode ? "#2EFFFFFF" : "#1F323238"

    readonly property color segmentedTrack: darkMode ? "#0FFFFFFF" : "#0A000000"
    readonly property color segmentedPlate: darkMode ? "#3E3E40" : "#FFFFFF"
    readonly property color segmentedEdge: darkMode ? "#1AFFFFFF" : "#14000000"

    readonly property color badgeAptBg: darkMode ? "#1E3A2F" : "#ECFDF5"
    readonly property color badgeAptText: darkMode ? "#6EE7B7" : "#047857"
    readonly property color badgeFlatpakBg: darkMode ? "#172E47" : "#E0F2FE"
    readonly property color badgeFlatpakText: darkMode ? "#7DD3FC" : "#0369A1"

    readonly property color readyDot: "#35BF56"

    readonly property string fontFamily: "Inter"
    readonly property string monoFontFamily: "Noto Mono"
}
