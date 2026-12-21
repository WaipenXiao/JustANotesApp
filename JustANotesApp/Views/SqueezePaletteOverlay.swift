import SwiftUI
import UIKit

/// Clean, tangent stadium-capped curved band shape for the Apple Pencil Pro Squeeze palette.
private struct CurvedArcBandShape: Shape {
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var startDegrees: Double
    var endDegrees: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let midRadius = (innerRadius + outerRadius) * 0.5
        let capRadius = (outerRadius - innerRadius) * 0.5

        let startRad = startDegrees * .pi / 180.0
        let endRad = endDegrees * .pi / 180.0

        let endCapCenter = CGPoint(
            x: center.x + cos(endRad) * midRadius,
            y: center.y + sin(endRad) * midRadius
        )
        let startCapCenter = CGPoint(
            x: center.x + cos(startRad) * midRadius,
            y: center.y + sin(startRad) * midRadius
        )

        var path = Path()
        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .degrees(startDegrees),
            endAngle: .degrees(endDegrees),
            clockwise: false
        )
        path.addArc(
            center: endCapCenter,
            radius: capRadius,
            startAngle: .degrees(endDegrees),
            endAngle: .degrees(endDegrees + 180.0),
            clockwise: false
        )
        path.addArc(
            center: center,
            radius: innerRadius,
            startAngle: .degrees(endDegrees),
            endAngle: .degrees(startDegrees),
            clockwise: true
        )
        path.addArc(
            center: startCapCenter,
            radius: capRadius,
            startAngle: .degrees(startDegrees + 180.0),
            endAngle: .degrees(startDegrees),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

private enum SqueezeArcEntry: Identifiable {
    case undo
    case redo
    case tool(DockToolSlot)
    case more

    var id: String {
        switch self {
        case .undo: return "undo"
        case .redo: return "redo"
        case .tool(let slot): return "tool-\(slot.id.uuidString)"
        case .more: return "more"
        }
    }
}

/// 100% Pure Native iPadOS 26 Liquid Glass 2-Level Apple Pencil Pro Squeeze Palette:
/// - Zero fake painted blurs, zero fake gradient strokes — uses pure `.glassEffect(.regular, in: arcShape)`
/// - Opens ergonomically to the LEFT / UPPER-LEFT of the Pencil Pro tip (unobstructed for right-handed writers;
///   mirrors smoothly to the right if squeezed near the left edge)
/// - Generous per-item spacing so tools & Undo/Redo never overlap
/// - Level 2: Tapping any inking tool springs open an attached concentric Liquid Glass color bubble showing
///   every color assigned to that specific tool
struct SqueezePaletteOverlay: View {
    @Bindable var commandBus: CanvasCommandBus

    @State private var expandedToolSlot: DockToolSlot?
    @State private var expandedToolAngleDegrees: Double = -152

    private let level1Inner: CGFloat = 118
    private let level1Outer: CGFloat = 166
    private var level1Mid: CGFloat { (level1Inner + level1Outer) * 0.5 }

    private let level2Inner: CGFloat = 176
    private let level2Outer: CGFloat = 224
    private var level2Mid: CGFloat { (level2Inner + level2Outer) * 0.5 }

    private var arcEntries: [SqueezeArcEntry] {
        var list: [SqueezeArcEntry] = [.undo, .redo]
        for slot in commandBus.paletteStore.slots {
            list.append(.tool(slot))
        }
        list.append(.more)
        return list
    }

    var body: some View {
        GeometryReader { geo in
            if commandBus.isSqueezePaletteVisible {
                let layout = computeErgonomicLayout(raw: commandBus.squeezePaletteAnchor, in: geo.size)
                let entries = arcEntries
                // ~17.5° per item along r=142pt -> ~43pt arc-length spacing per item (zero overlap!)
                let span = min(132.0, max(78.0, Double(max(1, entries.count - 1)) * 17.5))
                let startDeg = layout.centerDegrees - span * 0.5
                let endDeg = layout.centerDegrees + span * 0.5

                ZStack {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture {
                            dismissPalette()
                        }

                    ZStack {
                        if let expanded = expandedToolSlot, !expanded.favoriteColors.isEmpty {
                            level2ColorSubArc(
                                for: expanded,
                                centeredAtAngle: expandedToolAngleDegrees,
                                layoutCenterDeg: layout.centerDegrees
                            )
                            .transition(.scale(scale: 0.86).combined(with: .opacity))
                        }

                        level1MainArc(
                            entries: entries,
                            startDeg: startDeg,
                            endDeg: endDeg,
                            centerDeg: layout.centerDegrees
                        )
                    }
                    .frame(width: 520, height: 520)
                    .position(layout.origin)
                    .transition(.scale(scale: 0.84).combined(with: .opacity))
                }
                .animation(.spring(response: 0.24, dampingFraction: 0.82), value: expandedToolSlot?.id)
            }
        }
        .ignoresSafeArea()
        .onChange(of: commandBus.isSqueezePaletteVisible) { _, visible in
            if !visible {
                expandedToolSlot = nil
            }
        }
    }

    // MARK: - Level 1 Main Curved Native Liquid Glass Arc

    private func level1MainArc(entries: [SqueezeArcEntry], startDeg: Double, endDeg: Double, centerDeg: Double) -> some View {
        let arcShape = CurvedArcBandShape(
            innerRadius: level1Inner,
            outerRadius: level1Outer,
            startDegrees: startDeg,
            endDegrees: endDeg
        )

        return ZStack {
            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                let fraction = entries.count > 1 ? Double(idx) / Double(entries.count - 1) : 0.5
                let angleDeg = startDeg + fraction * (endDeg - startDeg)
                let angleRad = angleDeg * .pi / 180.0
                let offsetX = cos(angleRad) * level1Mid
                let offsetY = sin(angleRad) * level1Mid

                level1ItemView(entry: entry, angleDeg: angleDeg, centerDeg: centerDeg)
                    .offset(x: offsetX, y: offsetY)
            }
        }
        .frame(width: 520, height: 520)
        .glassEffect(.regular, in: arcShape)
    }

    @ViewBuilder
    private func level1ItemView(entry: SqueezeArcEntry, angleDeg: Double, centerDeg: Double) -> some View {
        switch entry {
        case .undo:
            Button {
                commandBus.undo()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(commandBus.canUndo ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
            .disabled(!commandBus.canUndo)

        case .redo:
            Button {
                commandBus.redo()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(commandBus.canRedo ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
            .disabled(!commandBus.canRedo)

        case .tool(let slot):
            let isExpanded = (expandedToolSlot?.id == slot.id)
            let isActive = slot.kind == .ruler ? commandBus.isRulerActive : (commandBus.activeToolKind == slot.kind)
            let gentleTilt = max(-14.0, min(14.0, (angleDeg - centerDeg) * 0.22))

            Button {
                handleLevel1ToolTap(slot, angleDeg: angleDeg)
            } label: {
                ZStack {
                    if isExpanded || isActive {
                        Circle()
                            .fill(Color.white.opacity(isExpanded ? 0.18 : 0.10))
                            .frame(width: 36, height: 36)
                    }

                    AppleToolGraphic(
                        kind: slot.kind,
                        colorHex: slot.colorHex,
                        eraserIsVector: slot.kind == .eraser ? commandBus.eraserIsVector : true,
                        compact: true
                    )
                    .scaleEffect(isExpanded ? 0.88 : (isActive ? 0.82 : 0.74))
                    .rotationEffect(.degrees(gentleTilt))
                }
                .frame(width: 40, height: 40)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)

        case .more:
            Button {
                dismissPalette()
                commandBus.openPaletteEditor(for: nil)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
        }
    }

    // MARK: - Level 2 Attached Concentric Native Liquid Glass Color Bubble

    private func level2ColorSubArc(for slot: DockToolSlot, centeredAtAngle centerDeg: Double, layoutCenterDeg: Double) -> some View {
        let colors = slot.favoriteColors
        let span = min(96.0, max(24.0, Double(max(1, colors.count - 1)) * 13.5 + 8.0))
        let minBound = layoutCenterDeg - 64.0 + span * 0.5
        let maxBound = layoutCenterDeg + 64.0 - span * 0.5
        let clampedCenter = max(minBound, min(maxBound, centerDeg))
        let startDeg = clampedCenter - span * 0.5
        let endDeg = clampedCenter + span * 0.5

        let subShape = CurvedArcBandShape(
            innerRadius: level2Inner,
            outerRadius: level2Outer,
            startDegrees: startDeg,
            endDegrees: endDeg
        )

        return ZStack {
            ForEach(Array(colors.enumerated()), id: \.offset) { idx, hex in
                let fraction = colors.count > 1 ? Double(idx) / Double(colors.count - 1) : 0.5
                let angleDeg = startDeg + fraction * (endDeg - startDeg)
                let angleRad = angleDeg * .pi / 180.0
                let offsetX = cos(angleRad) * level2Mid
                let offsetY = sin(angleRad) * level2Mid
                let isSelectedColor = (commandBus.activeToolKind == slot.kind) &&
                    (commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame)
                let gentleTilt = max(-14.0, min(14.0, (angleDeg - clampedCenter) * 0.22))

                Button {
                    commandBus.selectTool(kind: slot.kind, colorHex: hex)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.78)
                    dismissPalette()
                } label: {
                    ZStack {
                        if isSelectedColor {
                            Circle()
                                .fill(Color.white.opacity(0.16))
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1.5)
                                )
                                .frame(width: 36, height: 36)
                        }

                        AppleToolGraphic(
                            kind: slot.kind,
                            colorHex: hex,
                            compact: true
                        )
                        .scaleEffect(isSelectedColor ? 0.86 : 0.78)
                        .rotationEffect(.degrees(gentleTilt))
                    }
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, Circle())
                .hoverEffect(.highlight)
                .offset(x: offsetX, y: offsetY)
            }
        }
        .frame(width: 520, height: 520)
        .glassEffect(.regular, in: subShape)
    }

    // MARK: - Ergonomic Right-Handed Placement (Left / Upper-Left of Pencil Tip)

    private struct ErgonomicLayout {
        let origin: CGPoint
        let centerDegrees: Double
    }

    private func computeErgonomicLayout(raw: CGPoint, in size: CGSize) -> ErgonomicLayout {
        // Keep the sleek large-radius crescent curve, but shift the arc center opposite to `centerDeg`
        // so the inner edge sits ~24pt (~4mm) from the Pencil tip and tool centers sit ~48pt (~8mm) away —
        // practically right under/beside the pointer with ZERO hand movement!
        let openLeft = raw.x >= 165
        let centerDeg: Double = openLeft ? -152.0 : -28.0
        let centerRad = centerDeg * .pi / 180.0
        let bringCloserShift: CGFloat = 94.0

        let rawOrigin = CGPoint(
            x: raw.x - cos(centerRad) * bringCloserShift,
            y: raw.y - sin(centerRad) * bringCloserShift
        )

        let minX: CGFloat = openLeft ? 236 : 24
        let maxX: CGFloat = openLeft ? (size.width + 12) : (size.width - 236)
        let minY: CGFloat = 234
        let maxY: CGFloat = size.height - 92

        let clamped = CGPoint(
            x: max(min(minX, maxX), min(max(minX, maxX), rawOrigin.x)),
            y: max(minY, min(max(minY, maxY), rawOrigin.y))
        )
        return ErgonomicLayout(origin: clamped, centerDegrees: centerDeg)
    }

    // MARK: - Actions

    private func handleLevel1ToolTap(_ slot: DockToolSlot, angleDeg: Double) {
        if slot.kind == .ruler {
            commandBus.toggleRuler()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissPalette()
            return
        }

        if slot.kind.isInking {
            commandBus.selectTool(kind: slot.kind)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if expandedToolSlot?.id == slot.id {
                dismissPalette()
            } else {
                expandedToolSlot = slot
                expandedToolAngleDegrees = angleDeg
            }
        } else {
            commandBus.selectTool(kind: slot.kind)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissPalette()
        }
    }

    private func dismissPalette() {
        expandedToolSlot = nil
        commandBus.dismissSqueezePalette()
    }
}
