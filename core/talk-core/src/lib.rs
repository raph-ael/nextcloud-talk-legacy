//! Shared core of the Wolkenfunk clients (Android, iOS, Desktop).
//!
//! Layering:
//! - [`client`]: stateless HTTP access to the Nextcloud/Talk OCS APIs (one per account)
//! - [`login`]: Login Flow v2
//! - [`models`]: wire types
//! - [`engine`]: sync engine emitting UI-ready events (shared by all platforms)
//!
//! - `cache`: SQLite cache of rooms and messages, avatar/preview files
//! - [`mentions`]: who can be mentioned, the server's notation for it
//! - [`media`]: what was shared in a conversation, recorded calls among it
//! - [`search`]: full-text index of the whole history, filled in the background
//! - [`transcripts`]: transcripts shown with their voice message, calls bundled in the chat
//! - [`voice`]: voice messages (MP3 recording, drafts, downloads, waveforms)
//! - [`call`]: audio calls over the HPB (signaling, call state machine; media via [`MediaEngine`])
//!
//! - [`push`]: push notifications (device key, registration, decryption)
//! - [`accounts`]: several accounts side by side (identity, badge)
//! - [`presence`]: online dot, status message, heartbeat
//! - [`dnd`]: "do not disturb" and the working hours
//! - [`notices`]: which conversations deserve a notification

pub mod accounts;
pub mod call;
pub(crate) mod cache;
pub mod client;
pub mod connection;
pub mod contact;
pub mod dnd;
pub mod presence;
pub mod engine;
pub mod error;
pub mod folders;
pub mod groups;
pub mod login;
pub mod media;
pub mod mentions;
pub mod models;
pub mod notices;
pub mod outbox;
pub mod push;
mod push_l10n;
pub mod search;
#[cfg(test)]
pub(crate) mod testing;
pub mod transcripts;
pub mod voice;

pub use accounts::{AccountIdentity, BadgeView, account_key, resolve_account, revoke_app_password, server_key};
pub use call::{
    CallCard, CallDirection, CallParticipant, CallTexts, CallRecording, CallScreen, CallState, CallView, EndReason, IceCandidate, MediaEngine,
    RecordingNotice,
    MediaReport, PeerKind, PeerState, SdpType,
};
pub use client::{
    Account, ChatBatch, CurrentUser, Platform, RoomsBatch, TalkClient, new_reference_id,
};
pub use connection::ConnectionState;
pub use contact::{ContactAddress, ContactCard, ContactValue};
pub use presence::{OwnStatusView, Presence, StatusPreset, StatusView, status_error_text};
pub use dnd::{DndScheduleView, DndView, UserStatus, WorkingHours, dnd_error_text};
pub use engine::{
    ChatPage, Engine, Event, EventSink, MessageOp, MessageView, ReactionView, ReplyPreview, RoomView, message_error_text,
    reaction_error_text,
};
pub use folders::{FolderOp, FolderView, SectionView, folder_error_text};
pub use error::{Error, Result};
pub use groups::{GroupOp, MemberView, UserView, group_error_text, square_photo};
pub use media::{MediaCall, MediaItem, MediaPage, MediaSummary, MediaTab};
pub use mentions::{EditDraft, MentionCandidate, MentionPick, MentionView, wire_text};
pub use notices::MessageNotice;
pub use push::{ChatPushParts, PushMessage, PushRegistration};
pub use outbox::{OutboxIdle, PendingMessage, PendingState, SendError};
pub use search::{SearchHit, SearchResults, SearchStatus, SnippetPart};
pub use transcripts::{TranscriptView, transcribe_error_text};
pub use voice::{AudioInfo, RecordingStatus, VoiceDraft, VoiceRecorder};
pub use login::{LoginFlow, normalize_server};
pub use models::{ChatMessage, ConversationTag, FileAttachment, GeoLocation, IceServer, LoginCredentials, Participant, Reaction, Reactions, Room, RoomType, SignalingSettings};

pub const VERSION: &str = env!("CARGO_PKG_VERSION");
