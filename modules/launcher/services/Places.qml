pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils
import qs.modules.launcher

// Fork: folders for the launcher's places mode: home, the XDG folders (Downloads, Documents, ...) and the bookmarks of
// GTK file managers and Dolphin, each once. Picking one opens it in the default file manager
Searcher {
    id: root

    readonly property var places: {
        const found = [
            {
                name: "Home",
                path: Paths.home
            }
        ];
        const add = (path, name) => {
            if (path !== "/")
                path = path.replace(/\/$/, "");
            if (path && !found.some(p => p.path === path))
                found.push({
                    name: name || path.slice(path.lastIndexOf("/") + 1) || path,
                    path
                });
        };
        // Bookmarks are URIs, so percent-encoded: a malformed one is skipped
        const addUri = (uri, name) => {
            try {
                add(decodeURIComponent(uri), name);
            } catch (e) {}
        };
        const unescapeXml = text => text?.replace(/&(?:#x([0-9a-f]+)|#(\d+)|(\w+));/gi, (entity, hex, dec, named) => hex || dec ? String.fromCodePoint(parseInt(hex || dec, hex ? 16 : 10)) : ({
                        amp: "&",
                        lt: "<",
                        gt: ">",
                        quot: "\"",
                        apos: "'"
                    })[named] ?? entity);

        // XDG_DOWNLOAD_DIR="$HOME/Downloads" (a plain path, not a URI)
        for (const [, path] of root.matches(userDirs.text(), /^XDG_\w+_DIR="(.*)"$/gm))
            add(path.replace("$HOME", Paths.home));
        // file:///path/to/folder Optional label
        for (const [, path, name] of root.matches(gtkBookmarks.text(), /^file:\/\/(\S+)(?: (.*))?$/gm))
            addUri(path, name);
        // <bookmark href="file:///path"> <title>Name</title> ... </bookmark>, skipping ones hidden in Dolphin
        for (const [, path, body] of root.matches(dolphinPlaces.text(), /<bookmark href="file:\/\/([^"]+)">([\s\S]*?)<\/bookmark>/g))
            if (!/<IsHidden>true<\/IsHidden>/.test(body))
                addUri(unescapeXml(path), unescapeXml(body.match(/<title>(.*?)<\/title>/)?.[1]));

        return found;
    }

    // Every match of a global regex (QML's JavaScript has no String.matchAll)
    function matches(text: string, regex: var): var {
        const found = [];
        for (let m = regex.exec(text); m; m = regex.exec(text))
            found.push(m);
        return found;
    }

    function transformSearch(search: string): string {
        return search.slice(`${GlobalConfig.launcher.actionPrefix}places `.length);
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: root.places

        QtObject {
            required property var modelData
            readonly property string name: modelData.name
            readonly property string desc: Paths.shortenHome(modelData.path)
            readonly property string icon: "folder"

            function onClicked(list: AppList): void {
                list.screenState.launcher = false;
                // Encoded, else a # or ? in the path would end it
                Qt.openUrlExternally(`file://${modelData.path.split("/").map(encodeURIComponent).join("/")}`);
            }
        }
    }

    FileView {
        id: userDirs

        path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Paths.home}/.config`}/user-dirs.dirs`
        blockLoading: true // small files, and the list is wanted straight away
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    FileView {
        id: gtkBookmarks

        path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Paths.home}/.config`}/gtk-3.0/bookmarks`
        blockLoading: true // small files, and the list is wanted straight away
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    FileView {
        id: dolphinPlaces

        path: `${Quickshell.env("XDG_DATA_HOME") || `${Paths.home}/.local/share`}/user-places.xbel`
        blockLoading: true // small files, and the list is wanted straight away
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
}
