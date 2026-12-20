import CoreGraphics
import Foundation

struct CanvasImageItem: Identifiable, Codable, Hashable {
    var id: UUID
    /// Stored relative filename inside the notebook's `assets/` folder.
    var filename: String
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    /// Normalized crop rectangle inside the source image (`0...1`).
    var cropX: CGFloat
    var cropY: CGFloat
    var cropWidth: CGFloat
    var cropHeight: CGFloat
    var zIndex: Int

    init(
        id: UUID = UUID(),
        filename: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        cropX: CGFloat = 0,
        cropY: CGFloat = 0,
        cropWidth: CGFloat = 1,
        cropHeight: CGFloat = 1,
        zIndex: Int = 0
    ) {
        self.id = id
        self.filename = filename
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.cropX = cropX
        self.cropY = cropY
        self.cropWidth = cropWidth
        self.cropHeight = cropHeight
        self.zIndex = zIndex
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.origin.x
            y = newValue.origin.y
            width = max(24, newValue.size.width)
            height = max(24, newValue.size.height)
        }
    }

    var normalizedCropRect: CGRect {
        get { CGRect(x: cropX, y: cropY, width: cropWidth, height: cropHeight) }
        set {
            cropX = max(0, min(0.95, newValue.origin.x))
            cropY = max(0, min(0.95, newValue.origin.y))
            cropWidth = max(0.05, min(1 - cropX, newValue.size.width))
            cropHeight = max(0.05, min(1 - cropY, newValue.size.height))
        }
    }
}
