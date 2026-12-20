import SwiftUI

private struct ExportedPDFItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct RootWorkspaceView: View {
    @State private var store = LibraryStore()
    @State private var toolState = ToolState()
    @State private var commandBus = CanvasCommandBus()

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showingNewNotebookSheet = false
    @State private var newNotebookInitialFolderID: UUID?
    @State private var showingCamera = false
    @State private var exportedPDF: ExportedPDFItem?

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                store: store,
                onRequestNewNotebook: { folderID in
                    newNotebookInitialFolderID = folderID
                    showingNewNotebookSheet = true
                },
                onRequestExportPDF: { notebook in
                    exportPDF(for: notebook)
                }
            )
            .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 360)
        } detail: {
            detailWorkspace
                .toolbar(.hidden, for: .navigationBar)
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showingNewNotebookSheet) {
            NewNotebookSheet(store: store, initialFolderID: newNotebookInitialFolderID)
        }
        .sheet(isPresented: $showingCamera) {
            CameraPickerView { image in
                commandBus.insertImage(image)
            }
        }
        .sheet(item: $exportedPDF) { item in
            ShareSheetView(activityItems: [item.url])
        }
        .sheet(item: $commandBus.cropRequest) { request in
            if let sourceImg = store.loadImageAsset(filename: request.item.filename, notebookID: request.notebookID) {
                ImageCropSheet(
                    sourceImage: sourceImg,
                    initialCrop: request.item.normalizedCropRect
                ) { newNormalizedRect in
                    commandBus.applyCrop(newNormalizedRect, for: request)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            store.saveLibraryImmediately()
        }
    }

    // MARK: - Detail Workspace (Chrome Tab Bar + Persistent Per-Tab Canvases + Liquid Glass Floating Controls)

    private var detailWorkspace: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Slim Chrome-style top tab bar
                TabBarView(
                    store: store,
                    onNewNotebook: {
                        newNotebookInitialFolderID = store.activeNotebook?.folderID
                        showingNewNotebookSheet = true
                    },
                    onToggleSidebar: {
                        withAnimation(.snappy) {
                            columnVisibility = (columnVisibility == .detailOnly) ? .all : .detailOnly
                        }
                    }
                )
                .background(Color.black.opacity(0.75))

                // Main canvas area
                GeometryReader { geo in
                    ZStack(alignment: .top) {
                        if store.openTabIDs.isEmpty || store.activeNotebook == nil {
                            emptyWorkspaceView
                        } else {
                            // Keep open tabs mounted so switching Chrome tabs is instant and preserves scroll/zoom/undo!
                            ForEach(store.openTabIDs, id: \.self) { tabID in
                                let isActive = (store.activeTabID == tabID)
                                NotebookCanvasRepresentable(
                                    notebookID: tabID,
                                    isActive: isActive,
                                    store: store,
                                    toolState: toolState,
                                    commandBus: commandBus,
                                    revision: store.canvasRevision,
                                    activeTool: toolState.activeTool,
                                    penColorHex: toolState.penColorHex,
                                    highlighterColorHex: toolState.highlighterColorHex,
                                    currentWidth: toolState.currentWidth,
                                    eraserKind: toolState.eraserKind,
                                    eraserAutoReturn: toolState.eraserAutoReturn,
                                    drawOverPhotosMode: toolState.drawOverPhotosMode,
                                    allowFingerDrawing: toolState.allowFingerDrawing
                                )
                                .opacity(isActive ? 1 : 0)
                                .allowsHitTesting(isActive)
                                .zIndex(isActive ? 1 : 0)
                            }

                            if let activeNotebook = store.activeNotebook {
                                // Collapsible Liquid Glass floating toolbar
                                HStack {
                                    if toolState.isToolbarCollapsed {
                                        Spacer()
                                    }
                                    FloatingToolbarView(
                                        toolState: toolState,
                                        commandBus: commandBus,
                                        notebook: activeNotebook,
                                        store: store,
                                        onRequestCamera: { showingCamera = true },
                                        onRequestExportPDF: { exportPDF(for: activeNotebook) }
                                    )
                                }
                                .padding(.top, 10)
                                .padding(.horizontal, 14)
                                .zIndex(10)

                                // Bottom-right subtle zoom snap indicator & page counter
                                VStack {
                                    Spacer()
                                    HStack {
                                        Spacer()
                                        bottomStatusPills(for: activeNotebook)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 14)
                                }
                                .zIndex(10)

                                // Apple Pencil Pro Squeeze floating Liquid Glass palette
                                if let anchor = commandBus.squeezePaletteLocation {
                                    SqueezePaletteOverlay(
                                        toolState: toolState,
                                        commandBus: commandBus,
                                        isDarkPaper: activeNotebook.paperConfig.isDarkBackground,
                                        anchor: anchor,
                                        containerSize: geo.size
                                    ) {
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            commandBus.squeezePaletteLocation = nil
                                        }
                                    }
                                    .zIndex(20)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func bottomStatusPills(for notebook: Notebook) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if !toolState.drawOverPhotosMode {
                    Button {
                        toolState.drawOverPhotosMode = true
                    } label: {
                        Label("Editando fotos", systemImage: "hand.point.up.left.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCapsule(interactive: true)
                }

                if notebook.paperConfig.layoutMode == .paginated && commandBus.totalPages > 1 {
                    Text("\(commandBus.currentPageIndex) / \(commandBus.totalPages)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule()
                }

                if !commandBus.isSnappedToWidth {
                    Button {
                        commandBus.snapToFitWidth()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                .font(.caption2)
                            Text("\(commandBus.zoomPercentage)%")
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCapsule(interactive: true)
                    .help("Ajustar al ancho de la pantalla")
                }
            }
        }
    }

    private var emptyWorkspaceView: some View {
        VStack(spacing: 18) {
            Image(systemName: "applepencil.and.scribble")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.secondary)

            Text("Ningún cuaderno abierto")
                .font(.title3.weight(.semibold))

            Text("Abre un cuaderno desde la barra lateral o crea uno nuevo para empezar a escribir.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Button {
                newNotebookInitialFolderID = nil
                showingNewNotebookSheet = true
            } label: {
                Label("Crear cuaderno", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .liquidGlassCapsule(interactive: true, tint: Color.accentColor.opacity(0.35))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func exportPDF(for notebook: Notebook) {
        if let url = PDFExporter.export(notebook: notebook, store: store) {
            exportedPDF = ExportedPDFItem(url: url)
        }
    }
}
