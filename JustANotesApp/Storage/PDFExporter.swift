import CoreGraphics
import Foundation
import PencilKit
import UIKit

enum PDFExporter {
    private static let pageGap: CGFloat = 24

    static func export(notebook: Notebook, store: LibraryStore) -> URL? {
        let paperSize = notebook.paperConfig.paperSize.pointSize
        let paperWidth = paperSize.width
        let standardPageHeight = paperSize.height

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

        let defaultPageRect = CGRect(origin: .zero, size: paperSize)
        let renderer = UIGraphicsPDFRenderer(bounds: defaultPageRect, format: format)

        let fullDrawing: PKDrawing = {
            if let firstPage = notebook.pages.first {
                return store.loadDrawing(notebookID: notebook.id, pageID: firstPage.id)
            }
            return PKDrawing()
        }()
        let allImages = notebook.pages.first?.images ?? []
        let inkTraits = UITraitCollection(
            userInterfaceStyle: notebook.paperConfig.isDarkBackground ? .dark : .light
        )

        // Build exact slices to export (slicing long infinite rolls into standard paper-sized pages prevents OOM!)
        var slices: [CGRect] = []
        if notebook.paperConfig.layoutMode == .infiniteVertical {
            let drawingMaxY = fullDrawing.bounds.isEmpty ? 0 : fullDrawing.bounds.maxY
            let imagesMaxY = allImages.map(\.frame.maxY).max() ?? 0
            let totalContentHeight = max(standardPageHeight, max(drawingMaxY, imagesMaxY) + 60)
            let pageCount = max(1, Int(ceil(totalContentHeight / standardPageHeight)))
            for i in 0..<pageCount {
                let y = CGFloat(i) * standardPageHeight
                slices.append(CGRect(x: 0, y: y, width: paperWidth, height: standardPageHeight))
            }
        } else {
            var yCursor: CGFloat = 0
            for page in notebook.pages {
                slices.append(CGRect(x: 0, y: yCursor, width: paperWidth, height: page.height))
                yCursor += page.height + pageGap
            }
        }

        do {
            try renderer.writePDF(to: destination) { ctx in
                for canvasSliceRect in slices {
                    let pdfPageRect = CGRect(origin: .zero, size: canvasSliceRect.size)
                    ctx.beginPage(withBounds: pdfPageRect, pageInfo: [:])

                    let cg = ctx.cgContext

                    // 1. Background
                    cg.setFillColor(notebook.paperConfig.backgroundUIColor.cgColor)
                    cg.fill(pdfPageRect)

                    // 2. Ruled lines
                    if notebook.paperConfig.ruledLines.enabled {
                        drawRuledLines(in: cg, rect: pdfPageRect, config: notebook.paperConfig.ruledLines)
                    }

                    // 3. Images overlapping this slice
                    for item in allImages.sorted(by: { $0.zIndex < $1.zIndex }) {
                        guard item.frame.intersects(canvasSliceRect),
                              let sourceImage = store.loadImageAsset(filename: item.filename, notebookID: notebook.id)
                        else { continue }
                        let cropped = croppedImage(sourceImage, normalizedRect: item.normalizedCropRect)
                        let translatedFrame = item.frame.offsetBy(dx: -canvasSliceRect.origin.x, dy: -canvasSliceRect.origin.y)
                        cropped.draw(in: translatedFrame)
                    }

                    // 4. PencilKit Ink rendered safely per page slice (zero giant-bitmap OOM crash!)
                    if !fullDrawing.strokes.isEmpty {
                        var renderedInk: UIImage?
                        inkTraits.performAsCurrent {
                            renderedInk = fullDrawing.image(from: canvasSliceRect, scale: 2.0)
                        }
                        renderedInk?.draw(in: pdfPageRect)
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
