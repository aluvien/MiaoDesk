use super::{PrivacyMode, PrivacyModeState};
use hbb_common::{anyhow::anyhow, ResultType};
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering};

extern "C" {
    fn MacSetPrivacyMode(on: bool) -> bool;
    fn MiaoCoverSupported() -> bool;
    fn MiaoCoverStart(data: *const u8, len: usize) -> bool;
    fn MiaoCoverStop();
    fn MiaoCoverSetExclusiveInput(exclusive: bool) -> bool;
    fn MiaoCoverHealthy() -> bool;
    fn MiaoPrivacyShortcutAvailable() -> bool;
    fn MiaoPrivacyShortcutPoll(usage: u32, modifiers: u8) -> bool;
    fn MiaoCoverFrame(display: u32, data: *mut u8, width: usize, height: usize, first: bool) -> i32;
}

pub const PRIVACY_MODE_IMPL: &str = "privacy_mode_impl_macos";

pub struct PrivacyModeImpl {
    impl_key: String,
    conn_id: i32,
}

impl PrivacyModeImpl {
    pub fn new(impl_key: &str) -> Self {
        Self {
            impl_key: impl_key.to_owned(),
            conn_id: 0,
        }
    }
}

impl PrivacyMode for PrivacyModeImpl {
    fn is_async_privacy_mode(&self) -> bool {
        false
    }

    fn init(&self) -> ResultType<()> {
        Ok(())
    }

    fn clear(&mut self) {
        if self.conn_id != 0 {
            unsafe { MiaoPrivacyShortcutPoll(0, 0) };
        }
        if super::is_screen(&self.impl_key) {
            if self.conn_id == 0 {
                return;
            }
            unsafe {
                MiaoCoverStop();
                if self.impl_key == super::MAC_SCREEN {
                    MiaoCoverSetExclusiveInput(false);
                }
            }
            COVER_ACTIVE.store(false, Ordering::Release);
            SHARED_LOCK_REQUESTED.store(false, Ordering::Relaxed);
            LOCK_GENERATION.fetch_add(1, Ordering::AcqRel);
            PENDING_LOCK.store(0, Ordering::Release);
        } else {
            unsafe { MacSetPrivacyMode(false) };
        }
        self.conn_id = 0;
    }

    fn turn_on_privacy(&mut self, conn_id: i32) -> ResultType<bool> {
        if self.check_on_conn_id(conn_id)? {
            return Ok(true);
        }
        if super::is_screen(&self.impl_key) {
            return Err(anyhow!("Select a privacy screen first"));
        }
        let success = unsafe { MacSetPrivacyMode(true) };
        if !success {
            return Err(anyhow!("Failed to turn on privacy mode"));
        }
        self.conn_id = conn_id;
        Ok(true)
    }

    fn turn_off_privacy(&mut self, conn_id: i32, _state: Option<PrivacyModeState>) -> ResultType<()> {
        // Note: The `_state` parameter is intentionally ignored on macOS.
        // On Windows, it's used to notify the connection manager about privacy mode state changes
        // (see win_topmost_window.rs). macOS currently has a simpler single-mode implementation
        // without the need for such cross-component state synchronization.
        self.check_off_conn_id(conn_id)?;
        if super::is_screen(&self.impl_key) {
            self.clear();
            return Ok(());
        }
        unsafe { MiaoPrivacyShortcutPoll(0, 0) };
        let success = unsafe { MacSetPrivacyMode(false) };
        if !success {
            return Err(anyhow!("Failed to turn off privacy mode"));
        }
        self.conn_id = 0;
        Ok(())
    }

    fn replace_cover(&mut self, key: &str, image: &[u8]) -> ResultType<()> {
        if !super::is_screen(&self.impl_key) || !super::is_screen(key) {
            return Err(anyhow!("This privacy mode cannot be replaced in place"));
        }
        let was_exclusive = self.impl_key == super::MAC_SCREEN;
        let exclusive = key == super::MAC_SCREEN;
        if exclusive && !was_exclusive && !unsafe { MiaoCoverSetExclusiveInput(true) } {
            return Err(anyhow!("Could not block local input"));
        }
        if !unsafe { MiaoCoverStart(image.as_ptr(), image.len()) } {
            if exclusive && !was_exclusive {
                unsafe { MiaoCoverSetExclusiveInput(false) };
            }
            return Err(anyhow!("Could not replace privacy screen"));
        }
        if was_exclusive && !exclusive {
            unsafe { MiaoCoverSetExclusiveInput(false) };
        }
        unsafe { MiaoPrivacyShortcutPoll(0, 0) };
        self.impl_key = key.to_owned();
        Ok(())
    }

    fn pre_conn_id(&self) -> i32 {
        self.conn_id
    }

    fn get_impl_key(&self) -> &str {
        &self.impl_key
    }
}

impl Drop for PrivacyModeImpl {
    fn drop(&mut self) {
        // Use the same cleanup logic as other code paths to keep conn_id consistent
        // and ensure all cleanup is centralized in one place.
        self.clear();
    }
}

pub async fn lock_on_disconnect(conn_id: i32) {
    lock_on_disconnect_inner(conn_id, false).await;
}

async fn lock_on_disconnect_inner(conn_id: i32, reserved: bool) {
    use hbb_common::tokio::{task, time};
    use std::time::Duration;

    // Keep the image panel up until macOS confirms the lock.
    let covered = {
        let mode = super::PRIVACY_MODE.lock().unwrap();
        let owns_screen = mode.as_ref().is_some_and(|current| {
            current.pre_conn_id() == conn_id && super::is_screen(current.get_impl_key())
        });
        if reserved && (!owns_screen || !lock_pending(conn_id)) {
            return;
        }
        if owns_screen && !reserved {
            if lock_pending(conn_id) {
                return;
            }
            PENDING_LOCK.store(conn_id, Ordering::Release);
        }
        owns_screen
    };
    let generation = LOCK_GENERATION.load(Ordering::Acquire);
    if !covered {
        turn_off_before_lock(conn_id);
    }
    if crate::platform::post_disconnect_lock().is_err() {
        hbb_common::throttled_log!(Duration::from_secs(60), warn,
            "Cannot create the macOS lock shortcut, using the input queue");
        crate::server::input_service::lock_screen().await;
    }
    if covered {
        let confirmed = time::timeout(Duration::from_secs(2), async {
            loop {
                time::sleep(Duration::from_millis(250)).await;
                if task::spawn_blocking(crate::platform::is_locked).await? {
                    return Ok::<_, task::JoinError>(());
                }
            }
        }).await;
        if matches!(confirmed, Ok(Ok(()))) {
            finish_confirmed_lock(conn_id, generation);
        } else {
            hbb_common::log::warn!("macOS lock was not confirmed; retaining privacy cover");
            hbb_common::tokio::spawn(async move {
                loop {
                    time::sleep(Duration::from_secs(1)).await;
                    if LOCK_GENERATION.load(Ordering::Acquire) != generation {
                        break;
                    }
                    match task::spawn_blocking(crate::platform::is_locked).await {
                        Ok(true) => {
                            finish_confirmed_lock(conn_id, generation);
                            break;
                        }
                        Ok(false) => {}
                        Err(e) => {
                            hbb_common::log::error!("Failed to check macOS lock state: {}", e);
                            break;
                        }
                    }
                }
            });
        }
    }
}

fn finish_confirmed_lock(conn_id: i32, generation: u64) {
    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    if LOCK_GENERATION.load(Ordering::Acquire) != generation || !lock_pending(conn_id) {
        return;
    }
    if let Some(current) = mode.as_mut() {
        if current.pre_conn_id() == conn_id && super::is_screen(current.get_impl_key()) {
            current.clear();
        }
    }
}

/// Most closes lock before the connection loop turns privacy mode off, and a lock shortcut
/// injected while the tap and the blackout are torn down can be lost (#15875).
pub fn turn_off_before_lock(conn_id: i32) {
    if super::get_privacy_mode_conn_id() == Some(conn_id) {
        if let Some(Err(e)) = super::turn_off_privacy(conn_id, None) {
            hbb_common::log::error!("Failed to turn off privacy mode before locking: {}", e);
        }
    }
}

#[no_mangle]
pub extern "C" fn miao_privacy_shortcut_available() -> bool {
    unsafe { MiaoPrivacyShortcutAvailable() }
}

fn privacy_shortcut(raw: &str) -> Option<(u32, u8)> {
    use crate::keyboard::shortcuts::{event_to_key_name, match_normalized, Bindings, Modifier};

    let bindings: Bindings = serde_json::from_str(raw).ok()?;
    let mut matches = bindings.bindings.iter().filter(|b| b.action == "miao_exit_privacy");
    let binding = matches.next()?;
    if matches.next().is_some()
        || match_normalized(&binding.key, &binding.mods, &bindings) != Some("miao_exit_privacy")
    {
        return None;
    }
    if bindings.bindings.iter().any(|other| {
        other.action != binding.action && other.key == binding.key
            && other.mods.len() == binding.mods.len()
            && binding.mods.iter().all(|m| other.mods.contains(m))
    }) {
        return None;
    }
    let mut modifiers = 0;
    for modifier in &binding.mods {
        let bit = match modifier {
            Modifier::Ctrl => 1,
            Modifier::Shift => 2,
            Modifier::Alt => 4,
            Modifier::Primary => 8,
        };
        if modifiers & bit != 0 {
            return None;
        }
        modifiers |= bit;
    }
    // The recorder names physical USB HID positions. Use the same canonical
    // names as the session matcher, including digit0 and the two Enter keys.
    let usage = (4..=82).find(|&usage| {
        let event = rdev::Event {
            time: std::time::SystemTime::now(),
            unicode: None,
            event_type: rdev::EventType::KeyPress(rdev::usb_hid_key_from_code(usage)),
            platform_code: 0,
            position_code: 0,
            usb_hid: usage,
            extra_data: 0,
        };
        event_to_key_name(&event).as_deref() == Some(binding.key.as_str())
    })?;
    Some((usage, modifiers))
}

pub fn check_local_privacy_shortcut(conn_id: i32) {
    use crate::server::{AuthConnType, AUTHED_CONNS};

    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    let Some(current) = mode.as_mut() else { return };
    let owner = current.pre_conn_id();
    let shared = current.get_impl_key() == super::SHARED_SCREEN;
    if owner == 0 || (owner != conn_id && (!shared || has_remote(owner))) {
        return;
    }
    if lock_pending(owner) || SHARED_LOCK_REQUESTED.load(Ordering::Relaxed) {
        unsafe { MiaoPrivacyShortcutPoll(0, 0) };
        return;
    }
    let raw = hbb_common::config::LocalConfig::get_option_from_file("keyboard-shortcuts");
    let (usage, modifiers) = privacy_shortcut(&raw).unwrap_or_default();
    if !unsafe { MiaoPrivacyShortcutPoll(usage, modifiers) } {
        return;
    }
    if !crate::platform::can_host() || crate::platform::is_logon_screen() {
        return;
    }
    let key = current.get_impl_key().to_owned();
    if let Err(error) = current.turn_off_privacy(owner, Some(PrivacyModeState::OffByPeer)) {
        hbb_common::log::error!("Cannot exit privacy mode locally: {}", error);
        return;
    }
    for conn in AUTHED_CONNS.lock().unwrap().iter() {
        if conn.conn_type == AuthConnType::Remote && (shared || conn.conn_id == owner) {
            let message = crate::ipc::Data::PrivacyModeState((
                owner, PrivacyModeState::OffByPeer, key.clone(),
            ));
            if let Err(error) = conn.sender.send(message) {
                hbb_common::log::debug!("Cannot notify privacy mode exit: {}", error);
            }
        }
    }
}

pub fn screen_supported() -> bool {
    unsafe { MiaoCoverSupported() }
}

fn cover_frame(display: u32, buf: &mut Vec<u8>, w: usize, h: usize) -> Option<bool> {
    if !COVER_ACTIVE.load(Ordering::Acquire) {
        return None;
    }
    let len = w.checked_mul(h)?.checked_mul(4)?;
    let first = buf.is_empty();
    buf.resize(len, 0);
    match unsafe { MiaoCoverFrame(display, buf.as_mut_ptr(), w, h, first) } {
        0 => None,
        n => Some(n == 1),
    }
}

static COVER_ACTIVE: AtomicBool = AtomicBool::new(false);
static PENDING_LOCK: AtomicI32 = AtomicI32::new(0);
static LOCK_GENERATION: AtomicU64 = AtomicU64::new(0);
// Read and written only while holding PRIVACY_MODE.
static SHARED_LOCK_REQUESTED: AtomicBool = AtomicBool::new(false);

pub fn lock_pending(conn_id: i32) -> bool {
    conn_id != 0 && PENDING_LOCK.load(Ordering::Acquire) == conn_id
}

pub async fn start_screen(conn_id: i32, image: Vec<u8>, key: &'static str) -> ResultType<()> {
    // ScreenCaptureKit startup waits for a frame. If the connection future is
    // cancelled during that wait, the worker must undo a late success.
    struct Pending(Option<i32>);
    impl Drop for Pending {
        fn drop(&mut self) {
            if let Some(owner) = self.0 {
                release_screen(owner);
            }
        }
    }
    let mut pending = hbb_common::tokio::task::spawn_blocking(move || {
        start_screen_sync(conn_id, &image, key).map(|_| Pending(Some(conn_id)))
    })
    .await??;
    pending.0 = None;
    Ok(())
}

fn start_screen_sync(conn_id: i32, image: &[u8], key: &str) -> ResultType<()> {
    if !screen_supported() || image.len() > 5 * 1024 * 1024 {
        return Err(anyhow!("Privacy screen unavailable or image too large"));
    }
    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    if let Some(old) = mode.as_mut() {
        if old.check_on_conn_id(conn_id)? {
            if lock_pending(conn_id) {
                return Err(anyhow!("Waiting for the screen to lock"));
            }
            return old.replace_cover(key, image);
        }
    }
    scrap::COVER_FRAME.get_or_init(|| cover_frame);
    let exclusive = key == super::MAC_SCREEN;
    if exclusive && !unsafe { MiaoCoverSetExclusiveInput(true) } {
        return Err(anyhow!("Could not block local input"));
    }
    if !unsafe { MiaoCoverStart(image.as_ptr(), image.len()) } {
        if exclusive {
            unsafe { MiaoCoverSetExclusiveInput(false) };
        }
        return Err(anyhow!("Could not cover all displays or capture the desktop"));
    }
    *mode = Some(Box::new(PrivacyModeImpl {
        impl_key: key.to_owned(),
        conn_id,
    }));
    COVER_ACTIVE.store(true, Ordering::Release);
    Ok(())
}

pub fn failed_screen(conn_id: i32) -> Option<(i32, &'static str)> {
    if !COVER_ACTIVE.load(Ordering::Acquire) {
        return None;
    }
    let mode = super::PRIVACY_MODE.lock().unwrap();
    let current = mode.as_ref()?;
    let owner = current.pre_conn_id();
    let key = match current.get_impl_key() {
        super::SHARED_SCREEN if owner == conn_id || !has_remote(owner) => super::SHARED_SCREEN,
        super::MAC_SCREEN if owner == conn_id => super::MAC_SCREEN,
        _ => return None,
    };
    (!unsafe { MiaoCoverHealthy() }).then_some((owner, key))
}

pub fn owns_screen(conn_id: i32) -> bool {
    let mode = super::PRIVACY_MODE.lock().unwrap();
    mode.as_ref().is_some_and(|current| {
        current.pre_conn_id() == conn_id && super::is_screen(current.get_impl_key())
    })
}

pub async fn disconnect_shared(conn_id: i32, lock_requested: bool) -> bool {
    use crate::server::{AuthConnType, AUTHED_CONNS};
    let owner_to_lock = {
        let mut mode = super::PRIVACY_MODE.lock().unwrap();
        let Some(current) = mode.as_mut().filter(|current| {
            current.get_impl_key() == super::SHARED_SCREEN && current.pre_conn_id() != 0
        }) else {
            return false;
        };
        if lock_requested {
            SHARED_LOCK_REQUESTED.store(true, Ordering::Relaxed);
        }
        let mut conns = AUTHED_CONNS.lock().unwrap();
        // Make the last departing controller unambiguous even if two close together.
        conns.retain(|connection| connection.conn_id != conn_id);
        let last = !conns.iter().any(|connection| connection.conn_type == AuthConnType::Remote);
        drop(conns);
        if last {
            finish_shared_disconnect(current.as_mut())
        } else {
            None
        }
    };
    if let Some(owner) = owner_to_lock {
        lock_on_disconnect_inner(owner, true).await;
    }
    true
}

fn finish_shared_disconnect(current: &mut dyn PrivacyMode) -> Option<i32> {
    let owner = current.pre_conn_id();
    if lock_pending(owner) {
        return None;
    }
    if SHARED_LOCK_REQUESTED.load(Ordering::Relaxed) {
        PENDING_LOCK.store(owner, Ordering::Release);
        return Some(owner);
    }
    current.clear();
    None
}

pub fn release_idle_screen() {
    let owner_to_lock = {
        let mut mode = super::PRIVACY_MODE.lock().unwrap();
        let Some(current) = mode.as_mut().filter(|current| {
            current.get_impl_key() == super::SHARED_SCREEN && current.pre_conn_id() != 0
        }) else {
            return;
        };
        if has_other_remote(0) {
            return;
        }
        finish_shared_disconnect(current.as_mut())
    };
    if let Some(owner) = owner_to_lock {
        match hbb_common::tokio::runtime::Handle::try_current() {
            Ok(runtime) => { runtime.spawn(lock_on_disconnect_inner(owner, true)); }
            Err(error) => hbb_common::log::warn!("Cannot finish deferred macOS lock: {}", error),
        }
    }
}

fn has_remote(conn_id: i32) -> bool {
    use crate::server::{AuthConnType, AUTHED_CONNS};
    AUTHED_CONNS.lock().unwrap().iter().any(|connection| {
        connection.conn_type == AuthConnType::Remote && connection.conn_id == conn_id
    })
}

fn has_other_remote(conn_id: i32) -> bool {
    use crate::server::{AuthConnType, AUTHED_CONNS};
    AUTHED_CONNS.lock().unwrap().iter().any(|connection| {
        connection.conn_type == AuthConnType::Remote && connection.conn_id != conn_id
    })
}

pub fn release_screen(conn_id: i32) {
    if !COVER_ACTIVE.load(Ordering::Acquire) {
        return;
    }
    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    if let Some(current) = mode.as_mut() {
        if current.pre_conn_id() == conn_id && super::is_screen(current.get_impl_key())
            && !lock_pending(conn_id)
            && (current.get_impl_key() != super::SHARED_SCREEN || !has_other_remote(conn_id))
        {
            current.clear();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::privacy_shortcut;

    #[test]
    fn local_exit_requires_an_enabled_unambiguous_physical_binding() {
        let binding = r#"{"action":"miao_exit_privacy","mods":["ctrl","primary"],"key":"digit0"}"#;
        let config = |enabled, pass_through, bindings: &str| {
            format!(r#"{{"enabled":{enabled},"pass_through":{pass_through},"bindings":[{bindings}]}}"#)
        };
        assert_eq!(privacy_shortcut(&config(true, false, binding)), Some((0x27, 9)));
        assert_eq!(privacy_shortcut(&config(false, false, binding)), None);
        assert_eq!(privacy_shortcut(&config(true, true, binding)), None);
        assert_eq!(privacy_shortcut(&config(true, false, "")), None);
        assert_eq!(privacy_shortcut(&config(true, false, &format!("{binding},{binding}"))), None);
        let conflict = binding.replace("miao_exit_privacy", "screenshot");
        assert_eq!(privacy_shortcut(&config(true, false, &format!("{binding},{conflict}"))), None);
        assert_eq!(privacy_shortcut(&config(true, false, &binding.replace("digit0", "escape"))), None);
        assert_eq!(privacy_shortcut(&config(true, false, &binding.replace("ctrl", "primary"))), None);
    }
}
