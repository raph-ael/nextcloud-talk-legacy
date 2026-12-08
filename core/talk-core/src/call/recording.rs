//! Call recording: starting/stopping (moderators) and what comes of it afterwards.
//!
//! The recording itself runs on the server (recording backend); the call only shows its
//! status ([`super::CallView::recording`]). When the file is uploaded, the user who
//! started the recording gets a notification, and one each for the transcript and the
//! summary. The core makes one [`RecordingNotice`] of them, by their file name, and the
//! user decides once: post it for everybody or keep it. The decision also covers what is
//! still to come (docs/calls.md „Nach dem Anruf“).

use std::collections::{HashMap, HashSet};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::cards::{FileKind, recorded_at, split_name};
use super::{CallRecording, CallTexts};
use crate::engine::{Engine, Event};
use crate::error::{Error, Result};
use crate::models::FileAttachment;

/// After a recording of ours ended, look for its notice this often (fallback when
/// notify_push is missing) …
const NOTICE_POLL: Duration = Duration::from_secs(30);
/// … for this long (long recordings take a while to upload).
const NOTICE_POLL_FOR: Duration = Duration::from_secs(15 * 60);
/// A bot may post transcript and summary on its own. It gets this long before we do, so
/// that they are not posted twice.
const BOT_FIRST_S: i64 = 60;
/// How long a decision is kept for parts that are still to come.
const CHOICE_DAYS: i64 = 30;

/// A finished recording waiting for the user who started it, with its transcript and
/// summary as far as they are there.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordingNotice {
    /// Pass it to `share_recording` / `dismiss_recording`. Stays the same when transcript
    /// and summary join.
    pub id: i64,
    pub token: String,
    pub room_name: String,
    /// When the recording started, "7.12.2026, 22:15" (may be empty).
    pub recorded: String,
    /// Unix seconds when the first part was stored.
    pub timestamp: i64,
    /// To listen to it before deciding.
    pub recording: Option<FileAttachment>,
    pub has_transcript: bool,
    pub has_summary: bool,
    /// Transcript or summary are in the chat already (a bot posted them): only the
    /// recording is still private.
    pub texts_posted: bool,
    /// There is something to post; otherwise only dismiss.
    pub can_share: bool,
    /// What went wrong ("Transkript fehlgeschlagen"), or empty.
    pub failure: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Choice {
    Share,
    Keep,
}

#[derive(Debug, Clone, PartialEq)]
enum What {
    File(FileKind, FileAttachment),
    Failed(&'static str),
}

/// One notification of the server.
#[derive(Debug, Clone, PartialEq)]
struct Stored {
    id: i64,
    token: String,
    room_name: String,
    /// The file name without ending; empty for a failed upload.
    base: String,
    timestamp: i64,
    what: What,
    /// The server's own "share to chat", should ours be refused.
    share: Option<(String, String)>,
}

impl Stored {
    /// What belongs together.
    fn group(&self) -> (String, String) {
        let base = if self.base.is_empty() { format!("#{}", self.id) } else { self.base.clone() };
        (self.token.clone(), base)
    }

    fn choice_key(&self) -> String {
        format!("{}/{}", self.token, self.base)
    }
}

#[derive(Default)]
pub(crate) struct Recordings {
    /// `None` until the first notifications response: that one is always emitted (also
    /// empty), so platforms know what was there before and what is new.
    items: Mutex<Option<Vec<Stored>>>,
    /// Poll for notices until then (a recording of ours ended).
    poll_until: Mutex<Option<Instant>>,
    /// What the user decided, with the time, for parts that come later.
    choices: Mutex<HashMap<String, (Choice, i64)>>,
    /// Carrying out decisions: one at a time, or a file is posted twice.
    working: tokio::sync::Mutex<()>,
}

/// Seconds since the epoch from the `timestamp` query parameter of an action link, which
/// the server sets to the notification time.
fn link_timestamp(link: &str) -> Option<i64> {
    let query = link.split_once('?')?.1;
    query.split('&').find_map(|kv| kv.strip_prefix("timestamp=")?.parse().ok())
}

pub(crate) fn mime_of(name: &str) -> &'static str {
    match name.rsplit_once('.').map_or("", |(_, e)| e) {
        "md" => "text/markdown",
        "ogg" => "audio/ogg",
        "mp3" => "audio/mpeg",
        "wav" => "audio/wav",
        "m4a" => "audio/mp4",
        "mp4" => "video/mp4",
        "webm" => "video/webm",
        _ => "application/octet-stream",
    }
}

fn parse_notices(list: &[Value]) -> Vec<Stored> {
    list.iter()
        .filter(|n| n["app"] == "spreed")
        .filter_map(|n| {
            let object_type = n["object_type"].as_str()?;
            if object_type != "recording" && object_type != "recording_information" {
                return None;
            }
            let params = if n["messageRichParameters"].is_object() {
                &n["messageRichParameters"]
            } else {
                &n["subjectRichParameters"]
            };
            let text = |v: &Value| v.as_str().unwrap_or_default().to_string();
            let file = &params["file"];
            let name = text(&file["name"]);
            let actions: Vec<&Value> = n["actions"].as_array().map(|a| a.iter().collect()).unwrap_or_default();
            let share = actions.iter().find(|a| a["primary"] == true).map(|a| (text(&a["type"]), text(&a["link"])));
            let (base, kind) = split_name(&name);
            // The raw subject is not in the API: tell the kinds apart by object type,
            // actions and file name (as the server does in `shareToChat`).
            let what = match kind {
                _ if object_type == "recording_information" => What::Failed("Aufnahme fehlgeschlagen"),
                FileKind::Summary if share.is_none() => What::Failed("Zusammenfassung fehlgeschlagen"),
                _ if share.is_none() => What::Failed("Transkript fehlgeschlagen"),
                kind => What::File(
                    kind,
                    FileAttachment {
                        id: text(&file["id"]),
                        path: text(&file["path"]).trim_start_matches('/').to_string(),
                        mimetype: mime_of(&name).into(),
                        link: text(&file["link"]),
                        name: name.clone(),
                        ..Default::default()
                    },
                ),
            };
            Some(Stored {
                id: n["notification_id"].as_i64()?,
                token: n["object_id"].as_str()?.to_string(),
                room_name: text(&params["call"]["name"]),
                base: base.to_string(),
                timestamp: actions.iter().find_map(|a| link_timestamp(a["link"].as_str()?)).unwrap_or(0),
                what,
                share,
            })
        })
        .collect()
}

/// Readable message for a failed start/stop (server answers 400 `{error: …}`).
fn recording_error(e: Error) -> Error {
    let Error::Http { status: 400, message } = &e else { return e };
    let code = serde_json::from_str::<Value>(message)
        .ok()
        .and_then(|v| v["ocs"]["data"]["error"].as_str().map(str::to_string))
        .unwrap_or_default();
    let text = match code.as_str() {
        "recording" => "Die Aufnahme läuft bereits",
        "call" => "Es läuft kein Anruf",
        "config" => "Aufnahmen sind auf dem Server nicht eingerichtet",
        _ => "Die Aufnahme konnte nicht gestartet werden",
    };
    Error::Call {
        code: format!("recording-{}", if code.is_empty() { "failed" } else { code.as_str() }),
        message: text.into(),
    }
}

impl Recordings {
    /// `stored`: what [`Self::store`] returned in an earlier run.
    pub(crate) fn load(stored: Option<String>) -> Self {
        let choices = stored.and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
        Self { choices: Mutex::new(choices), ..Default::default() }
    }

    fn store(&self, now: i64) -> String {
        let mut choices = self.choices.lock().unwrap();
        choices.retain(|_, (_, t)| now - *t < CHOICE_DAYS * 86_400);
        serde_json::to_string(&*choices).unwrap_or_default()
    }

    /// Replaces the list from a fresh notifications response; `true` if it changed.
    fn update(&self, list: &[Value]) -> bool {
        let new = parse_notices(list);
        let mut items = self.items.lock().unwrap();
        if items.as_ref() == Some(&new) {
            return false;
        }
        *items = Some(new);
        true
    }

    fn choice(&self, s: &Stored) -> Option<Choice> {
        self.choices.lock().unwrap().get(&s.choice_key()).map(|(c, _)| *c)
    }

    /// What the user has decided about and is still there.
    fn decided(&self) -> Vec<(Stored, Choice)> {
        let items = self.items.lock().unwrap();
        items.iter().flatten().filter_map(|s| Some((s.clone(), self.choice(s)?))).collect()
    }

    /// `posted`: which texts of a recording are in the chat (token, name): transcript, summary.
    fn notices(&self, posted: impl Fn(&str, &str) -> (bool, bool)) -> Vec<RecordingNotice> {
        let items = self.items.lock().unwrap();
        let mut order: Vec<(String, String)> = Vec::new();
        let mut groups: HashMap<(String, String), Vec<&Stored>> = HashMap::new();
        for s in items.iter().flatten().filter(|s| self.choice(s).is_none()) {
            let key = s.group();
            if !groups.contains_key(&key) {
                order.push(key.clone());
            }
            groups.entry(key).or_default().push(s);
        }
        order
            .into_iter()
            .filter_map(|key| {
                let parts = &groups[&key];
                let first = parts.iter().min_by_key(|s| s.id)?;
                let (transcript, summary) = posted(&key.0, &key.1);
                let mut n = RecordingNotice {
                    id: first.id,
                    token: first.token.clone(),
                    room_name: first.room_name.clone(),
                    recorded: recorded_at(&first.base),
                    timestamp: first.timestamp,
                    texts_posted: transcript || summary,
                    ..Default::default()
                };
                for s in parts {
                    match &s.what {
                        What::File(FileKind::Recording, f) => n.recording = Some(f.clone()),
                        What::File(FileKind::Transcript, _) => n.has_transcript = true,
                        What::File(FileKind::Summary, _) => n.has_summary = true,
                        What::Failed(text) => n.failure = text.to_string(),
                    }
                }
                n.can_share =
                    n.recording.is_some() || (n.has_transcript && !transcript) || (n.has_summary && !summary);
                // Only texts that everybody has already: nothing to decide.
                (n.can_share || !n.failure.is_empty()).then_some(n)
            })
            .collect()
    }

    /// Everything that belongs to the notice `id`.
    fn parts(&self, id: i64) -> Vec<Stored> {
        let items = self.items.lock().unwrap();
        let Some(group) = items.iter().flatten().find(|s| s.id == id).map(Stored::group) else { return Vec::new() };
        items.iter().flatten().filter(|s| s.group() == group).cloned().collect()
    }

    fn remove(&self, id: i64) {
        if let Some(items) = self.items.lock().unwrap().as_mut() {
            items.retain(|s| s.id != id);
        }
    }
}

impl Engine {
    /// Starts recording the current call (moderators, see `CallView::can_record`).
    /// `video`: records the call view (avatars, screen shares); otherwise audio only.
    pub async fn start_recording(&self, video: bool) -> Result<()> {
        let call = self.current_call().filter(|c| c.can_record).ok_or_else(|| Error::Call {
            code: "recording-not-allowed".into(),
            message: "Aufnehmen ist in diesem Anruf nicht möglich".into(),
        })?;
        self.client.start_recording(&call.token, video).await.map_err(recording_error)?;
        tracing::info!(token = %call.token, video, "recording started");
        self.calls.recording_requested(if video { CallRecording::StartingVideo } else { CallRecording::StartingAudio });
        // The server stops the recording when the call ends; the notice comes to us.
        if let Some(rt) = self.runtime.get() {
            let weak = self.weak_self();
            let id = call.id;
            rt.spawn(async move {
                loop {
                    tokio::time::sleep(Duration::from_secs(2)).await;
                    let Some(e) = weak.upgrade() else { return };
                    if e.current_call().is_none_or(|c| c.id != id) {
                        e.poll_recording_notices();
                        return;
                    }
                }
            });
        }
        Ok(())
    }

    /// Stops the recording of the current call. The file arrives later as a
    /// [`RecordingNotice`] for whoever started it.
    pub async fn stop_recording(&self) -> Result<()> {
        let call = self.current_call().filter(|c| c.can_record).ok_or_else(|| Error::Call {
            code: "recording-not-allowed".into(),
            message: "Aufnehmen ist in diesem Anruf nicht möglich".into(),
        })?;
        self.client.stop_recording(&call.token).await.map_err(recording_error)?;
        tracing::info!(token = %call.token, "recording stopped");
        self.calls.recording_requested(CallRecording::Off);
        self.poll_recording_notices();
        Ok(())
    }

    /// Finished recordings waiting for the user. Changes arrive as
    /// [`Event::RecordingsChanged`].
    pub fn recording_notices(&self) -> Vec<RecordingNotice> {
        self.recordings.notices(|token, base| self.cards.posted_texts(token, base))
    }

    /// "Für alle in den Chat stellen": posts the recording now, and transcript and summary
    /// as soon as it is clear that no bot does it (also those still to come), all without
    /// notifying anybody.
    pub async fn share_recording(&self, id: i64) -> Result<()> {
        let parts = self.recordings.parts(id);
        if !parts.iter().any(|s| matches!(s.what, What::File(..))) {
            return Err(Error::Call { code: "recording-notice".into(), message: "Nicht mehr verfügbar".into() });
        }
        {
            let _one = self.recordings.working.lock().await;
            for s in parts.iter().filter(|s| matches!(s.what, What::File(FileKind::Recording, _))) {
                self.post_part(s).await?;
            }
        }
        self.decide(&parts, Choice::Share);
        Ok(())
    }

    /// "Nur für mich behalten": the notice goes, the files stay with the user.
    pub async fn dismiss_recording(&self, id: i64) -> Result<()> {
        let parts = self.recordings.parts(id);
        // A failure has no file to wait for.
        for s in parts.iter().filter(|s| matches!(s.what, What::Failed(_))) {
            self.drop_notice(s.id).await?;
        }
        self.decide(&parts, Choice::Keep);
        Ok(())
    }

    /// Summary and transcript of a recording that is still private.
    pub async fn recording_texts(&self, id: i64) -> Result<CallTexts> {
        let mut texts = CallTexts::default();
        for s in self.recordings.parts(id) {
            match &s.what {
                What::File(FileKind::Transcript, f) => texts.transcript = self.text_file(f).await?,
                What::File(FileKind::Summary, f) => texts.summary = self.text_file(f).await?,
                _ => {}
            }
        }
        Ok(texts)
    }

    fn decide(&self, parts: &[Stored], choice: Choice) {
        let now = now();
        for s in parts.iter().filter(|s| !s.base.is_empty()) {
            self.recordings.choices.lock().unwrap().insert(s.choice_key(), (choice, now));
        }
        self.cache.set_meta("recording_choices", self.recordings.store(now));
        self.emit_recordings();
        self.carry_out_choices();
    }

    /// Posts one file unless it is in the chat already, then drops its notification.
    async fn post_part(&self, s: &Stored) -> Result<()> {
        let What::File(kind, f) = &s.what else { return self.drop_notice(s.id).await };
        if *kind != FileKind::Recording {
            // A bot may have written the text itself, without the file.
            let (transcript, summary) = self.cards.posted_texts(&s.token, &s.base);
            if if *kind == FileKind::Summary { summary } else { transcript } {
                return self.drop_notice(s.id).await;
            }
        }
        let path = format!("/{}", f.path);
        if !self.guard(self.client.is_shared_to_room(&path, &s.token).await)? {
            match self.guard(self.client.share_recording(&s.token, &path, f.mimetype.starts_with("video/")).await) {
                // Refused: Talk's own way notifies, but works.
                Err(Error::Http { status, message }) if (400..500).contains(&status) => {
                    tracing::warn!(status, "quiet share refused: {message}");
                    // It may have been posted in this very moment.
                    if !self.guard(self.client.is_shared_to_room(&path, &s.token).await)? {
                        let Some((method, link)) = &s.share else { return Err(Error::Http { status, message }) };
                        self.guard(self.client.notification_action(method, link).await)?;
                    }
                }
                r => r?,
            }
        }
        self.drop_notice(s.id).await
    }

    /// Posts own files of a recording for everybody, also what was kept before. Parts that
    /// come later follow.
    pub(crate) async fn post_own_recording(&self, token: &str, base: &str, files: Vec<(FileKind, FileAttachment)>) -> Result<()> {
        if let Some(e) = self.weak_self().upgrade() {
            // What a bot posted counts only once we know of it.
            e.catch_up(token).await;
        }
        let mut parts: Vec<Stored> = files
            .into_iter()
            .map(|(kind, f)| Stored {
                id: 0,
                token: token.to_string(),
                room_name: String::new(),
                base: base.to_string(),
                timestamp: 0,
                what: What::File(kind, f),
                share: None,
            })
            .collect();
        // The recording first: the card in the chat starts with it.
        parts.sort_by_key(|s| !matches!(s.what, What::File(FileKind::Recording, _)));
        {
            let _one = self.recordings.working.lock().await;
            for s in &parts {
                self.post_part(s).await?;
            }
        }
        self.decide(&parts, Choice::Share);
        Ok(())
    }

    /// `id` 0: there is no notification (any more).
    async fn drop_notice(&self, id: i64) -> Result<()> {
        if id == 0 {
            return Ok(());
        }
        match self.client.dismiss_notification(id).await {
            Ok(()) | Err(Error::NotFound) => {
                self.recordings.remove(id);
                Ok(())
            }
            Err(e) => self.guard(Err(e)),
        }
    }

    /// Applies what the user decided to everything that is there, in the background.
    /// What fails is tried again with the next notifications.
    fn carry_out_choices(&self) {
        if self.recordings.decided().is_empty() {
            return;
        }
        let Some(rt) = self.runtime.get().cloned().or_else(|| tokio::runtime::Handle::try_current().ok()) else { return };
        let weak = self.weak_self();
        rt.spawn(async move {
            let mut tried = HashSet::new();
            loop {
                let Some(e) = weak.upgrade() else { return };
                let mut wait = None;
                {
                    let _one = e.recordings.working.lock().await;
                    for (s, choice) in e.recordings.decided() {
                        if tried.contains(&s.id) {
                            continue;
                        }
                        let due = s.timestamp + BOT_FIRST_S - now();
                        let text = matches!(s.what, What::File(FileKind::Transcript | FileKind::Summary, _));
                        if choice == Choice::Share && text && due > 0 {
                            let due = due.min(BOT_FIRST_S);
                            wait = Some(wait.map_or(due, |w: i64| w.min(due)));
                            continue;
                        }
                        tried.insert(s.id);
                        let r = match choice {
                            Choice::Share => {
                                if text {
                                    // What a bot posted counts only once we know of it.
                                    e.catch_up(&s.token).await;
                                }
                                e.post_part(&s).await
                            }
                            Choice::Keep => e.drop_notice(s.id).await,
                        };
                        if let Err(err) = r {
                            tracing::warn!(id = s.id, "recording notice: {err}");
                        }
                    }
                }
                drop(e);
                let Some(wait) = wait else { return };
                tokio::time::sleep(Duration::from_secs(wait as u64)).await;
            }
        });
    }

    pub(crate) fn emit_recordings(&self) {
        self.sink.emit(Event::RecordingsChanged { items: self.recording_notices() });
    }

    /// A card of this chat changed: it may hold what a notice still calls private.
    pub(crate) fn recordings_posted(&self, token: &str) {
        let waiting = self.recordings.items.lock().unwrap().iter().flatten().any(|s| s.token == token);
        if waiting {
            self.emit_recordings();
        }
    }

    /// Updates the notices from a notifications response (see `check_incoming_calls`).
    pub(crate) fn update_recording_notices(&self, list: &[Value]) {
        if self.recordings.update(list) {
            self.emit_recordings();
            self.carry_out_choices();
        }
    }

    /// A recording of ours ended: look for its notice regularly for a while, in case
    /// notify_push does not tell us.
    pub(crate) fn poll_recording_notices(&self) {
        let Some(rt) = self.runtime.get() else { return };
        {
            let mut until = self.recordings.poll_until.lock().unwrap();
            let running = until.is_some_and(|u| u > Instant::now());
            *until = Some(Instant::now() + NOTICE_POLL_FOR);
            if running {
                return;
            }
        }
        let weak = self.weak_self();
        rt.spawn(async move {
            loop {
                tokio::time::sleep(NOTICE_POLL).await;
                let Some(e) = weak.upgrade() else { return };
                if !e.recordings.poll_until.lock().unwrap().is_some_and(|u| u > Instant::now()) {
                    return;
                }
                e.check_incoming_calls().await;
            }
        });
    }
}

fn now() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn stored(subject_file: &str, object_type: &str, with_actions: bool) -> Value {
        let base = "https://cloud.example/ocs/v2.php/apps/spreed/api/v1/recording/tok";
        let actions = if with_actions {
            json!([
                {"label":"Share to chat","link":format!("{base}/share-chat?fileId=5&timestamp=1700000000"),"type":"POST","primary":true},
                {"label":"Dismiss notification","link":format!("{base}/notification?timestamp=1700000000"),"type":"DELETE","primary":false}
            ])
        } else {
            json!([])
        };
        json!({
            "notification_id": 42, "app": "spreed", "object_type": object_type, "object_id": "tok",
            "subject": "Call recording now available",
            "messageRichParameters": {
                "call": {"type":"call","id":"1","name":"Team"},
                "file": {"type":"file","id":"5","name":subject_file,"path":"Talk/Recording/tok/x"}
            },
            "actions": actions
        })
    }

    fn with_id(id: i64, mut v: Value) -> Value {
        v["notification_id"] = id.into();
        v
    }

    const BASE: &str = "Recording 2026-11-11 09-05-00";

    #[test]
    fn one_notice_per_recording() {
        let r = Recordings::default();
        r.update(&[
            json!({"app":"spreed","object_type":"call","object_id":"tok","notification_id":1}),
            with_id(12, stored(&format!("{BASE} - summary.md"), "recording", true)),
            with_id(11, stored(&format!("{BASE}.md"), "recording", true)),
            with_id(10, stored(&format!("{BASE}.ogg"), "recording", true)),
            with_id(20, stored("Recording 2026-11-11 10-00-00.webm", "recording", true)),
            json!({"notification_id": 30, "app": "spreed", "object_type": "recording_information", "object_id": "tok",
                   "messageRichParameters": {"call": {"name": "Team"}}, "actions": []}),
        ]);
        let n = r.notices(|_, _| (false, false));
        assert_eq!(n.iter().map(|n| n.id).collect::<Vec<_>>(), [10, 20, 30]);
        assert!(n[0].has_transcript && n[0].has_summary && n[0].can_share && !n[0].texts_posted);
        assert_eq!((n[0].recorded.as_str(), n[0].room_name.as_str(), n[0].timestamp), ("11.11.2026, 09:05", "Team", 1_700_000_000));
        assert_eq!(n[0].recording.as_ref().unwrap().mimetype, "audio/ogg");
        assert_eq!(n[1].recording.as_ref().unwrap().mimetype, "video/webm");
        assert_eq!((n[2].failure.as_str(), n[2].can_share), ("Aufnahme fehlgeschlagen", false));
        assert_eq!(r.parts(10).len(), 3);
        assert!(r.notices(|_, _| (true, true))[0].texts_posted);
    }

    #[test]
    fn texts_that_are_in_the_chat_need_no_decision() {
        let r = Recordings::default();
        r.update(&[stored(&format!("{BASE}.md"), "recording", true)]);
        assert_eq!(r.notices(|_, _| (false, false)).len(), 1);
        assert!(r.notices(|_, _| (true, false)).is_empty());
        // A failed transcript is told once.
        r.update(&[stored(&format!("{BASE}.md"), "recording", false)]);
        assert_eq!(r.notices(|_, _| (false, false))[0].failure, "Transkript fehlgeschlagen");
    }

    #[test]
    fn a_decision_covers_what_is_still_to_come() {
        let r = Recordings::default();
        r.choices.lock().unwrap().insert(format!("tok/{BASE}"), (Choice::Share, 1000));
        // Also after a restart.
        let r = Recordings::load(Some(r.store(1000)));
        r.update(&[stored(&format!("{BASE} - summary.md"), "recording", true)]);
        assert!(r.notices(|_, _| (false, false)).is_empty());
        assert_eq!(r.decided()[0].1, Choice::Share);
        assert_eq!(r.store(1000 + 40 * 86_400), "{}");
    }

    #[test]
    fn first_list_is_always_reported() {
        let r = Recordings::default();
        assert!(r.update(&[]), "first (empty) list is the baseline");
        assert!(!r.update(&[]));
        assert!(r.update(&[stored("a.ogg", "recording", true)]));
        assert!(!r.update(&[stored("a.ogg", "recording", true)]));
    }

    #[test]
    fn readable_recording_errors() {
        let e = recording_error(Error::Http {
            status: 400,
            message: r#"{"ocs":{"meta":{"status":"failure"},"data":{"error":"recording"}}}"#.into(),
        });
        assert!(matches!(e, Error::Call { ref code, .. } if code == "recording-recording"));
        assert!(matches!(recording_error(Error::NotFound), Error::NotFound));
    }

    #[test]
    fn server_values() {
        assert_eq!(CallRecording::from_server(4), CallRecording::StartingAudio);
        assert_eq!(CallRecording::from_server(1), CallRecording::Video);
        assert_eq!(CallRecording::from_server(9), CallRecording::Off);
        assert!(CallRecording::StartingVideo.is_active() && !CallRecording::Failed.is_active());
    }
}
