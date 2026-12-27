use hbb_common::{
    anyhow::{bail, ensure},
    config::Config,
    libc,
    sha2::{Digest, Sha256},
    ResultType,
};
use std::{
    fs::{self, OpenOptions},
    io::{self, ErrorKind},
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
    process::Command,
};

const SHARED: &str = "/Users/Shared";

#[derive(Debug, PartialEq)]
enum Owner {
    Missing,
    Current,
    Other,
}

fn marker(dir: &Path, public_key: &[u8]) -> ResultType<PathBuf> {
    let metadata = fs::symlink_metadata(dir)?;
    ensure!(
        metadata.is_dir() && metadata.uid() == 0 && metadata.mode() & 0o1000 != 0,
        "Untrusted shared directory"
    );
    ensure!(public_key.len() == 32, "Missing legacy public key");
    let digest = Sha256::digest(public_key);
    Ok(dir.join(format!(".miaodesk-owner-{digest:x}")))
}

fn owner(path: &Path, uid: u32) -> io::Result<Owner> {
    let metadata = match fs::symlink_metadata(path) {
        Ok(metadata) => metadata,
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(Owner::Missing),
        Err(e) => return Err(e),
    };
    if !metadata.is_file()
        || metadata.nlink() != 1
        || metadata.len() != 0
        || metadata.mode() & 0o7777 != 0o600
    {
        return Err(io::Error::new(
            ErrorKind::InvalidData,
            "Invalid legacy ownership record",
        ));
    }
    Ok(if metadata.uid() == uid {
        Owner::Current
    } else {
        Owner::Other
    })
}

fn claim(path: &Path, uid: u32) -> ResultType<()> {
    match OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(path)
    {
        Ok(file) => file.sync_all()?,
        Err(e) if e.kind() == ErrorKind::AlreadyExists => {}
        Err(e) => return Err(e.into()),
    }
    ensure!(
        owner(path, uid)? == Owner::Current,
        "Legacy host belongs to another user"
    );
    Ok(())
}

fn current_marker() -> ResultType<PathBuf> {
    let Some((_, public_key)) = Config::get_existing_key_pair() else {
        bail!("Missing legacy key pair");
    };
    marker(Path::new(SHARED), &public_key)
}

fn multiple_local_users(uid: u32) -> ResultType<bool> {
    let output = Command::new("/usr/bin/dscl")
        .args([".", "-list", "/Users", "UniqueID"])
        .output()?;
    ensure!(output.status.success(), "Unable to enumerate local users");
    let mut found = false;
    for line in std::str::from_utf8(&output.stdout)?.lines() {
        let Some((name, raw_uid)) = line.trim_end().rsplit_once(char::is_whitespace) else {
            bail!("Invalid local account record");
        };
        let other = raw_uid.parse::<i64>()?;
        if other == i64::from(uid) {
            found = true;
        } else if other >= 500 && other != 65534 {
            let details = Command::new("/usr/bin/dscl")
                .args([
                    ".",
                    "-read",
                    &format!("/Users/{}", name.trim()),
                    "UserShell",
                    "NFSHomeDirectory",
                ])
                .output()?;
            ensure!(details.status.success(), "Unable to verify local account");
            let record = std::str::from_utf8(&details.stdout)?;
            let shell = record
                .lines()
                .find_map(|line| line.strip_prefix("UserShell: "));
            let home = record
                .lines()
                .find_map(|line| line.strip_prefix("NFSHomeDirectory: "));
            if !matches!(
                shell,
                Some("/usr/bin/false" | "/bin/false" | "/sbin/nologin")
            ) && !matches!(
                home,
                Some("/var/empty" | "/private/var/empty" | "/dev/null")
            ) {
                return Ok(true);
            }
        }
    }
    ensure!(found, "Current user is missing from local accounts");
    Ok(false)
}

const INDEPENDENT: &str = "macos-independent-v1";

pub(super) fn authorize() -> ResultType<()> {
    ensure!(
        !Config::path(INDEPENDENT).try_exists()?,
        "A new profile is pending restart"
    );
    let uid = unsafe { libc::geteuid() };
    let path = current_marker()?;
    match owner(&path, uid)? {
        Owner::Current => Ok(()),
        Owner::Other => bail!("Legacy host belongs to another user"),
        Owner::Missing => {
            ensure!(
                uid != 0 && !multiple_local_users(uid)?,
                "Legacy host needs local confirmation"
            );
            ensure!(super::is_console_owner(), "Inactive macOS console");
            claim(&path, uid)
        }
    }
}

pub(super) fn check() -> ResultType<()> {
    let uid = unsafe { libc::geteuid() };
    ensure!(
        owner(&current_marker()?, uid)? == Owner::Current,
        "Legacy host is unclaimed"
    );
    Ok(())
}

#[cfg(feature = "flutter")]
pub(crate) fn status() -> &'static str {
    let uid = unsafe { libc::geteuid() };
    match super::registration::uses_legacy_uuid() {
        Ok(false) => "",
        Ok(true) if Config::path(INDEPENDENT).is_dir() => "restart",
        Ok(true) => match current_marker().and_then(|path| Ok(owner(&path, uid)?)) {
            Ok(Owner::Current) => "",
            Ok(Owner::Missing) if uid != 0 => "confirm",
            Ok(Owner::Other) => "conflict",
            _ => "unavailable",
        },
        Err(_) => "unavailable",
    }
}

#[cfg(feature = "flutter")]
pub(crate) fn confirm(expected_id: &str) -> ResultType<()> {
    let uid = unsafe { libc::geteuid() };
    ensure!(
        uid != 0 && super::is_console_owner(),
        "Expected the foreground macOS user"
    );
    ensure!(
        super::registration::uses_legacy_uuid()?,
        "No legacy registration"
    );
    let new_profile = expected_id.strip_prefix("separate:");
    let expected_id = new_profile.unwrap_or(expected_id);
    ensure!(
        !expected_id.is_empty() && expected_id == Config::get_id(),
        "Device ID changed"
    );
    ensure!(
        crate::updater::has_no_active_conns(),
        "A remote session is active"
    );
    let path = current_marker()?;
    if new_profile.is_some() {
        ensure!(
            owner(&path, uid)? != Owner::Current,
            "Already owns the previous ID"
        );
        ensure!(super::is_console_owner(), "Inactive macOS console");
        return stage_profile(&Config::path(INDEPENDENT));
    }
    ensure!(
        !Config::path(INDEPENDENT).try_exists()?,
        "A new profile is pending restart"
    );
    ensure!(
        owner(&path, uid)? == Owner::Missing,
        "Legacy host is already assigned"
    );
    ensure!(super::is_console_owner(), "Inactive macOS console");
    claim(&path, uid)
}

#[cfg(any(feature = "flutter", test))]
fn stage_profile(dir: &Path) -> ResultType<()> {
    fs::DirBuilder::new().mode(0o700).create(dir)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn separate_profile_activates_only_on_next_launch() -> ResultType<()> {
        const STAGE: &str = "MIAODESK_TEST_ISOLATED_HOME";
        if let Some(home) = std::env::var_os(STAGE) {
            let config = Config::file();
            ensure!(config.starts_with(&home), "Unexpected test home");
            let base = config.parent().unwrap();
            if base.ends_with(INDEPENDENT) {
                ensure!(
                    !config.exists(),
                    "Inherited another profile's configuration"
                );
                let id = Config::get_id();
                ensure!(id.len() == 9 && id.bytes().all(|b| b.is_ascii_digit()));
                ensure!(!Config::has_local_permanent_password());
                fs::write(Path::new(&home).join("verified"), [])?;
            } else {
                fs::create_dir_all(base)?;
                fs::write(&config, "original")?;
                stage_profile(&Config::path(INDEPENDENT))?;
                ensure!(Config::file() == config && fs::read_to_string(&config)? == "original");
            }
            return Ok(());
        }
        let dir = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        fs::create_dir(&dir)?;
        for _ in 0..2 {
            let status = Command::new(std::env::current_exe()?)
                .arg("separate_profile_activates_only_on_next_launch")
                .env("HOME", &dir)
                .env(STAGE, &dir)
                .status()?;
            ensure!(status.success());
        }
        ensure!(dir.join("verified").is_file());
        fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[test]
    fn ownership_cannot_be_replaced_by_another_user_or_a_link() -> ResultType<()> {
        let dir = std::env::temp_dir().join(uuid::Uuid::new_v4().simple().to_string());
        fs::create_dir(&dir)?;
        let path = dir.join("claim");
        let uid = unsafe { libc::geteuid() };
        assert_eq!(owner(&path, uid)?, Owner::Missing);
        claim(&path, uid)?;
        assert_eq!(owner(&path, uid)?, Owner::Current);
        assert!(claim(&path, uid.wrapping_add(1)).is_err());
        assert_eq!(owner(&path, uid)?, Owner::Current);
        let link = dir.join("link");
        std::os::unix::fs::symlink(&path, &link)?;
        assert!(claim(&link, uid).is_err());
        fs::hard_link(&path, dir.join("duplicate"))?;
        assert!(owner(&path, uid).is_err());
        fs::remove_dir_all(dir)?;
        Ok(())
    }
}
