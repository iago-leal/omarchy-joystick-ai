import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

// Controller icon and battery. Left click opens the shortcuts editor, or the installer while the app is missing;
// right click turns the app on or off.
BarWidget {
  id: root
  moduleName: "iagoleal.joystick-ai"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property alias link: link

  AppLink { id: link }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: {
      if (link.invalidConfig) return "󰀦"
      if (link.gameMode) return "󰊖 󰏤"
      if (link.percent < 0 || !link.controller || root.vertical) return "󰊖"
      return (link.charging ? "󰊖󱐋 " : "󰊖 ") + Commons.I18n.formatNumber(link.percent) + "%"
    }
    dimmed: (!link.controller || link.gameMode) && !link.invalidConfig
    active: link.low || link.invalidConfig
    tooltipText: link.statusText
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) Quickshell.execDetached(["systemctl", "--user", link.running ? "stop" : "start", "joystick-ai.service"])
      else if (mouseButton === Qt.LeftButton) Quickshell.execDetached(["bash", Qt.resolvedUrl("open.sh").toString().replace(/^file:\/\//, "")])
    }
  }
}
