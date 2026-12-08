//! Transcripts of voice messages (docs/transcripts.md).
//!
//! A transcription bot answers a voice message with its text, for a longer one first with
//! a summary and then, as a reply to that summary, with the text. Both belong to the voice
//! message: the chat shows them in its bubble and hides the bot's messages. Any other
//! reply of a bot stays a message of its own.
//!
//! Without a bot the user can ask the server's speech recognition (`core:audio2text`); the
//! result stays on this device.
//!
//! The links are kept apart from the message cache: a voice message and its transcript may
//! be on different pages, and the conversation list needs them without opening the chat.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::Mutex;
use std::sync::atomic::Ordering;
use std::time::Duration;

use serde::{Deserialize, Serialize};

use crate::call::CallTexts;
use crate::call::cards;
use crate::engine::{Engine, Event, MessagePreview, MessageView, ReplyPreview, preview_text};
use crate::error::{Error, Result};
use crate::models::{ChatMessage, FileAttachment, Room as TalkRoom};

/// How long the server may take for a transcript, and how often to ask.
const TRANSCRIBE_TIMEOUT: Duration = Duration::from_secs(180);
const TRANSCRIBE_POLL: Duration = Duration::from_secs(2);
/// Texts of a recording are small; anything else under that name is not read.
const TEXT_LIMIT: i64 = 4 * 1024 * 1024;

/// What a message of a transcription bot holds.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum Part {
    Text,
    Summary,
    Failed,
}

/// The transcript of a voice message, as its bubble shows it.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TranscriptView {
    /// The whole text; empty when only a summary or a failure came.
    pub text: String,
    /// Markdown; empty for short messages.
    pub summary: String,
    /// Why there is no text (the bot's words); empty otherwise.
    pub failure: String,
}

impl TranscriptView {
    /// One line for the conversation list.
    pub(crate) fn line(&self) -> &str {
        if self.text.is_empty() { &self.summary } else { &self.text }
    }
}

/// One linked message. The id of one made on this device is the negative id of its voice
/// message, so it never meets a message of the server.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct Entry {
    pub id: i64,
    pub voice_id: i64,
    pub part: Part,
    pub text: String,
}

/// Emoji a bot starts with. `📄` is the text that follows a summary.
const NOTE: &str = "📝";
const PAGE: &str = "📄";
const WARNING: &str = "⚠";
/// Reference ids by which any bot can say the same without an emoji.
const REFERENCES: [(&str, Part); 3] = [
    ("voice-transcript-failed", Part::Failed),
    ("voice-transcript", Part::Text),
    ("voice-summary", Part::Summary),
];

/// The part and its bare text, when `m` looks like a transcription bot's message. Says
/// nothing yet about what it replies to.
pub(crate) fn part(m: &ChatMessage) -> Option<(Part, String)> {
    if m.actor_type != "bots" || m.is_system() || m.is_deleted() {
        return None;
    }
    let text = m.rendered_text();
    let text = text.trim();
    let marked = by_mark(text);
    // The reference id decides; what marks the text for other clients goes here too.
    if let Some((_, part)) = REFERENCES.iter().find(|(r, _)| m.reference_id.starts_with(r)) {
        return Some((*part, marked.map_or_else(|| text.to_string(), |(_, bare)| bare)));
    }
    marked
}

/// The same by the emoji a text starts with.
fn by_mark(text: &str) -> Option<(Part, String)> {
    let after = |mark: &str| {
        text.strip_prefix(mark).map(|rest| rest.trim_start_matches('\u{fe0f}').trim_start())
    };
    if let Some(rest) = after(WARNING) {
        return Some((Part::Failed, rest.to_string()));
    }
    if let Some(rest) = after(PAGE) {
        return Some((Part::Text, rest.to_string()));
    }
    let rest = after(NOTE)?;
    // "📝 **Zusammenfassung**" on a line of its own heads a summary.
    if let Some((head, body)) = rest.split_once('\n')
        && let Some(title) = head.trim().strip_prefix("**").and_then(|h| h.trim_end_matches(':').strip_suffix("**"))
        && !title.contains("**")
    {
        return Some((Part::Summary, body.trim().to_string()));
    }
    Some((Part::Text, rest.to_string()))
}

#[derive(Default)]
struct Room {
    /// By message id.
    entries: BTreeMap<i64, Entry>,
}

/// What a batch of messages changed.
#[derive(Debug, Default, PartialEq, Eq)]
pub(crate) struct Noted {
    /// New or changed links, to store.
    pub put: Vec<Entry>,
    /// Links that are over, to delete.
    pub gone: Vec<i64>,
    /// Voice messages whose transcript changed.
    pub voices: Vec<i64>,
}

#[derive(Default)]
pub(crate) struct Transcripts {
    rooms: Mutex<HashMap<String, Room>>,
}

impl Transcripts {
    pub fn new(stored: Vec<(String, Entry)>) -> Self {
        let mut rooms: HashMap<String, Room> = HashMap::new();
        for (token, e) in stored {
            rooms.entry(token).or_default().entries.insert(e.id, e);
        }
        Self { rooms: Mutex::new(rooms) }
    }

    /// Learns from messages (ascending or not, also new versions of old ones). `known`
    /// looks up a message that is not among them.
    pub fn note(&self, token: &str, messages: &[ChatMessage], known: impl Fn(i64) -> Option<ChatMessage>) -> Noted {
        let mut out = Noted::default();
        let mut sorted: Vec<&ChatMessage> = messages.iter().collect();
        // A summary comes before the text that replies to it.
        sorted.sort_by_key(|m| m.id);
        let mut rooms = self.rooms.lock().unwrap();
        for m in sorted {
            let voice_gone = m.is_deleted().then_some(m.id).or_else(|| {
                // Only a direct reply says what became of the voice message.
                let p = m.parent.as_deref().filter(|p| p.is_deleted())?;
                Some(p.id)
            });
            if let Some(id) = voice_gone
                && let Some(room) = rooms.get_mut(token)
            {
                let over: Vec<i64> =
                    room.entries.values().filter(|e| e.voice_id == id || e.id == id).map(|e| e.id).collect();
                for e in over {
                    if let Some(old) = room.entries.remove(&e) {
                        out.gone.push(e);
                        out.voices.push(old.voice_id);
                    }
                }
            }
            let Some((part, text)) = part(m) else { continue };
            let Some(parent) = m.parent.as_deref().filter(|p| !p.is_deleted()) else { continue };
            let voice_id = if parent.message_type == "voice-message" {
                Some(parent.id)
            } else if parent.actor_type == "bots" && parent.actor_id == m.actor_id {
                let linked = rooms.get(token).and_then(|r| r.entries.get(&parent.id)).map(|e| e.voice_id);
                linked.or_else(|| {
                    let voice = known(parent.id)?.parent?;
                    (voice.message_type == "voice-message").then_some(voice.id)
                })
            } else {
                None
            };
            let Some(voice_id) = voice_id else { continue };
            let entry = Entry { id: m.id, voice_id, part, text };
            let room = rooms.entry(token.to_string()).or_default();
            if room.entries.get(&m.id) != Some(&entry) {
                room.entries.insert(m.id, entry.clone());
                out.put.push(entry);
                out.voices.push(voice_id);
            }
        }
        out.voices.sort_unstable();
        out.voices.dedup();
        out
    }

    /// Keeps a transcript made for this device only.
    pub fn put_local(&self, token: &str, voice_id: i64, text: String) -> Entry {
        let entry = Entry { id: -voice_id, voice_id, part: Part::Text, text };
        let mut rooms = self.rooms.lock().unwrap();
        rooms.entry(token.to_string()).or_default().entries.insert(entry.id, entry.clone());
        entry
    }

    /// The voice message that `id` is the transcript of.
    pub fn voice_of(&self, token: &str, id: i64) -> Option<i64> {
        self.rooms.lock().unwrap().get(token)?.entries.get(&id).map(|e| e.voice_id)
    }

    pub fn is_attached(&self, token: &str, id: i64) -> bool {
        self.voice_of(token, id).is_some()
    }

    /// The messages that make up the transcript of a voice message.
    pub fn parts_of(&self, token: &str, voice_id: i64) -> Vec<i64> {
        let rooms = self.rooms.lock().unwrap();
        let Some(room) = rooms.get(token) else { return Vec::new() };
        room.entries.values().filter(|e| e.voice_id == voice_id && e.id > 0).map(|e| e.id).collect()
    }

    /// Attached messages above `id`, ascending.
    pub fn after(&self, token: &str, id: i64) -> Vec<i64> {
        let rooms = self.rooms.lock().unwrap();
        let Some(room) = rooms.get(token) else { return Vec::new() };
        room.entries.range(id.max(0) + 1..).map(|(id, _)| *id).collect()
    }

    pub fn view(&self, token: &str, voice_id: i64) -> Option<TranscriptView> {
        let rooms = self.rooms.lock().unwrap();
        let mut view = TranscriptView::default();
        // Ascending: what the bot says comes after, and so replaces, the local one.
        for e in rooms.get(token)?.entries.values().filter(|e| e.voice_id == voice_id) {
            match e.part {
                Part::Text => view.text = e.text.clone(),
                Part::Summary => view.summary = e.text.clone(),
                Part::Failed => view.failure = e.text.clone(),
            }
        }
        if !view.line().is_empty() {
            view.failure.clear();
        }
        (view != TranscriptView::default()).then_some(view)
    }

    /// The history was cleared. Returns what to delete.
    pub fn forget(&self, token: &str) -> Vec<i64> {
        self.rooms.lock().unwrap().remove(token).map(|r| r.entries.into_keys().collect()).unwrap_or_default()
    }

    pub fn clear(&self) {
        self.rooms.lock().unwrap().clear();
    }
}

/// A deleted message of a bot that answered a voice message or another bot message: a
/// transcript that went with its voice message. It leaves no "deleted" bubble behind.
pub(crate) fn is_leftover(m: &ChatMessage) -> bool {
    m.actor_type == "bots"
        && m.is_deleted()
        && m.parent
            .as_deref()
            .is_some_and(|p| p.message_type == "voice-message" || p.is_deleted() || p.actor_type == "bots")
}

/// The text in a file of a recording. Talk puts a blank line and a note about AI (in the
/// user's language) below what the AI wrote; when that was nothing, the note is no text.
fn file_text(raw: &str) -> String {
    let text = raw.trim();
    match raw.starts_with(['\r', '\n']) && !text.contains('\n') {
        true => String::new(),
        false => text.to_string(),
    }
}

/// A transcript whose voice message is gone: it answers a deleted message, or a summary
/// for which that is known (`returned`).
fn is_orphan(m: &ChatMessage, returned: impl Fn(i64) -> bool) -> bool {
    matches!(part(m), Some((Part::Text | Part::Summary, _)))
        && m.parent
            .as_deref()
            .is_some_and(|p| p.is_deleted() || (p.actor_type == "bots" && p.actor_id == m.actor_id && returned(p.id)))
}

/// German text for a failed [`Engine::transcribe`], for a short notice.
pub fn transcribe_error_text(e: &Error) -> String {
    match e {
        Error::Network(_) | Error::RetryLater { .. } => "Keine Verbindung – nicht transkribiert",
        Error::NotFound => "Nachricht nicht gefunden",
        _ => "Der Server konnte die Sprachnachricht nicht transkribieren",
    }
    .into()
}

impl Engine {
    /// Learns from messages of a chat, whatever brought them, which of them belong to
    /// another one. `updates`: new versions, which come without their quote.
    pub(crate) fn learn(&self, token: &str, messages: &[ChatMessage], updates: &[ChatMessage]) {
        if messages.iter().any(|m| m.system_message == "history_cleared") {
            self.cards.forget(token);
            let gone = self.transcripts.forget(token);
            if !gone.is_empty() {
                self.cache.put_transcripts(token, Vec::new(), gone);
            }
            return;
        }
        let mut all: Vec<ChatMessage> = messages.to_vec();
        for u in updates {
            let parent = u.parent.clone().or_else(|| {
                let known = messages.iter().find(|m| m.id == u.id).cloned();
                known.or_else(|| self.cache.message(token, u.id)).and_then(|m| m.parent)
            });
            all.retain(|m| m.id != u.id);
            all.push(ChatMessage { parent, ..u.clone() });
        }
        all.sort_by_key(|m| m.id);
        self.learn_all(token, &all);
        self.hide_running(token, &all);
    }

    /// The same for a page about to be shown (its messages are the current versions).
    pub(crate) fn learn_page(&self, messages: &[ChatMessage]) {
        if let Some(m) = messages.first() {
            self.learn_all(&m.token.clone(), messages);
        }
    }

    /// `all`: ascending or descending, each message once.
    fn learn_all(&self, token: &str, all: &[ChatMessage]) {
        let noted = self.transcripts.note(token, all, |id| self.cache.message(token, id));
        if !noted.put.is_empty() || !noted.gone.is_empty() {
            let put = noted.put.iter().filter_map(|e| Some((e.id, serde_json::to_string(e).ok()?))).collect();
            self.cache.put_transcripts(token, put, noted.gone.clone());
        }
        let mut changed = self.cards.note(token, all, |m| self.is_own(&m.actor_type, &m.actor_id));
        for card in changed.cards.clone() {
            if !self.cards.has_line(token, card)
                && let Some(line) = self.shown_above(token, card, all)
                && self.cards.absorb(token, card, &line)
            {
                changed.hidden.push(line.id);
            }
        }
        let orphans = self.note_returned(token, all, &noted, &changed);
        if noted == Noted::default() && changed == cards::Changed::default() && orphans.is_empty() {
            return;
        }

        let last_shown = self.state_room(token).and_then(|r| Some((r.last_message?.id, r.last_read_message)));
        if last_shown.is_some_and(|(last, _)| noted.voices.contains(&last)) {
            self.emit_rooms();
        }
        // New below the read marker: it must not count as unread.
        let read = last_shown.map_or(i64::MAX, |(_, read)| read);
        if noted.put.iter().map(|e| e.id).chain(changed.hidden.iter().copied()).chain(orphans).any(|id| id > read) {
            self.spawn_settle(token);
        }

        if !changed.cards.is_empty() {
            self.recordings_posted(token);
        }
        if self.chat_open(token) {
            let find = |id: i64| {
                let quoted = || all.iter().filter_map(|m| m.parent.as_deref()).find(|p| p.id == id).cloned();
                all.iter().find(|m| m.id == id).cloned().or_else(|| self.cache.message(token, id)).or_else(quoted)
            };
            let unlimited = self.edit_unlimited(token);
            let views = |ids: &mut dyn Iterator<Item = i64>| -> Vec<MessageView> {
                ids.filter_map(find).filter(|m| self.is_shown(m)).map(|m| self.view_in(&m, unlimited)).collect()
            };
            let messages = views(&mut noted.voices.iter().chain(&changed.cards).copied());
            if !messages.is_empty() {
                self.sink.emit(Event::MessagesUpdated { token: token.to_string(), messages });
            }
            let back: Vec<MessageView> = views(&mut noted.gone.iter().chain(&changed.back).copied())
                .into_iter()
                .filter(|v| v.kind != "deleted")
                .collect();
            if !back.is_empty() {
                self.sink.emit(Event::MessagesAdded { token: token.to_string(), messages: back });
            }
            let ids: Vec<i64> = noted.put.iter().map(|e| e.id).chain(changed.hidden).filter(|id| *id > 0).collect();
            if !ids.is_empty() {
                self.sink.emit(Event::MessagesRemoved { token: token.to_string(), ids });
            }
        }
    }

    /// Keeps track of messages that stand for themselves again (`MessageView::returned`).
    /// Returns transcripts newly seen whose voice message was gone before this device
    /// could link them.
    fn note_returned(&self, token: &str, all: &[ChatMessage], noted: &Noted, changed: &cards::Changed) -> Vec<i64> {
        let mut returned = self.returned.lock().unwrap();
        let ids = returned.entry(token.to_string()).or_default();
        ids.extend(noted.gone.iter().chain(&changed.back));
        for id in noted.put.iter().map(|e| e.id).chain(changed.hidden.iter().copied()) {
            ids.remove(&id);
        }
        let mut sorted: Vec<&ChatMessage> = all.iter().collect();
        // A summary comes before the text that replies to it.
        sorted.sort_by_key(|m| m.id);
        let mut orphans = Vec::new();
        for m in sorted {
            if m.is_deleted() {
                ids.remove(&m.id);
            } else if is_orphan(m, |id| ids.contains(&id)) && !self.transcripts.is_attached(token, m.id) && ids.insert(m.id) {
                orphans.push(m.id);
            }
        }
        orphans
    }

    /// A call ended in an open chat: what only said that it runs goes.
    fn hide_running(&self, token: &str, all: &[ChatMessage]) {
        let Some(end) = all.iter().filter(|m| cards::closes_call(m)).map(|m| m.id).max() else { return };
        if !self.chat_open(token) {
            return;
        }
        let (cached, _) = self.cache.messages(token, Some(end), 50);
        let ids: Vec<i64> = cached.iter().filter(|m| cards::tells_running(m)).map(|m| m.id).collect();
        if !ids.is_empty() {
            self.sink.emit(Event::MessagesRemoved { token: token.to_string(), ids });
        }
    }

    /// The message shown right above `id`.
    fn shown_above(&self, token: &str, id: i64, all: &[ChatMessage]) -> Option<ChatMessage> {
        let mut above: Vec<&ChatMessage> = all.iter().filter(|m| m.id < id).collect();
        above.sort_by_key(|m| std::cmp::Reverse(m.id));
        if let Some(m) = above.iter().find(|m| self.is_shown(m)) {
            return Some((*m).clone());
        }
        let below = above.last().map_or(id, |m| m.id);
        self.cache.messages(token, Some(below), 20).0.into_iter().rev().find(|m| self.is_shown(m))
    }

    /// The message that shows `id`: itself, its voice message or its call.
    pub fn shown_id(&self, token: &str, id: i64) -> i64 {
        self.transcripts.voice_of(token, id).or_else(|| self.cards.card_of(token, id)).unwrap_or(id)
    }

    /// The transcript of a voice message, also one whose link is not known yet.
    pub(crate) fn is_attached(&self, m: &ChatMessage) -> bool {
        self.transcripts.is_attached(&m.token, m.id)
            || (part(m).is_some() && m.parent.as_deref().is_some_and(|p| p.message_type == "voice-message"))
    }

    pub(crate) fn can_delete_others(&self, token: &str) -> bool {
        self.rooms().iter().any(|r| r.token == token && r.can_delete_others)
    }

    // --- unread ----------------------------------------------------------------------

    /// A conversation fresh from the server: it counts hidden messages as unread.
    pub(crate) fn without_attached(&self, mut room: TalkRoom) -> TalkRoom {
        if room.unread_messages == 0 {
            return room;
        }
        let read = room.last_read_message;
        let mut hidden: HashSet<i64> =
            self.transcripts.after(&room.token, read).into_iter().chain(self.cards.after(&room.token, read)).collect();
        // Shown, but nothing new either.
        hidden.extend(self.returned.lock().unwrap().get(&room.token).into_iter().flatten().filter(|id| **id > read));
        let last_unread = room
            .last_message
            .as_ref()
            .is_some_and(|m| m.id > read && !m.is_system() && !hidden.contains(&m.id) && !self.is_own(&m.actor_type, &m.actor_id));
        room.unread_messages = (room.unread_messages - hidden.len() as i64).max(i64::from(last_unread));
        if room.unread_messages == 0 {
            room.unread_mention = false;
            room.unread_mention_direct = false;
        }
        room
    }

    /// Chats whose unread messages may be transcripts nobody has linked yet. Each state of
    /// a chat is asked once.
    pub(crate) fn missing_transcripts(&self, rooms: &[TalkRoom]) -> Vec<String> {
        let mut asked = self.transcripts_asked.lock().unwrap();
        rooms
            .iter()
            .filter(|r| r.unread_messages > 1 && !r.is_archived)
            .filter_map(|r| {
                let last = r.last_message.as_ref()?;
                let state = (last.id, r.unread_messages);
                let new = (last.message_type == "voice-message" || part(last).is_some())
                    && asked.insert(r.token.clone(), state) != Some(state);
                new.then(|| r.token.clone())
            })
            .take(5)
            .collect()
    }

    /// The read marker for a chat read up to `id`: hidden messages right below belong to it.
    pub(crate) async fn read_through(&self, token: &str, id: i64) -> i64 {
        self.cache.flush().await;
        let (after, _) = self.cache.messages_after(token, id, 50);
        after.iter().take_while(|m| !self.is_shown(m)).last().map_or(id, |m| m.id)
    }

    /// Hidden messages came: read with what they belong to, else no longer counted.
    fn spawn_settle(&self, token: &str) {
        let Some(rt) = self.runtime.get().cloned().or_else(|| tokio::runtime::Handle::try_current().ok()) else { return };
        let (weak, token) = (self.weak_self(), token.to_string());
        rt.spawn(async move {
            // After whoever learned it has stored the messages.
            tokio::time::sleep(Duration::from_millis(300)).await;
            let Some(e) = weak.upgrade() else { return };
            let Some(read) = e.state_room(&token).map(|r| r.last_read_message) else { return };
            let through = e.read_through(&token, read).await;
            if through > read && e.guard(e.client.set_read_marker(&token, through).await).is_err() {
                return;
            }
            if let Ok(room) = e.guard(e.client.room(&token).await) {
                e.put_room(room);
            }
        });
    }

    // --- previews --------------------------------------------------------------------

    /// How the conversation list shows a message that is part of something else.
    pub(crate) fn linked_preview(&self, m: &ChatMessage) -> Option<MessagePreview> {
        let voice = match self.transcripts.voice_of(&m.token, m.id) {
            Some(id) => self.cache.message(&m.token, id)?,
            None if m.message_type == "voice-message" => m.clone(),
            None => {
                let text = cards::call_line(m).or_else(|| cards::part_line(m).map(str::to_string))?;
                return Some(MessagePreview {
                    author: String::new(),
                    text,
                    is_own: false,
                    is_system: true,
                    attachment: None,
                    location: None,
                });
            }
        };
        let transcript = self.transcripts.view(&voice.token, voice.id)?;
        Some(MessagePreview {
            author: voice.actor_display_name.clone(),
            text: preview_text(transcript.line()),
            is_own: self.is_own(&voice.actor_type, &voice.actor_id),
            is_system: false,
            attachment: voice.attachment(),
            location: None,
        })
    }

    /// The quote of a message that is hidden: it leads to the one that shows it.
    pub(crate) fn linked_quote(&self, token: &str, quoted: &ChatMessage) -> Option<ReplyPreview> {
        let id = self.shown_id(token, quoted.id);
        let is_voice = self.transcripts.is_attached(token, quoted.id);
        if !is_voice && self.cards.card_of(token, quoted.id).is_none() {
            return None;
        }
        let text = match part(quoted) {
            Some((_, text)) if is_voice => preview_text(&text),
            _ => cards::part_line(quoted).unwrap_or_default().to_string(),
        };
        Some(ReplyPreview {
            id,
            author: if is_voice { "Transkript" } else { "Anruf" }.into(),
            text,
            is_own: false,
            attachment: None,
            location: None,
        })
    }

    // --- texts -----------------------------------------------------------------------

    /// Asks once per start whether the server can transcribe.
    pub(crate) fn check_transcription(&self) {
        let weak = self.weak_self();
        tokio::spawn(async move {
            let Some(e) = weak.upgrade() else { return };
            if let Ok(can) = e.client.can_transcribe().await
                && e.can_transcribe.swap(can, Ordering::Relaxed) != can
            {
                e.cache.set_meta("can_transcribe", can.to_string());
            }
        });
    }

    /// "Transkribieren": lets the server turn a voice message into text. The result stays
    /// on this device and arrives as `MessagesUpdated` before this returns.
    pub async fn transcribe(&self, token: &str, message_id: i64) -> Result<()> {
        self.cache.flush().await;
        let voice = match self.cache.message(token, message_id) {
            Some(m) => m,
            None => {
                let batch = self.guard(self.client.message_context(token, message_id, 1).await)?;
                batch.messages.into_iter().find(|m| m.id == message_id).ok_or(Error::NotFound)?
            }
        };
        let file = voice.attachment().and_then(|f| f.id.parse().ok()).ok_or(Error::NotFound)?;
        let task = self.guard(self.client.schedule_transcription(file).await)?;
        let wait = async {
            loop {
                tokio::time::sleep(TRANSCRIBE_POLL).await;
                if let Some(text) = self.guard(self.client.transcription(task).await)? {
                    return Ok::<_, Error>(text);
                }
            }
        };
        let failed = || Error::Decode("no transcript".into());
        let text = tokio::time::timeout(TRANSCRIBE_TIMEOUT, wait).await.map_err(|_| failed())??;
        let text = text.filter(|t| !t.is_empty()).ok_or_else(failed)?;
        let entry = self.transcripts.put_local(token, message_id, text);
        if let Ok(json) = serde_json::to_string(&entry) {
            self.cache.put_transcripts(token, vec![(entry.id, json)], Vec::new());
        }
        let view = self.view(&voice);
        self.sink.emit(Event::MessagesUpdated { token: token.to_string(), messages: vec![view] });
        self.emit_rooms();
        Ok(())
    }

    /// Summary and transcript of a call in the chat, for its page (and for a card whose
    /// summary is only there as a file).
    pub async fn call_texts(&self, token: &str, message_id: i64) -> Result<CallTexts> {
        let (summary, transcript) = self.cards.files(token, message_id);
        let known = self.cards.view(token, message_id).map(|c| c.summary).unwrap_or_default();
        Ok(CallTexts {
            summary: match summary {
                Some(f) if known.is_empty() => self.text_file(&f).await?,
                _ => known,
            },
            transcript: match transcript {
                Some(f) => self.text_file(&f).await?,
                None => String::new(),
            },
        })
    }

    pub(crate) async fn text_file(&self, f: &FileAttachment) -> Result<String> {
        if f.size > TEXT_LIMIT {
            return Err(Error::LocalFile(format!("{} is too large", f.name)));
        }
        let path = self.fetch_file(&f.path, f.size).await?;
        let data = tokio::fs::read(&path).await.map_err(|e| Error::LocalFile(format!("{path}: {e}")))?;
        Ok(file_text(&String::from_utf8_lossy(&data)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn msg(id: i64, actor: &str, kind: &str, text: &str, parent: Option<&ChatMessage>) -> ChatMessage {
        let actor_type = if actor == "bot" || actor == "other-bot" { "bots" } else { "users" };
        let mut m: ChatMessage = serde_json::from_value(json!({
            "id": id, "token": "t", "actorType": actor_type, "actorId": actor, "actorDisplayName": actor,
            "timestamp": id, "message": text, "messageType": kind,
        }))
        .unwrap();
        m.parent = parent.map(|p| Box::new(ChatMessage { parent: None, ..p.clone() }));
        m
    }

    fn long() -> [ChatMessage; 3] {
        let voice = msg(1, "anna", "voice-message", "{file}", None);
        let summary = msg(2, "bot", "comment", "📝 **Zusammenfassung**\n- Treffen um 10\n- Essen", Some(&voice));
        let text = msg(3, "bot", "comment", "📄 Hallo zusammen", Some(&summary));
        [voice, summary, text]
    }

    #[test]
    fn a_short_and_a_long_transcript() {
        let t = Transcripts::default();
        let voice = msg(1, "anna", "voice-message", "{file}", None);
        let short = msg(2, "bot", "comment", "📝 Hallo, eins, zwei.", Some(&voice));
        assert_eq!(t.note("t", &[voice, short], |_| None).voices, [1]);
        assert_eq!(t.view("t", 1).unwrap().text, "Hallo, eins, zwei.");

        let t = Transcripts::default();
        t.note("t", &long(), |_| None);
        let v = t.view("t", 1).unwrap();
        assert_eq!((v.text.as_str(), v.summary.as_str()), ("Hallo zusammen", "- Treffen um 10\n- Essen"));
        assert_eq!(t.parts_of("t", 1), [2, 3]);
        assert_eq!(t.after("t", 2), [3]);
        // The same again changes nothing.
        assert_eq!(t.note("t", &long(), |_| None), Noted::default());
    }

    #[test]
    fn the_text_finds_its_voice_message_through_the_cache() {
        let [_, summary, text] = long();
        let t = Transcripts::default();
        assert_eq!(t.note("t", std::slice::from_ref(&text), |_| None), Noted::default());
        t.note("t", &[text], |id| (id == 2).then(|| summary.clone()));
        assert_eq!(t.voice_of("t", 3), Some(1));
    }

    #[test]
    fn other_replies_stay_messages() {
        let voice = msg(1, "anna", "voice-message", "{file}", None);
        let question = msg(5, "anna", "comment", "Was steht an?", None);
        let t = Transcripts::default();
        let batch = [
            msg(2, "bot", "comment", "Gern, ich kümmere mich darum.", Some(&voice)),
            msg(3, "berta", "comment", "📝 notiert", Some(&voice)),
            msg(4, "bot", "comment", "📝 Protokoll", None),
            msg(6, "bot", "comment", "📝 Protokoll", Some(&question)),
        ];
        assert_eq!(t.note("t", &batch, |_| None), Noted::default());
        // Another bot answering the summary is not its text.
        let [_, summary, _] = long();
        t.note("t", &[summary.clone(), msg(9, "other-bot", "comment", "📄 x", Some(&summary))], |_| None);
        assert!(t.is_attached("t", 2) && !t.is_attached("t", 9));
    }

    #[test]
    fn any_bot_can_use_a_reference_id() {
        let voice = msg(1, "anna", "voice-message", "{file}", None);
        let mut m = msg(2, "other-bot", "comment", "Plain words", Some(&voice));
        m.reference_id = "voice-transcript-4711".into();
        assert_eq!(part(&m), Some((Part::Text, "Plain words".into())));
        m.reference_id = "voice-transcript-failed".into();
        assert_eq!(part(&m).unwrap().0, Part::Failed);
        m.reference_id = "voice-summary".into();
        assert_eq!(part(&m).unwrap().0, Part::Summary);
        // With the emoji for other clients on top.
        m.message = "📝 **Zusammenfassung**\n- Eins".into();
        assert_eq!(part(&m), Some((Part::Summary, "- Eins".into())));
        m.reference_id = "voice-transcript:1".into();
        m.message = "📄 Eins und zwei".into();
        assert_eq!(part(&m), Some((Part::Text, "Eins und zwei".into())));
    }

    #[test]
    fn a_failure_shows_until_there_is_a_text() {
        let voice = msg(1, "anna", "voice-message", "{file}", None);
        let t = Transcripts::default();
        t.note("t", &[msg(2, "bot", "comment", "⚠️ Nicht lesbar", Some(&voice))], |_| None);
        assert_eq!(t.view("t", 1).unwrap().failure, "Nicht lesbar");
        t.put_local("t", 1, "Doch lesbar".into());
        let v = t.view("t", 1).unwrap();
        assert_eq!((v.text.as_str(), v.failure.as_str()), ("Doch lesbar", ""));
        // Not a message of the server.
        assert_eq!(t.parts_of("t", 1), [2]);
        assert_eq!(t.after("t", 0), [2]);
    }

    #[test]
    fn a_deleted_voice_message_lets_go_of_its_transcript() {
        let t = Transcripts::default();
        let [voice, summary, _] = long();
        t.note("t", &long(), |_| None);
        let deleted = ChatMessage { message_type: "comment_deleted".into(), ..voice };
        let n = t.note("t", std::slice::from_ref(&deleted), |_| None);
        assert_eq!((n.gone, n.voices), (vec![2, 3], vec![1]));
        assert!(!t.is_attached("t", 2));
        // Loaded afresh, the reply itself tells that its voice message is gone.
        let reply = ChatMessage { parent: Some(Box::new(deleted)), ..summary };
        assert_eq!(t.note("t", &[reply], |_| None), Noted::default());
    }

    #[test]
    fn a_note_alone_is_no_text() {
        assert_eq!(file_text("\n\nSummary is AI generated and may contain mistakes\n"), "");
        assert_eq!(file_text("Hallo\n\nHinweis\n"), "Hallo\n\nHinweis");
        assert_eq!(file_text("\nHallo\n\nHinweis\n"), "Hallo\n\nHinweis");
        assert_eq!(file_text("Nur eine Zeile"), "Nur eine Zeile");
    }

    #[test]
    fn a_deleted_transcript_leaves_nothing() {
        let t = Transcripts::default();
        let [voice, summary, text] = long();
        t.note("t", &[voice.clone(), summary.clone(), text.clone()], |_| None);
        let gone = ChatMessage { message_type: "comment_deleted".into(), ..text };
        assert_eq!(t.note("t", std::slice::from_ref(&gone), |_| None).gone, [3]);
        assert!(is_leftover(&gone));
        assert!(!is_leftover(&summary) && !is_leftover(&ChatMessage { message_type: "comment_deleted".into(), ..voice }));
    }
}
