pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

// Fork: live picture of one window filling its frame (edges cropped), with its app icon until the first picture
// arrives. Used by the switcher and overview
ClipRect {
    id: root

    required property HyprlandToplevel toplevel

    readonly property bool hasContent: (capture.item as ScreencopyView)?.hasContent ?? false
    property bool hadContent
    property real lastAspect: 1 // width / height of the picture in the snapshot

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.small

    IconImage {
        anchors.centerIn: parent
        implicitSize: Math.min(parent.width, parent.height) * 0.4
        source: Icons.getAppIcon(root.toplevel?.lastIpcObject.class ?? "", "image-missing")
        visible: !root.hadContent
    }

    // Snapshot of the live picture, drawn under it (Qt only takes snapshots of items it draws) and showing through while
    // a capture restarts, so the last picture stays up until a new one arrives. Taken every 250 ms rather than every
    // frame: the capture blanks just before it reports the picture lost, and a copy following every frame would keep that
    ShaderEffectSource {
        id: snapshot

        anchors.centerIn: parent
        width: Math.max(root.width, root.height * root.lastAspect)
        height: width / root.lastAspect

        sourceItem: capture
        live: false
        visible: root.hadContent
    }

    Timer {
        interval: 250
        repeat: true
        triggeredOnStart: true
        running: root.hasContent
        onTriggered: {
            root.hadContent = true;
            root.lastAspect = capture.width / capture.height;
            snapshot.scheduleUpdate();
        }
    }

    Loader {
        id: capture

        anchors.centerIn: parent

        // Covers the frame keeping the window's shape; the frame cuts off what spills over
        sourceComponent: ScreencopyView {
            readonly property real aspect: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 1

            captureSource: root.toplevel?.wayland ?? null
            live: true

            width: Math.max(root.width, root.height * aspect)
            height: width / aspect
        }
    }

    // A live capture stops for good when its window is resized (e.g. re-tiled after a window is dragged to another
    // workspace), and one started during the resize gets no picture either, so retry until a picture arrives
    Timer {
        interval: 500
        repeat: true
        running: !root.hasContent && root.toplevel !== null
        onTriggered: {
            capture.active = false;
            capture.active = true;
        }
    }
}
