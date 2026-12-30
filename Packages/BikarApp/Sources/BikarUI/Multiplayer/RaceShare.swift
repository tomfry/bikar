import LinkPresentation
import UIKit
import BikarCore
import BikarApp

/// What a private race's Share sends, each part only where it makes sense: the message (with the race's web link and
/// code) and its QR code to Messages, Mail and the rest; to AirDrop, for a friend nearby, the map's own `.bikarwad`
/// (they open it, then scan the QR code on your screen), or on Bikar's own maps the link that opens the race. AirDrop
/// takes one kind of thing at a time, so it gets only that.
public final class RaceShareItem: NSObject, UIActivityItemSource {
    public enum Part {
        case message(String)
        case qrCode(UIImage)
        /// An added map's file: everywhere but the clipboard and printing.
        case mapFile(URL)
        /// The link the app opens: AirDrop only.
        case appLink(URL)
    }

    let part: Part
    let subject: String
    /// What the share sheet shows at its top (the message's part gives it): the race, with its QR code.
    let title: String?
    let icon: UIImage?

    public init(_ part: Part, subject: String = tr("Race me on Bikar", comment: "The subject of the message that shares a private race (email, Messages)."),
         title: String? = nil, icon: UIImage? = nil) {
        self.part = part
        self.subject = subject
        self.title = title
        self.icon = icon
    }

    public func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any {
        switch part {
        case .message(let s): s
        case .qrCode(let i): i
        case .mapFile(let u), .appLink(let u): u
        }
    }

    public func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? {
        let airDrop = type == .airDrop
        switch part {
        case .message(let s): return airDrop ? nil : s
        case .qrCode(let i): return airDrop ? nil : i
        case .mapFile(let u): return [.copyToPasteboard, .print, .assignToContact, .addToReadingList].contains(type) ? nil : u
        case .appLink(let u): return airDrop ? u : nil
        }
    }

    public func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String {
        subject
    }

    public func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        guard let title else { return nil }
        let m = LPLinkMetadata()
        m.title = title
        if let icon { m.iconProvider = NSItemProvider(object: icon) }
        return m
    }
}

/// The system's share sheet, over whatever's on screen (a popover from the bottom middle on an iPad or a Mac).
@MainActor
public enum SharePresenter {
    public static func present(_ items: [Any]) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 120, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
    }
}
