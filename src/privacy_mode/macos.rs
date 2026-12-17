use super::{PrivacyMode, PrivacyModeState};
use hbb_common::{anyhow::anyhow, ResultType};

extern "C" {
    fn MacSetPrivacyMode(on: bool) -> bool;
    fn MiaoCoverSupported() -> bool;
    fn MiaoCoverStart(data: *const u8, len: usize) -> bool;
    fn MiaoCoverStop();
    fn MiaoCoverHealthy() -> bool;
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
        if super::is_screen(&self.impl_key) {
            if self.conn_id == 0 {
                return;
            }
            unsafe { MiaoCoverStop() };
            COVER_ACTIVE.store(false, std::sync::atomic::Ordering::Release);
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
        let success = unsafe { MacSetPrivacyMode(false) };
        if !success {
            return Err(anyhow!("Failed to turn off privacy mode"));
        }
        self.conn_id = 0;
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

/// Most closes lock before the connection loop turns privacy mode off, and a lock shortcut
/// injected while the tap and the blackout are torn down can be lost (#15875).
pub fn turn_off_before_lock(conn_id: i32) {
    if super::get_privacy_mode_conn_id() == Some(conn_id) {
        if let Some(Err(e)) = super::turn_off_privacy(conn_id, None) {
            hbb_common::log::error!("Failed to turn off privacy mode before locking: {}", e);
        }
    }
}

pub fn screen_supported() -> bool {
    unsafe { MiaoCoverSupported() }
}

fn cover_frame(display: u32, buf: &mut Vec<u8>, w: usize, h: usize) -> Option<bool> {
    if !COVER_ACTIVE.load(std::sync::atomic::Ordering::Acquire) {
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

static COVER_ACTIVE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

pub async fn start_screen(conn_id: i32, image: Vec<u8>, shared: bool) -> ResultType<()> {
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
        start_screen_sync(conn_id, &image, shared).map(|_| Pending(Some(conn_id)))
    })
    .await??;
    pending.0 = None;
    Ok(())
}

fn start_screen_sync(conn_id: i32, image: &[u8], shared: bool) -> ResultType<()> {
    let key = if shared { super::SHARED_SCREEN } else { super::MAC_SCREEN };
    if !screen_supported() || image.len() > 5 * 1024 * 1024 {
        return Err(anyhow!("Privacy screen unavailable or image too large"));
    }
    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    if let Some(old) = mode.as_ref() {
        if old.check_on_conn_id(conn_id)? {
            if old.get_impl_key() == key && unsafe { MiaoCoverHealthy() } {
                return Ok(());
            }
            return Err(anyhow!("Turn off privacy mode first"));
        }
    }
    scrap::COVER_FRAME.get_or_init(|| cover_frame);
    if !unsafe { MiaoCoverStart(image.as_ptr(), image.len()) } {
        return Err(anyhow!("Could not cover all displays or capture the desktop"));
    }
    *mode = Some(Box::new(PrivacyModeImpl {
        impl_key: key.to_owned(),
        conn_id,
    }));
    COVER_ACTIVE.store(true, std::sync::atomic::Ordering::Release);
    Ok(())
}

// Keep the original authority to stop a cover. Joining a session grants no
// permission to remove it. Only authenticated desktop sessions extend its life.
pub fn shared_with_another(conn_id: i32) -> bool {
    let mode = super::PRIVACY_MODE.lock().unwrap();
    mode.as_ref().is_some_and(|m| m.get_impl_key() == super::SHARED_SCREEN
        && m.pre_conn_id() != 0 && another_remote(conn_id))
}

fn another_remote(conn_id: i32) -> bool {
    use crate::server::{AuthConnType, AUTHED_CONNS};
    let conns = AUTHED_CONNS.lock().unwrap();
    keep_screen(conn_id, conns.iter().filter(|c| c.conn_type == AuthConnType::Remote)
        .map(|c| c.conn_id))
}

fn keep_screen(leaving: i32, mut remotes: impl Iterator<Item = i32>) -> bool {
    remotes.any(|id| id != leaving)
}

#[test]
fn shared_screen_stays_until_last_remote_leaves() {
    assert!(keep_screen(1, vec![1, 2].into_iter()));
    assert!(keep_screen(2, vec![1, 2].into_iter()));
    assert!(!keep_screen(2, std::iter::once(2)));
    assert!(!keep_screen(0, std::iter::empty()));
}

pub fn release_idle_screen() {
    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    if let Some(m) = mode.as_mut() {
        if m.get_impl_key() == super::SHARED_SCREEN && m.pre_conn_id() != 0 && !another_remote(0) {
            m.clear();
        }
    }
}

pub fn clear_failed_screen(conn_id: i32) -> Option<String> {
    if !COVER_ACTIVE.load(std::sync::atomic::Ordering::Acquire) {
        return None;
    }
    let mut mode = super::PRIVACY_MODE.lock().unwrap();
    let m = mode.as_mut()?;
    let key = m.get_impl_key();
    if !super::is_screen(key) || (key != super::SHARED_SCREEN && m.pre_conn_id() != conn_id) {
        return None;
    }
    if unsafe { MiaoCoverHealthy() } {
        return None;
    }
    let key = key.to_owned();
    m.clear();
    Some(key)
}

pub fn release_screen(conn_id: i32) {
    if COVER_ACTIVE.load(std::sync::atomic::Ordering::Acquire) {
        let mut mode = super::PRIVACY_MODE.lock().unwrap();
        if let Some(current) = mode.as_mut() {
            if current.pre_conn_id() == conn_id && (current.get_impl_key() == super::MAC_SCREEN
                || (current.get_impl_key() == super::SHARED_SCREEN && !another_remote(conn_id))) {
                current.clear();
            }
        }
    }
}
