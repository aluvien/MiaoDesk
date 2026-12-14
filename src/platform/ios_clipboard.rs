use super::{sessions, FlutterSession, SessionID};
use crate::{
    client::Data,
    ui_session_interface::{InvokeUiSession, Session},
};
use base::message_proto::{Clipboard, ClipboardFormat, Message};
use std::ffi::{c_char, CStr};

pub(crate) fn allowed<T: InvokeUiSession>(session: &Session<T>) -> bool {
    if !session.is_default()
        || !*session.server_keyboard_enabled.read().unwrap()
        || !*session.server_clipboard_enabled.read().unwrap()
    {
        return false;
    }
    let lc = session.lc.read().unwrap();
    !lc.get_toggle_option("view-only") && !lc.get_toggle_option("disable-clipboard")
}

unsafe fn lookup(uuid: *const c_char) -> Option<FlutterSession> {
    if uuid.is_null() {
        return None;
    }
    let id = CStr::from_ptr(uuid)
        .to_str()
        .ok()?
        .parse::<SessionID>()
        .ok()?;
    sessions::get_session_by_session_id(&id)
}

/// Bind the control to this login before UIKit loads the paste item. Mobile
/// reuses the Flutter UUID across peers.
///
/// # Safety
/// `uuid` must be a valid NUL-terminated string for the duration of the call.
#[no_mangle]
pub unsafe extern "C" fn miaodesk_ios_paste_session(uuid: *const c_char) -> u64 {
    lookup(uuid).map_or(0, |s| s.lc.read().unwrap().session_id)
}

/// # Safety
/// `uuid` must be NUL-terminated and `bytes` readable for `len` bytes during the call.
#[no_mangle]
pub unsafe extern "C" fn miaodesk_ios_paste_text(
    uuid: *const c_char,
    login: u64,
    bytes: *const u8,
    len: usize,
) -> bool {
    if bytes.is_null() || len == 0 || login == 0 {
        return false;
    }
    let Some(session) = lookup(uuid) else {
        return false;
    };
    enqueue(&session, login, std::slice::from_raw_parts(bytes, len))
}

fn enqueue(session: &FlutterSession, login: u64, text: &[u8]) -> bool {
    if session.lc.read().unwrap().session_id != login
        || !session
            .connection_round_state
            .lock()
            .unwrap()
            .is_connected()
        || !allowed(session.as_ref())
    {
        return false;
    }
    let mut msg = Message::new();
    msg.set_clipboard(Clipboard {
        content: text.to_vec().into(),
        format: ClipboardFormat::Text.into(),
        ..Default::default()
    });
    let sender = session.sender.read().unwrap();
    sender
        .as_ref()
        .is_some_and(|tx| tx.send(Data::Message(msg)).is_ok())
}

#[cfg(test)]
mod tests {
    use super::*;
    use hbb_common::tokio::sync::mpsc;

    #[test]
    fn paste_only_queues_text_for_the_permitted_login() {
        let session = FlutterSession::default();
        session.lc.write().unwrap().session_id = 42;
        session
            .connection_round_state
            .lock()
            .unwrap()
            .set_connected();
        *session.server_keyboard_enabled.write().unwrap() = true;
        *session.server_clipboard_enabled.write().unwrap() = true;
        let (tx, mut rx) = mpsc::unbounded_channel();
        *session.sender.write().unwrap() = Some(tx);
        let text = "妙连\n📋".as_bytes();

        assert!(!enqueue(&session, 41, text));
        for permission in [
            &session.server_keyboard_enabled,
            &session.server_clipboard_enabled,
        ] {
            *permission.write().unwrap() = false;
            assert!(!enqueue(&session, 42, text));
            *permission.write().unwrap() = true;
        }
        assert!(rx.try_recv().is_err());
        assert!(enqueue(&session, 42, text));
        let Data::Message(msg) = rx.try_recv().unwrap() else {
            panic!("expected a clipboard message")
        };
        let Some(base::message_proto::message::Union::Clipboard(cb)) = msg.union else {
            panic!("paste must not type into the focused window");
        };
        assert_eq!(cb.format.enum_value().unwrap(), ClipboardFormat::Text);
        assert_eq!(cb.content.as_ref(), text);
        drop(rx);
        assert!(!enqueue(&session, 42, text));
    }
}
