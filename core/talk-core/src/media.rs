//! What was shared in a conversation (docs/media.md): images, files, audio, links and
//! recorded calls.
//!
//! Talk keeps lists of shared items by kind; links come from the search index. A recorded
//! call is one entry, put together by file name like in the chat ([`crate::call::cards`]),
//! also from the user's own recordings that nobody else has.

use std::collections::{BTreeMap, HashMap};
use std::sync::Mutex;

use serde::Serialize;

use crate::call::cards::{self, Content, FileKind, RECORDING};
use crate::call::{CallTexts, mime_of};
use crate::engine::Engine;
use crate::error::{Error, Result};
use crate::models::{ChatMessage, FileAttachment};

const PAGE: u32 = 60;
/// Pages with nothing to show are skipped, but not forever in one call.
const EMPTY_PAGES: usize = 5;
/// Recorded calls are few: their list comes as a whole, up to this many pages.
const RECORDING_PAGES: usize = 10;
const RECORDING_HITS: usize = 1000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum MediaTab {
    /// Images and videos.
    Media,
    Files,
    /// Voice messages and audio files.
    Audio,
    Links,
    /// Recorded calls.
    Recordings,
}

impl MediaTab {
    pub fn parse(name: &str) -> Option<Self> {
        Some(match name {
            "media" => Self::Media,
            "files" => Self::Files,
            "audio" => Self::Audio,
            "links" => Self::Links,
            "recordings" => Self::Recordings,
            _ => return None,
        })
    }

    /// Talk's lists behind it.
    fn kinds(self) -> &'static [&'static str] {
        match self {
            Self::Media => &["media"],
            Self::Files => &["file"],
            Self::Audio => &["voice", "audio"],
            Self::Links | Self::Recordings => &[],
        }
    }
}

/// One entry of the overview.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaItem {
    /// Stays the same; a recorded call is asked for by it (`media_call_texts`).
    pub key: String,
    /// "Im Chat anzeigen" leads there. 0: not in the chat (an own recording).
    pub message_id: i64,
    /// Unix seconds, for the headings and the order.
    pub timestamp: i64,
    pub author: String,
    pub is_own: bool,
    /// Image, video, file or audio; the recording of a call.
    pub attachment: Option<FileAttachment>,
    /// The caption, the words around a link (may be empty), or the transcript of a voice message.
    pub text: String,
    /// Only for links.
    pub url: String,
    /// Only for recorded calls.
    pub call: Option<MediaCall>,
    /// Own messages behind it: deleting them takes it out of the chat.
    pub own_ids: Vec<i64>,
}

/// A recorded call in the overview.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaCall {
    /// "Anruf · 32 Min. · 4 Personen", or "Anruf".
    pub title: String,
    /// "7.12.2026, 22:15" (may be empty).
    pub recorded: String,
    /// The same for the headings: "2026-12-07T22:15:19" on the server's clock, to be read
    /// as local time. Empty: take the entry's `timestamp`.
    pub started: String,
    /// Markdown. Empty: ask `media_call_texts` when `has_summary`.
    pub summary: String,
    pub has_summary: bool,
    pub has_transcript: bool,
    /// The recording itself is not in the chat, only the user has it ("Nur du"):
    /// `share_own_recording` posts it.
    pub private: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaPage {
    /// Newest first.
    pub items: Vec<MediaItem>,
    /// Pass it on for the next page; `None` at the end.
    pub cursor: Option<i64>,
    /// Older entries may be missing: the history is still being fetched, or too long for
    /// the index (links only).
    pub incomplete: bool,
}

/// For the info page of a conversation.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaSummary {
    /// The newest images and videos.
    pub recent: Vec<MediaItem>,
    /// Show the tab for recorded calls.
    pub has_recordings: bool,
}

/// A recorded call while its parts are put together.
#[derive(Debug, Clone, Default)]
struct Call {
    item: MediaItem,
    /// What of it is in the chat, also as a bot's text.
    in_chat: Vec<FileKind>,
    summary: Option<FileAttachment>,
    transcript: Option<FileAttachment>,
    /// Messages with a text whose file is not known yet.
    unknown: Vec<i64>,
    /// The user's own files, to post them.
    own: Vec<(FileKind, FileAttachment)>,
}

/// The recorded calls as they were listed last, by conversation and file name.
#[derive(Default)]
pub(crate) struct MediaCalls(Mutex<HashMap<String, BTreeMap<String, Call>>>);

impl MediaCalls {
    fn get(&self, token: &str, key: &str) -> Option<Call> {
        self.0.lock().unwrap().get(token)?.get(key).cloned()
    }

    pub fn clear(&self) {
        self.0.lock().unwrap().clear();
    }
}

impl Call {
    fn new(base: &str) -> Self {
        let started = cards::stamp(base).map(|(d, t)| format!("{d}T{}", t.replace('-', ":"))).unwrap_or_default();
        let call = MediaCall { title: "Anruf".into(), recorded: cards::recorded_at(base), started, ..Default::default() };
        Self { item: MediaItem { key: base.to_string(), call: Some(call), ..Default::default() }, ..Default::default() }
    }

    fn view(&mut self) -> &mut MediaCall {
        self.item.call.get_or_insert_default()
    }

    /// A message about the call. The first one says where and when.
    fn seen(&mut self, id: i64, timestamp: i64, author: &str, own: bool) {
        // Own as soon as one part is: a bot may have posted the summary before.
        self.item.is_own = own || (self.item.message_id != 0 && self.item.is_own);
        if self.item.message_id == 0 || id < self.item.message_id {
            self.item.message_id = id;
            self.item.timestamp = timestamp;
            self.item.author = author.to_string();
        }
        if own && !self.item.own_ids.contains(&id) {
            self.item.own_ids.push(id);
        }
    }

    fn add(&mut self, m: &ChatMessage, p: cards::Part) {
        self.seen(m.id, m.timestamp, &m.actor_display_name, p.own);
        self.in_chat.push(match p.content {
            Content::Recording(_) => FileKind::Recording,
            Content::Transcript(_) => FileKind::Transcript,
            Content::SummaryFile(_) | Content::SummaryText(_) => FileKind::Summary,
        });
        match p.content {
            Content::Recording(f) => {
                self.item.attachment = Some(f);
            }
            Content::Transcript(f) => {
                self.view().has_transcript = true;
                self.transcript = Some(f);
            }
            Content::SummaryFile(f) => {
                self.view().has_summary = true;
                self.summary = Some(f);
            }
            Content::SummaryText(text) => {
                self.view().has_summary = true;
                self.view().summary = text;
            }
        }
    }

    /// One of the user's own files.
    fn add_own(&mut self, kind: FileKind, f: FileAttachment, modified: i64) {
        if self.item.message_id == 0 {
            self.item.timestamp = self.item.timestamp.max(modified);
            self.item.is_own = true;
        }
        match kind {
            FileKind::Recording => {
                self.item.attachment.get_or_insert_with(|| f.clone());
            }
            FileKind::Transcript => {
                self.view().has_transcript = true;
                self.transcript.get_or_insert_with(|| f.clone());
            }
            FileKind::Summary => {
                self.view().has_summary = true;
                self.summary.get_or_insert_with(|| f.clone());
            }
        }
        self.own.push((kind, f));
    }
}

/// The links in a text, each once, without the punctuation after them.
fn links(text: &str) -> Vec<&str> {
    let mut out: Vec<&str> = Vec::new();
    let mut from = 0;
    while let Some(at) = text[from..].find("http").map(|i| from + i) {
        from = at + 4;
        let rest = &text[at..];
        let Some(scheme) = ["https://", "http://"].into_iter().find(|s| rest.starts_with(s)) else { continue };
        let end = rest.find(|c: char| c.is_whitespace() || matches!(c, '<' | '>' | '"' | '`' | '„' | '“' | '”')).unwrap_or(rest.len());
        let mut url = &rest[..end];
        // [text](url) in Markdown ends at the bracket that was open before it.
        if text[..at].ends_with("](") {
            let mut open = 0;
            let close = url.find(|c| {
                open += i32::from(c == '(') - i32::from(c == ')');
                open < 0
            });
            url = &url[..close.unwrap_or(url.len())];
        }
        loop {
            let unopened = url.ends_with(')') && url.matches(')').count() > url.matches('(').count();
            match url.strip_suffix(['.', ',', ';', ':', '!', '?', '\'', '*', '_', ']', '}', '|', '…']) {
                Some(shorter) => url = shorter,
                None if unopened => url = &url[..url.len() - 1],
                None => break,
            }
        }
        from = at + url.len().max(4);
        if url.len() > scheme.len() && !out.contains(&url) {
            out.push(url);
        }
    }
    out
}

/// The message around `url` as one line: without it, and Markdown links as their label.
fn around(text: &str, url: &str) -> String {
    let mut text = text.to_string();
    for link in links(&text).into_iter().map(str::to_string).collect::<Vec<_>>() {
        text = text.replace(&format!("]({link})"), "\u{1}");
    }
    while let Some(end) = text.find('\u{1}') {
        let label = text[..end].rfind('[').map_or(end, |open| {
            text.remove(open);
            end - 1
        });
        text.remove(label);
    }
    text.replace(url, "").split_whitespace().collect::<Vec<_>>().join(" ")
}

impl Engine {
    /// The newest images of a conversation and which tabs its overview has.
    pub async fn media_summary(&self, token: &str) -> Result<MediaSummary> {
        let mut kinds = self.guard(self.client.shared_overview(token, 8).await)?;
        let recent = kinds.remove("media").unwrap_or_default();
        let has_recordings = kinds.get("recording").is_some_and(|r| !r.is_empty())
            || !self.recording_hits(token, 1).is_empty()
            || !self.own_recordings(token).await.is_empty();
        Ok(MediaSummary { recent: recent.iter().filter_map(|m| self.media_item(m)).collect(), has_recordings })
    }

    /// One page of a tab, from `cursor` of the page before.
    pub async fn media_page(&self, token: &str, tab: MediaTab, cursor: Option<i64>) -> Result<MediaPage> {
        match tab {
            MediaTab::Links => Ok(self.link_page(token, cursor)),
            MediaTab::Recordings => self.recording_page(token).await,
            _ => self.shared_page(token, tab.kinds(), cursor).await,
        }
    }

    /// Several lists as one. Where one list ends its page, the others may know more below:
    /// the page reaches only as far down as all of them.
    async fn shared_page(&self, token: &str, kinds: &[&str], mut cursor: Option<i64>) -> Result<MediaPage> {
        let mut page = MediaPage::default();
        for _ in 0..EMPTY_PAGES {
            let asked = kinds.iter().map(|kind| self.client.shared_items(token, kind, cursor, PAGE));
            let mut lists = Vec::new();
            for list in futures_util::future::join_all(asked).await {
                lists.push(self.guard(list)?);
            }
            let floor = lists.iter().filter_map(|l| l.last_given).max().filter(|f| cursor.is_none_or(|c| *f < c));
            let mut messages: Vec<ChatMessage> = lists.into_iter().flat_map(|l| l.messages).collect();
            messages.retain(|m| floor.is_none_or(|f| m.id >= f));
            messages.sort_by_key(|m| std::cmp::Reverse(m.id));
            page.items.extend(messages.iter().filter_map(|m| self.media_item(m)));
            page.cursor = floor;
            cursor = floor;
            if floor.is_none() || !page.items.is_empty() {
                break;
            }
        }
        Ok(page)
    }

    /// `None`: nothing to show, or part of a recorded call.
    fn media_item(&self, m: &ChatMessage) -> Option<MediaItem> {
        if m.is_deleted() || cards::part(m, false).is_some() {
            return None;
        }
        let file = m.attachment()?;
        let is_own = self.is_own(&m.actor_type, &m.actor_id);
        let spoken = file.voice_message.then(|| self.transcripts.view(&m.token, m.id)).flatten();
        Some(MediaItem {
            key: m.id.to_string(),
            message_id: m.id,
            timestamp: m.timestamp,
            author: m.actor_display_name.clone(),
            is_own,
            text: spoken.map_or_else(|| m.caption_text(), |t| t.line().to_string()),
            attachment: Some(file),
            own_ids: if is_own { vec![m.id] } else { Vec::new() },
            ..Default::default()
        })
    }

    fn link_page(&self, token: &str, cursor: Option<i64>) -> MediaPage {
        let found = self.search.containing(token, "://", cursor, PAGE as usize, now());
        let full = found.len() == PAGE as usize;
        let status = self.search_messages("", Some(token), 0);
        let mut page = MediaPage {
            cursor: found.last().map(|f| f.id).filter(|_| full),
            incomplete: !status.complete,
            ..Default::default()
        };
        for f in found {
            let is_own = self.is_own(&f.actor_type, &f.actor_id);
            for (n, url) in links(&f.text).into_iter().enumerate() {
                page.items.push(MediaItem {
                    key: format!("{}-{n}", f.id),
                    message_id: self.shown_id(token, f.id),
                    timestamp: f.ts,
                    author: f.actor.clone(),
                    is_own,
                    text: around(&f.text, url),
                    url: url.to_string(),
                    ..Default::default()
                });
            }
        }
        page
    }

    // --- recorded calls ------------------------------------------------------------------

    /// Messages that name a recording: files shared without the type of one, and the
    /// summary a bot wrote. Talk's list of recordings has neither.
    fn recording_hits(&self, token: &str, limit: usize) -> Vec<crate::search::Found> {
        let found = self.search.containing(token, RECORDING, None, RECORDING_HITS, now());
        let named = |text: &str| {
            let (base, _) = cards::split_name(text);
            base.starts_with(RECORDING) && cards::stamp(base).is_some()
        };
        let summary = |f: &crate::search::Found| f.actor_type == "bots" && f.text.starts_with('📞');
        found.into_iter().filter(|f| named(&f.text) || summary(f)).take(limit).collect()
    }

    /// The user's own recordings of this conversation, shared or not: file and time.
    async fn own_recordings(&self, token: &str) -> Vec<(FileAttachment, i64)> {
        let list = async {
            self.ensure_user().await?;
            let folder = format!("{}/Recording/{token}", self.attachment_folder().await?.trim_end_matches('/'));
            let files = self.guard(self.client.list_folder(&self.user_id(), &folder).await)?;
            Ok::<_, Error>((folder, files))
        };
        match list.await {
            Ok((folder, files)) => files
                .into_iter()
                .filter(|f| cards::stamp(cards::split_name(&f.name).0).is_some())
                .map(|f| {
                    let path = format!("{}/{}", folder.trim_start_matches('/'), f.name);
                    let mimetype = mime_of(&f.name).to_string();
                    let link = format!("{}/index.php/f/{}", self.client.account().server, f.id);
                    (FileAttachment { id: f.id, name: f.name, path, mimetype, size: f.size, link, ..Default::default() }, f.modified)
                })
                .collect(),
            Err(e) => {
                tracing::warn!("own recordings: {e}");
                Vec::new()
            }
        }
    }

    async fn recording_page(&self, token: &str) -> Result<MediaPage> {
        let mut calls: BTreeMap<String, Call> = BTreeMap::new();
        let mut add = |m: &ChatMessage| {
            let Some(p) = cards::part(m, self.is_own(&m.actor_type, &m.actor_id)) else { return false };
            calls.entry(p.base.clone()).or_insert_with_key(|b| Call::new(b)).add(m, p);
            true
        };
        let (mut cursor, mut known) = (None, Vec::new());
        for _ in 0..RECORDING_PAGES {
            let list = self.guard(self.client.shared_items(token, "recording", cursor, 200).await)?;
            for m in &list.messages {
                add(m);
                known.push(m.id);
            }
            match list.last_given.filter(|id| cursor.is_none_or(|c| *id < c)) {
                Some(id) => cursor = Some(id),
                None => break,
            }
        }
        let mut bare = Vec::new();
        for f in self.recording_hits(token, RECORDING_HITS) {
            if known.contains(&f.id) || self.cache.message(token, f.id).is_some_and(|m| add(&m)) {
                continue;
            }
            bare.push(f);
        }
        for f in bare {
            let own = self.is_own(&f.actor_type, &f.actor_id);
            if f.actor_type == "bots" {
                // The index has the text, which is all there is to it.
                let m = ChatMessage {
                    id: f.id,
                    token: token.to_string(),
                    actor_type: f.actor_type,
                    actor_display_name: f.actor,
                    timestamp: f.ts,
                    message: f.text,
                    ..Default::default()
                };
                if let Some(p) = cards::part(&m, false) {
                    calls.entry(p.base.clone()).or_insert_with_key(|b| Call::new(b)).add(&m, p);
                }
                continue;
            }
            let (base, kind) = cards::split_name(&f.text);
            let call = calls.entry(base.to_string()).or_insert_with_key(|b| Call::new(b));
            call.seen(f.id, f.ts, &f.actor, own);
            match kind {
                FileKind::Recording => {}
                FileKind::Transcript => call.view().has_transcript = true,
                FileKind::Summary => call.view().has_summary = true,
            }
            call.in_chat.push(kind);
            call.unknown.push(f.id);
        }
        for (f, modified) in self.own_recordings(token).await {
            let (base, kind) = cards::split_name(&f.name);
            calls.entry(base.to_string()).or_insert_with_key(|b| Call::new(b)).add_own(kind, f.clone(), modified);
        }
        for call in calls.values_mut() {
            call.view().private =
                !call.in_chat.contains(&FileKind::Recording) && call.own.iter().any(|(kind, _)| *kind == FileKind::Recording);
            let id = call.item.message_id;
            if id > 0 {
                call.item.message_id = self.shown_id(token, id);
                if let Some(card) = self.cards.view(token, call.item.message_id) {
                    call.view().title = card.title;
                }
            }
        }
        let mut items: Vec<MediaItem> = calls.values().map(|c| c.item.clone()).collect();
        // By the start of the call: a recording may be shared days later.
        let start = |i: &MediaItem| (i.call.as_ref().map(|c| c.started.clone()), i.timestamp);
        items.sort_by_key(|i| std::cmp::Reverse(start(i)));
        self.media_calls.0.lock().unwrap().insert(token.to_string(), calls);
        Ok(MediaPage { items, ..Default::default() })
    }

    async fn media_call(&self, token: &str, key: &str) -> Result<Call> {
        if let Some(call) = self.media_calls.get(token, key) {
            return Ok(call);
        }
        self.recording_page(token).await?;
        self.media_calls.get(token, key).ok_or(Error::NotFound)
    }

    /// The same call with the files of messages that only the index knew.
    async fn whole_call(&self, token: &str, key: &str) -> Result<Call> {
        let mut call = self.media_call(token, key).await?;
        if call.unknown.is_empty() {
            return Ok(call);
        }
        for id in std::mem::take(&mut call.unknown) {
            let batch = self.guard(self.client.message_context(token, id, 1).await)?;
            if let Some(m) = batch.messages.iter().find(|m| m.id == id)
                && let Some(p) = cards::part(m, self.is_own(&m.actor_type, &m.actor_id)).filter(|p| p.base == key)
            {
                call.add(m, p);
            }
        }
        if let Some(calls) = self.media_calls.0.lock().unwrap().get_mut(token) {
            calls.insert(key.to_string(), call.clone());
        }
        Ok(call)
    }

    /// Summary and transcript of a recorded call in the overview (`key` of its entry).
    pub async fn media_call_texts(&self, token: &str, key: &str) -> Result<CallTexts> {
        let mut call = self.whole_call(token, key).await?;
        let known = std::mem::take(&mut call.view().summary);
        Ok(CallTexts {
            summary: match &call.summary {
                Some(f) if known.is_empty() => self.text_file(f).await?,
                _ => known,
            },
            transcript: match &call.transcript {
                Some(f) => self.text_file(f).await?,
                None => String::new(),
            },
        })
    }

    /// The recording of a call in the overview whose entry came without `attachment`.
    pub async fn media_call_recording(&self, token: &str, key: &str) -> Result<Option<FileAttachment>> {
        Ok(self.whole_call(token, key).await?.item.attachment)
    }

    /// Posts an own recording that was kept, with transcript and summary unless they are
    /// in the chat, without notifying anybody.
    pub async fn share_own_recording(&self, token: &str, key: &str) -> Result<()> {
        let Call { mut own, in_chat, .. } = self.media_call(token, key).await?;
        own.retain(|(kind, _)| !in_chat.contains(kind));
        if own.is_empty() {
            return Err(Error::NotFound);
        }
        let shared = self.post_own_recording(token, key, own).await;
        self.media_calls.0.lock().unwrap().remove(token);
        shared
    }
}

fn now() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testing::{Reply, engine, param, serve};
    use serde_json::{Value, json};

    #[test]
    fn links_in_a_text() {
        assert_eq!(links("Schau: https://a.example/x?y=1. Und (http://b.example/)!"), ["https://a.example/x?y=1", "http://b.example/"]);
        assert_eq!(links("[Seite](https://a.example/w_(x)), **https://b.example**"), ["https://a.example/w_(x)", "https://b.example"]);
        assert_eq!(links("https://a.example/b_(c) und nochmal https://a.example/b_(c)"), ["https://a.example/b_(c)"]);
        assert!(links("http ist kein Link, https:// auch nicht, ftp://x auch nicht").is_empty());
        assert_eq!(links("„https://ä.example/ü“"), ["https://ä.example/ü"]);
        let text = "Plan: https://a.example/p\nund die [Liste](https://b.example/w_(x)).";
        assert_eq!(around(text, "https://a.example/p"), "Plan: und die Liste.");
        assert_eq!(around(text, "https://b.example/w_(x)"), "Plan: https://a.example/p und die Liste.");
        assert_eq!(around("https://a.example", "https://a.example"), "");
    }

    fn file(id: i64, kind: &str, name: &str) -> Value {
        json!({
            "id": id, "token": "t", "actorType": "users", "actorId": "anna", "actorDisplayName": "Anna",
            "timestamp": id, "message": "{file}", "messageType": kind,
            "messageParameters": {"file": {"type": "file", "id": id.to_string(), "name": name, "path": format!("Talk/{name}")}},
        })
    }

    /// Like Talk: an object by message id, `[]` when empty, the lowest id in the header.
    fn list(path: &str, items: &[Value], size: usize) -> Reply {
        let before = param(path, "lastKnownMessageId").and_then(|b| b.parse::<i64>().ok()).filter(|b| *b > 0).unwrap_or(i64::MAX);
        let page: Vec<&Value> = items.iter().filter(|m| m["id"].as_i64().unwrap() < before).take(size).collect();
        let Some(last) = page.last() else { return Reply::ocs(json!([])) };
        let data = page.iter().map(|m| (m["id"].to_string(), (*m).clone())).collect::<serde_json::Map<_, _>>();
        Reply::ocs(Value::Object(data)).header("X-Chat-Last-Given", last["id"].as_i64().unwrap())
    }

    #[tokio::test]
    async fn two_lists_make_one_without_gaps() {
        let server = serve(|path| {
            let voice: Vec<Value> = [100, 90, 80, 10].iter().map(|id| file(*id, "voice-message", "v.mp3")).collect();
            let audio: Vec<Value> = [95, 50, 40, 30, 20].iter().map(|id| file(*id, "comment", "a.mp3")).collect();
            match param(path, "objectType").as_deref() {
                Some("voice") => list(path, &voice, 2),
                Some("audio") => list(path, &audio, 2),
                _ => Reply::status(404),
            }
        });
        let e = engine(&server, None);
        let (mut ids, mut cursor) = (Vec::new(), None);
        loop {
            let page = e.media_page("t", MediaTab::Audio, cursor).await.unwrap();
            ids.extend(page.items.iter().map(|i| i.message_id));
            cursor = page.cursor;
            if cursor.is_none() {
                break;
            }
        }
        assert_eq!(ids, [100, 95, 90, 80, 50, 40, 30, 20, 10]);
    }

    #[tokio::test]
    async fn recordings_are_no_files() {
        let server = serve(|path| {
            let files = [file(9, "comment", "Recording 2026-12-07 22-15-19.md"), file(8, "comment", "Plan.pdf")];
            let recordings = [
                file(7, "record-audio", "Recording 2026-12-07 22-15-19.ogg"),
                file(3, "record-audio", "Recording 2026-12-01 10-00-00 - summary.md"),
                file(2, "record-audio", "Recording 2026-12-01 10-00-00.ogg"),
            ];
            match param(path, "objectType").as_deref() {
                Some("file") => list(path, &files, 1),
                Some("recording") => list(path, &recordings, 2),
                _ => Reply::status(404),
            }
        });
        let e = engine(&server, None);
        let page = e.media_page("t", MediaTab::Files, None).await.unwrap();
        assert_eq!(page.items.iter().map(|i| i.message_id).collect::<Vec<_>>(), [8], "a page without anything to show is skipped");
        let page = e.media_page("t", MediaTab::Recordings, None).await.unwrap();
        assert_eq!(page.items.len(), 2);
        assert_eq!(page.items[0].call.as_ref().unwrap().recorded, "7.12.2026, 22:15");
        let older = page.items[1].call.as_ref().unwrap();
        assert!(older.has_summary && !older.has_transcript && !older.private);
        assert_eq!(page.items[1].message_id, 2);
    }
}
