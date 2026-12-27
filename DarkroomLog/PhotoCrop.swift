import SwiftUI
import UIKit

/// Which part of a photo is visible in its frame. Independent of the frame's size on screen,
/// so the preview and the exported card show the same thing. The photo always covers the frame.
nonisolated struct PhotoCrop: Equatable {
    static let maxZoom: CGFloat = 5
    static let centered = PhotoCrop()

    /// 1 = the smallest size that covers the frame.
    var zoom: CGFloat = 1
    /// The point of the photo shown in the middle of the frame, 0…1 on both axes.
    var center = CGPoint(x: 0.5, y: 0.5)

    /// Size of the photo at zoom 1.
    static func coverSize(of image: CGSize, in frame: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return frame }
        let scale = max(frame.width / image.width, frame.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    /// Where to draw the photo, in the frame's coordinates; never leaves a gap at the edges.
    func photoRect(image: CGSize, in frame: CGSize) -> CGRect {
        let cover = Self.coverSize(of: image, in: frame)
        let z = min(max(zoom, 1), Self.maxZoom)
        let size = CGSize(width: cover.width * z, height: cover.height * z)
        let x = frame.width / 2 - center.x * size.width
        let y = frame.height / 2 - center.y * size.height
        return CGRect(x: min(0, max(frame.width - size.width, x)),
                      y: min(0, max(frame.height - size.height, y)),
                      width: size.width, height: size.height)
    }
}

/// Pan and zoom like in Photos: pinch zooms around the fingers, edges stop at the frame,
/// letting go near the middle snaps to it, double tap zooms in or returns to the start.
struct PhotoCropView: UIViewRepresentable {
    let image: UIImage
    @Binding var crop: PhotoCrop

    func makeUIView(context: Context) -> PhotoCropScrollView {
        let view = PhotoCropScrollView(image: image, crop: crop)
        view.onChange = { crop = $0 }
        return view
    }

    func updateUIView(_ view: PhotoCropScrollView, context: Context) {
        view.onChange = { crop = $0 }
        if view.crop != crop { view.show(crop, animated: true) }
    }
}

final class PhotoCropScrollView: UIScrollView, UIScrollViewDelegate {
    private static let snapDistance: CGFloat = 14
    private static let doubleTapZoom: CGFloat = 2

    var onChange: ((PhotoCrop) -> Void)?
    private(set) var crop: PhotoCrop
    private let imageView: UIImageView
    private var laidOutSize: CGSize = .zero
    /// Set while the view positions itself, so that is not reported as the user's change.
    private var isApplying = false

    init(image: UIImage, crop: PhotoCrop) {
        self.crop = crop
        imageView = UIImageView(image: image)
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = PhotoCrop.maxZoom
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .systemGray4
        clipsToBounds = true
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        isApplying = true
        zoomScale = 1
        let size = PhotoCrop.coverSize(of: imageView.image?.size ?? .zero, in: bounds.size)
        imageView.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        isApplying = false
        show(crop, animated: false)
    }

    func show(_ new: PhotoCrop, animated: Bool) {
        crop = new
        guard laidOutSize != .zero, let image = imageView.image else { return }
        let apply = {
            self.isApplying = true
            self.zoomScale = new.zoom
            let rect = new.photoRect(image: image.size, in: self.laidOutSize)
            self.contentOffset = CGPoint(x: -rect.minX, y: -rect.minY)
            self.isApplying = false
        }
        if animated { UIView.animate(withDuration: 0.25, animations: apply) } else { apply() }
    }

    @objc private func handleDoubleTap(_ tap: UITapGestureRecognizer) {
        var new = PhotoCrop.centered
        if crop == .centered {
            let point = tap.location(in: imageView)
            new.zoom = Self.doubleTapZoom
            new.center = CGPoint(x: point.x / imageView.bounds.width, y: point.y / imageView.bounds.height)
        }
        show(new, animated: true)
        onChange?(new)
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { report() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { report() }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let middle = CGPoint(x: (contentSize.width - bounds.width) / 2, y: (contentSize.height - bounds.height) / 2)
        var snapped = false
        if middle.x > 0.5, abs(targetContentOffset.pointee.x - middle.x) < Self.snapDistance {
            targetContentOffset.pointee.x = middle.x
            snapped = true
        }
        if middle.y > 0.5, abs(targetContentOffset.pointee.y - middle.y) < Self.snapDistance {
            targetContentOffset.pointee.y = middle.y
            snapped = true
        }
        if snapped { UISelectionFeedbackGenerator().selectionChanged() }
    }

    private func report() {
        guard !isApplying, laidOutSize != .zero, contentSize.width > 0, contentSize.height > 0 else { return }
        crop = PhotoCrop(
            zoom: min(max(zoomScale, 1), PhotoCrop.maxZoom),
            center: CGPoint(x: (contentOffset.x + bounds.width / 2) / contentSize.width,
                            y: (contentOffset.y + bounds.height / 2) / contentSize.height)
        )
        onChange?(crop)
    }
}
