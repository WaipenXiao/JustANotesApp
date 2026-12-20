import CoreGraphics
import Foundation
import PencilKit
import UIKit

enum PDFExporter {
    static func export(notebook: Notebook, store: LibraryStore) -> URL? {
        let paperWidth = notebook.paperConfig.paperSize.pointSize.width
        let safeTitle = notebook.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = (safeTitle.isEmpty ? "Cuaderno" : safeTitle) + ".pdf"
        let destination = store.exportsURL.appendingPathComponent(fileName)

        try? FileManager.default.createDirectory(at: store.exportsURL, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: notebook.title,
            kCGPDFContextCreator as String: "JustANotesApp"
        ]

        let defaultPageRect = CGRect(origin: .zero, size: notebook.paperConfig.paperSize.pointSize)
        let renderer = UIGraphicsPDFRenderer(bounds: defaultPageRect, format: format)

        do {
            try renderer.writePDF(to: destination) { ctx in
                for page in notebook.pages {
                    let drawing = store.loadDrawing(notebookID: notebook.id, pageID: page.id)

                    let pageHeight: CGFloat
                    if notebook.paperConfig.layoutMode == .infiniteVertical {
                        let drawingMaxY = drawing.bounds.isEmpty ? 0 : drawing.bounds.maxY
                        let imagesMaxY = page.images.map { $0.frame.maxY }.max() ?? 0
                        let contentBottom = max(drawingMaxY, imagesMaxY) + 80
                        pageHeight = max(notebook.paperConfig.paperSize.pointSize.height, contentBottom)
                    } else {
                        pageHeight = notebook.paperConfig.paperSize.pointSize.height
                    }

                    let pageRect = CGRect(x: 0, y: 0, width: paperWidth, height: pageHeight)
                    ctx.beginPage(withBounds: pageRect, pageInfo: [:])

                    let cg = ctx.cgContext

                    // 1. Background
                    cg.setFillColor(notebook.paperConfig.backgroundUIColor.cgColor)
                    cg.fill(pageRect)

                    // 2. Ruled lines
                    if notebook.paperConfig.ruledLines.enabled {
                        drawRuledLines(in: cg, rect: pageRect, config: notebook.paperConfig.ruledLines)
                    }

                    // 3. Images (sorted by zIndex)
                    for item in page.images.sorted(by: { $0.zIndex < $1.zIndex }) {
                        guard let sourceImage = store.loadImageAsset(filename: item.filename, notebookID: notebook.id) else {
                            continue
                        }
                        let cropped = croppedImage(sourceImage, normalizedRect: item.normalizedCropRect)
                        cropped.draw(in: item.frame)
                    }

                    // 4. PencilKit Ink (rendered in .light trait collection so OLED white/neon colors never invert)
                    if !drawing.strokes.isEmpty {
                        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
                        var renderedInk: UIImage?
                        lightTraits.performAsCurrent {
                            renderedInk = drawing.image(from: pageRect, scale: 2.0)
                        }
                        renderedInk?.draw(in: pageRect)
                    }
                }
            }
            return destination
        } catch {
            return nil
        }
    }

    static func drawRuledLines(in cg: CGContext, rect: CGRect, config: RuledLinesConfig) {
        let spacing = max(12, config.spacing)
        let lineColor = UIColor(hex: config.colorHex, alpha: CGFloat(config.opacity))
        cg.saveGState()
        cg.setStrokeColor(lineColor.cgColor)
        cg.setLineWidth(0.75)

        let topMargin: CGFloat = max(spacing, 32)
        var y = topMargin
        while y < rect.height - 12 {
            cg.move(to: CGPoint(x: 20, y: y))
            cg.addLine(to: CGPoint(x: rect.width - 20, y: y))
            y += spacing
        }
        cg.strokePath()
        cg.restoreGState()
    }

    static func croppedImage(_ image: UIImage, normalizedRect: CGRect) -> UIImage {
        let normalized = normalizedRect.standardized
        if normalized.origin.x <= 0.001 && normalized.origin.y <= 0.001 &&
            normalized.width >= 0.999 && normalized.height >= 0.999 {
            return image
        }
        // Normalize orientation first so cgImage coordinates match UIImage display coordinates
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let rendered = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(at: .zero)
        }
        guard let cgImage = rendered.cgImage else { return image }
        let pixelRect = CGRect(
            x: normalized.origin.x * CGFloat(cgImage.width),
            y: normalized.origin.y * CGFloat(cgImage.height),
            width: normalized.width * CGFloat(cgImage.width),
            height: normalized.height * CGFloat(cgImage.height)
        ).integral
        guard let croppedCG = cgImage.cropping(to: pixelRect) else { return image }
        return UIImage(cgImage: croppedCG, scale: image.scale, orientation: .up)
    }
}
