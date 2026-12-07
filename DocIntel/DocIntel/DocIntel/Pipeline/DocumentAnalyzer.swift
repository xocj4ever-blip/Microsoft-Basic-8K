import CoreGraphics
import Foundation

/// Everything the pipeline knows about one page.
struct PageAnalysis: Identifiable {
    let id = UUID()
    let source: URL
    let pageIndex: Int
    let pageImage: CGImage
    /// 256x256 letterboxed image fed to MobileViT.
    let modelImage: CGImage
    let ocr: OCRPageResult
    let extracted: ExtractedData
    /// OCR feature vector fed to the model's second input.
    let features: [Float]
}

/// Image/PDF -> pages -> Vision OCR -> structured data -> model inputs.
final class DocumentAnalyzer {
    let ocr = OCREngine()

    func analyze(_ url: URL, maxPages: Int = .max) throws -> [PageAnalysis] {
        let pages = try DocumentLoader.loadPages(from: url, maxPages: maxPages)
        return try pages.map(analyze(page:))
    }

    func analyze(page: DocumentPage) throws -> PageAnalysis {
        let ocrResult = try ocr.recognize(page.image)
        let extracted = DataExtractor.extract(from: ocrResult)
        let features = FeatureEncoder.encode(ocr: ocrResult, extracted: extracted)
        guard let modelImage = FeatureEncoder.modelImage(from: page.image) else {
            throw DocumentLoaderError.unreadable(page.source)
        }
        return PageAnalysis(source: page.source, pageIndex: page.pageIndex, pageImage: page.image,
                            modelImage: modelImage, ocr: ocrResult, extracted: extracted, features: features)
    }
}
