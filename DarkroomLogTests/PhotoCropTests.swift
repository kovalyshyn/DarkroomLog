import SwiftUI
import Testing
import UIKit
@testable import DarkroomLog

@MainActor
struct PhotoCropTests {
    private let frame = CGSize(width: 200, height: 300)
    private let wide = CGSize(width: 1200, height: 800)

    @Test func centeredPhotoCoversTheFrame() {
        let r = PhotoCrop.centered.photoRect(image: wide, in: frame)
        #expect(r == CGRect(x: -125, y: 0, width: 450, height: 300))
    }

    @Test func photoNeverLeavesAGap() {
        for x in [-1.0, 0, 0.3, 1, 2] {
            for zoom in [0.2, 1, 2.5, 9] {
                let r = PhotoCrop(zoom: zoom, center: CGPoint(x: x, y: x)).photoRect(image: wide, in: frame)
                #expect(r.minX <= 0 && r.minY <= 0 && r.maxX >= frame.width - 0.001 && r.maxY >= frame.height - 0.001)
            }
        }
    }

    /// What the scroll view shows is what the card draws.
    @Test func scrollViewAndCardAgree() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: wide, format: format).image { _ in }
        let view = PhotoCropScrollView(image: image, crop: .centered)
        view.frame = CGRect(origin: .zero, size: frame)
        view.layoutIfNeeded()
        #expect(view.contentOffset == CGPoint(x: 125, y: 0))

        var reported: PhotoCrop?
        view.onChange = { reported = $0 }
        view.zoomScale = 2
        view.contentOffset = CGPoint(x: 400, y: 100)
        let r = reported?.photoRect(image: wide, in: frame) ?? .zero
        #expect(abs(r.minX + 400) < 0.5 && abs(r.minY + 100) < 0.5 && abs(r.width - 900) < 0.5)

        view.show(.centered, animated: false)
        #expect(view.zoomScale == 1 && view.contentOffset == CGPoint(x: 125, y: 0))
    }

    @Test func lightCardIsWhiteAndDarkCardIsNot() throws {
        let roll = FilmRoll()
        for (theme, isLight) in [(ShareCardTheme.light, true), (.dark, false)] {
            let renderer = ImageRenderer(content: FilmRollShareCardView(roll: roll, printCount: 1).shareCardTheme(theme))
            let image = try #require(renderer.cgImage)
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let corner = try #require(image.cropping(to: CGRect(x: 1, y: 1, width: 1, height: 1)))
            context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            #expect(isLight ? pixel[0] > 250 : pixel[0] < 40)
        }
    }
}
