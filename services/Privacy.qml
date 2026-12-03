pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Fork: which apps are using the microphone, camera or screen right now, from PipeWire. Apps that open the camera
// directly rather than through PipeWire (it depends on the app) don't show up
Singleton {
    id: root

    // Recording from an input. Streams with no app name are PipeWire's own filters (e.g. the mic DSP), a stream
    // capturing a sink is recording what's playing (desktop audio), not the microphone, and a monitor stream only reads
    // the level (e.g. a volume mixer's meters)
    readonly property list<PwNode> micStreams: Pipewire.nodes.values.filter(n => n.type === PwNodeType.AudioInStream && n.properties["application.name"] && n.properties["stream.capture.sink"] !== "true" && n.properties["stream.monitor"] !== "true")
    // Every input the recording apps read from is muted (e.g. by the mic quick toggle), so they only get silence. Checked
    // per input, as the toggle mutes only the default one and an app may record from another
    readonly property list<PwNode> micInputs: Pipewire.links.values.filter(l => l.source && micStreams.includes(l.target)).map(l => l.source)
    readonly property bool micMuted: micInputs.length > 0 && micInputs.every(n => n.audio?.muted)
    // Whatever reads a video source: Hyprland's screen-share portal for the screen, anything else is a camera. Found by
    // the link rather than the reader's own type, which apps don't always set
    readonly property list<PwLink> videoLinks: Pipewire.links.values.filter(l => l.source?.type === PwNodeType.VideoSource && l.target)
    readonly property list<PwLink> screenLinks: videoLinks.filter(l => l.source.name.startsWith("xdph-streaming-"))
    readonly property list<PwLink> cameraLinks: videoLinks.filter(l => !l.source.name.startsWith("xdph-streaming-"))

    readonly property list<string> micApps: appNames(micStreams)
    readonly property list<string> screenApps: appNames(screenLinks.map(l => l.target))
    readonly property list<string> cameraApps: appNames(cameraLinks.map(l => l.target))
    readonly property bool active: micStreams.length > 0 || videoLinks.length > 0

    function appNames(nodes: var): var {
        const names = nodes.map(n => n.properties["application.name"] || n.name);
        return names.filter((name, i) => names.indexOf(name) === i);
    }

    // Node properties are only filled in once bound
    PwObjectTracker {
        objects: [...Pipewire.nodes.values.filter(n => n.type === PwNodeType.AudioInStream), ...root.micInputs, ...root.videoLinks.map(l => l.target)]
    }
}
