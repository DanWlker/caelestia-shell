import QtQuick
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.services

// Fork: one workspace in the overview: a card the size of its monitor (scaled) with its number below. The windows are
// drawn over it by the overview. Click empty space to switch to the workspace, drop a window on it to move it there
Item {
    id: root

    required property string ws // address
    required property HyprlandMonitor monitor // the workspace's monitor (or the overview's, for one not created yet)
    required property real ratio

    readonly property bool active: Hypr.focusedMonitor?.activeWorkspace?.address === ws

    signal closeRequested

    implicitWidth: card.width
    implicitHeight: label.implicitHeight + Tokens.spacing.small + card.height

    StyledText {
        id: label

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom

        text: root.ws
        color: root.active ? Colours.palette.m3primary : Colours.palette.m3onSurface
        font: Tokens.font.body.builders.large.weight(Font.Medium).build()
    }

    StyledRect {
        id: card

        readonly property size monitorSize: Hypr.logicalSize(root.monitor)

        width: monitorSize.width * root.ratio
        height: monitorSize.height * root.ratio

        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.medium
        border.width: root.active || drop.containsDrag ? 3 : 0
        border.color: drop.containsDrag ? Colours.palette.m3tertiary : Colours.palette.m3primary

        MouseArea {
            anchors.fill: parent
            onClicked: {
                Hypr.focusWorkspace(root.ws);
                root.closeRequested();
            }
        }

        DropArea {
            id: drop

            anchors.fill: parent
            keys: ["caelestia-overview-window"]

            onDropped: drag => {
                const toplevel = (drag.source as WindowPreview).toplevel;
                if (toplevel.workspace?.address !== root.ws)
                    Hypr.dispatch(`hl.dsp.window.move({ window = "address:0x${toplevel.address}", workspace = ${Hypr.luaString(root.ws)}, follow = false })`);
            }
        }
    }
}
