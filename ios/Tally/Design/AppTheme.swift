//
//  AppTheme.swift
//  Tally
//

import SwiftUI
import Combine

class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    
    @AppStorage("selectedTheme") private var selectedThemeRaw: String = ThemeColor.purple.rawValue
    
    var selectedTheme: ThemeColor {
        get { ThemeColor(rawValue: selectedThemeRaw) ?? .purple }
        set {
            selectedThemeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }
}

struct AppTheme {
    static var current: ThemeColor {
        ThemeManager.shared.selectedTheme
    }
    
    // Dynamic colors based on selected theme
    static var primaryPurple: Color { current.primaryColor }
    static var darkPurple: Color { current.darkColor }
    static var mediumPurple: Color { current.mediumColor }
    static var lightPurple: Color { current.lightColor }
    static var accentPurple: Color { current.accentColor }
    
    static var cardBackground: Color { current.cardBackground }
    static var surfaceBackground: Color { current.surfaceBackground }
}
