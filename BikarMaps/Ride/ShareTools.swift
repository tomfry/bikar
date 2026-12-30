import SwiftUI
import UIKit
import MessageUI
import BikarCore
import BikarApp

/// A point on screen a share menu or popover comes from: put `.background(ShareAnchor(holder))` on a button.
@MainActor
final class AnchorHolder {
    weak var view: UIView?
}

struct ShareAnchor: UIViewRepresentable {
    let holder: AnchorHolder

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        holder.view = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) { holder.view = uiView }
}

/// Sharing, opening in Bikar and emailing a map: the system's own sheets, from Bikar Maps' window.
@MainActor
enum MapSharing {
    /// The system's share menu (AirDrop, Messages, Mail…) for `items`, from the anchor's view.
    static func share(_ items: [Any], from anchor: AnchorHolder) {
        guard let top = topController() else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = sheet.popoverPresentationController {
            if let v = anchor.view, v.window != nil {
                pop.sourceView = v
                pop.sourceRect = v.bounds
            } else {
                pop.sourceView = top.view
                pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            }
        }
        top.present(sheet, animated: true)
    }

    /// The map packed into a `.bikarwad` named after it, in a temporary folder (off the main thread). Its files go in
    /// as they are, so it has the map's ID.
    static func packedFile(_ wad: MapWad, name: String) async throws -> URL {
        let file = CustomMaps.fileName(name)
        return try await Task.detached(priority: .userInitiated) {
            let id = String(wad.contentID.prefix(12))
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(id)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("\(file).\(MapWad.fileExtension)")
            if !FileManager.default.fileExists(atPath: url.path) { try wad.write(to: url) }
            return url
        }.value
    }

    /// Hands a `.bikarwad` to Bikar on this Mac: it checks the file and asks before adding it, as with any map file.
    /// False if nothing opened it (Bikar isn't installed).
    static func openInBikar(_ file: URL) async -> Bool {
        await withCheckedContinuation { c in
            UIApplication.shared.open(file, options: [:]) { c.resume(returning: $0) }
        }
    }

    /// Opens a race's app link (`bikar://race/…`) in Bikar on this Mac: its Private race page, on Join.
    static func openRaceInBikar(_ link: URL) async -> Bool {
        await withCheckedContinuation { c in
            UIApplication.shared.open(link, options: [:]) { c.resume(returning: $0) }
        }
    }

    static var canSendMail: Bool { MFMailComposeViewController.canSendMail() }

    /// A new email with the file attached, ready to send. False if Mail can't send from this Mac.
    @discardableResult
    static func email(to: String, subject: String, body: String, attaching file: URL) -> Bool {
        guard MFMailComposeViewController.canSendMail(), let top = topController(), let data = try? Data(contentsOf: file) else { return false }
        let mail = MFMailComposeViewController()
        mail.setToRecipients([to])
        mail.setSubject(subject)
        mail.setMessageBody(body, isHTML: false)
        mail.addAttachmentData(data, mimeType: "application/x-bikarwad", fileName: file.lastPathComponent)
        mail.mailComposeDelegate = MailDelegate.shared
        top.present(mail, animated: true)
        return true
    }

    /// Closes the email when it's sent or cancelled. (Mail calls it on the main thread.)
    private final class MailDelegate: NSObject, MFMailComposeViewControllerDelegate, @unchecked Sendable {
        static let shared = MailDelegate()
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            MainActor.assumeIsolated { controller.dismiss(animated: true) }
        }
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
