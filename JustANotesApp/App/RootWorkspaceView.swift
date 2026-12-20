import PhotosUI
import SwiftUI
import UIKit

struct RootWorkspaceView: View {
    @State private var store = LibraryStore()
    @State private var commandBus = CanvasCommandBus()

    @State private var isSidebarPresented: Bool = false
    @State private var showingNewNotebookSheet = false
    @State private var newNotebookInitialFolderID: UUID?
    @State private var showingCamera = false
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPaperSettings = false

    private var topBarLeadingOffset: CGFloat {
        isSidebarPresented ? 308 : 14
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 1. Full-bleed canvas workspace underneath the floating Liquid Glass sidebar & top pills
            Color.black.ignoresSafeArea()

            if store.openTabIDs.isEmpty || store.activeNotebook == nil {
                emptyWorkspaceView
            } else {
                ForEach(store.openTabIDs, id: \.self) { tabID in
                    let isActive = (store.activeTabID == tabID)
                    NotebookCanvasRepresentable(
                        notebookID: tabID,
                        isActive: isActive,
                        store: store,
                        commandBus: commandBus,
                        revision: store.canvasRevision,
                        paletteRevision: commandBus.paletteStore.revision
                    )
                    .ignoresSafeArea()
                    .opacity(isActive ? 1 : 0)
                    .allowsHitTesting(isActive)
                    .zIndex(isActive ? 1 : 0)
                }
            }

            // 2. Top Chrome Tabs (Row 1) + Static Liquid Glass Controls & Apple-Style Tool Bar (Row 2)
            // Both rows shift cleanly to the right whenever the floating left sidebar opens!
            VStack(alignment: .leading, spacing: 12) {
                if !store.openTabIDs.isEmpty {
                    TabBarView(store: store)
                }

                floatingTopBar

                if let activeNotebook = store.activeNotebook {
                    HStack {
                        Spacer()
                        floatingStatusPills(for: activeNotebook)
                    }
                }
            }
            .padding(.leading, topBarLeadingOffset)
            .padding(.trailing, 14)
            .padding(.top, 8)
            .animation(.spring(response: 0.30, dampingFraction: 0.86), value: isSidebarPresented)
            .zIndex(15)

            // 3. Giant Floating Liquid Glass Sidebar Drop OVER the left side of the notebook
            if isSidebarPresented {
                SidebarView(
                    store: store,
                    onCloseSidebar: {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            isSidebarPresented = false
                        }
                        commandBus.restorePencilResponder()
                    },
                    onRequestNewNotebook: { folderID in
                        newNotebookInitialFolderID = folderID
                        showingNewNotebookSheet = true
                    },
                    onRequestExportPDF: { notebook in
                        exportPDF(for: notebook)
                    }
                )
                .padding(.leading, 12)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .transition(.move(edge: .leading).combined(with: .opacity))
                .zIndex(30)
            }

            // 4. Apple Pencil Pro 2-Level Curved Liquid Glass Squeeze Palette
            if store.activeNotebook != nil {
                SqueezePaletteOverlay(commandBus: commandBus)
                    .zIndex(40)
            }
        }
        .sheet(isPresented: $showingNewNotebookSheet, onDismiss: {
            commandBus.restorePencilResponder()
        }) {
            NewNotebookSheet(store: store, initialFolderID: newNotebookInitialFolderID)
        }
        .sheet(isPresented: $showingCamera, onDismiss: {
            commandBus.restorePencilResponder()
        }) {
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
        .onChange(of: showingPaperSettings) { _, open in
            if !open { commandBus.restorePencilResponder() }
        }
        .sheet(isPresented: $commandBus.showingPaletteEditor, onDismiss: {
            commandBus.paletteEditorInitialKind = nil
            commandBus.restorePencilResponder()
        }) {
            ToolPaletteEditorSheet(
                commandBus: commandBus,
                paletteStore: commandBus.paletteStore,
                isDarkPaper: store.activeNotebook?.paperConfig.isDarkBackground ?? true,
                initialEditingKind: commandBus.paletteEditorInitialKind,
                onSlotPropertiesChanged: { updatedSlot in
                    commandBus.syncActiveToolFromSlot(updatedSlot)
                }
            )
        }
        .sheet(item: $commandBus.cropRequest, onDismiss: {
            commandBus.restorePencilResponder()
        }) { request in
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

    // MARK: - Top Row 2: Left Document Actions Capsule + Center-Right Static Apple Liquid Glass Tool Bar

    private var floatingTopBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                // Leading capsule right under the open tabs: Sidebar toggle + Undo/Redo + Photos + Paper + Export
                if !isSidebarPresented || store.activeNotebook != nil {
                    HStack(spacing: 2) {
                    if !isSidebarPresented {
                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                isSidebarPresented = true
                            }
                        } label: {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.primary)
                                .frame(width: 40, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Mostrar carpetas")
                    }

                    if let activeNotebook = store.activeNotebook {
                        Button {
                            commandBus.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(commandBus.canUndo ? Color.primary : Color.secondary.opacity(0.4))
                                .frame(width: 38, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!commandBus.canUndo)

                        Button {
                            commandBus.redo()
                        } label: {
                            Image(systemName: "arrow.uturn.forward")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(commandBus.canRedo ? Color.primary : Color.secondary.opacity(0.4))
                                .frame(width: 38, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!commandBus.canRedo)

                        Rectangle()
                            .fill(Color.white.opacity(0.14))
                            .frame(width: 1, height: 20)
                            .padding(.horizontal, 3)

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
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 15, weight: .medium))
                                .frame(width: 38, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            commandBus.drawOverPhotosMode.toggle()
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Image(systemName: commandBus.drawOverPhotosMode ? "pencil.and.outline" : "hand.point.up.left.fill")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(commandBus.drawOverPhotosMode ? Color.primary : Color.orange)
                                .frame(width: 38, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(commandBus.drawOverPhotosMode
                              ? "Modo lápiz: dibuja encima de las fotos"
                              : "Modo seleccionar fotos: toca una foto para moverla, escalarla, recortarla o duplicarla")

                        Button {
                            showingPaperSettings.toggle()
                        } label: {
                            Image(systemName: "doc.plaintext")
                                .font(.system(size: 15, weight: .medium))
                                .frame(width: 38, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showingPaperSettings) {
                            PaperSettingsPopover(notebook: activeNotebook, store: store)
                        }

                        if activeNotebook.paperConfig.layoutMode == .paginated {
                            Button {
                                commandBus.addPage()
                            } label: {
                                Image(systemName: "doc.badge.plus")
                                    .font(.system(size: 15, weight: .medium))
                                    .frame(width: 38, height: 42)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Añadir página")
                        }

                        Button {
                            exportPDF(for: activeNotebook)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .medium))
                                .offset(y: -0.5)
                                .frame(width: 38, height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Exportar PDF")
                    }
                }
                .padding(.horizontal, 6)
                .frame(height: 46)
                .background(Color.black.opacity(0.001))
                .onTapGesture {}
                .liquidGlassCapsule()
                }

                // Immediately after the left document-actions capsule (keeps right side clear for right-handed writers!)
                if let activeNotebook = store.activeNotebook {
                    ViewThatFits(in: .horizontal) {
                        StaticAppleToolBar(
                            commandBus: commandBus,
                            isDarkPaper: activeNotebook.paperConfig.isDarkBackground
                        )

                        ScrollView(.horizontal, showsIndicators: false) {
                            StaticAppleToolBar(
                                commandBus: commandBus,
                                isDarkPaper: activeNotebook.paperConfig.isDarkBackground
                            )
                            .padding(.top, 12)
                        }
                        .padding(.top, -12)
                    }
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func floatingStatusPills(for notebook: Notebook) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if !commandBus.drawOverPhotosMode {
                    Button {
                        commandBus.drawOverPhotosMode = true
                        commandBus.restorePencilResponder()
                    } label: {
                        Label("Editando fotos · volver al lápiz", systemImage: "hand.point.up.left.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.orange)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .contentShape(Capsule())
                            .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                }

                if notebook.paperConfig.layoutMode == .paginated && commandBus.totalPages > 1 {
                    Text("\(commandBus.currentPageIndex) / \(commandBus.totalPages)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(Color.secondary)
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
                        .contentShape(Capsule())
                        .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("Encajar al 100% del ancho de pantalla")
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

            Text("Abre un cuaderno desde tus carpetas o crea uno nuevo.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                newNotebookInitialFolderID = nil
                showingNewNotebookSheet = true
            } label: {
                Label("Nuevo cuaderno", systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .liquidGlassCapsule(interactive: true, tint: Color.white.opacity(0.16))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }

    private func exportPDF(for notebook: Notebook) {
        if let url = PDFExporter.export(notebook: notebook, store: store) {
            IPadSharePresenter.present(url: url)
        }
    }
}
