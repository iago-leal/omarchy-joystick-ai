import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Command palette drawn over the desktop. The app moves the selection and types the chosen item, so this surface
// takes neither the keyboard nor the mouse: the focused window stays focused. Sized to be read from the couch.
Item {
  id: root

  readonly property int rowHeight: Style.space(36)
  readonly property int pad: Style.space(16)
  readonly property int markerWidth: Style.space(32)
  readonly property int textSize: Style.space(22)
  readonly property var rows: link.items.concat([link.editLabel])
  readonly property string footer: (link.low ? "󰀦 " : (link.charging ? "󱐋 " : "")) + link.batteryText

  AppLink {
    id: link
    onGameModeToggled: function(message) {
      Quickshell.execDetached(["omarchy-notification-send", "Joystick AI", message])
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: root.textSize
    elide: Text.ElideRight
    maximumLineCount: 1
    verticalAlignment: Text.AlignVCenter
  }

  // Widest row, measured once per list rather than by the rows on screen.
  FontMetrics { id: metrics; font.family: Style.font.family; font.pixelSize: root.textSize; font.bold: true }
  readonly property real textWidth: {
    var widest = metrics.advanceWidth(root.footer) - root.markerWidth
    for (var i = 0; i < rows.length; i++) widest = Math.max(widest, metrics.advanceWidth(rows[i]))
    return Math.ceil(widest) + 2
  }

  OverlayWindow {
    id: panel
    shown: link.paletteOpen
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "joystick-ai-palette"
    mask: Region {}

    BorderSurface {
      id: card
      readonly property real chrome: 2 * root.pad + root.rowHeight
      readonly property int fitting: Math.max(1, Math.floor((panel.height - Style.space(72) - chrome) / root.rowHeight))
      anchors.centerIn: parent
      width: Math.min(panel.width - Style.space(48), Math.max(Style.space(460), root.textWidth + root.markerWidth + 4 * root.pad))
      height: Math.min(root.rows.length, fitting) * root.rowHeight + chrome
      color: Util.alpha(Commons.Color.background, 0.97)
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius

      ListView {
        id: list
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: root.pad }
        height: card.height - card.chrome
        clip: true
        interactive: false
        model: root.rows
        currentIndex: link.selection
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        onHeightChanged: positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Rectangle {
          id: row
          required property int index
          required property string modelData
          readonly property bool selected: index === link.selection
          width: list.width
          height: root.rowHeight
          radius: Style.cornerRadius
          color: selected ? Commons.Color.accent : "transparent"

          Rectangle {
            visible: row.index === link.items.length && row.index > 0
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 1
            color: Util.alpha(Commons.Color.menu.text, 0.3)
          }
          Label {
            visible: row.selected
            anchors { left: parent.left; leftMargin: Style.space(8); verticalCenter: parent.verticalCenter }
            text: "󰐊"
            color: Commons.Color.background
          }
          Label {
            anchors { fill: parent; leftMargin: root.markerWidth + Style.space(4); rightMargin: Style.space(8) }
            text: row.modelData
            font.bold: row.selected
            color: row.selected ? Commons.Color.background : Commons.Color.menu.text
          }
        }
      }

      Rectangle {
        anchors { left: parent.left; right: parent.right; top: list.bottom; leftMargin: root.pad; rightMargin: root.pad }
        height: 1
        color: Util.alpha(Commons.Color.menu.text, 0.3)
      }
      Label {
        anchors { left: parent.left; right: parent.right; top: list.bottom; bottom: parent.bottom; margins: root.pad; topMargin: root.pad / 2; bottomMargin: root.pad / 2 }
        text: root.footer
        font.bold: link.low
        color: link.low ? Commons.Color.urgent : Util.alpha(Commons.Color.menu.text, 0.75)
      }
    }
  }
}
