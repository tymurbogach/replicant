import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../replicant.js" as R

// Every machine that saves into this repo, its profile, and the age of its
// inventory: the packages, plugins and themes it recorded. A save that changes
// only a config leaves the inventory alone, so the row says "inventory" and
// not "saved", which the card above answers. The remote, the branch and this machine's
// name used to be a table of their own, and nobody read it.
Card {
  id: mc
  readonly property var machines: panel.repoState.machines || []

  icon: panel.icMachine
  title: "Machines"
  subtitle: "Every machine that saves into " + (panel.repoState.remote_name || "this repo")
  countText: String(mc.machines.length)

  Repeater {
    model: mc.machines
    delegate: ListRow {
      required property var modelData
      panel: mc.panel
      width: mc.width
      icon: panel.machineIcon(modelData.profile || (modelData.current ? panel.profileName : ""))
      iconColor: modelData.current ? Commons.Color.accent : panel.dim
      title: modelData.name
      titleBold: modelData.current
      // A machine with no recorded profile guessed one from its chassis.
      detail: (modelData.profile ? modelData.profile + " profile"
               : (modelData.current ? panel.profileName + " profile (guessed)" : "no profile"))
              + "  ·  "
              + ((modelData.last_epoch || 0) > 0 ? "inventory from " + R.agoText(modelData.last_epoch)
                 : (modelData.last_save ? "inventory from " + modelData.last_save : "no inventory yet"))
      meta: modelData.current ? "this machine" : ""
      metaColor: Commons.Color.accent
    }
  }
}
