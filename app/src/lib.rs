pub mod actions;
pub mod agent_integrations;
pub mod behaviors;
pub mod boot;
pub mod config;
pub mod device;
pub mod dfuse;
pub mod editor_logic;
pub mod events;
pub mod frontmost;
pub mod gpui_app;
pub mod gpui_controls;
pub mod host_state;
pub mod i18n;
pub mod intercept;
pub mod keycodes;
pub mod lucide;
pub mod macos_updater;
pub mod menubar;
pub mod pixel;
pub mod release;
pub mod simple_icons;
pub mod status;
pub mod status_ipc;
pub mod stock;

/// Product name. The Windows build is "OpenMicro Windows": its own settings,
/// log and activity-socket folders, so it never shares state with upstream
/// OpenMicro.
pub const APP_NAME: &str = if cfg!(target_os = "windows") {
    "OpenMicro Windows"
} else {
    "OpenMicro"
};
