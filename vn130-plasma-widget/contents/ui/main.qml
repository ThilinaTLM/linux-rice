/*
 * SPDX-License-Identifier: MIT
 * A small Plasma 6 applet for working around VN130 connection timeouts.
 */

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.bluezqt as BluezQt
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    readonly property string configuredDeviceName: {
        const name = String(Plasmoid.configuration.deviceName || "").trim();
        if (name.length > 0) {
            return name;
        }
        return device !== null && device.name ? device.name : "Speaker";
    }
    readonly property string deviceAddress: {
        const address = String(Plasmoid.configuration.deviceAddress || "").trim().toUpperCase();
        return address.length > 0 ? address : "AC:EC:8A:52:BB:46";
    }
    readonly property int maximumAttempts: Math.max(1, Math.min(10, Number(Plasmoid.configuration.maximumAttempts) || 2))
    readonly property int powerOffDelayMs: Math.max(500, Math.min(10000, Number(Plasmoid.configuration.powerOffDelayMs) || 2000))
    readonly property int powerOnDelayMs: Math.max(500, Math.min(10000, Number(Plasmoid.configuration.powerOnDelayMs) || 2500))
    readonly property int connectionTimeoutMs: Math.max(5000, Math.min(120000, Number(Plasmoid.configuration.connectionTimeoutMs) || 38000))
    readonly property int verificationDurationMs: Math.max(5000, Math.min(120000, Number(Plasmoid.configuration.verificationDurationMs) || 32000))

    property var adapter: BluezQt.Manager.usableAdapter
    property var device: BluezQt.Manager.deviceForAddress(deviceAddress)
    property string phase: "idle"
    property string message: "Ready"
    property int attempt: 0
    property bool busy: false
    property bool cancelled: false
    property double verifyEndsAt: 0
    property int waveFrame: 2
    readonly property url speakerIcon: {
        if (busy) {
            return Qt.resolvedUrl("../icons/" + ["speaker", "speaker-wave1", "speaker-wave2"][waveFrame] + ".svg");
        }
        if (deviceConnected) {
            return Qt.resolvedUrl("../icons/speaker-wave2.svg");
        }
        if (!adapterPowered || !deviceAvailable || phase === "failed") {
            return Qt.resolvedUrl("../icons/speaker-off.svg");
        }
        return Qt.resolvedUrl("../icons/speaker.svg");
    }
    property double now: Date.now()

    readonly property int stepIndex: {
        switch (phase) {
        case "poweringOff":
        case "offDelay":
        case "poweringOn":
        case "onDelay":
        case "retryDelay":
            return 0;
        case "connecting":
            return 1;
        case "verifying":
            return 2;
        default:
            return -1;
        }
    }
    readonly property int verifySecondsLeft: Math.max(0, Math.ceil((verifyEndsAt - now) / 1000))
    readonly property string shortStatus: {
        if (busy) {
            return "Connecting…";
        }
        if (phase === "failed") {
            return "Couldn't connect";
        }
        if (!adapterPowered) {
            return "Bluetooth is off";
        }
        if (!deviceAvailable) {
            return "Not paired";
        }
        return deviceConnected ? "Connected" : "Not connected";
    }
    readonly property color statusColor: {
        if (busy) {
            return Kirigami.Theme.highlightColor;
        }
        if (phase === "failed" || !deviceAvailable) {
            return Kirigami.Theme.negativeTextColor;
        }
        return deviceConnected ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.disabledTextColor;
    }

    readonly property bool adapterPowered: adapter !== null && adapter.powered
    readonly property bool deviceAvailable: device !== null
    readonly property bool deviceConnected: deviceAvailable && device.connected
    readonly property string stateText: {
        if (busy) {
            return message;
        }
        if (phase === "failed") {
            return message;
        }
        if (!adapterPowered) {
            return "Bluetooth is off";
        }
        if (!deviceAvailable) {
            return configuredDeviceName + " is unavailable";
        }
        if (deviceConnected) {
            return configuredDeviceName + " is connected";
        }
        return configuredDeviceName + " is disconnected";
    }

    function refreshObjects() {
        const usable = BluezQt.Manager.usableAdapter;
        // usableAdapter becomes null while the adapter is powered off. Keep
        // using the first physical adapter so the workflow can power it on.
        adapter = usable !== null
            ? usable
            : (BluezQt.Manager.adapters.length > 0 ? BluezQt.Manager.adapters[0] : null);
        device = BluezQt.Manager.deviceForAddress(deviceAddress);
    }

    function advancePowerTransition() {
        if (phase === "poweringOff" && !adapterPowered) {
            adapterPoweredOff();
        } else if (phase === "poweringOn" && adapterPowered) {
            adapterPoweredOn();
        }
    }

    function stopTimers() {
        transitionTimer.stop();
        operationWatchdog.stop();
        connectionTimeout.stop();
        verificationTimer.stop();
    }

    function beginReconnect() {
        if (busy) {
            return;
        }

        refreshObjects();
        if (adapter === null) {
            fail("No usable Bluetooth adapter was found");
            return;
        }

        stopTimers();
        cancelled = false;
        busy = true;
        attempt = 1;
        resetAdapter();
    }

    function resetAdapter() {
        if (cancelled) {
            finishCancelled();
            return;
        }

        refreshObjects();
        if (adapter === null) {
            fail("Bluetooth adapter disappeared");
            return;
        }

        phase = "poweringOff";
        message = "Attempt " + attempt + ": turning Bluetooth off…";
        operationWatchdog.interval = 10000;
        operationWatchdog.restart();

        if (!adapter.powered) {
            adapterPoweredOff();
        } else {
            adapter.powered = false;
        }
    }

    function adapterPoweredOff() {
        if (phase !== "poweringOff") {
            return;
        }
        operationWatchdog.stop();
        phase = "offDelay";
        message = "Bluetooth is off; waiting…";
        transitionTimer.interval = powerOffDelayMs;
        transitionTimer.action = "powerOn";
        transitionTimer.restart();
    }

    function powerAdapterOn() {
        if (cancelled) {
            finishCancelled();
            return;
        }

        refreshObjects();
        if (adapter === null) {
            fail("Bluetooth adapter is unavailable");
            return;
        }

        phase = "poweringOn";
        message = "Turning Bluetooth on…";
        operationWatchdog.interval = 10000;
        operationWatchdog.restart();

        if (adapter.powered) {
            adapterPoweredOn();
        } else {
            adapter.powered = true;
        }
    }

    function adapterPoweredOn() {
        if (phase !== "poweringOn") {
            return;
        }
        operationWatchdog.stop();
        phase = "onDelay";
        message = "Bluetooth is on; preparing " + configuredDeviceName + "…";
        transitionTimer.interval = powerOnDelayMs;
        transitionTimer.action = "connect";
        transitionTimer.restart();
    }

    function connectDevice() {
        if (cancelled) {
            finishCancelled();
            return;
        }

        refreshObjects();
        if (device === null) {
            retryOrFail(configuredDeviceName + " is not known to BlueZ");
            return;
        }

        phase = "connecting";
        message = "Attempt " + attempt + ": connecting " + configuredDeviceName + "…";
        connectionTimeout.interval = connectionTimeoutMs;
        connectionTimeout.restart();
        device.connectToDevice();
    }

    function beginVerification() {
        if (!busy || (phase !== "connecting" && phase !== "verifying")) {
            return;
        }
        phase = "verifying";
        message = configuredDeviceName + " connected; verifying stability…";
        // The observed faulty connection drops after roughly 28 seconds.
        now = Date.now();
        verifyEndsAt = now + verificationDurationMs;
        verificationTimer.interval = verificationDurationMs;
        verificationTimer.restart();
    }

    function connectionDropped() {
        if (!busy || (phase !== "connecting" && phase !== "verifying")) {
            return;
        }
        verificationTimer.stop();
        connectionTimeout.stop();
        retryOrFail(configuredDeviceName + " disconnected during authentication");
    }

    function retryOrFail(reason) {
        stopTimers();
        if (cancelled) {
            finishCancelled();
            return;
        }

        if (attempt < maximumAttempts) {
            ++attempt;
            phase = "retryDelay";
            message = reason + "; resetting and retrying…";
            transitionTimer.interval = 2000;
            transitionTimer.action = "reset";
            transitionTimer.restart();
        } else {
            fail(reason + " after " + maximumAttempts + " attempts");
        }
    }

    function succeed() {
        stopTimers();
        busy = false;
        phase = "connected";
        message = configuredDeviceName + " connected successfully";
    }

    function fail(reason) {
        stopTimers();
        busy = false;
        phase = "failed";
        message = reason;
    }

    function cancel() {
        if (!busy) {
            return;
        }
        cancelled = true;
        finishCancelled();
    }

    function finishCancelled() {
        stopTimers();
        busy = false;
        phase = "idle";
        message = "Operation cancelled";
        refreshObjects();
    }

    function disconnectDevice() {
        refreshObjects();
        if (device !== null && device.connected) {
            device.disconnectFromDevice();
            phase = "idle";
            message = "Disconnecting " + configuredDeviceName + "…";
        }
    }

    onDeviceAddressChanged: {
        if (busy) {
            cancel();
        }
        refreshObjects();
    }

    Plasmoid.title: "VN130 Controller"
    // Use icon names provided by Breeze. The generic "bluetooth" name is
    // absent there and left a blank tray slot while the device was offline.
    Plasmoid.icon: "audio-speakers-symbolic"
    Plasmoid.status: deviceConnected || busy ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus
    toolTipSubText: stateText

    compactRepresentation: MouseArea {
        id: compact
        hoverEnabled: true

        onClicked: {
            if (!root.busy && !root.deviceConnected) {
                root.beginReconnect();
            } else {
                root.expanded = !root.expanded;
            }
        }

        Kirigami.Icon {
            anchors.fill: parent
            source: root.speakerIcon
            isMask: true
            color: Kirigami.Theme.textColor
            opacity: root.deviceConnected || root.busy ? 1.0 : 0.6
        }
    }

    fullRepresentation: Item {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumHeight: content.implicitHeight + content.anchors.margins * 2
        Layout.preferredHeight: Layout.minimumHeight
        Layout.maximumHeight: Layout.minimumHeight

        ColumnLayout {
            id: content
            // Pin to the top so spare popup height never spreads between rows.
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            // Device summary: icon with status dot, name and one-line state.
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing

                Item {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.large
                    Layout.preferredHeight: Kirigami.Units.iconSizes.large

                    Kirigami.Icon {
                        anchors.fill: parent
                        source: root.speakerIcon
                        isMask: true
                        color: Kirigami.Theme.textColor
                        opacity: root.deviceConnected || root.busy ? 1.0 : 0.6
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: Kirigami.Units.gridUnit * 0.75
                        height: width
                        radius: width / 2
                        color: root.statusColor
                        border.width: 2
                        border.color: Kirigami.Theme.backgroundColor
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    Kirigami.Heading {
                        Layout.fillWidth: true
                        level: 3
                        text: root.configuredDeviceName
                        elide: Text.ElideRight
                    }

                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        text: root.shortStatus
                        color: root.statusColor
                        elide: Text.ElideRight
                    }
                }

                PlasmaComponents3.ToolButton {
                    visible: root.deviceConnected && !root.busy
                    icon.name: "view-refresh"
                    display: PlasmaComponents3.AbstractButton.IconOnly
                    text: "Reconnect"
                    onClicked: root.beginReconnect()

                    PlasmaComponents3.ToolTip.text: "Reset Bluetooth and reconnect"
                    PlasmaComponents3.ToolTip.visible: hovered
                    PlasmaComponents3.ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                PlasmaComponents3.Button {
                    enabled: root.busy || root.deviceConnected || root.deviceAvailable || !root.adapterPowered
                    text: {
                        if (root.busy) {
                            return "Cancel";
                        }
                        if (root.deviceConnected) {
                            return "Disconnect";
                        }
                        return root.phase === "failed" ? "Try Again" : "Connect";
                    }
                    onClicked: {
                        if (root.busy) {
                            root.cancel();
                        } else if (root.deviceConnected) {
                            root.disconnectDevice();
                        } else {
                            root.beginReconnect();
                        }
                    }
                }
            }

            // Live progress of the reset workflow.
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.busy
                spacing: Kirigami.Units.smallSpacing

                Repeater {
                    model: [
                        { title: "Restart Bluetooth" },
                        { title: "Connect " + root.configuredDeviceName },
                        { title: "Check the connection holds" }
                    ]

                    delegate: RowLayout {
                        id: step
                        required property int index
                        required property var modelData
                        readonly property bool done: root.stepIndex > index
                        readonly property bool current: root.stepIndex === index

                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Item {
                            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium

                            Kirigami.Icon {
                                anchors.fill: parent
                                visible: step.done
                                source: "checkmark"
                                color: Kirigami.Theme.positiveTextColor
                            }
                            PlasmaComponents3.BusyIndicator {
                                anchors.fill: parent
                                visible: step.current
                                running: visible
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                visible: !step.done && !step.current
                                width: parent.width * 0.4
                                height: width
                                radius: width / 2
                                color: "transparent"
                                border.width: 1
                                border.color: Kirigami.Theme.disabledTextColor
                            }
                        }

                        PlasmaComponents3.Label {
                            Layout.fillWidth: true
                            text: step.modelData.title
                            elide: Text.ElideRight
                            opacity: step.current ? 1.0 : 0.6
                            font.bold: step.current
                        }

                        PlasmaComponents3.Label {
                            visible: step.current && step.index === 2
                            text: root.verifySecondsLeft + " s"
                            opacity: 0.6
                            font.features: { "tnum": 1 }
                        }
                    }
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    visible: root.maximumAttempts > 1 || root.phase === "retryDelay"
                    text: root.phase === "retryDelay"
                        ? root.message
                        : "Attempt " + root.attempt + " of " + root.maximumAttempts
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    wrapMode: Text.Wrap
                }
            }

            Kirigami.InlineMessage {
                readonly property bool failed: root.phase === "failed"
                readonly property bool unpaired: !root.deviceAvailable && root.adapterPowered

                Layout.fillWidth: true
                visible: !root.busy && (failed || unpaired)
                type: failed ? Kirigami.MessageType.Error : Kirigami.MessageType.Warning
                text: failed
                    ? root.message
                    : root.configuredDeviceName + " (" + root.deviceAddress + ") isn't paired. Pair it in System Settings \u2192 Bluetooth first."
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: !root.busy && (root.deviceAvailable || !root.adapterPowered)
                text: "Connecting restarts Bluetooth, so other Bluetooth devices will briefly disconnect."
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                wrapMode: Text.Wrap
            }
        }
    }

    Timer {
        id: waveAnimation
        interval: 400
        repeat: true
        running: root.busy
        onRunningChanged: root.waveFrame = 2
        onTriggered: root.waveFrame = (root.waveFrame + 1) % 3
    }

    Timer {
        id: countdownTick
        interval: 500
        repeat: true
        running: root.phase === "verifying"
        onTriggered: root.now = Date.now()
    }

    // BluezQt swaps usableAdapter to null while Bluetooth is off. Polling the
    // retained physical adapter makes power transitions reliable across that
    // object change, while property-change signals still handle the fast path.
    Timer {
        id: statePoll
        interval: 250
        repeat: true
        running: root.busy
        onTriggered: {
            root.refreshObjects();
            root.advancePowerTransition();
        }
    }

    Timer {
        id: transitionTimer
        property string action: ""
        repeat: false
        onTriggered: {
            if (action === "powerOn") {
                root.powerAdapterOn();
            } else if (action === "connect") {
                root.connectDevice();
            } else if (action === "reset") {
                root.resetAdapter();
            }
        }
    }

    Timer {
        id: operationWatchdog
        repeat: false
        onTriggered: root.retryOrFail("Bluetooth power transition timed out")
    }

    Timer {
        id: connectionTimeout
        repeat: false
        onTriggered: root.retryOrFail(root.configuredDeviceName + " connection timed out")
    }

    Timer {
        id: verificationTimer
        repeat: false
        onTriggered: {
            root.refreshObjects();
            if (root.deviceConnected) {
                root.succeed();
            } else {
                root.retryOrFail(root.configuredDeviceName + " did not remain connected");
            }
        }
    }

    Connections {
        target: BluezQt.Manager

        function onUsableAdapterChanged() {
            root.refreshObjects();
        }


        function onDevicesChanged() {
            root.refreshObjects();
        }

        function onDeviceAdded() {
            root.refreshObjects();
        }

        function onDeviceRemoved() {
            root.refreshObjects();
        }
    }

    Connections {
        target: root.adapter
        ignoreUnknownSignals: true

        function onPoweredChanged() {
            root.refreshObjects();
            root.advancePowerTransition();
            if (!root.adapterPowered) {
                root.adapterPoweredOff();
            } else {
                root.adapterPoweredOn();
            }
        }
    }

    Connections {
        target: root.device
        ignoreUnknownSignals: true

        function onConnectedChanged() {
            root.refreshObjects();
            if (root.deviceConnected) {
                root.beginVerification();
            } else {
                root.connectionDropped();
            }
        }
    }

    Component.onCompleted: {
        refreshObjects();
        if (deviceConnected) {
            phase = "connected";
            message = configuredDeviceName + " is connected";
        }
    }
}
