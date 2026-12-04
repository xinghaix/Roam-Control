#!/usr/bin/env python3
"""Generate and Apple-sign the bundled 'Roam Cellular Toggle.shortcut' workflow.

Actions:
  1. If Shortcut Input is "off":
       Set Cellular Data -> Turn Off (ShowWhenRun = False)
  2. Otherwise:
       If Shortcut Input is "on":
         Set Cellular Data -> Turn On (ShowWhenRun = False)
       Otherwise:
         Set Cellular Data -> Toggle (ShowWhenRun = False)
       End If
  3. End If

When invoked from Roam Control via `shortcuts://x-callback-url/run-shortcut`,
passing `input=text&text=off` deterministically disables cellular data and
`input=text&text=on` deterministically re-enables it; tapping the shortcut
directly from Control Center, Home Screen, Action Button, or Back Tap toggles
cellular data.
"""

from __future__ import annotations

from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
OUTPUT_PATH = ROOT / "RoamControl/Resources/Roam Cellular Toggle.shortcut"

GROUP_OUTER = "7B5A12E0-9C4D-4F8B-A1E2-3D4C5B6A7901"
GROUP_INNER = "8C6B23F1-0D5E-4A9C-B2F3-4E5D6C7B8A02"


def build_workflow_plist() -> dict:
    return {
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowClientVersion": "2605.0.5",
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowHasShortcutInputVariables": True,
        "WFWorkflowIcon": {
            "WFWorkflowIconStartColor": 4282601983,
            "WFWorkflowIconGlyphNumber": 59446,
        },
        "WFWorkflowImportQuestions": [],
        "WFWorkflowTypes": ["NCWidget", "WatchKit"],
        "WFWorkflowInputContentItemClasses": ["WFStringContentItem"],
        "WFWorkflowActions": [
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": GROUP_OUTER,
                    "WFControlFlowMode": 0,
                    "WFCondition": 4,
                    "WFConditionalActionString": "off",
                    "WFInput": {
                        "Type": "Variable",
                        "Variable": {
                            "WFSerializationType": "WFTextTokenAttachment",
                            "Value": {
                                "Type": "ExtensionInput",
                            },
                        },
                    },
                },
            },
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
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
                "WFWorkflowActionParameters": {
                    "GroupingIdentifier": GROUP_INNER,
                    "WFControlFlowMode": 0,
                    "WFCondition": 4,
                    "WFConditionalActionString": "on",
                    "WFInput": {
                        "Type": "Variable",
                        "Variable": {
                            "WFSerializationType": "WFTextTokenAttachment",
                            "Value": {
                                "Type": "ExtensionInput",
                            },
                        },
                    },
                },
            },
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
    print(f"Signed shortcut written to {OUTPUT_PATH.relative_to(ROOT)} ({len(signed_bytes)} bytes, AEA1 header verified)")


if __name__ == "__main__":
    main()
