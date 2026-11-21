// SPDX-License-Identifier: Apache-2.0
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// The QR code that carries an invite link (spec 7.3): drawn with CoreImage, read with Vision.
public enum QRCode {
    /// The link as a QR code, scaled so that each module is `scale` points wide.
    public static func image(for text: String, scale: CGFloat = 8) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else {
            return nil
        }
        return CIContext().createCGImage(output, from: output.extent)
    }

    /// The texts of every QR code in a picture, such as a camera frame or a screenshot.
    public static func read(from image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}
