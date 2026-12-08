//! HTTP client for the Nextcloud OCS and Talk (spreed) APIs.
//!
//! One `TalkClient` per account: it owns its own connection pool and cookie jar
//! (Talk binds room sessions to the PHP session cookie), so a slow or unreachable
//! account never stalls another one.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant};

use futures_util::StreamExt;
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio_util::io::ReaderStream;

use reqwest::header::{self, HeaderMap};
use reqwest::{Method, RequestBuilder, Response, StatusCode};
use serde::Deserialize;
use serde::de::DeserializeOwned;
use sha2::{Digest, Sha256};

use crate::dnd::UserStatus;
use crate::error::{Error, Result};
use crate::models::{ChatMessage, GeoLocation, Reactions, Room, SignalingSettings};

const SPREED: &str = "/ocs/v2.php/apps/spreed/api";

/// Which platform we present ourselves as. The notifications app only routes Talk
/// pushes to devices whose user agent matches the official Talk app pattern.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Platform {
    Android,
    Ios,
    Desktop,
    Cli,
}

/// Talk version we claim in the user agent. The server (spreed
/// `CanUseTalkMiddleware`) rejects official-app user agents below a minimum version
/// with HTTP 426, and gates features on it:
/// - Android/iOS ≥ 15 required, ≥ 18 when recording consent is enforced,
///   Android ≥ 25 / iOS ≥ 23 when end-to-end encrypted calls are enabled.
/// - Desktop ≥ 1.0.0, ≥ 1.1.0 with E2EE calls.
///
/// Raise these only together with implementing the gated feature.
pub const TALK_COMPAT_MOBILE: &str = "22.0.0";
pub const TALK_COMPAT_DESKTOP: &str = "1.0.0";

impl Platform {
    pub fn user_agent(self) -> String {
        let v = crate::VERSION;
        match self {
            Platform::Android => {
                format!(
                    "Mozilla/5.0 (Android) Nextcloud-Talk v{TALK_COMPAT_MOBILE} Wolkenfunk/{v}"
                )
            }
            Platform::Ios => {
                format!("Mozilla/5.0 (iOS) Nextcloud-Talk v{TALK_COMPAT_MOBILE} Wolkenfunk/{v}")
            }
            Platform::Desktop => {
                format!(
                    "Mozilla/5.0 (Desktop) Nextcloud-Talk v{TALK_COMPAT_DESKTOP} Wolkenfunk/{v}"
                )
            }
            Platform::Cli => format!("Wolkenfunk-CLI/{v}"),
        }
    }
}

#[derive(Debug, Clone)]
pub struct Account {
    /// Base URL without trailing slash, e.g. `https://cloud.example.org`.
    pub server: String,
    pub user: String,
    pub app_password: String,
}

#[derive(Deserialize)]
struct OcsEnvelope<T> {
    ocs: OcsBody<T>,
}

#[derive(Deserialize)]
struct OcsBody<T> {
    data: T,
}

/// A hit of the server's message search.
#[derive(Debug, Clone)]
pub struct RemoteHit {
    pub token: String,
    pub message_id: i64,
    pub timestamp: i64,
    pub actor_type: String,
    pub actor_id: String,
    /// "{user}" in a one-to-one chat, else "{user} in {conversation}" (translated).
    pub title: String,
    /// The message, cut at the front with "…" when the term comes late in it.
    pub text: String,
}

/// Result of a chat poll.
#[derive(Debug, Clone, Default)]
pub struct ChatBatch {
    /// Messages in ascending id order.
    pub messages: Vec<ChatMessage>,
    /// Value of `X-Chat-Last-Given`: pass as `lastKnownMessageId` for the next call.
    pub last_given: Option<i64>,
    /// Value of `X-Chat-Last-Common-Read`.
    pub last_common_read: Option<i64>,
}

/// Result of a room list fetch.
#[derive(Debug, Clone)]
pub struct RoomsBatch {
    pub rooms: Vec<Room>,
    /// `X-Nextcloud-Talk-Modified-Before`: pass as `modified_since` for an incremental fetch.
    pub modified_before: Option<i64>,
    /// `X-Nextcloud-Talk-Hash`: when it changes, capabilities must be refetched.
    pub talk_hash: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CurrentUser {
    pub id: String,
    #[serde(rename = "displayname", default)]
    pub display_name: String,
}

/// One result of the user search (`core/autocomplete/get`).
#[derive(Debug, Clone, Deserialize)]
pub struct UserHit {
    pub id: String,
    #[serde(default)]
    pub label: String,
    #[serde(default, deserialize_with = "crate::models::string_or_null")]
    pub subline: String,
    #[serde(default)]
    pub source: String,
    #[serde(default, deserialize_with = "crate::presence::status_or_none")]
    pub status: Option<crate::presence::PeerStatus>,
}

#[derive(Clone)]
pub struct TalkClient {
    /// Shared by every clone, and swapped for a new one when its pooled connections are
    /// suspect ([`Self::fresh_connections`]).
    http: Arc<std::sync::RwLock<reqwest::Client>>,
    /// Outlives the swap, so the server session stays.
    cookies: Arc<reqwest::cookie::Jar>,
    /// HTTP/1.1 only, for websocket upgrades.
    ws_http: reqwest::Client,
    account: Account,
    platform: Platform,
}

impl TalkClient {
    pub fn new(account: Account, platform: Platform) -> Result<Self> {
        let cookies = Arc::new(reqwest::cookie::Jar::default());
        let http = base_http_builder(platform).cookie_provider(cookies.clone()).build()?;
        let ws_http = ws_http_builder(platform).build()?;
        Ok(Self {
            http: Arc::new(std::sync::RwLock::new(http)),
            cookies,
            ws_http,
            account: Account {
                server: account.server.trim_end_matches('/').to_string(),
                ..account
            },
            platform,
        })
    }

    fn http(&self) -> reqwest::Client {
        self.http.read().unwrap().clone()
    }

    /// Drops the pooled connections: the next request opens a new one. For the moment
    /// after a pause (the app slept, the device changed networks), when a kept connection
    /// may be dead without anything saying so and a request on it hangs until its timeout.
    /// Requests that are under way keep their connection.
    pub fn fresh_connections(&self) {
        if let Ok(http) = base_http_builder(self.platform).cookie_provider(self.cookies.clone()).build() {
            *self.http.write().unwrap() = http;
        }
    }

    pub fn account(&self) -> &Account {
        &self.account
    }

    fn request(&self, method: Method, path: &str) -> RequestBuilder {
        self.http()
            .request(method, format!("{}{}", self.account.server, path))
            .basic_auth(&self.account.user, Some(&self.account.app_password))
            .header("OCS-APIRequest", "true")
            .header(header::ACCEPT, "application/json")
    }

    async fn ocs<T: DeserializeOwned>(&self, rb: RequestBuilder) -> Result<(T, HeaderMap)> {
        let resp = check(rb.send().await?).await?;
        let headers = resp.headers().clone();
        let bytes = resp.bytes().await?;
        let env: OcsEnvelope<T> = serde_json::from_slice(&bytes).map_err(|e| {
            Error::Decode(format!(
                "{e} in {}",
                String::from_utf8_lossy(&bytes[..bytes.len().min(300)])
            ))
        })?;
        Ok((env.ocs.data, headers))
    }

    /// `GET /ocs/v2.php/cloud/capabilities` – raw JSON, the caller extracts what it needs.
    pub async fn capabilities(&self) -> Result<serde_json::Value> {
        let (data, _) = self
            .ocs::<serde_json::Value>(self.request(Method::GET, "/ocs/v2.php/cloud/capabilities"))
            .await?;
        Ok(data)
    }

    /// Room list. `modified_since` enables incremental sync (deletions are not reported,
    /// so do a full fetch periodically). `background` avoids marking the user online.
    pub async fn rooms(&self, modified_since: Option<i64>, background: bool) -> Result<RoomsBatch> {
        // The status of the other user of a 1:1: who is a KI agent (docs/folders.md „KI-Agenten“).
        let mut rb = self.request(Method::GET, &format!("{SPREED}/v4/room")).query(&[("includeStatus", "true")]);
        if let Some(ts) = modified_since {
            rb = rb.query(&[("modifiedSince", ts)]);
        }
        if background {
            rb = rb.query(&[("noStatusUpdate", 1)]);
        }
        let (rooms, headers) = self.ocs::<Vec<Room>>(rb).await?;
        Ok(RoomsBatch {
            rooms,
            modified_before: header_i64(&headers, "X-Nextcloud-Talk-Modified-Before"),
            talk_hash: header_str(&headers, "X-Nextcloud-Talk-Hash"),
        })
    }

    /// Long-poll for messages newer than `last_known` (returns empty on timeout).
    pub async fn poll_messages(
        &self,
        token: &str,
        last_known: i64,
        timeout_s: u32,
    ) -> Result<ChatBatch> {
        let rb = self
            .request(Method::GET, &format!("{SPREED}/v1/chat/{token}"))
            .query(&[
                ("lookIntoFuture", 1i64),
                ("lastKnownMessageId", last_known),
                ("timeout", timeout_s.min(60) as i64),
                ("limit", 100),
                ("setReadMarker", 0),
                ("markNotificationsAsRead", 0),
            ])
            // Long poll must outlive the server-side timeout.
            .timeout(Duration::from_secs(timeout_s as u64 + 15));
        self.chat_request(rb).await
    }

    /// Messages newer than `last_known`, without waiting, at most `limit` of them.
    ///
    /// Asks from one id earlier and leaves the known message out. Talk remembers per
    /// conversation for 30 s that nothing is newer than the id it was asked with and answers
    /// from that memory. A new message clears it, a new reaction does not, so a request with
    /// the very id a long poll waits on does not see a reaction before the 30 s are over
    /// (docs/chat.md „Reaktionen“).
    pub async fn newer_messages(&self, token: &str, last_known: i64, limit: usize) -> Result<ChatBatch> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v1/chat/{token}")).query(&[
            ("lookIntoFuture", 1i64),
            ("lastKnownMessageId", (last_known - 1).max(0)),
            ("timeout", 0),
            // One more for the known message that comes along.
            ("limit", (limit as i64 + 1).min(200)),
            ("setReadMarker", 0),
            ("markNotificationsAsRead", 0),
        ]);
        let mut batch = self.chat_request(rb).await?;
        batch.messages.retain(|m| m.id > last_known);
        batch.last_given = batch.last_given.filter(|id| *id > last_known);
        Ok(batch)
    }

    /// History: up to `limit` messages older than `before` (or the newest ones when `None`).
    pub async fn history(&self, token: &str, before: Option<i64>, limit: u32) -> Result<ChatBatch> {
        let mut rb = self
            .request(Method::GET, &format!("{SPREED}/v1/chat/{token}"))
            .query(&[
                ("lookIntoFuture", 0i64),
                ("limit", limit.min(200) as i64),
                ("setReadMarker", 0),
            ]);
        if let Some(id) = before {
            rb = rb.query(&[("lastKnownMessageId", id)]);
        }
        self.chat_request(rb).await
    }

    /// The messages around one message: up to `limit` before it, the message itself and
    /// up to `limit` after it (capability `chat-get-context`). Does not move the read marker.
    pub async fn message_context(&self, token: &str, message_id: i64, limit: u32) -> Result<ChatBatch> {
        let rb = self
            .request(Method::GET, &format!("{SPREED}/v1/chat/{token}/{message_id}/context"))
            .query(&[("limit", limit.min(100))]);
        self.chat_request(rb).await
    }

    /// The server's message search (unified search, provider `talk-message`): messages
    /// that contain `term` as one sequence of characters, newest first, in all
    /// conversations or in one. `cursor` is the offset of the page. The server also looks
    /// into the stored data of shared files, so not every hit contains the term as text.
    pub async fn search_messages(&self, term: &str, conversation: Option<&str>, cursor: u32, limit: u32) -> Result<Vec<RemoteHit>> {
        let mut rb = self
            .request(Method::GET, "/ocs/v2.php/search/providers/talk-message/search")
            .query(&[("term", term)])
            .query(&[("limit", limit)]);
        if cursor > 0 {
            rb = rb.query(&[("cursor", cursor)]);
        }
        if let Some(token) = conversation {
            rb = rb.query(&[("conversation", token)]);
        }
        let (data, _) = self.ocs::<serde_json::Value>(rb).await?;
        let entries = data.get("entries").and_then(|e| e.as_array()).cloned().unwrap_or_default();
        Ok(entries
            .iter()
            .filter_map(|e| {
                let text = |v: Option<&serde_json::Value>| match v {
                    Some(serde_json::Value::String(s)) => s.clone(),
                    Some(serde_json::Value::Number(n)) => n.to_string(),
                    _ => String::new(),
                };
                let attr = |k: &str| text(e.get("attributes").and_then(|a| a.get(k)));
                Some(RemoteHit {
                    token: Some(attr("conversation")).filter(|t| !t.is_empty())?,
                    message_id: attr("messageId").parse().ok()?,
                    timestamp: attr("timestamp").parse().unwrap_or(0),
                    actor_type: attr("actorType"),
                    actor_id: attr("actorId"),
                    title: text(e.get("title")),
                    text: text(e.get("subline")),
                })
            })
            .collect())
    }

    /// What was shared into a conversation, newest first: one kind (`media`, `file`,
    /// `audio`, `voice`, `recording` …), below message `before`. Messages the user cannot
    /// see are missing, so a page may be short; `last_given` is `None` at the end.
    pub async fn shared_items(&self, token: &str, kind: &str, before: Option<i64>, limit: u32) -> Result<ChatBatch> {
        let rb = self
            .request(Method::GET, &format!("{SPREED}/v1/chat/{token}/share"))
            .query(&[("objectType", kind)])
            .query(&[("lastKnownMessageId", before.unwrap_or(0)), ("limit", limit.clamp(1, 200) as i64)]);
        let (data, headers) = self.ocs::<serde_json::Value>(rb).await?;
        Ok(ChatBatch { messages: message_list(data), last_given: header_i64(&headers, "X-Chat-Last-Given"), last_common_read: None })
    }

    /// The newest shared items of every kind, newest first (at most 20 each).
    pub async fn shared_overview(&self, token: &str, limit: u32) -> Result<std::collections::HashMap<String, Vec<ChatMessage>>> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v1/chat/{token}/share/overview")).query(&[("limit", limit)]);
        let (data, _) = self.ocs::<serde_json::Value>(rb).await?;
        Ok(match data {
            serde_json::Value::Object(kinds) => kinds.into_iter().map(|(k, v)| (k, message_list(v))).collect(),
            _ => Default::default(),
        })
    }

    /// The files directly in a folder of the user; empty when there is no such folder.
    pub async fn list_folder(&self, user_id: &str, folder: &str) -> Result<Vec<DavFile>> {
        let resp = self
            .dav(propfind(), user_id, folder)
            .header("Depth", "1")
            .header(header::CONTENT_TYPE, "application/xml")
            .body(PROPFIND_FILES)
            .send()
            .await?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(Vec::new());
        }
        Ok(dav_files(&check(resp).await?.text().await?))
    }

    async fn chat_request(&self, rb: RequestBuilder) -> Result<ChatBatch> {
        let resp = rb.send().await?;
        if resp.status() == StatusCode::NOT_MODIFIED {
            return Ok(ChatBatch::default());
        }
        let resp = check(resp).await?;
        let last_given = header_i64(resp.headers(), "X-Chat-Last-Given");
        let last_common_read = header_i64(resp.headers(), "X-Chat-Last-Common-Read");
        let env: OcsEnvelope<Vec<ChatMessage>> = resp.json().await?;
        let mut messages = env.ocs.data;
        messages.sort_by_key(|m| m.id);
        Ok(ChatBatch {
            messages,
            last_given,
            last_common_read,
        })
    }

    /// Send a text message. `reference_id` lets the caller match the echo of its
    /// optimistic local message; use [`new_reference_id`].
    pub async fn send_message(
        &self,
        token: &str,
        text: &str,
        reference_id: &str,
        reply_to: Option<i64>,
    ) -> Result<ChatMessage> {
        let mut form: Vec<(&str, String)> = vec![
            ("message", text.to_string()),
            ("referenceId", reference_id.to_string()),
            ("actorDisplayName", String::new()),
        ];
        if let Some(id) = reply_to {
            form.push(("replyTo", id.to_string()));
        }
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v1/chat/{token}"))
            .form(&form);
        let msg = self.ocs::<ChatMessage>(rb).await?.0;
        fault("send")?;
        Ok(msg)
    }

    /// `POST /chat/{token}/share`: posts a place as a rich object of type `geo-location`,
    /// the form the official apps send and read. The server has no quote for it.
    pub async fn share_location(
        &self,
        token: &str,
        place: &GeoLocation,
        reference_id: &str,
    ) -> Result<ChatMessage> {
        let id = place.geo_uri();
        // The server refuses an object without a name.
        let name = if place.name.is_empty() { id.trim_start_matches("geo:") } else { place.name.as_str() };
        let meta = serde_json::json!({
            "type": "geo-location",
            "id": id,
            "name": name,
            "latitude": format!("{:.6}", place.latitude),
            "longitude": format!("{:.6}", place.longitude),
        });
        let form = [
            ("objectType", "geo-location".to_string()),
            ("objectId", id.clone()),
            ("metaData", meta.to_string()),
            ("referenceId", reference_id.to_string()),
            ("actorDisplayName", String::new()),
        ];
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v1/chat/{token}/share"))
            .form(&form);
        let msg = self.ocs::<ChatMessage>(rb).await?.0;
        fault("send")?;
        Ok(msg)
    }

    pub async fn set_read_marker(&self, token: &str, last_read: i64) -> Result<()> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v1/chat/{token}/read"))
            .form(&[("lastReadMessage", last_read)]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// The read marker goes before the newest message (any author).
    pub async fn mark_unread(&self, token: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v1/chat/{token}/read"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// `PUT /chat/{token}/{messageId}`: replaces the text of a message (the caption of a
    /// file). Returns the hidden system message whose `parent` is the new version,
    /// without its quote and without the own reactions.
    pub async fn edit_message(&self, token: &str, message_id: i64, text: &str) -> Result<ChatMessage> {
        let rb = self
            .request(Method::PUT, &format!("{SPREED}/v1/chat/{token}/{message_id}"))
            .form(&[("message", text)]);
        Ok(self.ocs::<ChatMessage>(rb).await?.0)
    }

    /// `DELETE /chat/{token}/{messageId}`: deletes a message for everybody. Returns the
    /// hidden system message whose `parent` is the deleted message.
    pub async fn delete_message(&self, token: &str, message_id: i64) -> Result<ChatMessage> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v1/chat/{token}/{message_id}"));
        Ok(self.ocs::<ChatMessage>(rb).await?.0)
    }

    /// Whether the server's speech recognition (`core:audio2text`) is there for this user.
    pub async fn can_transcribe(&self) -> Result<bool> {
        match self.ocs::<serde_json::Value>(self.request(Method::GET, "/ocs/v2.php/taskprocessing/tasktypes")).await {
            Ok((data, _)) => Ok(data.pointer("/types/core:audio2text").is_some()),
            // Older servers, or not for this account.
            Err(Error::NotFound | Error::Http { .. }) => Ok(false),
            Err(e) => Err(e),
        }
    }

    /// Hands an audio file to the server's speech recognition; returns the task id.
    pub async fn schedule_transcription(&self, file_id: i64) -> Result<i64> {
        let rb = self.request(Method::POST, "/ocs/v2.php/taskprocessing/schedule").json(&serde_json::json!({
            "input": {"input": file_id}, "type": "core:audio2text", "appId": "wolkenfunk", "customId": "",
        }));
        let (data, _) = self.ocs::<serde_json::Value>(rb).await?;
        data.pointer("/task/id").and_then(|v| v.as_i64()).ok_or_else(|| Error::Decode("task without id".into()))
    }

    /// `None` while it runs, else the text; `Some(None)` when it failed.
    pub async fn transcription(&self, task: i64) -> Result<Option<Option<String>>> {
        let rb = self.request(Method::GET, &format!("/ocs/v2.php/taskprocessing/task/{task}"));
        let (data, _) = self.ocs::<serde_json::Value>(rb).await?;
        Ok(match data.pointer("/task/status").and_then(|s| s.as_str()) {
            Some("STATUS_SUCCESSFUL") => {
                Some(data.pointer("/task/output/output").and_then(|o| o.as_str()).map(|o| o.trim().to_string()))
            }
            Some("STATUS_SCHEDULED" | "STATUS_RUNNING") => None,
            _ => Some(None),
        })
    }

    /// `POST /reaction/{token}/{messageId}`: adds a reaction. Returns all reactions of
    /// the message afterwards.
    pub async fn add_reaction(&self, token: &str, message_id: i64, emoji: &str) -> Result<Reactions> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v1/reaction/{token}/{message_id}"))
            .form(&[("reaction", emoji)]);
        Ok(self.ocs::<Reactions>(rb).await?.0)
    }

    /// `DELETE /reaction/{token}/{messageId}`: removes an own reaction. Returns all
    /// reactions of the message afterwards (`NotFound` when it was not there).
    pub async fn remove_reaction(&self, token: &str, message_id: i64, emoji: &str) -> Result<Reactions> {
        let rb = self
            .request(Method::DELETE, &format!("{SPREED}/v1/reaction/{token}/{message_id}"))
            .query(&[("reaction", emoji)]);
        Ok(self.ocs::<Reactions>(rb).await?.0)
    }

    /// `GET /reaction/{token}/{messageId}`: who reacted with what.
    pub async fn reactions(&self, token: &str, message_id: i64) -> Result<Reactions> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v1/reaction/{token}/{message_id}"));
        Ok(self.ocs::<Reactions>(rb).await?.0)
    }

    /// Join a conversation (creates a Talk session). Returns the session id used for signaling.
    pub async fn join_room(&self, token: &str, force: bool) -> Result<String> {
        Ok(self.join_room_data(token, force).await?.0)
    }

    /// Like [`Self::join_room`], also returns the room data of the response (with
    /// `participantType`, `callRecording`, `recordingConsent` of this session).
    pub async fn join_room_data(&self, token: &str, force: bool) -> Result<(String, serde_json::Value)> {
        let rb = self
            .request(
                Method::POST,
                &format!("{SPREED}/v4/room/{token}/participants/active"),
            )
            .form(&[("force", if force { "true" } else { "false" })]);
        let (data, _) = self.ocs::<serde_json::Value>(rb).await?;
        let session = data
            .get("sessionId")
            .and_then(|v| v.as_str())
            .map(str::to_string)
            .ok_or_else(|| Error::Decode("join response without sessionId".into()))?;
        Ok((session, data))
    }

    pub async fn leave_room(&self, token: &str) -> Result<()> {
        let rb = self.request(
            Method::DELETE,
            &format!("{SPREED}/v4/room/{token}/participants/active"),
        );
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// The authenticated user (`id` may differ from the login name, e.g. e-mail logins).
    pub async fn current_user(&self) -> Result<CurrentUser> {
        let (data, _) = self
            .ocs::<CurrentUser>(self.request(Method::GET, "/ocs/v2.php/cloud/user"))
            .await?;
        Ok(data)
    }

    /// Conversation avatar (image bytes plus content type). Talk renders initials or
    /// the other user's avatar for 1:1 rooms, so this works for every room type.
    pub async fn room_avatar(&self, token: &str, dark: bool) -> Result<(Vec<u8>, String)> {
        let path = if dark {
            format!("{SPREED}/v1/room/{token}/avatar/dark")
        } else {
            format!("{SPREED}/v1/room/{token}/avatar")
        };
        let resp = check(self.request(Method::GET, &path).send().await?).await?;
        let content_type = header_str(resp.headers(), "content-type")
            .unwrap_or_else(|| "application/octet-stream".into());
        Ok((resp.bytes().await?.to_vec(), content_type))
    }

    /// Avatar of a user (call tiles). 256 px, server-rendered initials as fallback.
    pub async fn user_avatar(&self, user_id: &str, dark: bool) -> Result<(Vec<u8>, String)> {
        let user = encode_segment(user_id);
        let path = if dark {
            format!("/index.php/avatar/{user}/256/dark")
        } else {
            format!("/index.php/avatar/{user}/256")
        };
        let resp = check(self.request(Method::GET, &path).send().await?).await?;
        let content_type = header_str(resp.headers(), "content-type")
            .unwrap_or_else(|| "application/octet-stream".into());
        Ok((resp.bytes().await?.to_vec(), content_type))
    }

    /// Exchanges a login password for a new app password (`core/getapppassword`).
    pub async fn get_app_password(&self) -> Result<String> {
        let rb = self.request(Method::GET, "/ocs/v2.php/core/getapppassword");
        let (data, _) = self.ocs::<serde_json::Value>(rb).await?;
        data["apppassword"]
            .as_str()
            .map(str::to_string)
            .ok_or_else(|| Error::Decode("no app password".into()))
    }

    /// Revokes the app password this client uses (sign-out). Afterwards every call fails
    /// with `Unauthorized`.
    pub async fn revoke_app_password(&self) -> Result<()> {
        let rb = self.request(Method::DELETE, "/ocs/v2.php/core/apppassword");
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Uploads a local file into `folder` (e.g. `/Talk`) of `user_id`'s files and returns
    /// its path relative to the user root (`/Talk/name.jpg`). Never overwrites: an existing
    /// name gets a ` (2)`, ` (3)` … suffix. Creates the folder when it is missing.
    /// One-shot helper; the outbox uses the resumable building blocks below.
    pub async fn upload(
        &self,
        user_id: &str,
        local_path: &str,
        folder: &str,
        name: &str,
        mime: &str,
    ) -> Result<String> {
        let folder = format!("/{}", folder.trim_matches('/'));
        let mut created_folder = false;
        let mut attempt = 1;
        loop {
            let remote = remote_path(&folder, name, attempt);
            match self.put_file(user_id, &remote, local_path, mime, None).await? {
                PutOutcome::Created => return Ok(remote),
                PutOutcome::Exists if attempt < 100 => attempt += 1,
                PutOutcome::ParentMissing if !created_folder => {
                    self.mkcol_all(user_id, &folder).await?;
                    created_folder = true;
                }
                other => return Err(Error::Decode(format!("upload failed: {other:?}"))),
            }
        }
    }

    /// Single WebDAV PUT of a whole local file to `remote` (path below the user root).
    /// Never overwrites (`If-None-Match: *`). `progress` receives the number of bytes
    /// handed to the network, chunk by chunk.
    pub async fn put_file(
        &self,
        user_id: &str,
        remote: &str,
        local_path: &str,
        mime: &str,
        progress: Option<Progress>,
    ) -> Result<PutOutcome> {
        let (file, len) = open_local(local_path).await?;
        let rb = self
            .dav(Method::PUT, user_id, remote)
            .header(header::CONTENT_TYPE, mime)
            // Nextcloud behind PHP-FPM stores chunked transfer-encoded uploads as empty
            // files: always send the length.
            .header(header::CONTENT_LENGTH, len)
            .header(header::IF_NONE_MATCH, "*")
            .timeout(UPLOAD_TIMEOUT);
        let (body, watch) = file_body(file, len, progress);
        let resp = stall_guard(rb.body(body).send(), watch).await?;
        Ok(match resp.status() {
            s if s.is_success() => {
                fault("put")?;
                PutOutcome::Created
            }
            StatusCode::PRECONDITION_FAILED => PutOutcome::Exists,
            StatusCode::NOT_FOUND | StatusCode::CONFLICT => PutOutcome::ParentMissing,
            _ => return Err(check(resp).await.err().unwrap_or(Error::NotFound)),
        })
    }

    /// Size of a file below the user root, `None` when it does not exist.
    pub async fn stat(&self, user_id: &str, remote: &str) -> Result<Option<u64>> {
        let resp = self
            .dav(propfind(), user_id, remote)
            .header("Depth", "0")
            .header(header::CONTENT_TYPE, "application/xml")
            .body(PROPFIND_LENGTH)
            .send()
            .await?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        let xml = check(resp).await?.text().await?;
        Ok(Some(
            dav_responses(&xml).first().and_then(|r| r.1).unwrap_or(0),
        ))
    }

    /// Creates `folder` and its parents (existing ones are fine).
    pub async fn mkcol_all(&self, user_id: &str, folder: &str) -> Result<()> {
        let mut path = String::new();
        for seg in folder.split('/').filter(|s| !s.is_empty()) {
            path.push('/');
            path.push_str(seg);
            let resp = self.dav(mkcol(), user_id, &path).send().await?;
            // 405: already exists.
            if !resp.status().is_success() && resp.status() != StatusCode::METHOD_NOT_ALLOWED {
                check(resp).await?;
            }
        }
        Ok(())
    }

    // --- chunked upload v2 (resumable, for large files) ------------------------------
    //
    // MKCOL uploads/{user}/{id} → PUT …/{n} per chunk → MOVE …/.file to the target.
    // Chunks live on the server until assembled (or cleaned up after about a day), so an
    // interrupted upload continues with the missing chunks only. The final MOVE is
    // atomic: the file appears completely or not at all.

    /// Starts a chunked upload session for the target `remote`. Existing sessions are fine.
    pub async fn chunk_begin(&self, user_id: &str, upload_id: &str, remote: &str) -> Result<()> {
        let resp = self
            .uploads(mkcol(), user_id, upload_id, None)
            .header("Destination", self.dav_url(user_id, remote))
            .send()
            .await?;
        if !resp.status().is_success() && resp.status() != StatusCode::METHOD_NOT_ALLOWED {
            check(resp).await?;
        }
        Ok(())
    }

    /// Chunks already on the server as (number, size); `None` when the session is gone.
    pub async fn chunk_list(&self, user_id: &str, upload_id: &str) -> Result<Option<Vec<(u32, u64)>>> {
        let resp = self
            .uploads(propfind(), user_id, upload_id, None)
            .header("Depth", "1")
            .header(header::CONTENT_TYPE, "application/xml")
            .body(PROPFIND_LENGTH)
            .send()
            .await?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        let xml = check(resp).await?.text().await?;
        Ok(Some(
            dav_responses(&xml)
                .into_iter()
                .filter_map(|(href, len)| {
                    let n = href.trim_end_matches('/').rsplit('/').next()?.parse().ok()?;
                    Some((n, len.unwrap_or(0)))
                })
                .collect(),
        ))
    }

    /// Uploads bytes `offset..offset+len` of `local_path` as chunk number `n` (1-based).
    #[allow(clippy::too_many_arguments)]
    pub async fn chunk_put(
        &self,
        user_id: &str,
        upload_id: &str,
        n: u32,
        local_path: &str,
        offset: u64,
        len: u64,
        remote: &str,
        total: u64,
        progress: Option<Progress>,
    ) -> Result<()> {
        let (mut file, _) = open_local(local_path).await?;
        file.seek(std::io::SeekFrom::Start(offset))
            .await
            .map_err(|e| Error::LocalFile(format!("{local_path}: {e}")))?;
        let rb = self
            .uploads(Method::PUT, user_id, upload_id, Some(&n.to_string()))
            .header(header::CONTENT_LENGTH, len)
            .header("Destination", self.dav_url(user_id, remote))
            .header("OC-Total-Length", total)
            .timeout(UPLOAD_TIMEOUT);
        let (body, watch) = file_body(file, len, progress);
        check(stall_guard(rb.body(body).send(), watch).await?).await?;
        fault(&format!("chunk{n}"))?;
        Ok(())
    }

    /// Assembles the uploaded chunks into `remote`. `Exists` when the target appeared
    /// meanwhile (pick another name and call again).
    pub async fn chunk_finish(
        &self,
        user_id: &str,
        upload_id: &str,
        remote: &str,
        total: u64,
    ) -> Result<PutOutcome> {
        let resp = self
            .uploads(Method::from_bytes(b"MOVE").unwrap(), user_id, upload_id, Some(".file"))
            .header("Destination", self.dav_url(user_id, remote))
            .header("OC-Total-Length", total)
            .header("Overwrite", "F")
            // Assembling large files takes a while on the server.
            .timeout(UPLOAD_TIMEOUT)
            .send()
            .await?;
        Ok(match resp.status() {
            s if s.is_success() => {
                fault("move")?;
                PutOutcome::Created
            }
            StatusCode::PRECONDITION_FAILED => PutOutcome::Exists,
            StatusCode::CONFLICT => PutOutcome::ParentMissing,
            _ => return Err(check(resp).await.err().unwrap_or(Error::NotFound)),
        })
    }

    /// Drops a chunked upload session (best effort).
    pub async fn chunk_abort(&self, user_id: &str, upload_id: &str) -> Result<()> {
        let resp = self.uploads(Method::DELETE, user_id, upload_id, None).send().await?;
        if resp.status() != StatusCode::NOT_FOUND {
            check(resp).await?;
        }
        Ok(())
    }

    fn dav_url(&self, user_id: &str, path: &str) -> String {
        format!(
            "{}/remote.php/dav/files/{}{}",
            self.account.server,
            encode_segment(user_id),
            encode_path(path)
        )
    }

    fn dav(&self, method: Method, user_id: &str, path: &str) -> RequestBuilder {
        self.http()
            .request(method, self.dav_url(user_id, path))
            .basic_auth(&self.account.user, Some(&self.account.app_password))
    }

    fn uploads(&self, method: Method, user_id: &str, upload_id: &str, item: Option<&str>) -> RequestBuilder {
        let mut url = format!(
            "{}/remote.php/dav/uploads/{}/{}",
            self.account.server,
            encode_segment(user_id),
            encode_segment(upload_id)
        );
        if let Some(i) = item {
            url.push('/');
            url.push_str(&encode_segment(i));
        }
        self.http()
            .request(method, url)
            .basic_auth(&self.account.user, Some(&self.account.app_password))
    }

    /// Whether `path` (below the user root) is already shared into conversation `token`.
    /// Used before re-posting a file whose share request may have reached the server.
    pub async fn is_shared_to_room(&self, path: &str, token: &str) -> Result<bool> {
        let rb = self
            .request(Method::GET, "/ocs/v2.php/apps/files_sharing/api/v1/shares")
            .query(&[("path", path), ("reshares", "false")]);
        let shares = match self.ocs::<Vec<serde_json::Value>>(rb).await {
            Ok((s, _)) => s,
            Err(Error::NotFound) => return Ok(false),
            Err(e) => return Err(e),
        };
        Ok(shares.iter().any(|s| {
            s.get("share_type").and_then(|t| t.as_i64()) == Some(10)
                && s.get("share_with").and_then(|w| w.as_str()) == Some(token)
        }))
    }

    /// Shares an uploaded file into a conversation; Talk posts it as a file message.
    /// `reference_id` lets the caller match the echo like for text messages.
    pub async fn share_to_room(
        &self,
        token: &str,
        path: &str,
        reference_id: &str,
        caption: Option<&str>,
        reply_to: Option<i64>,
        voice: bool,
    ) -> Result<()> {
        let mut meta = serde_json::Map::new();
        // Talk keeps "voice-message" only for audio/mpeg and audio/wav files.
        let kind = if voice { "voice-message" } else { "comment" };
        meta.insert("messageType".into(), kind.into());
        if let Some(c) = caption.map(str::trim).filter(|c| !c.is_empty()) {
            meta.insert("caption".into(), c.into());
        }
        if let Some(id) = reply_to {
            meta.insert("replyTo".into(), id.into());
        }
        let rb = self
            .request(Method::POST, "/ocs/v2.php/apps/files_sharing/api/v1/shares")
            .form(&[
                ("shareType", "10".to_string()),
                ("shareWith", token.to_string()),
                ("path", path.to_string()),
                ("referenceId", reference_id.to_string()),
                ("talkMetaData", serde_json::Value::Object(meta).to_string()),
            ]);
        self.ocs::<serde_json::Value>(rb).await?;
        fault("share")
    }

    /// Posts a file of a call recording like Talk's own "share to chat" (read-only, with
    /// the type of a recording), but without notifying anybody.
    pub async fn share_recording(&self, token: &str, path: &str, video: bool) -> Result<()> {
        let kind = if video { "record-video" } else { "record-audio" };
        let rb = self.request(Method::POST, "/ocs/v2.php/apps/files_sharing/api/v1/shares").form(&[
            ("shareType", "10"),
            ("shareWith", token),
            ("path", path),
            ("permissions", "1"),
            ("referenceId", &new_reference_id()),
            ("talkMetaData", &serde_json::json!({"messageType": kind, "silent": true}).to_string()),
        ]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// WebDAV GET of a file below the user root, from byte `offset` on (`Range`). The
    /// caller streams the body; 206 means resumed, 200 the whole file, 416 a bad offset.
    pub async fn download(&self, user_id: &str, remote: &str, offset: u64) -> Result<Response> {
        let mut rb = self.dav(Method::GET, user_id, remote).timeout(UPLOAD_TIMEOUT);
        if offset > 0 {
            rb = rb.header(header::RANGE, format!("bytes={offset}-"));
        }
        let resp = rb.send().await?;
        if resp.status() == StatusCode::RANGE_NOT_SATISFIABLE {
            return Ok(resp);
        }
        check(resp).await
    }

    /// Server-rendered preview of a file, fitting into `width`×`height` (aspect kept).
    pub async fn file_preview(&self, file_id: &str, width: u32, height: u32) -> Result<Vec<u8>> {
        let rb = self.request(Method::GET, "/index.php/core/preview").query(&[
            ("fileId", file_id.to_string()),
            ("x", width.to_string()),
            ("y", height.to_string()),
            ("a", "1".to_string()),
            ("forceIcon", "0".to_string()),
        ]);
        let resp = check(rb.send().await?).await?;
        Ok(resp.bytes().await?.to_vec())
    }

    /// Talk attachment folder of the current user (`/Talk` unless configured otherwise).
    pub async fn attachment_folder(&self) -> Result<String> {
        let caps = self.capabilities().await?;
        Ok(caps
            .pointer("/capabilities/spreed/config/attachments/folder")
            .and_then(|v| v.as_str())
            .filter(|f| !f.is_empty())
            .unwrap_or("/Talk")
            .to_string())
    }

    /// Signaling settings incl. ticket/JWT and fresh TURN credentials. Fetch before every connect.
    pub async fn signaling_settings(&self, token: Option<&str>) -> Result<SignalingSettings> {
        let mut rb = self.request(Method::GET, &format!("{SPREED}/v3/signaling/settings"));
        if let Some(t) = token {
            rb = rb.query(&[("token", t)]);
        }
        Ok(self.ocs::<SignalingSettings>(rb).await?.0)
    }
}

// --- calls ---------------------------------------------------------------------------

/// `GET call/{token}/notification-state` result (capability `call-notification-state-api`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RingState {
    /// Keep ringing.
    Ringing,
    /// The caller gave up: missed call.
    Missed,
    /// Stop: answered (here or on another device), call over or room gone.
    Dismiss,
}

impl TalkClient {
    /// Joins the call of a conversation (requires `join_room` with the same cookie jar).
    /// `flags`: 1 in call | 2 audio | 4 video. `silent`: nobody is notified.
    /// `recording_consent`: the user agreed to being recorded (required when the server
    /// asks for consent, see `CallView::recording_consent_pending`).
    pub async fn join_call(&self, token: &str, flags: u32, silent: bool, recording_consent: bool) -> Result<()> {
        let mut form = vec![("flags", flags.to_string()), ("silent", silent.to_string())];
        if recording_consent {
            form.push(("recordingConsent", "true".into()));
        }
        let rb = self.request(Method::POST, &format!("{SPREED}/v4/call/{token}")).form(&form);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Leaves the call; `all` ends it for everybody (moderators only).
    pub async fn leave_call(&self, token: &str, all: bool) -> Result<()> {
        let mut rb = self.request(Method::DELETE, &format!("{SPREED}/v4/call/{token}"));
        if all {
            rb = rb.form(&[("all", "true")]);
        }
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Who is in the call: `[{actorType, actorId, displayName, sessionId, …}]`.
    pub async fn call_peers(&self, token: &str) -> Result<Vec<serde_json::Value>> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v4/call/{token}"));
        Ok(self.ocs::<Vec<serde_json::Value>>(rb).await?.0)
    }

    pub async fn ring_state(&self, token: &str) -> Result<RingState> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v4/call/{token}/notification-state"));
        let resp = rb.send().await?;
        match resp.status().as_u16() {
            200 => Ok(RingState::Ringing),
            201 => Ok(RingState::Missed),
            404 => Ok(RingState::Dismiss),
            401 => Err(Error::Unauthorized),
            _ => Err(check(resp).await.err().unwrap_or(Error::Decode("ring state".into()))),
        }
    }

    /// One conversation (fresh, e.g. `hasCall`, `type`, `displayName`).
    pub async fn room(&self, token: &str) -> Result<Room> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v4/room/{token}"));
        Ok(self.ocs::<Room>(rb).await?.0)
    }

    /// Participants of a conversation (`[{actorId, displayName, sessionIds, inCall, …}]`).
    pub async fn participants(&self, token: &str) -> Result<Vec<serde_json::Value>> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v4/room/{token}/participants"));
        Ok(self.ocs::<Vec<serde_json::Value>>(rb).await?.0)
    }

    // --- conversations and members (docs/groups.md) ----------------------------------

    /// `POST /room`: a group conversation (`invite` empty) or a one-to-one with the user
    /// `invite` (an existing one is returned). `users` are added right away
    /// (`conversation-creation-all`).
    pub async fn create_room(&self, room_type: u8, name: &str, invite: &str, users: &[String]) -> Result<Room> {
        let mut form: Vec<(String, String)> = vec![("roomType".into(), room_type.to_string())];
        if !name.is_empty() {
            form.push(("roomName".into(), name.to_string()));
        }
        if !invite.is_empty() {
            form.push(("invite".into(), invite.to_string()));
        }
        for u in users {
            form.push(("participants[users][]".into(), u.clone()));
        }
        let rb = self.request(Method::POST, &format!("{SPREED}/v4/room")).form(&form);
        Ok(self.ocs::<Room>(rb).await?.0)
    }

    /// Users matching `search` (all users the server lets us list when empty).
    pub async fn search_users(&self, search: &str, limit: u32) -> Result<Vec<UserHit>> {
        let rb = self
            .request(Method::GET, "/ocs/v2.php/core/autocomplete/get")
            .query(&[
                ("search", search),
                ("itemType", "call"),
                ("itemId", "new"),
                ("shareTypes[]", "0"),
            ])
            .query(&[("limit", limit)]);
        Ok(self.ocs::<Vec<UserHit>>(rb).await?.0)
    }

    /// Who can be mentioned in a conversation and matches `search` (everybody when empty):
    /// people, groups, teams, guests and, where allowed, everybody (`source: calls`).
    /// The server sorts who wrote last first and ignores a limit.
    pub async fn mention_suggestions(&self, token: &str, search: &str) -> Result<Vec<crate::mentions::MentionSuggestion>> {
        let rb = self
            .request(Method::GET, &format!("{SPREED}/v1/chat/{token}/mentions"))
            .query(&[("search", search), ("includeStatus", "false")]);
        Ok(self.ocs(rb).await?.0)
    }

    /// Members of a conversation, typed (users, groups, guests …).
    pub async fn members(&self, token: &str) -> Result<Vec<crate::models::Participant>> {
        let rb = self
            .request(Method::GET, &format!("{SPREED}/v4/room/{token}/participants"))
            .query(&[("includeStatus", "true")]);
        Ok(self.ocs(rb).await?.0)
    }

    /// Adds a user to a conversation (moderators).
    pub async fn add_participant(&self, token: &str, user_id: &str) -> Result<()> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v4/room/{token}/participants"))
            .form(&[("newParticipant", user_id), ("source", "users")]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Removes someone from a conversation (moderators; not other moderators' owner).
    pub async fn remove_attendee(&self, token: &str, attendee_id: i64) -> Result<()> {
        let rb = self
            .request(Method::DELETE, &format!("{SPREED}/v4/room/{token}/attendees"))
            .query(&[("attendeeId", attendee_id)]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Promotes (`true`) or demotes an attendee as moderator.
    pub async fn set_moderator(&self, token: &str, attendee_id: i64, moderator: bool) -> Result<()> {
        let method = if moderator { Method::POST } else { Method::DELETE };
        let rb = self.request(method, &format!("{SPREED}/v4/room/{token}/moderators"));
        let rb = if moderator {
            rb.form(&[("attendeeId", attendee_id)])
        } else {
            rb.query(&[("attendeeId", attendee_id)])
        };
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    pub async fn rename_room(&self, token: &str, name: &str) -> Result<()> {
        let rb = self
            .request(Method::PUT, &format!("{SPREED}/v4/room/{token}"))
            .form(&[("roomName", name)]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    pub async fn set_description(&self, token: &str, description: &str) -> Result<()> {
        let rb = self
            .request(Method::PUT, &format!("{SPREED}/v4/room/{token}/description"))
            .form(&[("description", description)]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Sets the conversation picture (square PNG/JPEG).
    pub async fn upload_room_avatar(&self, token: &str, jpeg: Vec<u8>) -> Result<()> {
        let part = reqwest::multipart::Part::bytes(jpeg)
            .file_name("avatar.jpg")
            .mime_str("image/jpeg")?;
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v1/room/{token}/avatar"))
            .multipart(reqwest::multipart::Form::new().part("file", part));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    pub async fn delete_room_avatar(&self, token: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v1/room/{token}/avatar"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Joining by link on (type 3, public) or off (type 2).
    pub async fn set_public(&self, token: &str, public: bool) -> Result<()> {
        let method = if public { Method::POST } else { Method::DELETE };
        let rb = self.request(method, &format!("{SPREED}/v4/room/{token}/public"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// 1 always, 2 mentions only, 3 never (0 server default).
    pub async fn set_notification_level(&self, token: &str, level: u8) -> Result<()> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v4/room/{token}/notify"))
            .form(&[("level", level)]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Leaves the conversation for good (unlike [`Self::leave_room`], which only ends the
    /// session). 400 when we are its last moderator.
    pub async fn leave_conversation(&self, token: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v4/room/{token}/participants/self"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Deletes the conversation for everybody (moderators).
    pub async fn delete_room(&self, token: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v4/room/{token}"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    // --- categories (conversation tags, docs/folders.md) ---------------------------

    /// All our categories, including the built-in `favorites` and `other` (the server
    /// creates those on the first call).
    pub async fn tags(&self) -> Result<Vec<crate::models::ConversationTag>> {
        let rb = self.request(Method::GET, &format!("{SPREED}/v4/tags"));
        Ok(self.ocs(rb).await?.0)
    }

    /// 400 `{"error":"name"}` empty, too long or taken; `{"error":"limit"}` too many.
    pub async fn create_tag(&self, name: &str) -> Result<crate::models::ConversationTag> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v4/tags"))
            .json(&serde_json::json!({ "name": name }));
        Ok(self.ocs(rb).await?.0)
    }

    /// Own categories only (400 `type` for the built-in ones).
    pub async fn rename_tag(&self, id: &str, name: &str) -> Result<crate::models::ConversationTag> {
        let rb = self
            .request(Method::PUT, &format!("{SPREED}/v4/tags/{id}"))
            .json(&serde_json::json!({ "name": name }));
        Ok(self.ocs(rb).await?.0)
    }

    /// Own categories only; their conversations lose the category.
    pub async fn delete_tag(&self, id: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v4/tags/{id}"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// New order of all categories (built-in ones included); returns them all.
    pub async fn reorder_tags(&self, ordered_ids: &[String]) -> Result<Vec<crate::models::ConversationTag>> {
        let rb = self
            .request(Method::PUT, &format!("{SPREED}/v4/tags/reorder"))
            .json(&serde_json::json!({ "orderedIds": ordered_ids }));
        Ok(self.ocs(rb).await?.0)
    }

    /// Sets one of our user settings on the server (`provisioning_api`, the way Talk-Web
    /// saves its settings). 400: the server does not take this key or value.
    pub async fn set_user_config(&self, key: &str, value: &str) -> Result<()> {
        let rb = self
            .request(Method::POST, &format!("/ocs/v2.php/apps/provisioning_api/api/v1/config/users/spreed/{key}"))
            .json(&serde_json::json!({ "configValue": value }));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Favorite on (`POST`) or off (`DELETE`).
    pub async fn set_favorite(&self, token: &str, on: bool) -> Result<()> {
        let method = if on { Method::POST } else { Method::DELETE };
        let rb = self.request(method, &format!("{SPREED}/v4/room/{token}/favorite"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Replaces the categories of one conversation (empty: none); returns the conversation.
    pub async fn set_room_tags(&self, token: &str, tag_ids: &[String]) -> Result<Room> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v4/room/{token}/tags"))
            .json(&serde_json::json!({ "tagIds": tag_ids }));
        Ok(self.ocs(rb).await?.0)
    }

    /// Starts recording the running call (moderators). `video`: the recording server
    /// records the call view (avatars, screen shares); otherwise audio only.
    pub async fn start_recording(&self, token: &str, video: bool) -> Result<()> {
        let rb = self
            .request(Method::POST, &format!("{SPREED}/v1/recording/{token}"))
            .form(&[("status", if video { "1" } else { "2" })]);
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    pub async fn stop_recording(&self, token: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{SPREED}/v1/recording/{token}"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Runs an action of a notification (`actions[].link` with its `type`). Only links on
    /// our own server are followed.
    pub async fn notification_action(&self, method: &str, link: &str) -> Result<()> {
        let path = link
            .strip_prefix(self.account.server.trim_end_matches('/'))
            .filter(|p| p.starts_with('/'))
            .ok_or_else(|| Error::Decode(format!("action link on another server: {link}")))?;
        let method = Method::from_bytes(method.to_ascii_uppercase().as_bytes())
            .map_err(|_| Error::Decode(format!("action method {method}")))?;
        self.ocs::<serde_json::Value>(self.request(method, path)).await?;
        Ok(())
    }

    /// Deletes one notification of the user.
    pub async fn dismiss_notification(&self, id: i64) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("/ocs/v2.php/apps/notifications/api/v2/notifications/{id}"));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Notifications of the user (notifications app v2), newest first.
    pub async fn notifications(&self) -> Result<Vec<serde_json::Value>> {
        let rb = self.request(Method::GET, "/ocs/v2.php/apps/notifications/api/v2/notifications");
        Ok(self.ocs::<Vec<serde_json::Value>>(rb).await?.0)
    }

    /// Opens a websocket (signaling, notify_push) with the same TLS setup as the API.
    pub async fn websocket(&self, url: &str) -> Result<crate::call::ws::WebSocket> {
        crate::call::ws::connect(&self.ws_http, url).await
    }
}

// --- push ----------------------------------------------------------------------------

const PUSH_API: &str = "/ocs/v2.php/apps/notifications/api/v2/push";

impl TalkClient {
    /// `POST notifications/api/v2/push`: status 200 (unchanged) or 201 (new, register at
    /// the proxy) and `{publicKey, deviceIdentifier, signature}`.
    pub async fn register_push_device(&self, token_hash: &str, device_public_key: &str, proxy: &str) -> Result<(u16, serde_json::Value)> {
        let rb = self
            .request(Method::POST, PUSH_API)
            .form(&[("pushTokenHash", token_hash), ("devicePublicKey", device_public_key), ("proxyServer", proxy)]);
        let resp = check(rb.send().await?).await?;
        let status = resp.status().as_u16();
        let env: OcsEnvelope<serde_json::Value> = resp.json().await?;
        Ok((status, env.ocs.data))
    }

    // --- own status and working hours (docs/do-not-disturb.md) ---------------------

    /// The user's own status. [`Error::NotFound`] when there never was one, or when the
    /// server has no user status app.
    pub async fn user_status(&self) -> Result<UserStatus> {
        let (data, _) = self.ocs::<serde_json::Value>(self.request(Method::GET, USER_STATUS)).await?;
        let text = |key: &str| data[key].as_str().filter(|v| !v.is_empty()).map(str::to_string);
        Ok(UserStatus {
            status: text("status").unwrap_or_default(),
            message_id: text("messageId"),
            message: text("message"),
            icon: text("icon"),
            clear_at: data["clearAt"].as_i64(),
            by_hand: data["statusIsUserDefined"].as_bool() == Some(true),
        })
    }

    pub async fn set_user_status(&self, status: &str) -> Result<()> {
        let rb = self
            .request(Method::PUT, &format!("{USER_STATUS}/status"))
            .json(&serde_json::json!({ "statusType": status }));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// "online" or "away" from this device. The server keeps a status set by hand.
    pub async fn heartbeat(&self, status: &str) -> Result<()> {
        let rb = self
            .request(Method::PUT, "/ocs/v2.php/apps/user_status/api/v1/heartbeat")
            .json(&serde_json::json!({ "status": status }));
        check(rb.send().await?).await.map(|_| ())
    }

    /// The suggestions of the server, in the language of the user.
    pub async fn predefined_statuses(&self) -> Result<Vec<serde_json::Value>> {
        let rb = self.request(Method::GET, "/ocs/v2.php/apps/user_status/api/v1/predefined_statuses/");
        Ok(self.ocs(rb).await?.0)
    }

    /// At `clear_at` the server clears the message and the status.
    pub async fn set_status_message(&self, icon: Option<&str>, message: Option<&str>, clear_at: Option<i64>) -> Result<()> {
        let rb = self
            .request(Method::PUT, &format!("{USER_STATUS}/message/custom"))
            .json(&serde_json::json!({ "statusIcon": icon, "message": message, "clearAt": clear_at }));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    pub async fn clear_status_message(&self) -> Result<()> {
        self.ocs::<serde_json::Value>(self.request(Method::DELETE, &format!("{USER_STATUS}/message"))).await?;
        Ok(())
    }

    /// Back to the status before the server's own one with this message.
    pub async fn revert_status(&self, message_id: &str) -> Result<()> {
        let rb = self.request(Method::DELETE, &format!("{USER_STATUS}/revert/{}", encode_segment(message_id)));
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    fn inbox(&self, method: &[u8], user_id: &str, body: String) -> RequestBuilder {
        let url = format!("{}/remote.php/dav/calendars/{}/inbox", self.account.server, encode_segment(user_id));
        self.http()
            .request(Method::from_bytes(method).unwrap(), url)
            .basic_auth(&self.account.user, Some(&self.account.app_password))
            .header("Depth", "0")
            .header(header::CONTENT_TYPE, "application/xml; charset=utf-8")
            .body(body)
    }

    /// The working hours as iCalendar; empty when none are set.
    pub async fn availability(&self, user_id: &str) -> Result<String> {
        let body = r#"<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><c:calendar-availability xmlns:c="urn:ietf:params:xml:ns:caldav"/></d:prop></d:propfind>"#;
        let xml = check(self.inbox(b"PROPFIND", user_id, body.into()).send().await?).await?.text().await?;
        Ok(availability_text(&xml))
    }

    pub async fn set_availability(&self, user_id: &str, ical: &str) -> Result<()> {
        let body = format!(
            r#"<?xml version="1.0"?><d:propertyupdate xmlns:d="DAV:"><d:set><d:prop><c:calendar-availability xmlns:c="urn:ietf:params:xml:ns:caldav">{ical}</c:calendar-availability></d:prop></d:set></d:propertyupdate>"#
        );
        let xml = check(self.inbox(b"PROPPATCH", user_id, body).send().await?).await?.text().await?;
        // 207: the answer for the property is inside.
        if xml.contains(" 200 OK") {
            Ok(())
        } else {
            Err(Error::Decode("working hours not saved".into()))
        }
    }

    pub fn availability_url(&self) -> String {
        format!("{}/index.php/settings/user/availability", self.account.server)
    }

    /// Whether the server switches to "do not disturb" outside the working hours. There is
    /// no API to read it, only the start value of its settings page; `None` without it.
    pub async fn status_automation(&self) -> Result<Option<bool>> {
        let page = self.request(Method::GET, "/index.php/settings/user/availability").header(header::ACCEPT, "text/html");
        Ok(automation_value(&check(page.send().await?).await?.text().await?))
    }

    /// Switching it on also makes the server look at the hours again.
    pub async fn set_status_automation(&self, on: bool) -> Result<()> {
        let path = "/ocs/v2.php/apps/provisioning_api/api/v1/config/users/dav/user_status_automation";
        let rb = if on {
            self.request(Method::POST, path).json(&serde_json::json!({ "configValue": "yes" }))
        } else {
            self.request(Method::DELETE, path)
        };
        self.ocs::<serde_json::Value>(rb).await?;
        Ok(())
    }

    /// Important on (`POST`) or off (`DELETE`): notifies also during "do not disturb".
    pub async fn set_important(&self, token: &str, on: bool) -> Result<()> {
        let method = if on { Method::POST } else { Method::DELETE };
        self.ocs::<serde_json::Value>(self.request(method, &format!("{SPREED}/v4/room/{token}/important"))).await?;
        Ok(())
    }

    /// Asks the server to send a test push to this user's devices (capability `test-push`).
    pub async fn test_push(&self) -> Result<serde_json::Value> {
        let rb = self.request(Method::POST, "/ocs/v2.php/apps/notifications/api/v3/test/self");
        Ok(self.ocs::<serde_json::Value>(rb).await?.0)
    }

    pub async fn unregister_push_device(&self) -> Result<()> {
        check(self.request(Method::DELETE, PUSH_API).send().await?).await?;
        Ok(())
    }

    pub async fn register_at_proxy(&self, proxy: &str, push_token: &str, device: &str, signature: &str, user_key: &str) -> Result<()> {
        let resp = self
            .http()
            .post(format!("{proxy}/devices"))
            .form(&[
                ("pushToken", push_token),
                ("deviceIdentifier", device),
                ("deviceIdentifierSignature", signature),
                ("userPublicKey", user_key),
            ])
            .send()
            .await?;
        check(resp).await?;
        Ok(())
    }

    pub async fn unregister_at_proxy(&self, proxy: &str, device: &str, signature: &str, user_key: &str) -> Result<()> {
        let resp = self
            .http()
            .delete(format!("{proxy}/devices"))
            .form(&[("deviceIdentifier", device), ("deviceIdentifierSignature", signature), ("userPublicKey", user_key)])
            .send()
            .await?;
        check(resp).await?;
        Ok(())
    }
}

/// Random reference id for optimistic sends (sha256 hex, as the official clients do).
pub fn new_reference_id() -> String {
    let digest = Sha256::digest(uuid::Uuid::new_v4().as_bytes());
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

/// Result of a WebDAV write that must not overwrite anything.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PutOutcome {
    Created,
    /// The target exists already (412).
    Exists,
    /// The parent folder is missing (404/409).
    ParentMissing,
}

/// Upload progress callback: receives the number of bytes just handed to the network.
pub type Progress = Arc<dyn Fn(u64) + Send + Sync>;

/// Upper bound for one upload request; stalls are caught much earlier by [`stall_guard`].
const UPLOAD_TIMEOUT: Duration = Duration::from_secs(1800);
/// An upload whose body made no progress for this long is considered dead.
const STALL_TIMEOUT: Duration = Duration::from_secs(60);
/// After the last byte, the server must answer within this time.
const RESPONSE_TIMEOUT: Duration = Duration::from_secs(180);

const USER_STATUS: &str = "/ocs/v2.php/apps/user_status/api/v1/user_status";
const PROPFIND_LENGTH: &str = r#"<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getcontentlength/></d:prop></d:propfind>"#;

const PROPFIND_FILES: &str = r#"<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns"><d:prop><d:getcontentlength/><d:getlastmodified/><oc:fileid/></d:prop></d:propfind>"#;

/// A file in a folder listing.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct DavFile {
    pub id: String,
    pub name: String,
    pub size: i64,
    /// Unix seconds.
    pub modified: i64,
}

/// Messages as a list or, as PHP writes an array with gaps, as an object. Newest first;
/// what does not read as a message is left out.
fn message_list(data: serde_json::Value) -> Vec<ChatMessage> {
    let items: Vec<serde_json::Value> = match data {
        serde_json::Value::Array(a) => a,
        serde_json::Value::Object(o) => o.into_iter().map(|(_, v)| v).collect(),
        _ => Vec::new(),
    };
    let mut messages: Vec<ChatMessage> = items.into_iter().filter_map(|m| serde_json::from_value(m).ok()).collect();
    messages.sort_by_key(|m| std::cmp::Reverse(m.id));
    messages
}

/// Folders have no length and are left out.
fn dav_files(xml: &str) -> Vec<DavFile> {
    xml.split("response>")
        .filter_map(|part| {
            let name = tag_text(part, "href>")?.trim_end_matches('/').rsplit('/').next()?;
            Some(DavFile {
                id: tag_text(part, "fileid>").unwrap_or_default().trim().to_string(),
                name: decode_segment(name),
                size: tag_text(part, "getcontentlength>")?.trim().parse().ok()?,
                modified: tag_text(part, "getlastmodified>").map_or(0, http_date),
            })
        })
        .collect()
}

fn decode_segment(s: &str) -> String {
    let (b, mut out, mut i) = (s.as_bytes(), Vec::new(), 0);
    while i < b.len() {
        let hex = (b[i] == b'%').then(|| s.get(i + 1..i + 3)).flatten().and_then(|h| u8::from_str_radix(h, 16).ok());
        out.push(hex.unwrap_or(b[i]));
        i += if hex.is_some() { 3 } else { 1 };
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// `Sun, 06 Nov 1994 08:49:37 GMT` as Unix seconds, 0 for anything else.
fn http_date(text: &str) -> i64 {
    const MONTHS: [&str; 12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    let f: Vec<&str> = text.split_whitespace().collect();
    let [_, day, month, year, time, _] = f[..] else { return 0 };
    let Some(month) = MONTHS.iter().position(|m| *m == month) else { return 0 };
    crate::call::unix_time(&format!("{year}-{:02}-{day}T{time}", month + 1))
}

fn propfind() -> Method {
    Method::from_bytes(b"PROPFIND").unwrap()
}

fn mkcol() -> Method {
    Method::from_bytes(b"MKCOL").unwrap()
}

async fn open_local(path: &str) -> Result<(tokio::fs::File, u64)> {
    let file = tokio::fs::File::open(path)
        .await
        .map_err(|e| Error::LocalFile(format!("{path}: {e}")))?;
    let len = file
        .metadata()
        .await
        .map_err(|e| Error::LocalFile(format!("{path}: {e}")))?
        .len();
    Ok((file, len))
}

/// Tracks when the request body last made progress and whether it is complete.
struct BodyWatch {
    start: Instant,
    /// Milliseconds since `start` of the last progress.
    last: AtomicU64,
    done: AtomicBool,
}

/// Streams `len` bytes of `file`, reporting progress, and returns a watch for [`stall_guard`].
fn file_body(file: tokio::fs::File, len: u64, progress: Option<Progress>) -> (reqwest::Body, Arc<BodyWatch>) {
    let watch = Arc::new(BodyWatch {
        start: Instant::now(),
        last: AtomicU64::new(0),
        done: AtomicBool::new(len == 0),
    });
    let w = watch.clone();
    let mut sent = 0u64;
    let stream = ReaderStream::with_capacity(file.take(len), 64 * 1024).inspect(move |r| {
        if let Ok(b) = r {
            sent += b.len() as u64;
            w.last.store(w.start.elapsed().as_millis() as u64, Ordering::Relaxed);
            if sent >= len {
                w.done.store(true, Ordering::Relaxed);
            }
            if let Some(p) = &progress {
                p(b.len() as u64);
            }
        }
    });
    (reqwest::Body::wrap_stream(stream), watch)
}

/// Fails an upload whose body stopped moving (dead connection: the OS would otherwise
/// retransmit for many minutes) or whose response does not come after the last byte.
async fn stall_guard(
    send: impl Future<Output = reqwest::Result<Response>>,
    watch: Arc<BodyWatch>,
) -> Result<Response> {
    tokio::pin!(send);
    let mut tick = tokio::time::interval(Duration::from_secs(5));
    loop {
        tokio::select! {
            r = &mut send => return Ok(r?),
            _ = tick.tick() => {
                let idle = watch.start.elapsed().saturating_sub(Duration::from_millis(watch.last.load(Ordering::Relaxed)));
                let limit = if watch.done.load(Ordering::Relaxed) { RESPONSE_TIMEOUT } else { STALL_TIMEOUT };
                if idle > limit {
                    return Err(Error::Decode(format!("upload stalled for {}s", idle.as_secs())));
                }
            }
        }
    }
}

/// Test hook (feature `faults`, used by talk-cli): `TALK_FAULTS=put,share` makes the
/// named step fail once *after* the server processed it, as if the response was lost.
#[cfg(feature = "faults")]
fn fault(point: &str) -> Result<()> {
    use std::collections::HashSet;
    use std::sync::Mutex;
    static FIRED: Mutex<Option<HashSet<String>>> = Mutex::new(None);
    let wanted = std::env::var("TALK_FAULTS").unwrap_or_default();
    if !wanted.split(',').any(|w| w.trim() == point) {
        return Ok(());
    }
    let mut fired = FIRED.lock().unwrap();
    if fired.get_or_insert_with(HashSet::new).insert(point.to_string()) {
        tracing::warn!("injected fault after {point}");
        eprintln!("!! injizierter Fehler nach '{point}' (Antwort verloren)");
        return Err(Error::Decode(format!("injected fault after {point}")));
    }
    Ok(())
}

#[cfg(not(feature = "faults"))]
#[inline(always)]
fn fault(_point: &str) -> Result<()> {
    Ok(())
}

/// Splits a WebDAV multistatus into (href, getcontentlength) pairs.
fn dav_responses(xml: &str) -> Vec<(String, Option<u64>)> {
    xml.split("response>")
        .filter_map(|part| {
            let href = tag_text(part, "href>")?;
            let len = tag_text(part, "getcontentlength>").and_then(|t| t.trim().parse().ok());
            Some((href.to_string(), len))
        })
        .collect()
}

/// Text after the first `…name>` opening tag up to the next `<`.
fn tag_text<'a>(part: &'a str, name: &str) -> Option<&'a str> {
    let start = part.find(name)? + name.len();
    let rest = &part[start..];
    let end = rest.find('<')?;
    Some(&rest[..end])
}

/// `name.jpg` → `name (2).jpg` for `n == 2`; unchanged for `n == 1`.
fn numbered_name(name: &str, n: u32) -> String {
    if n <= 1 {
        return name.to_string();
    }
    match name.rfind('.') {
        Some(dot) if dot > 0 => format!("{} ({n}){}", &name[..dot], &name[dot..]),
        _ => format!("{name} ({n})"),
    }
}

/// `{folder}/{name}` with the `n`-th numbered variant of `name`.
pub fn remote_path(folder: &str, name: &str, n: u32) -> String {
    let folder = folder.trim_end_matches('/');
    format!("{folder}/{}", numbered_name(name, n))
}

fn encode_path(path: &str) -> String {
    path.split('/').map(encode_segment).collect::<Vec<_>>().join("/")
}

/// Percent-encodes one URL path segment (everything except RFC 3986 unreserved characters).
/// The content of `calendar-availability` in a PROPFIND answer.
fn availability_text(xml: &str) -> String {
    let inner = || {
        let rest = &xml[xml.find("calendar-availability")?..];
        let (tag, rest) = rest.split_once('>')?;
        if tag.ends_with('/') {
            return None;
        }
        Some(rest.split_once("</")?.0)
    };
    let text = inner().unwrap_or_default().trim();
    if let Some(raw) = text.strip_prefix("<![CDATA[") {
        return raw.trim_end_matches("]]>").to_string();
    }
    text.replace("&#13;", "\r").replace("&#xD;", "\r").replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&amp;", "&")
}

/// The start value `user_status_automation` (Base64 of `"yes"` or `"no"` in JSON).
fn automation_value(html: &str) -> Option<bool> {
    use base64::Engine as _;
    let rest = html.split_once("initial-state-dav-user_status_automation")?.1;
    let value = rest.split_once("value=\"")?.1.split_once('"')?.0;
    match base64::engine::general_purpose::STANDARD.decode(value).ok()?.as_slice() {
        b"\"yes\"" => Some(true),
        b"\"no\"" => Some(false),
        _ => None,
    }
}

fn encode_segment(seg: &str) -> String {
    let mut out = String::with_capacity(seg.len());
    for b in seg.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn working_hours_answers() {
        let xml = |inner: &str| format!("<d:multistatus><d:response><d:prop>{inner}</d:prop></d:response></d:multistatus>");
        assert_eq!(availability_text(&xml("<cal:calendar-availability/>")), "");
        let text = xml("<cal:calendar-availability>BEGIN:X&#13;\nA:&amp;lt;\n</cal:calendar-availability>");
        assert_eq!(availability_text(&text), "BEGIN:X\r\nA:&lt;");
        assert_eq!(availability_text(&xml("<c:calendar-availability xmlns:c=\"x\"><![CDATA[A]]></c:calendar-availability>")), "A");

        let page = |v: &str| format!(r#"<input type="hidden" id="initial-state-dav-user_status_automation" value="{v}">"#);
        assert_eq!(automation_value(&page("Im5vIg==")), Some(false));
        assert_eq!(automation_value(&page("InllcyI=")), Some(true));
        assert_eq!(automation_value(&page("")), None);
        assert_eq!(automation_value("<html>Anmelden</html>"), None);
    }

    #[test]
    fn numbering_and_encoding() {
        assert_eq!(numbered_name("IMG_1.jpg", 1), "IMG_1.jpg");
        assert_eq!(numbered_name("IMG_1.jpg", 3), "IMG_1 (3).jpg");
        assert_eq!(numbered_name("README", 2), "README (2)");
        assert_eq!(encode_segment("Foto vom Mai ü.jpg"), "Foto%20vom%20Mai%20%C3%BC.jpg");
        assert_eq!(remote_path("/Talk", "a.jpg", 2), "/Talk/a (2).jpg");
        assert_eq!(remote_path("/", "a.jpg", 1), "/a.jpg");
    }

    #[test]
    fn parses_multistatus() {
        let xml = r#"<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:" xmlns:s="http://sabredav.org/ns"><d:response><d:href>/remote.php/dav/uploads/bot/abc/</d:href><d:propstat><d:prop/><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response><d:response><d:href>/remote.php/dav/uploads/bot/abc/1</d:href><d:propstat><d:prop><d:getcontentlength>10485760</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response><d:response><d:href>/remote.php/dav/uploads/bot/abc/2</d:href><d:propstat><d:prop><d:getcontentlength>42</d:getcontentlength></d:prop></d:propstat></d:response></d:multistatus>"#;
        let r = dav_responses(xml);
        assert_eq!(r.len(), 3);
        assert_eq!(r[1], ("/remote.php/dav/uploads/bot/abc/1".to_string(), Some(10485760)));
        assert_eq!(r[2].1, Some(42));
        assert_eq!(r[0].1, None);
    }
}

pub(crate) fn base_http_builder(platform: Platform) -> reqwest::ClientBuilder {
    let builder = reqwest::Client::builder();
    #[cfg(target_os = "android")]
    let builder = builder.tls_certs_only(android_roots::system_roots());
    builder
        .user_agent(platform.user_agent())
        // Short connect timeout: fail fast on broken IPv6 routes instead of hanging.
        .connect_timeout(Duration::from_secs(5))
        .timeout(Duration::from_secs(30))
        .pool_idle_timeout(Duration::from_secs(90))
        .tcp_keepalive(Duration::from_secs(30))
}

/// Client for websocket upgrades: HTTP/1.1, no total timeout (it would cut the upgraded
/// stream); the handshake is bounded by the caller.
fn ws_http_builder(platform: Platform) -> reqwest::ClientBuilder {
    let builder = reqwest::Client::builder();
    #[cfg(target_os = "android")]
    let builder = builder.tls_certs_only(android_roots::system_roots());
    builder
        .user_agent(platform.user_agent())
        .http1_only()
        .connect_timeout(Duration::from_secs(5))
        .tcp_keepalive(Duration::from_secs(15))
        .tcp_nodelay(true)
}

async fn check(resp: Response) -> Result<Response> {
    let status = resp.status();
    if status.is_success() {
        return Ok(resp);
    }
    Err(match status {
        StatusCode::UNAUTHORIZED => Error::Unauthorized,
        StatusCode::NOT_FOUND => Error::NotFound,
        StatusCode::TOO_MANY_REQUESTS | StatusCode::SERVICE_UNAVAILABLE => Error::RetryLater {
            status: status.as_u16(),
            after_secs: header_str(resp.headers(), "retry-after").and_then(|v| v.trim().parse().ok()),
        },
        _ => Error::Http {
            status: status.as_u16(),
            message: resp
                .text()
                .await
                .unwrap_or_default()
                .chars()
                .take(300)
                .collect(),
        },
    })
}

fn header_str(headers: &HeaderMap, name: &str) -> Option<String> {
    headers.get(name)?.to_str().ok().map(str::to_string)
}

fn header_i64(headers: &HeaderMap, name: &str) -> Option<i64> {
    header_str(headers, name)?.parse().ok()
}

/// Android: trust the system CA store without the JNI-based platform verifier.
/// (User-installed CAs are not readable by apps; they would need the platform verifier.)
#[cfg(target_os = "android")]
mod android_roots {
    use std::sync::OnceLock;

    use reqwest::Certificate;

    const DIRS: &[&str] = &[
        "/apex/com.android.conscrypt/cacerts", // Android 14+ (updatable via Play)
        "/system/etc/security/cacerts",
    ];

    pub fn system_roots() -> Vec<Certificate> {
        static ROOTS: OnceLock<Vec<Certificate>> = OnceLock::new();
        ROOTS
            .get_or_init(|| {
                for dir in DIRS {
                    let Ok(entries) = std::fs::read_dir(dir) else { continue };
                    let certs: Vec<Certificate> = entries
                        .flatten()
                        .filter_map(|e| std::fs::read(e.path()).ok())
                        .filter_map(|pem| Certificate::from_pem(&pem).ok())
                        .collect();
                    if !certs.is_empty() {
                        tracing::debug!(dir, count = certs.len(), "loaded system CA certificates");
                        return certs;
                    }
                }
                tracing::error!("no system CA certificates found");
                Vec::new()
            })
            .clone()
    }
}
