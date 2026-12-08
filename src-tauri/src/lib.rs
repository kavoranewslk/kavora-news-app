//! Kavora News app shell: shows https://kavoranewslk.github.io in a native window
//! (Android, Windows, Linux). Links to other sites open in the system browser.

use tauri::{Url, WebviewUrl, WebviewWindowBuilder};
use tauri_plugin_opener::OpenerExt;

#[cfg(desktop)]
use tauri::Manager;

const SITE_HOST: &str = "kavoranewslk.github.io";
const OPEN_PATH: &str = "/__kavora_open__";
const INIT_JS: &str = include_str!("../inject.js");

/// Hosts that may load inside the app (embedded players, site APIs). Top-level clicks to
/// these are still sent to the browser by inject.js.
const EMBED_HOSTS: &[&str] = &[
    "youtube.com",
    "youtube-nocookie.com",
    "ytimg.com",
    "googlevideo.com",
    "supabase.co",
];

enum Nav {
    Allow,
    Deny,
    External(String),
}

fn host_is(host: &str, base: &str) -> bool {
    host == base || host.ends_with(&format!(".{base}"))
}

fn decide(url: &Url) -> Nav {
    match url.scheme() {
        "tauri" | "asset" | "ipc" | "about" | "data" | "blob" => return Nav::Allow,
        "http" | "https" => {}
        _ => return Nav::External(url.to_string()),
    }
    let host = url.host_str().unwrap_or_default();
    if host == SITE_HOST {
        if url.path() == OPEN_PATH {
            return match url.query_pairs().find(|(k, _)| k == "u") {
                Some((_, target)) => match Url::parse(&target) {
                    Ok(t) if !matches!(t.scheme(), "javascript" | "file" | "data") => Nav::External(t.to_string()),
                    _ => Nav::Deny,
                },
                None => Nav::Deny,
            };
        }
        return Nav::Allow;
    }
    if matches!(host, "tauri.localhost" | "localhost" | "127.0.0.1") {
        return Nav::Allow;
    }
    if EMBED_HOSTS.iter().any(|b| host_is(host, b)) {
        return Nav::Allow;
    }
    Nav::External(url.to_string())
}

#[cfg(desktop)]
mod updates {
    use tauri::AppHandle;
    use tauri_plugin_dialog::{DialogExt, MessageDialogButtons, MessageDialogKind};
    use tauri_plugin_updater::UpdaterExt;

    /// Checks GitHub Releases for a newer signed build and offers to install it.
    pub async fn check(app: AppHandle) {
        let Ok(updater) = app.updater() else { return };
        let Ok(Some(update)) = updater.check().await else { return };
        let msg = format!(
            "Kavora News නව සංස්කරණයක් ({v}) ලැබී ඇත. දැන් යාවත්කාලීන කරන්නද?\n\nA new version ({v}) is available. Update now?",
            v = update.version
        );
        let handle = app.clone();
        app.dialog()
            .message(msg)
            .title("Kavora News — Update")
            .kind(MessageDialogKind::Info)
            .buttons(MessageDialogButtons::OkCancelCustom("Update".into(), "Later".into()))
            .show(move |ok| {
                if ok {
                    tauri::async_runtime::spawn(async move {
                        if update.download_and_install(|_, _| {}, || {}).await.is_ok() {
                            handle.restart();
                        }
                    });
                }
            });
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    #[allow(unused_mut)]
    let mut builder = tauri::Builder::default();

    #[cfg(desktop)]
    {
        builder = builder
            .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.unminimize();
                    let _ = w.show();
                    let _ = w.set_focus();
                }
            }))
            .plugin(tauri_plugin_window_state::Builder::default().build())
            .plugin(tauri_plugin_updater::Builder::new().build())
            .plugin(tauri_plugin_dialog::init());
    }

    builder
        .plugin(tauri_plugin_opener::init())
        .setup(|app| {
            let nav_handle = app.handle().clone();
            let window = WebviewWindowBuilder::new(app, "main", WebviewUrl::App("index.html".into()))
                .initialization_script(INIT_JS)
                .on_navigation(move |url| match decide(url) {
                    Nav::Allow => true,
                    Nav::Deny => false,
                    Nav::External(target) => {
                        let _ = nav_handle.opener().open_url(target, None::<&str>);
                        false
                    }
                });

            #[cfg(desktop)]
            let window = window
                .title("Kavora News")
                .inner_size(1280.0, 860.0)
                .min_inner_size(400.0, 600.0)
                .center();

            window.build()?;

            #[cfg(desktop)]
            tauri::async_runtime::spawn(updates::check(app.handle().clone()));

            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running Kavora News");
}
