//! Chat folders above the chat list: "Alle Chats", folders that fill themselves
//! ("Ungelesen", "Direktchats", "Gruppen", "KI-Agenten") and our own folders. An own folder
//! is a Talk conversation tag: it lives on the server, so it is the same on every device
//! and a category in Talk-Web. Nothing in the list of a folder can be collapsed. The
//! compact view of the desktop has no row: there the folders are sections of one list,
//! which can be collapsed ([`Engine::room_sections`]). The contract for the platforms is
//! docs/folders.md.

use std::collections::HashMap;

use serde::Serialize;

use crate::cache::Cache;
use crate::engine::{Engine, RoomView};
use crate::error::{Error, Result};
use crate::models::ConversationTag;

/// Id and kind of the folder that is always there and shows every chat.
pub const FOLDER_ALL: &str = "all";
/// Ids and kinds of the folders that fill themselves; switched on and off per device.
pub const FOLDER_UNREAD: &str = "unread";
pub const FOLDER_DIRECT: &str = "direct";
pub const FOLDER_GROUPS: &str = "groups";
pub const FOLDER_AGENTS: &str = "agents";
/// Kind of our own folders; their id is the id of the conversation tag.
const KIND_CUSTOM: &str = "custom";

/// The parts of the list of one folder.
const PART_FAVORITES: &str = "favorites";
const PART_CHATS: &str = "chats";
/// Archived chats whose name matches a search.
const PART_ARCHIVED: &str = "archived";
/// Cache meta: the collapsed sections of the compact view, on this device and account.
const META_COLLAPSED: &str = "sections_collapsed";

/// The folders that fill themselves, in the order of the row: id, name, what the page
/// "Chat-Ordner" says below the name, on without the user doing anything.
const BUILTIN: [(&str, &str, &str, bool); 4] = [
    (FOLDER_UNREAD, "Ungelesen", "Chats mit ungelesenen Nachrichten", false),
    (FOLDER_DIRECT, "Direktchats", "Nur Direktchats", true),
    (FOLDER_GROUPS, "Gruppen", "Nur Gruppenchats", true),
    (FOLDER_AGENTS, "KI-Agenten", "Einzelchats mit KI-Agenten", true),
];

/// How the chats of a folder are ordered (Talk's user setting `conversations_sort_order`).
pub const SORT_ACTIVITY: &str = "activity";
pub const SORT_ALPHABETICAL: &str = "alphabetical";
/// The user setting on the server and the capability that reports it.
const SORT_CONFIG_KEY: &str = "conversations_sort_order";

/// What the engine knows about folders.
#[derive(Debug, Default)]
pub(crate) struct Folders {
    /// The server has `conversation-tags`: own folders can be made.
    supported: bool,
    /// From the server (cached), any order; the built-in `favorites` and `other` included.
    tags: Vec<ConversationTag>,
    /// Built-in folders the user switched on or off on this device; the others have
    /// their default ([`BUILTIN`]).
    builtin: HashMap<String, bool>,
    /// Chats by name instead of by last activity.
    alphabetical: bool,
    /// The server keeps the sort order (all devices, Talk-Web); otherwise only here.
    sort_on_server: bool,
    /// Ids of the sections that are collapsed (compact view of the desktop). Only on
    /// this device and account; the server's `collapsed` belongs to Talk-Web.
    collapsed: Vec<String>,
}

impl Folders {
    pub(crate) fn load(cache: &Cache) -> Self {
        Self {
            supported: cache.meta("tags_supported").is_some_and(|v| v == "true"),
            tags: cache
                .meta("tags")
                .and_then(|v| serde_json::from_str(&v).ok())
                .unwrap_or_default(),
            builtin: cache
                .meta("folders_builtin")
                .and_then(|v| serde_json::from_str(&v).ok())
                .unwrap_or_default(),
            alphabetical: cache.meta("sort_order").is_some_and(|v| v == SORT_ALPHABETICAL),
            sort_on_server: cache.meta("sort_on_server").is_some_and(|v| v == "true"),
            collapsed: cache
                .meta(META_COLLAPSED)
                .and_then(|v| serde_json::from_str(&v).ok())
                .unwrap_or_default(),
        }
    }

    /// Every tag of the server in its order.
    fn sorted(&self) -> Vec<ConversationTag> {
        let mut tags = self.tags.clone();
        tags.sort_by_key(|t| t.sort_order);
        tags
    }

    /// Our own folders in the order of the row.
    fn custom(&self) -> Vec<ConversationTag> {
        self.sorted().into_iter().filter(|t| t.kind == KIND_CUSTOM).collect()
    }
}

/// One folder: a chip of the row above the chat list, or a line of the page "Chat-Ordner".
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FolderView {
    /// Pass to `folder_rooms`. `all`, `unread`, `direct`, `groups`, `agents`, or the id of
    /// an own folder.
    pub id: String,
    /// `all`, `unread`, `direct`, `groups`, `agents` or `custom`. Only `custom` can be
    /// renamed, deleted, moved and filled; the four in between can be switched off.
    pub kind: String,
    /// "Alle Chats", "Ungelesen", "Direktchats", "Gruppen", "KI-Agenten" or the name.
    pub name: String,
    /// What the page "Chat-Ordner" says below the name of a folder that fills itself
    /// (empty for the others).
    pub hint: String,
    /// In the row. Always true in `folders()`; in `folder_settings()` false for a folder
    /// that fills itself and is switched off (a suggestion).
    pub enabled: bool,
    /// Chats in it (not archived).
    pub chats: u32,
    /// Unread messages of its chats. Muted chats ("Aus") do not count.
    pub unread: u32,
    /// Show `unread` in grey like the number of a quiet chat: none of the chats counts
    /// for the app badge ([`crate::accounts::badge`]), all are "Nur Erwähnungen"
    /// without a mention.
    pub unread_quiet: bool,
    /// One of its chats has an unread mention (muted chats do not count).
    pub unread_mention: bool,
    /// One of its chats has a running call.
    pub has_call: bool,
}

/// One part of the list of a folder (`folder_rooms`), or one section of the compact view
/// (`room_sections`).
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SectionView {
    /// `favorites`, `chats`, or in a search `archived` (archived chats whose name
    /// matches). A section of the compact view that stands for a folder has the id of
    /// that folder (`agents`, `groups`, `direct`, or the id of an own folder). Part of
    /// the row keys.
    pub id: String,
    /// "Favoriten", "Chats", "Archiviert" or the name of the folder. Empty when it is the
    /// only part: then show no title. In the list of a folder a title is plain text; in
    /// the compact view it opens and closes the section (`toggle_section`).
    pub title: String,
    /// The rows to show. Of a collapsed section only the chats that must not go under:
    /// unread ones (not on "Aus"), ones with a running call, and the open chat.
    pub rooms: Vec<RoomView>,
    /// Collapsed (compact view). Always false in `folder_rooms` and in a search.
    pub collapsed: bool,
    /// All chats of the part, also the ones a collapsed section does not show.
    pub total: u32,
    /// A chat of the part has unread messages, also one on "Aus" and one a collapsed
    /// section does not show: offer "Alle als gelesen markieren" (`mark_section_read`).
    pub has_unread: bool,
}

/// Which action failed, for [`folder_error_text`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FolderOp {
    Create,
    Rename,
    Delete,
    Move,
    Assign,
    /// "Zu Favoriten hinzufügen" / "Aus Favoriten entfernen" (chat menu, docs/settings.md).
    Favorite,
    /// "Als gelesen markieren" (chat menu) and "Alle als gelesen markieren" (folder menu).
    MarkRead,
    /// "Als ungelesen markieren" (chat menu).
    MarkUnread,
    /// "Sortierung" (docs/folders.md).
    Sort,
}

impl Engine {
    /// The server keeps own folders (`conversation-tags`): show "Ordner erstellen" and
    /// "Zu Ordner hinzufügen".
    pub fn folders_supported(&self) -> bool {
        self.folders.lock().unwrap().supported
    }

    pub(crate) fn set_folders_supported(&self, supported: bool) {
        let mut f = self.folders.lock().unwrap();
        if f.supported != supported {
            f.supported = supported;
            self.cache.set_meta("tags_supported", supported.to_string());
        }
    }

    /// Tags fetched from the server; does not emit (the room list follows).
    pub(crate) fn apply_tags(&self, tags: Result<Vec<ConversationTag>>) {
        let Ok(tags) = tags else { return };
        let mut f = self.folders.lock().unwrap();
        if f.tags != tags {
            self.cache.set_meta("tags", serde_json::to_string(&tags).unwrap_or_default());
            f.tags = tags;
        }
    }

    /// The row above the chat list (docs/folders.md): "Alle Chats", the folders that fill
    /// themselves and are switched on, our own folders in the server's order. "KI-Agenten"
    /// is left out while there is no agent. With only one folder, show no row.
    pub fn folders(&self) -> Vec<FolderView> {
        let rooms = self.rooms();
        let f = self.folders.lock().unwrap();
        build_folders(&rooms, &f.custom(), &f.builtin, false)
    }

    /// Every folder for the page "Chat-Ordner": also the folders that fill themselves and
    /// are switched off (`enabled` false, the suggestions), and "KI-Agenten" without agents.
    pub fn folder_settings(&self) -> Vec<FolderView> {
        let rooms = self.rooms();
        let f = self.folders.lock().unwrap();
        build_folders(&rooms, &f.custom(), &f.builtin, true)
    }

    /// The chats of one folder: favourites first under "Favoriten", the others under
    /// "Chats"; one part alone has no title. A folder that does not exist (deleted on
    /// another device) shows all chats. `query` filters by name and ignores the folder:
    /// a search looks in all chats, archived ones last under "Archiviert".
    /// `active_token` is the open chat; "Ungelesen" keeps it while it is being read.
    pub fn folder_rooms(&self, folder: &str, query: &str, active_token: Option<&str>) -> Vec<SectionView> {
        let rooms = self.rooms();
        let f = self.folders.lock().unwrap();
        build_rooms(rooms, &f.custom(), folder, query, active_token, f.alphabetical)
    }

    /// The chat list of the compact view (desktop, docs/folders.md "Kompakte Ansicht"):
    /// no row of folders, the folders are sections one below the other. "Favoriten",
    /// "KI-Agenten", our own folders in the server's order, "Gruppen", "Direktchats", and
    /// "Chats" for what is in none of them. A favourite and a chat of an own folder are
    /// not repeated under "Gruppen", "Direktchats" or "Chats". A folder that fills itself
    /// and is switched off has no section. Empty sections are left out; one section
    /// alone has no title and is never collapsed. A collapsed section keeps its unread
    /// chats (not on "Aus"), chats with a running call and the open chat
    /// (`active_token`). A search is the one of `folder_rooms`: nothing is collapsed.
    pub fn room_sections(&self, query: &str, active_token: Option<&str>) -> Vec<SectionView> {
        let rooms = self.rooms();
        let f = self.folders.lock().unwrap();
        build_sections(rooms, &f.custom(), &f.builtin, &f.collapsed, query, active_token, f.alphabetical)
    }

    /// "Alle als gelesen markieren" at the head of a section of the compact view: the
    /// chats that stand in that section, also the ones it does not show while collapsed.
    /// Unlike `mark_folder_read` it leaves out what stands in a section further up (a
    /// favourite group is not under "Gruppen"). One chat after the other; stops at the
    /// first that fails.
    pub async fn mark_section_read(&self, id: &str) -> Result<()> {
        let tokens: Vec<String> = {
            let rooms = self.rooms();
            let f = self.folders.lock().unwrap();
            let all = build_sections(rooms, &f.custom(), &f.builtin, &[], "", None, f.alphabetical);
            all.into_iter().filter(|s| s.id == id).flat_map(|s| s.rooms).filter(|r| r.unread_messages > 0).map(|r| r.token).collect()
        };
        for token in tokens {
            self.mark_room_read(&token).await?;
        }
        Ok(())
    }

    /// Opens or closes a section of the compact view. Only on this device and account;
    /// nothing goes to the server. Sends `RoomsChanged`.
    pub fn toggle_section(&self, id: &str) {
        {
            let mut f = self.folders.lock().unwrap();
            match f.collapsed.iter().position(|c| c == id) {
                Some(at) => {
                    f.collapsed.remove(at);
                }
                None => f.collapsed.push(id.to_string()),
            }
            self.cache.set_meta(META_COLLAPSED, serde_json::to_string(&f.collapsed).unwrap_or_default());
        }
        self.emit_rooms();
    }

    /// Puts a folder that fills itself into the row or takes it out. Only on this device
    /// and account: the server has no place for it.
    pub fn set_folder_enabled(&self, id: &str, on: bool) -> Result<()> {
        let Some(default) = BUILTIN.iter().find(|b| b.0 == id).map(|b| b.3) else {
            return Err(Error::NotFound);
        };
        {
            let mut f = self.folders.lock().unwrap();
            if on == default {
                f.builtin.remove(id);
            } else {
                f.builtin.insert(id.to_string(), on);
            }
            self.cache.set_meta("folders_builtin", serde_json::to_string(&f.builtin).unwrap_or_default());
        }
        self.emit_rooms();
        Ok(())
    }

    /// "Alle als gelesen markieren": one chat after the other, and stops at the first
    /// that fails (the server slows down bursts).
    pub async fn mark_folder_read(&self, id: &str) -> Result<()> {
        let tokens: Vec<String> = {
            let custom = self.folders.lock().unwrap().custom();
            let id = known(id, &custom);
            self.rooms().into_iter().filter(|r| r.unread_messages > 0 && member(r, id, None)).map(|r| r.token).collect()
        };
        for token in tokens {
            self.mark_room_read(&token).await?;
        }
        Ok(())
    }

    /// [`SORT_ACTIVITY`] or [`SORT_ALPHABETICAL`]: how the chats of every folder are ordered.
    pub fn sort_order(&self) -> String {
        sort_name(self.folders.lock().unwrap().alphabetical).into()
    }

    /// The sort order from the capabilities (`None`: the server has no such setting, then
    /// ours stays). Sends `RoomsChanged` when the list changes by it.
    pub(crate) fn apply_sort_order(&self, server: Option<&str>) {
        let changed = {
            let mut f = self.folders.lock().unwrap();
            if f.sort_on_server != server.is_some() {
                f.sort_on_server = server.is_some();
                self.cache.set_meta("sort_on_server", f.sort_on_server.to_string());
            }
            match server.map(|v| v == SORT_ALPHABETICAL) {
                Some(alphabetical) if alphabetical != f.alphabetical => {
                    f.alphabetical = alphabetical;
                    self.cache.set_meta("sort_order", sort_name(alphabetical).to_string());
                    true
                }
                _ => false,
            }
        };
        if changed {
            self.emit_rooms();
        }
    }

    /// Chooses the sort order. Saved on the server when it knows the setting (all devices,
    /// Talk-Web), otherwise only here. Shows the change at once and undoes it on failure.
    pub async fn set_sort_order(&self, order: &str) -> Result<()> {
        if order != SORT_ACTIVITY && order != SORT_ALPHABETICAL {
            return Err(Error::Decode(format!("sort order: {order}")));
        }
        let alphabetical = order == SORT_ALPHABETICAL;
        let on_server = {
            let mut f = self.folders.lock().unwrap();
            if f.alphabetical == alphabetical {
                return Ok(());
            }
            f.alphabetical = alphabetical;
            f.sort_on_server
        };
        self.cache.set_meta("sort_order", order.to_string());
        self.emit_rooms();
        if !on_server {
            return Ok(());
        }
        if let Err(e) = self.guard(self.client.set_user_config(SORT_CONFIG_KEY, order).await) {
            self.folders.lock().unwrap().alphabetical = !alphabetical;
            self.cache.set_meta("sort_order", sort_name(!alphabetical).to_string());
            self.emit_rooms();
            return Err(e);
        }
        Ok(())
    }

    /// Creates an own folder with these chats in it. Returns its id.
    pub async fn create_folder(&self, name: &str, tokens: &[String]) -> Result<String> {
        let name = name.trim();
        if name.is_empty() {
            return Err(Error::Http { status: 400, message: r#"{"error":"name"}"#.into() });
        }
        let tag = self.guard(self.client.create_tag(name).await)?;
        let id = tag.id.clone();
        self.reload_tags().await;
        if !tokens.is_empty() {
            self.set_folder_rooms(&id, tokens).await?;
        } else {
            self.emit_rooms();
        }
        Ok(id)
    }

    pub async fn rename_folder(&self, id: &str, name: &str) -> Result<()> {
        let name = name.trim();
        if name.is_empty() {
            return Err(Error::Http { status: 400, message: r#"{"error":"name"}"#.into() });
        }
        let tag = self.guard(self.client.rename_tag(id, name).await)?;
        self.replace_tag(tag);
        self.emit_rooms();
        Ok(())
    }

    /// Deletes an own folder; its chats stay.
    pub async fn delete_folder(&self, id: &str) -> Result<()> {
        self.guard(self.client.delete_tag(id).await)?;
        self.folders.lock().unwrap().tags.retain(|t| t.id != id);
        // The server took the folder off every conversation.
        let _ = self.refresh_rooms(true).await;
        Ok(())
    }

    /// Moves an own folder one place towards the start (`-1`) or the end (`1`) among our
    /// own folders. The server's built-in entries keep their places (Talk-Web shows them).
    pub async fn move_folder(&self, id: &str, offset: i32) -> Result<()> {
        let tags = self.folders.lock().unwrap().sorted();
        let own: Vec<usize> = tags.iter().enumerate().filter(|(_, t)| t.kind == KIND_CUSTOM).map(|(i, _)| i).collect();
        let Some(from) = own.iter().position(|&i| tags[i].id == id) else {
            return Err(Error::NotFound);
        };
        let to = from as i64 + offset.signum() as i64;
        if to < 0 || to >= own.len() as i64 {
            return Ok(());
        }
        let mut ids: Vec<String> = tags.into_iter().map(|t| t.id).collect();
        ids.swap(own[from], own[to as usize]);
        let tags = self.guard(self.client.reorder_tags(&ids).await)?;
        self.apply_tags(Ok(tags));
        self.emit_rooms();
        Ok(())
    }

    /// Makes exactly `tokens` the chats of the own folder `id` (others leave it). Only the
    /// conversations that change are sent.
    pub async fn set_folder_rooms(&self, id: &str, tokens: &[String]) -> Result<()> {
        let changes = tag_changes(&self.rooms(), id, tokens);
        let mut updated = Vec::new();
        let mut failed = None;
        for (token, tag_ids) in changes {
            match self.guard(self.client.set_room_tags(&token, &tag_ids).await) {
                Ok(room) => updated.push(room),
                Err(e) => {
                    tracing::warn!(%token, "assigning folders failed: {e}");
                    failed.get_or_insert(e);
                }
            }
        }
        if updated.is_empty() {
            self.emit_rooms();
        } else {
            self.put_rooms(updated);
        }
        failed.map_or(Ok(()), Err)
    }

    /// Puts one chat in exactly these own folders (chat menu "Zu Ordner hinzufügen" and
    /// "Aus Ordner entfernen"). Favorite state and other chats stay as they are.
    pub async fn set_room_folders(&self, token: &str, ids: &[String]) -> Result<()> {
        if self.state_room(token).is_none() {
            return Err(Error::NotFound);
        }
        let room = self.guard(self.client.set_room_tags(token, ids).await)?;
        self.put_room(room);
        Ok(())
    }

    /// Favorite on or off. Shows at once (`RoomsChanged`); a failure takes it back.
    pub async fn set_favorite(&self, token: &str, on: bool) -> Result<()> {
        if !self.set_local_favorite(token, on)? {
            return Ok(());
        }
        let r = self.guard(self.client.set_favorite(token, on).await);
        if r.is_err() {
            let _ = self.set_local_favorite(token, !on);
        }
        r
    }

    /// Flips the cached favorite flag; `false` when it already was `on`.
    fn set_local_favorite(&self, token: &str, on: bool) -> Result<bool> {
        self.edit_room(token, |r| {
            let changed = r.is_favorite != on;
            r.is_favorite = on;
            changed
        })
    }

    async fn reload_tags(&self) {
        let tags = self.guard(self.client.tags().await);
        self.apply_tags(tags);
    }

    fn replace_tag(&self, tag: ConversationTag) {
        let mut f = self.folders.lock().unwrap();
        if let Some(t) = f.tags.iter_mut().find(|t| t.id == tag.id) {
            *t = tag;
        }
        let json = serde_json::to_string(&f.tags).unwrap_or_default();
        self.cache.set_meta("tags", json);
    }
}

fn sort_name(alphabetical: bool) -> &'static str {
    if alphabetical {
        SORT_ALPHABETICAL
    } else {
        SORT_ACTIVITY
    }
}

/// One-to-one, former one-to-one, note to self and the changelog: under "Direktchats".
fn is_direct(r: &RoomView) -> bool {
    matches!(r.room_type, 1 | 4 | 5 | 6)
}

/// `folder` when there is such a folder, otherwise "Alle Chats".
fn known<'a>(folder: &'a str, custom: &[ConversationTag]) -> &'a str {
    if folder == FOLDER_ALL || BUILTIN.iter().any(|b| b.0 == folder) || custom.iter().any(|t| t.id == folder) {
        folder
    } else {
        FOLDER_ALL
    }
}

/// Whether a chat is in a folder. Archived chats are in none. `active` is the open chat,
/// which "Ungelesen" keeps.
fn member(r: &RoomView, folder: &str, active: Option<&str>) -> bool {
    if r.is_archived {
        return false;
    }
    match folder {
        FOLDER_ALL => true,
        FOLDER_UNREAD => r.unread_messages > 0 || active == Some(r.token.as_str()),
        // A KI agent has its own folder (docs/folders.md "KI-Agenten").
        FOLDER_DIRECT => is_direct(r) && !r.is_agent,
        FOLDER_GROUPS => !is_direct(r),
        FOLDER_AGENTS => r.is_agent,
        tag => r.tag_ids.iter().any(|t| t == tag),
    }
}

/// The folders in the order of the row. `all`: also the ones that are switched off and
/// the empty "KI-Agenten" (page "Chat-Ordner").
pub(crate) fn build_folders(rooms: &[RoomView], custom: &[ConversationTag], builtin: &HashMap<String, bool>, all: bool) -> Vec<FolderView> {
    let view = |id: &str, kind: &str, name: &str, hint: &str, enabled: bool| {
        let members: Vec<&RoomView> = rooms.iter().filter(|r| member(r, id, None)).collect();
        // "Aus" never counts; "Nur Erwähnungen" without a mention counts in grey.
        let loud = |r: &&&RoomView| r.notification_level != 3;
        FolderView {
            id: id.into(),
            kind: kind.into(),
            name: name.into(),
            hint: hint.into(),
            enabled,
            chats: members.len() as u32,
            unread: members.iter().filter(loud).fold(0u32, |n, r| n.saturating_add(u32::try_from(r.unread_messages).unwrap_or(0))),
            unread_quiet: !members.iter().any(|r| crate::accounts::counts(r)),
            unread_mention: members.iter().filter(loud).any(|r| r.unread_messages > 0 && r.unread_mention),
            has_call: members.iter().any(|r| r.has_call),
        }
    };
    let mut folders = vec![view(FOLDER_ALL, FOLDER_ALL, "Alle Chats", "", true)];
    for (id, name, hint, default) in BUILTIN {
        let enabled = builtin.get(id).copied().unwrap_or(default);
        let folder = view(id, id, name, hint, enabled);
        if all || (enabled && (id != FOLDER_AGENTS || folder.chats > 0)) {
            folders.push(folder);
        }
    }
    folders.extend(custom.iter().map(|t| view(&t.id, KIND_CUSTOM, &t.name, "", true)));
    folders
}

/// The list of one folder. `rooms` come favourites first, then by activity; `alphabetical`
/// orders every part by name instead (case and accents do not count, equal names by
/// activity).
pub(crate) fn build_rooms(
    mut rooms: Vec<RoomView>,
    custom: &[ConversationTag],
    folder: &str,
    query: &str,
    active: Option<&str>,
    alphabetical: bool,
) -> Vec<SectionView> {
    if alphabetical {
        rooms.sort_by_cached_key(|r| (crate::search::fold(&r.name), std::cmp::Reverse(r.last_activity)));
    }
    let part = |id: &str, title: &str, rooms: Vec<RoomView>| SectionView {
        id: id.into(),
        title: title.into(),
        total: rooms.len() as u32,
        has_unread: rooms.iter().any(|r| r.unread_messages > 0),
        rooms,
        collapsed: false,
    };
    // Like the message search: case and accents do not count (docs/search.md).
    let q = crate::search::fold(query.trim());
    let mut parts = Vec::new();
    if !q.is_empty() {
        // A search looks in all chats, whatever folder is chosen.
        let (archived, found): (Vec<RoomView>, Vec<RoomView>) =
            rooms.into_iter().filter(|r| crate::search::fold(&r.name).contains(&q)).partition(|r| r.is_archived);
        if !found.is_empty() {
            parts.push(part(PART_CHATS, "", found));
        }
        if !archived.is_empty() {
            parts.push(part(PART_ARCHIVED, "Archiviert", archived));
        }
        return parts;
    }
    let folder = known(folder, custom);
    let (favorites, chats): (Vec<RoomView>, Vec<RoomView>) =
        rooms.into_iter().filter(|r| member(r, folder, active)).partition(|r| r.is_favorite);
    let titled = !favorites.is_empty() && !chats.is_empty();
    for (id, title, rooms) in [(PART_FAVORITES, "Favoriten", favorites), (PART_CHATS, "Chats", chats)] {
        if !rooms.is_empty() {
            parts.push(part(id, if titled { title } else { "" }, rooms));
        }
    }
    parts
}

/// The list of the compact view ([`Engine::room_sections`]). `rooms` come favourites
/// first, then by activity; `builtin` says which folders that fill themselves are
/// switched on or off, `collapsed` holds the ids of the collapsed sections.
pub(crate) fn build_sections(
    mut rooms: Vec<RoomView>,
    custom: &[ConversationTag],
    builtin: &HashMap<String, bool>,
    collapsed: &[String],
    query: &str,
    active: Option<&str>,
    alphabetical: bool,
) -> Vec<SectionView> {
    if !query.trim().is_empty() {
        return build_rooms(rooms, custom, FOLDER_ALL, query, active, alphabetical);
    }
    if alphabetical {
        rooms.sort_by_cached_key(|r| (crate::search::fold(&r.name), std::cmp::Reverse(r.last_activity)));
    }
    rooms.retain(|r| !r.is_archived);
    let on = |id: &str| builtin.get(id).copied().unwrap_or_else(|| BUILTIN.iter().any(|b| b.0 == id && b.3));
    let name = |id: &str| BUILTIN.iter().find(|b| b.0 == id).map_or("", |b| b.1);
    let pick = |keep: &dyn Fn(&RoomView) -> bool| -> Vec<RoomView> { rooms.iter().filter(|r| keep(r)).cloned().collect() };
    // What stands in a section of its own above is not repeated below.
    let placed = |r: &RoomView| r.is_favorite || (r.is_agent && on(FOLDER_AGENTS)) || r.tag_ids.iter().any(|t| custom.iter().any(|c| &c.id == t));

    let mut all: Vec<(String, String, Vec<RoomView>)> = vec![(PART_FAVORITES.into(), "Favoriten".into(), pick(&|r| r.is_favorite))];
    if on(FOLDER_AGENTS) {
        all.push((FOLDER_AGENTS.into(), name(FOLDER_AGENTS).into(), pick(&|r| r.is_agent)));
    }
    for tag in custom {
        all.push((tag.id.clone(), tag.name.clone(), pick(&|r| r.tag_ids.iter().any(|t| t == &tag.id))));
    }
    if on(FOLDER_GROUPS) {
        all.push((FOLDER_GROUPS.into(), name(FOLDER_GROUPS).into(), pick(&|r| !placed(r) && !is_direct(r))));
    }
    if on(FOLDER_DIRECT) {
        all.push((FOLDER_DIRECT.into(), name(FOLDER_DIRECT).into(), pick(&|r| !placed(r) && is_direct(r))));
    }
    let rest = |r: &RoomView| !placed(r) && !on(if is_direct(r) { FOLDER_DIRECT } else { FOLDER_GROUPS });
    all.push((PART_CHATS.into(), "Chats".into(), pick(&rest)));
    all.retain(|s| !s.2.is_empty());

    let alone = all.len() == 1;
    all.into_iter()
        .map(|(id, title, mut rooms)| {
            let total = rooms.len() as u32;
            let has_unread = rooms.iter().any(|r| r.unread_messages > 0);
            let closed = !alone && collapsed.contains(&id);
            if closed {
                // Nothing goes under: what is new, what rings and what is open stays.
                rooms.retain(|r| (r.unread_messages > 0 && r.notification_level != 3) || r.has_call || active == Some(r.token.as_str()));
            }
            SectionView { id, title: if alone { String::new() } else { title }, rooms, collapsed: closed, total, has_unread }
        })
        .collect()
}

/// The conversations whose folder list changes when `id` should hold exactly `tokens`,
/// with their new list.
fn tag_changes(rooms: &[RoomView], id: &str, tokens: &[String]) -> Vec<(String, Vec<String>)> {
    rooms
        .iter()
        .filter_map(|r| {
            let has = r.tag_ids.iter().any(|t| t == id);
            let want = tokens.contains(&r.token);
            if has == want {
                return None;
            }
            let mut ids: Vec<String> = r.tag_ids.iter().filter(|t| *t != id).cloned().collect();
            if want {
                ids.push(id.to_string());
            }
            Some((r.token.clone(), ids))
        })
        .collect()
}

/// German message for a failed folder or chat-menu action.
pub fn folder_error_text(op: FolderOp, e: &Error) -> String {
    use FolderOp::*;
    let text = match (op, e) {
        (_, Error::Network(_) | Error::RetryLater { .. }) => "Keine Verbindung",
        (Create, Error::Http { status: 400, message }) if message.contains("limit") => "Zu viele Ordner",
        (Create | Rename, Error::Http { status: 400, .. }) => "Name ist leer oder schon vergeben",
        (Favorite | MarkRead | MarkUnread, Error::NotFound) => "Chat nicht gefunden",
        (_, Error::NotFound) => "Ordner nicht gefunden",
        (Sort, _) => "Sortierung konnte nicht gespeichert werden",
        (Create, _) => "Ordner konnte nicht erstellt werden",
        (MarkUnread, Error::Http { status: 400, .. }) => "In diesem Chat gibt es nichts zu markieren",
        (Rename | Assign | Favorite | MarkRead | MarkUnread, _) => "Speichern fehlgeschlagen",
        (Delete, _) => "Löschen fehlgeschlagen",
        (Move, _) => "Verschieben fehlgeschlagen",
    };
    text.into()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn room(token: &str, fav: bool, tags: &[&str]) -> RoomView {
        RoomView {
            token: token.into(),
            name: token.to_uppercase(),
            description: String::new(),
            room_type: 2,
            unread_messages: 0,
            unread_mention: false,
            marked_unread: false,
            status: None,
            last_activity: 0,
            last_read_message: 0,
            last_common_read_message: 0,
            last_message: None,
            is_favorite: fav,
            is_agent: false,
            is_archived: false,
            read_only: false,
            can_react: true,
            can_chat: true,
            can_delete_others: false,
            has_call: false,
            notification_level: 0,
            is_important: false,
            avatar_version: String::new(),
            has_custom_avatar: false,
            is_moderator: false,
            can_leave: true,
            can_delete: false,
            is_public: false,
            tag_ids: tags.iter().map(|t| t.to_string()).collect(),
        }
    }

    fn typed(token: &str, room_type: u8, fav: bool) -> RoomView {
        RoomView { room_type, ..room(token, fav, &[]) }
    }

    fn tag(id: &str, kind: &str, name: &str, order: i64) -> ConversationTag {
        ConversationTag { id: id.into(), name: name.into(), sort_order: order, collapsed: false, kind: kind.into() }
    }

    /// Our own folders as the engine hands them over: in the server's order.
    fn own() -> Vec<ConversationTag> {
        vec![tag("3", "custom", "Arbeit", 1), tag("4", "custom", "Familie", 2)]
    }

    fn no_choice() -> HashMap<String, bool> {
        HashMap::new()
    }

    fn row(f: &[FolderView]) -> Vec<(&str, &str, &str, u32)> {
        f.iter().map(|f| (f.id.as_str(), f.kind.as_str(), f.name.as_str(), f.chats)).collect()
    }

    fn tokens(s: &SectionView) -> Vec<&str> {
        s.rooms.iter().map(|r| r.token.as_str()).collect()
    }

    fn parts(s: &[SectionView]) -> Vec<(&str, &str, Vec<&str>)> {
        s.iter().map(|s| (s.id.as_str(), s.title.as_str(), tokens(s))).collect()
    }

    #[test]
    fn the_row_and_who_is_where() {
        let mut archived = room("z", false, &["3"]);
        archived.is_archived = true;
        let mut work_dm = typed("k", 1, false);
        work_dm.tag_ids = vec!["3".into(), "4".into()];
        let rooms = vec![
            typed("fav", 1, true),
            typed("g", 2, false),
            typed("p", 3, false),
            typed("d", 1, false),
            typed("former", 5, false),
            typed("note", 6, false),
            typed("log", 4, false),
            work_dm,
            room("f", false, &["99"]), // a folder that is gone: only under "Alle Chats" and "Gruppen"
            archived,
        ];
        // As it comes: "Ungelesen" is a suggestion, "KI-Agenten" waits for an agent.
        let f = build_folders(&rooms, &own(), &no_choice(), false);
        assert_eq!(
            row(&f),
            [
                ("all", "all", "Alle Chats", 9),
                ("direct", "direct", "Direktchats", 6),
                ("groups", "groups", "Gruppen", 3),
                ("3", "custom", "Arbeit", 1),
                ("4", "custom", "Familie", 1),
            ]
        );
        assert!(f.iter().all(|f| f.enabled));
        let list = |folder: &str| build_rooms(rooms.clone(), &own(), folder, "", None, false);
        // In every folder the favourites come first; one part alone has no title.
        assert_eq!(
            parts(&list("all")),
            [("favorites", "Favoriten", vec!["fav"]), ("chats", "Chats", vec!["g", "p", "d", "former", "note", "log", "k", "f"])]
        );
        assert_eq!(parts(&list("direct")), [("favorites", "Favoriten", vec!["fav"]), ("chats", "Chats", vec!["d", "former", "note", "log", "k"])]);
        assert_eq!(parts(&list("groups")), [("chats", "", vec!["g", "p", "f"])]);
        assert_eq!(parts(&list("3")), [("chats", "", vec!["k"])]);
        // A folder that was deleted elsewhere shows everything, an empty one nothing.
        assert_eq!(list("77").iter().map(|s| s.rooms.len()).sum::<usize>(), 9);
        assert!(list("unread").is_empty());
        // Without own folders and with both kinds switched off there is only "Alle Chats".
        let off: HashMap<String, bool> = [("direct".to_string(), false), ("groups".to_string(), false)].into();
        assert_eq!(row(&build_folders(&rooms, &[], &off, false)), [("all", "all", "Alle Chats", 9)]);
    }

    fn sections(rooms: &[RoomView], builtin: &HashMap<String, bool>, collapsed: &[&str], active: Option<&str>) -> Vec<SectionView> {
        let collapsed: Vec<String> = collapsed.iter().map(|c| c.to_string()).collect();
        build_sections(rooms.to_vec(), &own(), builtin, &collapsed, "", active, false)
    }

    #[test]
    fn the_sections_of_the_compact_view() {
        let mut archived = room("z", false, &["3"]);
        archived.is_archived = true;
        let mut work_dm = typed("k", 1, false);
        work_dm.tag_ids = vec!["3".into(), "4".into()];
        let mut fav_work = typed("fw", 2, true);
        fav_work.tag_ids = vec!["3".into()];
        let mut agent = typed("bot", 1, false);
        agent.is_agent = true;
        let rooms = vec![
            typed("fav", 1, true),
            fav_work,
            typed("g", 2, false),
            typed("d", 1, false),
            agent,
            work_dm,
            room("f", false, &["99"]), // a folder that is gone: under "Gruppen"
            archived,
        ];
        // A favourite and a chat of an own folder are not repeated under the kinds.
        assert_eq!(
            parts(&sections(&rooms, &no_choice(), &[], None)),
            [
                ("favorites", "Favoriten", vec!["fav", "fw"]),
                ("agents", "KI-Agenten", vec!["bot"]),
                ("3", "Arbeit", vec!["fw", "k"]),
                ("4", "Familie", vec!["k"]),
                ("groups", "Gruppen", vec!["g", "f"]),
                ("direct", "Direktchats", vec!["d"]),
            ]
        );
        // A kind that is switched off has no section: its chats stand under "Chats", an
        // agent without "KI-Agenten" is a direct chat. "Ungelesen" never is a section.
        let off: HashMap<String, bool> = [("groups".to_string(), false), ("agents".to_string(), false), ("unread".to_string(), true)].into();
        assert_eq!(
            parts(&sections(&rooms, &off, &[], None)),
            [
                ("favorites", "Favoriten", vec!["fav", "fw"]),
                ("3", "Arbeit", vec!["fw", "k"]),
                ("4", "Familie", vec!["k"]),
                ("direct", "Direktchats", vec!["d", "bot"]),
                ("chats", "Chats", vec!["g", "f"]),
            ]
        );
        // One section alone has no title and is never collapsed.
        let one = build_sections(vec![typed("g", 2, false)], &[], &no_choice(), &["groups".to_string()], "", None, false);
        assert_eq!(parts(&one), [("groups", "", vec!["g"])]);
        assert!(!one[0].collapsed);
        // By name in every section.
        let mut a = typed("a", 2, false);
        a.name = "Zebra".into();
        let mut b = typed("b", 2, false);
        b.name = "apfel".into();
        let sorted = build_sections(vec![a, b, typed("d", 1, false)], &[], &no_choice(), &[], "", None, true);
        assert_eq!(parts(&sorted), [("groups", "Gruppen", vec!["b", "a"]), ("direct", "Direktchats", vec!["d"])]);
    }

    #[test]
    fn a_collapsed_section_keeps_what_is_new() {
        let mut unread = typed("new", 2, false);
        unread.unread_messages = 2;
        let mut muted = typed("off", 2, false);
        muted.unread_messages = 5;
        muted.notification_level = 3;
        let mut call = typed("call", 2, false);
        call.has_call = true;
        let rooms = vec![unread, muted, call, typed("open", 2, false), typed("quiet", 2, false), typed("d", 1, false)];
        let s = sections(&rooms, &no_choice(), &["groups"], Some("open"));
        assert_eq!(parts(&s), [("groups", "Gruppen", vec!["new", "call", "open"]), ("direct", "Direktchats", vec!["d"])]);
        assert_eq!((s[0].collapsed, s[0].total, s[0].has_unread), (true, 5, true));
        assert_eq!((s[1].collapsed, s[1].total, s[1].has_unread), (false, 1, false));
        // A chat on "Aus" is not shown, but "Alle als gelesen markieren" is offered for it.
        let mut muted = typed("off", 2, false);
        muted.unread_messages = 1;
        muted.notification_level = 3;
        let s = sections(&[muted, typed("d", 1, false)], &no_choice(), &["groups"], None);
        assert_eq!((tokens(&s[0]), s[0].has_unread), (vec![], true));
        // Nothing new and nothing open: only the head is left.
        let s = sections(&[typed("g", 2, false), typed("d", 1, false)], &no_choice(), &["groups"], None);
        assert_eq!(parts(&s), [("groups", "Gruppen", vec![]), ("direct", "Direktchats", vec!["d"])]);
        // A search looks in all chats; nothing is collapsed.
        let mut archived = typed("garten", 2, false);
        archived.is_archived = true;
        let found = build_sections(vec![typed("g", 2, false), archived], &[], &no_choice(), &["groups".to_string(), "chats".to_string()], "G", None, false);
        assert_eq!(parts(&found), [("chats", "", vec!["g"]), ("archived", "Archiviert", vec!["garten"])]);
        assert!(found.iter().all(|s| !s.collapsed));
    }

    #[test]
    fn suggestions_and_the_settings_page() {
        let rooms = vec![typed("d", 1, false), typed("g", 2, false)];
        let on: HashMap<String, bool> = [("unread".to_string(), true), ("groups".to_string(), false)].into();
        let f = build_folders(&rooms, &own(), &on, false);
        assert_eq!(f.iter().map(|f| f.id.as_str()).collect::<Vec<_>>(), ["all", "unread", "direct", "3", "4"]);
        // The page lists every folder; what is switched off is a suggestion with its hint.
        let page = build_folders(&rooms, &own(), &on, true);
        assert_eq!(
            page.iter().map(|f| (f.id.as_str(), f.enabled)).collect::<Vec<_>>(),
            [("all", true), ("unread", true), ("direct", true), ("groups", false), ("agents", true), ("3", true), ("4", true)]
        );
        assert_eq!(page[3].hint, "Nur Gruppenchats");
        assert_eq!(page[5].hint, "");
    }

    #[test]
    fn agents_have_their_own_folder() {
        let agent = |token: &str, fav: bool, tags: &[&str]| RoomView { room_type: 1, is_agent: true, ..room(token, fav, tags) };
        let mut busy = agent("kiki", false, &[]);
        busy.unread_messages = 2;
        let rooms = vec![agent("favbot", true, &[]), busy, agent("workbot", false, &["3"]), typed("d", 1, false), typed("g", 2, false)];
        let f = build_folders(&rooms, &own(), &no_choice(), false);
        assert_eq!(f.iter().map(|f| (f.id.as_str(), f.chats, f.unread)).collect::<Vec<_>>()[..4], [("all", 5, 2), ("direct", 1, 0), ("groups", 1, 0), ("agents", 3, 2)]);
        // A folder that fills itself: an agent is also in its own folders, never under "Direktchats".
        let list = |folder: &str| build_rooms(rooms.clone(), &own(), folder, "", None, false);
        assert_eq!(parts(&list("agents")), [("favorites", "Favoriten", vec!["favbot"]), ("chats", "Chats", vec!["kiki", "workbot"])]);
        assert_eq!(parts(&list("3")), [("chats", "", vec!["workbot"])]);
        assert_eq!(parts(&list("direct")), [("chats", "", vec!["d"])]);
        // Switched off it is gone, and without an agent it is not in the row either.
        let off: HashMap<String, bool> = [("agents".to_string(), false)].into();
        assert!(build_folders(&rooms, &own(), &off, false).iter().all(|f| f.id != FOLDER_AGENTS));
        assert!(build_folders(&[typed("d", 1, false)], &own(), &no_choice(), false).iter().all(|f| f.id != FOLDER_AGENTS));
    }

    #[test]
    fn the_number_at_a_folder() {
        let mut unread = room("u", false, &["3"]);
        unread.unread_messages = 2;
        let mut mention = room("m", false, &["3"]);
        (mention.unread_messages, mention.unread_mention, mention.notification_level) = (3, true, 2);
        // "Nur Erwähnungen" without a mention counts (in grey when alone), "Aus" never.
        let mut quiet = room("q", false, &["4"]);
        (quiet.unread_messages, quiet.notification_level) = (5, 2);
        let mut muted = room("off", false, &["4"]);
        (muted.unread_messages, muted.unread_mention, muted.notification_level) = (7, true, 3);
        let mut call = room("k", false, &["3"]);
        call.has_call = true;
        let mut archived = room("z", false, &["3"]);
        (archived.unread_messages, archived.is_archived) = (9, true);
        let rooms = vec![room("x", false, &["3"]), unread, mention, quiet, muted, call, archived, typed("d", 1, false)];
        let on: HashMap<String, bool> = [("unread".to_string(), true)].into();
        let f = build_folders(&rooms, &own(), &on, false);
        let numbers = |id: &str| {
            let f = f.iter().find(|f| f.id == id).unwrap();
            (f.unread, f.unread_quiet, f.unread_mention, f.has_call)
        };
        // "Alle Chats" has a number too.
        assert_eq!(numbers("all"), (10, false, true, true));
        assert_eq!(numbers("groups"), (10, false, true, true));
        assert_eq!(numbers("3"), (5, false, true, true));
        // Only a quiet and a muted chat: the quiet one in grey, the muted one not at all.
        assert_eq!(numbers("4"), (5, true, false, false));
        assert_eq!(numbers("direct"), (0, true, false, false));
        // "Ungelesen" lists the muted chat, but does not count it.
        assert_eq!((f[1].id.as_str(), f[1].chats), ("unread", 4));
        assert_eq!(numbers("unread"), (10, false, true, false));
    }

    #[test]
    fn unread_keeps_the_open_chat() {
        let mut unread = room("u", false, &[]);
        unread.unread_messages = 1;
        let rooms = vec![room("read", false, &[]), unread, room("other", false, &[])];
        let list = |active: Option<&str>| build_rooms(rooms.clone(), &[], FOLDER_UNREAD, "", active, false);
        assert_eq!(parts(&list(None)), [("chats", "", vec!["u"])]);
        // The chat that was just read stays until another one is opened.
        assert_eq!(parts(&list(Some("read"))), [("chats", "", vec!["read", "u"])]);
        // The row does not count it.
        let on: HashMap<String, bool> = [("unread".to_string(), true)].into();
        assert_eq!(build_folders(&rooms, &[], &on, false)[1].chats, 1);
    }

    #[test]
    fn a_search_looks_in_all_chats() {
        let mut archived = room("zelt", false, &[]);
        archived.is_archived = true;
        let rooms = vec![room("zebra", true, &[]), room("b", false, &["3"]), typed("zoo", 1, false), archived];
        // Whatever folder is chosen, and without regard to case.
        for folder in ["all", "3", "groups", "unread"] {
            let found = build_rooms(rooms.clone(), &own(), folder, " Z", None, false);
            assert_eq!(parts(&found), [("chats", "", vec!["zebra", "zoo"]), ("archived", "Archiviert", vec!["zelt"])], "{folder}");
        }
        let found = build_rooms(rooms.clone(), &own(), "all", "zelt", None, false);
        assert_eq!(parts(&found), [("archived", "Archiviert", vec!["zelt"])]);
        assert!(build_rooms(rooms, &own(), "all", "nichts", None, false).is_empty());
    }

    #[test]
    fn alphabetical_in_every_part() {
        let named = |token: &str, name: &str, activity: i64, fav: bool, tags: &[&str]| RoomView {
            name: name.into(),
            last_activity: activity,
            ..room(token, fav, tags)
        };
        // As the engine hands them over: favorites first, then by activity.
        let rooms = vec![
            named("z", "Zeltlager", 9, true, &[]),
            named("a", "anna", 1, true, &[]),
            named("o", "Övelgönne", 8, false, &["3"]),
            named("u", "Ulm", 7, false, &["3"]),
            named("e2", "Élan", 6, false, &[]),
            named("b", "Berta", 5, false, &[]),
            named("e1", "elan", 2, false, &[]),
        ];
        let by_activity = build_rooms(rooms.clone(), &own(), "all", "", None, false);
        assert_eq!(tokens(&by_activity[0]), ["z", "a"]);
        assert_eq!(tokens(&by_activity[1]), ["o", "u", "e2", "b", "e1"]);
        // Case and accents do not count; equal names by activity.
        let s = build_rooms(rooms.clone(), &own(), "all", "", None, true);
        assert_eq!(parts(&s), [("favorites", "Favoriten", vec!["a", "z"]), ("chats", "Chats", vec!["b", "e2", "e1", "o", "u"])]);
        assert_eq!(tokens(&build_rooms(rooms.clone(), &own(), "3", "", None, true)[0]), ["o", "u"]);
        // Also in a search.
        let s = build_rooms(rooms, &own(), "all", "l", None, true);
        assert_eq!(s.iter().flat_map(tokens).collect::<Vec<_>>(), ["e2", "e1", "o", "u", "z"]);
    }

    #[test]
    fn changes_only_for_differing_rooms() {
        let rooms = vec![room("a", false, &["3"]), room("b", false, &["4"]), room("c", false, &["3", "4"])];
        let mut ch = tag_changes(&rooms, "3", &["b".into(), "c".into()]);
        ch.sort();
        assert_eq!(ch, [("a".to_string(), vec![]), ("b".to_string(), vec!["4".to_string(), "3".to_string()])]);
    }

    #[test]
    fn tags_parse_and_errors() {
        let t: Vec<ConversationTag> =
            serde_json::from_str(r#"[{"id":"7","name":"Arbeit","sortOrder":1,"collapsed":true,"type":"custom"},{"id":8,"name":"x","type":"other"}]"#)
                .unwrap();
        assert_eq!(t[0].kind, "custom");
        assert_eq!(t[1].id, "8");
        let r: crate::models::Room = serde_json::from_str(r#"{"id":1,"token":"t","type":2,"name":"n","displayName":"N","tagIds":["3",4]}"#).unwrap();
        assert_eq!(r.tag_ids, ["3", "4"]);
        let limit = Error::Http { status: 400, message: r#"{"ocs":{"data":{"error":"limit"}}}"#.into() };
        assert_eq!(folder_error_text(FolderOp::Create, &limit), "Zu viele Ordner");
        let name = Error::Http { status: 400, message: r#"{"ocs":{"data":{"error":"name"}}}"#.into() };
        assert_eq!(folder_error_text(FolderOp::Rename, &name), "Name ist leer oder schon vergeben");
        assert_eq!(folder_error_text(FolderOp::Delete, &Error::NotFound), "Ordner nicht gefunden");
    }
}
