//! Online dot and status message (docs/status.md): what the others are up to, the user's
//! own message, and the heartbeat that shows the user online while the app is in use.

use std::sync::atomic::Ordering;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::dnd::UserStatus;
use crate::engine::{Engine, Event};
use crate::error::{Error, Result};

/// The server forgets "online" after 15 minutes and renews it only once it is 7 minutes old.
const HEARTBEAT: Duration = Duration::from_secs(5 * 60);
const HEARTBEAT_RETRY: Duration = Duration::from_secs(60);

/// How the user is at the device, told by the platform.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Presence {
    /// In the background: the server lets "online" run out.
    Gone = 0,
    /// Nobody at the computer: "Abwesend".
    Idle = 1,
    Active = 2,
}

impl Presence {
    /// `active`, `idle`, anything else is [`Self::Gone`].
    pub fn parse(s: &str) -> Self {
        match s {
            "active" => Self::Active,
            "idle" => Self::Idle,
            _ => Self::Gone,
        }
    }

    fn from_u8(v: u8) -> Self {
        match v {
            2 => Self::Active,
            1 => Self::Idle,
            _ => Self::Gone,
        }
    }
}

/// Status of another user as the lists of the server carry it.
#[derive(Debug, Clone, Default, PartialEq, Eq, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct PeerStatus {
    pub status: Option<String>,
    pub icon: Option<String>,
    pub message: Option<String>,
    #[serde(deserialize_with = "unix_or_none")]
    pub clear_at: Option<i64>,
}

/// Old servers send a date object here.
pub(crate) fn unix_or_none<'de, D: serde::Deserializer<'de>>(d: D) -> std::result::Result<Option<i64>, D::Error> {
    Ok(Value::deserialize(d)?.as_i64())
}

/// An empty array when the user has no status.
pub(crate) fn status_or_none<'de, D: serde::Deserializer<'de>>(d: D) -> std::result::Result<Option<PeerStatus>, D::Error> {
    let v = Value::deserialize(d)?;
    Ok(v.is_object().then(|| serde_json::from_value(v).ok()).flatten())
}

/// What to show of somebody's status.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusView {
    /// The sign at the avatar: `online`, `away`, `busy`, `dnd`; `offline` has none.
    pub kind: String,
    /// "Online", "Abwesend" …; empty for `offline`.
    pub label: String,
    /// The status message with its emoji ("🏡 Homeoffice"), may be empty.
    pub text: String,
    /// `label` and `text` in one line, for the head of a chat.
    pub line: String,
}

impl StatusView {
    pub(crate) fn new(s: &PeerStatus, now: i64) -> Self {
        // At its end the server clears the message and the status.
        let over = s.clear_at.is_some_and(|t| t <= now);
        let kind = match s.status.as_deref() {
            Some(k @ ("online" | "away" | "busy" | "dnd")) if !over => k,
            _ => "offline",
        };
        let label = kind_label(kind);
        let text = if over { String::new() } else { status_text(s.icon.as_deref(), s.message.as_deref()) };
        let line = [label, text.as_str()].into_iter().filter(|p| !p.is_empty()).collect::<Vec<_>>().join(" · ");
        Self { kind: kind.into(), label: label.into(), text, line }
    }
}

fn kind_label(kind: &str) -> &'static str {
    match kind {
        "online" => "Online",
        "away" => "Abwesend",
        "busy" => "Beschäftigt",
        "dnd" => "Nicht stören",
        _ => "",
    }
}

/// One line, whatever somebody typed elsewhere.
fn status_text(icon: Option<&str>, message: Option<&str>) -> String {
    let message = message.unwrap_or_default().split_whitespace().collect::<Vec<_>>().join(" ");
    [icon.unwrap_or_default().trim(), &message].into_iter().filter(|p| !p.is_empty()).collect::<Vec<_>>().join(" ")
}

/// The user's own status, for the page "Status".
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OwnStatusView {
    pub supported: bool,
    /// Like [`StatusView::kind`], and `invisible`.
    pub kind: String,
    pub icon: String,
    pub message: String,
    /// Icon and message in one line, for the row in the settings.
    pub text: String,
    /// When the message goes away (unix seconds).
    pub clear_at: Option<i64>,
    /// `away` or `busy` set by hand somewhere: it stays until somebody resets it.
    pub stuck: bool,
    /// The server set the status: `hours`, `absence`, `call` or `meeting`. Icon and message
    /// are its own, not the user's.
    pub by_server: Option<String>,
    /// How long a new message may stay: `free` (the user chooses), `dnd` (it ends with
    /// "Nicht stören") or `none` (no end: it would end the status, too).
    pub end: String,
}

/// A suggestion below the text field.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusPreset {
    pub icon: String,
    pub message: String,
    /// `never`, `m15`, `m30`, `h1`, `h4`, `day` or `week`.
    pub end: String,
}

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64)
}

fn own_view(supported: bool, s: &UserStatus, now: i64) -> OwnStatusView {
    let over = s.clear_at.is_some_and(|t| t <= now);
    let s = if over { &UserStatus::default() } else { s };
    let kind = match s.status.as_str() {
        k @ ("online" | "away" | "busy" | "dnd" | "invisible") => k,
        _ => "offline",
    };
    let by_server = s.automatic().map(|id| match id {
        "availability" => "hours",
        "out-of-office" => "absence",
        "call" => "call",
        _ => "meeting",
    });
    OwnStatusView {
        supported,
        kind: kind.into(),
        icon: s.icon.clone().unwrap_or_default(),
        message: s.message.clone().unwrap_or_default(),
        text: status_text(s.icon.as_deref(), s.message.as_deref()),
        clear_at: s.clear_at,
        stuck: s.by_hand && matches!(kind, "away" | "busy") && by_server.is_none(),
        by_server: by_server.map(str::to_string),
        end: match kind {
            _ if by_server.is_some() => "free",
            "dnd" if s.clear_at.is_some() => "dnd",
            "dnd" | "invisible" => "none",
            _ => "free",
        }
        .into(),
    }
}

impl Engine {
    /// How the user is at the device. Online is told at once, then every 5 minutes.
    pub fn set_presence(&self, presence: Presence) {
        if self.presence.swap(presence as u8, Ordering::SeqCst) != presence as u8 {
            self.presence_wake.notify_one();
        }
    }

    /// Runs as long as the session.
    pub(crate) async fn presence_loop(weak: std::sync::Weak<Self>) {
        loop {
            let Some(e) = weak.upgrade() else { return };
            let mut wait = HEARTBEAT;
            let supported = e.dnd.lock().unwrap().supported;
            let status = match Presence::from_u8(e.presence.load(Ordering::SeqCst)) {
                Presence::Active => Some("online"),
                Presence::Idle => Some("away"),
                Presence::Gone => None,
            };
            if let Some(status) = status.filter(|_| supported) {
                if let Err(error) = e.client.heartbeat(status).await {
                    tracing::debug!(%error, "heartbeat");
                    wait = HEARTBEAT_RETRY;
                }
            }
            // The end of a message or of "do not disturb" leaves the user offline.
            if let Some(end) = e.dnd.lock().unwrap().status.clear_at {
                let left = end - now();
                if left > -3 {
                    wait = wait.min(Duration::from_secs((left + 3).max(1) as u64));
                }
            }
            let wake = e.presence_wake.clone();
            drop(e);
            tokio::select! {
                _ = tokio::time::sleep(wait) => {}
                _ = wake.notified() => {}
            }
        }
    }

    /// Status of the other user of a one-to-one chat. `None`: unknown (no connection, old
    /// list), a group, a KI agent.
    pub(crate) fn room_status(&self, r: &crate::models::Room) -> Option<StatusView> {
        let shown = r.room_type == crate::models::RoomType::OneToOne
            && self.status_fresh.load(Ordering::Relaxed)
            && !crate::engine::is_agent_icon(r.status_icon.as_deref());
        shown.then(|| {
            let peer = PeerStatus {
                status: r.status.clone(),
                icon: r.status_icon.clone(),
                message: r.status_message.clone(),
                clear_at: r.status_clear_at,
            };
            StatusView::new(&peer, now())
        })
    }

    pub fn own_status(&self) -> OwnStatusView {
        let d = self.dnd.lock().unwrap();
        own_view(d.supported, &d.status, now())
    }

    pub(crate) fn tell_own_status(&self) {
        let view = self.own_status();
        let mut told = self.status_told.lock().unwrap();
        if *told != view {
            *told = view.clone();
            drop(told);
            self.sink.emit(Event::StatusChanged { status: view });
        }
    }

    /// The suggestions of the server in the user's language, and two of ours.
    pub async fn status_presets(&self) -> Vec<StatusPreset> {
        let mut list: Vec<StatusPreset> =
            self.client.predefined_statuses().await.unwrap_or_default().iter().filter_map(preset).collect();
        let own = |icon: &str, message: &str, end: &str| StatusPreset { icon: icon.into(), message: message.into(), end: end.into() };
        list.push(own("👍", "Frei für Chats", "h1"));
        list.push(own("📵", "Mache eine Pause", "m30"));
        list
    }

    /// The user's status message; both empty removes it. `clear_at` counts only where
    /// [`OwnStatusView::end`] is `free`: a message never makes "Nicht stören" longer or
    /// shorter. A status of the server ends with it.
    pub async fn set_status(&self, icon: &str, message: &str, clear_at: Option<i64>) -> Result<()> {
        let _one = self.dnd_lock.lock().await;
        let r = self.guard(self.change_status_message(icon.trim(), message.trim(), clear_at).await);
        let _ = self.load_status().await;
        r
    }

    async fn change_status_message(&self, icon: &str, message: &str, clear_at: Option<i64>) -> Result<()> {
        let old = self.leave_automatic().await?;
        let end = match own_view(true, &old, now()).end.as_str() {
            "dnd" => old.clear_at,
            "none" => None,
            _ => clear_at,
        };
        if icon.is_empty() && message.is_empty() {
            // Without a message, only "do not disturb" keeps its end.
            return match end.filter(|_| old.status == "dnd") {
                Some(end) => self.client.set_status_message(None, None, Some(end)).await,
                None => self.client.clear_status_message().await,
            };
        }
        let icon = Some(icon).filter(|i| !i.is_empty());
        self.client.set_status_message(icon, Some(message).filter(|m| !m.is_empty()), end).await
    }

    /// Ends a status the server set and gives back what is there then. Left alone, the
    /// server would not find its message again and never end its "do not disturb".
    async fn leave_automatic(&self) -> Result<UserStatus> {
        let mut status = self.load_status().await?;
        // One may lie on top of another (a meeting outside the working hours).
        for _ in 0..3 {
            let Some(id) = status.automatic().map(str::to_string) else { return Ok(status) };
            self.client.revert_status(&id).await?;
            status = self.load_status().await?;
            if status.automatic() == Some(&id) {
                break;
            }
        }
        if status.automatic().is_some() {
            // Nothing was there before it.
            self.client.set_user_status("online").await?;
            self.client.clear_status_message().await?;
            status = self.load_status().await?;
        }
        Ok(status)
    }

    /// "Als offline anzeigen". Off, or a status that is stuck: back to what the devices say.
    pub async fn set_invisible(&self, on: bool) -> Result<()> {
        let _one = self.dnd_lock.lock().await;
        let r = self.guard(self.switch_invisible(on).await);
        let _ = self.load_status().await;
        self.presence_wake.notify_one();
        r
    }

    async fn switch_invisible(&self, on: bool) -> Result<()> {
        if !on {
            let old = self.load_status().await?;
            // "Nicht stören" came meanwhile, elsewhere: not ours to end.
            return if old.status == "dnd" { Ok(()) } else { self.client.set_user_status("online").await };
        }
        let old = self.leave_automatic().await?;
        self.client.set_user_status("invisible").await?;
        if old.clear_at.is_some() {
            // The end would make the user visible again.
            match (old.icon.as_deref(), old.message.as_deref()) {
                (None, None) => self.client.clear_status_message().await?,
                (icon, message) => self.client.set_status_message(icon, message, None).await?,
            }
        }
        Ok(())
    }
}

fn preset(v: &Value) -> Option<StatusPreset> {
    let text = |key: &str| v[key].as_str().filter(|t| !t.is_empty()).map(str::to_string);
    let clear = &v["clearAt"];
    let end = match (clear["type"].as_str(), &clear["time"]) {
        (Some("end-of"), t) if t == "week" => "week",
        (Some("end-of"), _) => "day",
        (Some("period"), t) => match t.as_i64().unwrap_or(0) {
            ..=900 => "m15",
            901..=1800 => "m30",
            1801..=3600 => "h1",
            _ => "h4",
        },
        _ => "never",
    };
    Some(StatusPreset { icon: text("icon")?, message: text("message")?, end: end.into() })
}

/// German text for a failed change.
pub fn status_error_text(e: &Error) -> String {
    match e {
        Error::Network(_) | Error::RetryLater { .. } => "Keine Verbindung",
        _ => "Status konnte nicht gespeichert werden",
    }
    .into()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn peer(v: Value) -> PeerStatus {
        serde_json::from_value(v).unwrap()
    }

    #[test]
    fn shows_status_and_message() {
        let v = StatusView::new(&peer(json!({ "status": "online", "icon": "🏡", "message": "Zu\nHause", "clearAt": null })), 100);
        assert_eq!((v.kind.as_str(), v.text.as_str(), v.line.as_str()), ("online", "🏡 Zu Hause", "Online · 🏡 Zu Hause"));
        let v = StatusView::new(&peer(json!({ "status": "offline", "icon": "🌴", "message": "Im Urlaub" })), 100);
        assert_eq!((v.kind.as_str(), v.line.as_str()), ("offline", "🌴 Im Urlaub"));
        // Past its end the server has cleared both.
        let v = StatusView::new(&peer(json!({ "status": "dnd", "message": "Fokus", "clearAt": 100 })), 100);
        assert_eq!((v.kind.as_str(), v.line.as_str()), ("offline", ""));
        // Old servers: a date object. Nothing known: offline.
        assert_eq!(peer(json!({ "clearAt": { "date": "2026-12-08" } })).clear_at, None);
        assert_eq!(StatusView::new(&PeerStatus::default(), 0).kind, "offline");
    }

    #[test]
    fn own_status_says_how_long_a_message_may_stay() {
        let s = |status: &str, id: Option<&str>, clear_at: Option<i64>| UserStatus {
            status: status.into(),
            message_id: id.map(Into::into),
            clear_at,
            by_hand: true,
            ..Default::default()
        };
        let end = |u: &UserStatus| own_view(true, u, 100).end;
        assert_eq!(end(&s("online", None, None)), "free");
        assert_eq!(end(&s("dnd", None, Some(200))), "dnd");
        assert_eq!(end(&s("dnd", None, None)), "none");
        assert_eq!(end(&s("invisible", None, None)), "none");
        let hours = own_view(true, &s("dnd", Some("availability"), None), 100);
        assert_eq!((hours.by_server.as_deref(), hours.end.as_str()), (Some("hours"), "free"));
        assert!(own_view(true, &s("busy", None, None), 100).stuck);
        assert!(!own_view(true, &s("busy", Some("call"), None), 100).stuck);
        assert!(!own_view(true, &UserStatus { by_hand: false, ..s("away", None, None) }, 100).stuck);
        assert_eq!(own_view(true, &s("dnd", None, Some(100)), 100).kind, "offline");
    }

    #[test]
    fn presets_of_the_server() {
        let p = |clear: Value| preset(&json!({ "id": "x", "icon": "📅", "message": "Besprechung", "clearAt": clear })).unwrap().end;
        assert_eq!(p(json!({ "type": "period", "time": 900 })), "m15");
        assert_eq!(p(json!({ "type": "period", "time": 3600 })), "h1");
        assert_eq!(p(json!({ "type": "end-of", "time": "day" })), "day");
        assert_eq!(p(Value::Null), "never");
        assert_eq!(preset(&json!({ "icon": null, "message": "x" })), None);
    }
}
