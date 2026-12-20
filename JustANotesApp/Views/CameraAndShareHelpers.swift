import SwiftUI
import UIKit

struct CameraPickerView: UIViewControllerRepresentable {
    let onImagePicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagePicked: onImagePicked, dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImagePicked: (UIImage) -> Void
        let dismiss: DismissAction

        init(onImagePicked: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onImagePicked = onImagePicked
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                onImagePicked(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}

enum IPadSharePresenter {
    /// Presents UIActivityViewController safely on iPadOS with explicit popoverPresentationController anchor
    /// so sharing NEVER crashes on iPad!
    static func present(url: URL) {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
                  let rootVC = window.rootViewController
            else { return }

            var presenter = rootVC
            while let presented = presenter.presentedViewController {
                presenter = presented
            }

            let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(
                    x: presenter.view.bounds.maxX - 44,
                    y: presenter.view.safeAreaInsets.top + 48,
                    width: 1,
                    height: 1
                )
                popover.permittedArrowDirections = [.up, .right]
            }
            presenter.present(activityVC, animated: true)
        }
    }
}

/// Interactive visual photo cropper allowing precise normalized cropping on any inserted image.
struct ImageCropSheet: View {
    let sourceImage: UIImage
    let initialCrop: CGRect
    let onApply: (CGRect) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var left: CGFloat
    @State private var right: CGFloat
    @State private var top: CGFloat
    @State private var bottom: CGFloat

    init(sourceImage: UIImage, initialCrop: CGRect, onApply: @escaping (CGRect) -> Void) {
        self.sourceImage = sourceImage
        self.initialCrop = initialCrop
        self.onApply = onApply
        _left = State(initialValue: initialCrop.minX)
        _right = State(initialValue: initialCrop.maxX)
        _top = State(initialValue: initialCrop.minY)
        _bottom = State(initialValue: initialCrop.maxY)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    let fitted = fittedRect(imageSize: sourceImage.size, in: geo.size)
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: sourceImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        // Dimmed mask outside crop rect
                        let cropRect = CGRect(
                            x: fitted.minX + left * fitted.width,
                            y: fitted.minY + top * fitted.height,
                            width: max(20, (right - left) * fitted.width),
                            height: max(20, (bottom - top) * fitted.height)
                        )

                        Path { path in
                            path.addRect(fitted)
                            path.addRect(cropRect)
                        }
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))

                        // Crop border & rule-of-thirds grid
                        Rectangle()
                            .strokeBorder(Color.white, lineWidth: 2)
                            .frame(width: cropRect.width, height: cropRect.height)
                            .position(x: cropRect.midX, y: cropRect.midY)

                        // 4 Draggable Corner Handles
                        cropHandle(at: CGPoint(x: cropRect.minX, y: cropRect.minY)) { pt in
                            left = clamp((pt.x - fitted.minX) / fitted.width, min: 0, max: right - 0.08)
                            top = clamp((pt.y - fitted.minY) / fitted.height, min: 0, max: bottom - 0.08)
                        }
                        cropHandle(at: CGPoint(x: cropRect.maxX, y: cropRect.minY)) { pt in
                            right = clamp((pt.x - fitted.minX) / fitted.width, min: left + 0.08, max: 1)
                            top = clamp((pt.y - fitted.minY) / fitted.height, min: 0, max: bottom - 0.08)
                        }
                        cropHandle(at: CGPoint(x: cropRect.minX, y: cropRect.maxY)) { pt in
                            left = clamp((pt.x - fitted.minX) / fitted.width, min: 0, max: right - 0.08)
                            bottom = clamp((pt.y - fitted.minY) / fitted.height, min: top + 0.08, max: 1)
                        }
                        cropHandle(at: CGPoint(x: cropRect.maxX, y: cropRect.maxY)) { pt in
                            right = clamp((pt.x - fitted.minX) / fitted.width, min: left + 0.08, max: 1)
                            bottom = clamp((pt.y - fitted.minY) / fitted.height, min: top + 0.08, max: 1)
                        }
                    }
                }
                .padding(24)

                HStack {
                    Button("Restablecer") {
                        left = 0; right = 1; top = 0; bottom = 1
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Text("Arrastra las esquinas para recortar")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Recortar foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") {
                        onApply(CGRect(x: left, y: top, width: right - left, height: bottom - top))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func cropHandle(at position: CGPoint, onDrag: @escaping (CGPoint) -> Void) -> some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2.5))
            .frame(width: 26, height: 26)
            .shadow(radius: 3)
            .position(position)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        onDrag(value.location)
                    }
            )
    }

    private func fittedRect(imageSize: CGSize, in bounds: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    private func clamp(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        Swift.max(minVal, Swift.min(maxVal, value))
    }
}
