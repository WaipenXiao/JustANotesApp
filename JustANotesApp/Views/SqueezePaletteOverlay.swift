import SwiftUI
import UIKit

/// Sleek, optically tangent stadium-capped curved Liquid Glass ribbon matching Apple Pencil Pro's ergonomics.
/// Uses a generous radius of curvature and clean angular span so the crescent never looks pinched or bulbous.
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

/// Native iPadOS 26 Liquid Glass 2-Level Apple Pencil Pro Squeeze Palette:
/// - Opens ergonomically to the LEFT / UPPER-LEFT of the Pencil Pro tip (unobstructed for right-handed writers;
///   automatically mirrors cleanly to the right if squeezed near the left edge of the screen).
/// - Uses a graceful, natural Apple crescent curvature (large radius, slim 50pt crystal ribbon, gentle icon fan).
/// - Real chromatic Liquid Glass refraction: tool colors softly reflect into the crystal body and beveled rim.
/// - Level 2: Tapping any inking tool springs open an attached concentric Liquid Glass speech-bubble right outside
///   that tool showing every color assigned to that specific tool.
struct SqueezePaletteOverlay: View {
    @Bindable var commandBus: CanvasCommandBus

    @State private var expandedToolSlot: DockToolSlot?
    @State private var expandedToolAngleDegrees: Double = -150

    // Sleek, organic Apple crescent geometry (generous radius -> natural graceful curve, zero horseshoe pinching!)
    private let level1Inner: CGFloat = 112
    private let level1Outer: CGFloat = 162
    private var level1Mid: CGFloat { (level1Inner + level1Outer) * 0.5 }

    private let level2Inner: CGFloat = 172
    private let level2Outer: CGFloat = 222
    private var level2Mid: CGFloat { (level2Inner + level2Outer) * 0.5 }

    private var arcEntries: [SqueezeArcEntry] {
        var list: [SqueezeArcEntry] = [.undo, .redo]
        for slot in commandBus.paletteStore.slots {
            list.append(.tool(slot))
        }
        list.append(.more)
        return list
    }

    private var activeTintColor: Color {
        if let expanded = expandedToolSlot, expanded.kind.isInking {
            return Color(hex: expanded.colorHex)
        }
        if commandBus.currentToolIsInking {
            return Color(hex: commandBus.currentToolColorHex)
        }
        return Color.white
    }

    var body: some View {
        GeometryReader { geo in
            if commandBus.isSqueezePaletteVisible {
                let layout = computeErgonomicLayout(raw: commandBus.squeezePaletteAnchor, in: geo.size)
                let entries = arcEntries
                let span = min(104.0, max(66.0, Double(max(1, entries.count - 1)) * 13.5))
                let startDeg = layout.centerDegrees - span * 0.5
                let endDeg = layout.centerDegrees + span * 0.5

                ZStack {
                    // Transparent dismiss backdrop so tapping anywhere outside closes immediately
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture {
                            dismissPalette()
                        }

                    ZStack {
                        // LEVEL 2: Attached concentric Liquid Glass color speech-bubble for the tapped tool
                        if let expanded = expandedToolSlot, !expanded.favoriteColors.isEmpty {
                            level2ColorSubArc(
                                for: expanded,
                                centeredAtAngle: expandedToolAngleDegrees,
                                layoutCenterDeg: layout.centerDegrees
                            )
                            .transition(.scale(scale: 0.86).combined(with: .opacity))
                        }

                        // LEVEL 1: Graceful curved Apple Liquid Glass ribbon to the left/upper-left of the Pencil tip
                        level1MainArc(
                            entries: entries,
                            startDeg: startDeg,
                            endDeg: endDeg,
                            centerDeg: layout.centerDegrees
                        )
                    }
                    .frame(width: 500, height: 500)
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

    // MARK: - Level 1 Main Curved Liquid Glass Crescent

    private func level1MainArc(entries: [SqueezeArcEntry], startDeg: Double, endDeg: Double, centerDeg: Double) -> some View {
        let arcShape = CurvedArcBandShape(
            innerRadius: level1Inner,
            outerRadius: level1Outer,
            startDegrees: startDeg,
            endDegrees: endDeg
        )

        let toolRimColors: [Color] = {
            let inkColors = commandBus.paletteStore.slots
                .filter { $0.kind.isInking }
                .map { Color(hex: $0.colorHex).opacity(0.55) }
            if inkColors.isEmpty {
                return [Color.white.opacity(0.32), Color.white.opacity(0.14), Color.white.opacity(0.28)]
            }
            return [Color.white.opacity(0.24)] + inkColors + [Color.white.opacity(0.24)]
        }()

        return ZStack {
            // Soft internal chromatic refraction pools from each colored tool clipped cleanly to the glass band
            ZStack {
                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                    if case .tool(let slot) = entry, slot.kind.isInking {
                        let fraction = entries.count > 1 ? Double(idx) / Double(entries.count - 1) : 0.5
                        let angleRad = (startDeg + fraction * (endDeg - startDeg)) * .pi / 180.0
                        Circle()
                            .fill(Color(hex: slot.colorHex).opacity(0.30))
                            .frame(width: 48, height: 48)
                            .blur(radius: 16)
                            .offset(x: cos(angleRad) * level1Mid, y: sin(angleRad) * level1Mid)
                    }
                }
            }
            .frame(width: 500, height: 500)
            .clipShape(arcShape)

            // Genuine iPadOS 26 tinted Liquid Glass curved ribbon
            arcShape
                .fill(Color.clear)
                .glassEffect(.regular.tint(activeTintColor.opacity(0.12)), in: arcShape)
                .overlay(
                    arcShape
                        .stroke(
                            AngularGradient(
                                colors: toolRimColors,
                                center: .center,
                                startAngle: .degrees(startDeg - 10),
                                endAngle: .degrees(endDeg + 10)
                            ),
                            lineWidth: 1.2
                        )
                        .blendMode(.plusLighter)
                )
                .overlay(
                    arcShape
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.7)
                )
                .shadow(color: .black.opacity(0.45), radius: 22, y: 10)

            // Radial items along the graceful curve (subtle ergonomic fan, never sideways/chaotic!)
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
            // Keep tools naturally upright with a subtle graceful fan (±14° max)
            let gentleTilt = max(-16.0, min(16.0, (angleDeg - centerDeg) * 0.28))

            Button {
                handleLevel1ToolTap(slot, angleDeg: angleDeg)
            } label: {
                ZStack {
                    if isExpanded || isActive {
                        Circle()
                            .fill(slot.kind.isInking
                                  ? Color(hex: slot.colorHex).opacity(isExpanded ? 0.34 : 0.18)
                                  : Color.white.opacity(0.18))
                            .frame(width: 38, height: 38)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        slot.kind.isInking
                                            ? Color(hex: slot.colorHex).opacity(isExpanded ? 0.85 : 0.45)
                                            : Color.white.opacity(0.45),
                                        lineWidth: isExpanded ? 1.6 : 1.0
                                    )
                            )
                    }

                    AppleToolGraphic(
                        kind: slot.kind,
                        colorHex: slot.colorHex,
                        eraserIsVector: slot.kind == .eraser ? commandBus.eraserIsVector : true,
                        compact: true
                    )
                    .rotationEffect(.degrees(gentleTilt))
                    .scaleEffect(isExpanded ? 1.10 : (isActive ? 1.02 : 0.90))
                    .shadow(
                        color: slot.kind.isInking ? Color(hex: slot.colorHex).opacity(0.45) : .black.opacity(0.3),
                        radius: isExpanded ? 6 : 3
                    )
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
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Level 2 Attached Concentric Liquid Glass Color Speech-Bubble

    private func level2ColorSubArc(for slot: DockToolSlot, centeredAtAngle centerDeg: Double, layoutCenterDeg: Double) -> some View {
        let colors = slot.favoriteColors
        let span = min(76.0, max(24.0, Double(max(1, colors.count - 1)) * 13.0 + 10.0))
        let minBound = layoutCenterDeg - 58.0 + span * 0.5
        let maxBound = layoutCenterDeg + 58.0 - span * 0.5
        let clampedCenter = max(minBound, min(maxBound, centerDeg))
        let startDeg = clampedCenter - span * 0.5
        let endDeg = clampedCenter + span * 0.5

        let subShape = CurvedArcBandShape(
            innerRadius: level2Inner,
            outerRadius: level2Outer,
            startDegrees: startDeg,
            endDegrees: endDeg
        )

        let subRimColors: [Color] = colors.map { Color(hex: $0).opacity(0.70) }

        return ZStack {
            // Luminous speech-bubble connector bead bridging the tapped tool to its color bubble
            let bridgeRad = centerDeg * .pi / 180.0
            let bridgeR = (level1Outer + level2Inner) * 0.5
            Circle()
                .fill(Color(hex: slot.colorHex).opacity(0.85))
                .frame(width: 6, height: 6)
                .shadow(color: Color(hex: slot.colorHex).opacity(0.8), radius: 4)
                .offset(x: cos(bridgeRad) * bridgeR, y: sin(bridgeRad) * bridgeR)

            // Per-color optical caustics bleeding softly into the Level-2 Liquid Glass bubble
            ZStack {
                ForEach(Array(colors.enumerated()), id: \.offset) { idx, hex in
                    let fraction = colors.count > 1 ? Double(idx) / Double(colors.count - 1) : 0.5
                    let angleRad = (startDeg + fraction * (endDeg - startDeg)) * .pi / 180.0
                    Circle()
                        .fill(Color(hex: hex).opacity(0.36))
                        .frame(width: 48, height: 48)
                        .blur(radius: 14)
                        .offset(x: cos(angleRad) * level2Mid, y: sin(angleRad) * level2Mid)
                }
            }
            .frame(width: 500, height: 500)
            .clipShape(subShape)

            // Attached Liquid Glass curved color bubble
            subShape
                .fill(Color.clear)
                .glassEffect(.regular.tint(Color(hex: slot.colorHex).opacity(0.14)), in: subShape)
                .overlay(
                    subShape
                        .stroke(
                            AngularGradient(
                                colors: subRimColors.count > 1 ? subRimColors : [Color(hex: slot.colorHex).opacity(0.7), Color.white.opacity(0.3)],
                                center: .center,
                                startAngle: .degrees(startDeg - 8),
                                endAngle: .degrees(endDeg + 8)
                            ),
                            lineWidth: 1.3
                        )
                        .blendMode(.plusLighter)
                )
                .overlay(
                    subShape
                        .stroke(Color.white.opacity(0.24), lineWidth: 0.7)
                )
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)

            // Colored pens for this specific tool
            ForEach(Array(colors.enumerated()), id: \.offset) { idx, hex in
                let fraction = colors.count > 1 ? Double(idx) / Double(colors.count - 1) : 0.5
                let angleDeg = startDeg + fraction * (endDeg - startDeg)
                let angleRad = angleDeg * .pi / 180.0
                let offsetX = cos(angleRad) * level2Mid
                let offsetY = sin(angleRad) * level2Mid
                let isSelectedColor = (commandBus.activeToolKind == slot.kind) &&
                    (commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame)
                let gentleTilt = max(-14.0, min(14.0, (angleDeg - clampedCenter) * 0.26))

                Button {
                    commandBus.selectTool(kind: slot.kind, colorHex: hex)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.78)
                    dismissPalette()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(hex: hex).opacity(isSelectedColor ? 0.32 : 0.14))
                            .frame(width: 38, height: 38)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        isSelectedColor ? Color.white.opacity(0.92) : Color(hex: hex).opacity(0.45),
                                        lineWidth: isSelectedColor ? 2.0 : 1.0
                                    )
                            )

                        AppleToolGraphic(
                            kind: slot.kind,
                            colorHex: hex,
                            compact: true
                        )
                        .rotationEffect(.degrees(gentleTilt))
                        .scaleEffect(isSelectedColor ? 1.06 : 0.94)
                        .shadow(color: Color(hex: hex).opacity(0.55), radius: 5)
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .offset(x: offsetX, y: offsetY)
            }
        }
    }

    // MARK: - Ergonomic Right-Handed Placement (Left / Upper-Left of Pencil Tip)

    private struct ErgonomicLayout {
        let origin: CGPoint
        let centerDegrees: Double
    }

    private func computeErgonomicLayout(raw: CGPoint, in size: CGSize) -> ErgonomicLayout {
        // Default for right-handed writers: arc curves gracefully to the LEFT / UPPER-LEFT of the Pencil tip (-152°)
        // so the right hand & Pencil barrel never cover the palette!
        let openLeft = raw.x >= 235
        let centerDeg: Double = openLeft ? -152.0 : -28.0

        // Slight inward offset so the inner edge of the crescent hugs ~92pt away from the Pencil tip
        let rawOrigin = CGPoint(
            x: raw.x + (openLeft ? 24 : -24),
            y: raw.y + 18
        )

        // Ensure BOTH Level-1 and Level-2 (radius 222pt) stay 100% onscreen without clipping!
        let minX: CGFloat = openLeft ? 242 : 44
        let maxX: CGFloat = openLeft ? (size.width - 44) : (size.width - 242)
        let minY: CGFloat = 232
        let maxY: CGFloat = size.height - 96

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
