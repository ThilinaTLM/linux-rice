/*
 * SPDX-License-Identifier: MIT
 */

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.bluezqt as BluezQt
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    id: configPage

    property string cfg_deviceName
    property string cfg_deviceAddress
    property alias cfg_maximumAttempts: maximumAttemptsSpinBox.value
    property alias cfg_powerOffDelayMs: powerOffField.value
    property alias cfg_powerOnDelayMs: powerOnField.value
    property alias cfg_connectionTimeoutMs: connectionTimeoutField.value
    property alias cfg_verificationDurationMs: verificationField.value

    // Declared so the dialog's "Defaults" button works.
    property string cfg_deviceNameDefault
    property string cfg_deviceAddressDefault
    property int cfg_maximumAttemptsDefault
    property int cfg_powerOffDelayMsDefault
    property int cfg_powerOnDelayMsDefault
    property int cfg_connectionTimeoutMsDefault
    property int cfg_verificationDurationMsDefault

    readonly property int fieldWidth: Kirigami.Units.gridUnit * 16
    readonly property var addressPattern: /^[0-9A-F]{2}(:[0-9A-F]{2}){5}$/

    // Paired devices known to BlueZ: [{ name, address, icon }]
    property var pairedDevices: []
    property bool manualEntry: false
    readonly property int configuredIndex: {
        const address = String(cfg_deviceAddress).toUpperCase();
        return pairedDevices.findIndex(device => device.address === address);
    }
    readonly property bool showManualEntry: manualEntry || configuredIndex < 0
    readonly property string bluetoothName: configuredIndex >= 0 ? pairedDevices[configuredIndex].name : ""

    function refreshDevices() {
        const devices = [];
        const all = BluezQt.Manager.devices;
        for (let i = 0; i < all.length; ++i) {
            const device = all[i];
            if (device && device.paired) {
                devices.push({
                    name: device.name || device.address,
                    address: String(device.address).toUpperCase(),
                    icon: device.icon || "preferences-system-bluetooth"
                });
            }
        }
        devices.sort((a, b) => a.name.localeCompare(b.name));
        pairedDevices = devices;
    }

    function secondsText(value, locale) {
        const decimals = value % 1000 === 0 ? 0 : 1;
        return Number(value / 1000).toLocaleString(locale, "f", decimals) + " s";
    }

    function secondsValue(text, locale) {
        const number = Number.fromLocaleString(locale, String(text).replace(/\s*s\s*$/i, "").trim());
        return Math.round(number * 2) * 500;
    }

    Component.onCompleted: refreshDevices()

    Connections {
        target: BluezQt.Manager

        function onDeviceAdded() {
            configPage.refreshDevices();
        }

        function onDeviceRemoved() {
            configPage.refreshDevices();
        }

        function onDeviceChanged() {
            configPage.refreshDevices();
        }
    }

    Kirigami.FormLayout {
        // ── Device ─────────────────────────────────────────────────────────
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Device"
        }

        ColumnLayout {
            Kirigami.FormData.label: "Bluetooth device:"
            Kirigami.FormData.buddyFor: deviceCombo
            spacing: Kirigami.Units.smallSpacing

            QQC2.ComboBox {
                id: deviceCombo

                Layout.preferredWidth: configPage.fieldWidth
                textRole: "label"
                valueRole: "address"
                model: configPage.pairedDevices
                    .map(device => ({ label: device.name, address: device.address, icon: device.icon }))
                    .concat([{ label: "Other device…", address: "", icon: "list-add" }])
                // Assigning a new model resets currentIndex, so sync it explicitly.
                function syncIndex() {
                    currentIndex = configPage.showManualEntry ? count - 1 : configPage.configuredIndex;
                }

                onModelChanged: Qt.callLater(syncIndex)
                Component.onCompleted: Qt.callLater(syncIndex)

                Connections {
                    target: configPage

                    function onConfiguredIndexChanged() {
                        Qt.callLater(deviceCombo.syncIndex);
                    }

                    function onShowManualEntryChanged() {
                        Qt.callLater(deviceCombo.syncIndex);
                    }
                }

                delegate: QQC2.ItemDelegate {
                    required property var modelData
                    required property int index

                    width: ListView.view ? ListView.view.width : implicitWidth
                    highlighted: deviceCombo.highlightedIndex === index
                    icon.name: modelData.icon
                    text: modelData.address.length > 0
                        ? modelData.label + "  \u00b7  " + modelData.address
                        : modelData.label
                }

                onActivated: index => {
                    if (index < configPage.pairedDevices.length) {
                        configPage.manualEntry = false;
                        configPage.cfg_deviceAddress = configPage.pairedDevices[index].address;
                    } else {
                        configPage.manualEntry = true;
                        addressField.forceActiveFocus();
                    }
                }
            }

            QQC2.Label {
                Layout.preferredWidth: configPage.fieldWidth
                text: configPage.pairedDevices.length > 0
                    ? "Only paired devices are listed."
                    : "No paired devices found. Pair your headset first."
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                wrapMode: Text.Wrap
            }

            QQC2.Button {
                icon.name: "preferences-system-bluetooth"
                text: "Open Bluetooth Settings…"
                onClicked: KCM.KCMLauncher.openSystemSettings("kcm_bluetooth")
            }
        }

        ColumnLayout {
            Kirigami.FormData.label: "Address:"
            Kirigami.FormData.buddyFor: addressField
            visible: configPage.showManualEntry
            spacing: Kirigami.Units.smallSpacing

            QQC2.TextField {
                id: addressField

                Layout.preferredWidth: configPage.fieldWidth
                placeholderText: "XX:XX:XX:XX:XX:XX"
                font.family: "monospace"
                inputMethodHints: Qt.ImhUppercaseOnly | Qt.ImhNoPredictiveText
                text: configPage.cfg_deviceAddress
                validator: RegularExpressionValidator {
                    regularExpression: /^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/
                }

                onTextEdited: {
                    const normalized = text.trim().toUpperCase();
                    if (configPage.addressPattern.test(normalized)) {
                        configPage.cfg_deviceAddress = normalized;
                    }
                }
                onEditingFinished: text = acceptableInput ? text.trim().toUpperCase() : configPage.cfg_deviceAddress
            }

            QQC2.Label {
                Layout.preferredWidth: configPage.fieldWidth
                visible: addressField.text.length > 0 && !addressField.acceptableInput
                text: "Use the form XX:XX:XX:XX:XX:XX."
                color: Kirigami.Theme.negativeTextColor
                font: Kirigami.Theme.smallFont
                wrapMode: Text.Wrap
            }
        }

        ColumnLayout {
            Kirigami.FormData.label: "Display name:"
            Kirigami.FormData.buddyFor: nameField
            spacing: Kirigami.Units.smallSpacing

            QQC2.TextField {
                id: nameField

                Layout.preferredWidth: configPage.fieldWidth
                text: configPage.cfg_deviceName
                placeholderText: configPage.bluetoothName.length > 0 ? configPage.bluetoothName : "Speaker"
                onTextEdited: configPage.cfg_deviceName = text
            }

            QQC2.Label {
                Layout.preferredWidth: configPage.fieldWidth
                text: "Leave empty to use the device's Bluetooth name."
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                wrapMode: Text.Wrap
            }
        }

        // ── Connection ─────────────────────────────────────────────────────
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Connection"
        }

        ColumnLayout {
            Kirigami.FormData.label: "Attempts:"
            Kirigami.FormData.buddyFor: maximumAttemptsSpinBox
            spacing: Kirigami.Units.smallSpacing

            QQC2.SpinBox {
                id: maximumAttemptsSpinBox

                from: 1
                to: 10
                editable: true
            }

            QQC2.Label {
                Layout.preferredWidth: configPage.fieldWidth
                text: "How many times to restart Bluetooth and retry before giving up. Each restart briefly disconnects all Bluetooth devices."
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                wrapMode: Text.Wrap
            }
        }

        QQC2.Switch {
            id: advancedSwitch

            Kirigami.FormData.label: "Advanced timing:"
            text: checked ? "Shown" : "Hidden"
        }

        // ── Advanced timing (hidden by default) ────────────────────────────
        TimingField {
            id: powerOffField
            label: "Wait after turning off:"
            help: "Pause before Bluetooth is turned back on."
            from: 500
            to: 10000
            stepSize: 500
        }

        TimingField {
            id: powerOnField
            label: "Wait after turning on:"
            help: "Pause before connecting, so the adapter is ready."
            from: 500
            to: 10000
            stepSize: 500
        }

        TimingField {
            id: connectionTimeoutField
            label: "Connection timeout:"
            help: "Give up on an attempt if it hasn't connected by then."
            from: 5000
            to: 120000
            stepSize: 1000
        }

        TimingField {
            id: verificationField
            label: "Stability check:"
            help: "How long the connection must stay up before it counts as connected. VN130 drops faulty connections after about 28 s."
            from: 5000
            to: 120000
            stepSize: 1000
        }
    }

    component TimingField: ColumnLayout {
        id: field

        property int value
        property string label
        property string help
        property alias from: box.from
        property alias to: box.to
        property alias stepSize: box.stepSize

        Kirigami.FormData.label: field.label
        Kirigami.FormData.buddyFor: box
        visible: advancedSwitch.checked
        spacing: Kirigami.Units.smallSpacing

        QQC2.SpinBox {
            id: box

            editable: true
            value: field.value
            onValueModified: field.value = value
            textFromValue: (value, locale) => configPage.secondsText(value, locale)
            valueFromText: (text, locale) => configPage.secondsValue(text, locale)
            validator: RegularExpressionValidator {
                regularExpression: /^\s*\d+([.,]\d)?\s*s?\s*$/
            }
        }

        QQC2.Label {
            Layout.preferredWidth: configPage.fieldWidth
            text: field.help
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            wrapMode: Text.Wrap
        }
    }
}
