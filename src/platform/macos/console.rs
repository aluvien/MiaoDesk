use core_foundation::{
    base::{CFType, TCFType},
    boolean::CFBoolean,
    dictionary::{CFDictionary, CFDictionaryRef},
    number::CFNumber,
    string::CFString,
};
use hbb_common::{
    libc,
    tokio::{self, io::unix::AsyncFd},
    tokio_util::sync::CancellationToken,
};
use std::{
    io,
    os::unix::{fs::MetadataExt, io::AsRawFd},
    sync::Arc,
    time::Duration,
};

#[link(name = "CoreGraphics", kind = "framework")]
extern "C" {
    fn CGSessionCopyCurrentDictionary() -> CFDictionaryRef;
}

extern "C" {
    fn notify_register_file_descriptor(
        name: *const libc::c_char,
        fd: *mut libc::c_int,
        flags: libc::c_int,
        token: *mut libc::c_int,
    ) -> u32;
    fn notify_cancel(token: libc::c_int) -> u32;
}

pub fn is_console_owner() -> bool {
    let uid = unsafe { libc::geteuid() };
    if !std::fs::metadata("/dev/console").is_ok_and(|console| console.uid() == uid) {
        return false;
    }
    let session = unsafe { CGSessionCopyCurrentDictionary() };
    if session.is_null() {
        return false;
    }
    let session = unsafe { CFDictionary::<CFString, CFType>::wrap_under_create_rule(session) };
    let on_console = session
        .find(&CFString::new("kCGSSessionOnConsoleKey"))
        .and_then(|value| value.downcast::<CFBoolean>())
        .is_some_and(bool::from);
    let session_uid = session
        .find(&CFString::new("kCGSSessionUserIDKey"))
        .and_then(|value| value.downcast::<CFNumber>())
        .and_then(|value| value.to_i64());
    on_console && session_uid == Some(i64::from(uid))
}

pub fn can_host() -> bool {
    is_console_owner()
        && !super::registration_failed()
        && crate::miao_instance::id().is_some()
        && !crate::miao_instance::route_blocked()
}

// The Darwin notification owns its descriptor and closes it on cancellation.
struct Notification {
    fd: libc::c_int,
    token: libc::c_int,
}

impl AsRawFd for Notification {
    fn as_raw_fd(&self) -> libc::c_int {
        self.fd
    }
}

impl Drop for Notification {
    fn drop(&mut self) {
        unsafe { notify_cancel(self.token) };
    }
}

impl Notification {
    fn subscribe(name: &[u8]) -> io::Result<AsyncFd<Self>> {
        let name = std::ffi::CStr::from_bytes_with_nul(name).map_err(io::Error::other)?;
        let mut fd = -1;
        let mut token = -1;
        let status =
            unsafe { notify_register_file_descriptor(name.as_ptr(), &mut fd, 0, &mut token) };
        if status != 0 {
            return Err(io::Error::other(format!(
                "Console notification registration failed: {status}"
            )));
        }
        AsyncFd::new(Self { fd, token })
    }

    fn pending(&self) -> bool {
        let mut event = libc::pollfd {
            fd: self.fd,
            events: libc::POLLIN,
            revents: 0,
        };
        unsafe { libc::poll(&mut event, 1, 0) != 0 }
    }
}

// Each foreground period has its own lifetime. An event permanently retires the
// old route, even if the same user returns before the server is scheduled again.
#[derive(Clone)]
pub(crate) struct ConsoleSession {
    console: Arc<AsyncFd<Notification>>,
    user: Arc<AsyncFd<Notification>>,
    ended: CancellationToken,
}

impl ConsoleSession {
    pub(crate) fn subscribe() -> io::Result<Self> {
        Ok(Self {
            console: Arc::new(Notification::subscribe(
                b"com.apple.coregraphics.GUIConsoleSessionChanged\0",
            )?),
            user: Arc::new(Notification::subscribe(
                b"com.apple.coregraphics.GUISessionUserChanged\0",
            )?),
            ended: CancellationToken::new(),
        })
    }

    pub(crate) fn active(&self) -> bool {
        if !self.ended.is_cancelled()
            && can_host()
            && !self.console.get_ref().pending()
            && !self.user.get_ref().pending()
        {
            return true;
        }
        self.ended.cancel();
        false
    }

    pub(crate) async fn watch(&self) {
        loop {
            tokio::select! {
                _ = self.ended.cancelled() => return,
                _ = self.console.readable() => break,
                _ = self.user.readable() => break,
                _ = tokio::time::sleep(Duration::from_millis(250)) => {
                    if !self.active() {
                        return;
                    }
                }
            }
        }
        self.ended.cancel();
    }

    pub(crate) fn cancellation(&self) -> CancellationToken {
        self.ended.clone()
    }
}
