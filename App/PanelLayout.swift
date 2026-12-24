import CoreGraphics

/// The panel's measurements, shared by PanelView and its tests.
enum PanelLayout {
    /// Width of each privacy list's column, shared by the titles and the rows so
    /// they line up even though the rows scroll.
    static let columnWidth: CGFloat = 56
    static let columnSpacing: CGFloat = 4
    static let padding: CGFloat = 16
    /// Between the panel's sections, and between the rows and lines inside one.
    static let sectionSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 8
    /// An app's icon. The gap before its name is rowSpacing.
    static let iconSize: CGFloat = 20
    /// The box each column title's symbol is centered in. The symbols are 13 to 17
    /// points tall; at 16 the titles' row is as tall as it was (46 points), which the
    /// escape test's `header_y` counts on.
    static let columnSymbolHeight: CGFloat = 16
    /// Between a group's title and the note beside it.
    static let groupNoteSpacing: CGFloat = 4
    /// Each Pane column plus the horizontal All Access column.
    static let columnCount = Pane.allCases.count + 1
    /// Wide enough for every column, a long app name, and the longest line under one
    /// ("ChatGPT's computer use agent"). The columns keep their places from the
    /// right edge whatever this is.
    static let preferredWidth: CGFloat = 832
    /// Room for the popover's border and its gap from the screen's edges.
    static let screenMargin: CGFloat = 24
    /// The shortest app name column worth showing; names truncate in the middle.
    static let minimumNameWidth: CGFloat = 120

    /// Columns that behave alike, left to right, with the title and note that go above
    /// each run of them, on one line. Running stands alone and has neither.
    static let groups: [(title: String, note: String, tip: String, columns: Int)] = [
        ("", "", "", 1),
        ("macOS privacy", "Turn on in System Settings",
         "Revoke can switch these off. Switching one on opens System Settings, because macOS only lets you grant access there.", 4),
        ("Kept by Revoke", "Switch both ways",
         "Revoke keeps these itself, so they switch on and off right here.", 3),
        ("Take back", "One way",
         "These only ever take access away.", 2),
    ]

    /// How wide a run of columns is, with the gaps between them.
    static func width(ofColumns count: Int) -> CGFloat {
        CGFloat(count) * columnWidth + CGFloat(max(count - 1, 0)) * columnSpacing
    }

    /// The tallest the panel gets on a screen this tall, less the menu bar: it hangs
    /// below the menu bar and keeps a gap from the bottom.
    static func maxHeight(forScreenHeight screenHeight: CGFloat) -> CGFloat {
        max(240, screenHeight - screenMargin)
    }

    /// Leave room for the Settings title bar and the inset around its sheet.
    /// The visible frame already excludes the menu bar and Dock.
    static func settingsHeight(visibleHeight: CGFloat) -> CGFloat {
        min(700, max(240, visibleHeight - 48))
    }

    static func profileHeight(visibleHeight: CGFloat) -> CGFloat {
        min(620, settingsHeight(visibleHeight: visibleHeight) - 24)
    }

    /// How much of a panel this wide is left for an app's name and the lines under
    /// it, beside its icon.
    static func nameWidth(forPanelWidth width: CGFloat) -> CGFloat {
        width - 2 * padding - CGFloat(columnCount) * (columnWidth + columnSpacing) - iconSize - rowSpacing
    }

    /// The narrowest the panel gets: every column, the padding, and a short name.
    static var minimumWidth: CGFloat {
        2 * padding + minimumNameWidth + CGFloat(columnCount) * (columnWidth + columnSpacing)
    }

    /// The panel's width on a screen this wide. On a narrow screen, such as a small
    /// display mode or a virtual machine, the panel narrows and app names give way,
    /// rather than macOS clipping the panel's right edge.
    static func width(forScreenWidth screenWidth: CGFloat) -> CGFloat {
        min(preferredWidth, max(minimumWidth, screenWidth - 2 * screenMargin))
    }

    /// The largest ordinary window these processes have in a window list, in AppKit's
    /// coordinates. Sheets and popovers are smaller, and menus sit on other layers.
    static func mainWindowFrame(
        in windows: [[String: Any]], ownedBy owners: Set<Int>, primaryScreenHeight: CGFloat
    ) -> CGRect? {
        let frames = windows.compactMap { window -> CGRect? in
            guard let owner = window[kCGWindowOwnerPID as String] as? Int, owners.contains(owner),
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary), rect.width > 300, rect.height > 200
            else { return nil }
            // The window list counts down from the top of the first screen; AppKit counts up.
            return CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
        }
        return frames.max { $0.width * $0.height < $1.width * $1.height }
    }

    /// Where the helper for granting access, of this size, goes by a window on a screen: the first of below,
    /// right, and left that fits, else over the window's bottom edge.
    static func helperOrigin(for size: CGSize, by window: CGRect, on screen: CGRect) -> CGPoint {
        let gap: CGFloat = 8
        let centeredX = min(max(window.midX - size.width / 2, screen.minX + gap), screen.maxX - size.width - gap)
        let alignedY = min(max(window.minY, screen.minY + gap), screen.maxY - size.height - gap)
        if window.minY - size.height - gap >= screen.minY { return CGPoint(x: centeredX, y: window.minY - size.height - gap) }
        if window.maxX + gap + size.width <= screen.maxX { return CGPoint(x: window.maxX + gap, y: alignedY) }
        if window.minX - gap - size.width >= screen.minX { return CGPoint(x: window.minX - gap - size.width, y: alignedY) }
        return CGPoint(x: centeredX, y: max(window.minY + 12, screen.minY + gap))
    }
}
