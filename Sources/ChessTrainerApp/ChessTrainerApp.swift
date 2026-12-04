import ChessTrainerCore
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

@main
struct ChessTrainerApp: App {
    @State private var controller = GameController()

    init() {
        #if os(macOS)
        NSApplication.shared.setActivationPolicy(.regular)
        #endif
    }

    var body: some Scene {
        WindowGroup("Chess Trainer") {
            ContentView(controller: controller)
                .preferredColorScheme(controller.appearance.colorScheme.swiftUIScheme)
                .onAppear {
                    controller.appearance.colorScheme.applyToWindows()
                    #if os(macOS)
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    #endif
                }
                .onChange(of: controller.appearance.colorScheme) { _, newScheme in
                    newScheme.applyToWindows()
                }
                #if os(macOS)
                .frame(minWidth: 840, minHeight: 580)
                #endif
        }
    }
}

extension ColorSchemePreference {
    var swiftUIScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    @MainActor
    func applyToWindows() {
        #if os(iOS)
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
        #elseif os(macOS)
        switch self {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        #endif
    }
}
