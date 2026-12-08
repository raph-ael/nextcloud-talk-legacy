//! Calls: records, the foreign `MediaEngine` and the session's call methods.
//! See docs/calls.md for the contract.

use std::sync::Arc;

use talk_core as core;

use crate::{CoreError, TalkSession};

#[derive(uniffi::Enum, Clone, Copy)]
pub enum CallState {
    Dialing,
    Ringing,
    Incoming,
    Connecting,
    Connected,
    Reconnecting,
    Ended,
}

impl From<core::CallState> for CallState {
    fn from(s: core::CallState) -> Self {
        match s {
            core::CallState::Dialing => Self::Dialing,
            core::CallState::Ringing => Self::Ringing,
            core::CallState::Incoming => Self::Incoming,
            core::CallState::Connecting => Self::Connecting,
            core::CallState::Connected => Self::Connected,
            core::CallState::Reconnecting => Self::Reconnecting,
            core::CallState::Ended => Self::Ended,
        }
    }
}

#[derive(uniffi::Enum, Clone, Copy)]
pub enum CallDirection {
    Outgoing,
    Incoming,
}

impl From<core::CallDirection> for CallDirection {
    fn from(d: core::CallDirection) -> Self {
        match d {
            core::CallDirection::Outgoing => Self::Outgoing,
            core::CallDirection::Incoming => Self::Incoming,
        }
    }
}

#[derive(uniffi::Enum, Clone)]
pub enum EndReason {
    Hangup,
    RemoteHangup,
    NoAnswer,
    Declined,
    AnsweredElsewhere,
    Missed,
    Failed { code: String, message: String },
}

impl From<core::EndReason> for EndReason {
    fn from(r: core::EndReason) -> Self {
        match r {
            core::EndReason::Hangup => Self::Hangup,
            core::EndReason::RemoteHangup => Self::RemoteHangup,
            core::EndReason::NoAnswer => Self::NoAnswer,
            core::EndReason::Declined => Self::Declined,
            core::EndReason::AnsweredElsewhere => Self::AnsweredElsewhere,
            core::EndReason::Missed => Self::Missed,
            core::EndReason::Failed { code, message } => Self::Failed { code, message },
        }
    }
}

/// Recording of the call; see docs/calls.md "Aufnahme".
#[derive(uniffi::Enum, Clone, Copy, PartialEq, Eq)]
pub enum CallRecording {
    Off,
    StartingAudio,
    StartingVideo,
    Audio,
    Video,
    Failed,
}

impl From<core::CallRecording> for CallRecording {
    fn from(r: core::CallRecording) -> Self {
        match r {
            core::CallRecording::Off => Self::Off,
            core::CallRecording::StartingAudio => Self::StartingAudio,
            core::CallRecording::StartingVideo => Self::StartingVideo,
            core::CallRecording::Audio => Self::Audio,
            core::CallRecording::Video => Self::Video,
            core::CallRecording::Failed => Self::Failed,
        }
    }
}

/// A finished recording waiting for the user who started it, with its transcript and
/// summary as far as they are there (docs/calls.md „Nach dem Anruf“).
#[derive(uniffi::Record, Clone)]
pub struct RecordingNotice {
    /// Pass to `share_recording` / `dismiss_recording` / `recording_texts`.
    pub id: i64,
    pub token: String,
    pub room_name: String,
    /// "7.12.2026, 22:15" (may be empty).
    pub recorded: String,
    /// Unix seconds.
    pub timestamp: i64,
    pub recording: Option<crate::FileAttachment>,
    pub has_transcript: bool,
    pub has_summary: bool,
    /// Transcript or summary are in the chat already: only the recording is still private.
    pub texts_posted: bool,
    /// There is something to post (otherwise only dismiss).
    pub can_share: bool,
    /// "Transkript fehlgeschlagen", or empty.
    pub failure: String,
}

impl From<core::RecordingNotice> for RecordingNotice {
    fn from(n: core::RecordingNotice) -> Self {
        Self {
            id: n.id,
            token: n.token,
            room_name: n.room_name,
            recorded: n.recorded,
            timestamp: n.timestamp,
            recording: n.recording.map(Into::into),
            has_transcript: n.has_transcript,
            has_summary: n.has_summary,
            texts_posted: n.texts_posted,
            can_share: n.can_share,
            failure: n.failure,
        }
    }
}

/// What was recorded in a call and posted to the chat (docs/calls.md „Anruf im Chat“).
#[derive(uniffi::Record, Clone)]
pub struct CallCard {
    /// "Anruf · 32 Min. · 4 Personen", or "Anruf".
    pub title: String,
    /// "7.12.2026, 22:15" (may be empty).
    pub recorded: String,
    /// Markdown. Empty: ask `call_texts` when `has_summary`.
    pub summary: String,
    pub has_summary: bool,
    pub has_transcript: bool,
    pub recording: Option<crate::FileAttachment>,
    /// The user's own messages in the card: deleting them takes them back.
    pub own_ids: Vec<i64>,
}

impl From<core::CallCard> for CallCard {
    fn from(c: core::CallCard) -> Self {
        Self {
            title: c.title,
            recorded: c.recorded,
            summary: c.summary,
            has_summary: c.has_summary,
            has_transcript: c.has_transcript,
            recording: c.recording.map(Into::into),
            own_ids: c.own_ids,
        }
    }
}

#[derive(uniffi::Enum, Clone, Copy)]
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

impl From<MediaTab> for core::MediaTab {
    fn from(t: MediaTab) -> Self {
        match t {
            MediaTab::Media => Self::Media,
            MediaTab::Files => Self::Files,
            MediaTab::Audio => Self::Audio,
            MediaTab::Links => Self::Links,
            MediaTab::Recordings => Self::Recordings,
        }
    }
}

/// One entry of the media overview (docs/media.md).
#[derive(uniffi::Record, Clone)]
pub struct MediaItem {
    /// Stays the same; a recorded call is asked for by it.
    pub key: String,
    /// "Im Chat anzeigen" leads there. 0: not in the chat (an own recording).
    pub message_id: i64,
    pub timestamp: i64,
    pub author: String,
    pub is_own: bool,
    pub attachment: Option<crate::FileAttachment>,
    /// The caption, the message around a link, or the transcript of a voice message.
    pub text: String,
    /// Only for links.
    pub url: String,
    /// Only for recorded calls.
    pub call: Option<MediaCall>,
    /// Own messages behind it: deleting them takes it out of the chat.
    pub own_ids: Vec<i64>,
}

#[derive(uniffi::Record, Clone)]
pub struct MediaCall {
    pub title: String,
    /// "7.12.2026, 22:15" (may be empty).
    pub recorded: String,
    /// For the headings: "2026-12-07T22:15:19", read as local time. Empty: the `timestamp`.
    pub started: String,
    /// Markdown. Empty: ask `media_call_texts` when `has_summary`.
    pub summary: String,
    pub has_summary: bool,
    pub has_transcript: bool,
    /// Only the user has the recording ("Nur du"): `share_own_recording` posts it.
    pub private: bool,
}

#[derive(uniffi::Record, Clone)]
pub struct MediaPage {
    pub items: Vec<MediaItem>,
    /// For the next page; `None` at the end.
    pub cursor: Option<i64>,
    /// Links: older ones may be missing (history still loading, or too long).
    pub incomplete: bool,
}

#[derive(uniffi::Record, Clone)]
pub struct MediaSummary {
    /// The newest images and videos.
    pub recent: Vec<MediaItem>,
    /// Show the tab for recorded calls.
    pub has_recordings: bool,
}

impl From<core::MediaItem> for MediaItem {
    fn from(i: core::MediaItem) -> Self {
        Self {
            key: i.key,
            message_id: i.message_id,
            timestamp: i.timestamp,
            author: i.author,
            is_own: i.is_own,
            attachment: i.attachment.map(Into::into),
            text: i.text,
            url: i.url,
            call: i.call.map(|c| MediaCall {
                title: c.title,
                recorded: c.recorded,
                started: c.started,
                summary: c.summary,
                has_summary: c.has_summary,
                has_transcript: c.has_transcript,
                private: c.private,
            }),
            own_ids: i.own_ids,
        }
    }
}

/// The texts of a recorded call, for its page.
#[derive(uniffi::Record, Clone)]
pub struct CallTexts {
    /// Markdown.
    pub summary: String,
    pub transcript: String,
}

impl From<core::CallTexts> for CallTexts {
    fn from(t: core::CallTexts) -> Self {
        Self { summary: t.summary, transcript: t.transcript }
    }
}

#[derive(uniffi::Record, Clone)]
pub struct CallParticipant {
    pub session_id: String,
    pub user_id: String,
    pub name: String,
    pub muted: bool,
    pub speaking: bool,
    pub connected: bool,
    /// Their camera is on: show the video of `peer_id` on their tile while frames arrive.
    pub video: bool,
    /// The connection carrying their audio and video (MediaEngine peer id).
    pub peer_id: Option<String>,
}

/// A screen shared by another participant: show the video track of `peer_id` fitted
/// (never cropped) on the stage.
#[derive(uniffi::Record, Clone)]
pub struct CallScreen {
    pub session_id: String,
    pub name: String,
    pub peer_id: String,
}

#[derive(uniffi::Record, Clone)]
pub struct CallView {
    pub id: String,
    pub token: String,
    pub room_name: String,
    pub is_group: bool,
    pub direction: CallDirection,
    pub state: CallState,
    pub caller_name: String,
    /// Unix ms when the call became connected (timer).
    pub started_at: Option<i64>,
    pub muted: bool,
    /// Our camera is on (`set_camera_enabled`).
    pub camera_on: bool,
    /// Screens shared by others, newest first (the first one takes the stage).
    pub screens: Vec<CallScreen>,
    pub participants: Vec<CallParticipant>,
    pub end_reason: Option<EndReason>,
    /// Recording state (also when somebody else started it): show the indicator.
    pub recording: CallRecording,
    /// We may start/stop a recording (moderator, recording backend, call running).
    pub can_record: bool,
    /// The server requires consent to recording before joining: show the dialog, then
    /// `consent_to_recording()` or `hang_up()`.
    pub recording_consent_pending: bool,
}

impl From<core::CallView> for CallView {
    fn from(c: core::CallView) -> Self {
        Self {
            id: c.id,
            token: c.token,
            room_name: c.room_name,
            is_group: c.is_group,
            direction: c.direction.into(),
            state: c.state.into(),
            caller_name: c.caller_name,
            started_at: c.started_at,
            muted: c.muted,
            camera_on: c.camera_on,
            screens: c
                .screens
                .into_iter()
                .map(|s| CallScreen {
                    session_id: s.session_id,
                    name: s.name,
                    peer_id: s.peer_id,
                })
                .collect(),
            participants: c
                .participants
                .into_iter()
                .map(|p| CallParticipant {
                    session_id: p.session_id,
                    user_id: p.user_id,
                    name: p.name,
                    muted: p.muted,
                    speaking: p.speaking,
                    connected: p.connected,
                    video: p.video,
                    peer_id: p.peer_id,
                })
                .collect(),
            end_reason: c.end_reason.map(Into::into),
            recording: c.recording.into(),
            can_record: c.can_record,
            recording_consent_pending: c.recording_consent_pending,
        }
    }
}

#[derive(uniffi::Enum, Clone, Copy)]
pub enum PeerKind {
    Publisher,
    Subscriber,
    Mesh,
}

#[derive(uniffi::Enum, Clone, Copy)]
pub enum SdpType {
    Offer,
    Answer,
}

impl From<SdpType> for core::SdpType {
    fn from(t: SdpType) -> Self {
        match t {
            SdpType::Offer => Self::Offer,
            SdpType::Answer => Self::Answer,
        }
    }
}

#[derive(uniffi::Enum, Clone, Copy)]
pub enum PeerState {
    New,
    Connecting,
    Connected,
    Disconnected,
    Failed,
    Closed,
}

impl From<PeerState> for core::PeerState {
    fn from(s: PeerState) -> Self {
        match s {
            PeerState::New => Self::New,
            PeerState::Connecting => Self::Connecting,
            PeerState::Connected => Self::Connected,
            PeerState::Disconnected => Self::Disconnected,
            PeerState::Failed => Self::Failed,
            PeerState::Closed => Self::Closed,
        }
    }
}

#[derive(uniffi::Record, Clone)]
pub struct CallIceCandidate {
    pub candidate: String,
    pub sdp_mid: Option<String>,
    pub sdp_m_line_index: i32,
}

#[derive(uniffi::Record, Clone)]
pub struct CallIceServer {
    pub urls: Vec<String>,
    pub username: Option<String>,
    pub credential: Option<String>,
}

/// WebRTC on the platform side (see docs/calls.md). Commands must return quickly and be
/// executed in order per `peer_id`; results go back through `TalkSession.media_*`.
/// Called from a background thread.
#[uniffi::export(with_foreign)]
pub trait MediaEngine: Send + Sync {
    fn create_peer(&self, peer_id: String, kind: PeerKind, ice_servers: Vec<CallIceServer>);
    fn create_offer(&self, peer_id: String, ice_restart: bool);
    fn create_answer(&self, peer_id: String);
    fn set_remote_description(&self, peer_id: String, sdp_type: SdpType, sdp: String);
    fn add_remote_candidate(&self, peer_id: String, candidate: CallIceCandidate);
    fn close_peer(&self, peer_id: String);
    fn set_microphone_enabled(&self, enabled: bool);
    /// Opens/closes the camera and attaches/removes its track on every publisher/mesh
    /// video sender (no renegotiation). Repeated after each new such peer.
    fn set_camera_enabled(&self, enabled: bool);
    fn start_audio(&self, call_id: String);
    fn stop_audio(&self, call_id: String);
}

struct ForeignMedia(Arc<dyn MediaEngine>);

impl core::MediaEngine for ForeignMedia {
    fn create_peer(&self, peer_id: String, kind: core::PeerKind, ice_servers: Vec<core::models::IceServer>) {
        let kind = match kind {
            core::PeerKind::Publisher => PeerKind::Publisher,
            // A shared screen is received like any subscription (video as offered).
            core::PeerKind::Subscriber | core::PeerKind::ScreenSubscriber => PeerKind::Subscriber,
            core::PeerKind::Mesh => PeerKind::Mesh,
            // The mobile apps never share their screen (no `set_screen_share` here).
            core::PeerKind::ScreenPublisher => return,
        };
        let servers = ice_servers
            .into_iter()
            .map(|s| CallIceServer {
                urls: s.urls,
                username: s.username,
                credential: s.credential,
            })
            .collect();
        self.0.create_peer(peer_id, kind, servers);
    }
    fn create_offer(&self, peer_id: String, ice_restart: bool) {
        self.0.create_offer(peer_id, ice_restart);
    }
    fn create_answer(&self, peer_id: String) {
        self.0.create_answer(peer_id);
    }
    fn set_remote_description(&self, peer_id: String, sdp_type: core::SdpType, sdp: String) {
        let t = match sdp_type {
            core::SdpType::Offer => SdpType::Offer,
            core::SdpType::Answer => SdpType::Answer,
        };
        self.0.set_remote_description(peer_id, t, sdp);
    }
    fn add_remote_candidate(&self, peer_id: String, c: core::IceCandidate) {
        self.0.add_remote_candidate(
            peer_id,
            CallIceCandidate {
                candidate: c.candidate,
                sdp_mid: c.sdp_mid,
                sdp_m_line_index: c.sdp_m_line_index,
            },
        );
    }
    fn close_peer(&self, peer_id: String) {
        self.0.close_peer(peer_id);
    }
    fn set_microphone_enabled(&self, enabled: bool) {
        self.0.set_microphone_enabled(enabled);
    }
    fn set_camera_enabled(&self, enabled: bool) {
        self.0.set_camera_enabled(enabled);
    }
    fn start_audio(&self, call_id: String) {
        self.0.start_audio(call_id);
    }
    fn stop_audio(&self, call_id: String) {
        self.0.stop_audio(call_id);
    }
}

#[uniffi::export(async_runtime = "tokio")]
impl TalkSession {
    /// Registers the platform's WebRTC implementation; once, before any call.
    pub fn set_media_engine(&self, media: Arc<dyn MediaEngine>) {
        self.engine.set_media_engine(Arc::new(ForeignMedia(media)));
    }

    /// The call in progress (also a ringing incoming one), if any.
    pub fn current_call(&self) -> Option<CallView> {
        self.engine.current_call().map(Into::into)
    }

    /// Calls the conversation or joins its running call. `silent`: nobody is rung
    /// (automated tests). Fails if another call is in progress.
    /// `call_id`: optional id for the call (iOS: the CallKit UUID), generated otherwise.
    pub async fn start_call(&self, token: String, silent: bool, call_id: Option<String>) -> Result<(), CoreError> {
        Ok(self.engine.start_call(&token, silent, call_id).await?)
    }

    pub async fn accept_call(&self, token: String) -> Result<(), CoreError> {
        Ok(self.engine.accept_call(&token).await?)
    }

    /// Stops ringing on this device (Talk has no decline signal).
    pub fn decline_call(&self, token: String) {
        self.engine.decline_call(&token);
    }

    /// `decline_call`, and waits (at most `timeout_ms`) until the call has ended for the
    /// caller too (1:1). Hold background time for it where the system suspends the app
    /// right after a decline.
    pub async fn decline_call_and_wait(&self, token: String, timeout_ms: u32) {
        self.engine
            .decline_call_and_wait(&token, std::time::Duration::from_millis(timeout_ms.into()))
            .await;
    }

    /// The system stopped ringing without an answer, or refused to show the call: it ends
    /// here as `missed` (with `CallMissed`), the caller keeps ringing.
    pub fn miss_call(&self, token: String) {
        self.engine.miss_call(&token);
    }

    /// `miss_call`, and waits (at most `timeout_ms`) until the call is gone here.
    pub async fn miss_call_and_wait(&self, token: String, timeout_ms: u32) {
        self.engine
            .miss_call_and_wait(&token, std::time::Duration::from_millis(timeout_ms.into()))
            .await;
    }

    /// Avatar of a call participant (`CallParticipant.user_id`).
    pub async fn user_avatar(&self, user_id: String, dark: bool) -> Result<Vec<u8>, CoreError> {
        Ok(self.engine.user_avatar(&user_id, dark).await?.0)
    }

    pub fn hang_up(&self) {
        self.engine.hang_up();
    }

    /// Hangs up and waits (at most `timeout_ms`) until the server knows we left.
    /// Call before the app quits; `shutdown` alone hangs up only best effort.
    pub async fn hang_up_and_wait(&self, timeout_ms: u32) {
        self.engine
            .hang_up_and_wait(std::time::Duration::from_millis(timeout_ms.into()))
            .await;
    }

    pub fn set_call_muted(&self, muted: bool) {
        self.engine.set_call_muted(muted);
    }

    /// Camera on/off in the running call (calls always start without camera).
    pub fn set_camera_enabled(&self, on: bool) {
        self.engine.set_camera_enabled(on);
    }

    // Recording (docs/calls.md "Aufnahme").

    /// Starts recording the current call (only when `CallView.can_record`). `video`:
    /// records the call view (avatars, screen shares); otherwise audio only.
    pub async fn start_recording(&self, video: bool) -> Result<(), CoreError> {
        Ok(self.engine.start_recording(video).await?)
    }

    pub async fn stop_recording(&self) -> Result<(), CoreError> {
        Ok(self.engine.stop_recording().await?)
    }

    /// Answer to `CallView.recording_consent_pending`: the user agrees to being recorded.
    pub fn consent_to_recording(&self) {
        self.engine.consent_to_recording();
    }

    /// Finished recordings waiting for the user (changes: `CoreEvent::RecordingsChanged`).
    pub fn recording_notices(&self) -> Vec<RecordingNotice> {
        self.engine.recording_notices().into_iter().map(Into::into).collect()
    }

    /// "Für alle in den Chat stellen": recording, transcript and summary, without
    /// notifying anybody. What is still to come follows by itself.
    pub async fn share_recording(&self, id: i64) -> Result<(), CoreError> {
        Ok(self.engine.share_recording(id).await?)
    }

    /// Summary and transcript of a recording that is still private.
    pub async fn recording_texts(&self, id: i64) -> Result<CallTexts, CoreError> {
        Ok(self.engine.recording_texts(id).await?.into())
    }

    /// Summary and transcript of a call in the chat.
    pub async fn call_texts(&self, token: String, message_id: i64) -> Result<CallTexts, CoreError> {
        Ok(self.engine.call_texts(&token, message_id).await?.into())
    }

    /// The newest images of a conversation, for its info page (docs/media.md).
    pub async fn media_summary(&self, token: String) -> Result<MediaSummary, CoreError> {
        let s = self.engine.media_summary(&token).await?;
        Ok(MediaSummary { recent: s.recent.into_iter().map(Into::into).collect(), has_recordings: s.has_recordings })
    }

    /// One page of a tab, newest first; `cursor` from the page before.
    pub async fn media_page(&self, token: String, tab: MediaTab, cursor: Option<i64>) -> Result<MediaPage, CoreError> {
        let p = self.engine.media_page(&token, tab.into(), cursor).await?;
        Ok(MediaPage { items: p.items.into_iter().map(Into::into).collect(), cursor: p.cursor, incomplete: p.incomplete })
    }

    /// Summary and transcript of a recorded call in the overview.
    pub async fn media_call_texts(&self, token: String, key: String) -> Result<CallTexts, CoreError> {
        Ok(self.engine.media_call_texts(&token, &key).await?.into())
    }

    /// The recording of a call whose entry came without `attachment`.
    pub async fn media_call_recording(&self, token: String, key: String) -> Result<Option<crate::FileAttachment>, CoreError> {
        Ok(self.engine.media_call_recording(&token, &key).await?.map(Into::into))
    }

    /// Posts an own recording that was kept (`MediaCall.private`), without notifying anybody.
    pub async fn share_own_recording(&self, token: String, key: String) -> Result<(), CoreError> {
        Ok(self.engine.share_own_recording(&token, &key).await?)
    }

    /// "Nur für mich behalten": removes the notice (the files stay with the user).
    pub async fn dismiss_recording(&self, id: i64) -> Result<(), CoreError> {
        Ok(self.engine.dismiss_recording(id).await?)
    }

    // Reports of the MediaEngine.

    pub fn media_local_description(&self, peer_id: String, sdp_type: SdpType, sdp: String) {
        self.engine.media_report(core::MediaReport::LocalDescription {
            peer_id,
            sdp_type: sdp_type.into(),
            sdp,
        });
    }

    pub fn media_local_candidate(&self, peer_id: String, candidate: CallIceCandidate) {
        self.engine.media_report(core::MediaReport::LocalCandidate {
            peer_id,
            candidate: core::IceCandidate {
                candidate: candidate.candidate,
                sdp_mid: candidate.sdp_mid,
                sdp_m_line_index: candidate.sdp_m_line_index,
            },
        });
    }

    pub fn media_peer_state(&self, peer_id: String, state: PeerState) {
        self.engine.media_report(core::MediaReport::PeerState {
            peer_id,
            state: state.into(),
        });
    }

    pub fn media_peer_error(&self, peer_id: String, message: String) {
        self.engine
            .media_report(core::MediaReport::PeerError { peer_id, message });
    }

    /// 0..1, about every 300 ms per receiving peer and for the publisher (own mic).
    pub fn media_audio_level(&self, peer_id: String, level: f32) {
        self.engine
            .media_report(core::MediaReport::AudioLevel { peer_id, level });
    }

    /// The camera stopped or could not be opened (`on: false`); the app shows why.
    pub fn media_camera_state(&self, on: bool) {
        self.engine.media_report(core::MediaReport::CameraState { on });
    }
}
