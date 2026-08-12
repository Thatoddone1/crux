//
//  AvatarImageRenderer.swift
//  Crux
//

import UIKit

/// backup avatar (rendered by the avatar view)
enum AvatarImageRenderer {

    private static let palette: [UIColor] = [
        .systemBlue, .systemPurple, .systemPink, .systemOrange,
        .systemGreen, .systemTeal, .systemIndigo, .systemMint
    ]

    private static let cache = NSCache<NSString, UIImage>()

    private static func color(for id: String) -> UIColor {
        var hash: UInt64 = 5381
        for byte in id.utf8 { hash = hash &* 33 &+ UInt64(byte) }
        return palette[Int(hash % UInt64(palette.count))]
    }

    private static func initials(for name: String) -> String {
        let cleaned = name.drop { "@#!".contains($0) }
        let words = cleaned.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" })
        let letters = words.prefix(2).compactMap { $0.first }
        guard !letters.isEmpty else { return "?" }
        return String(letters).uppercased()
    }

    static func image(name: String, id: String, size: CGFloat = 180) -> UIImage {
        let key = "\(id)|\(name)|\(size)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let image = UIGraphicsImageRenderer(size: bounds.size).image { context in
            color(for: id).setFill()
            context.cgContext.fillEllipse(in: bounds)

            let text = initials(for: name) as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: size * 0.4, weight: .semibold),
                .foregroundColor: UIColor.white
            ]
            let textSize = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: bounds.midX - textSize.width / 2,
                                  y: bounds.midY - textSize.height / 2),
                      withAttributes: attributes)
        }

        cache.setObject(image, forKey: key)
        return image
    }

    /// image data itself instead of UImage
    static func monogram(name: String, id: String, size: CGFloat = 180) -> Data? {
        image(name: name, id: id, size: size).pngData()
    }
}
