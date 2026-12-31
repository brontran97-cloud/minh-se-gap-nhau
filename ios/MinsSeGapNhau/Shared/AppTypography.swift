import SwiftUI

/// Shared semantic typography for the native iOS app.
/// System text styles preserve Dynamic Type scaling and platform accessibility settings.
enum AppTypography {
    static let display = Font.system(.largeTitle, design: .serif, weight: .regular)
    static let pageTitle = Font.system(.title, design: .serif, weight: .regular)
    static let sectionTitle = Font.system(.title3, design: .serif, weight: .semibold)
    static let cardTitle = Font.system(.headline, design: .serif, weight: .semibold)

    static let body = Font.body
    static let secondary = Font.subheadline
    static let caption = Font.caption
    static let label = Font.caption.weight(.semibold)

    static let metric = Font.system(.title, design: .serif, weight: .medium).monospacedDigit()
    static let countdownValue = Font.system(.title2, design: .serif, weight: .regular).monospacedDigit()
}
