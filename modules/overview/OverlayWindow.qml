import Quickshell
import Quickshell.Wayland
import qs.components.containers

// Fork: the full-screen layer the window switcher and overview are drawn on: above everything, holding the keyboard
StyledWindow {
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
}
