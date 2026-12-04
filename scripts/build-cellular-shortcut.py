#!/usr/bin/env python3
"""Generate and Apple-sign the bundled 'Roam Cellular Toggle.shortcut' workflow.

Actions:
  1. Text: coerce Shortcut Input (ExtensionInput) into a concrete Text (WFStringContentItem) value
  2. If [Text] is "off":
       Set Cellular Data -> Turn Off (ShowWhenRun = False)
  3. Otherwise:
       If [Text] is "on":
         Set Cellular Data -> Turn On (ShowWhenRun = False)
       Otherwise:
         Set Cellular Data -> Toggle (ShowWhenRun = False)
       End If
  4. End If

Why the Text action + WFCoercionVariableAggrandizement + WFConditions template matter:
  On iOS 18+/26+/27+, an un-coerced `ExtensionInput` in `is.workflow.actions.conditional`
  has `effectiveContentClass == nil`, restricting supported operators to `(100, 101)`
  ("has any value" / "does not have any value"). Using a `Text` (`is.workflow.actions.gettext`)
  output with explicit `WFCoercionVariableAggrandizement` (`WFStringContentItem`) inside the
  modern `WFConditions` (`WFContentPredicateTableTemplate`) guarantees `WFCondition = 4` ("is")
  and its `WFTextInputParameter` ("off" / "on") validate cleanly on modern iOS Shortcuts.
"""

from __future__ import annotations

from pathlib import Path
import plistlib
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
OUTPUT_PATH = ROOT / "RoamControl/Resources/Roam Cellular Toggle.shortcut"

TEXT_ACTION_UUID = "A1B2C3D4-E5F6-4789-A012-3456789ABCDE"
GROUP_OUTER = "7B5A12E0-9C4D-4F8B-A1E2-3D4C5B6A7901"
GROUP_INNER = "8C6B23F1-0D5E-4A9C-B2F3-4E5D6C7B8A02"


def _make_text_conditional_action(group_id: str, match_string: str) -> dict:
    return {
        "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
        "WFWorkflowActionParameters": {
            "GroupingIdentifier": group_id,
            "WFControlFlowMode": 0,
            "WFConditions": {
                "WFSerializationType": "WFContentPredicateTableTemplate",
                "Value": {
                    "WFActionParameterFilterPrefix": 0,
                    "WFContentPredicateBoundedDate": 0,
                    "WFActionParameterFilterTemplates": [
                        {
                            "WFCondition": 4,
                            "WFConditionalActionString": match_string,
                            "WFInput": {
                                "Type": "Variable",
                                "Variable": {
                                    "WFSerializationType": "WFTextTokenAttachment",
                                    "Value": {
                                        "Type": "ActionOutput",
                                        "OutputName": "Text",
                                        "OutputUUID": TEXT_ACTION_UUID,
                                        "Aggrandizements": [
                                            {
                                                "Type": "WFCoercionVariableAggrandizement",
                                                "CoercionItemClass": "WFStringContentItem",
                                            }
                                        ],
                                    },
                                },
                            },
                        }
                    ],
                },
            },
        },
    }


def build_workflow_plist() -> dict:
    return {
        "WFWorkflowMinimumClientVersionString": "1113",
        "WFWorkflowMinimumClientVersion": 1113,
        "WFWorkflowClientVersion": "2605.0.5",
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowHasShortcutInputVariables": True,
        "WFWorkflowIcon": {
            "WFWorkflowIconStartColor": 4282601983,
            "WFWorkflowIconGlyphNumber": 59446,
        },
        "WFWorkflowImportQuestions": [],
        "WFWorkflowTypes": [],
        "WFWorkflowInputContentItemClasses": ["WFStringContentItem"],
        "WFWorkflowActions": [
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
                "WFWorkflowActionParameters": {
                    "UUID": TEXT_ACTION_UUID,
                    "WFTextActionText": {
                        "WFSerializationType": "WFTextTokenString",
                        "Value": {
                            "string": "\ufffc",
                            "attachmentsByRange": {
                                "{0, 1}": {
                                    "Type": "ExtensionInput",
                                    "Aggrandizements": [
                                        {
                                            "Type": "WFCoercionVariableAggrandizement",
                                            "CoercionItemClass": "WFStringContentItem",
                                        }
                                    ],
                                }
                            },
                        },
                    },
                },
            },
            _make_text_conditional_action(GROUP_OUTER, "off"),
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.cellulardata.set",
                "WFWorkflowActionParameters": {
                    "operation": "set",
                    "OnValue": False,
                    "ShowWhenRun": False,
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": GROUP_OUTER,
                    "WFControlFlowMode": 1,
                },
            },
            _make_text_conditional_action(GROUP_INNER, "on"),
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.cellulardata.set",
                "WFWorkflowActionParameters": {
                    "operation": "set",
                    "OnValue": True,
                    "ShowWhenRun": False,
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": GROUP_INNER,
                    "WFControlFlowMode": 1,
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.cellulardata.set",
                "WFWorkflowActionParameters": {
                    "operation": "toggle",
                    "ShowWhenRun": False,
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": GROUP_INNER,
                    "WFControlFlowMode": 2,
                },
            },
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": GROUP_OUTER,
                    "WFControlFlowMode": 2,
                },
            },
        ],
    }


def main() -> None:
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    workflow = build_workflow_plist()
    with tempfile.TemporaryDirectory() as tmp:
        unsigned_path = Path(tmp) / "Roam Cellular Toggle.unsigned.shortcut"
        with unsigned_path.open("wb") as stream:
            plistlib.dump(workflow, stream, fmt=plistlib.FMT_BINARY)
        subprocess.run(
            [
                "shortcuts",
                "sign",
                "--mode",
                "anyone",
                "--input",
                str(unsigned_path),
                "--output",
                str(OUTPUT_PATH),
            ],
            check=True,
        )

    signed_bytes = OUTPUT_PATH.read_bytes()
    if not signed_bytes.startswith(b"AEA1"):
        raise SystemExit(f"Unexpected signed shortcut header: {signed_bytes[:8]!r}")
    print(
        f"Signed shortcut written to {OUTPUT_PATH.relative_to(ROOT)} "
        f"({len(signed_bytes)} bytes, AEA1 header verified)"
    )


if __name__ == "__main__":
    main()
