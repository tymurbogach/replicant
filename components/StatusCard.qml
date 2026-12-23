import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../replicant.js" as R

// The top of the Overview tab: what state this machine is in, in one sentence,
// the two buttons a person comes for, and the counts behind the sentence.
//
// The counts were four big cards that read 0 on most days and said nothing
// about what they counted. They are chips now: only the ones with something to
// say, each with a tooltip that names the files, and each one a click away
// from those files in the Configs tab.
BorderSurface {
  id: sc
  // The panel this belongs to. Every value and every action comes from it.
  property var panel
  readonly property var head: panel.head
  // Only a push is left to do. With an unsaved file, the button saves it and
  // pushes both, so it must not say "Retry push".
  readonly property bool pushOnly: panel.remoteState === "ahead" && panel.nDirty === 0
  readonly property color toneColor: sc.head.tone === "ok" ? panel.okColor
                                   : sc.head.tone === "warn" ? panel.warnColor
                                   : sc.head.tone === "accent" ? Commons.Color.accent : panel.dim

  // Height from the column, which is anchored to the top and never centred.
  implicitHeight: col.implicitHeight + Style.spacing.controlPaddingY * 2 + Style.space(8)
  radius: Style.cornerRadius
  color: Qt.rgba(sc.toneColor.r, sc.toneColor.g, sc.toneColor.b, 0.07)
  borderSpec: Border.controlSpec("normal", panel.fg, Commons.Color.accent)

  Column {
    id: col
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: Style.spacing.controlPaddingY + Style.space(4)
    anchors.leftMargin: Style.spacing.rowPaddingX
    anchors.rightMargin: Style.spacing.rowPaddingX
    spacing: Style.space(10)

    Item {
      width: parent.width
      height: Style.space(44)
      // In the glyph column of every card, so the title lines up with theirs.
      PlainText {
        id: glyph
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(20)
        horizontalAlignment: Text.AlignHCenter
        text: sc.head.tone === "ok" ? panel.icCheck
            : sc.head.tone === "warn" ? panel.icAlert
            : sc.head.tone === "accent" ? panel.icSave : panel.icRefresh
        color: sc.toneColor
        font.family: panel.ff
        font.pixelSize: Style.font.display
      }
      Column {
        anchors.left: glyph.right
        anchors.leftMargin: Style.space(10)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)
        PlainText {
          width: parent.width
          text: sc.head.title
          color: panel.fg
          font.family: panel.ff
          font.pixelSize: Style.font.heading
          font.bold: true
          elide: Text.ElideRight
        }
        PlainText {
          width: parent.width
          visible: text !== ""
          text: sc.head.detail
          color: panel.dim
          font.family: panel.ff
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    Row {
      spacing: Style.space(8)
      Button {
        visible: R.keyActionFor(panel.repoState && panel.repoState.encryption ? panel.repoState.encryption.state : "", panel.nLocked) === "create"
        text: "Create encryption key"; iconText: panel.icKey; bordered: true
        foreground: panel.warnColor; accent: Commons.Color.accent; fontFamily: panel.ff
        enabled: panel.ready && !panel.busy
        tooltipText: "Create this setup's encryption key. Save encrypts your secret files after this step."
        onClicked: panel.ask("key-init", "",
                             "Create the encryption key for this setup? Export it before you add another machine.",
                             "Create key")
      }
      Button {
        visible: R.keyActionFor(panel.repoState && panel.repoState.encryption ? panel.repoState.encryption.state : "", panel.nLocked) === "import"
        text: "Import encryption key"; iconText: panel.icKey; bordered: true
        foreground: panel.warnColor; accent: Commons.Color.accent; fontFamily: panel.ff
        enabled: panel.ready && !panel.busy
        tooltipText: "This repo already has encrypted secrets. Import the key from your other machine instead of creating a new one."
        onClicked: {
          panel.lastTitle = "Import the encryption key"
          panel.lastOk = false
          panel.lastOutput = "This repo already holds encrypted secrets, so creating a new key would orphan them.\n\nCopy your exported key to this machine, then run:\n  replicant key import <source>\n\nNo secret key is ever shown here."
        }
      }
      Button {
        text: panel.remoteState === "remote-missing" ? "Create private repo" : (sc.pushOnly ? "Retry push" : "Save to GitHub"); iconText: panel.icPush; bordered: true
        foreground: panel.nDirty > 0 || panel.nAhead > 0 ? Commons.Color.accent : panel.fg
        accent: Commons.Color.accent; fontFamily: panel.ff
        iconSpinning: panel.saving
        enabled: panel.ready && !panel.busy
        tooltipText: !panel.ready ? "Disabled: configure a repository first."
                    : panel.busy ? "Disabled: another Replicant operation is running."
                    : panel.remoteState === "remote-missing" ? "Create the missing private GitHub repository and publish the local commits."
                    : sc.pushOnly ? "Retry publishing the local commits" : "Copy this machine into the repo, commit and push  (s)"
        onClicked: panel.remoteState === "remote-missing" ? panel.openCreateDialog() : (sc.pushOnly ? panel.doRetryPush() : panel.doSave())
      }
      Button {
        text: "Pull"; iconText: panel.icPull; bordered: true
        foreground: panel.nBehind > 0 ? panel.warnColor : panel.fg
        accent: Commons.Color.accent; fontFamily: panel.ff
        iconSpinning: panel.pulling
        enabled: panel.ready && !panel.busy
        tooltipText: !panel.ready ? "Disabled: configure a repository first."
                    : panel.busy ? "Disabled: another Replicant operation is running."
                    : "Bring down what another machine saved  (p)"
        onClicked: panel.doPull()
      }
    }

    PlainText {
      text: panel.remoteStateText
      color: panel.stateColor(panel.remoteState === "local-only" ? "off" : panel.remoteState === "synced" ? "saved" : "incoming")
      font.family: panel.ff; font.pixelSize: Style.font.caption
    }

    Flow {
      width: parent.width
      spacing: Style.space(6)
      Repeater {
        model: panel.chips
        delegate: Button {
          required property var modelData
          text: modelData.text
          bordered: true
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          foreground: modelData.tone === "warn" ? panel.warnColor
                    : modelData.tone === "accent" ? Commons.Color.accent
                    : modelData.tone === "dim" ? panel.dim : panel.fg
          fontFamily: panel.ff
          tooltipText: modelData.tooltip
          onClicked: panel.chipClicked(modelData.id)
        }
      }
    }
  }
}
