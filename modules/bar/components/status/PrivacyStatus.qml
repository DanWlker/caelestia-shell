import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// Fork: what is using the microphone, camera and screen. A column skips hidden icons, so it takes no room while
// nothing is in use
Column {
    spacing: Tokens.spacing.extraSmall

    Icon {
        visible: Privacy.micApps.length > 0
        text: Privacy.micMuted ? "mic_off" : "mic"
    }

    Icon {
        visible: Privacy.cameraApps.length > 0
        text: "videocam"
    }

    Icon {
        visible: Privacy.screenApps.length > 0
        text: "screen_share"
    }

    component Icon: MaterialIcon {
        anchors.horizontalCenter: parent.horizontalCenter
        color: Colours.palette.m3error
        fill: 1
    }
}
