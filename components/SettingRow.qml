import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: srow
  // The panel this belongs to. Every value and every action comes from it.
  property var panel
  property var setting: ({})
  readonly property bool isNumber: setting.type === "number" || setting.type === "toml-int" || setting.type === "lua-int"
  readonly property bool isFloat:  setting.type === "toml-float" || setting.type === "lua-float"
  readonly property bool isBool:   setting.type === "bool" || setting.type === "lua-bool"
  readonly property bool isChoice: setting.type === "enum" || setting.type === "lua-enum"
                                || setting.type === "line-enum" || setting.type === "theme"
                                || setting.type === "ini-enum" || setting.type === "font"
  // Free strings: the bar anchor, XKB variant and XKB options. No dropdown
  // can list them (any widget id, hundreds of variants, comma combinations),
  // so they are typed, not picked.
  readonly property bool isText: setting.type === "string" || setting.type === "lua-string"
  readonly property bool isLongList: srow.isChoice && (setting.options || []).length > 8
  readonly property bool isBlocked: String(setting.blocked_reason || "") !== ""
  readonly property bool usable: setting.available === true && !panel.busy && !srow.isBlocked
  readonly property string unavailableReason: srow.isBlocked
      ? String(setting.blocked_reason)
      : setting.available !== true
      ? "This setting is not available in this machine's configuration."
      : (panel.busy ? "Another Replicant operation is running." : "")
  // Customised means "not what Omarchy ships". The badge in front of the label
  // says it the way a file row does: a dot for yours, a ring for the default.
  readonly property bool customised: srow.setting.can_revert_default === true

  function floatText() {
    return srow.isFloat && typeof srow.setting.value === "number" ? String(srow.setting.value) : ""
  }
  function validFloatText(text) {
    var raw = String(text).trim()
    if (!/^-?(?:\d+\.?\d*|\.\d+)$/.test(raw)) return false
    var value = Number(raw)
    return isFinite(value) && typeof srow.setting.min === "number"
      && typeof srow.setting.max === "number"
      && value >= srow.setting.min && value <= srow.setting.max
  }

  // Whether the exact value is worth repeating under the label. It is there
  // because the stepper rounds — 150 seconds is edited as 3 minutes, and the
  // row must never leave you guessing which number is real — but on the rows
  // where the control already shows the value exactly, repeating it cost the
  // hint its last words: seven of eight rows ended in "…". So it is printed
  // only when the control cannot say it: a rounded number, a value with a
  // name of its own ("never" for 0), or a choice, whose dropdown elides.
  readonly property string controlText: {
    if (srow.isText) return String(srow.setting.value || "")
    var du = String(srow.setting.display_unit || "")
    return String(srow.setting.display_value) + (du !== "" ? " " + du : "")
  }
  readonly property bool showValue: srow.isChoice
                                    // A dropdown 160 wide shows about
                                    // seventeen characters; past that it
                                    // elides and the row has to say the value
                                    // in full underneath. "top" does not.
                                    ? String(srow.setting.value_text || "").length > 17
                                  : srow.isBool ? false
                                  : String(srow.setting.value_text || "") !== srow.controlText

  // What goes under the label, composed once so the height can be decided
  // from it. See showValue for when the value is part of it.
  readonly property string subtitleText: srow.setting.available !== true
      ? "not present in this machine's config"
      : (srow.showValue ? String(srow.setting.value_text) : "")
        + (srow.setting.implicit === true
           ? (srow.showValue ? "  (inherited)" : "inherited") : "")
        + ((srow.showValue || srow.setting.implicit === true) ? "  ·  " : "")
        + String(srow.setting.hint || "")

  // Two lines when one cannot hold it. Some hints carry a consequence worth
  // reading — "setting it stops the bar scaling with the font" — and cutting
  // them to fit would have deleted the reason the control exists. A character
  // count, NOT the text's own implicitHeight: this row's children are
  // verticalCenter-anchored to it, so a height derived from them is the
  // parent-height <-> child-position loop that renders the row at nothing.
  // 38 is what fits on one line at the panel's width, with the badge in the
  // glyph column that every row shares.
  // A blocked control (dim strength without dim, blur special without blur,
  // column width without the scrolling layout) explains itself here, in the
  // same amber notice a scope-off or device override uses.
  readonly property string noticeText: srow.isBlocked ? String(srow.setting.blocked_reason)
                                                     : String(srow.setting.notice || "")
  readonly property int subtitleLines: srow.subtitleText.length > 38 ? 2 : 1
  // The notice is counted too, and it was not. A row carrying one rendered
  // four lines of text in the two-line height and the notice was cut in half
  // — "Overridden: Omarchy Sleepwalker is blocki…", losing the clause that
  // said what the consequence was. Same character count, same reason: this
  // row's children are verticalCenter-anchored to it, so a height derived
  // from their own implicitHeight is the polish() loop that renders nothing.
  readonly property int noticeLines: srow.noticeText === "" ? 0
                                   : (srow.noticeText.length > 38 ? 2 : 1)
  // The Configs row that owns this setting's file. Empty for file-less types
  // and untracked files, which have no owner to jump to.
  readonly property string ownerEntry: String(srow.setting.entry || "")
  implicitHeight: Style.space(34 + 16 * srow.subtitleLines + 16 * srow.noticeLines
                              + (srow.ownerEntry !== "" ? 16 : 0))
  opacity: srow.setting.available === true ? 1.0 : 0.45

  Row {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: Style.spacing.rowPaddingX
    anchors.rightMargin: Style.spacing.rowPaddingX
    spacing: Style.space(10)

    PlainText {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(20)
      text: srow.setting.available !== true ? "·" : srow.customised ? "●" : "○"
      color: srow.customised ? Commons.Color.accent : panel.dim
      font.family: panel.ff; font.pixelSize: Style.font.body
      horizontalAlignment: Text.AlignHCenter
    }

    Column {
      width: parent.width - Style.space(20) - controlSlot.width - revertSlot.width - parent.spacing * 3
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xs
      PlainText {
        width: parent.width
        text: srow.setting.label
        color: panel.fg; font.family: panel.ff; font.pixelSize: Style.font.subtitle
        font.bold: srow.customised
        elide: Text.ElideRight
      }
      PlainText {
        width: parent.width
        text: srow.subtitleText
        color: panel.dim; font.family: panel.ff; font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
      // Only ever present when the value genuinely cannot do what it says —
      // see the rules in build_settings_json. Not a warning strip that
      // is always on; a row that says nothing is a row that is fine.
      // Amber, never red: a scope-off file applies locally and simply is not
      // saved, which is policy rather than failure.
      PlainText {
        width: parent.width
        visible: srow.noticeText !== ""
        text: srow.noticeText
        color: panel.warnColor; font.family: panel.ff; font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
      // The owner in Configs. Dim, not accented: every row has one, and
      // forty-odd accent lines would bury the one dot that means customised.
      PlainText {
        width: parent.width
        visible: srow.ownerEntry !== ""
        text: "→ in Configs: " + srow.ownerEntry
        color: panel.dim; font.family: panel.ff; font.pixelSize: Style.font.caption
        font.underline: true
        elide: Text.ElideRight
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: panel.showOwnerInConfigs(srow.ownerEntry)
        }
      }
    }

    // One control per type. Every control is instantiated on every row, so
    // each binding has to stay type-safe even on rows it is not used for —
    // an enum's string value assigned to NumberField.value is a runtime error.
    Item {
      id: controlSlot
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(160)
      height: Style.space(32)

      // Numbers are edited in the unit a person uses: idle timers in minutes,
      // never in seconds. The registry's `scale` does the conversion, and the
      // CLI still speaks the stored unit.
      Row {
        visible: srow.isNumber
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(5)
        NumberField {
          anchors.verticalCenter: parent.verticalCenter
          enabled: srow.usable
          foreground: panel.fg
          fontFamily: panel.ff
          fieldWidth: Style.space(96)
          from: srow.isNumber && typeof srow.setting.display_min === "number" ? srow.setting.display_min : 0
          to: srow.isNumber && typeof srow.setting.display_max === "number" ? srow.setting.display_max : 999999
          stepSize: srow.isNumber && typeof srow.setting.display_step === "number" ? srow.setting.display_step : 1
          value: srow.isNumber && typeof srow.setting.display_value === "number" ? srow.setting.display_value : 0
          ToolTip.visible: hovered && !enabled
          ToolTip.text: srow.unavailableReason
          onModified: function(v) {
            if (!srow.usable) return
            var scale = typeof srow.setting.scale === "number" && srow.setting.scale > 0 ? srow.setting.scale : 1
            panel.queueSetting(srow.setting.id, Math.round(v * scale))
          }
        }
        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(26)
          text: srow.setting.display_unit || ""
          color: panel.dim; font.family: panel.ff; font.pixelSize: Style.font.caption
        }
      }

      // Decimals are typed like pixel values: one field, Enter to apply.
      // There is no slider: dragging one fired an apply per release and the
      // fixed debounce behind it made every drag feel late. The field sends
      // the raw accepted number to the existing queue, so it does not add a
      // second command path or step restriction.
      Row {
        visible: srow.isFloat
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(5)
        TextField {
          id: floatField
          objectName: "setting-float-input"
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(96)
          enabled: srow.usable
          text: srow.floatText()
          foreground: panel.fg; accent: Commons.Color.accent; font.family: panel.mono
          inputMethodHints: Qt.ImhFormattedNumbersOnly
          property string queuedValue: ""
          function submit() {
            var raw = text.trim()
            if (!srow.usable || !srow.validFloatText(raw)) return
            if (Number(raw) === Number(srow.setting.value) || queuedValue === raw) return
            queuedValue = raw
            panel.queueSetting(srow.setting.id, raw)
          }
          onAccepted: submit()
          onActiveFocusChanged: if (!activeFocus) submit()
          onTextChanged: if (text.trim() !== queuedValue) queuedValue = ""
          Keys.onEscapePressed: {
            text = srow.floatText()
            queuedValue = ""
            panel.releaseFocus()
          }
          ToolTip.visible: hovered && !enabled
          ToolTip.text: srow.unavailableReason
        }
        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(26)
          text: srow.setting.display_unit || srow.setting.unit || ""
          color: panel.dim; font.family: panel.ff; font.pixelSize: Style.font.caption
        }
      }

      ToggleSwitch {
        visible: srow.isBool
        enabled: srow.usable
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        checked: srow.setting.value === true || srow.setting.value === "true"
        foreground: panel.fg
        accent: Commons.Color.accent
        onToggled: if (srow.usable) panel.doSetSetting(srow.setting.id,
                      (srow.setting.value === true || srow.setting.value === "true") ? "false" : "true")
        ToolTip.visible: hovered && !enabled
        ToolTip.text: srow.unavailableReason
      }

      Dropdown {
        visible: srow.isChoice && !srow.isLongList
        enabled: srow.usable
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        showLabel: false
        value: srow.isChoice && typeof srow.setting.value === "string" ? srow.setting.value : ""
        options: srow.isChoice ? (srow.setting.options || []) : []
        fontFamily: panel.ff
        onChanged: function(v) { if (srow.usable && v !== srow.setting.value) panel.doSetSetting(srow.setting.id, v) }
        ToolTip.visible: hovered && !enabled
        ToolTip.text: srow.unavailableReason
      }

      // ~30 themes; a plain dropdown makes you hunt for the one you want.
      SearchableDropdown {
        visible: srow.isChoice && srow.isLongList
        enabled: srow.usable
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        showLabel: false
        placeholderText: "Search…"
        value: srow.isChoice && typeof srow.setting.value === "string" ? srow.setting.value : ""
        options: srow.isChoice ? (srow.setting.options || []) : []
        fontFamily: panel.ff
        onChanged: function(v) { if (srow.usable && v !== srow.setting.value) panel.doSetSetting(srow.setting.id, v) }
        ToolTip.visible: hovered && !enabled
        ToolTip.text: srow.unavailableReason
      }

      // Free strings are typed, not picked. Empty is a valid answer for the
      // XKB rows (no variant, no extra options) and sends "".
      TextField {
        id: stringField
        objectName: "setting-string-input"
        visible: srow.isText
        enabled: srow.usable
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        text: srow.isText ? String(srow.setting.value || "") : ""
        placeholderText: srow.setting.id === "input.kbVariant" || srow.setting.id === "input.kbOptions" ? "none" : ""
        foreground: panel.fg; accent: Commons.Color.accent; font.family: panel.mono
        property string queuedValue: ""
        function submit() {
          var raw = String(text)
          if (!srow.usable || raw === String(srow.setting.value || "") || queuedValue === raw) return
          queuedValue = raw
          panel.doSetSetting(srow.setting.id, raw)
        }
        onAccepted: submit()
        onActiveFocusChanged: if (!activeFocus) submit()
        onTextChanged: if (String(text) !== queuedValue) queuedValue = ""
        Keys.onEscapePressed: {
          text = srow.isText ? String(srow.setting.value || "") : ""
          queuedValue = ""
          panel.releaseFocus()
        }
        ToolTip.visible: hovered && !enabled
        ToolTip.text: srow.unavailableReason
      }
    }

    // Two ways back for one value, without touching the rest of its file.
    // Drawn only when they would change something, in a slot of fixed width so
    // that every control stays in one column.
    Item {
      id: revertSlot
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(64)
      height: Style.space(30)
      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0
        Button {
          visible: srow.setting.can_revert_default === true
          iconText: panel.icDefault; bordered: false; foreground: panel.dim; fontFamily: panel.ff
          enabled: !panel.busy
          tooltipText: panel.busy ? "Disabled: another Replicant operation is running." : "Back to Omarchy's default: " + srow.setting.default_text
          onClicked: panel.doRevert(srow.setting.id, "default")
        }
        Button {
          visible: srow.setting.can_revert_repo === true
          iconText: panel.icFromRepo; bordered: false; foreground: panel.dim; fontFamily: panel.ff
          enabled: !panel.busy
          tooltipText: panel.busy ? "Disabled: another Replicant operation is running." : "Back to what your repo has: " + srow.setting.repo_text
          onClicked: panel.doRevert(srow.setting.id, "repo")
        }
      }
    }
  }
}
