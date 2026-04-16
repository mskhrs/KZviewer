# KZviewer User Manual

## Overview

**KZviewer** is a desktop app for viewing and editing macOS **Extended Attributes (xattr)**. It lists the files in a folder and lets you inspect, add, update, or delete the xattrs attached to each file.

> The "KZ" in the name comes from the Japanese for extended attributes — **K**akuchō **Z**okusei (拡張属性).

---

## Window layout

The app uses a **three-pane layout**: a sidebar on the left, with the attribute list and attribute value editor stacked on the right.

```
+----------------+--------------------+
|                |    Attributes      |
|    Sidebar     +--------------------+
|   (Files)      |  Attribute Value   |
|                |    (Editor)        |
+----------------+--------------------+
```

---

## Basic usage

### 1. Choose a folder

1. Click **"Choose Folder"** in the toolbar or at the bottom of the sidebar.
2. Pick the folder containing the files you want to inspect.
3. The folder path is shown in the sidebar's **"Folder"** field and its files are loaded into the list.

> **Tip:** The last opened folder is saved automatically and restored on next launch.

---

### 2. Browse the file list

The sidebar table shows these columns:

| Column | Description |
|--------|-------------|
| **Name** | File name (with icon) |
| **Kind** | File kind (e.g. PDF, Text) |
| **Date Modified** | Last modification date |

- **Click a column header** to sort by that column.
- Default sort is **Date Modified, descending** (newest first).
- Hovering over a file name shows the full path as a tooltip.

**Double-click a file** to open it with its default macOS app.

---

### 3. Inspect extended attributes

1. **Single-click** a file in the sidebar to select it.
2. The file path appears in the **"Selected File"** field of the detail area.
3. The **"Attributes"** section lists every xattr attached to that file, with name and data size.
4. **Click an attribute** to show its value in the **"Attribute Value"** section.

---

### 4. Switching the value encoding

The **"Encoding"** picker in the "Attribute Value" section toggles how the value is displayed:

| Encoding | Description |
|----------|-------------|
| **UTF-8** | Interpret the bytes as UTF-8 text (disabled if the value is not valid UTF-8). |
| **Hex** | Show the raw byte sequence as hexadecimal. |
| **Base64** | Show the Base64-encoded form of the value. |

---

## Edit mode

Adding, updating, or deleting attributes requires **edit mode** to be enabled.

### Toggling edit mode

- Click **"Start Editing"** in the top-right of the detail area to enable edit mode.
- While enabled, the UI takes on an **orange tint** and shows **"Editing mode is ON"** at the top.
- Click **"Exit Editing"** to return to read-only mode.

---

## Attribute operations

### Add an attribute

1. Enable edit mode.
2. Click **"Add Attribute"**.
3. In the dialog, pick a preset attribute name from the combo box or type any name.
4. Click **"Add"**.

> Preset names (attributes that already exist on the file are excluded):
> - `com.apple.quarantine`
> - `com.apple.metadata:kMDItemWhereFroms`
> - `com.apple.metadata:kMDItemDownloadedDate`
> - `com.apple.FinderInfo`
> - `com.apple.lastuseddate#PS`

---

### Update an attribute

1. Enable edit mode.
2. Select an attribute in the list.
3. Edit the **name** or **value** in the "Attribute Value" section.
4. Click **"Set / Update"** to save.

---

### Delete attributes

**Delete a single attribute:**
1. Enable edit mode.
2. Select the attribute in the list.
3. Click **"Delete Selected"**.

**Delete multiple attributes at once:**
1. Enable edit mode.
2. Select multiple attributes (⌘-click or Shift-click).
3. Click **"Delete Selected"**.

**Right-click (context menu) is also available:**
- Right-click in the attribute list → **"Add Attribute"** / **"Delete Selected"**
- Right-click on a specific attribute → **"Delete '<name>'"** (or **"Delete Selected (n)"** if multiple are selected)

---

### Clearing the editor

Click **"Clear"** to reset the name and value fields in the "Attribute Value" section.

---

## Toolbar

| Button | Icon | Description |
|--------|------|-------------|
| **Choose Folder** | 📁 | Open the folder chooser dialog |
| **Reload Files** | 🔄 | Reload the current file list |

---

## Status bar

The bottom of the detail area shows the current state:

| Example | Meaning |
|---------|---------|
| `Ready` | Initial state |
| `Loaded N file(s)` | Loaded N files |
| `Loaded N attribute(s)` | Loaded N attributes |
| `Read 'key' (N bytes)` | Read an attribute value |
| `Set 'key' (N bytes)` | Wrote an attribute value |
| `Deleted 'key'` | Deleted an attribute |
| `Editing enabled` | Edit mode is on |
| `Read-only mode` | Read-only mode |
| `Error` | An error occurred |

---

## Errors

Errors are shown in an alert dialog.

### Common errors

| Error | Cause / resolution |
|-------|--------------------|
| `Please choose a file first.` | No file is selected. Pick one from the sidebar. |
| `Selected file does not exist.` | The file may have been moved or deleted. Use "Reload Files" to refresh. |
| `Attribute name is required.` | The attribute name is empty. Enter a name. |
| `Read-only mode. Enable editing to ...` | Edit mode is off. Click "Start Editing" to enable it. |
| `setxattr failed: Operation not permitted` | Writing to a system-protected attribute, or insufficient permissions on the file. Try a custom key like `com.example.test` to verify. |
| `Hex value is invalid.` | The hex input is malformed (odd length, or contains non-hex characters). |
| `Base64 value is invalid.` | The Base64 input is malformed. |

---

## Notes

- System-protected attributes (e.g. some `com.apple.*` keys) may refuse writes.
- Hidden files (names starting with `.`) are not listed.
- If the app lacks access to the target folder, file loading may fail.

---

## Requirements

- macOS (SwiftUI + AppKit)
- Build with Xcode
