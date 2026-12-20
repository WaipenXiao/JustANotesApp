import SwiftUI
import UIKit

/// Curved stadium-capped Liquid Glass arc shape matching Apple Pencil Pro's native Squeeze palette geometry.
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
        // Outer arc sweeping from startDegrees -> endDegrees
        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .degrees(startDegrees),
            endAngle: .degrees(endDegrees),
            clockwise: false
        )
        // Rounded right end-cap
        path.addArc(
            center: endCapCenter,
            radius: capRadius,
            startAngle: .degrees(endDegrees),
            endAngle: .degrees(endDegrees + 180.0),
            clockwise: false
        )
        // Inner arc sweeping back endDegrees -> startDegrees
        path.addArc(
            center: center,
            radius: innerRadius,
            startAngle: .degrees(endDegrees),
            endAngle: .degrees(startDegrees),
            clockwise: true
        )
        // Rounded left end-cap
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

/// Native iPadOS 26 Liquid Glass 2-Level Apple Pencil Pro Squeeze Palette:
/// - Level 1: Curved Apple-style Liquid Glass arc anchored right at the Pencil Pro tip showing Undo/Redo + your tools + settings
/// - Level 2: Tapping any inking tool springs open an attached curved Liquid Glass color bubble right outside that tool
///   displaying EVERY color assigned to that specific tool as Apple-style colored pens (1 tap selects color & dismisses!)
struct SqueezePaletteOverlay: View {
    @Bindable var commandBus: CanvasCommandBus

    @State private var expandedToolSlot: DockToolSlot?
    @State private var expandedToolAngleDegrees: Double = -90

    private let level1Inner: CGFloat = 76
    private let level1Outer: CGFloat = 132
    private var level1Mid: CGFloat { (level1Inner + level1Outer) * 0.5 }

    private let level2Inner: CGFloat = 144
    private let level2Outer: CGFloat = 200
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
                let anchor = clampedAnchor(raw: commandBus.squeezePaletteAnchor, in: geo.size)
                let entries = arcEntries
                let span = min(152.0, max(106.0, Double(entries.count) * 16.5))
                let startDeg = -90.0 - span * 0.5
                let endDeg = -90.0 + span * 0.5

                ZStack {
                    // Transparent dismiss backdrop so tapping anywhere outside immediately closes the Squeeze arc
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture {
                            dismissPalette()
                        }

                    // Canvas-sized coordinate anchor centered on the Apple Pencil Pro hover tip
                    ZStack {
                        // LEVEL 2: Attached curved Liquid Glass "speech bubble" showing all assigned colors for the tapped tool
                        if let expanded = expandedToolSlot, !expanded.favoriteColors.isEmpty {
                            level2ColorSubArc(for: expanded, centeredAtAngle: expandedToolAngleDegrees)
                                .transition(.scale(scale: 0.84).combined(with: .opacity))
                        }

                        // LEVEL 1: Main curved Apple Liquid Glass arc
                        level1MainArc(entries: entries, startDeg: startDeg, endDeg: endDeg)
                    }
                    .frame(width: 440, height: 440)
                    .position(anchor)
                    .transition(.scale(scale: 0.78).combined(with: .opacity))
                }
                .animation(.spring(response: 0.24, dampingFraction: 0.80), value: expandedToolSlot?.id)
            }
        }
        .ignoresSafeArea()
        .onChange(of: commandBus.isSqueezePaletteVisible) { _, visible in
            if !visible {
                expandedToolSlot = nil
            }
        }
    }

    // MARK: - Level 1 Main Curved Arc

    private func level1MainArc(entries: [SqueezeArcEntry], startDeg: Double, endDeg: Double) -> some View {
        let arcShape = CurvedArcBandShape(
            innerRadius: level1Inner,
            outerRadius: level1Outer,
            startDegrees: startDeg,
            endDegrees: endDeg
        )

        return ZStack {
            // Genuine iPadOS 26 Liquid Glass curved band
            arcShape
                .fill(Color.clear)
                .glassEffect(.regular, in: arcShape)
                .overlay(
                    arcShape
                        .stroke(Color.white.opacity(0.20), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.45), radius: 22, y: 10)

            // Radial items along the curve
            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                let fraction = entries.count > 1 ? Double(idx) / Double(entries.count - 1) : 0.5
                let angleDeg = startDeg + fraction * (endDeg - startDeg)
                let angleRad = angleDeg * .pi / 180.0
                let offsetX = cos(angleRad) * level1Mid
                let offsetY = sin(angleRad) * level1Mid

                level1ItemView(entry: entry, angleDeg: angleDeg)
                    .offset(x: offsetX, y: offsetY)
            }
        }
    }

    @ViewBuilder
    private func level1ItemView(entry: SqueezeArcEntry, angleDeg: Double) -> some View {
        switch entry {
        case .undo:
            Button {
                commandBus.undo()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(commandBus.canUndo ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!commandBus.canUndo)

        case .redo:
            Button {
                commandBus.redo()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(commandBus.canRedo ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!commandBus.canRedo)

        case .tool(let slot):
            let isExpanded = (expandedToolSlot?.id == slot.id)
            let isActive = slot.kind == .ruler ? commandBus.isRulerActive : (commandBus.activeToolKind == slot.kind)

            Button {
                handleLevel1ToolTap(slot, angleDeg: angleDeg)
            } label: {
                ZStack {
                    if isExpanded || isActive {
                        Circle()
                            .fill(slot.kind.isInking
                                  ? Color(hex: slot.colorHex).opacity(isExpanded ? 0.28 : 0.16)
                                  : Color.white.opacity(0.16))
                            .frame(width: 40, height: 40)
                    }

                    AppleToolGraphic(
                        kind: slot.kind,
                        colorHex: slot.colorHex,
                        eraserIsVector: slot.kind == .eraser ? commandBus.eraserIsVector : true,
                        compact: true
                    )
                    .rotationEffect(.degrees(angleDeg + 90.0))
                    .scaleEffect(isExpanded ? 1.14 : (isActive ? 1.06 : 0.94))
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)

        case .more:
            Button {
                dismissPalette()
                commandBus.openPaletteEditor(for: nil)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Level 2 Attached Color Speech-Bubble Sub-Arc

    private func level2ColorSubArc(for slot: DockToolSlot, centeredAtAngle centerDeg: Double) -> some View {
        let colors = slot.favoriteColors
        let span = min(98.0, max(34.0, Double(max(1, colors.count - 1)) * 17.5 + 14.0))
        // Keep the attached bubble comfortably inside [-162°, -18°] so it always arches cleanly above the Pencil tip
        let clampedCenter = max(-162.0 + span * 0.5, min(-18.0 - span * 0.5, centerDeg))
        let startDeg = clampedCenter - span * 0.5
        let endDeg = clampedCenter + span * 0.5

        let subShape = CurvedArcBandShape(
            innerRadius: level2Inner,
            outerRadius: level2Outer,
            startDegrees: startDeg,
            endDegrees: endDeg
        )

        return ZStack {
            // Subtle speech-bubble connector dot between tapped tool and its attached color bubble
            let bridgeRad = centerDeg * .pi / 180.0
            let bridgeR = (level1Outer + level2Inner) * 0.5
            Circle()
                .fill(Color.white.opacity(0.26))
                .frame(width: 7, height: 7)
                .offset(x: cos(bridgeRad) * bridgeR, y: sin(bridgeRad) * bridgeR)

            // Attached Liquid Glass curved color bubble
            subShape
                .fill(Color.clear)
                .glassEffect(.regular, in: subShape)
                .overlay(
                    subShape
                        .stroke(Color.white.opacity(0.24), lineWidth: 1.0)
                )
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)

            ForEach(Array(colors.enumerated()), id: \.offset) { idx, hex in
                let fraction = colors.count > 1 ? Double(idx) / Double(colors.count - 1) : 0.5
                let angleDeg = startDeg + fraction * (endDeg - startDeg)
                let angleRad = angleDeg * .pi / 180.0
                let offsetX = cos(angleRad) * level2Mid
                let offsetY = sin(angleRad) * level2Mid
                let isSelectedColor = (commandBus.activeToolKind == slot.kind) &&
                    (commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame)

                Button {
                    commandBus.selectTool(kind: slot.kind, colorHex: hex)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.75)
                    dismissPalette()
                } label: {
                    ZStack {
                        if isSelectedColor {
                            Circle()
                                .strokeBorder(Color.white.opacity(0.85), lineWidth: 2.0)
                                .background(Circle().fill(Color(hex: hex).opacity(0.22)))
                                .frame(width: 40, height: 40)
                        }

                        AppleToolGraphic(
                            kind: slot.kind,
                            colorHex: hex,
                            compact: true
                        )
                        .rotationEffect(.degrees(angleDeg + 90.0))
                        .scaleEffect(isSelectedColor ? 1.12 : 0.98)
                    }
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .offset(x: offsetX, y: offsetY)
            }
        }
    }

    // MARK: - Actions & Clamping

    private func handleLevel1ToolTap(_ slot: DockToolSlot, angleDeg: Double) {
        if slot.kind == .ruler {
            commandBus.toggleRuler()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissPalette()
            return
        }

        if slot.kind.isInking {
            // Select the tool immediately AND pop open its attached Level-2 color speech-bubble!
            commandBus.selectTool(kind: slot.kind)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if expandedToolSlot?.id == slot.id {
                // Tapping the same tool a second time confirms its current color and closes cleanly
                dismissPalette()
            } else {
                expandedToolSlot = slot
                expandedToolAngleDegrees = angleDeg
            }
        } else {
            // Eraser or Lasso: switch immediately and dismiss cleanly
            commandBus.selectTool(kind: slot.kind)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissPalette()
        }
    }

    private func dismissPalette() {
        expandedToolSlot = nil
        commandBus.dismissSqueezePalette()
    }

    private func clampedAnchor(raw: CGPoint, in size: CGSize) -> CGPoint {
        let minX: CGFloat = min(215, size.width * 0.5)
        let maxX: CGFloat = max(minX, size.width - 215)
        let minY: CGFloat = min(225, size.height * 0.5)
        let maxY: CGFloat = max(minY, size.height - 54)
        return CGPoint(
            x: max(minX, min(maxX, raw.x)),
            y: max(minY, min(maxY, raw.y))
        )
    }
}
