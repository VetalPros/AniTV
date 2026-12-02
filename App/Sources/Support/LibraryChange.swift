import Foundation

/// Broadcasts that «Медиатека» has something new to show, without the screens that caused the change having
/// to know about it.
///
/// The release screen owns the mutation (a title added to a collection, a favourite toggled) and «Медиатека»
/// owns the lists; they sit in different sections with no shared parent state, and the section's view can be
/// unloaded and rebuilt at any moment. A notification is the path the app already uses for the favourites
/// (`FavoritesChange`), and it is what makes an in-app change visible *when it happens* rather than on the
/// next timer tick or after a relaunch — the report that started this.
///
/// The change kinds stay apart because they cost different requests: a favourite touches one rail, a
/// collection change touches the five collection rails, and a saved position touches only the history.
extension Notification.Name {
    /// Posted after the service confirmed a release was added to a collection, moved, or removed.
    static let anitvCollectionsChanged = Notification.Name("tv.anitv.collectionsChanged")

    /// Posted after the player wrote its final position for a session.
    ///
    /// Only the final write posts: the periodic save runs every five seconds while an episode plays, and a
    /// notification per tick would make every listener refresh behind the picture.
    static let anitvPlaybackProgressChanged = Notification.Name("tv.anitv.playbackProgressChanged")
}
