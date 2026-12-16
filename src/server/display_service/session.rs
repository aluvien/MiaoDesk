use hbb_common::{bail, ResultType};
use scrap::Display;
use std::sync::Mutex;

struct Screen {
    name: String,
    users: usize,
    #[cfg(target_os = "macos")]
    child: std::process::Child,
}

static ACTIVE: Mutex<Option<Screen>> = Mutex::new(None);

pub(crate) struct Lease;

#[cfg(windows)]
extern "C" {
    fn miao_release_display();
    fn miao_start_display(name: *mut u16) -> i32;
}

impl Drop for Lease {
    fn drop(&mut self) {
        let mut active = ACTIVE.lock().unwrap();
        if let Some(screen) = active.as_mut() {
            screen.users -= 1;
            if screen.users == 0 {
                #[cfg(windows)]
                unsafe {
                    miao_release_display()
                };
                #[cfg(target_os = "macos")]
                if let Err(e) = screen.child.wait() {
                    hbb_common::log::warn!("Failed to reap virtual display helper: {e}");
                }
                *active = None;
            }
        }
    }
}

impl Lease {
    pub fn index(&self, displays: &[base::message_proto::DisplayInfo]) -> Option<usize> {
        let active = ACTIVE.lock().unwrap();
        let name = &active.as_ref()?.name;
        displays.iter().position(|d| &d.name == name)
    }
}

#[cfg(windows)]
fn create() -> ResultType<Option<Screen>> {
    if crate::platform::miaodesk_user_install_dir().is_none()
        || !super::no_displays(&Display::all()?)
    {
        return Ok(None);
    }
    if !crate::virtual_display_manager::is_virtual_display_supported() {
        bail!("虚拟屏需要 Windows 10 2004 或更高版本，请接入显示器后重试。");
    }
    let mut name = [0u16; 32];
    let code = unsafe { miao_start_display(name.as_mut_ptr()) };
    if code == -1 {
        return Ok(None);
    }
    if code != 0 {
        unsafe { miao_release_display() };
        bail!(
            "无法创建虚拟屏（{}）。请在被控电脑上允许管理员授权，或接入显示器后重试。",
            code
        );
    }
    Ok(Some(Screen {
        name: String::from_utf16_lossy(&name)
            .trim_end_matches('\0')
            .into(),
        users: 1,
    }))
}

#[cfg(target_os = "macos")]
fn create() -> ResultType<Option<Screen>> {
    use std::{
        io::{BufRead, BufReader},
        process::{Command, Stdio},
    };
    extern "C" {
        fn CGDisplayModelNumber(display: u32) -> u32;
        fn CGDisplayIsBuiltin(display: u32) -> u32;
    }
    for d in Display::all()? {
        let id = d.name().parse::<u32>()?;
        if unsafe { CGDisplayIsBuiltin(id) != 0 || CGDisplayModelNumber(id) != 0x76697274 } {
            return Ok(None);
        }
    }
    let helper = std::env::current_exe()?.with_file_name("MiaoDeskDisplay");
    let mut child = Command::new(helper)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    let mut name = String::new();
    if let Some(stdout) = child.stdout.take() {
        BufReader::new(stdout).read_line(&mut name)?;
    }
    if name.trim().parse::<u32>().is_err() {
        child.wait()?;
        if !Display::all()?.is_empty() {
            return Ok(None);
        }
        bail!("macOS 未能创建虚拟屏，请检查屏幕录制权限或接入显示器后重试。");
    }
    Ok(Some(Screen {
        name: name.trim().to_owned(),
        users: 1,
        child,
    }))
}

// Called on a blocking worker after authentication. Keep creation and last
// release serialized even when a reconnect overlaps the old connection.
pub fn acquire() -> ResultType<Option<Lease>> {
    let mut active = ACTIVE.lock().unwrap();
    if let Some(screen) = active.as_mut() {
        screen.users += 1;
        return Ok(Some(Lease));
    }
    let Some(screen) = create()? else {
        return Ok(None);
    };
    let name = &screen.name;
    for _ in 0..50 {
        if Display::all().is_ok_and(|ds| {
            ds.iter()
                .any(|d| &d.name() == name && d.is_online() && d.width() > 0 && d.height() > 0)
        }) {
            if let Err(e) = crate::platform::change_resolution(name, 1920, 1080) {
                hbb_common::log::warn!("Virtual display using its initial mode: {e}");
            }
            *active = Some(screen);
            return Ok(Some(Lease));
        }
        std::thread::sleep(std::time::Duration::from_millis(60));
    }
    #[cfg(windows)]
    unsafe {
        miao_release_display()
    };
    #[cfg(target_os = "macos")]
    {
        let mut child = screen.child;
        child.wait()?;
    }
    bail!("虚拟屏未就绪，请重试或接入显示器。")
}
