import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import theme

ApplicationWindow {
    id: promptWindow
    width: 480
    height: 215
    minimumWidth: 420
    minimumHeight: 195
    visible: true
    title: "Open AppImage"
    color: Theme.background
    font.family: Theme.fontFamily

    property string daemonUrl: "http://127.0.0.1:11435"
    property string appImagePath: ""
    property string fileName: "Application.AppImage"
    property bool isBusy: false
    property string errorText: ""

    function loadPending() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", promptWindow.daemonUrl + "/appimage/pending");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var data = JSON.parse(xhr.responseText);
                    Theme.applyDaemonStatus(data);
                    promptWindow.appImagePath = data.path || "";
                    if (data.filename && data.filename.length > 0) {
                        promptWindow.fileName = data.filename;
                    }
                } catch (e) {}
            }
        };
        xhr.send();
    }

    function runOnce() {
        if (promptWindow.isBusy || promptWindow.appImagePath.length === 0) {
            return;
        }
        promptWindow.isBusy = true;
        promptWindow.errorText = "";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", promptWindow.daemonUrl + "/appimage/run");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            promptWindow.isBusy = false;
            if (xhr.status === 200) {
                try {
                    var res = JSON.parse(xhr.responseText);
                    if (res.executed || res.dry_run) {
                        Qt.quit();
                        return;
                    }
                    promptWindow.errorText = res.error || "Could not launch AppImage.";
                } catch (e) {
                    promptWindow.errorText = "Invalid daemon response.";
                }
            } else {
                promptWindow.errorText = "Daemon unreachable (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ path: promptWindow.appImagePath }));
    }

    function installAndOpen() {
        if (promptWindow.isBusy || promptWindow.appImagePath.length === 0) {
            return;
        }
        promptWindow.isBusy = true;
        promptWindow.errorText = "";
        var xhr = new XMLHttpRequest();
        xhr.open("POST", promptWindow.daemonUrl + "/appimage/install");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            promptWindow.isBusy = false;
            if (xhr.status === 200) {
                try {
                    var res = JSON.parse(xhr.responseText);
                    if (res.executed || res.dry_run) {
                        Qt.quit();
                        return;
                    }
                    promptWindow.errorText = res.error || "Could not install AppImage.";
                } catch (e) {
                    promptWindow.errorText = "Invalid daemon response.";
                }
            } else {
                promptWindow.errorText = "Daemon unreachable (HTTP " + xhr.status + ").";
            }
        };
        xhr.send(JSON.stringify({ path: promptWindow.appImagePath, launch: true }));
    }

    Component.onCompleted: loadPending()

    Shortcut {
        sequence: "Escape"
        onActivated: Qt.quit()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Rectangle {
                Layout.preferredWidth: 52
                Layout.preferredHeight: 52
                radius: 13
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

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Label {
                    Layout.fillWidth: true
                    text: promptWindow.fileName
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Label {
                    Layout.fillWidth: true
                    text: "Run once from its current folder or install it to ~/Applications and add it to your app drawer?"
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                }
            }
        }

        Label {
            visible: promptWindow.errorText.length > 0
            Layout.fillWidth: true
            text: promptWindow.errorText
            color: Theme.destructive
            font.family: Theme.fontFamily
            font.pixelSize: 12
            elide: Text.ElideRight
        }

        Item { Layout.fillHeight: true }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Button {
                text: "Cancel"
                enabled: !promptWindow.isBusy
                implicitHeight: 34
                leftPadding: 14
                rightPadding: 14
                onClicked: Qt.quit()
                contentItem: Text {
                    text: parent.text
                    color: Theme.disabledText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Theme.smallRadius
                    color: Theme.alternateBackground
                    border.color: Theme.separator
                    border.width: 1
                }
            }

            Item { Layout.fillWidth: true }

            Button {
                text: "Run Once"
                enabled: !promptWindow.isBusy
                implicitHeight: 34
                leftPadding: 14
                rightPadding: 14
                onClicked: promptWindow.runOnce()
                contentItem: Text {
                    text: parent.text
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Theme.smallRadius
                    color: Theme.secondBackground
                    border.color: Theme.separator
                    border.width: 1
                }
            }

            Button {
                text: promptWindow.isBusy ? "Installing..." : "Install & Open"
                enabled: !promptWindow.isBusy
                implicitHeight: 34
                leftPadding: 16
                rightPadding: 16
                onClicked: promptWindow.installAndOpen()
                contentItem: Text {
                    text: parent.text
                    color: Theme.highlightedText
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Theme.smallRadius
                    color: !parent.enabled ? Theme.alternateBackground : Theme.highlight
                }
            }
        }
    }
}
