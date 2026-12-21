import SwiftUI

/// Slim monochrome Liquid Glass Chrome-style tab strip for instant switching between open notebooks.
/// Notebooks are created strictly from the folder sidebar (no '+' button here).
struct TabBarView: View {
    let store: LibraryStore

    var body: some View {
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
        .frame(height: 34)
    }
}

private struct TabChip: View {
    let notebook: Notebook
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(notebook.paperConfig.backgroundColor)
                .overlay(
                    Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.9)
                )
                .frame(width: 8.5, height: 8.5)

            Text(notebook.title)
                .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.white : Color.secondary)
                .lineLimit(1)
                .frame(maxWidth: 165, alignment: .leading)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
        }
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .padding(.vertical, 4.5)
        .contentShape(Capsule())
        .contentShape(.hoverEffect, Capsule())
        .hoverEffect(.highlight)
        .onTapGesture(perform: onSelect)
        .liquidGlassCapsule(
            interactive: true,
            tint: isActive ? Color.white.opacity(0.18) : nil
        )
    }
}
