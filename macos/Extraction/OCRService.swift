import Vision
import AppKit
import OSLog

final class OCRService {

    enum OCRError: Error {
        case imageConversionFailed
        case recognitionFailed(Error)
        case noTextFound
    }

    struct OCRResult {
        let fullText: String
        let processingDuration: TimeInterval
    }

    static func performOCR(on imageData: Data, completion: @escaping (Result<OCRResult, OCRError>) -> Void) {
        let startTime = Date()
        Log.ocr.info("Starting OCR processing...")
        FileLogger.log("[OCRService] Starting OCR processing...")

        guard let nsImage = NSImage(data: imageData), let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            FileLogger.log("[OCRService] ✗ Failed to convert image data to CGImage")
            completion(.failure(.imageConversionFailed))
            return
        }

        let requestHandler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let request = VNRecognizeTextRequest { (request, error) in
            let duration = Date().timeIntervalSince(startTime)

            if let error = error {
                Log.ocr.error("OCR recognition failed: \(error.localizedDescription, privacy: .public)")
                FileLogger.log("[OCRService] ✗ OCR recognition failed: \(error.localizedDescription)")
                completion(.failure(.recognitionFailed(error)))
                return
            }

            guard let observations = request.results as? [VNRecognizedTextObservation], !observations.isEmpty else {
                Log.ocr.info("No text found in image.")
                FileLogger.log("[OCRService] - No text found in image.")
                completion(.failure(.noTextFound))
                return
            }

            let recognizedStrings = observations.compactMap { observation in
                observation.topCandidates(1).first?.string
            }

            let fullText = recognizedStrings.joined(separator: "\n")
            let result = OCRResult(fullText: fullText, processingDuration: duration)
            
            Log.ocr.info("✓ OCR completed in \(String(format: "%.2f", duration), privacy: .public)s, found \(fullText.count, privacy: .public) characters.")
            FileLogger.log("[OCRService] ✓ OCR completed in \(String(format: "%.2f", duration))s, found \(fullText.count) characters.")

            completion(.success(result))
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try requestHandler.perform([request])
            } catch {
                let duration = Date().timeIntervalSince(startTime)
                Log.ocr.error("Failed to perform OCR request: \(error.localizedDescription, privacy: .public)")
                FileLogger.log("[OCRService] ✗ Failed to perform OCR request after \(String(format: "%.2f", duration))s: \(error.localizedDescription)")
                completion(.failure(.recognitionFailed(error)))
            }
        }
    }
}




