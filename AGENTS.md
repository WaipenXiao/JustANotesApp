# JustANotesApp — Project Brain (`AGENTS.md`)

## 1. Product Vision & User Preferences
**JustANotesApp** is a personal, native **iPadOS 26** handwritten note-taking app built specifically for an **iPad Pro M4 + Apple Pencil Pro**, designed as a minimalist **"Apple Notes+"**:
- **Zero bloat:** Only notebooks and nested folders. No AI buttons, no checklists, no tables, no "Quick Note", no PDF import clutter.
- **Visual design:**
  - Pure dark OLED aesthetic (`#000000` paper default on `#1A1A1D` desk surround so page edges are unmistakable), **flat paper with NO border, NO shadow, NO rounded corners** (clean Freenotes-style sheet).
  - **No blue app accent & monochrome folders:** `AccentColor` is pure monochrome white (`#FFFFFF`); folders are completely colorless (pure monochrome icons & rows, no color tint/picker).
  - **Single floating Liquid Glass drop sidebar** positioned *over* the left side of the open notebook so ink strokes and paper refract behind it. Single vertical column with expandable nested folders, subfolders, and plain minimalist notebook rows (no individual glass boxes per notebook). Header has collapse (`sidebar.left`) on the left and Add Folder + Add Notebook (`+`) on the right. Folder counts sum **only final notebooks** recursively (subfolders never count as +1). Clicking a folder selects it (`store.selectedFolderID`), and tapping `+` in the sidebar pre-selects that folder in `NewNotebookSheet`. Notebooks are created strictly from the folder sidebar (no `+` button in the top tab bar).
  - **100% Native `PKCanvasView` Ink Engine + Custom Static Apple Liquid Glass Bar & 2-Level Squeeze Arc (NO drifting `PKToolPicker`):**
    - Uses pure **`PKCanvasView`** for native Retina vector ink, pressure, tilt, barrel-roll gyroscope, hover shadow, native Lasso, native Eraser, and Undo/Redo — WITHOUT attaching Apple's drifting/minimizing `PKToolPicker`!
    - Hardware Apple Pencil Pro gestures (Squeeze with exact `hoverPose.location` + Double-Tap) are handled directly via **`UIPencilInteraction` (`UIPencilInteractionDelegate`)**.
    - **Top layout (shifts right smoothly when sidebar opens):** Row 1 = standalone circular native Liquid Glass `.buttonStyle(.glass)` expand-sidebar button (far top-left when sidebar is closed) + slim Chrome open-notebook tabs (`TabBarView`); Row 2 = Left Liquid Glass document-actions capsule (Undo/Redo, Photo, Pencil/Photo mode, Paper Settings, Add Page, Export PDF) + immediately adjacent static Apple-style Liquid Glass tool dock (`StaticAppleToolBar` with vertical Apple-style tool artwork, active tool's Dimension-2 favorite color circles for 1-tap switching, exact `±0.1` width popover, and palette editor).
    - **100% Native Apple Pencil Hover & Liquid Glass:** Every interactive button, folder row, notebook row, tab chip, tool, color dot, and photo action button uses Apple's native `.hoverEffect(.highlight)` + `.contentShape(.hoverEffect, ...)` (SwiftUI), `.buttonStyle(.glass)` (standalone Liquid Glass buttons), or `UIGlassEffect` + `UIHoverStyle` (UIKit) — never custom fake hover or fake glass.
    - **Apple Pencil Pro 2-Level Curved Liquid Glass Squeeze Palette (`SqueezePaletteOverlay`):** Level 1 = real curved Liquid Glass arc anchored right beside the Pencil tip (`~24pt` inner edge, left/upper-left for right-handed ergonomics; Undo/Redo + tools + `···`); Level 2 = tapping any inking tool springs open an attached curved Liquid Glass color bubble right outside that tool showing all favorite colors assigned to that specific tool as Apple-style colored pens.
    - **Hold-to-Snap Geometry (`GeometrySnapEngine.swift`) & Subtle Handwriting Smoothing (`StrokeSmoother.swift`):** Drawing a line, circle, oval, square, rectangle, or triangle and holding for `0.42s` snaps with haptic feedback to a live vector preview resizable while holding down and commits as a native `PKStroke` on lift. Adjustable corner-preserving handwriting smoothing slider (`0%–100%`, default subtle `25%`, persisted) + unified per-notebook `drawingHistory` Undo/Redo stack so smoothed strokes and snapped geometry undo/redo in 1 single step.
- **Paper & Zoom behavior:**
  - Paper sizes: **A2, A3, A4, A5** (ISO 216 pt dimensions).
  - Layout modes: **Paginated** or **Infinite Vertical** (starts at `1.5×` page height, progressively grows by `+0.75×` page height after lifting the Pencil when writing near the bottom — never a 2D whiteboard, never resized mid-stroke).
  - Configurable background color (pure OLED black default + presets + RGB) and ruled lines (enabled, color, opacity, spacing). The last created notebook's `PaperConfig` is persisted in `LibraryStore` and reused as the default when creating new notebooks.
  - **Zoom:** Exact `100.0%` edge-to-edge screen width fit (`view.bounds.width / paperWidth`, `0pt` side gap). Uses a custom `UIPinchGestureRecognizer` (disabling `UIScrollView.pinchGestureRecognizer`) so movement is strictly vertical whenever `zoomScale <= 100%` (both during scroll AND pinch), free X+Y when `> 100%`, and a firm live magnetic haptic detent clicks smoothly into `100.0%` mid-pinch (`±3.6%` capture, `±11.2%` zero-jump breakaway, `0.95` rigid haptic).
- **Storage & Export:**
  - Stored locally inside `Documents/` (`UIFileSharingEnabled = YES`, `LSSupportsOpeningDocumentsInPlace = YES`) so notebooks and exported PDFs are visible directly in Apple's **Files** app.
  - PDF export slices infinite pages cleanly into standard paper-sized PDF pages and presents `UIActivityViewController` via `IPadSharePresenter` with an explicit iPad `popoverPresentationController` anchor.

---

## 2. Development & Deployment Environment (Arch Linux -> Cloud macOS -> iPad Pro M4)
The user develops on an **ASUS ROG Zephyrus G14 (2024) running Arch Linux (no MacBook)**.

- **GitHub Secondary Repo (Public, unlimited free `macos-26` minutes):**
  - Repo: `https://github.com/WaipenXiao/JustANotesApp`
  - Isolated repo-only SSH deploy key: `.git/id_justanotesapp_ed25519` (configured via local `git config core.sshCommand` and `user.name = WaipenXiao`; never touches `~/.ssh` or the user's primary GitHub account).
- **Automated Cloud Build Pipeline (`.github/workflows/build-ipa.yml`):**
  - Runs on GitHub-hosted **`macos-26`** (Apple Silicon with **Xcode 26**).
  - Uses **XcodeGen** (`project.yml`) + `Scripts/stamp_version.py` (`MARKETING_VERSION = 1.0.<run_number>`, `CURRENT_PROJECT_VERSION = <run_number>`).
  - Builds unsigned Release `.app` (`CODE_SIGNING_ALLOWED=NO`), packages `JustANotesApp.ipa`, creates GitHub Release `v1.0.<run_number>`, and updates `source.json` on the `feed` branch via `Scripts/update_sidestore_source.py`.
  - SideStore source feed URL: `https://raw.githubusercontent.com/WaipenXiao/JustANotesApp/feed/source.json`.
- **Installing `.ipa` from Arch Linux onto iPad Pro M4:**
  - `usbmuxd` + `libimobiledevice` installed and active (`systemctl is-active usbmuxd` → `active`).
  - Permanent fixed **`iloader`** installed at `~/.local/opt/iloader`, wrapper `~/.local/bin/iloader`, desktop entry `~/.local/share/applications/iloader.desktop` (with conflicting Ubuntu `libwayland-*.so*` removed and `WEBKIT_DISABLE_DMABUF_RENDERER=1` set so it runs cleanly on Arch KDE/Wayland).
  - Standard iteration loop:
    1. Edit Swift files locally → `git add -A && git commit && git push origin main`.
    2. Wait ~75–85s and check `https://api.github.com/repos/WaipenXiao/JustANotesApp/actions/runs?per_page=3` (with `Cache-Control: no-cache`).
    3. Download the new `.ipa` directly to `/home/anrema/Documents/Proj/NoteTakingApp/JustANotesApp.ipa` (gitignored) so the user clicks **Install IPA** in `iloader` in 10 seconds without touching a terminal.

---

## 3. Architecture & File Map
```
project.yml                                      # XcodeGen spec (iOS 26.0, SWIFT_VERSION 5.0, iPad-only)
.github/workflows/build-ipa.yml                  # macos-26 Xcode 26 CI -> Release IPA -> SideStore feed
Scripts/stamp_version.py                         # Stamps MARKETING_VERSION & build number into project.yml
Scripts/update_sidestore_source.py               # Maintains SideStore v2 source.json on `feed` branch
JustANotesApp/
├── Info.plist                                   # File Sharing, Camera, Photos, iPad orientations
├── Assets.xcassets/                             # AccentColor (#FFFFFF), LaunchBackground (#000000), AppIcon
├── App/
│   ├── JustANotesApp.swift                      # @main entry point (.preferredColorScheme(.dark))
│   └── RootWorkspaceView.swift                  # Full-bleed canvas ZStack, centered floating Liquid Glass top bar, floating sidebar drop
├── Models/
│   ├── ColorHex.swift                           # Hex <-> UIColor/Color + relativeLuminance
│   ├── FolderItem.swift                         # Nested folders (default warm gold #FFD60A)
│   ├── PaperConfig.swift                        # PaperSize (A2-A5), LayoutMode (paginated/infiniteVertical), RuledLinesConfig
│   ├── CanvasImageItem.swift                    # Logical frame, normalized cropRect, zIndex, asset filename
│   ├── Notebook.swift                           # Notebook + NotePageMetadata
│   ├── ToolModels.swift                         # ColorPalettePreference + 8 curated OLED/Light color presets
│   └── DockToolModels.swift                     # DockToolKind, DockToolSlot, ToolPaletteStore (persisted PKToolPicker items + dark-mode color conversion)
├── Storage/
│   ├── LibraryStore.swift                       # @Observable Documents/ persistence, folders/notebooks CRUD, tabs
│   └── PDFExporter.swift                        # Sliced multi-page PDF rendering (background, ruled lines, cropped photos, PKDrawing)
├── Canvas/
│   ├── PaperBackdropView.swift                  # DocumentPaperView: flat UIView sheets + vector CAShapeLayer ruled lines
│   ├── InteractivePhotoOverlay.swift            # Drag, proportional corner resize, crop/duplicate/delete floating bar
│   ├── StrokeSmoother.swift                     # Subtle corner-preserving Gaussian handwriting smoother for PKStroke
│   ├── GeometrySnapEngine.swift                 # Hold-to-Snap recognizer (line/circle/oval/square/rect/triangle) + live resize + ShapeHoldObserverGesture
│   ├── NotebookCanvasController.swift           # JustACanvasView, CanvasCommandBus, GPU-synced documentStageView + PKCanvasView + UIPencilInteraction
│   └── NotebookCanvasRepresentable.swift        # UIViewControllerRepresentable bridge
└── Views/
    ├── GlassHelpers.swift                       # iPadOS 26 .glassEffect helpers (.liquidGlassCapsule / .liquidGlassCard)
    ├── SidebarView.swift                        # Giant floating Liquid Glass sidebar drop + drag & drop
    ├── TabBarView.swift                         # Slim monochrome Chrome-style open-notebook tabs
    ├── AppleToolGraphic.swift                   # Vector Apple Notes-style vertical tool illustrations (pens, highlighter, pink eraser, striped lasso, ruler)
    ├── StaticAppleToolBar.swift                 # Static top-right Liquid Glass Apple-style tool dock + per-tool 1-tap color circles + quick popovers
    ├── SqueezePaletteOverlay.swift              # 2-Level curved Liquid Glass Apple Pencil Pro Squeeze arc + attached per-tool color speech-bubble
    ├── PrecisePenPopover.swift                  # Direct numeric width + ±0.1 steppers + 8 presets + RGB + persisted auto-return eraser + palette editor link
    ├── ToolPaletteEditorSheet.swift             # 2D palette editor (tool order, exact 0.1pt widths, per-tool favorite colors)
    ├── NewNotebookSheet.swift                   # Notebook creation sheet with live mini preview
    ├── PaperSettingsPopover.swift               # Live paper customization popover
    ├── FolderEditorSheet.swift                  # Create/edit/move folder sheets
    └── CameraAndShareHelpers.swift              # CameraPickerView, IPadSharePresenter, interactive ImageCropSheet
```

---

## 4. Critical Technical Gotchas (Do NOT Repeat!)
1. **Never wrap `PKCanvasView` inside an outer zooming `UIScrollView`:** Stretching `PKCanvasView` externally makes strokes blurry. Always let `PKCanvasView` itself be the zooming `UIScrollView`.
2. **Never rely on inserting paper views into `PKCanvasView.subviews` (`PKTiledView`) on iPadOS 26, AND never use `isOpaque = true` on `PKCanvasView`:** Both make the paper invisible. Always keep `canvasView.isOpaque = false`, `canvasView.backgroundColor = .clear`, and render `documentStageView` (holding `DocumentPaperView` + `photosContainerView`) as a **sibling strictly behind `canvasView`** synchronized via `CATransaction.setDisableActions(true)` + `CATransform3DMakeAffineTransform(scale.concatenating(translate))` for 0ms GPU-locked zoom/pan!
3. **Never fight `UIScrollView`'s built-in pinch recognizer:** Overwriting `zoomScale` or `contentOffset.x` while `UIScrollView.pinchGestureRecognizer` is active causes trapped pinches and jumps. Instead, disable `canvasView.pinchGestureRecognizer?.isEnabled = false` and drive `canvasView.zoomScale`, `contentInset`, and `contentOffset` atomically from our own `customPinchGesture` (`UIPinchGestureRecognizer`), cancelling `panGestureRecognizer` on `.began` and calling `setZoomScale(finalScale, animated: false)` + `setNeedsLayout()`/`setNeedsDisplay()` on `.ended` so `PKCanvasView` renders razor-sharp Retina ink tiles.
4. **Eliminate `"Select All | Insert Space"` popup:** Both override `canPerformAction` on `JustACanvasView` AND disable internal 1-finger single-tap `UITapGestureRecognizer`s inside `PKCanvasView` whenever `!(tool is PKLassoTool)`. Also put `.background(Color.black.opacity(0.001)).onTapGesture {}` on floating SwiftUI overlays (like `SidebarView`) so taps never bleed through to `PKCanvasView`.
5. **Keep Apple Pencil Pro Squeeze & Double-Tap always alive:** Attach a `UIHoverGestureRecognizer` on `canvasView` + restore `canvasView.becomeFirstResponder()` after every sheet/popover dismisses.
6. **Image Edit Mode (`drawOverPhotosMode == false`):** Explicitly set `canvasView.drawingGestureRecognizer.isEnabled = commandBus.drawOverPhotosMode` so touching outside an image never draws ink.
7. **iPadOS 26 Liquid Glass rules:**
   - Put `.frame(width: 44, height: 44).contentShape(Circle()/Rectangle())` and `.liquidGlassCapsule(interactive: true)` **inside** `Button`'s `label:` (never wrap `.liquidGlassCapsule(interactive: true)` *outside* a `.buttonStyle(.plain)` button, or taps can be swallowed).
   - Always apply `.glassEffect(.regular, in: ...)` **directly** onto the container holding the foreground icons/content (NEVER inside `.background { Capsule().glassEffect(...) }`, or iPadOS 26 `GlassEffectContainer` composites the glass surface *over* the icons, making them appear dimmed behind the glass!). Never fake glass refraction with custom blurs/gradients — use pure native `.glassEffect(.regular, in: ...)`.
8. **iPadOS `UIActivityViewController` sharing:** Never present `UIActivityViewController` in a bare SwiftUI `.sheet`; always use `IPadSharePresenter` with an explicit `popoverPresentationController.sourceView` / `sourceRect`, and slice tall infinite canvases into standard page heights when rendering PDFs to prevent OOM crashes.
9. **XcodeGen `project.yml`:** Omit the `info:` block when maintaining a custom `JustANotesApp/Info.plist` (use `INFOPLIST_FILE: JustANotesApp/Info.plist` in `settings.base` instead), otherwise XcodeGen overwrites `Info.plist`.
10. **SwiftUI ternary `.foregroundStyle`:** Always use matching concrete types (e.g. `Color.primary : Color.secondary.opacity(0.4)`, never `.primary : .secondary.opacity(0.4)` or `.white : .secondary`).
11. **Do NOT use `PKToolPicker` for tool UI:** Apple's floating `PKToolPicker` drifts around the screen, minimizes into a corner ball, shares colors across duplicate `InkType`s, deduplicates them in Squeeze, resets widths to cached `11pt`, and blocks drawing on `PKToolPickerCustomItem`. Instead, drive `PKCanvasView.tool` & `PKCanvasView.isRulerActive` directly from our static top `StaticAppleToolBar` + `UIPencilInteraction` (`didReceiveSqueeze` with `hoverPose.location` + `didReceiveTap`) feeding our curved Liquid Glass `SqueezePaletteOverlay`.
12. **PencilKit Dark Mode Color Conversion (`PKInkingTool.convertColor`):** Always convert visual OLED dark colors via `PKInkingTool.convertColor(visual, from: .dark, to: .light)` when constructing `PKInkingTool` on dark paper, and clamp widths to `inkType.validWidthRange`. Use `.stroke(...)` (not `.strokeBorder(...)`) on custom `Shape`s like `CurvedArcBandShape`.
