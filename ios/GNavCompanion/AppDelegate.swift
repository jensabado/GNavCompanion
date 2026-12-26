import GoogleNavigation
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let configuredKey = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_MAPS_API_KEY") as? String
        let apiKey = configuredKey.flatMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
            return trimmed
        } ?? "MISSING_GOOGLE_MAPS_API_KEY"

        // The real key is injected by Codemagic. The fallback keeps the app from crashing when
        // the project is opened before the developer has configured a key.
        GMSServices.provideAPIKey(apiKey)
        return true
    }
}
