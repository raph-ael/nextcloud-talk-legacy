//! Calls in the chat (docs/calls.md „Anruf im Chat“).
//!
//! A call is one line: the messages about its start go once it is over. What was recorded
//! and posted belongs together by its file name (`Recording 2026-12-07 22-15-19` with
//! `.ogg`, `.md` and ` - summary.md`), whether a person shared the files or a bot posted
//! the summary as text. The first of these messages becomes the card, the others are
//! hidden. Only what the chat holds is bundled, nothing is stored.

use std::collections::{BTreeMap, HashMap};
use std::sync::Mutex;

use serde::Serialize;

use crate::models::{ChatMessage, FileAttachment};

/// Parts that come later than this after the one before start a card of their own:
/// nobody would see a change far up in the chat.
const TOGETHER_S: i64 = 3600;

/// System messages that end a call; the line that stays.
const CLOSING: &[&str] = &["call_ended", "call_ended_everyone", "call_missed", "call_tried"];
/// What is only worth a line while the call runs.
const RUNNING: &[&str] = &[
    "call_started",
    "recording_started",
    "recording_stopped",
    "audio_recording_started",
    "audio_recording_stopped",
];

/// What was recorded in a call and posted to the chat.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CallCard {
    /// "Anruf · 32 Min. · 4 Personen", or "Anruf" when its line stands elsewhere.
    pub title: String,
    /// When the recording started, "7.12.2026, 22:15", as the server's clock has it.
    /// Empty when the file name does not say.
    pub recorded: String,
    /// Markdown from a bot's message. Empty: ask `call_texts` when `has_summary`.
    pub summary: String,
    pub has_summary: bool,
    pub has_transcript: bool,
    /// The recording itself (audio or video).
    pub recording: Option<FileAttachment>,
    /// The user's own messages in the card: deleting them takes them back.
    pub own_ids: Vec<i64>,
}

/// The texts of a card, for its page.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CallTexts {
    /// Markdown.
    pub summary: String,
    pub transcript: String,
}

#[derive(Debug, Clone, PartialEq)]
pub(crate) enum Content {
    Recording(FileAttachment),
    Transcript(FileAttachment),
    SummaryFile(FileAttachment),
    SummaryText(String),
}

#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Part {
    /// The file name without ending: what belongs together.
    pub base: String,
    pub timestamp: i64,
    pub own: bool,
    pub content: Content,
}

/// `… 2026-12-07 22-15-19` at the end of `name`, as (date, time).
pub(crate) fn stamp(name: &str) -> Option<(&str, &str)> {
    let tail = name.get(name.len().checked_sub(19)?..)?;
    let fits = tail.bytes().zip("dddd-dd-dd dd-dd-dd".bytes()).all(|(c, p)| match p {
        b'd' => c.is_ascii_digit(),
        p => c == p,
    });
    fits.then(|| tail.split_at(10)).map(|(d, t)| (d, &t[1..]))
}

/// "7.12.2026, 22:15"
pub(crate) fn recorded_at(base: &str) -> String {
    let Some((d, t)) = stamp(base) else { return String::new() };
    let n = |s: &str| s.trim_start_matches('0').to_string();
    format!("{}.{}.{}, {}:{}", n(&d[8..]), n(&d[5..7]), &d[..4], &t[..2], &t[3..5])
}

/// What a file of a recording is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum FileKind {
    Recording,
    Transcript,
    Summary,
}

/// A recording's file name without what tells its files apart.
pub(crate) fn split_name(name: &str) -> (&str, FileKind) {
    if let Some(base) = name.strip_suffix(" - summary.md") {
        (base, FileKind::Summary)
    } else if let Some(base) = name.strip_suffix(".md") {
        (base, FileKind::Transcript)
    } else {
        (name.rsplit_once('.').map_or(name, |(base, _)| base), FileKind::Recording)
    }
}

pub(crate) const RECORDING: &str = "Recording ";
/// `call-summary:<file name without ending>` as reference id says the same for any bot.
const REFERENCE: &str = "call-summary:";

/// The recording a text speaks of.
fn mentioned(text: &str) -> Option<&str> {
    text.match_indices(RECORDING).find_map(|(i, _)| {
        let base = text.get(i..i + RECORDING.len() + 19)?;
        stamp(base).map(|_| base)
    })
}

pub(crate) fn part(m: &ChatMessage, own: bool) -> Option<Part> {
    if m.is_system() || m.is_deleted() || m.id <= 0 {
        return None;
    }
    let part = |base: &str, content| Some(Part { base: base.to_string(), timestamp: m.timestamp, own, content });
    if let Some(file) = m.attachment() {
        // With a caption or as an answer somebody says something about it.
        if m.parent.is_some() || m.message.trim() != "{file}" {
            return None;
        }
        let name = file.name.clone();
        let (base, kind) = split_name(&name);
        // Shared by hand it has no type of its own, but still its name.
        if !m.message_type.starts_with("record-") && !(base.starts_with(RECORDING) && stamp(base).is_some()) {
            return None;
        }
        return part(
            base,
            match kind {
                FileKind::Recording => Content::Recording(file),
                FileKind::Transcript => Content::Transcript(file),
                FileKind::Summary => Content::SummaryFile(file),
            },
        );
    }
    if m.actor_type != "bots" {
        return None;
    }
    let text = m.rendered_text();
    let marked = text.starts_with('📞');
    let base = match m.reference_id.strip_prefix(REFERENCE) {
        Some(base) if !marked => return part(base, Content::SummaryText(text.trim().to_string())),
        Some(base) => base.to_string(),
        None if marked => mentioned(&text)?.to_string(),
        None => return None,
    };
    // The heading and the pointer to the file say what the card shows anyway.
    let mut blocks: Vec<&str> = text.split("\n\n").skip(1).collect();
    if blocks.last().is_some_and(|b| b.contains(&base)) {
        blocks.pop();
    }
    let body = blocks.join("\n\n").trim().to_string();
    if body.is_empty() {
        return None;
    }
    part(&base, Content::SummaryText(body))
}

/// "Anruf · 32 Min. · 4 Personen" for the message that ends a call.
pub(crate) fn call_line(m: &ChatMessage) -> Option<String> {
    if !matches!(m.system_message.as_str(), "call_ended" | "call_ended_everyone") {
        return None;
    }
    // The duration stands only in the text, at its end and in any language: "(Dauer 1:02:03)".
    let text = &m.message;
    let end = text.rfind(|c: char| c.is_ascii_digit())? + 1;
    let start = text[..end].rfind(|c: char| !c.is_ascii_digit() && c != ':').map_or(0, |i| {
        i + text[i..].chars().next().map_or(1, char::len_utf8)
    });
    let mut fields = text[start..end].split(':').map(|f| f.parse::<i64>().ok());
    if !text[start..end].contains(':') {
        return None;
    }
    let seconds = fields.try_fold(0, |sum, f| Some(sum * 60 + f?))?;
    let duration = match seconds {
        s if s < 60 => format!("{s} Sek."),
        s if s < 3600 => format!("{} Min.", (s + 30) / 60),
        s => format!("{} Std. {} Min.", s / 3600, s % 3600 / 60),
    };
    // Named people, and "3 weitere" or "2 Gäste" as the only other numbers.
    let named = m.message_parameters.keys().filter(|k| k.starts_with("user")).count() as i64;
    let mut bare = text[..start].to_string();
    for key in m.message_parameters.keys() {
        bare = bare.replace(&format!("{{{key}}}"), "");
    }
    let others: i64 = bare.split(|c: char| !c.is_ascii_digit()).filter_map(|n| n.parse::<i64>().ok()).sum();
    let ended_by = i64::from(m.system_message == "call_ended_everyone" && m.actor_type == "users");
    Some(match named + others {
        0 => format!("Anruf · {duration}"),
        n if n + ended_by < 2 => format!("Anruf · {duration}"),
        n => format!("Anruf · {duration} · {} Personen", n + ended_by),
    })
}

pub(crate) fn closes_call(m: &ChatMessage) -> bool {
    CLOSING.contains(&m.system_message.as_str())
}

pub(crate) fn tells_running(m: &ChatMessage) -> bool {
    RUNNING.contains(&m.system_message.as_str())
}

/// One line for a message that belongs to a card, for the conversation list.
pub(crate) fn part_line(m: &ChatMessage) -> Option<&'static str> {
    Some(match part(m, false)?.content {
        Content::Recording(_) => "Aufnahme des Anrufs",
        Content::Transcript(_) => "Transkript des Anrufs",
        Content::SummaryFile(_) | Content::SummaryText(_) => "Zusammenfassung des Anrufs",
    })
}

#[derive(Default)]
struct Room {
    parts: BTreeMap<i64, Part>,
    /// Which message shows a part: itself, or the first of its card.
    anchors: HashMap<i64, i64>,
    /// The line of the call right above a card, by the card's message: (id, its text).
    lines: HashMap<i64, (i64, String)>,
    /// The newest known end of a call.
    closed: i64,
}

impl Room {
    fn arrange(&mut self) {
        let mut last: HashMap<&str, (i64, i64)> = HashMap::new();
        self.anchors.clear();
        for (id, p) in &self.parts {
            let anchor = match last.get(p.base.as_str()) {
                Some((anchor, t)) if p.timestamp - t <= TOGETHER_S => *anchor,
                _ => *id,
            };
            last.insert(&p.base, (anchor, p.timestamp));
            self.anchors.insert(*id, anchor);
        }
        let anchors = &self.anchors;
        self.lines.retain(|id, _| anchors.get(id) == Some(id));
    }

    fn hidden(&self) -> Vec<i64> {
        let parts = self.anchors.iter().filter(|(id, anchor)| id != anchor).map(|(id, _)| *id);
        parts.chain(self.lines.values().map(|(id, _)| *id)).collect()
    }
}

#[derive(Default)]
pub(crate) struct Cards {
    rooms: Mutex<HashMap<String, Room>>,
}

/// What a batch of messages changed.
#[derive(Debug, Default, PartialEq, Eq)]
pub(crate) struct Changed {
    /// Cards that look different or are new.
    pub cards: Vec<i64>,
    /// Messages that a card shows from now on.
    pub hidden: Vec<i64>,
    /// Messages that stand for themselves again.
    pub back: Vec<i64>,
}

impl Cards {
    /// Learns from messages, also from new versions of old ones.
    pub fn note(&self, token: &str, messages: &[ChatMessage], own: impl Fn(&ChatMessage) -> bool) -> Changed {
        let mut rooms = self.rooms.lock().unwrap();
        let room = rooms.entry(token.to_string()).or_default();
        let (before, mut touched) = (room.hidden(), Vec::new());
        for m in messages {
            if closes_call(m) {
                room.closed = room.closed.max(m.id);
            }
            let new = part(m, own(m));
            if room.parts.get(&m.id) == new.as_ref() {
                continue;
            }
            // Its card, before and after.
            touched.extend(room.anchors.get(&m.id).copied());
            touched.push(m.id);
            match new {
                Some(p) => room.parts.insert(m.id, p),
                None => room.parts.remove(&m.id),
            };
        }
        if touched.is_empty() {
            return Changed::default();
        }
        room.arrange();
        let after = room.hidden();
        let mut cards: Vec<i64> = touched.iter().filter_map(|id| room.anchors.get(id).copied()).collect();
        cards.sort_unstable();
        cards.dedup();
        Changed {
            cards,
            hidden: after.iter().filter(|id| !before.contains(id)).copied().collect(),
            back: before.into_iter().filter(|id| !after.contains(id)).collect(),
        }
    }

    /// The call line right above a card goes into its title.
    pub fn absorb(&self, token: &str, card: i64, line: &ChatMessage) -> bool {
        let Some(text) = call_line(line) else { return false };
        let mut rooms = self.rooms.lock().unwrap();
        let Some(room) = rooms.get_mut(token).filter(|r| r.anchors.get(&card) == Some(&card)) else { return false };
        room.lines.insert(card, (line.id, text)).is_none()
    }

    pub fn has_line(&self, token: &str, card: i64) -> bool {
        self.rooms.lock().unwrap().get(token).is_some_and(|r| r.lines.contains_key(&card))
    }

    /// Shown by a card, or only worth a line while its call ran.
    pub fn is_hidden(&self, m: &ChatMessage) -> bool {
        let rooms = self.rooms.lock().unwrap();
        let Some(room) = rooms.get(&m.token) else { return false };
        (tells_running(m) && m.id < room.closed)
            || room.anchors.get(&m.id).is_some_and(|a| *a != m.id)
            || (m.is_system() && room.lines.values().any(|(id, _)| *id == m.id))
    }

    /// Hidden messages above `id`: they count as unread on the server.
    pub fn after(&self, token: &str, id: i64) -> Vec<i64> {
        let rooms = self.rooms.lock().unwrap();
        let Some(room) = rooms.get(token) else { return Vec::new() };
        room.anchors.iter().filter(|(m, anchor)| m != anchor && **m > id).map(|(m, _)| *m).collect()
    }

    /// The card that shows the message.
    pub fn card_of(&self, token: &str, id: i64) -> Option<i64> {
        let rooms = self.rooms.lock().unwrap();
        let room = rooms.get(token)?;
        room.anchors.get(&id).copied().or_else(|| room.lines.iter().find(|(_, (l, _))| *l == id).map(|(c, _)| *c))
    }

    /// The card a message shows. It holds everything known about its recording, also
    /// what was posted in another card.
    pub fn view(&self, token: &str, id: i64) -> Option<CallCard> {
        let rooms = self.rooms.lock().unwrap();
        let room = rooms.get(token)?;
        if room.anchors.get(&id) != Some(&id) {
            return None;
        }
        let base = &room.parts.get(&id)?.base;
        let mut card = CallCard {
            title: room.lines.get(&id).map_or_else(|| "Anruf".to_string(), |(_, text)| text.clone()),
            recorded: recorded_at(base),
            ..Default::default()
        };
        for (part_id, p) in room.parts.iter().filter(|(_, p)| p.base == *base) {
            match &p.content {
                Content::Recording(f) => card.recording = Some(f.clone()),
                Content::Transcript(_) => card.has_transcript = true,
                Content::SummaryFile(_) => card.has_summary = true,
                Content::SummaryText(t) => {
                    card.has_summary = true;
                    card.summary = t.clone();
                }
            }
            if p.own && room.anchors.get(part_id) == Some(&id) {
                card.own_ids.push(*part_id);
            }
        }
        Some(card)
    }

    /// The files behind the texts of a card: (summary, transcript).
    pub fn files(&self, token: &str, id: i64) -> (Option<FileAttachment>, Option<FileAttachment>) {
        let rooms = self.rooms.lock().unwrap();
        let (mut summary, mut transcript) = (None, None);
        if let Some(room) = rooms.get(token)
            && let Some(base) = room.parts.get(&id).map(|p| &p.base)
        {
            for p in room.parts.values().filter(|p| p.base == *base) {
                match &p.content {
                    Content::Transcript(f) => transcript = Some(f.clone()),
                    Content::SummaryFile(f) => summary = Some(f.clone()),
                    _ => {}
                }
            }
        }
        (summary, transcript)
    }

    /// Which texts of a recording are in the chat: (transcript, summary).
    pub fn posted_texts(&self, token: &str, base: &str) -> (bool, bool) {
        let rooms = self.rooms.lock().unwrap();
        let Some(room) = rooms.get(token) else { return (false, false) };
        room.parts.values().filter(|p| p.base == base).fold((false, false), |(t, s), p| match p.content {
            Content::Transcript(_) => (true, s),
            Content::SummaryFile(_) | Content::SummaryText(_) => (t, true),
            Content::Recording(_) => (t, s),
        })
    }

    pub fn forget(&self, token: &str) {
        self.rooms.lock().unwrap().remove(token);
    }

    pub fn clear(&self) {
        self.rooms.lock().unwrap().clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const BASE: &str = "Recording 2026-12-07 22-15-19";

    fn file(id: i64, t: i64, kind: &str, name: &str) -> ChatMessage {
        serde_json::from_value(json!({
            "id": id, "token": "t", "actorType": "users", "actorId": "anna", "actorDisplayName": "Anna",
            "timestamp": t, "message": "{file}", "messageType": kind,
            "messageParameters": {"file": {"type": "file", "id": id.to_string(), "name": name, "path": format!("Talk/{name}")}},
        }))
        .unwrap()
    }

    fn bot(id: i64, t: i64) -> ChatMessage {
        serde_json::from_value(json!({
            "id": id, "token": "t", "actorType": "bots", "actorId": "b", "actorDisplayName": "b", "timestamp": t,
            "messageType": "comment",
            "message": format!("📞 **Anruf-Zusammenfassung** (Aufnahme vom 07.12.2026, 22:15)\n\n## Thema\nGerät\n\n## Beschluss\n* Los\n\n_Volles Transkript: Datei „{BASE}.md“ (folgt im Chat)._"),
        }))
        .unwrap()
    }

    fn system(id: i64, kind: &str, text: &str, params: serde_json::Value) -> ChatMessage {
        serde_json::from_value(json!({
            "id": id, "token": "t", "actorType": "users", "actorId": "anna", "actorDisplayName": "Anna", "timestamp": id,
            "message": text, "messageType": "system", "systemMessage": kind, "messageParameters": params,
        }))
        .unwrap()
    }

    #[test]
    fn a_call_is_one_line() {
        let line = |kind: &str, text: &str, users: usize| {
            let params: serde_json::Map<_, _> =
                (1..=users).map(|i| (format!("user{i}"), json!({"type": "user", "name": "X 9"}))).collect();
            call_line(&system(1, kind, text, params.into()))
        };
        assert_eq!(line("call_ended", "Anruf beendet (Dauer 0:45)", 0).unwrap(), "Anruf · 45 Sek.");
        assert_eq!(line("call_ended", "Call with {user1} and {user2} ended (Duration 31:40)", 2).unwrap(), "Anruf · 32 Min. · 2 Personen");
        assert_eq!(
            line("call_ended", "Anruf mit {user1}, {user2}, {user3}, {user4} und 3 weiteren beendet (Dauer 1:02:03)", 4).unwrap(),
            "Anruf · 1 Std. 2 Min. · 7 Personen"
        );
        assert_eq!(line("call_ended_everyone", "{actor} hat den Anruf mit {user1} beendet (Dauer 2:00)", 1).unwrap(), "Anruf · 2 Min. · 2 Personen");
        assert_eq!(line("call_ended", "Anruf beendet", 0), None);
        assert_eq!(line("call_missed", "Verpasst (Dauer 0:45)", 0), None);
    }

    #[test]
    fn a_bot_summary_and_the_files_are_one_card() {
        let c = Cards::default();
        let batch = [bot(10, 100), file(11, 100, "comment", &format!("{BASE}.md"))];
        assert_eq!(c.note("t", &batch, |_| false), Changed { cards: vec![10], hidden: vec![11], back: vec![] });
        let card = c.view("t", 10).unwrap();
        assert_eq!(card.summary, "## Thema\nGerät\n\n## Beschluss\n* Los");
        assert_eq!((card.title.as_str(), card.recorded.as_str()), ("Anruf", "7.12.2026, 22:15"));
        assert!(card.has_transcript && card.recording.is_none());

        // The recording follows: the same card.
        let ogg = file(12, 400, "record-audio", &format!("{BASE}.ogg"));
        assert_eq!(c.note("t", std::slice::from_ref(&ogg), |_| true), Changed { cards: vec![10], hidden: vec![12], back: vec![] });
        let card = c.view("t", 10).unwrap();
        assert_eq!((card.recording.unwrap().name, card.own_ids), (format!("{BASE}.ogg"), vec![12]));
        assert_eq!(c.note("t", &[ogg.clone()], |_| true), Changed::default());

        // Taken back.
        let gone = ChatMessage { message_type: "comment_deleted".into(), ..ogg };
        assert_eq!(c.note("t", &[gone], |_| true), Changed { cards: vec![10], hidden: vec![], back: vec![12] });
        assert!(c.view("t", 10).unwrap().recording.is_none());
    }

    #[test]
    fn a_reference_id_names_the_recording() {
        let c = Cards::default();
        let mut named = bot(10, 100);
        named.reference_id = format!("{REFERENCE}{BASE}");
        c.note("t", &[named.clone()], |_| false);
        assert_eq!(c.view("t", 10).unwrap().summary, "## Thema\nGerät\n\n## Beschluss\n* Los");
        // No transcript file to speak of, and a bot without a heading.
        for (id, text) in [(20, "📞 **Anruf**\n\n* Los"), (30, "* Los")] {
            c.note("u", &[ChatMessage { id, message: text.into(), ..named.clone() }], |_| false);
            assert_eq!(c.view("u", 20).unwrap().summary, "* Los");
        }
    }

    #[test]
    fn shared_a_day_later_it_is_a_card_at_the_end() {
        let c = Cards::default();
        c.note("t", &[bot(10, 100), file(50, 90_000, "record-audio", &format!("{BASE}.ogg"))], |_| false);
        let late = c.view("t", 50).unwrap();
        // Complete, though the summary was posted above.
        assert!(late.recording.is_some() && !late.summary.is_empty());
        assert!(c.after("t", 0).is_empty());
    }

    #[test]
    fn the_older_page_comes_second() {
        let c = Cards::default();
        c.note("t", &[file(12, 130, "record-audio", &format!("{BASE}.ogg"))], |_| false);
        assert!(c.view("t", 12).is_some());
        assert_eq!(c.note("t", &[bot(10, 100)], |_| false), Changed { cards: vec![10], hidden: vec![12], back: vec![] });
        assert_eq!(c.card_of("t", 12), Some(10));
    }

    #[test]
    fn two_recordings_of_a_call_are_two_cards() {
        let c = Cards::default();
        let second = "Recording 2026-12-07 22-40-00.ogg";
        c.note("t", &[file(1, 1, "record-audio", &format!("{BASE}.ogg")), file(2, 2, "record-audio", second)], |_| false);
        assert!(c.view("t", 1).is_some() && c.view("t", 2).is_some());
    }

    #[test]
    fn other_files_and_bots_stay_messages() {
        let c = Cards::default();
        let mut captioned = file(2, 1, "comment", &format!("{BASE}.md"));
        captioned.message = "Schaut mal {file}".into();
        let mut chat = bot(3, 1);
        chat.message = "📞 Ruf bitte zurück".into();
        assert_eq!(c.note("t", &[file(1, 1, "comment", "Protokoll.md"), captioned, chat], |_| false), Changed::default());
    }

    #[test]
    fn the_line_of_the_call_goes_into_the_card() {
        let c = Cards::default();
        let started = system(5, "call_started", "Anruf", json!({}));
        let ended = system(9, "call_ended", "Anruf beendet (Dauer 5:00)", json!({}));
        c.note("t", std::slice::from_ref(&started), |_| false);
        assert!(!c.is_hidden(&started));
        c.note("t", &[ended.clone(), bot(10, 100)], |_| false);
        assert!(c.is_hidden(&started) && !c.is_hidden(&ended));
        assert!(c.absorb("t", 10, &ended));
        assert!(c.is_hidden(&ended) && !c.absorb("t", 10, &ended));
        assert_eq!(c.view("t", 10).unwrap().title, "Anruf · 5 Min.");
        // The next call runs.
        assert!(!c.is_hidden(&system(20, "call_started", "Anruf", json!({}))));
    }
}
