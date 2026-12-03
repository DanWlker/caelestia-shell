pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// Fork: which apps are using the microphone, camera and screen
ColumnLayout {
    spacing: Tokens.spacing.small

    StyledText {
        Layout.topMargin: Tokens.padding.medium
        text: Tr.tr("In use")
        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
    }

    Use {
        icon: Privacy.micMuted ? "mic_off" : "mic"
        label: Privacy.micMuted ? Tr.tr("Microphone (muted)") : Tr.tr("Microphone")
        apps: Privacy.micApps
    }

    Use {
        icon: "videocam"
        label: Tr.tr("Camera")
        apps: Privacy.cameraApps
    }

    Use {
        icon: "screen_share"
        label: Tr.tr("Screen sharing")
        apps: Privacy.screenApps
    }

    component Use: RowLayout {
        id: use

        required property string icon
        required property string label
        required property list<string> apps

        visible: apps.length > 0
        spacing: Tokens.spacing.medium

        MaterialIcon {
            text: use.icon
            color: Colours.palette.m3error
            fill: 1
        }

        ColumnLayout {
            spacing: 0

            StyledText {
                text: use.label
            }

            StyledText {
                text: use.apps.join(", ")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
            }
        }
    }
}
