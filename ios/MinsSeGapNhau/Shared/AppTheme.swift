import SwiftUI
import UIKit

enum AppTheme {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let ivory = adaptive(
        light: UIColor(red: 0.965, green: 0.945, blue: 0.910, alpha: 1),
        dark: UIColor(red: 0.125, green: 0.098, blue: 0.137, alpha: 1)
    )
    static let paper = adaptive(
        light: UIColor(red: 0.992, green: 0.979, blue: 0.958, alpha: 1),
        dark: UIColor(red: 0.188, green: 0.149, blue: 0.196, alpha: 1)
    )
    static let burgundy = adaptive(
        light: UIColor(red: 0.345, green: 0.102, blue: 0.157, alpha: 1),
        dark: UIColor(red: 0.827, green: 0.604, blue: 0.702, alpha: 1)
    )
    static let dustyRose = adaptive(
        light: UIColor(red: 0.733, green: 0.486, blue: 0.478, alpha: 1),
        dark: UIColor(red: 0.890, green: 0.635, blue: 0.561, alpha: 1)
    )
    static let charcoal = adaptive(
        light: UIColor(red: 0.184, green: 0.157, blue: 0.149, alpha: 1),
        dark: UIColor(red: 0.961, green: 0.933, blue: 0.914, alpha: 1)
    )
    static let muted = adaptive(
        light: UIColor(red: 0.478, green: 0.427, blue: 0.400, alpha: 1),
        dark: UIColor(red: 0.718, green: 0.667, blue: 0.710, alpha: 1)
    )
    static let border = adaptive(
        light: UIColor(red: 0.882, green: 0.843, blue: 0.824, alpha: 1),
        dark: UIColor(red: 0.286, green: 0.231, blue: 0.286, alpha: 1)
    )
}
