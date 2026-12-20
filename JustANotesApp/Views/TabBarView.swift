import SwiftUI

/// Slim Chrome-style top tab strip for instant switching between open notebooks.
struct TabBarView: View {
    let store: LibraryStore
    let onNewNotebook: () -> Void
    let onToggleSidebar: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onToggleSidebar) {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(.plain)
            .liquidGlassCapsule(interactive: true)

            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(store.openTabIDs, id: \.self) { tabID in
                            if let notebook = store.notebook(by: tabID) {
                                TabChip(
                                    notebook: notebook,
                                    isActive: store.activeTabID == tabID,
                                    onSelect: { store.activeTabID = tabID },
                                    onClose: { store.closeTab(tabID) }
                                )
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Button(action: onNewNotebook) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .liquidGlassCapsule(interactive: true)
            .help("Nuevo cuaderno")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(height: 40)
    }
}

private struct TabChip: View {
    let notebook: Notebook
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(notebook.paperConfig.backgroundColor)
                .overlay(
                    Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                )
                .frame(width: 10, height: 10)

            Text(notebook.title)
                .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: 170, alignment: .leading)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .contentShape(Capsule())
        .onTapGesture(perform: onSelect)
        .liquidGlassCapsule(
            interactive: true,
            tint: isActive ? Color.accentColor.opacity(0.28) : nil
        )
    }
}
