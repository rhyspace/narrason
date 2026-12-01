#!/usr/bin/env python3
"""Generate inspectable share-sheet workflows; sign with Apple's shortcuts CLI."""
import plistlib
from pathlib import Path

root = Path(__file__).resolve().parents[1] / 'clients/ios/Shortcuts'
for title, intent, glyph in [('现在读文件', 'NarrateSharedFileIntent', 61458), ('稍后读文件', 'SaveSharedFileForLaterIntent', 61458)]:
    workflow = {
        'WFWorkflowName': title,
        'WFWorkflowClientVersion': '3600.0.1',
        'WFWorkflowMinimumClientVersion': 900,
        'WFWorkflowMinimumClientVersionString': '900',
        'WFWorkflowTypes': ['ActionExtension'],
        'WFWorkflowHasShortcutInputVariables': True,
        'WFWorkflowHasOutputFallback': False,
        'WFWorkflowInputContentItemClasses': ['WFGenericFileContentItem', 'WFPDFContentItem', 'WFImageContentItem', 'WFStringContentItem', 'WFRichTextContentItem', 'WFURLContentItem'],
        'WFWorkflowOutputContentItemClasses': [],
        'WFWorkflowImportQuestions': [],
        'WFWorkflowNoInputBehavior': {'Name': 'WFWorkflowNoInputBehaviorStopWithError', 'Parameters': {'ErrorMessage': '请从文件、文字或网页的分享面板运行。'}},
        'WFWorkflowIcon': {'WFWorkflowIconStartColor': 2071128575, 'WFWorkflowIconGlyphNumber': glyph},
        'WFWorkflowActions': [{
            'WFWorkflowActionIdentifier': 'com.narrason.ios.local.' + intent,
            'WFWorkflowActionParameters': {
                'AppIntentDescriptor': {'AppIntentIdentifier': intent, 'BundleIdentifier': 'com.narrason.ios.local', 'Name': 'Narrason', 'TeamIdentifier': 'S79N36J3FG'},
                'file': {'WFSerializationType': 'WFTextTokenAttachment', 'Value': {'Type': 'ExtensionInput'}},
            },
        }],
    }
    (root / (title + '.plist')).write_bytes(plistlib.dumps(workflow, fmt=plistlib.FMT_XML, sort_keys=False))
    print(title)
