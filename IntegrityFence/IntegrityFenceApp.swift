import SwiftUI
import UIKit
@preconcurrency import FirebaseCore

@main
struct IntegrityFenceApp: App {

    init() {
        // Global keyboard "Done" button for all text fields and text editors
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let doneButton = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: nil,
            action: #selector(UIResponder.resignFirstResponder)
        )
        toolbar.items = [flexSpace, doneButton]
        UITextField.appearance().inputAccessoryView = toolbar
        UITextView.appearance().inputAccessoryView = toolbar

        // Configure Firebase
        // 1. Try bundled plist first (developer setup)
        // 2. Fall back to user-imported config (App Store users)
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        } else if let options = FirebaseConfigStore.loadOptions() {
            FirebaseApp.configure(options: options)
        }

        // Initialize crew sync (works even without Firebase — just stays inactive)
        CrewSyncManager.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                    CrewSyncManager.shared.appDidEnterBackground()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    CrewSyncManager.shared.appWillEnterForeground()
                }
        }
    }
}
