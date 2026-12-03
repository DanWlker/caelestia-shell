pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.misc
import qs.services

// Fork: Alt+Tab window switcher. Hyprland binds drive it: switcherNext/switcherPrev step through the windows (opening it
// first), and switcherCommit fires when Alt is released. It only appears once Alt has been held a moment, so a quick
// tap switches without showing it
Scope {
    id: root

    property bool open
    property list<HyprlandToplevel> windows: [] // most recently focused first, taken when it opens
    // Focus order as it happens: Hyprland's focusHistoryID is only refreshed a moment after a focus change, so a second
    // Alt+Tab straight after the first would sort by the old order. Windows focused before the shell started fall back to it
    property list<HyprlandToplevel> recent: []
    property HyprlandToplevel selected // the window itself, so others closing don't move the selection
    property bool shown // open long enough to show (quick taps never do)
    property ShellScreen screen

    function step(delta: int): void {
        if (!open) {
            windows = Hypr.toplevels.values.filter(t => !Hypr.isSpecialWorkspace(t.workspace) && !Hypr.isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags)).sort((a, b) => rank(a) - rank(b));
            if (windows.length === 0)
                return;
            // Step from the focused window, or from before the list when it isn't in it (on an empty or special
            // workspace), so the first step lands on the window used last. Until focus first changes after the shell
            // starts, Quickshell doesn't know the focused window: then it's the most recent one, if this workspace has any
            const focused = Hyprland.activeToplevel ? Hypr.activeToplevel : (Hyprland.focusedWorkspace?.toplevels.values.length > 0 ? windows[0] : null);
            selected = windows[0] === focused ? windows[0] : null;
            screen = Hypr.focusedScreen();
            open = true;
            showDelay.restart();
        }
        const i = selected ? windows.indexOf(selected) : (delta > 0 ? -1 : 0);
        selected = windows[(i + delta + windows.length) % windows.length];
    }

    function close(): void {
        open = false;
        shown = false;
        showDelay.stop();
    }

    function rank(toplevel: HyprlandToplevel): int {
        const i = recent.indexOf(toplevel);
        return i >= 0 ? i : recent.length + (toplevel.lastIpcObject.focusHistoryID ?? 0); // no IPC data yet for a new window
    }

    function commit(): void {
        if (open)
            focus(selected);
    }

    function focus(toplevel: HyprlandToplevel): void {
        close();
        Hypr.focusWindow(toplevel);
    }

    Timer {
        id: showDelay

        interval: 150
        onTriggered: root.shown = true
    }

    Connections {
        function onActiveToplevelChanged(): void {
            const active = Hyprland.activeToplevel;
            if (active)
                root.recent = [active, ...root.recent.filter(w => w && w !== active)];
        }

        target: Hyprland
    }

    // A window closed while open: drop it. If it was the selected one, select the window that took its place
    Connections {
        function onValuesChanged(): void {
            if (!root.open)
                return;
            const was = root.windows.indexOf(root.selected);
            root.windows = root.windows.filter(w => w && Hypr.toplevels.values.includes(w));
            if (root.windows.length === 0)
                root.close();
            else if (!root.windows.includes(root.selected))
                root.selected = root.windows[Math.min(was, root.windows.length - 1)];
        }

        target: Hypr.toplevels
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "switcherNext"
        description: "Open the window switcher or select the next window"
        onPressed: root.step(1)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "switcherPrev"
        description: "Open the window switcher or select the previous window"
        onPressed: root.step(-1)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "switcherCommit"
        description: "Focus the window selected in the switcher (bound to Alt, acts when Alt is let go)"
        onReleased: root.commit()
    }

    // Same as letting go of Alt, for scripts (and a way out without the keyboard)
    IpcHandler {
        function commit(): void {
            root.commit();
        }

        target: "switcher"
    }

    LazyLoader {
        active: root.shown && root.screen !== null

        OverlayWindow {
            screen: root.screen
            name: "switcher"

            MouseArea {
                anchors.fill: parent
                focus: true
                onClicked: root.close()

                Scrim {}

                Keys.onEscapePressed: root.close()
                Keys.onReturnPressed: root.commit()
                // Backup for the Hyprland Alt-release bind, once this window has keyboard focus
                Keys.onReleased: event => {
                    if (event.key === Qt.Key_Alt)
                        root.commit();
                }
            }

            StyledRect {
                anchors.centerIn: parent

                implicitWidth: list.width + Tokens.padding.large * 2
                implicitHeight: list.height + Tokens.padding.large * 2

                color: Colours.tPalette.m3surface
                radius: Tokens.rounding.extraLarge

                ListView {
                    id: list

                    anchors.centerIn: parent

                    width: Math.min(contentWidth, (root.screen?.width ?? 1000) * 0.9)
                    height: 200
                    orientation: ListView.Horizontal
                    spacing: Tokens.spacing.medium
                    interactive: false

                    // ScriptModel keeps each window's preview when another closes (a plain list rebuilds them all)
                    model: ScriptModel {
                        values: [...root.windows] // a plain array, which ScriptModel needs
                    }
                    currentIndex: root.windows.indexOf(root.selected)
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

                    delegate: Item {
                        id: entry

                        required property HyprlandToplevel modelData

                        width: 220
                        height: list.height

                        StyledRect {
                            id: frame

                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 150

                            color: "transparent"
                            radius: Tokens.rounding.medium
                            border.width: entry.modelData === root.selected ? 3 : 0
                            border.color: Colours.palette.m3primary

                            WindowPreview {
                                anchors.fill: parent
                                anchors.margins: 5
                                toplevel: entry.modelData
                            }
                        }

                        StyledText {
                            anchors.top: frame.bottom
                            anchors.topMargin: Tokens.spacing.small
                            anchors.left: parent.left
                            anchors.right: parent.right

                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: entry.modelData?.title ?? ""
                            color: entry.modelData === root.selected ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.focus(entry.modelData)
                        }
                    }
                }
            }
        }
    }
}
