pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components.misc
import qs.services

// Fork: Super+Tab workspace overview on the focused screen, showing the workspaces its bar shows
Scope {
    id: root

    property bool open
    property ShellScreen screen

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "overview"
        description: "Toggle the workspace overview"
        onPressed: {
            if (!root.open) {
                root.screen = Hypr.focusedScreen();
                // Neither moving or resizing a window by hand nor rotating a monitor sends an event, so re-read both
                Hyprland.refreshToplevels();
                Hyprland.refreshMonitors();
            }
            root.open = !root.open;
        }
    }

    LazyLoader {
        active: root.open && root.screen !== null

        OverlayWindow {
            id: win

            readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)

            screen: root.screen
            name: "overview"

            MouseArea {
                id: content

                // Same workspaces as this screen's bar (Workspaces.qml)
                readonly property int shown: Math.max(1, Config.bar.workspaces.shown)
                readonly property list<string> wsAddresses: {
                    if (Config.bar.workspaces.showUnoccupied) {
                        const active = Number(win.monitor?.activeWorkspace?.address);
                        const offset = Number.isInteger(active) && active > 0 ? Math.floor((active - 1) / shown) * shown : 0; // named workspaces: first page
                        return Array.from({
                            length: shown
                        }, (_, i) => String(offset + i + 1));
                    }
                    return Hypr.occupiedWorkspaces(win.monitor, shown, Config.bar.workspaces.perMonitor, GlobalConfig.bar.workspaces.ignoredTags);
                }
                // Each workspace's own monitor, or this one for a workspace Hyprland hasn't created yet
                readonly property list<HyprlandMonitor> monitors: wsAddresses.map(ws => Hypr.workspaceByAddress(ws)?.monitor ?? win.monitor)
                readonly property int columns: Math.max(1, Math.min(5, wsAddresses.length))
                readonly property int rows: Math.max(1, Math.ceil(wsAddresses.length / columns))
                // Cards are 18% of their monitor, smaller if the grid wouldn't fit (a bigger monitor's workspaces on this one)
                readonly property real ratio: {
                    const sizes = monitors.map(m => Hypr.logicalSize(m));
                    const maxW = Math.max(...sizes.map(s => s.width));
                    const maxH = Math.max(...sizes.map(s => s.height));
                    const labelH = 48; // room for a workspace number below each card
                    return Math.min(0.18, (width * 0.9 - grid.spacing * (columns - 1)) / (columns * maxW), (height * 0.8 - (grid.spacing + labelH) * rows) / (rows * maxH));
                }

                anchors.fill: parent
                focus: true
                onClicked: root.open = false
                Keys.onEscapePressed: root.open = false

                Scrim {}

                Grid {
                    id: grid

                    anchors.centerIn: parent

                    columns: content.columns
                    spacing: Tokens.spacing.large

                    Repeater {
                        id: cards

                        model: content.wsAddresses

                        WorkspaceCard {
                            required property string modelData

                            required property int index

                            ws: modelData
                            monitor: content.monitors[index]
                            ratio: content.ratio
                            onCloseRequested: root.open = false
                        }
                    }
                }

                // All windows in one layer over the cards rather than inside them, so a window moved to another
                // workspace keeps its preview (and the picture it holds while its capture restarts) instead of the
                // new card making a fresh one. ScriptModel keeps each window's preview when the list changes.
                // Tiled under floating, then the most recently focused on top; a just-opened window may have no IPC data
                Repeater {
                    model: ScriptModel {
                        values: Hypr.toplevels.values.filter(t => content.wsAddresses.includes(t.workspace?.address) && !Hypr.isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags)).sort((a, b) => ((a.lastIpcObject.floating ?? false) - (b.lastIpcObject.floating ?? false)) || ((b.lastIpcObject.focusHistoryID ?? 0) - (a.lastIpcObject.focusHistoryID ?? 0)))
                    }

                    WindowPreview {
                        id: preview

                        required property HyprlandToplevel modelData
                        readonly property int wsIndex: content.wsAddresses.indexOf(modelData.workspace?.address)
                        readonly property Item card: cards.count > wsIndex ? cards.itemAt(wsIndex) : null // re-read once the cards exist
                        readonly property HyprlandMonitor monitor: content.monitors[wsIndex] ?? null
                        readonly property real homeX: grid.x + (card?.x ?? 0) + ((modelData.lastIpcObject.at?.[0] ?? 0) - (monitor?.x ?? 0)) * content.ratio
                        readonly property real homeY: grid.y + (card?.y ?? 0) + ((modelData.lastIpcObject.at?.[1] ?? 0) - (monitor?.y ?? 0)) * content.ratio

                        toplevel: modelData
                        visible: card !== null
                        x: homeX
                        y: homeY
                        width: (modelData.lastIpcObject.size?.[0] ?? 0) * content.ratio
                        height: (modelData.lastIpcObject.size?.[1] ?? 0) * content.ratio
                        z: mouse.drag.active ? 1 : 0

                        Drag.active: mouse.drag.active
                        Drag.keys: ["caelestia-overview-window"]
                        Drag.hotSpot.x: width / 2
                        Drag.hotSpot.y: height / 2

                        MouseArea {
                            id: mouse

                            anchors.fill: parent
                            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            drag.target: preview

                            onReleased: {
                                if (drag.active) {
                                    preview.Drag.drop();
                                    // Back to its place, which moves to the new card once Hyprland has moved the window
                                    preview.x = Qt.binding(() => preview.homeX);
                                    preview.y = Qt.binding(() => preview.homeY);
                                }
                            }
                            onClicked: {
                                Hypr.focusWindow(preview.modelData);
                                root.open = false;
                            }
                        }
                    }
                }
            }
        }
    }
}
