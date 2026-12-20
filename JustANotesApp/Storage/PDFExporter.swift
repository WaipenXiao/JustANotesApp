import CoreGraphics
import Foundation
import PencilKit
import UIKit

enum PDFExporter {
    private static let pageHorizontalPadding: CGFloat = 18
    private static let pageVerticalPadding: CGFloat = 24
    private static let pageGap: CGFloat = 28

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

        do {
            try renderer.writePDF(to: destination) { ctx in
                var yCursor = pageVerticalPadding

                for page in notebook.pages {
                    let pageHeight: CGFloat
                    if notebook.paperConfig.layoutMode == .infiniteVertical {
                        let drawingMaxY = fullDrawing.bounds.isEmpty ? 0 : (fullDrawing.bounds.maxY - pageVerticalPadding)
                        let imagesMaxY = allImages.map { $0.frame.maxY - pageVerticalPadding }.max() ?? 0
                        let contentBottom = max(drawingMaxY, imagesMaxY) + 80
                        pageHeight = max(notebook.paperConfig.paperSize.pointSize.height, contentBottom)
                    } else {
                        pageHeight = page.height
                    }

                    let canvasSliceRect = CGRect(
                        x: pageHorizontalPadding,
                        y: yCursor,
                        width: paperWidth,
                        height: pageHeight
                    )
                    let pdfPageRect = CGRect(x: 0, y: 0, width: paperWidth, height: pageHeight)
                    ctx.beginPage(withBounds: pdfPageRect, pageInfo: [:])

                    let cg = ctx.cgContext

                    // 1. Background
                    cg.setFillColor(notebook.paperConfig.backgroundUIColor.cgColor)
                    cg.fill(pdfPageRect)

                    // 2. Ruled lines
                    if notebook.paperConfig.ruledLines.enabled {
                        drawRuledLines(in: cg, rect: pdfPageRect, config: notebook.paperConfig.ruledLines)
                    }

                    // 3. Images overlapping this page slice
                    for item in allImages.sorted(by: { $0.zIndex < $1.zIndex }) {
                        guard item.frame.intersects(canvasSliceRect),
                              let sourceImage = store.loadImageAsset(filename: item.filename, notebookID: notebook.id)
                        else { continue }
                        let cropped = croppedImage(sourceImage, normalizedRect: item.normalizedCropRect)
                        let translatedFrame = item.frame.offsetBy(dx: -canvasSliceRect.origin.x, dy: -canvasSliceRect.origin.y)
                        cropped.draw(in: translatedFrame)
                    }

                    // 4. PencilKit Ink matching screen appearance (.dark on OLED, .light on white paper)
                    if !fullDrawing.strokes.isEmpty {
                        var renderedInk: UIImage?
                        inkTraits.performAsCurrent {
                            renderedInk = fullDrawing.image(from: canvasSliceRect, scale: 2.0)
                        }
                        renderedInk?.draw(in: pdfPageRect)
                    }

                    yCursor += pageHeight + pageGap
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
