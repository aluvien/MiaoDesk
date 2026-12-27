use hbb_common::{config::Config, ResultType};
use std::{
    fs::{self, OpenOptions},
    io::{self, Read, Write},
    os::unix::fs::{MetadataExt, OpenOptionsExt},
    path::Path,
    sync::atomic::{AtomicBool, Ordering},
};
use uuid::Uuid;

static REGISTRATION_FAILED: AtomicBool = AtomicBool::new(false);

pub(crate) fn registration_failed() -> bool {
    REGISTRATION_FAILED.load(Ordering::Acquire)
}

pub(crate) fn reset_registration_error() {
    REGISTRATION_FAILED.store(false, Ordering::Release);
}

pub(crate) fn reject_legacy_registration() -> ResultType<bool> {
    if !uses_legacy_uuid()? {
        return Ok(false);
    }
    REGISTRATION_FAILED.store(true, Ordering::Release);
    Ok(true)
}

// The first registration can succeed before the server's acknowledgement reaches
// us. Fix the UUID choice before sending it, independently of key_confirmed.
fn legacy_registration(path: &Path, id: &str, previously_confirmed: bool) -> io::Result<bool> {
    let read = || -> io::Result<bool> {
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(hbb_common::libc::O_NOFOLLOW)
            .open(path)?;
        let metadata = file.metadata()?;
        if !metadata.is_file()
            || metadata.uid() != unsafe { hbb_common::libc::geteuid() }
            || metadata.mode() & 0o077 != 0
            || metadata.len() > 16
        {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "Invalid registration record",
            ));
        }
        let mut value = String::new();
        file.take(17).read_to_string(&mut value)?;
        match value.as_str() {
            "v1:legacy" => Ok(true),
            "v1:instance" => Ok(false),
            _ => Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "Invalid registration version",
            )),
        }
    };
    match read() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => {}
        result => return result,
    }
    let dir = path
        .parent()
        .ok_or_else(|| io::Error::from(io::ErrorKind::InvalidInput))?;
    let pending = dir.join(format!(".registration-{}", Uuid::new_v4()));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&pending)?;
    let result = (|| {
        // A peer can clear key_confirmed during a handshake. Ten-digit numeric
        // IDs predate the per-user issuer even when that flag is now false.
        let historical_id = id.len() == 10 && id.bytes().all(|byte| byte.is_ascii_digit());
        let mode = if previously_confirmed || historical_id {
            "v1:legacy"
        } else {
            "v1:instance"
        };
        file.write_all(mode.as_bytes())?;
        file.sync_all()?;
        drop(file);
        match fs::hard_link(&pending, path) {
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => Ok(()),
            result => result,
        }
    })();
    if let Err(e) = fs::remove_file(&pending) {
        hbb_common::log::warn!("Cannot remove temporary registration record: {}", e.kind());
    }
    result?;
    read()
}

pub(super) fn uses_legacy_uuid() -> io::Result<bool> {
    legacy_registration(
        &Config::path("registration-macos"),
        &Config::get_id(),
        Config::get_key_confirmed(),
    )
    .map_err(|error| {
        REGISTRATION_FAILED.store(true, Ordering::Release);
        error
    })
}

pub(crate) fn prepare_registration() -> ResultType<()> {
    if uses_legacy_uuid()? {
        super::legacy_owner::authorize().map_err(|error| {
            REGISTRATION_FAILED.store(true, Ordering::Release);
            error
        })?;
    }
    Ok(())
}

pub(crate) fn registration_uuid() -> ResultType<Vec<u8>> {
    let instance = crate::miao_instance::id()
        .ok_or_else(|| hbb_common::anyhow::anyhow!("Missing macOS device instance"))?;
    if uses_legacy_uuid()? {
        super::legacy_owner::check().map_err(|error| {
            REGISTRATION_FAILED.store(true, Ordering::Release);
            error
        })?;
        return Ok(hbb_common::get_uuid());
    }
    Ok(instance.as_bytes().to_vec())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registration_choice_survives_restarts_and_confirmation_changes() -> io::Result<()> {
        let dir = std::env::temp_dir().join(Uuid::new_v4().to_string());
        fs::create_dir(&dir)?;
        let existing = dir.join("existing");
        let fresh = dir.join("fresh");
        assert!(legacy_registration(&existing, "1234567890", false)?);
        assert!(legacy_registration(&existing, "1234567890", true)?);
        assert!(!legacy_registration(&fresh, "600000000", false)?);
        assert!(!legacy_registration(&fresh, "600000000", true)?);
        fs::write(&fresh, "corrupt")?;
        assert!(legacy_registration(&fresh, "600000000", false).is_err());
        fs::remove_dir_all(dir)
    }
}
