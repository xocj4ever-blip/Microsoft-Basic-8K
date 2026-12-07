import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Builds the training set consumed by Training/train.py.
///
/// Input layout (one sub-folder per class, any mix of images and PDFs):
///
///     Documents/
///       invoice/  a.pdf  b.png ...
///       receipt/  c.jpg ...
///       letter/   ...
///
/// Output layout:
///
///     Dataset/
///       images/<id>.png        256x256 letterboxed page (MobileViT input)
///       manifest.jsonl         one JSON record per page (label, features, OCR text, extracted data)
///       labels.json            sorted class names
///       feature_spec.json      FeatureSpec, checked by the trainer
struct DatasetBuilder {
    struct Record: Codable {
        let id: String
        let image: String
        let label: String
        let source: String
        let page: Int
        let features: [Float]
        let text: String
        let extracted: ExtractedData
    }

    struct Summary {
        var pages = 0
        var documents = 0
        var failures: [String] = []
        var perClass: [String: Int] = [:]
    }

    var maxPagesPerDocument = 10

    func build(inputRoot: URL, outputRoot: URL,
               progress: @escaping (_ done: Int, _ total: Int, _ message: String) -> Void) throws -> Summary {
        let fm = FileManager.default
        let imagesDir = outputRoot.appendingPathComponent("images", isDirectory: true)
        try fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        let classDirs = try fm.contentsOfDirectory(at: inputRoot, includingPropertiesForKeys: [.isDirectoryKey],
                                                   options: [.skipsHiddenFiles])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard classDirs.count >= 2 else {
            throw NSError(domain: "DocIntel", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Need at least two class sub-folders in \(inputRoot.lastPathComponent)."])
        }

        var jobs: [(label: String, url: URL)] = []
        for dir in classDirs {
            let files = (fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])?
                .compactMap { $0 as? URL } ?? [])
                .filter(DocumentLoader.isSupported)
                .sorted { $0.path < $1.path }
            for file in files { jobs.append((label: dir.lastPathComponent, url: file)) }
        }

        let manifestURL = outputRoot.appendingPathComponent("manifest.jsonl")
        fm.createFile(atPath: manifestURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: manifestURL)
        defer { try? handle.close() }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let analyzer = DocumentAnalyzer()
        var summary = Summary()

        for (index, job) in jobs.enumerated() {
            progress(index, jobs.count, "\(job.label)/\(job.url.lastPathComponent)")
            do {
                let pages = try analyzer.analyze(job.url, maxPages: maxPagesPerDocument)
                let relative = job.url.path.replacingOccurrences(of: inputRoot.path + "/", with: "")
                for page in pages {
                    let id = String(format: "%06d_%02d", index, page.pageIndex)
                    let imageName = "\(id).png"
                    try writePNG(page.modelImage, to: imagesDir.appendingPathComponent(imageName))
                    let record = Record(id: id, image: imageName, label: job.label, source: relative,
                                        page: page.pageIndex, features: page.features,
                                        text: page.ocr.fullText, extracted: page.extracted)
                    var line = try encoder.encode(record)
                    line.append(0x0A)
                    try handle.write(contentsOf: line)
                    summary.pages += 1
                    summary.perClass[job.label, default: 0] += 1
                }
                summary.documents += 1
            } catch {
                summary.failures.append("\(job.url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        let labels = classDirs.map(\.lastPathComponent)
        try JSONSerialization.data(withJSONObject: labels, options: [.prettyPrinted])
            .write(to: outputRoot.appendingPathComponent("labels.json"))
        try JSONSerialization.data(withJSONObject: FeatureSpec.json, options: [.prettyPrinted, .sortedKeys])
            .write(to: outputRoot.appendingPathComponent("feature_spec.json"))
        progress(jobs.count, jobs.count, "Done")
        return summary
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw DocumentLoaderError.unreadable(url)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw DocumentLoaderError.unreadable(url) }
    }
}
