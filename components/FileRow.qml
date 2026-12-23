import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../replicant.js" as R

// One tracked file. Closed, it says what state the file is in and offers the
// one action that state asks for. A click opens it: where the file and its
// copy live, who syncs it, and every other action, each with its name.
//
// The closed row used to carry the scope button and six icon buttons, most of
// them disabled at a quarter opacity. Forty rows of that was a wall of glyphs,
// and a person had to hover each one to learn what it did.
Item {
  id: frow
  // The panel this belongs to. Every value and every action comes from it.
  property var panel
  property var config: ({})
  property string navigationId: ""
  readonly property bool keyboardFocused: panel.keyboardCursorId === frow.config.id
  readonly property bool keyboardActionFocused: panel.keyboardFocus
      && panel.keyboardFocus.kind === "action"
      && panel.keyboardFocus.id === frow.config.id
  // Panel.everyRow already projects pending scope changes for every consumer.
  readonly property string scope: frow.config.scope || "shared"
  readonly property string syncState: frow.config.sync_state || "unknown"
  // "Needs the Save button": unsaved, or committed here and never pushed. Not
  // incoming: that difference belongs to another machine, and it asks for
  // Restore instead.
  readonly property bool isModified: frow.syncState === "unsaved" || frow.syncState === "unpushed"
  readonly property bool isIncoming: frow.syncState === "incoming"
  readonly property bool missing: frow.config.exists === false
  readonly property bool isSecret: frow.config.secret === true
  readonly property bool needsAction: frow.isModified || frow.isIncoming || frow.missing
  // "saved" and "default" need no words: the legend above the list covers them.
  readonly property bool needsWords: R.needsAttention(frow.syncState)
                                  || frow.syncState === "off" || frow.syncState === "pending"
  readonly property bool expanded: panel.isRowOpen(frow.config.id)
  readonly property bool selected: panel.selectedIds.indexOf(frow.config.id) !== -1

  // The head has a fixed height, and the details sit under it at a fixed y.
  implicitHeight: head.height + (frow.expanded ? details.implicitHeight + Style.space(14) : 0)

  BorderSurface {
    id: head
    width: parent.width
    height: Style.space(48)
    radius: Style.cornerRadius
    Accessible.role: Accessible.ListItem
    Accessible.name: frow.config.label + ". " + R.stateWord(frow.syncState)
    Accessible.description: frow.expanded ? "Expanded. Activate to collapse." : "Collapsed. Activate to expand details."
    Accessible.onPressAction: panel.toggleRow(frow.config.id)
    color: frow.keyboardFocused || frow.keyboardActionFocused
        ? Style.focusFillFor(panel.fg, Commons.Color.accent)
      : frow.expanded ? Style.selectedFillFor(panel.fg, Commons.Color.accent)
      : hit.containsMouse ? Style.hoverFillFor(panel.fg, Commons.Color.accent)
      : Style.normalFillFor(panel.fg, Commons.Color.accent)
    borderSpec: frow.keyboardFocused || frow.keyboardActionFocused
        ? Border.controlSpec("focus", panel.fg,
                             frow.keyboardActionFocused ? panel.warnColor : Commons.Color.accent)
      : frow.expanded ? Border.controlSpec("selected", panel.fg, Commons.Color.accent)
      : hit.containsMouse ? Border.controlSpec("hover-cursor", panel.fg, Commons.Color.accent)
      : Border.controlSpec("normal", panel.fg, Commons.Color.accent)

    MouseArea {
      id: hit
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: panel.manageMode ? panel.toggleSelected(frow.config.id, false) : panel.toggleRow(frow.config.id)
    }

    Row {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.spacing.rowPaddingX
      anchors.rightMargin: Style.spacing.rowPaddingX
      spacing: Style.space(10)

      PlainText {
        visible: panel.manageMode
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(20)
        text: frow.selected ? "[x]" : "[ ]"
        color: frow.selected ? Commons.Color.accent : panel.dim
        font.family: panel.ff; font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignHCenter
      }

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(20)
        text: R.stateGlyph(frow.syncState)
        color: panel.stateColor(frow.syncState)
        font.family: panel.ff; font.pixelSize: Style.font.body
        horizontalAlignment: Text.AlignHCenter
      }

      Column {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - Style.space(20) - chevronSlot.width - parent.spacing * 2
               - (panel.manageMode ? Style.space(20) + parent.spacing : 0)
               - (primary.visible ? primary.width + parent.spacing : 0)
        spacing: Style.spacing.xs
        PlainText {
          width: parent.width
          text: frow.config.label
          color: frow.missing || frow.syncState === "off" ? panel.dim : panel.fg
          font.family: panel.ff; font.pixelSize: Style.font.subtitle; font.bold: true
          elide: Text.ElideMiddle
        }
        // The words come first and are never elided. The path takes what is
        // left, and it can lose its end: the title above is the same path.
        // A row with nothing to add has no second line, so its title centres.
        Row {
          width: parent.width
          visible: stateWords.visible || profileTag.visible || detailText.text !== ""
          spacing: Style.space(6)
          PlainText {
            id: stateWords
            visible: frow.needsWords
            text: R.stateWord(frow.syncState)
            color: panel.stateColor(frow.syncState)
            font.family: panel.ff; font.pixelSize: Style.font.caption
          }
          PlainText {
            id: profileTag
            visible: frow.scope === "profile"
            text: panel.profileName + " profile"
            color: Commons.Color.accent
            font.family: panel.ff; font.pixelSize: Style.font.caption
          }
          PlainText {
            id: detailText
            width: parent.width - (stateWords.visible ? stateWords.width + parent.spacing : 0)
                                - (profileTag.visible ? profileTag.width + parent.spacing : 0)
            // A secret describes itself by what it is, never by what it holds:
            // a kind, a mode, and for an env file the number of variables.
            text: frow.config.is_dir === true
                ? (frow.config.nfiles + " files"
                   + (panel.whereText(frow.config) !== "" ? "  ·  " + panel.whereText(frow.config) : ""))
              : frow.isSecret
                ? (frow.config.what + (frow.config.mode !== "" ? "  ·  mode " + frow.config.mode : "")
                   + (frow.config.var_count > 0 ? "  ·  " + frow.config.var_count + " variables" : ""))
                : panel.whereText(frow.config)
            color: frow.isSecret && frow.config.what === "private key" && !frow.missing && frow.config.mode !== "600" ? Commons.Color.urgent : panel.dim
            font.family: panel.ff; font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }
      }

      // The one action this row's state asks for, with its name on it.
      RowAction {
        id: primary
        panel: frow.panel
        anchors.verticalCenter: parent.verticalCenter
        visible: frow.isModified || frow.isIncoming
        text: frow.isIncoming ? "Restore file" : "Save file"
        iconText: frow.isIncoming ? panel.icFromRepo : panel.icSave
        foreground: frow.isIncoming ? panel.warnColor : Commons.Color.accent
        enabled: !panel.busy
        disabledReason: panel.busy ? "Another Replicant operation is running." : ""
        tooltipText: (!enabled ? "Disabled while another operation runs. " : "") + (frow.isIncoming
                     ? "Bring down the newer copy that another machine saved (keeps a .bak copy)"
                     : "Commit and push just this file")
        onClicked: frow.isIncoming ? panel.askRestoreFile(frow.config) : panel.doSaveFile(frow.config.id)
      }

      Item {
        id: chevronSlot
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(28)
        height: Style.space(32)
        Rectangle {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Style.spacing.hairline
          height: Style.space(22)
          color: Style.normalBorderFor(panel.fg, Commons.Color.accent)
        }
        PlainText {
          id: chevron
          anchors.centerIn: parent
          text: frow.expanded ? panel.icDown : panel.icRight
          color: hit.containsMouse || frow.expanded ? panel.fg : panel.dim
          font.family: panel.ff; font.pixelSize: Style.font.caption
          horizontalAlignment: Text.AlignHCenter
        }
      }
    }
  }

  FileDetails {
    id: details
    panel: frow.panel
    y: head.height + Style.space(7)
    width: parent.width - Style.space(8)
    x: Style.space(4)
    visible: frow.expanded
    row: frow.config
    scope: frow.scope
    syncState: frow.syncState
  }
}
