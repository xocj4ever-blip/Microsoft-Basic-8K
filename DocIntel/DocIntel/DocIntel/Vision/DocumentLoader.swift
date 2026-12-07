import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// One rasterized page of an input document (a single image, one frame of a
/// multi-page TIFF, or one page of a PDF).
struct DocumentPage {
    let source: URL
    let pageIndex: Int
    let image: CGImage
}

enum DocumentLoaderError: LocalizedError {
    case unsupported(URL)
    case unreadable(URL)

    var errorDescription: String? {
        switch self {
        case .unsupported(let url): return "Unsupported file type: \(url.lastPathComponent)"
        case .unreadable(let url): return "Could not read: \(url.lastPathComponent)"
        }
    }
}

/// Turns images and PDFs into CGImages that Apple Vision can process.
/// PDFs are rendered with PDFKit so that scanned (image-only) PDFs and
/// text PDFs both go through the same Vision OCR path.
enum DocumentLoader {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "bmp", "gif", "webp"]
    static let pdfExtensions: Set<String> = ["pdf"]

    static func isSupported(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return imageExtensions.contains(ext) || pdfExtensions.contains(ext)
    }

    /// - Parameters:
    ///   - pdfDPI: render resolution for PDF pages. 200 DPI is a good OCR trade-off.
    ///   - maxPixelSize: longest side cap for raster images (keeps memory bounded).
    static func loadPages(from url: URL,
                          pdfDPI: CGFloat = 200,
                          maxPixelSize: Int = 4096,
                          maxPages: Int = .max) throws -> [DocumentPage] {
        let ext = url.pathExtension.lowercased()
        if pdfExtensions.contains(ext) {
            return try loadPDF(url, dpi: pdfDPI, maxPixelSize: maxPixelSize, maxPages: maxPages)
        }
        guard imageExtensions.contains(ext) else { throw DocumentLoaderError.unsupported(url) }
        return try loadImage(url, maxPixelSize: maxPixelSize, maxPages: maxPages)
    }

    // MARK: - Raster images (ImageIO)

    private static func loadImage(_ url: URL, maxPixelSize: Int, maxPages: Int) throws -> [DocumentPage] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw DocumentLoaderError.unreadable(url)
        }
        // Applies EXIF orientation so Vision always sees an upright image.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        let count = min(CGImageSourceGetCount(source), maxPages)
        var pages: [DocumentPage] = []
        for index in 0..<count {
            if let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) {
                pages.append(DocumentPage(source: url, pageIndex: index, image: image))
            }
        }
        if pages.isEmpty { throw DocumentLoaderError.unreadable(url) }
        return pages
    }

    // MARK: - PDF (PDFKit)

    private static func loadPDF(_ url: URL, dpi: CGFloat, maxPixelSize: Int, maxPages: Int) throws -> [DocumentPage] {
        guard let document = PDFDocument(url: url) else { throw DocumentLoaderError.unreadable(url) }
        var pages: [DocumentPage] = []
        let count = min(document.pageCount, maxPages)
        for index in 0..<count {
            guard let page = document.page(at: index),
                  let image = render(page: page, dpi: dpi, maxPixelSize: maxPixelSize) else { continue }
            pages.append(DocumentPage(source: url, pageIndex: index, image: image))
        }
        if pages.isEmpty { throw DocumentLoaderError.unreadable(url) }
        return pages
    }

    private static func render(page: PDFPage, dpi: CGFloat, maxPixelSize: Int) -> CGImage? {
        let box = page.bounds(for: .mediaBox)
        let rotated = abs(page.rotation) % 180 == 90
        let pointSize = CGSize(width: rotated ? box.height : box.width,
                               height: rotated ? box.width : box.height)
        var scale = dpi / 72.0
        let longest = max(pointSize.width, pointSize.height) * scale
        if longest > CGFloat(maxPixelSize) { scale *= CGFloat(maxPixelSize) / longest }

        let width = max(1, Int((pointSize.width * scale).rounded()))
        let height = max(1, Int((pointSize.height * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        // transform(for:) accounts for the page's rotation and box origin.
        context.concatenate(page.transform(for: .mediaBox))
        page.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }
}
