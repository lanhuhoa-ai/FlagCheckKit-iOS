import Foundation
import ImageIO
import UIKit
import Vision

/// On-device privacy. Runs before anything leaves the phone.
///
/// Text: phone numbers, email addresses, @handles, links and "ig: name"-style usernames become "[redacted]".
/// Screenshots: the same identifiers, plus the header strip where the contact name sits, are covered
/// with solid black. If the screenshot cannot be checked, it is not sent (fails closed).
enum PrivacyShield {
    static let headerZone: CGFloat = 0.15
    static let maxLongEdge: CGFloat = 1568
    static let jpegQuality: CGFloat = 0.8

    static func scrub(_ text: String) -> String {
        PIIDetector().scrub(text)
    }

    /// - Parameter imageData: PNG or JPEG data of the screenshot.
    /// - Returns: redacted, downscaled JPEG data.
    static func redact(imageData: Data) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try redactSync(imageData: imageData)
        }.value
    }

    private static func redactSync(imageData: Data) throws -> Data {
        guard let image = UIImage(data: imageData), let cgImage = image.cgImage else {
            throw FlagCheckError.redactionFailed
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation(of: image), options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw FlagCheckError.redactionFailed
        }

        // Boxes are normalized with the origin at the bottom-left.
        let detector = PIIDetector()
        var boxes: [CGRect] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            if observation.boundingBox.midY > 1 - headerZone, !PIIDetector.isStatusBarNoise(text) {
                boxes.append(observation.boundingBox)
                continue
            }
            for range in detector.ranges(in: text) {
                if let box = try? candidate.boundingBox(for: range) {
                    boxes.append(box.boundingBox)
                } else {
                    boxes.append(observation.boundingBox)
                }
            }
        }

        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longEdge = max(pixelSize.width, pixelSize.height)
        guard longEdge > 0 else { throw FlagCheckError.redactionFailed }
        let scale = min(1, maxLongEdge / longEdge)
        let target = CGSize(width: max(1, (pixelSize.width * scale).rounded()), height: max(1, (pixelSize.height * scale).rounded()))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { context in
            image.draw(in: CGRect(origin: .zero, size: target))
            UIColor.black.setFill()
            for box in boxes {
                let rect = CGRect(
                    x: box.minX * target.width,
                    y: (1 - box.maxY) * target.height,
                    width: box.width * target.width,
                    height: box.height * target.height
                )
                // Pad so anti-aliased glyph edges are covered too.
                let padding = max(3, rect.height * 0.2)
                context.fill(rect.insetBy(dx: -padding, dy: -padding))
            }
        }
        guard let jpeg = rendered.jpegData(compressionQuality: jpegQuality) else {
            throw FlagCheckError.redactionFailed
        }
        return jpeg
    }

    private static func orientation(of image: UIImage) -> CGImagePropertyOrientation {
        switch image.imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

/// Pattern-based detection of personal identifiers.
struct PIIDetector {
    private let matchers: [NSRegularExpression]
    private let phone: NSRegularExpression

    init() {
        let patterns = [
            #"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#, // email
            #"(?:https?://|www\.)\S+"#, // links
            #"(?<![\w@])@[A-Z0-9_.]{2,30}"#, // @handles
            #"\b(?:snap(?:chat)?|insta(?:gram)?|ig|tiktok|telegram|whatsapp|discord)\s*[:\-]\s*[A-Z0-9_.]{3,30}"#,
        ]
        // The patterns are fixed and valid, so compilation cannot fail at runtime.
        matchers = patterns.map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
        phone = try! NSRegularExpression(pattern: #"\+?\d[\d\s().\-]{5,}\d"#)
    }

    func ranges(in text: String) -> [Range<String.Index>] {
        nsRanges(in: text).compactMap { Range($0, in: text) }
    }

    func scrub(_ text: String) -> String {
        // Merge overlapping matches so no fragment of an identifier survives.
        var merged: [NSRange] = []
        for range in nsRanges(in: text).sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, range.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
        let mutable = NSMutableString(string: text)
        for range in merged.reversed() {
            mutable.replaceCharacters(in: range, with: "[redacted]")
        }
        return mutable as String
    }

    private func nsRanges(in text: String) -> [NSRange] {
        let whole = NSRange(text.startIndex..., in: text)
        var found: [NSRange] = []
        for matcher in matchers {
            found += matcher.matches(in: text, range: whole).map(\.range)
        }
        // Phone numbers need at least 7 digits, so times and prices are left alone.
        for match in phone.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            if text[range].filter(\.isNumber).count >= 7 {
                found.append(match.range)
            }
        }
        return found
    }

    /// Clock, signal and battery text in the status bar is not personal information.
    static func isStatusBarNoise(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if ["5G", "5GE", "4G", "LTE", "3G", "5G+", "5GUC", "5GUW"].contains(trimmed.uppercased()) { return true }
        return trimmed.range(of: #"^(\d{1,2}:\d{2}|\d{1,3}%?)$"#, options: .regularExpression) != nil
    }
}
