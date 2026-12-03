import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

Item {
    id: root

    required property var list
    // Fork: "=" is a shortcut for the calc action
    readonly property string math: {
        const text = list.search.text;
        const calcPrefix = `${GlobalConfig.launcher.actionPrefix}calc `;
        return text.startsWith(calcPrefix) ? text.slice(calcPrefix.length) : text.slice(1);
    }

    // Fork: Enter waits for the answer to what's typed now (upstream copied whatever result came last, which could be
    // for the expression before the last keystroke, or from an earlier session when nothing is typed)
    property bool copyPending

    function onClicked(): void {
        if (!math)
            return;
        copyPending = true;
        copyWhenReady();
    }

    function copyWhenReady(): void {
        if (!copyPending || Qalculator.busy)
            return;
        copyPending = false;
        Quickshell.execDetached(["wl-copy", "--", Qalculator.rawResult]); // "--": a negative answer isn't an option
        root.list.screenState.launcher = false;
    }

    // Fork: opening the calculator (typing "=" or ">calc ") downloads currency rates if they're over a day old
    Component.onCompleted: Qalculator.refreshExchangeRates()

    onMathChanged: {
        copyPending = false; // Enter applies to the expression it was pressed on, not one typed after
        if (math.length > 0)
            Qalculator.evalAsync(math);
    }

    implicitHeight: Tokens.sizes.launcher.itemHeight

    Connections {
        function onBusyChanged(): void {
            root.copyWhenReady();
        }

        target: Qalculator
    }

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        disabled: !root.math // nothing to copy yet
        radius: Tokens.rounding.large
        onClicked: root.onClicked()
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.medium

        spacing: Tokens.spacing.medium

        MaterialIcon {
            text: "function"
            fontStyle: Tokens.font.icon.extraLarge
            Layout.alignment: Qt.AlignVCenter
        }

        StyledText {
            id: result

            color: {
                if (text.includes("error: ")) // a warning comes with an answer (Qalculator.evaluate)
                    return Colours.palette.m3error;
                if (!root.math)
                    return Colours.palette.m3onSurfaceVariant;
                return Colours.palette.m3onSurface;
            }

            text: root.math.length > 0 ? (Qalculator.result ? Tr.trMarked(Qalculator.result) : Tr.tr("Calculating...")) : Tr.tr("Type an expression to calculate")
            elide: Text.ElideLeft

            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
        }
    }
}
