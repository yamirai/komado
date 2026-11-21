// SPDX-License-Identifier: Apache-2.0
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// The QR code that carries an invite link (spec 7.3): drawn with CoreImage, read with Vision.
public enum QRCode {
    private static let context = CIContext()

    /// The link as a QR code, scaled so that each module is `scale` points wide.
    public static func image(for text: String, scale: CGFloat = 8) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else {
            return nil
        }
        return context.createCGImage(output, from: output.extent)
    }

    /// The texts of every QR code in a picture, such as a camera frame or a screenshot.
    public static func read(from image: CGImage) throws -> [String] {
        try read(with: VNImageRequestHandler(cgImage: image))
    }

    /// The texts of every QR code in a camera frame, read without converting the frame.
    public static func read(from frame: CVPixelBuffer) throws -> [String] {
        try read(with: VNImageRequestHandler(cvPixelBuffer: frame))
    }

    private static func read(with handler: VNImageRequestHandler) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try handler.perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}
