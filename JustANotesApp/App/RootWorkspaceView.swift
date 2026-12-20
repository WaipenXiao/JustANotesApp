import PhotosUI
import SwiftUI
import UIKit

private struct ExportedPDFItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct RootWorkspaceView: View {
    @State private var store = LibraryStore()
    @State private var commandBus = CanvasCommandBus()

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showingNewNotebookSheet = false
    @State private var newNotebookInitialFolderID: UUID?
    @State private var showingCamera = false
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPrecisePenPopover = false
    @State private var showingPaperSettings = false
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
            .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
        } detail: {
            NavigationStack {
                detailWorkspace
                    .navigationTitle(store.activeNotebook?.title ?? "JustANotesApp")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        if let activeNotebook = store.activeNotebook {
                            // Native iPadOS 26 Liquid Glass Undo / Redo pill (just like Apple Notes)
                            ToolbarItemGroup(placement: .topBarLeading) {
                                Button {
                                    commandBus.undo()
                                } label: {
                                    Image(systemName: "arrow.uturn.backward")
                                }
                                .disabled(!commandBus.canUndo)

                                Button {
                                    commandBus.redo()
                                } label: {
                                    Image(systemName: "arrow.uturn.forward")
                                }
                                .disabled(!commandBus.canRedo)
                            }

                            // Center native Liquid Glass tools cluster
                            ToolbarItemGroup(placement: .principal) {
                                // Precise ±0.1 width & adaptive OLED/Light presets popover
                                Button {
                                    showingPrecisePenPopover.toggle()
                                } label: {
                                    HStack(spacing: 6) {
                                        if commandBus.currentToolIsInking {
                                            Circle()
                                                .fill(Color(hex: commandBus.currentToolColorHex))
                                                .frame(width: 11, height: 11)
                                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.8))
                                        } else {
                                            Image(systemName: "slider.horizontal.3")
                                                .font(.caption)
                                        }
                                        Text(commandBus.currentToolSupportsWidth
                                             ? String(format: "%.1f", commandBus.currentToolWidth)
                                             : commandBus.currentToolLabel)
                                            .font(.subheadline.monospacedDigit().weight(.semibold))
                                    }
                                }
                                .popover(isPresented: $showingPrecisePenPopover) {
                                    PrecisePenPopover(
                                        commandBus: commandBus,
                                        isDarkPaper: activeNotebook.paperConfig.isDarkBackground
                                    )
                                }

                                // Insert Photos (Camera / Gallery / Clipboard Paste)
                                Menu {
                                    Button {
                                        showingCamera = true
                                    } label: {
                                        Label("Tomar foto", systemImage: "camera")
                                    }
                                    Button {
                                        showingPhotoPicker = true
                                    } label: {
                                        Label("Elegir de Fotos", systemImage: "photo.on.rectangle")
                                    }
                                    Button {
                                        if let pasted = UIPasteboard.general.image {
                                            commandBus.insertImage(pasted)
                                        }
                                    } label: {
                                        Label("Pegar del portapapeles", systemImage: "doc.on.clipboard")
                                    }
                                } label: {
                                    Label("Insertar foto", systemImage: "photo.badge.plus")
                                }

                                // Pencil mode: Draw over photos vs Select/Edit photos
                                Button {
                                    commandBus.drawOverPhotosMode.toggle()
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } label: {
                                    Image(systemName: commandBus.drawOverPhotosMode ? "pencil.and.outline" : "hand.point.up.left.fill")
                                        .foregroundStyle(commandBus.drawOverPhotosMode ? Color.primary : Color.orange)
                                }
                                .help(commandBus.drawOverPhotosMode
                                      ? "Modo lápiz: dibuja encima de fotos sin seleccionarlas"
                                      : "Modo editar fotos: toca una foto para moverla, escalarla o recortarla")

                                // Paper settings (background OLED/RGB, ruled lines, opacity, A2-A5, paginated/infinite)
                                Button {
                                    showingPaperSettings.toggle()
                                } label: {
                                    Image(systemName: "doc.plaintext")
                                }
                                .popover(isPresented: $showingPaperSettings) {
                                    PaperSettingsPopover(notebook: activeNotebook, store: store)
                                }
                            }

                            // Trailing native Liquid Glass actions cluster
                            ToolbarItemGroup(placement: .topBarTrailing) {
                                if activeNotebook.paperConfig.layoutMode == .paginated {
                                    Button {
                                        commandBus.addPage()
                                    } label: {
                                        Label("Añadir página", systemImage: "doc.badge.plus")
                                    }
                                }

                                Button {
                                    commandBus.isToolPickerVisible.toggle()
                                } label: {
                                    Image(systemName: commandBus.isToolPickerVisible
                                          ? "pencil.tip.crop.circle.fill"
                                          : "pencil.tip.crop.circle")
                                }
                                .help("Mostrar u ocultar la paleta de Apple Pencil")

                                Button {
                                    exportPDF(for: activeNotebook)
                                } label: {
                                    Label("Exportar PDF", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                    }
            }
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
        .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    await MainActor.run {
                        commandBus.insertImage(uiImage)
                        selectedPhotoItem = nil
                    }
                }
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

    // MARK: - Detail Workspace

    private var detailWorkspace: some View {
        ZStack(alignment: .top) {
            // Distinct desk backdrop so sidebar Liquid Glass refracts nicely and page edges stand out clearly
            Color(hex: "#1C1C1E").ignoresSafeArea()

            if store.openTabIDs.isEmpty || store.activeNotebook == nil {
                emptyWorkspaceView
            } else {
                // Keep all open Chrome-style tabs mounted for instant switching & preserved scroll/zoom/undo
                ForEach(store.openTabIDs, id: \.self) { tabID in
                    let isActive = (store.activeTabID == tabID)
                    NotebookCanvasRepresentable(
                        notebookID: tabID,
                        isActive: isActive,
                        store: store,
                        commandBus: commandBus,
                        revision: store.canvasRevision
                    )
                    .ignoresSafeArea(.container, edges: .bottom)
                    .opacity(isActive ? 1 : 0)
                    .allowsHitTesting(isActive)
                    .zIndex(isActive ? 1 : 0)
                }

                // Slim floating Liquid Glass Chrome-style tab strip right under the native navigation bar
                TabBarView(
                    store: store,
                    onNewNotebook: {
                        newNotebookInitialFolderID = store.activeNotebook?.folderID
                        showingNewNotebookSheet = true
                    }
                )
                .padding(.top, 2)
                .zIndex(10)

                // Top-right subtle status pills (photo edit banner, page counter, fit-to-width zoom snap)
                if let activeNotebook = store.activeNotebook {
                    VStack {
                        HStack {
                            Spacer()
                            floatingStatusPills(for: activeNotebook)
                        }
                        .padding(.top, 44)
                        .padding(.horizontal, 14)
                        Spacer()
                    }
                    .zIndex(10)
                }
            }
        }
    }

    private func floatingStatusPills(for notebook: Notebook) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if !commandBus.drawOverPhotosMode {
                    Button {
                        commandBus.drawOverPhotosMode = true
                    } label: {
                        Label("Editando fotos (toca para volver al lápiz)", systemImage: "hand.point.up.left.fill")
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
                    .help("Encajar exactamente al ancho de pantalla")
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
