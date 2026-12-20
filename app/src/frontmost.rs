//! Which application is in front, for per-app profile switching.
//!
//! Returns the app's bundle path (e.g. `/Applications/Zoom.app`), or the
//! executable path for bare binaries that have no bundle. On Windows it is
//! the foreground window's executable (e.g. `C:\Program Files\...\EXCEL.EXE`).
//! Polled from the UI thread, which AppKit requires.

#[cfg(target_os = "macos")]
#[allow(unexpected_cfgs)]
pub fn frontmost_app_path() -> Option<String> {
    use cocoa::base::{id, nil};
    use objc::{class, msg_send, sel, sel_impl};
    use std::ffi::CStr;
    use std::os::raw::c_char;

    objc::rc::autoreleasepool(|| unsafe {
        let workspace: id = msg_send![class!(NSWorkspace), sharedWorkspace];
        let app: id = msg_send![workspace, frontmostApplication];
        if app == nil {
            return None;
        }
        let mut url: id = msg_send![app, bundleURL];
        if url == nil {
            url = msg_send![app, executableURL];
        }
        if url == nil {
            return None;
        }
        let path: id = msg_send![url, path];
        if path == nil {
            return None;
        }
        let utf8: *const c_char = msg_send![path, UTF8String];
        (!utf8.is_null()).then(|| CStr::from_ptr(utf8).to_string_lossy().into_owned())
    })
}

#[cfg(target_os = "windows")]
pub fn frontmost_app_path() -> Option<String> {
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows_sys::Win32::UI::WindowsAndMessaging::{
        GetForegroundWindow, GetWindowThreadProcessId,
    };

    // SAFETY: plain Win32 queries; the process handle is closed before return
    // and the buffer length is passed in and updated by the call.
    unsafe {
        let window = GetForegroundWindow();
        if window.is_null() {
            return None;
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(window, &mut pid);
        if pid == 0 {
            return None;
        }
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if process.is_null() {
            return None;
        }
        // 32,767 UTF-16 units is the longest path Windows allows.
        let mut buf = vec![0u16; 32_768];
        let mut len = buf.len() as u32;
        let ok = QueryFullProcessImageNameW(process, PROCESS_NAME_WIN32, buf.as_mut_ptr(), &mut len);
        CloseHandle(process);
        (ok != 0).then(|| String::from_utf16_lossy(&buf[..len as usize]))
    }
}

#[cfg(not(any(target_os = "macos", target_os = "windows")))]
pub fn frontmost_app_path() -> Option<String> {
    None
}
