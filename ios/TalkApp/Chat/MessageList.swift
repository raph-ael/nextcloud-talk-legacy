import SwiftUI
import UIKit

/// A long-pressed message and where its row is on screen (window coordinates), so the
/// menu overlay can draw the bubble again at the same place.
struct MessageMenuTarget: Identifiable {
    let m: UiMessage
    let first: Bool
    let last: Bool
    let isGroup: Bool
    let read: Bool
    let frame: CGRect
    var id: String { m.key }
}

/// Actions the list hands back to the chat screen.
struct MessageListActions {
    var onReply: (MessageView) -> Void
    /// Without actions and reactions (a deleted message) a long press does nothing.
    var hasMenu: (UiMessage) -> Bool
    var onLongPress: (MessageMenuTarget) -> Void
    /// A reaction pill was tapped: "Wer hat reagiert".
    var onShowReactions: (MessageView) -> Void = { _ in }
    var onRetry: (MessageView) -> Void
    var onOpenImage: (String, UIImage?) -> Void
    var onNearTop: () -> Void
    /// A window into the history (docs/search.md) nears its newest message: load newer ones.
    var onNearBottom: () -> Void = {}
    /// A quote was tapped: jump to the quoted message.
    var onQuote: (Int64) -> Void = { _ in }
    /// A mention of a person was tapped (docs/mentions.md "Antippen").
    var onMention: (MentionView) -> Void = { _ in }
    /// The card of a recorded call was tapped: its page.
    var onOpenCall: (MessageView) -> Void = { _ in }
    /// Messages of `MessageList.mentions` that were on screen at least half.
    var onSeen: ([Int64]) -> Void = { _ in }
    /// The newest message became visible (true) or was scrolled away from (false).
    var onBottomChanged: (Bool) -> Void
    /// The list moved more than half its height away from the newest message (true) or came
    /// back (false): shows the "Zum Ende springen" button. Independent of `onBottomChanged`.
    var onFarChanged: (Bool) -> Void = { _ in }
    /// The user scrolls away from the bottom: the date of the topmost visible message for the
    /// floating pill; nil hides it at once (back at the bottom).
    var onScrollDate: (String?) -> Void = { _ in }
    /// The user's scrolling came to rest: the pill goes 0.4 s later.
    var onScrollEnded: () -> Void = {}
}

/// Where the chat opens (docs/chat.md, "Öffnen an der Linie"), decided once per chat.
enum OpenAt: Equatable {
    /// Not known yet (chat or older pages still loading).
    case wait
    /// No unread line: the newest message, as always.
    case bottom
    /// The row carrying the unread line goes to the upper quarter.
    case row(String)
    /// The first unread message is beyond the pages loaded: the oldest loaded one at the top.
    case oldest
    /// Opened at a message (search hit): it goes to the upper third.
    case message(String)
}

/// The message list: a vertically flipped `UICollectionView` (newest message at the bottom,
/// index 0) with SwiftUI cells. Flipped, older pages are appended at the end, so loading
/// them never moves what is on screen – the approach Signal iOS uses as well.
struct MessageList: UIViewRepresentable {
    let messages: [UiMessage]
    let isGroup: Bool
    let lastCommonRead: Int64
    let footer: Footer
    let highlighted: String?
    /// The row with "N ungelesene Nachrichten" above it, and N.
    var unreadKey: String? = nil
    var unreadCount = 0
    var openAt: OpenAt = .bottom
    /// A window into the history: newer messages are not in the list yet. Pages added below
    /// keep what is on screen in place, and nothing scrolls to the newest by itself.
    var window = false
    /// The last jump to a message (scrolls there once per serial) and the row that lights up.
    var focus: ChatFocus?
    var flashKey: String?
    /// Search words laid on the bubbles.
    var marks: [[Unicode.Scalar]] = []
    /// Unseen mentions of the user: reported through `onSeen` once on screen at least half.
    var mentions: [Int64] = []
    /// Changes whenever the chat wants to jump to the newest message (own send).
    let scrollToBottom: Int
    let actions: MessageListActions

    enum Footer: Equatable { case none, loading, start }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let c = context.coordinator
        let layout = UICollectionViewCompositionalLayout { _, _ in
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(60))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
            return section
        }
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.transform = CGAffineTransform(scaleX: 1, y: -1)
        view.backgroundColor = .clear
        // Flipped: interactive dismissal would track the wrong direction.
        view.keyboardDismissMode = .onDrag
        view.alwaysBounceVertical = true
        view.showsHorizontalScrollIndicator = false
        // SwiftUI already keeps the list out of the safe areas; insets would swap when flipped.
        view.contentInsetAdjustmentBehavior = .never
        view.delegate = c
        view.accessibilityIdentifier = "messages"
        c.attach(view)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        context.coordinator.update(self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        private enum Item: Hashable { case message(String), footer }

        private var source: UICollectionViewDiffableDataSource<Int, Item>!
        private weak var view: UICollectionView?
        private var parent: MessageList?
        /// Newest first (index 0 at the bottom).
        private var rows: [UiMessage] = []
        private var index: [String: Int] = [:]
        private var lastScrollRequest = 0
        private var lastFocus = 0
        /// A scroll to the newest message is under way: rows measured on the way may stop
        /// the animation short of it, so it is finished when the animation ends.
        private var toNewest = false
        private var atBottom = true
        private var farFromBottom = false
        private var opened = false
        private var openQueued = false
        /// What the date pill was last told: its label, and whether it is up.
        private var pillDate: String?
        private var pillUp = false
        private let replyIcon = UIImageView(image: UIImage(systemName: "arrowshape.turn.up.left.fill"))
        private var swipeCell: UICollectionViewCell?
        private var swipeMessage: MessageView?
        private var swipeTriggered = false
        private let threshold: CGFloat = 64

        func attach(_ view: UICollectionView) {
            self.view = view
            let cell = UICollectionView.CellRegistration<UICollectionViewCell, Item> { [weak self] cell, indexPath, item in
                self?.configure(cell, indexPath: indexPath, item: item)
            }
            source = UICollectionViewDiffableDataSource(collectionView: view) { cv, indexPath, item in
                cv.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: item)
            }
            let long = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
            long.minimumPressDuration = 0.4
            view.addGestureRecognizer(long)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
            pan.delegate = self
            view.addGestureRecognizer(pan)
            // Vertical drags fail the swipe at once and scroll as usual.
            view.panGestureRecognizer.require(toFail: pan)
            replyIcon.tintColor = UIColor(Talk.muted)
            replyIcon.alpha = 0
            replyIcon.transform = CGAffineTransform(scaleX: 1, y: -1)
            view.addSubview(replyIcon)
        }

        private func configure(_ cell: UICollectionViewCell, indexPath: IndexPath, item: Item) {
            guard let parent else { return }
            // The list is flipped; each row flips back inside SwiftUI (a transform on the
            // content view would be lost when the hosting configuration replaces it).
            cell.contentView.transform = .identity
            switch item {
            case .footer:
                cell.contentConfiguration = UIHostingConfiguration {
                    ListFooter(footer: parent.footer).scaleEffect(x: 1, y: -1)
                }
                .margins(.all, 0)
            case .message(let key):
                guard let i = index[key] else { return }
                let m = rows[i]
                // rows: i+1 is older (previous), i-1 is newer (next)
                let prev = i + 1 < rows.count ? rows[i + 1] : nil
                let next = i > 0 ? rows[i - 1] : nil
                let read = m.msg.isOwn && m.status == nil && m.msg.id <= parent.lastCommonRead
                let actions = parent.actions
                cell.contentConfiguration = UIHostingConfiguration {
                    MessageRow(
                        m: m, prev: prev, next: next, isGroup: parent.isGroup, read: read,
                        highlighted: parent.highlighted == m.key,
                        unread: parent.unreadKey == m.key ? parent.unreadCount : nil,
                        onRetry: actions.onRetry, onOpenImage: actions.onOpenImage,
                        onShowReactions: actions.onShowReactions,
                        marks: parent.marks, flash: parent.flashKey == m.key, onQuote: actions.onQuote,
                        onMention: actions.onMention,
                        onToggleText: { [weak self] in self?.toggleText(key) },
                        onOpenCall: actions.onOpenCall
                    )
                    .scaleEffect(x: 1, y: -1)
                }
                .margins(.all, 0)
                .minSize(height: 0)
            }
        }

        func update(_ new: MessageList) {
            let old = parent
            parent = new
            let newRows = Array(new.messages.reversed())
            let changed = old == nil || old!.messages != new.messages || old!.footer != new.footer
                || old!.lastCommonRead != new.lastCommonRead || old!.highlighted != new.highlighted
                || old!.isGroup != new.isGroup
                || old!.unreadKey != new.unreadKey || old!.unreadCount != new.unreadCount
                || old!.flashKey != new.flashKey || old!.marks != new.marks
            let newestBefore = rows.first?.key
            // A window, or scrolled up by the user: rows added below the screen must not push
            // it up (flipped, they sit at the start of the content). The lowest visible row
            // keeps its place on screen. Not while scrolling to the newest message.
            let windowed = (old?.window ?? false) || new.window
            let scrolledUp = !atBottom && !toNewest && new.scrollToBottom == lastScrollRequest
            let anchor = changed && (windowed || scrolledUp) && opened ? visibleAnchor() : nil
            rows = newRows
            index = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.key, $0) })
            if changed {
                var snap = NSDiffableDataSourceSnapshot<Int, Item>()
                snap.appendSections([0])
                snap.appendItems(rows.map { .message($0.key) })
                if new.footer != .none { snap.appendItems([.footer]) }
                let existing = Set(source.snapshot().itemIdentifiers)
                // Neighbours decide grouping and day chips: refresh every surviving row.
                snap.reconfigureItems(snap.itemIdentifiers.filter { existing.contains($0) })
                let animate = anchor == nil && old != nil && abs(old!.messages.count - new.messages.count) <= 3
                source.apply(snap, animatingDifferences: animate)
                if let anchor { restore(anchor) }
            }
            // Keep the newest message visible when sending / receiving while at the bottom.
            let newestNow = rows.first?.key
            if new.scrollToBottom != lastScrollRequest {
                lastScrollRequest = new.scrollToBottom
                scrollToNewest(animated: true)
            } else if newestNow != newestBefore, newestBefore != nil, atBottom, !windowed {
                scrollToNewest(animated: true)
            }
            if let focus = new.focus, focus.serial != lastFocus {
                lastFocus = focus.serial
                // Before the first positioning `open()` places it (`OpenAt.message`).
                if opened {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.view != nil else { return }
                        self.place(focus.key, top: Self.focusTop)
                        self.report()
                    }
                }
            }
            if opened, changed || old?.mentions != new.mentions, !new.mentions.isEmpty {
                // After the layout of the new rows.
                DispatchQueue.main.async { [weak self] in self?.checkSeen() }
            }
            if !opened, !openQueued, new.openAt != .wait {
                // After this view update: scrolling reports to SwiftUI state ("Zum Ende springen").
                openQueued = true
                DispatchQueue.main.async { [weak self] in self?.open() }
            }
        }

        /// Opening at the unread line: the line in the upper quarter, never past the newest
        /// message. Rows have estimated heights, so the offset is refined a few times.
        private func open() {
            openQueued = false
            guard let view, !opened, let at = parent?.openAt, at != .wait else { return }
            guard view.bounds.height > 0 else {
                openQueued = true
                DispatchQueue.main.async { [weak self] in self?.open() }
                return
            }
            opened = true
            switch at {
            case .wait, .bottom:
                break
            case .row(let key):
                place(key, top: 0.25)
            case .message(let key):
                place(key, top: Self.focusTop)
            case .oldest:
                view.layoutIfNeeded()
                view.setContentOffset(CGPoint(x: 0, y: clamp(.greatestFiniteMagnitude, view)), animated: false)
            }
            // Report even when nothing moved (at the bottom, or all new messages fit): the store
            // marks read only now.
            report()
        }

        /// Where a jump puts the row's top: in the upper third (docs/search.md "Position").
        private static let focusTop: CGFloat = 0.2

        private func report() {
            guard let view else { return }
            atBottom = view.contentOffset.y <= 40
            parent?.actions.onBottomChanged(atBottom)
            let far = view.contentOffset.y > view.bounds.height / 2
            if far != farFromBottom { parent?.actions.onFarChanged(far) }
            farFromBottom = far
            checkSeen()
        }

        /// Unseen mentions whose row is on screen at least half (docs/mentions.md "Gesehen");
        /// only once the list stands where it opened.
        private func checkSeen() {
            guard opened, let view, let watch = parent?.mentions, !watch.isEmpty else { return }
            let screen = view.bounds
            var seen: [Int64] = []
            for path in view.indexPathsForVisibleItems where path.item < rows.count {
                let m = rows[path.item]
                guard m.status == nil, watch.contains(m.msg.id),
                      let f = view.layoutAttributesForItem(at: path)?.frame, f.height > 0 else { continue }
                if f.intersection(screen).height >= min(f.height, screen.height) / 2 { seen.append(m.msg.id) }
            }
            if !seen.isEmpty { parent?.actions.onSeen(seen) }
        }

        /// The row's top at `top` × the height from the top of the screen, never past the
        /// newest message. Rows have estimated heights, so the offset is refined a few times.
        private func place(_ key: String, top: CGFloat) {
            guard let view, let i = index[key] else { return }
            let path = IndexPath(item: i, section: 0)
            view.layoutIfNeeded()
            view.scrollToItem(at: path, at: .centeredVertically, animated: false)
            for _ in 0..<3 {
                view.layoutIfNeeded()
                guard let frame = view.layoutAttributesForItem(at: path)?.frame else { break }
                // Flipped: the row's top on screen is its maxY in content coordinates.
                let h = view.bounds.height
                view.setContentOffset(CGPoint(x: 0, y: clamp(frame.maxY - h * (1 - top), view)), animated: false)
            }
        }

        /// "Ganzer Text" / "Weniger" under a voice message. Flipped, a row would grow upwards:
        /// its top stays in place instead, so the text opens below the player.
        private func toggleText(_ key: String) {
            guard let view, let i = index[key] else { return }
            let path = IndexPath(item: i, section: 0)
            let top = view.layoutAttributesForItem(at: path).map { $0.frame.maxY - view.contentOffset.y }
            SessionStore.shared.voice.toggleText(rows[i])
            var snap = source.snapshot()
            snap.reconfigureItems([.message(key)])
            source.apply(snap, animatingDifferences: false)
            view.layoutIfNeeded()
            guard let top, let frame = view.layoutAttributesForItem(at: path)?.frame else { return }
            view.setContentOffset(CGPoint(x: 0, y: clamp(frame.maxY - top, view)), animated: false)
        }

        /// The newest visible message and how far its start lies from the offset.
        private func visibleAnchor() -> (key: String, delta: CGFloat)? {
            guard let view else { return nil }
            let visible = view.indexPathsForVisibleItems.filter { $0.item < rows.count }.sorted { $0.item < $1.item }
            for path in visible {
                guard let frame = view.layoutAttributesForItem(at: path)?.frame,
                      frame.maxY > view.contentOffset.y else { continue }
                return (rows[path.item].key, frame.minY - view.contentOffset.y)
            }
            return nil
        }

        private func restore(_ anchor: (key: String, delta: CGFloat)) {
            guard let view, let i = index[anchor.key] else { return }
            view.layoutIfNeeded()
            guard let frame = view.layoutAttributesForItem(at: IndexPath(item: i, section: 0))?.frame else { return }
            let y = frame.minY - anchor.delta
            if abs(y - view.contentOffset.y) > 0.5 {
                view.setContentOffset(CGPoint(x: 0, y: clamp(y, view)), animated: false)
            }
        }

        private func clamp(_ y: CGFloat, _ view: UICollectionView) -> CGFloat {
            min(max(0, y), max(0, view.contentSize.height - view.bounds.height))
        }

        /// Far away (more than ~15 rows), the list first jumps to about a screen before the end
        /// without animation, then scrolls the rest smoothly (docs/chat.md, "Zum Ende springen").
        private func scrollToNewest(animated: Bool) {
            guard let view, !rows.isEmpty else { return }
            let nearest = view.indexPathsForVisibleItems.map(\.item).min() ?? 0
            if animated, nearest > 15 || view.contentOffset.y > view.bounds.height * 4 {
                view.setContentOffset(CGPoint(x: 0, y: view.bounds.height), animated: false)
                view.layoutIfNeeded()
            }
            toNewest = animated
            view.setContentOffset(.zero, animated: animated)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            guard toNewest else { return }
            toNewest = false
            if scrollView.contentOffset.y > 0.5 { scrollView.setContentOffset(.zero, animated: false) }
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            toNewest = false
        }

        // Rows are not selectable: a highlight would re-render the hosted cell on every touch.
        func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool { false }

        func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool { false }

        // MARK: Scrolling

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let bottom = scrollView.contentOffset.y <= 40
            if bottom != atBottom { parent?.actions.onBottomChanged(bottom) }
            atBottom = bottom
            let far = scrollView.contentOffset.y > scrollView.bounds.height / 2
            if far != farFromBottom { parent?.actions.onFarChanged(far) }
            farFromBottom = far
            let remaining = scrollView.contentSize.height - scrollView.contentOffset.y - scrollView.bounds.height
            // Roughly 40 messages before the top (~60 pt each).
            if remaining < 2400 { parent?.actions.onNearTop() }
            if parent?.window == true, opened, scrollView.contentOffset.y < 2400 { parent?.actions.onNearBottom() }
            checkSeen()
            // The date pill follows the user's own scrolling only, never while at the bottom.
            if bottom {
                if pillUp { parent?.actions.onScrollDate(nil) }
                pillUp = false
            } else if scrollView.isTracking || scrollView.isDecelerating, let date = topDate() {
                if !pillUp || date != pillDate { parent?.actions.onScrollDate(date) }
                pillUp = true
                pillDate = date
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { scrollEnded() }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { scrollEnded() }

        private func scrollEnded() {
            guard pillUp else { return }
            pillUp = false
            parent?.actions.onScrollEnded()
        }

        /// Day of the message at the top edge: the oldest (highest index) visible row that
        /// starts below the top (flipped: the top of the screen is `bounds.maxY`).
        private func topDate() -> String? {
            guard let view else { return nil }
            let top = view.bounds.maxY
            let i = view.indexPathsForVisibleItems
                .filter { $0.item < rows.count && (view.layoutAttributesForItem(at: $0)?.frame.minY ?? .infinity) < top }
                .map(\.item).max()
            return i.map { Format.dayLabel(rows[$0].msg.timestamp) }
        }

        func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
            if indexPath.item >= rows.count - 40 { parent?.actions.onNearTop() }
            if parent?.window == true, opened, indexPath.item < 40 { parent?.actions.onNearBottom() }
        }

        // MARK: Long press → actions

        private func message(at point: CGPoint) -> (UiMessage, UICollectionViewCell)? {
            guard let view, let indexPath = view.indexPathForItem(at: point),
                  case .message(let key)? = source.itemIdentifier(for: indexPath),
                  let i = index[key], let cell = view.cellForItem(at: indexPath) else { return nil }
            return (rows[i], cell)
        }

        @objc private func longPress(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let view, let (m, _) = message(at: g.location(in: view)),
                  m.msg.kind != .system, parent?.actions.hasMenu(m) == true else { return }
            Haptics.tap()
            // The keyboard goes first; the row has moved once it is down.
            if view.window?.endEditing(true) == true {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(350))
                    self?.openMenu(m.key)
                }
            } else {
                openMenu(m.key)
            }
        }

        private func openMenu(_ key: String) {
            guard let view, let parent, let i = index[key],
                  let cell = view.cellForItem(at: IndexPath(item: i, section: 0)) else { return }
            let m = rows[i]
            let prev = i + 1 < rows.count ? rows[i + 1] : nil
            let next = i > 0 ? rows[i - 1] : nil
            let target = MessageMenuTarget(
                m: m, first: !continues(prev, m), last: !continues(m, next), isGroup: parent.isGroup,
                read: m.msg.isOwn && m.status == nil && m.msg.id <= parent.lastCommonRead,
                frame: view.convert(cell.frame, to: nil)
            )
            parent.actions.onLongPress(target)
        }

        // MARK: Swipe right to reply

        private func replyable(_ m: UiMessage) -> Bool {
            m.msg.kind == .text && m.status == nil && m.msg.attachment?.isAudio != true
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer, let view else { return true }
            let v = pan.velocity(in: view)
            guard v.x > 0, abs(v.x) > abs(v.y) * 1.5 else { return false }
            // A drag from the left edge is the back gesture (while editing: it ends editing).
            guard pan.location(in: view).x - pan.translation(in: view).x > ChatView.edgeWidth else { return false }
            guard let (m, _) = message(at: pan.location(in: view)) else { return false }
            return replyable(m)
        }

        @objc private func pan(_ g: UIPanGestureRecognizer) {
            guard let view else { return }
            switch g.state {
            case .began:
                let hit = message(at: g.location(in: view))
                swipeCell = hit?.1
                swipeMessage = hit?.0.msg
                swipeTriggered = false
            case .changed:
                guard let cell = swipeCell else { return }
                let dx = min(max(0, g.translation(in: view).x), threshold * 1.3)
                cell.contentView.transform = CGAffineTransform(translationX: dx, y: 0)
                replyIcon.frame = CGRect(x: 16, y: cell.frame.midY - 11, width: 24, height: 22)
                replyIcon.alpha = min(1, max(0, (dx - 8) / threshold))
                if !swipeTriggered && dx >= threshold {
                    swipeTriggered = true
                    Haptics.light()
                }
            default:
                if let cell = swipeCell {
                    if swipeTriggered, let m = swipeMessage { parent?.actions.onReply(m) }
                    UIView.animate(withDuration: 0.2) {
                        cell.contentView.transform = .identity
                        self.replyIcon.alpha = 0
                    }
                }
                swipeCell = nil
                swipeMessage = nil
                swipeTriggered = false
            }
        }
    }
}

private struct ListFooter: View {
    let footer: MessageList.Footer

    var body: some View {
        switch footer {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(16)
        case .start:
            Text("Beginn der Unterhaltung")
                .font(.system(size: 12))
                .foregroundStyle(Talk.muted)
                .frame(maxWidth: .infinity)
                .padding(16)
        case .none:
            EmptyView()
        }
    }
}
