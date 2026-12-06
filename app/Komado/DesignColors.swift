// SPDX-License-Identifier: Apache-2.0
import SwiftUI

/// The design system's color tokens in the asset catalog, named as in the design document. Each has
/// a light and a dark value; the accent color (blue-600) is the catalog's AccentColor.
extension Color {
    static let textBrand = Color("text-brand")
    static let textError = Color("text-error")
    static let textSuccess = Color("text-success")
    static let textWarning = Color("text-warning")
    static let bgSecondary = Color("bg-secondary")
    static let bgTertiary = Color("bg-tertiary")
    static let bgBrandSubtle = Color("bg-brand-subtle")
    static let bgErrorSubtle = Color("bg-error-subtle")
    static let bgSuccessSubtle = Color("bg-success-subtle")
    static let bgWarningSubtle = Color("bg-warning-subtle")
    static let borderBrand = Color("border-brand")
    static let borderPrimary = Color("border-primary")
}
