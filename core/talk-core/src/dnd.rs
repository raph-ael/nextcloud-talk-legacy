//! "Nicht stören" (docs/do-not-disturb.md): the user's Nextcloud status `dnd`, by hand
//! with an end or by the working hours Nextcloud keeps for the calendar. The server sends
//! no push then, so it is quiet on every device of the account.

use std::time::{SystemTime, UNIX_EPOCH};

use serde::Serialize;

use crate::engine::{Engine, Event};
use crate::error::{Error, Result};

/// The status of the user as the server tells it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct UserStatus {
    /// `online`, `away`, `busy`, `dnd`, `invisible` or `offline`.
    pub status: String,
    pub message_id: Option<String>,
    pub message: Option<String>,
    pub icon: Option<String>,
    /// When the server clears the status and its message (unix seconds).
    pub clear_at: Option<i64>,
    /// Set by somebody (or by the server itself), not by a heartbeat.
    pub by_hand: bool,
}

impl UserStatus {
    fn is_dnd(&self) -> bool {
        self.status == "dnd"
    }

    /// The message comes from the server itself (a call, the working hours, an absence,
    /// the calendar) and goes away with its reason.
    pub(crate) fn automatic(&self) -> Option<&str> {
        self.message_id
            .as_deref()
            .filter(|id| matches!(*id, AVAILABILITY | "call" | "out-of-office" | "meeting" | "busy-tentative"))
    }
}

const AVAILABILITY: &str = "availability";
const DAYS: [&str; 7] = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];

/// What the engine knows between two looks at the server.
#[derive(Debug, Default)]
pub(crate) struct Dnd {
    pub supported: bool,
    pub important_supported: bool,
    /// The user's time zone as the server knows it.
    pub timezone: Option<String>,
    pub status: UserStatus,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DndView {
    /// The server has a user status: show "Nicht stören".
    pub supported: bool,
    /// Chats can be exempt ("Auch bei „Nicht stören“").
    pub important_supported: bool,
    pub on: bool,
    /// Unix seconds; `None` while on: until switched off, or `by_schedule`.
    pub until: Option<i64>,
    /// On because of the working hours.
    pub by_schedule: bool,
}

/// "Nur in der Arbeitszeit benachrichtigen".
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DndScheduleView {
    /// `None`: the server does not tell. Show the link instead of the switch.
    pub on: Option<bool>,
    /// The hours, or the suggestion when none are set.
    pub hours: WorkingHours,
    /// The hours on the server are finer than `hours` can say (breaks, different days):
    /// show the link, not the editor. They are never overwritten.
    pub custom: bool,
    /// The page of Nextcloud with these settings.
    pub url: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkingHours {
    /// `MO` to `SU`, in this order.
    pub days: Vec<String>,
    /// Minutes since midnight, `from` before `to`, both on the same day.
    pub from: u16,
    pub to: u16,
}

impl Default for WorkingHours {
    fn default() -> Self {
        Self { days: DAYS[..5].iter().map(|d| d.to_string()).collect(), from: 8 * 60, to: 17 * 60 }
    }
}

impl WorkingHours {
    /// Known days only, each once and in order; `None` when nothing sensible is left.
    fn checked(&self) -> Option<Self> {
        let days: Vec<String> = DAYS.iter().filter(|d| self.days.iter().any(|x| x == *d)).map(|d| d.to_string()).collect();
        (!days.is_empty() && self.from < self.to && self.to < 24 * 60).then_some(Self { days, ..*self })
    }
}

/// German text for a failed change.
pub fn dnd_error_text(e: &Error) -> String {
    match e {
        Error::Network(_) | Error::RetryLater { .. } => "Keine Verbindung",
        _ => "Speichern fehlgeschlagen",
    }
    .into()
}

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64)
}

impl Engine {
    pub fn dnd(&self) -> DndView {
        let d = self.dnd.lock().unwrap();
        let on = d.status.is_dnd() && d.status.clear_at.is_none_or(|t| t > now());
        DndView {
            supported: d.supported,
            important_supported: d.important_supported,
            on,
            until: d.status.clear_at.filter(|_| on),
            by_schedule: on && d.status.message_id.as_deref() == Some(AVAILABILITY),
        }
    }

    pub(crate) fn apply_dnd_capabilities(&self, caps: &serde_json::Value) {
        let supported = caps.pointer("/capabilities/user_status/enabled").and_then(|v| v.as_bool()) == Some(true);
        let important = caps
            .pointer("/capabilities/spreed/features")
            .and_then(|f| f.as_array())
            .is_some_and(|f| f.iter().any(|f| f == "important-conversations"));
        let timezone = caps.pointer("/capabilities/core/user/timezone").and_then(|v| v.as_str());
        self.cache.set_meta("dnd_supported", supported.to_string());
        self.cache.set_meta("important_supported", (supported && important).to_string());
        self.change_dnd(|d| {
            d.supported = supported;
            d.important_supported = supported && important;
            d.timezone = timezone.filter(|t| !t.is_empty()).map(str::to_string);
        });
    }

    /// Emits only when something visible changed.
    fn change_dnd(&self, change: impl FnOnce(&mut Dnd)) {
        change(&mut self.dnd.lock().unwrap());
        self.tell_own_status();
        let view = self.dnd();
        let mut told = self.dnd_told.lock().unwrap();
        if *told != view {
            *told = view.clone();
            drop(told);
            self.sink.emit(Event::DndChanged { dnd: view });
        }
    }

    /// The end passes without the server, too: the platforms must not show it any longer.
    pub(crate) fn dnd_may_have_ended(&self) {
        self.change_dnd(|_| {});
    }

    /// The user's own status. Unknown (offline) keeps the last answer.
    pub(crate) async fn refresh_status(&self) {
        // Not while a change is under way: an answer from before it would undo it here.
        let _one = self.dnd_lock.lock().await;
        let _ = self.load_status().await;
    }

    pub(crate) async fn load_status(&self) -> Result<UserStatus> {
        let status = match self.client.user_status().await {
            // Never had one, or the server has no status app.
            Err(Error::NotFound) => UserStatus::default(),
            r => r?,
        };
        let end = self.dnd.lock().unwrap().status.clear_at;
        self.change_dnd(|d| d.status = status.clone());
        if status.clear_at != end {
            // The heartbeat right after the end.
            self.presence_wake.notify_one();
        }
        Ok(status)
    }

    /// "Nicht stören" on until `until` (unix seconds), or until it is switched off.
    pub async fn set_dnd(&self, until: Option<i64>) -> Result<()> {
        let _one = self.dnd_lock.lock().await;
        let r = self.guard(self.switch_dnd_on(until).await);
        let _ = self.load_status().await;
        r
    }

    async fn switch_dnd_on(&self, until: Option<i64>) -> Result<()> {
        let old = self.load_status().await?;
        if until.is_some() {
            // The end first: if the second request fails, no endless "do not disturb"
            // stays behind. The server clears status and message together.
            let own = old.automatic().is_none();
            let (icon, message) = (old.icon.filter(|_| own), old.message.filter(|_| own));
            self.client.set_status_message(icon.as_deref(), message.as_deref(), until).await?;
            self.client.set_user_status("dnd").await
        } else {
            self.client.set_user_status("dnd").await?;
            // An old end would end this too, and a message of the server would stay.
            if old.clear_at.is_some() || old.automatic().is_some() {
                self.client.clear_status_message().await?;
            }
            Ok(())
        }
    }

    /// Off, whatever switched it on. The working hours switch it on again the next time
    /// they end.
    pub async fn clear_dnd(&self) -> Result<()> {
        let _one = self.dnd_lock.lock().await;
        let r = self.guard(self.switch_dnd_off().await);
        let _ = self.load_status().await;
        r
    }

    async fn switch_dnd_off(&self) -> Result<()> {
        let mut status = self.load_status().await?;
        if !status.is_dnd() {
            return Ok(());
        }
        if let Some(id) = status.automatic() {
            // Back to what was before it.
            self.client.revert_status(id).await?;
            status = self.load_status().await?;
        }
        if status.is_dnd() {
            self.client.set_user_status("online").await?;
            if status.clear_at.is_some() || status.automatic().is_some() {
                self.client.clear_status_message().await?;
            }
        }
        Ok(())
    }

    /// Asks the server: only for the page that shows it.
    pub async fn dnd_schedule(&self) -> Result<DndScheduleView> {
        self.ensure_user().await?;
        let me = self.user_id();
        // Not through `guard`: these are no Talk addresses, and a server that keeps app
        // passwords away from them must not sign the user out.
        let (ical, on) = tokio::join!(self.client.availability(&me), self.client.status_automation());
        let hours = parse_hours(&ical?);
        Ok(DndScheduleView {
            on: match on {
                Err(e @ (Error::Network(_) | Error::RetryLater { .. })) => return Err(e),
                r => r.ok().flatten(),
            },
            custom: hours == Hours::Custom,
            hours: match hours {
                Hours::Simple(h) => h,
                _ => WorkingHours::default(),
            },
            url: self.client.availability_url(),
        })
    }

    /// Switches it on with `hours`, or off (the hours stay, the calendar uses them too).
    /// `timezone`: of the device, for servers that do not know the user's.
    pub async fn set_dnd_schedule(&self, on: bool, hours: &WorkingHours, timezone: &str) -> Result<()> {
        self.ensure_user().await?;
        let me = self.user_id();
        if on {
            let old = parse_hours(&self.client.availability(&me).await?);
            if old != Hours::Custom {
                let invalid = || Error::Http { status: 400, message: "working hours".into() };
                let hours = hours.checked().ok_or_else(invalid)?;
                let zone = self.dnd.lock().unwrap().timezone.clone().unwrap_or_else(|| timezone.to_string());
                if zone.is_empty() || !zone.bytes().all(|b| b.is_ascii_alphanumeric() || b"/_+-".contains(&b)) {
                    return Err(invalid());
                }
                if old != Hours::Simple(hours.clone()) {
                    self.client.set_availability(&me, &ical(&hours, &zone, now())).await?;
                }
            }
            // Also when it is on already: the server looks at the hours anew.
            return self.client.set_status_automation(true).await;
        }
        self.client.set_status_automation(false).await?;
        let _one = self.dnd_lock.lock().await;
        let status = self.load_status().await?;
        // Nobody else would end it before the next working day.
        if status.is_dnd() && status.message_id.as_deref() == Some(AVAILABILITY) {
            self.switch_dnd_off().await?;
            let _ = self.load_status().await;
        }
        Ok(())
    }

    /// "Auch bei „Nicht stören““. Shows at once (`RoomsChanged`); a failure takes it back.
    pub async fn set_important(&self, token: &str, on: bool) -> Result<()> {
        let local = |on: bool| {
            self.edit_room(token, |r| {
                let changed = r.is_important != on;
                r.is_important = on;
                changed
            })
        };
        if !local(on)? {
            return Ok(());
        }
        let r = self.guard(self.client.set_important(token, on).await);
        if r.is_err() {
            let _ = local(!on);
        }
        r
    }
}

// --- the working hours as Nextcloud stores them (iCalendar VAVAILABILITY, RFC 7953) ------

#[derive(Debug, Clone, PartialEq, Eq)]
enum Hours {
    None,
    Simple(WorkingHours),
    Custom,
}

fn parse_hours(ical: &str) -> Hours {
    let text = ical.replace("\r\n", "\n").replace("\n ", "").replace("\n\t", "");
    let mut blocks: Vec<Option<WorkingHours>> = Vec::new();
    let mut block: Option<Vec<&str>> = None;
    for line in text.lines().map(str::trim) {
        match line.to_ascii_uppercase().as_str() {
            "BEGIN:AVAILABLE" => block = Some(Vec::new()),
            "END:AVAILABLE" => blocks.extend(block.take().map(|b| parse_block(&b))),
            _ => {
                if let Some(b) = block.as_mut() {
                    b.push(line);
                }
            }
        }
    }
    let mut all = blocks.into_iter();
    let Some(first) = all.next() else { return Hours::None };
    let Some(mut hours) = first else { return Hours::Custom };
    for next in all {
        match next {
            Some(n) if (n.from, n.to) == (hours.from, hours.to) => hours.days.extend(n.days),
            _ => return Hours::Custom,
        }
    }
    hours.checked().map_or(Hours::Custom, Hours::Simple)
}

/// `None`: says more than [`WorkingHours`] can.
fn parse_block(lines: &[&str]) -> Option<WorkingHours> {
    let (mut start, mut end, mut days) = (None, None, None);
    for line in lines {
        let (name, value) = line.split_once(':')?;
        match name.split(';').next()?.to_ascii_uppercase().as_str() {
            "DTSTART" => start = Some(local_time(value)?),
            "DTEND" => end = Some(local_time(value)?),
            "RRULE" => {
                for part in value.split(';') {
                    match part.split_once('=')? {
                        ("FREQ", "WEEKLY") | ("INTERVAL", "1") | ("WKST", _) => {}
                        ("BYDAY", list) => days = Some(list.split(',').map(str::to_string).collect::<Vec<_>>()),
                        _ => return None,
                    }
                }
            }
            "DURATION" | "EXDATE" | "RDATE" | "RECURRENCE-ID" => return None,
            _ => {}
        }
    }
    let ((day, from), (last_day, to), days) = (start?, end?, days?);
    (day == last_day && days.iter().all(|d| DAYS.contains(&d.as_str()))).then_some(WorkingHours { days, from, to })
}

/// Day and minute of `20261207T080000`; a time in UTC (`…Z`) is none of ours.
fn local_time(value: &str) -> Option<(&str, u16)> {
    let (day, time) = value.split_once('T')?;
    if time.len() != 6 || !time.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some((day, time[..2].parse::<u16>().ok()? * 60 + time[2..4].parse::<u16>().ok()?))
}

/// Like Nextcloud writes it for a zone it has no rules for: the server knows the zone by name.
fn ical(hours: &WorkingHours, zone: &str, now: i64) -> String {
    let day = date(now);
    let at = |m: u16| format!("{day}T{:02}{:02}00", m / 60, m % 60);
    [
        "BEGIN:VCALENDAR",
        "PRODID:Wolkenfunk",
        "VERSION:2.0",
        "BEGIN:VTIMEZONE",
        &format!("TZID:{zone}"),
        "END:VTIMEZONE",
        "BEGIN:VAVAILABILITY",
        "BEGIN:AVAILABLE",
        &format!("DTSTART;TZID={zone}:{}", at(hours.from)),
        &format!("DTEND;TZID={zone}:{}", at(hours.to)),
        &format!("UID:{}", uuid::Uuid::new_v4()),
        &format!("RRULE:FREQ=WEEKLY;BYDAY={}", hours.days.join(",")),
        "END:AVAILABLE",
        "END:VAVAILABILITY",
        "END:VCALENDAR",
    ]
    .join("\r\n")
}

/// `YYYYMMDD` in UTC.
fn date(secs: i64) -> String {
    let z = secs.div_euclid(86_400) + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    format!("{:04}{m:02}{:02}", yoe + era * 400 + i64::from(m <= 2), doy - (153 * mp + 2) / 5 + 1)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hours(days: &[&str], from: u16, to: u16) -> WorkingHours {
        WorkingHours { days: days.iter().map(|d| d.to_string()).collect(), from, to }
    }

    fn block(start: &str, end: &str, rule: &str) -> String {
        format!("BEGIN:AVAILABLE\r\nDTSTART;TZID=Europe/Berlin:{start}\r\nDTEND;TZID=Europe/Berlin:{end}\r\nUID:x\r\nRRULE:{rule}\r\nEND:AVAILABLE\r\n")
    }

    #[test]
    fn hours_there_and_back() {
        let h = hours(&["MO", "WE", "SU"], 7 * 60 + 30, 16 * 60 + 5);
        let text = ical(&h, "Europe/Berlin", 1_796_601_600);
        assert!(text.contains("DTSTART;TZID=Europe/Berlin:20261207T073000\r\n"), "{text}");
        assert_eq!(parse_hours(&text), Hours::Simple(h));
        assert_eq!((date(0).as_str(), date(1_709_164_800).as_str()), ("19700101", "20240229"));
    }

    #[test]
    fn hours_of_nextcloud() {
        assert_eq!(parse_hours(""), Hours::None);
        assert_eq!(parse_hours("BEGIN:VCALENDAR\nBEGIN:VAVAILABILITY\nEND:VAVAILABILITY\nEND:VCALENDAR"), Hours::None);
        let day = |rule: &str| block("20261207T080000", "20261207T170000", rule);
        let week = hours(&["MO", "TU"], 480, 1020);
        assert_eq!(parse_hours(&day("FREQ=WEEKLY;BYDAY=TU,MO")), Hours::Simple(week.clone()));
        // Folded lines, and the same times in two blocks.
        assert_eq!(parse_hours(&day("FREQ=WEEKLY;BYDAY=TU,\r\n MO")), Hours::Simple(week.clone()));
        assert_eq!(parse_hours(&(day("FREQ=WEEKLY;BYDAY=MO") + &day("FREQ=WEEKLY;BYDAY=TU"))), Hours::Simple(week));
        // A break, every other week, over midnight, UTC: more than the app can show.
        for custom in [
            day("FREQ=WEEKLY;BYDAY=MO") + &block("20261207T180000", "20261207T190000", "FREQ=WEEKLY;BYDAY=MO"),
            day("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO"),
            block("20261207T220000", "20261208T060000", "FREQ=WEEKLY;BYDAY=MO"),
            block("20261207T080000Z", "20261207T170000Z", "FREQ=WEEKLY;BYDAY=MO"),
        ] {
            assert_eq!(parse_hours(&custom), Hours::Custom, "{custom}");
        }
    }

    #[test]
    fn senseless_hours() {
        assert_eq!(hours(&["SU", "MO", "MO", "XX"], 1, 2).checked(), Some(hours(&["MO", "SU"], 1, 2)));
        assert!(hours(&[], 1, 2).checked().is_none());
        assert!(hours(&["MO"], 600, 600).checked().is_none());
        assert!(hours(&["MO"], 600, 1440).checked().is_none());
    }
}
