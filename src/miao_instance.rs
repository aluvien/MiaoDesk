use hbb_common::{config::Config, log};
use std::{
    fs,
    io::{self, Write},
    path::Path,
    sync::OnceLock,
};
use uuid::Uuid;

fn load_or_create(path: &Path) -> io::Result<String> {
    fn read(path: &Path) -> io::Result<String> {
        let metadata = fs::symlink_metadata(path)?;
        if metadata.is_file() && metadata.len() == 32 {
            let id = fs::read_to_string(path)?;
            if id.len() == 32
                && id
                    .bytes()
                    .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
            {
                return Ok(id);
            }
        }
        Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "invalid instance file",
        ))
    }

    match read(path) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => {}
        result => return result,
    }
    let parent = path
        .parent()
        .ok_or_else(|| io::Error::from(io::ErrorKind::InvalidInput))?;
    fs::create_dir_all(parent)?;
    let pending = parent.join(format!(".instance-{}", Uuid::new_v4()));
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut output = options.open(&pending)?;
    let publish = (|| {
        output.write_all(Uuid::new_v4().simple().to_string().as_bytes())?;
        output.sync_all()?;
        drop(output);
        // The UI and the service can both start before an ID exists.
        match fs::hard_link(&pending, path) {
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => Ok(()),
            result => result,
        }
    })();
    if let Err(e) = fs::remove_file(&pending) {
        log::warn!("Cannot remove temporary instance file: {}", e.kind());
    }
    publish?;
    read(path)
}

pub(crate) fn id() -> Option<&'static str> {
    static INSTANCE: OnceLock<String> = OnceLock::new();
    if INSTANCE.get().is_none() {
        let path = Config::path(format!("instance-{}", std::env::consts::OS));
        match load_or_create(&path) {
            Ok(id) => {
                INSTANCE.get_or_init(|| id);
            }
            Err(e) => log::error!(
                "Cannot load the current user's device identity: {}",
                e.kind()
            ),
        }
    }
    INSTANCE.get().map(String::as_str)
}

#[cfg(all(target_os = "macos", feature = "flutter"))]
pub(crate) fn host_route() -> Option<String> {
    if !crate::platform::can_host()
        || hbb_common::config::option2bool("stop-service", &Config::get_option("stop-service"))
        || hbb_common::config::get_online_state() <= 0
        || !Config::get_key_confirmed()
    {
        return None;
    }
    Some(format!("{}:{}", id()?, Config::get_id()))
}

#[cfg(feature = "flutter")]
pub(crate) fn account_identity() -> String {
    let instance = id();
    #[cfg(target_os = "macos")]
    let controllable = instance.is_some_and(|instance| {
        crate::platform::can_host()
            && hbb_common::tokio::runtime::Handle::try_current().is_err()
            && crate::ipc::account_route(instance, &Config::get_id())
    });
    #[cfg(not(target_os = "macos"))]
    let controllable =
        !hbb_common::config::option2bool("stop-service", &Config::get_option("stop-service"));
    serde_json::json!({"instance_id":instance,"controllable":controllable}).to_string()
}

#[cfg(target_os = "macos")]
pub(crate) fn route_blocked() -> bool {
    match fs::read_to_string(Config::path("account-route-conflict")) {
        Ok(id) => id == Config::get_id(),
        Err(e) => e.kind() != io::ErrorKind::NotFound,
    }
}

#[cfg(all(target_os = "macos", feature = "flutter"))]
pub(crate) fn update_route(value: &str) {
    let Some((op, id)) = value.split_once(':') else {
        return;
    };
    if id.is_empty() || id != Config::get_id() {
        return;
    }
    let path = Config::path("account-route-conflict");
    let result = match op {
        "blocked" if !route_blocked() => {
            use std::os::unix::fs::OpenOptionsExt;
            let temp = path.with_file_name(format!(".route-{}", Uuid::new_v4()));
            fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(&temp)
                .and_then(|mut file| {
                    let result = file
                        .write_all(id.as_bytes())
                        .and_then(|()| fs::rename(&temp, &path));
                    if result.is_err() {
                        if let Err(e) = fs::remove_file(&temp) {
                            log::warn!("Cannot remove pending route marker: {}", e.kind());
                        }
                    }
                    result
                })
        }
        "clear" if route_blocked() => fs::remove_file(path),
        _ => return,
    };
    if let Err(e) = result {
        log::error!("Cannot update route conflict status: {}", e.kind());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stable_per_installation_even_with_concurrent_first_launch() -> io::Result<()> {
        let dir = std::env::temp_dir().join(Uuid::new_v4().to_string());
        let a = dir.join("a").join("instance");
        let b = dir.join("b").join("instance");
        let first = std::thread::scope(|scope| -> io::Result<String> {
            let other = scope.spawn(|| load_or_create(&a));
            let id = load_or_create(&a)?;
            assert_eq!(id, other.join().unwrap()?);
            Ok(id)
        })?;
        assert_eq!(first.len(), 32);
        assert_eq!(first, load_or_create(&a)?);
        assert_ne!(first, load_or_create(&b)?);
        fs::write(&b, "bad")?;
        assert!(load_or_create(&b).is_err());
        fs::remove_dir_all(dir)
    }
}
