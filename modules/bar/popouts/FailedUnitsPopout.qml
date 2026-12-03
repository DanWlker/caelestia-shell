pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services

// Fork: failed systemd services: logs, restart, and dismiss (reset-failed). A system service asks for a password first
ColumnLayout {
    id: root

    // A time today, else the date and time
    function when(date: date): string {
        const time = Units.twelveHourClock ? "h:mm:ss AP" : "hh:mm:ss";
        return Tr.formatDateTime(date, date.toDateString() === Time.date.toDateString() ? time : `d MMM ${time}`);
    }

    width: 380
    spacing: Tokens.spacing.small

    StyledText {
        Layout.topMargin: Tokens.padding.medium
        text: Tr.trN("%n service failed", "%n services failed", FailedUnits.units.length)
        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
    }

    Repeater {
        model: ScriptModel {
            values: FailedUnits.units
        }

        RowLayout {
            id: unit

            required property var modelData

            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: unit.modelData.name
                    elide: Text.ElideMiddle
                }

                StyledText {
                    Layout.fillWidth: true
                    // TRANSLATORS: %1 = "user" or "system", %2 = when it failed, %3 = the service's description
                    text: Tr.tr("%1 · failed %2 · %3").arg(unit.modelData.user ? Tr.trCtx("user", "systemd service scope") : Tr.trCtx("system", "systemd service scope")).arg(root.when(unit.modelData.failedAt)).arg(unit.modelData.description)
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }
            }

            IconButton {
                type: IconButton.Text
                icon: "description"
                // journalctl's default pager settings (FRSXMK) quit at once when the log fits the screen, closing the
                // terminal with it: the same without F
                onClicked: Quickshell.execDetached([...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, "env", "SYSTEMD_LESS=RSXMK", "journalctl", ...(unit.modelData.user ? ["--user"] : []), "-e", "-u", unit.modelData.name])
            }

            IconButton {
                type: IconButton.Text
                icon: "restart_alt"
                disabled: !unit.modelData.canRestart || unit.modelData.busy
                onClicked: FailedUnits.restart(unit.modelData)
            }

            IconButton {
                type: IconButton.Text
                icon: "close"
                disabled: unit.modelData.busy
                onClicked: FailedUnits.dismiss(unit.modelData)
            }
        }
    }
}
