import AVFoundation
import ApplicationServices

@MainActor public enum Permissions {
    public static var accessibility: Bool { AXIsProcessTrusted() }

    /// Shows the system dialog that leads to System Settings.
    public static func requestAccessibility() {
        // The constant kAXTrustedCheckOptionPrompt is a global variable that Swift 6 rejects.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    public static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    public static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }
}
